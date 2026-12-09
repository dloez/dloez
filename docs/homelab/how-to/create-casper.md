# Create casper

Build `casper`, the server in Madrid that runs Pangolin as the public front door for `*.enbraile.vip`, from nothing to a dashboard at `https://pangolin.dloez.dev` with a valid certificate, then hand it to GitHub Actions. Connecting `tom` with a site connector is a later step: [connect tom to casper](connect-tom-to-casper.md). For why it is built this way, see [casper](../explanation/casper.md).

GitHub Actions creates the server; the owner's machine only opens SSH once, to read the first-login token that Pangolin prints to its log. Every later change goes through a pull request ([change casper](change-casper.md)).

Local `tofu` commands run from `homelab/infrastructure/terraform/casper/`, wrapped in `op run --env-file=op.env`, which resolves every credential and setting from the `Homelab - Casper` vault. The vault name appears only in `op.env`; if the vault is named differently, that file is the one place to change. Define the wrapper once per shell:

```sh
cd homelab/infrastructure/terraform/casper
otofu() { op run --env-file=op.env -- tofu "$@"; }
otofu_init() { op run --env-file=op.env -- ./tofu-init.sh; }
```

## Prerequisites

- OpenTofu 1.10 or newer, `jq`, `dig` and `curl`, and the 1Password CLI signed in to an account that can manage the `Homelab - Casper` vault.
- For SSH from WSL2 on Windows: 1Password for Windows signed in with its SSH agent turned on (Settings → Developer → Use the SSH agent), Windows' OpenSSH client (`ssh.exe`), and WSL interop enabled. See [Log in over SSH](#log-in-over-ssh).
- UpCloud, Vultr, Backblaze B2 and Cloudflare accounts, and admin rights on the `dloez/dloez` GitHub repository.
- The change that adds `homelab/infrastructure/terraform/casper/`, `homelab/apps/casper/` and `.github/workflows/casper.yaml` open as a pull request, not yet merged.

## Steps

1. **Create the vault.** In 1Password, create the vault `Homelab - Casper`. Every item below goes in it.

