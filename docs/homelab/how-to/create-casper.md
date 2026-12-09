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
- Vultr, Backblaze B2 and Cloudflare accounts, and admin rights on the `dloez/dloez` GitHub repository.
- The change that adds `homelab/infrastructure/terraform/casper/`, `homelab/apps/casper/` and `.github/workflows/casper.yaml` open as a pull request, not yet merged.

## Steps

1. **Create the vault.** In 1Password, create the vault `Homelab - Casper`. Every item below goes in it.

2. **Create the Vultr API key.** In Vultr, Manage Organization → Permission Policies → **+**: a policy `dloez-casper-iac` that allows every action of the **Instances**, **SSH Keys**, **Firewall** and **VPC** categories and nothing else (VPC for the [monitoring server](#create-the-monitoring-server)). Then Users → Add User, **User Type** Service User, named `dloez-casper-iac`, with that policy attached; on its API Access, enable *Any IPv4* and *Any IPv6* in the access control list (CI runs from GitHub's runners) and create an API key without expiry. Save the key in the `password` field of an item `Vultr - IaC`. Check it; the key reaches `curl` through standard input, never a command line:

   ```sh
   VK=$(op read "op://Homelab - Casper/Vultr - IaC/password")
   for p in instances account; do printf 'Authorization: Bearer %s' "$VK" | curl -s -o /dev/null -w "$p %{http_code}\n" -H @- "https://api.vultr.com/v2/$p"; done
   unset VK
   ```

   `instances 200` and `account 403` mean the key works and its policy holds.

3. **Check the plan and region.** `homelab/infrastructure/terraform/casper/casper.auto.tfvars` commits `region = "mad"` and `plan = "vc2-1c-2gb"`. Check that Vultr still offers the plan in Madrid: `curl -s 'https://api.vultr.com/v2/plans?per_page=500' | jq '.plans[] | select(.id == "vc2-1c-2gb") | .locations | index("mad")'` prints a number, not `null`. If not, change `casper.auto.tfvars` on the pull request's branch.

4. **Create casper's Cloudflare token.** In Cloudflare, My Profile → API Tokens → Create Token → Custom token with permissions **Zone → Zone → Read** and **Zone → DNS → Edit**, zone resources **Include → Specific zone → `enbraile.vip`** and **Include → Specific zone → `dloez.dev`** (the dashboard's name is `pangolin.dloez.dev`; what the second zone costs: [casper → Credentials](../explanation/casper.md#credentials-and-the-two-vaults)). Save it as the item `Cloudflare - Casper DNS Token`, token in the `password` field. Traefik on `casper` also uses it for its wildcard certificates (owner, 2026-12-09; [casper → Credentials](../explanation/casper.md#credentials-and-the-two-vaults)), so it gets no IP filter: CI calls Cloudflare from GitHub's runners. Do not reuse the cluster's `Cloudflare - Cert Manager Token`.

5. **Create the state bucket and its key.** This is the only bucket created by hand, because OpenTofu's state cannot live in a bucket its own code creates; every other bucket is created by IaC in [sully](../explanation/sully.md) ([casper → State](../explanation/casper.md#state)). In Backblaze, create the **private** B2 bucket `dloez-homelab-tofu-state` with default encryption (SSE-B2) on, keeping the default lifecycle (all versions kept, so an overwritten state can be restored). Create an application key `dloez-casper-tofu-state` restricted to that bucket, with read and write access and the **File name prefix** `casper/`: other locations keep their state in the same bucket under their own prefix and key ([sully](../explanation/sully.md#state)). Save an item `Backblaze - Tofu Casper State` with fields `b2-key-id` (the keyID), `b2-application-key` (the key), `b2-bucket` (the bucket's name) and `b2-region` (the part between `s3.` and `.backblazeb2.com` in the bucket's S3 endpoint, for example `eu-central-003`). The endpoint itself is not stored: `tofu-init.sh` builds it as `https://s3.<region>.backblazeb2.com`, the form Backblaze documents.

6. **Create the state passphrase.** Save a generated password of at least 32 characters as a Password item `Tofu - Casper State`, field `password`. Losing it makes the state unreadable.

7. **Create the SSH key in 1Password.** In 1Password, New Item → SSH Key → Generate a New Key, type Ed25519, titled `Casper - SSH Key`, in `Homelab - Casper` (or `op item create --category ssh --title "Casper - SSH Key" --vault "Homelab - Casper"`). OpenTofu reads its public key through `op.env`; check that the field name matches by running `op read "op://Homelab - Casper/Casper - SSH Key/public key"`, which must print one `ssh-ed25519 …` line. If 1Password labels the field differently, fix that one line in `op.env`.

   Also create the item `Home - Public IP` in `Homelab - Casper`, with a text field `ipv4` holding the home network's static public IPv4 (no `/32`). The firewall lets only that address query the secondary DNS resolver; `op run` fails without it. Check with `op read "op://Homelab - Casper/Home - Public IP/ipv4"`.

8. **Create the CI service account.** In 1Password, Developer → Service Accounts, create `GitHub - casper` with **read-only** access to `Homelab - Casper` and nothing else. Copy its token; it is shown once.

9. **Give GitHub the token and the gate.** In the repository's Settings:
    - Secrets and variables → Actions: add the repository secret `CASPER_OP_SERVICE_ACCOUNT_TOKEN` with the token from step 8. The plan and apply jobs both read it.
    - Environments: create `casper` and limit deployment branches to `main`. It holds no secret and has no required reviewer: the pull request is the gate. No environment exists for planning.

10. **Merge the change that adds casper.** The pull request's `Casper OpenTofu` plan must show 42 resources to add: the 10 of the monitoring server listed in [Create the monitoring server](#create-the-monitoring-server), and the Pangolin server `dloez-casper-pangolin-server` (region `mad`, plan `vc2-1c-2gb`, IPv6 on, daily backups), its SSH key, the firewall group `dloez-casper-pangolin-firewall` and its 11 rules (no SSH rule), A and AAAA records for `enbraile.vip`, `*.enbraile.vip`, `pangolin.dloez.dev`, `monitoring.dloez.dev`, `dj.enbraile.vip`, `*.dj.enbraile.vip`, `showdown.enbraile.vip` and `*.showdown.enbraile.vip`, and A records for `server.showdown.enbraile.vip` and `dns.dloez.dev`, all with `proxied = false`. After merging, the workflow on `main` plans again and applies. `apps/casper/` and `apps/casper-monitoring/` must be on `main` before the servers boot, because each server fetches its stack from there. A server built from nothing joins the VPC at deployment, so the hand step for the Pangolin server's private interface in [Create the monitoring server](#create-the-monitoring-server) is not needed.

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
- Backups are on: the server's Backups tab in Vultr's console shows automatic backups, daily at 03:00 UTC (the first appears after the next 03:00).
- Nothing drifted: the workflow's plan job reports no changes, and so does `otofu plan`.
- **The proxy end to end** is checked through `tom` once the connector runs, with the temporary echo server in [expose a service through casper → A temporary echo server](expose-service-through-casper.md#a-temporary-echo-server). Pangolin's *local* sites, which could serve a container on the server itself without a tunnel, are turned off (`disable_local_sites`, see [casper → Host](../explanation/casper.md#host)).

## Create the monitoring server

Add the monitoring server to a `casper` that already runs ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). The same pull request touches `casper` itself (it joins the VPC), so merge it at a quiet moment.

1. **Let the Vultr key manage VPCs.** In Vultr, Manage Organization → Permission Policies, add every action of the **VPC** category to the policy `dloez-casper-iac`. Without it the plan cannot read or create the VPC.

2. **Merge the change that adds the monitoring server**, with `homelab/apps/casper-monitoring/` in the same or an earlier squash-merged pull request. Its `Casper OpenTofu` plan must show 10 resources to add (the VPC `dloez-casper-vpc`, the server `dloez-casper-monitoring-server` in `mad` on `vc2-1c-2gb` with backups off, the firewall group `dloez-casper-monitoring-firewall` with 5 rules, and A and AAAA records for `ingest.monitoring.dloez.dev`), and the Pangolin server, `vultr_instance.pangolin`, **updated in place** with only `vpc_ids` changing. A replacement fails on `prevent_destroy`; find out why before going on.

3. **Wait for first boot.** cloud-init installs Docker and the host files, then `casper-sync` fetches `apps/casper-monitoring/`, generates the ingest tokens and starts the stack; Caddy then takes a certificate over HTTP-01. From home:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    curl -s -o /dev/null -w '%{http_code}\n' --resolve ingest.monitoring.dloez.dev:443:$MON https://ingest.monitoring.dloez.dev/api/v1/query
    ```

    `401` means the stack is up with a valid certificate. `--resolve` is needed until the Blocky step below has landed.

4. **Open SSH and copy the ingest token** for `tom` into a new Password item in `Homelab - Tom`, `Monitoring - Tom Ingest Token`, field `password` ([Open SSH temporarily](#open-ssh-temporarily) opens both servers). Copy it through the clipboard so it is never printed (`clip.exe` on WSL, `wl-copy` or `pbcopy` elsewhere), then paste it into the item in 1Password's app:

    ```sh
    ssh root@$MON 'cat /srv/monitoring/secrets/ingest_token_tom' | clip.exe
    ```

    `casper`'s token, `ingest_token_casper`, goes straight to the Pangolin server instead ([Send casper's metrics and logs](#send-caspers-metrics-and-logs)).

5. **Configure the Pangolin server's private interface** while SSH is open. Vultr configures a VPC's adapter only when it is attached at deployment, and the Pangolin server joined it later. Find its VPC address in Vultr's console (the instance's Settings → VPC Networks), the new interface with `ssh root@$IP ip -br link` (the one with no address), and write a netplan file for it, replacing `<interface>` and `<address>`:

    ```sh
    ssh root@$IP 'cat > /etc/netplan/60-vpc.yaml && chmod 600 /etc/netplan/60-vpc.yaml && netplan apply' <<'EOF'
    network:
      version: 2
      ethernets:
        <interface>:
          addresses: [<address>/24]
    EOF
    ```

    Then `ssh root@$IP ping -c 3 <the monitoring server's VPC address>` answers. Not yet run on this server: compare with what cloud-init wrote for the monitoring server's interface (`/etc/netplan/50-cloud-init.yaml` there), and copy any MTU it sets. `casper`'s collector needs it ([Send casper's metrics and logs](#send-caspers-metrics-and-logs)); Pangolin's route to Perses dials `pangolin.dloez.dev` over the internet and does not ([Reach Perses through Pangolin](#reach-perses-through-pangolin)).

6. **Map the name on the LAN.** `customDNS.mapping` in both `homelab/apps/tom/blocky-config.yaml` and `homelab/apps/casper/config/blocky/config.yml` maps `ingest.monitoring.dloez.dev` to the current server's addresses, as `pangolin.dloez.dev` is ([architecture → The blocky app](../explanation/architecture.md#the-blocky-app)). On a new server, compare them with `otofu output -raw monitoring_ipv4` and `otofu output -raw monitoring_ipv6`; if they differ, replace them in both files in one squash-merged pull request. Then `dig +short ingest.monitoring.dloez.dev @192.168.1.18` returns them.

7. **Close SSH** with `otofu apply`.

**Verification**, from home once step 6 has landed (before, add `--resolve ingest.monitoring.dloez.dev:443:$MON` to each `curl`), with the token in `T` (`T=$(op read "op://Homelab - Tom/Monitoring - Tom Ingest Token/password")`):

- A write succeeds and reads back; VictoriaMetrics answers new samples after about 30 seconds:

  ```sh
  printf 'Authorization: Bearer %s' "$T" | curl -s -o /dev/null -w '%{http_code}\n' -H @- https://ingest.monitoring.dloez.dev/api/v1/import/prometheus -d 'monitoring_smoke 1'
  sleep 30
  printf 'Authorization: Bearer %s' "$T" | curl -s -H @- 'https://ingest.monitoring.dloez.dev/api/v1/query?query=monitoring_smoke'
  ```

  Expect `204`, then a result holding `monitoring_smoke`.

- Without the token the answer is `401`: `curl -s -o /dev/null -w '%{http_code}\n' https://ingest.monitoring.dloez.dev/api/v1/query`.
- From a phone on mobile data, `https://ingest.monitoring.dloez.dev/` does not connect.
- `casper` kept serving: `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision`.
- Backups are off on the monitoring server's Backups tab, and `op run --env-file=op.env -- ./sync-host.sh monitoring check` prints `server matches the repo` while SSH is open.

## Send casper's metrics and logs

Start the Pangolin server's Alloy, which sends its metrics and Traefik's access log to the monitoring server over the VPC ([casper → Collector](../explanation/casper.md#collector)). Until these steps are done the `alloy` container idles.

**Prerequisites:** the monitoring server runs ([Create the monitoring server](#create-the-monitoring-server)), with the Pangolin server's private interface configured (its step 5).

1. **Merge the change that adds `alloy` at a quiet moment** (squash-merged, as every `apps/casper/` change). The server's `casper-apply` has no rule for `config/alloy/` until step 3 pushes it, so this first release restarts the whole stack, about a minute with every WebSocket dropped ([casper → Applying in place](../explanation/casper.md#stack-updates-are-pulled-like-flux)). Alloy then idles: with SSH open, `ssh root@$IP 'docker logs alloy'` prints `no monitoring settings in secrets/monitoring.env; idling`.

2. **Place the settings file** with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), replacing `<address>` with the monitoring server's VPC address (Vultr's console, its Settings → VPC Networks). The token is copied from one server to the other without being printed:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    { echo 'MONITORING_VPC_IPV4=<address>'; printf 'MONITORING_INGEST_TOKEN='; ssh root@$MON 'cat /srv/monitoring/secrets/ingest_token_casper'; } |
      ssh root@$IP 'umask 077; cat > /srv/pangolin/secrets/monitoring.env'
    ```

3. **Push the host files** in the same quiet window: `op run --env-file=op.env -- ./sync-host.sh check` lists `/usr/local/sbin/casper-apply`, and `apply` writes it ([change casper → Change a host file](change-casper.md#change-a-host-file)). Its stack restart, another minute, also recreates `alloy` with the settings file. Without the rule, every later change to `config/alloy/` restarts the whole stack instead of Alloy alone. To start Alloy without pushing the host files, run `ssh root@$IP 'cd /srv/pangolin && docker compose up -d --force-recreate --no-deps alloy'` instead, which touches nothing else.

4. **Close SSH** with `otofu apply`.

**Verification:**

- With SSH open, `ssh root@$IP 'docker logs --since 2m alloy 2>&1 | grep level=error'` prints nothing a few minutes after the recreate.
- In Perses' Explore with the `victoriametrics` datasource, `up{server="pangolin"}` is `1` for `integrations/unix`, `integrations/cadvisor`, `integrations/alloy`, `traefik`, `crowdsec` and `blocky`, and `blocky_query_total{location="casper"}` returns nothing.
- `sum by (router) (rate(traefik_router_requests_total{location="casper"}[5m]))` lists Pangolin's routers, and `cs_active_decisions` answers.
- In Explore with `victorialogs`, `job:traefik-access | stats by (country) count()` over the last hour shows `ES` among the countries.
- `casper` kept serving: `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` shows the merge commit.
- If the VPC path is blocked (Vultr's firewall group is not expected to filter VPC traffic, but that is not checked), Alloy's log shows `connection refused` or timeouts to `ingest.monitoring.dloez.dev`.

## Reach Perses through Pangolin

Put Perses behind Pangolin's SSO at `https://monitoring.dloez.dev`, through a second Pangolin site, `casper` (sites are named after their location, as `tom` is; owner, 2026-12-09), whose connector runs on the monitoring server ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). Do it once the monitoring server runs; repeat steps 3 to 5 after the server is rebuilt or the site is deleted.

1. **Merge the change** that adds `domain2` (`dloez.dev`) to `apps/casper/config/config.yml`, the `monitoring.dloez.dev` records to `dns.tf`, the name to both Blocky configs, and the connector and its blueprint to `apps/casper-monitoring/`, squash-merged. Its `Casper OpenTofu` plan adds two records, A and AAAA for `monitoring.dloez.dev`, and no other resource. On `casper`, `casper-apply` restarts Pangolin for `config.yml`, so every resource answers `500` while it starts; on the monitoring server the whole stack restarts, and the connector idles, since it has no credentials yet.

2. **Check that the name and the domain are live** before the connector sends its blueprint, or Pangolin answers `Domain not found` and Traefik's one HTTP-01 attempt may run before the name resolves ([tom and casper → DNS](../explanation/tom-casper-tunnel.md#dns-a-wildcard-to-casper)):

    ```sh
    dig +short monitoring.dloez.dev A monitoring.dloez.dev AAAA @1.1.1.1
    dig +short monitoring.dloez.dev A monitoring.dloez.dev AAAA @192.168.1.18
    curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision
    ```

    Both lookups return `casper`'s IPv4 and IPv6 (`otofu output -raw ipv4`, `ipv6`), and the revision is the merge's commit. In the dashboard, the organization's domains list `dloez.dev`.

3. **Create the site.** In the dashboard, open the organization, then Sites → Add Site. Name it `casper`, choose **Pangolin Site (Recommended)**, leave the advanced address alone, and create it. The dashboard shows the site's ID and secret once; keep the page open for the next step. They go only to the server, not to 1Password: the CI service account reads `Homelab - Casper`, and the secret can rewrite any public resource.

4. **Place the credentials on the server.** [Open SSH](#open-ssh-temporarily), then, in `homelab/infrastructure/terraform/casper`, read the two values without echoing them and write them in one go, so they never appear on a command line or in the terminal:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    read -rs SITE_ID; read -rs SITE_SECRET   # paste each, then Enter
    printf 'SITE_ID=%s\nSITE_SECRET=%s\n' "$SITE_ID" "$SITE_SECRET" |
      ssh root@$MON 'umask 077 && cat > /srv/monitoring/secrets/pangolin-site.env.tmp && mv /srv/monitoring/secrets/pangolin-site.env.tmp /srv/monitoring/secrets/pangolin-site.env'
    unset SITE_ID SITE_SECRET
    ssh root@$MON 'cd /srv/monitoring && docker compose up --detach --force-recreate pangolin-site && sleep 15 && docker logs --tail 30 pangolin-site'
    ```

    The log shows the WebSocket connecting, the tunnel coming up and the blueprint being sent, with no `Blueprint application failed` line. A failure naming the domain means step 2 was not done: fix it, then run the last command again.

5. **Close SSH** with `otofu apply`.

**Verification:**

- In the dashboard, the site `casper` is online, and the resource `monitoring` is listed on it with its target healthy.
- From a phone on mobile data, `https://monitoring.dloez.dev` asks for the Pangolin login, then shows Perses; the project `Homelab` lists the self-health dashboard, and its panels draw data.
- From the same phone, `https://monitoring.dloez.dev/logs/` shows VictoriaLogs' UI and runs `job:traefik-access | stats by (DownstreamStatus) count()`, and `https://monitoring.dloez.dev/metrics/` shows vmui and runs a query ([change casper → Explore logs and metrics](change-casper.md#explore-logs-and-metrics)).
- From the LAN, the same name works the same way.
- The certificate is Let's Encrypt's: `echo | openssl s_client -connect monitoring.dloez.dev:443 -servername monitoring.dloez.dev 2>/dev/null | openssl x509 -noout -issuer -enddate`.
- The monitoring server still publishes no UI port: from home, `curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://$MON:8080/` prints `000` (no connection), and in Vultr's console its firewall group still has its 5 rules plus any open SSH rule.

## Watch the monitoring server from outside

Start the monitoring server's heartbeat, which pings an external checker every five minutes so that the server's own death is noticed, and check its own collector ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). Repeat step 4 after the server is rebuilt; the item from step 3 outlives it.

**Prerequisites:** the monitoring server runs ([Create the monitoring server](#create-the-monitoring-server)), and Perses is reachable ([Reach Perses through Pangolin](#reach-perses-through-pangolin)).

1. **Merge the change** that adds `alloy` and `heartbeat` to `apps/casper-monitoring/`, squash-merged. The whole stack restarts; Alloy starts sending at once, and the heartbeat idles: with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), `ssh root@$MON 'docker logs heartbeat'` prints `no heartbeat URL in secrets/heartbeat.env; idling`.

2. **Create the check.** Sign up for healthchecks.io's free plan, then add a check named `dloez-casper-monitoring-heartbeat` with a period of 5 minutes and a grace time of 10 minutes, and turn on a notification that reaches the owner (email, or the phone app). Copy its ping URL (`https://hc-ping.com/<uuid>`).

3. **Keep the URL in `Homelab - Casper`**, as a Password item `Healthchecks - Monitoring Heartbeat` with the URL in its `password` field. Anyone holding it can keep the check green, so it goes nowhere else.

4. **Place it on the server** with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), without printing it:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    { printf 'HEARTBEAT_URL='; op read "op://Homelab - Casper/Healthchecks - Monitoring Heartbeat/password"; } |
      ssh root@$MON 'umask 077 && cat > /srv/monitoring/secrets/heartbeat.env.tmp && mv /srv/monitoring/secrets/heartbeat.env.tmp /srv/monitoring/secrets/heartbeat.env'
    ssh root@$MON 'cd /srv/monitoring && docker compose up --detach --force-recreate --no-deps heartbeat && sleep 15 && docker logs heartbeat'
    ```

    The log is empty: the first ping went out and `curl` printed nothing. `heartbeat ping failed` means the URL or the server's outbound path is wrong.

5. **Test the switch** while SSH is still open: `ssh root@$MON 'systemctl stop monitoring.service'`, wait 16 minutes, and the check turns down and notifies. Then `ssh root@$MON 'systemctl start monitoring.service'`; the check turns up again within a few minutes. While the stack is stopped, `tom` and `casper` cannot write and retry, so the dashboards may show a gap for those minutes.

6. **Close SSH** with `otofu apply`.

**Verification:**

- healthchecks.io shows the check up, with a ping every five minutes from the monitoring server's address.
- In Perses, the self-health dashboard's Server row shows `up` for `integrations/unix`, `integrations/cadvisor` and `integrations/alloy`, and draws disk use, RAM and swap, CPU, and memory and CPU per container, the stack's containers among them.
- In Explore with `victoriametrics`, `up{server="pangolin"}` still lists only the Pangolin server's jobs, and the Public Edge dashboard is unchanged.

## Watch sully's buckets

Give the monitoring server's `sully-exporter` its list-only B2 key, so the Storage dashboard's `sully` row shows each bucket's size and the newest backup's age ([sully → Monitoring](../explanation/sully.md#monitoring)). Repeat step 4 after the server is rebuilt. After the key is rotated ([sully → Credentials and vaults](../explanation/sully.md#credentials-and-vaults)), repeat step 2, put the new outputs into the existing item's two fields instead of creating it in step 3, and repeat step 4.

**Prerequisites:** the monitoring server runs ([Create the monitoring server](#create-the-monitoring-server)), Perses is reachable ([Reach Perses through Pangolin](#reach-perses-through-pangolin)), and `sully` exists ([create sully](create-sully.md)).

1. **Merge the change** that adds `b2_application_key.casper_monitoring` to `sully` and `sully-exporter` to `apps/casper-monitoring/`, squash-merged. The `Sully OpenTofu` workflow creates the key `dloez-casper-monitoring-b2` on `main`, and the monitoring stack restarts with the exporter idling: with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), `ssh root@$MON 'docker logs sully-exporter'` prints `no keys; idling` after a `skipping` line for each missing key.

2. **Check the key's rights.** In Backblaze, Application Keys lists `dloez-casper-monitoring-b2` for all buckets with only `listBuckets` and `listFiles`. Any other capability means the change was not the one reviewed; stop.

3. **Keep it in `Homelab - Casper`** as an API Credential item `Backblaze - Monitoring` with a text field `b2-key-id` and a password field `b2-application-key`, from `sully`'s directory with its wrapper from [create sully](create-sully.md), without printing the secret:

    ```sh
    op item create --category "API Credential" --vault "Homelab - Casper" --title "Backblaze - Monitoring" \
      "b2-key-id[text]=$(otofu output -raw casper_monitoring_application_key_id)" \
      "b2-application-key[password]=$(otofu output -raw casper_monitoring_application_key)" >/dev/null
    op read "op://Homelab - Casper/Backblaze - Monitoring/b2-key-id"
    ```

    The last line prints the key ID that Application Keys shows for `dloez-casper-monitoring-b2`.

4. **Place it on the server** with SSH open, from `casper`'s directory with its wrapper:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    { printf 'B2_APPLICATION_KEY_ID='; op read "op://Homelab - Casper/Backblaze - Monitoring/b2-key-id"; printf 'B2_APPLICATION_KEY='; op read "op://Homelab - Casper/Backblaze - Monitoring/b2-application-key"; } |
      ssh root@$MON 'umask 077 && cat > /srv/monitoring/secrets/sully-exporter.env.tmp && mv /srv/monitoring/secrets/sully-exporter.env.tmp /srv/monitoring/secrets/sully-exporter.env'
    ssh root@$MON 'cd /srv/monitoring && docker compose up --detach --force-recreate --no-deps sully-exporter && sleep 60 && docker logs sully-exporter'
    ```

    Once the first scan has pushed, the log holds only the `skipping` line for a missing Vultr key, if any; a large bucket can take longer than a minute. `collection failed: HTTPError: HTTP Error 401` means the key ID or key is wrong.

5. **Close SSH** with `otofu apply`.

**Verification:**

- In Perses, the Storage dashboard's `sully` row shows a last scan under an hour old, a size and file count for every bucket in Backblaze's Buckets page, OpenTofu's state bucket included, and the newest backup's age under 24 hours.
- Each bucket's size is within a few percent of the Buckets page's figure for it.

## Show what the homelab costs

Give the monitoring server's `sully-exporter` a Vultr key that can read billing and nothing else, so the Costs dashboard shows Vultr's pending charges and balance beside the B2 storage estimate ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). The B2 estimate needs nothing here beyond [Watch sully's buckets](#watch-sullys-buckets). Repeat step 4 after the server is rebuilt, and step 2's allowlist after its addresses change.

**Prerequisites:** the monitoring server runs ([Create the monitoring server](#create-the-monitoring-server)), and Perses is reachable ([Reach Perses through Pangolin](#reach-perses-through-pangolin)).

1. **Merge the change** that adds the Vultr half and the Costs dashboard to `apps/casper-monitoring/`, squash-merged. The stack restarts with the exporter skipping Vultr: with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), `ssh root@$MON 'docker logs sully-exporter'` prints `no key in secrets/vultr-billing.env; skipping vultr`.

2. **Create the key.** In Vultr, Manage Organization → Permission Policies → **+**: a policy `dloez-casper-monitoring-billing` that allows the single action `account.billing.Read` of the **Account** category and nothing else; never the whole category, which can create users and keys. Then Users → Add User, **User Type** Service User, named `dloez-casper-monitoring-billing`, with that policy attached; on its API Access, add only the monitoring server's addresses to the access control list (`otofu output -raw monitoring_ipv4` as a `/32` and `otofu output -raw monitoring_ipv6` as a `/128`, from `casper`'s directory with its wrapper) and create an API key without expiry.

3. **Keep it in `Homelab - Casper`** as a Password item `Vultr - Monitoring Billing` with the key in its `password` field.

4. **Place it on the server** with SSH open, from `casper`'s directory with its wrapper, without printing it:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    { printf 'VULTR_API_KEY='; op read "op://Homelab - Casper/Vultr - Monitoring Billing/password"; } |
      ssh root@$MON 'umask 077 && cat > /srv/monitoring/secrets/vultr-billing.env.tmp && mv /srv/monitoring/secrets/vultr-billing.env.tmp /srv/monitoring/secrets/vultr-billing.env'
    ```

5. **Check its rights from the server**, the only address its allowlist accepts; the key reaches `curl` through standard input, never a command line:

    ```sh
    ssh root@$MON '. /srv/monitoring/secrets/vultr-billing.env; for p in account instances users; do printf "Authorization: Bearer %s" "$VULTR_API_KEY" | curl -s -o /dev/null -w "$p %{http_code}\n" -H @- "https://api.vultr.com/v2/$p"; done'
    ```

    `account 200`, `instances 403` and `users 403` mean the policy holds. Any other `200` means the policy allows more than `account.billing.Read`: delete the key and fix the policy before going on. `account 403` means the one action does not cover the account call; stop, since a wider policy is the owner's call.

6. **Start reading it:** `ssh root@$MON 'cd /srv/monitoring && docker compose up --detach --force-recreate --no-deps sully-exporter && sleep 60 && docker logs sully-exporter'`. The log has no `vultr collection failed` line; `HTTPError: HTTP Error 401` means the key is wrong, and `403` that the allowlist or the policy refuses it.

7. **Close SSH** with `otofu apply`.

**Verification:**

- In Perses, the Costs dashboard shows a last scan under an hour old for `vultr` and `b2`.
- Its Vultr pending charges match the pending charges on Vultr's Billing page, give or take the hour since the last scan.
- Its B2 estimate is about the Buckets page's total size, less 10 GB, times $6.95 per TB.

## Send alerts to Discord

Give the monitoring server's Alertmanager the webhook of a Discord channel of its own, so the curated alerts and their resolutions reach the owner ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server), Alerts). Repeat step 4 after the server is rebuilt; the item from step 3 outlives it.

**Prerequisites:** the monitoring server runs ([Create the monitoring server](#create-the-monitoring-server)), Perses is reachable ([Reach Perses through Pangolin](#reach-perses-through-pangolin)), and `tom` sends to it.

1. **Merge the change** that adds `vmalert`, `vmalert-logs` and `alertmanager` to `apps/casper-monitoring/`, squash-merged. The whole stack restarts, the rules start evaluating, and Alertmanager cannot send yet: with SSH open ([Open SSH temporarily](#open-ssh-temporarily)), `ssh root@$MON 'docker logs alertmanager'` starts with `no webhook in secrets/discord-alerts.env; alerts are not sent to Discord`.

2. **Create the channel and its webhook.** In the owner's Discord server, add a text channel for the homelab's alerts. In its settings, Integrations → Webhooks → New Webhook, name it `dloez-casper-monitoring-alerts`, and Copy Webhook URL (`https://discord.com/api/webhooks/<id>/<token>`).

3. **Keep the URL in `Homelab - Casper`**, as a Password item `Discord - Homelab Alerts` with the URL in its `password` field. Anyone holding it can post to the channel, so it goes nowhere else.

4. **Place it on the server** with SSH open, from `casper`'s directory with its wrapper, without printing it:

    ```sh
    MON=$(otofu output -raw monitoring_ipv4)
    { printf 'DISCORD_WEBHOOK_URL='; op read "op://Homelab - Casper/Discord - Homelab Alerts/password"; } |
      ssh root@$MON 'umask 077 && cat > /srv/monitoring/secrets/discord-alerts.env.tmp && mv /srv/monitoring/secrets/discord-alerts.env.tmp /srv/monitoring/secrets/discord-alerts.env'
    ssh root@$MON 'cd /srv/monitoring && docker compose up --detach --force-recreate --no-deps alertmanager && sleep 15 && docker logs alertmanager'
    ```

    The log no longer has the `no webhook` line. Alerts already firing are sent at Alertmanager's next group interval, within 5 minutes.

5. **Send a test alert** while SSH is still open:

    ```sh
    ssh root@$MON "docker exec alertmanager amtool alert add AlertmanagerTest severity=warning '--annotation=summary=\"Test from the how-to\"' --alertmanager.url=http://127.0.0.1:9093"
    ```

    The channel shows `[FIRING:1] AlertmanagerTest` within a minute, and `[RESOLVED] AlertmanagerTest` about 5 minutes later, when the alert, which nothing re-sends, times out. `Notify for alerts failed` in `docker logs alertmanager` with `401` or `404` means the URL is wrong.

6. **Close SSH** with `otofu apply`.

7. **Test a real rule** on `tom`, with a Deployment Flux does not own, in a namespace of its own:

    ```sh
    kubectl create namespace alert-test
    kubectl -n alert-test create deployment crashloop --image=busybox -- sh -c 'exit 1'
    ```

    Within about 20 minutes (the pod has to be in `CrashLoopBackOff`, then the rule holds for 10 minutes) the channel shows `[FIRING:1] CrashLooping`. Then `kubectl delete namespace alert-test`; `[RESOLVED] CrashLooping` follows within about 15 minutes, once the 5-minute look-back clears and Alertmanager's group interval passes.

8. **Test the Flux rules** on `tom`, with a Kustomization outside git that points at a path the repo does not have, so Flux's own objects stay untouched:

    ```sh
    flux create kustomization alert-test --source=GitRepository/flux-system --path=./does-not-exist --prune=true --interval=1m
    ```

    The command waits for it to become Ready and reports the failure; that is expected. A missing path fails with one reason only, so each rule fires once. Within about 10 minutes the channel shows `[FIRING:1] FluxReconcileFailed` (vmalert-logs evaluates every 5 minutes), and within about 15 `[FIRING:1] FluxNotReady`. Then `flux delete kustomization alert-test --silent`; `[RESOLVED] FluxNotReady` follows within about 10 minutes, and `[RESOLVED] FluxReconcileFailed` within about 20, once the last Warning event leaves the rule's 10-minute window.

9. **Retire Flux's old channel**, once, after the change removing Flux's own Discord notifications (its `Provider` and `Alert` in `homelab/clusters/tom/alerts.yaml` and the `discord-webhook` `ExternalSecret`) is merged and `flux get alert-providers -A` lists nothing: delete the old Flux channel and its webhook in Discord, and the `Discord - Flux Alerts` item in `Homelab - Tom`. A Flux failure reaches the homelab alerts channel through `FluxNotReady` and `FluxReconcileFailed` (step 8).

**Verification:**

- In Perses, the self-health dashboard's Up panel shows `vmalert`, `vmalert-logs` and `alertmanager` up, and its Alerts row's Notifications failed panel falls to 0 within an hour of step 4, as the failed sends from before it leave its one-hour window.
- The channel holds the test alert, the crash-loop alert and both Flux alerts, each followed by its resolution.

## Log in over SSH

The private key stays in 1Password. Two ways work from WSL2, where the Linux `op` CLI is signed in by hand and the 1Password desktop app is not integrated:

- **Recommended: the 1Password SSH agent through Windows' `ssh.exe`.** WSL hands the connection to the Windows `ssh.exe`, which uses the agent of 1Password for Windows; the key never touches the WSL disk, and 1Password asks to approve its use once per terminal session. Add `alias ssh='ssh.exe'` to `~/.bashrc` or `~/.zshrc`, and run `sync-host.sh` as `SSH=ssh.exe ./sync-host.sh …`. `ssh-add.exe -l` lists the key when it works; any SSH config belongs in `%USERPROFILE%\.ssh\config`, not WSL's.
- **Fallback: load the key into WSL's own agent for an hour** when the Windows agent is not available. `op read` gives the private key in OpenSSH format, which `ssh-add` reads from standard input without writing it to disk:

  ```sh
  eval "$(ssh-agent -s)"
  op read "op://Homelab - Casper/Casper - SSH Key/private key?ssh-format=openssh" | ssh-add -t 3600 -
  ```

## Open SSH temporarily

SSH is closed by default on both servers and is only ever opened from the owner's machine, never from CI, so the allow-list is never applied by CI and any later CI apply closes it (the home IPv4 that the DNS rules need does go through CI, masked: [casper → Firewall](../explanation/casper.md#firewall)). Open it from the current public IP, do the work, then apply without the variable. Only the firewall changes. A CI apply in the meantime closes it again. Pull `main` first: a local apply writes the checkout's outputs into the state, so one from an older checkout puts back an old `managed_files`, and `sync-host.sh check` then reports nothing to push (2026-12-09); with newer resources on `main` it would also try to undo them.

```sh
otofu apply -var "ssh_allowed_cidrs=[\"$(curl -s https://ipv4.icanhazip.com)/32\"]"
ssh root@$(otofu output -raw ipv4)
otofu apply
```

If SSH is unreachable even when open, open the server in Vultr's console and use **View Console**. Log in as root with the server's password from its Overview page (Vultr sets one; SSH refuses passwords, the console does not).

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Change casper](change-casper.md), [Restore casper](restore-casper.md)