2. **Create the UpCloud API token.** UpCloud's provider recommends a subaccount with only the permissions OpenTofu needs rather than the main account's credentials. In the [UpCloud Control Panel](https://hub.upcloud.com/), create a subaccount `casper_iac` (People → add a subaccount; UpCloud allows no hyphen in the name) with Control Panel access off, and under People → Permissions turn on **Allow Basic Auth API connections** for it and give it access to servers and storages only: no billing, no account or people management. Its Control Panel login stays off, so the token is made with UpCloud's CLI as the subaccount: with `UPCLOUD_USERNAME=casper_iac` and `UPCLOUD_PASSWORD` set in the shell, run `upctl account token create` with a name, the longest expiry it accepts (365 days) and `--allow-ip-range 0.0.0.0/0 --allow-ip-range ::/0` (GitHub's runners have no fixed address, and a token with no range works from nowhere); `upctl account token create --help` shows the flags. Copy the token, which is shown once, and save it as the item `UpCloud - IaC`, token in the `api-token` field. Put a reminder to rotate it before it expires.

3. **Check the plan and zone.** `homelab/infrastructure/terraform/casper/casper.auto.tfvars` commits `zone = "es-mad1"` and `plan = "STARTER-1xCPU-2GB"`. In the Control Panel, start deploying a server in Madrid and confirm that the Starter 1 CPU / 2 GB plan is offered there with 20 GB of Standard storage, and that Simple Backup's Week plan can be selected for it; then cancel. If either differs, change `casper.auto.tfvars` (and `disk_size` in `variables.tf`) on the pull request's branch.

4. **Create casper's Cloudflare token.** In Cloudflare, My Profile → API Tokens → Create Token → Custom token with permissions **Zone → Zone → Read** and **Zone → DNS → Edit**, zone resources **Include → Specific zone → `enbraile.vip`** and **Include → Specific zone → `dloez.dev`** (the dashboard's name is `pangolin.dloez.dev`; what the second zone costs: [casper → Credentials](../explanation/casper.md#credentials-and-the-two-vaults)). Save it as the item `Cloudflare - Casper DNS Token`, token in the `password` field. Traefik on `casper` also uses it for its wildcard certificates (owner, 2026-12-09; [casper → Credentials](../explanation/casper.md#credentials-and-the-two-vaults)), so it gets no IP filter: CI calls Cloudflare from GitHub's runners. Do not reuse the cluster's `Cloudflare - Cert Manager Token`.

5. **Create the state bucket and its key.** This is the only bucket created by hand, because OpenTofu's state cannot live in a bucket its own code creates; every other bucket is created by IaC in [sully](../explanation/sully.md) ([casper → State](../explanation/casper.md#state)). In Backblaze, create the **private** B2 bucket `dloez-homelab-tofu-state` with default encryption (SSE-B2) on, keeping the default lifecycle (all versions kept, so an overwritten state can be restored). Create an application key `dloez-casper-tofu-state` restricted to that bucket, with read and write access and the **File name prefix** `casper/`: other locations keep their state in the same bucket under their own prefix and key ([sully](../explanation/sully.md#state)). Save an item `Backblaze - Tofu Casper State` with fields `b2-key-id` (the keyID), `b2-application-key` (the key), `b2-bucket` (the bucket's name) and `b2-region` (the part between `s3.` and `.backblazeb2.com` in the bucket's S3 endpoint, for example `eu-central-003`). The endpoint itself is not stored: `tofu-init.sh` builds it as `https://s3.<region>.backblazeb2.com`, the form Backblaze documents.

6. **Create the state passphrase.** Save a generated password of at least 32 characters as a Password item `Tofu - Casper State`, field `password`. Losing it makes the state unreadable.

7. **Create the SSH key in 1Password.** In 1Password, New Item → SSH Key → Generate a New Key, type Ed25519, titled `Casper - SSH Key`, in `Homelab - Casper` (or `op item create --category ssh --title "Casper - SSH Key" --vault "Homelab - Casper"`). OpenTofu reads its public key through `op.env`; check that the field name matches by running `op read "op://Homelab - Casper/Casper - SSH Key/public key"`, which must print one `ssh-ed25519 …` line. If 1Password labels the field differently, fix that one line in `op.env`.

   Also create the item `Home - Public IP` in `Homelab - Casper`, with a text field `ipv4` holding the home network's static public IPv4 (no `/32`). The firewall lets only that address query the secondary DNS resolver; `op run` fails without it. Check with `op read "op://Homelab - Casper/Home - Public IP/ipv4"`.

   The same root also creates the Vultr server, which serves as `casper` since the switch ([casper → Moving to Vultr in Madrid](../explanation/casper.md#moving-to-vultr-in-madrid)), so `op run` needs its key too. In Vultr, Manage Organization → Permission Policies → **+**: a policy `dloez-casper-iac` that allows every action of the **Instances**, **SSH Keys** and **Firewall** categories and nothing else. Then Users → Add User, **User Type** Service User, named `dloez-casper-iac`, with that policy attached; on its API Access, enable *Any IPv4* and *Any IPv6* in the access control list (CI runs from GitHub's runners) and create an API key without expiry. Save the key in the `password` field of an item `Vultr - IaC`. Check it from `homelab/infrastructure/terraform/casper/` once `op.env` refers to it; the key reaches `curl` through standard input, never a command line:

   ```sh
   op run --env-file=op.env -- sh -c 'for p in instances account; do printf "Authorization: Bearer %s" "$VULTR_API_KEY" | curl -s -o /dev/null -w "$p %{http_code}\n" -H @- "https://api.vultr.com/v2/$p"; done'
   ```

   `instances 200` and `account 403` mean the key works and its policy holds.

8. **Create the CI service account.** In 1Password, Developer → Service Accounts, create `GitHub - casper` with **read-only** access to `Homelab - Casper` and nothing else. Copy its token; it is shown once.

9. **Give GitHub the token and the gate.** In the repository's Settings:
    - Secrets and variables → Actions: add the repository secret `CASPER_OP_SERVICE_ACCOUNT_TOKEN` with the token from step 8. The plan and apply jobs both read it.
    - Environments: create `casper` and limit deployment branches to `main`. It holds no secret and has no required reviewer: the pull request is the gate. No environment exists for planning.

10. **Merge the change that adds casper.** The pull request's `Casper OpenTofu` plan must show 18 resources to add: the server (zone `es-mad1`, plan `STARTER-1xCPU-2GB`, metadata and firewall on, Simple Backup `dailies`), its firewall rules (no SSH rule), A and AAAA records for `enbraile.vip`, `*.enbraile.vip`, `pangolin.dloez.dev`, `dj.enbraile.vip`, `*.dj.enbraile.vip`, `showdown.enbraile.vip` and `*.showdown.enbraile.vip`, and A records for `server.showdown.enbraile.vip` and `dns.dloez.dev`, all with `proxied = false`. After merging, the workflow on `main` plans again and applies. `apps/casper/` must be on `main` before the server boots, because the server fetches it from there.

11. **Wait for first boot.** cloud-init installs Docker and the host files; `casper-sync` then fetches `apps/casper/` from `main`, generates the secrets and starts the stack. It takes a few minutes, and the first certificate up to a minute more. Without SSH, watch the dashboard come up:

    ```sh
    curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision
    ```

12. **Open SSH from this machine** (the only local apply in this guide):

    ```sh
    otofu_init
    otofu apply -var "ssh_allowed_cidrs=[\"$(curl -s https://ipv4.icanhazip.com)/32\"]"
    IP=$(otofu output -raw ipv4)
    ssh root@$IP 'cloud-init status --wait; cd /srv/pangolin && docker compose ps'
    ```

    `pangolin`, `gerbil`, `traefik`, `crowdsec` and `cache` should be running, with `pangolin`, `traefik`, `crowdsec` and `cache` healthy.

    While SSH is open, give Traefik its ACME token for the wildcard certificates: steps 3 and 4 of [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token); it is the token from step 4 above. Until it is placed, the stack runs and issues per-host certificates; only unknown names lack a valid certificate.

13. **Read the setup token.** Pangolin prints it to its log until the first admin exists:

    ```sh
    ssh root@$IP 'cd /srv/pangolin && docker compose logs pangolin' | grep -A1 'SETUP TOKEN'
    ```

14. **Create the admin account.** Open `https://pangolin.dloez.dev/auth/initial-setup` (signing in works only on the dashboard's own name, [casper → The dashboard's name](../explanation/casper.md#the-dashboards-name)), paste the token, and set the admin email and a strong password. Save them in the owner's private vault, not in `Homelab - Casper`, which the CI service account can read (owner, 2026-12-07). Then create the organization when the dashboard asks. Until this is done anyone who reads the log could claim the dashboard, so do it straight after first boot. Turn on two-factor authentication for the account at once: profile menu (top right) → enable two-factor authentication, scan the code into an authenticator (1Password works), and keep the recovery codes with the login in the private vault.

15. **Close SSH.** Apply without the variable; only the firewall changes:

    ```sh
    otofu apply
    ```

## Verification

- The records are DNS-only and point at the server (the answers are the outputs `ipv4` and `ipv6`, not Cloudflare addresses):

  ```sh
  dig +short A pangolin.dloez.dev
  dig +short AAAA pangolin.dloez.dev
  ```

- The dashboard answers over HTTPS with a Let's Encrypt certificate, plain HTTP redirects, and the response names the deployed commit:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' https://pangolin.dloez.dev/
  curl -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' http://pangolin.dloez.dev/
  curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision
  echo | openssl s_client -connect pangolin.dloez.dev:443 -servername pangolin.dloez.dev 2>/dev/null | openssl x509 -noout -issuer -dates
  ```

  Expect `200`, a `30x` to `https://pangolin.dloez.dev/`, the last commit that touched `homelab/apps/casper/`, and an issuer of Let's Encrypt. Let's Encrypt sends no expiry emails, so this check is how an expiring certificate is noticed; the account's contact is `info@dloez.dev`, set in `apps/casper/config/traefik/traefik_config.yml`.

- Unknown names answer `404` under the wildcard certificates, as in [change casper → Verification](change-casper.md#verification).
- SSH is closed: `nc -vz -w 5 $IP 22` times out.
- Backups are on: the server's Backups tab in the UpCloud Control Panel shows Simple Backup on the Week plan (the first backup appears after the next 03:00).
- Nothing drifted: the workflow's plan job reports no changes, and so does `otofu plan`.
- **The proxy end to end** is checked through `tom` once the connector runs, with the temporary echo server in [expose a service through casper → A temporary echo server](expose-service-through-casper.md#a-temporary-echo-server). Pangolin's *local* sites, which could serve a container on the server itself without a tunnel, are turned off (`disable_local_sites`, see [casper → Host](../explanation/casper.md#host)).

## Log in over SSH

The private key stays in 1Password. Two ways work from WSL2, where the Linux `op` CLI is signed in by hand and the 1Password desktop app is not integrated:

- **Recommended: the 1Password SSH agent through Windows' `ssh.exe`.** WSL hands the connection to the Windows `ssh.exe`, which uses the agent of 1Password for Windows; the key never touches the WSL disk, and 1Password asks to approve its use once per terminal session. Add `alias ssh='ssh.exe'` to `~/.bashrc` or `~/.zshrc`, and run `sync-host.sh` as `SSH=ssh.exe ./sync-host.sh …`. `ssh-add.exe -l` lists the key when it works; any SSH config belongs in `%USERPROFILE%\.ssh\config`, not WSL's.
- **Fallback: load the key into WSL's own agent for an hour** when the Windows agent is not available. `op read` gives the private key in OpenSSH format, which `ssh-add` reads from standard input without writing it to disk:

  ```sh
  eval "$(ssh-agent -s)"
  op read "op://Homelab - Casper/Casper - SSH Key/private key?ssh-format=openssh" | ssh-add -t 3600 -
  ```

## Open SSH temporarily

SSH is closed by default and is only ever opened from the owner's machine, never from CI, so the allow-list is never applied by CI and any later CI apply closes it (the home IPv4 that the DNS rules need does go through CI, masked: [casper → Firewall](../explanation/casper.md#firewall)). Open it from the current public IP, do the work, then apply without the variable. Only the firewall changes. A CI apply in the meantime closes it again. Pull `main` first: a local apply writes the checkout's outputs into the state, so one from an older checkout puts back an old `managed_files`, and `sync-host.sh check` then reports nothing to push (2026-12-09); with newer resources on `main` it would also try to undo them.

```sh
otofu apply -var "ssh_allowed_cidrs=[\"$(curl -s https://ipv4.icanhazip.com)/32\"]"
ssh root@$(otofu output -raw ipv4)
otofu apply
```

If SSH is unreachable even when open, use the server's **Console** in the UpCloud Control Panel. Root has no password (none is created or delivered), so set one there first if the panel offers it for the server; whether it does for a server created without a password was not checked.

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Change casper](change-casper.md), [Restore casper](restore-casper.md)
