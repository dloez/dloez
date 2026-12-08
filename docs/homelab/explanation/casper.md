# casper

Why the homelab has a second location, `casper`, beside the `tom` cluster, and why it is shaped the way it is. `casper` is one UpCloud server in Madrid (`es-mad1`) running Pangolin, the public front door for the `enbraile.vip` APIs that run on `tom`. Its infrastructure is the OpenTofu root `infrastructure/terraform/casper/`, its stack is `apps/casper/`, and both deploy from GitHub. To build, change or restore it, see [create casper](../how-to/create-casper.md), [change casper](../how-to/change-casper.md) and [restore casper](../how-to/restore-casper.md).

## Why a VPS front door

The `enbraile` apps are moving their APIs, Postgres and buckets off Vercel, Neon and B2 onto `tom`, and the friends' browsers and Vercel must reach those APIs on `*.enbraile.vip` hostnames. Every other way of getting there is ruled out:

- **The home network is never exposed.** No router port forward, and the home IP stays private.
- **No Cloudflare proxy or Tunnel.** Spanish ISPs block Cloudflare's IPs, and other shared CDNs, during LaLiga matches. This is the same reason every `enbraile.vip` record is DNS-only (see [External DNS](architecture.md#external-dns)).
- **No Tailscale Funnel.** It serves only `*.ts.net` names, not custom domains. The new APIs need `enbraile.vip`. `showdown` and the `dj` bot, which used it while their clients could live with a `ts.net` URL, moved to `casper` on 2026-12-08 and 2026-12-09, so no app uses Tailscale.

A rented server with its own public IP fills the gap: it terminates HTTPS for the public hostnames, and `tom` dials out to it, so nothing at home listens for inbound traffic.

## Why Pangolin

[Pangolin](https://docs.pangolin.net/) is a self-hosted tunnelled reverse proxy: Pangolin (dashboard and API), Gerbil (WireGuard tunnel manager) and Traefik (the proxy, with Pangolin's Badger auth plugin) in one Docker Compose stack. A site connector on the private side (Newt, or the newer `pangolin-cli`) dials out to Gerbil over WireGuard, and resources map public hostnames to targets behind it; on `tom` they are declared in a blueprint in git ([tom and casper](tom-casper-tunnel.md)). That is exactly the shape needed, with no CDN in the path and certificates issued on the box.

## Why UpCloud in Madrid

**casper runs on UpCloud, zone `es-mad1`, plan `STARTER-1xCPU-2GB`** (owner, 2026-12-07). It was first written for Hetzner Cloud in Helsinki, but no Hetzner location would sell a cost-optimized type, and the cheapest orderable type with 2 vCPU and 4 GB cost about €20 a month. UpCloud's Starter plan with 1 vCPU, 2 GB RAM and 20 GB of Standard storage costs €6 a month in Madrid (price read by the owner in UpCloud's panel), which meets Pangolin's documented minimum, and Madrid is far closer to the users and to `tom` in Spain. The Hetzner project `casper` and the `Hetzner - IaC token` item in `Homelab - Casper` are leftovers from that first version, to delete.

## Layout

`casper` follows `tom`'s split between infrastructure and what runs on it:

| Path | Holds | Deployed by |
|------|-------|-------------|
| `infrastructure/terraform/casper/` | OpenTofu root: server, firewall rules, Cloudflare records, and the host files cloud-init writes (`files/`). | GitHub Actions (`casper.yaml`), applied on merge |
| `apps/casper/` | The Pangolin stack: Compose file, Pangolin, Traefik, CrowdSec and cache config. No secrets. | `casper-sync` on the server, pulling `main` |

`apps/casper/` sits beside `apps/tom/` but Flux never reads it: Flux's `apps` Kustomization points at `apps/tom` only. Its YAML is still formatted by the [format workflow](../../general/reference/ci.md) like the rest of `homelab/`.

## Credentials and the two vaults

- **`casper` reads only its own vault, `Homelab - Casper`** (2026-12-07): the UpCloud API token (`UpCloud - IaC`), a Cloudflare token of its own (`Cloudflare - Casper DNS Token`, Zone:Read and DNS:Edit on `enbraile.vip` only), the B2 state key (`Backblaze - Tofu Casper State`), the state passphrase (`Tofu - Casper State`), and the SSH key (`Casper - SSH Key`, a 1Password SSH Key item whose public key OpenTofu installs and whose private key never leaves 1Password). It never reads `Homelab - Tom`.
- **The Pangolin admin login is not in `Homelab - Casper`** (owner, 2026-12-07). It is the owner's personal credential and lives in the owner's private vault, because the CI service account can read every item in `Homelab - Casper`.
- **`tom` needs none of casper's credentials.** The cluster holds only the site connector's own ID and secret, issued by Pangolin when the site was created, in the `Pangolin - Tom Site` item of the `Homelab - Tom` vault, reaching the connector through an `ExternalSecret` like every other cluster secret (see [tom and casper → Credentials](tom-casper-tunnel.md#credentials)).
- **One source for local runs and CI.** `op.env` holds only `op://` references; locally `op run --env-file=op.env` resolves them with the owner's 1Password login, and in CI with a 1Password service account that can only read `Homelab - Casper`. It is the same trust root as the cluster's (a service account token), so 1Password stays the one place credentials live. The vault name appears only in `op.env`.
- **No secret Pangolin needs crosses OpenTofu or git.** On first start, `casper-render` generates the server secret, the Traefik config token and the CrowdSec bouncer key with `openssl rand` into `/srv/pangolin/secrets/` (mode 0600) and reuses them afterwards. Pangolin reads the server secret through `SERVER_SECRET_FILE`; CrowdSec registers the bouncer from a Compose secret and Traefik's plugin reads it with `crowdsecLapiKeyFile`; the config token is written into `config.yml` and `traefik_config.yml`, which have no file-reference option for it.

## State

- **State on Backblaze B2 through the `s3` backend**, with OpenTofu state and plan encryption (PBKDF2 passphrase, AES-GCM, `enforced`). B2 has no AWS STS, IAM or EC2 metadata API and uses its own region names, so the backend skips the credentials, region, account-ID and metadata checks; it also skips the newer AWS upload checksums (`skip_s3_checksum`), which S3-compatible stores do not all accept. Bucket and region come from the `Backblaze - Tofu Casper State` item through `op.env`; `tofu-init.sh` derives the endpoint from the region (`https://s3.<region>.backblazeb2.com`, Backblaze's documented form) and passes all three to `tofu init`, which stores them in `.terraform/`, so later commands need nothing more.
- **The state bucket, `dloez-homelab-tofu-state`, is the one bucket made by hand** (owner, 2026-12-07; it replaced an earlier hand-made bucket that did not follow the [naming convention](../../general/reference/conventions.md#resource-names)). State cannot live in a bucket that the same code creates, so the B2 bucket and its bucket-restricted key are a documented bootstrap step ([create casper](../how-to/create-casper.md) step 5). Every later bucket is created by IaC in the [sully](sully.md) root, with Backblaze's official `Backblaze/b2` provider.
- **One key per location, restricted by prefix** (owner, 2026-12-07). Each location keeps its state in the shared state bucket under its own prefix (`casper/`, `sully/`) with its own key, restricted to that bucket and that file name prefix, in its own vault; `casper`'s key can neither read nor overwrite another location's state, nor create buckets. `workspace_key_prefix` is set to the location's name so that listing workspaces, which `tofu init` does, stays inside the prefix the key may list. Each location also has its own passphrase. Rotating the key: [change casper](../how-to/change-casper.md#rotate-the-state-key).
- **No state locking** (2026-12-07). OpenTofu's S3 locking needs `If-None-Match` conditional writes, and B2 support for them could not be verified, so `use_lockfile` is off. Instead, CI runs every job in one concurrency group, and the owner does not run `tofu apply` locally while a workflow runs.
- **What state holds:** resource IDs, the IPs, the SSH public key and the `user_data` hash. None is a credential, but state is still kept private, so state is encrypted client-side.

## A server that keeps its data

Pangolin's database, config, certificates, CrowdSec data and generated secrets live on the server's disk at `/srv/pangolin`, covered by UpCloud's backups of that disk. The server is therefore not disposable, and the code makes sure nothing replaces it by accident:

- **`prevent_destroy`** on the server.
- **`ignore_changes = [user_data, login, template[0].storage, template[0].tier]`.** In the `UpCloudLtd/upcloud` provider (v5.50.1 source) the server arguments that force replacement are `zone`, `user_data`, the whole `login` block and the template's `storage`, `tier` and `encrypt`. Changing any of them would otherwise replace the server and its data. `user_data` is read only when a server is created, so cloud-init only installs Docker, the host files and the updater, and every later stack change arrives through `apps/casper/` instead. The SSH key is in `login`, so a new key needs SSH or the console, not a plan.
- **`zone` still forces replacement**, and `prevent_destroy` blocks that plan on purpose: moving zone means a new server, new addresses and a restore.
- **`plan` changes in place.** The provider stops the server, changes the plan and starts it again, a few minutes of downtime (`hot_resize` is off). The disk stays at `disk_size`: it does not grow with the plan, and an UpCloud disk can never shrink, so keep it at the size the smallest acceptable plan includes.
- **The addresses belong to the server** (owner, 2026-12-07). There is no floating IP: OpenTofu never replaces the server, and if it is ever rebuilt, the A and AAAA records follow the new addresses on the same apply.

### Backups

UpCloud's Simple Backup is on with the `dailies` plan, taken at 03:00 (`simple_backup`). From UpCloud's docs (checked 2026-12-07): `dailies` is the Week plan, keeping seven daily backups, for 20% on top of the server plan's price; backups are snapshots taken without stopping the server; restoring onto the original disk overwrites it and needs the server shut down, while cloning a backup makes a new disk; and when a server is deleted or Simple Backup is turned off, its backups become on-demand backups kept until deleted by hand. Not verified: whether Simple Backup is offered on Starter plans (UpCloud's docs do not restrict it by plan), and whether `time` is UTC (the provider documents UTC only for per-storage backup rules).

A snapshot of a running disk is crash-consistent at best. SQLite is designed to survive a crash, but to not depend on that, `casper-db-backup.timer` copies the database every 15 minutes with SQLite's online backup API to `/srv/pangolin/backup/db.sqlite` and checks it with `PRAGMA integrity_check`, so every backup holds a consistent copy at most 15 minutes old. Pangolin's database uses the default rollback journal, not WAL.

## Stack updates are pulled, like Flux

The server's SSH is closed, CI never opens it, and `user_data` is ignored after creation, so CI cannot push a stack change. Instead `casper-sync.timer` runs `casper-sync` every five minutes, as Flux does for `tom`:

1. `git fetch --depth 1` of `main` from the public repository over HTTPS, into a bare repository under `/var/lib/casper-sync`. No credentials live on the box.
2. If the git tree of `apps/casper/` is the one already deployed (or the one last rejected), stop. Commits elsewhere in the repo never touch the server.
3. Check that the tree came through a pull request (see **Trust** below): ask GitHub's API for the last commit that changed `apps/casper/`, fetch it and confirm it holds the same tree, then confirm GitHub links it to a pull request into `main` whose merge commit it is, merged by an account in `/etc/casper-sync/allowed-mergers`, whose head is not in `main`'s history (a squash or rebase merge made by GitHub), and merged no earlier than the release already deployed (kept in `/var/lib/casper-sync/merged-at`). Otherwise the tree is rejected.
4. Export that tree with `git archive` into a temporary directory and rename it into `releases/<tree>`, so a release directory is always complete.
5. Render it into a scratch directory and validate it: `docker compose config` and a YAML parse of every file. Failure rejects the commit.
6. Take a consistent copy of the database (`backup/db-before-<commit>.sqlite`, the last three kept), switch the `current` symlink atomically, and apply the new release in place with `casper-apply` (see **Applying in place** below): it renders the release into `/srv/pangolin` with the stack running, recreates each service whose definition changed on its own with `docker compose up --no-deps --wait`, runs `docker compose up --wait --remove-orphans` without a `down`, then restarts only the services whose config files changed and waits for them to be healthy. A change no rule covers, the first release, or a stack that `pangolin.service` does not report active takes the old path instead: restart `pangolin.service`, which renders `current`, runs `docker compose down` and then `up --wait`.
7. If the stack is not healthy within five minutes, record the tree as rejected, switch `current` back to the previous release and apply it in place the same way; if that fails too, restart `pangolin.service` on the previous release. `merged-at` is written only after a successful deploy, so a rollback leaves it as it was.

Failure cases:

| Case | What happens |
|------|--------------|
| A change not merged through a pull request by an allowed account (a direct push with Flux's deploy key, for example) | Rejected before anything stops, like a bad commit, with the reason in the journal. |
| GitHub's API unreachable or rate-limited | Nothing is deployed and nothing is marked rejected; the next timer run asks again. Unauthenticated calls are limited to 60 an hour per address, and a new tree costs four. |
| A pull request merged with a merge commit, or a rebase merge of several commits | Rejected: a merge commit leaves the pull request's head in `main`'s history, which is what a push of the head would also do, and in a multi-commit rebase the last commit to change `apps/casper/` may not be the one GitHub records as the merge. Squash-merge `apps/casper/` changes. |
| A bad commit (invalid YAML or Compose) | Rejected before anything stops; the running stack is untouched. The tree is remembered and not retried until `main` changes `apps/casper/` again. |
| A commit that starts but is unhealthy within five minutes | Rolled back to the previous release automatically, in place when possible, otherwise by restarting the whole stack. |
| GitHub unreachable | The fetch fails, the unit is marked failed, and the stack keeps running on the last release; the next timer run retries. |
| A partial fetch | Git verifies every object, so a fetch either completes or changes nothing, and a release only appears once fully extracted. |
| An upgrade that migrates the database | Pangolin migrates on start and cannot run on a database migrated by a newer version. If the new version is unhealthy after migrating, the automatic rollback restarts the old version on the migrated database, which may not start. The pre-upgrade copy `db-before-<commit>.sqlite` is the way back, restored by hand (see [restore casper](../how-to/restore-casper.md)). Read the migration notes before merging an upgrade. |
| A change to a host file (`files/`) | Not pulled. It reaches a running server only through `sync-host.sh`, run from the owner's machine with SSH opened (see [change casper](../how-to/change-casper.md)), or with a new server. `sync-host.sh check` reports drift. |

**Applying in place** (owner, 2026-12-08). Restarting `pangolin.service` on every deploy took every app offline for about a minute and dropped every WebSocket, as it did when pull request #75 deployed on 2026-12-08 at 22:30 UTC. `casper-sync` now restarts only what a change needs. `casper-apply` compares the files of the running release with the new one, both kept under `/var/lib/casper-sync/releases`, and maps each changed path to what it costs:

| Change | What `casper-apply` does | What it costs |
|--------|--------------------------|---------------|
| `config/traefik/dynamic_config.yml` | Nothing: Traefik's file provider reloads it | Nothing |
| `config/cache/**` | Restart `cache` | The cached paths answer `502` for about a second |
| `config/config.yml` | Restart `pangolin` | The dashboard, and every request to a Pangolin resource, answers `500` while Pangolin starts (see below); cache hits keep working |
| `config/traefik/traefik_config.yml`, or Traefik's service definition | Restart (or Compose recreates) `traefik` | Every request fails for a few seconds, and every WebSocket drops |
| `config/crowdsec/**` | Restart `crowdsec` | Requests are blocked while AppSec is unreachable, since `crowdsecAppsecUnreachableBlock` is on |
| Another service's definition in `docker-compose.yml` (image, environment, ports) | Recreate that service alone with `up --no-deps`, one service at a time | That service's outage, as in its config row: Pangolin's means `500`s, CrowdSec's blocked requests, Traefik's a few seconds of failures |
| Gerbil's service definition, the `gerbil` section of `config.yml`, a top-level key of `docker-compose.yml`, or any other path | Exit 3: `casper-sync` restarts `pangolin.service` | The whole stack, about a minute |

Why these rules:

- **Not from the bind mounts alone.** Pangolin and Gerbil both mount all of `config/`, so mapping a path to every service that mounts it would restart both for any change. The rules name the service that reads each file; Gerbil reads only its key there, and gets its settings from Pangolin's API when it starts, which is why a change to the `gerbil` section of `config.yml` restarts everything.
- **Gerbil always means the whole stack.** Traefik lives in Gerbil's network namespace (`network_mode: service:gerbil`). Docker Compose 2.34 recreated Traefik with Gerbil cleanly in a local test, but the server's Compose version may differ, and Gerbil owns the published ports and the tunnels, so its restart costs as much as a full one.
- **Unknown means the whole stack.** A path without a rule takes the full restart, so no change is ever left unapplied.
- **Files removed from a release** are deleted from `/srv/pangolin` and mapped like any other change; the full restart path does not delete them.
- **Rendered atomically.** `casper-render` writes each file to a temporary name in the same directory and renames it into place, and leaves unchanged files alone, so Traefik's watcher never reads a half-written `dynamic_config.yml` or the copy that still holds `@@` placeholders. The temporary names end in `.tmp`, which neither nginx's `*.conf` nor CrowdSec's `*.yaml` loads. `dynamic_config.yml` differs on every deploy (it carries `X-Casper-Revision`), which costs nothing.
- **One service at a time, without its dependents.** A plain `docker compose up` that recreates a service first stops the services that depend on it: locally, recreating Pangolin stopped Gerbil and Traefik for 30 seconds, and recreating CrowdSec stopped Traefik for 15. `--no-deps` recreates only the service named, and recreating each changed service in its own call keeps Traefik up while the others wait for their health checks.
- **No double restart.** A service that was recreated is not restarted again for its config.
- **Readiness comes only from Docker's health checks**, through `docker compose up --wait`; nothing calls Traefik's API.

**What happens to Pangolin's routes while Pangolin restarts**, read from the source of Traefik v3.7.20, Pangolin 1.27.2 and Badger v1.8.0 (2026-12-08):

- **Traefik keeps them.** In `pkg/provider/http/http.go`, `updateConfiguration` returns the fetch error before it sends any message, and `Provide` retries with backoff; in `pkg/server/configurationwatcher.go`, `receiveConfigurations` keeps each provider's last configuration until that provider sends a new one. Pangolin's `traefikConfigProvider` answers `500` when it cannot build the configuration, which Traefik treats the same way. Locally, with the HTTP provider's endpoint stopped for 25 seconds, its route answered every request.
- **Badger still fails them.** The `badger` middleware Pangolin adds to every resource router does forward auth (unlike the file provider's, which has `disableForwardAuth: true`): `ServeHTTP` in Badger's `main.go` posts every request to Pangolin's `/api/v1/badger/verify-session` and answers `500` when that fails. So a Pangolin restart is not harmless: every Pangolin resource answers `500` until Pangolin is back. It is still cheaper than a full restart: Traefik, Gerbil and the cache keep running, and a WebSocket already open does not pass through Badger again. Not verified: whether `tom`'s connector keeps its tunnel up while its control connection to Pangolin is down.

Measured locally on 2026-12-08 with the real `casper-sync` deploy code, `casper-apply` and `casper-render` against a Compose project shaped like the stack (Traefik v3.7.20 and the cache's nginx at the same digests, stand-ins for the rest), a request every 100 ms through Traefik:

| Change | Restarted | Failed requests |
|--------|-----------|-----------------|
| `dynamic_config.yml` | Nothing; the new header was served | 0 |
| `cache.conf` | `cache` only | 2 to 3, all on the cached host, over half a second |
| `traefik_config.yml` | `traefik` only | 6 per host over 0.6 s (the real Traefik also loads its plugins on start, so expect longer) |
| `config.yml` | `pangolin` only | 0 (no Badger in the test) |
| The cache's service definition | `cache` recreated | 4, on the cached host |
| Pangolin's, then CrowdSec's service definition | Only that service recreated | 0 |
| Traefik's service definition | `traefik` recreated | 17 per host over 2 s |
| Pangolin's, Traefik's, CrowdSec's and the cache's definitions at once | The four recreated one at a time | 2 per host, 6 on the cached host |
| A path without a rule, or Gerbil's definition | Everything, through the full restart | Every request for about 30 s |
| A broken `cache.conf` | `cache`, then rolled back in place to the previous release | 8, on the cached host; the tree was recorded as rejected and `merged-at` did not change |
| A broken `cache.conf` whose in-place rollback was made to fail | The whole stack, restarted on the previous release | Every request for about 30 s |
| A `cache` config file added, then removed | `cache` only, each time; the removed file was deleted from the stack | 3, on the cached host |

**Trust: only what was merged through a pull request** (owner, 2026-12-08). Pushing to `main` is not enough to change `casper`: Flux's deploy key on `tom` bypasses the `main` ruleset to push image bumps, so without a check, whoever took `tom` could push a Compose file that `casper` runs as root, with the plaintext of every hostname and the tunnel back into `tom`. `casper-sync` therefore deploys a tree only if the last commit that changed `apps/casper/` is the merge commit of a pull request into `main`, and:

- **an account in `/etc/casper-sync/allowed-mergers` merged it** (`files/allowed-mergers`, today only `dloez`);
- **GitHub made the merge commit**: the pull request's head is not in `main`'s history. GitHub also marks a pull request merged when its head is pushed to `main`, and a key holder can get one opened (the [auto-PR workflow](../../general/reference/ci.md) opens one for any `image-automation-*` branch, and anyone can from a fork); how GitHub attributes `merged_by` for a push with a deploy key was not tested, so this check does not depend on it;
- **it was merged no earlier than the deployed release**, so the deploy key, which may also force-push, cannot move `main` back to an older reviewed stack.

Commits that change other paths, such as Flux's bumps of `apps/tom/`, are not looked at. The check uses GitHub's public API without a token, over the same TLS trust as the fetch. What remains is the owner's merge click: a pull request opened by the key holder can look like a routine bump, so read what a pull request touching `apps/casper/` changes before merging it.

GitHub's commit signatures were not enough: every merge is signed by GitHub's web-flow key, but GitHub signs with the same key any commit anyone makes in the web UI of their own fork, and a rebase merge there keeps whatever author the commit claims, so such a commit pushed with the deploy key would pass a "signed by GitHub, authored by the owner" check. GitHub's record of which pull request it merged, by whom and how, cannot be made up that way.

To check a commit without deploying it, run `casper-sync verify [<full commit SHA>]` on the server (default: the tip of `main`); it prints the accepted commit or the reason it was refused.

**Seeing what runs without SSH.** Every dashboard response carries `X-Casper-Revision: <commit>`, set from the deployed release, so `curl -sI https://pangolin.enbraile.vip/ | grep -i x-casper-revision` shows the commit the box runs. If it lags the last commit that touched `apps/casper/`, a deploy was rejected or rolled back, and the journal of `casper-sync.service` says why.

## Deploying from GitHub Actions

`casper.yaml` plans every pull request that touches the OpenTofu root and applies on `main` once it is merged. Details are in the [CI reference](../../general/reference/ci.md#casperyaml--casper-opentofu). The repository is public, which shapes it (2026-12-07):

- **No `pull_request_target`**, so a pull request never runs with secrets on code from a fork. Fork pull requests get no secrets anyway, and the plan job is skipped for them rather than failing.
- **The plan job posts its plan as one pull request comment**, rewritten on each run, and never saves it as an artifact; it is the only job with `pull-requests: write`.
- **The SSH allow-list is never in CI.** `ssh_allowed_cidrs` would carry the owner's home IP; it is `sensitive`, CI always runs with it empty, and opening SSH is a local operation from the owner's machine. A CI apply while SSH is open closes it again.
- **`ssh_public_key` is `sensitive`**, so plans show `(sensitive value)` for it. `op run` also masks every value it resolved from 1Password in the log. `zone` and `plan` are not secret and are committed in `casper.auto.tfvars` (owner, 2026-12-07): a public plan shows them anyway.
- **What a public plan log does show:** the server's public IPv4 and IPv6 (public anyway, they are in DNS), the zone, plan, template and labels, the UpCloud and Cloudflare resource IDs, the Cloudflare zone ID, the firewall rules (without the SSH rule) and the hostnames. None grants access.

## Firewall

UpCloud's Public & Utility firewall is on (`firewall = true`, free on every plan) with one `upcloud_firewall_rules` list, evaluated top-down, for IPv4 and IPv6 alike (2026-12-07):

- **Inbound accepted:** TCP 80 (Let's Encrypt HTTP-01 and the redirect), TCP 443, UDP 51820 (site tunnels) and ICMP, which for IPv6 also carries neighbour discovery and the router advertisements UpCloud's IPv6 relies on. SSH (TCP 22) only from `ssh_allowed_cidrs`, empty by default.
- **Replies the firewall would otherwise drop.** UpCloud documents this firewall as stateless: replies to the server's own TCP connections get through, but replies to its UDP traffic need their own incoming rules. So UDP from source port 53 (DNS), 123 (NTP), 67 (DHCP) and 547 (DHCPv6) is accepted. cloud-init's UpCloud datasource configures IPv4 by DHCP and IPv6 by SLAAC with stateless DHCPv6, which is why those last two are there. Fetching from GitHub, Docker registries and Let's Encrypt is TCP and needs nothing.
- **Then drop everything else inbound, and accept everything outbound.**

UDP 21820 stays closed because Pangolin's docs need it only for Pangolin *clients* relaying to sites, which this setup does not use; Gerbil still binds it inside its container, but Compose does not publish it on the host (2026-12-08), so the firewall is no longer the only thing keeping it closed. HTTP/3 (UDP 443) is off, as in the manual Compose guide. Root login is key-only, with the key from the `Casper - SSH Key` item in the server's `login` block and no password created or delivered.

## Certificates

Traefik issues one Let's Encrypt certificate per hostname over the **HTTP-01** challenge, which is what Pangolin's installer and manual Compose guide set up. `tom` uses DNS-01 instead (see [Ingress and TLS](architecture.md#ingress-and-tls)) because it must not expose an inbound endpoint; casper exposes port 80 anyway, and HTTP-01 means no Cloudflare token ever sits on a public server. The cost is no wildcard certificate, which Pangolin only needs for wildcard resources.

**The ACME account email is `info@dloez.dev`, committed in `apps/casper/config/traefik/traefik_config.yml`** (owner, 2026-12-07). The owner did not want a Let's Encrypt account without a contact, and chose a non-personal address that may be public, so it needs no variable, 1Password field or host file. Let's Encrypt no longer sends expiry emails (ended 2025-06-04) and no longer stores account emails, so expiry is caught by the certificate check in [create casper → Verification](../how-to/create-casper.md#verification). Setting an email also avoids a Traefik v3.7.20 behaviour read from its source: with an empty email it registers a new Let's Encrypt account on every start.

## DNS

- **The Cloudflare provider in the OpenTofu root owns the records** (2026-12-07), not an external-dns `DNSEndpoint` in the cluster: casper must come up while `tom` is being upgraded, and the records point at IPs the same root creates.
- **external-dns does not fight it.** It reads only `DNSEndpoint` objects, never deletes, and only touches names it owns through its `_externaldns.` TXT records. Never declare the same hostname in both places.
- **Always DNS-only** (`proxied = false`), for the LaLiga reason above.
- **A wildcard `*.enbraile.vip`, plus the apex and `pangolin.enbraile.vip`** (owner, 2026-12-08), each with A and AAAA records, so every app hostname resolves to `casper` before its blueprint entry exists and no hostname needs a record of its own. An app with `<role>.<app>` names (today `dj` and `showdown`) also gets records for `<app>.enbraile.vip` and `*.<app>.enbraile.vip`. Why, and what it costs: [tom and casper → DNS](tom-casper-tunnel.md#dns-a-wildcard-to-casper).
- **The Compose network has IPv6 enabled**, as the installer's default does. Without it Docker would answer IPv6 clients through its userland proxy, so Traefik would see the bridge gateway (inside CrowdSec's trusted `172.16.0.0/12`) instead of the client, and the AAAA records would bypass CrowdSec.

## CrowdSec

CrowdSec runs in the stack as Pangolin's installer sets it up with `--crowdsec`: Traefik writes JSON access logs that CrowdSec reads, and the bouncer plugin plus AppSec checks every request on the HTTPS entrypoint. Pangolin's CrowdSec page is a community guide that defers to the installer, so the installer's templates are the reference. Differences, on purpose (2026-12-07):

- **No captcha profile and no bot detection.** The hostnames are APIs called by browsers' `fetch`, Vercel and scripts, which cannot solve a captcha; remediations are 4-hour bans only.
- **No `forwardedHeadersTrustedIPs: 0.0.0.0/0`.** Nothing sits in front of Traefik, so trusting `X-Forwarded-For` from anyone would let a client choose the IP CrowdSec sees.
- **No published metrics port (6060)** and no `-t` command argument, which the image's entrypoint ignores.
- **Fail-closed.** `crowdsecAppsecUnreachableBlock` is kept: if CrowdSec is down, Traefik blocks requests rather than serving them unchecked.
- Access logs rotate daily, seven kept, through `/etc/logrotate.d/pangolin-traefik`.

## Cache

**An nginx cache on `casper` keeps the apps' versioned static files, so they cross the tunnel to `tom` once** (owner, 2026-12-08). Players saw the Showdown client unstyled while each of its files travelled from `tom`'s nginx through the WireGuard tunnel on every page load. The `cache` service in the stack (the official `nginx` image, config in `apps/casper/config/cache/`, store in the named volume `cache`) now answers them from `casper`'s disk.

- **What reaches it.** Two routers in `dynamic_config.yml`, one host each so Traefik never asks Let's Encrypt for a two-name certificate, send `GET` and `HEAD` to the `casper-cache` service (`http://cache:8080`): `casper-cache-pkmn` for `pkmn.enbraile.vip` under `/assets/`, and `casper-cache-showdown` for all of `showdown.enbraile.vip` except `/~~…` and `/replays/`, the two paths the client's nginx passes to pkmn's API. Their explicit priority 200 beats the 100 Pangolin gives each resource router. Everything else, and every other method, goes straight to Pangolin's routers as before.
- **How a miss is filled.** nginx asks Traefik again, at `https://gerbil:443` with the same `Host` and SNI, adding `X-Casper-Cache-Fill: 1`. The cache routers refuse any request carrying that header, so the fill takes Pangolin's router to `tom` instead of looping back; a client that sends the header itself just skips the cache. Traefik's address is a variable with Docker's resolver, so nginx starts while `gerbil` is down and finds it again after a restart. The hop is on the same host's bridge, so the certificate is not verified. The fill drops `Cookie` and `Authorization`, so nothing personal is stored.
- **What is stored.** Only a `200` whose origin sent its own `Cache-Control` allowing it, for as long as that header says: there is no `proxy_cache_valid`, so an answer with no caching header is never stored, and nginx already refuses `private`, `no-cache`, `no-store` and `Set-Cookie`. Today that means pkmn's hashed `/assets/` (a year, immutable) and the Showdown files whose `?hash` the client's build stamped (a day). Pages, `/api/`, errors and redirects are never stored. The client's nginx marks only its own build's `path?hash` pairs cacheable and answers any other query `no-cache`, so during a rolling update an old pod cannot have its file stored under a new version.
- **Two copies per file at most.** The key is host, path and query, plus `gzip` when the client's `Accept-Encoding` names it, and the fill asks the origin for exactly that, so a file has a gzip copy and a plain one whatever string browsers send (`Vary` is ignored for this reason). Traefik's proxy asks for gzip itself when a client sends no `Accept-Encoding` and unzips the answer, so most requests use the gzip copy.
- **Bounded and disposable.** At most 2 GB on disk, and an entry nobody asked for in 30 days is dropped. Stale entries are revalidated with the origin, and served stale if the origin errors. The volume lives on the server's disk but holds nothing to restore: a lost cache only refills.
- **Seeing it work.** Every answer through the cache carries `X-Casper-Cache` (`MISS`, `HIT`, `EXPIRED`, `REVALIDATED`, `STALE` or `UPDATING`); an answer with no such header did not go through it.
- **A hit skips Pangolin.** A cached file is served without Badger and without the resource's rules, which is fine while every resource behind the cache has SSO off and no rules. A resource that turns either on must leave the cache first (remove its router), or its files stay public. CrowdSec still checks every request, since it runs on the entrypoint; the fills come from the stack's own network, which its trusted IPs let through.
- **If the cache is down**, those paths answer `502` while the rest of each site works. Its health check asks a second server that listens on `127.0.0.1:8081` only, so `docker compose up --wait` waits for nginx without touching the proxy path.
- **Why nginx beside Traefik.** Traefik 3.7.20 has no cache middleware, and a cache plugin could reach Pangolin's routers only through Pangolin's `additional_middlewares`, which applies to every router of every resource. A separate cache with routers of its own limits it to the paths named above.
- **The official image, not `nginx-unprivileged`.** `casper-render` writes every stack file root-owned with mode 0600, and only a master process running as root can read them.
- **No fill lock** (owner, 2026-12-08). With `proxy_cache_lock` on, the first miss for a key fills alone so a cold file crosses the tunnel once. But nginx cannot know beforehand that an answer will not be stored, so simultaneous requests for the same uncacheable URL, such as the Showdown page itself, queued up by half a second each, at most five seconds; six at once took 0.01 to 2.5 seconds, measured locally on 2026-12-08. Without the lock, a cold file can cross the tunnel once per simultaneous request until the first fill is stored, a cost paid once per file version.

## Host

- Ubuntu 24.04 LTS, Docker Engine from Docker's own apt repository, and a 2 GB swapfile, since the Starter plan has exactly Pangolin's documented minimum of 2 GB RAM and CrowdSec adds to it (2026-12-07).
- **Unattended upgrades cover security updates and Docker's repository, with automatic reboots at 04:30 UTC** (2026-12-07). `pangolin.service` brings the stack back after a reboot.
- **Docker keeps containers running while it restarts** (`live-restore` in `/etc/docker/daemon.json`, 2026-12-09), so an unattended `docker-ce` upgrade does not take the stack down. The same file caps every container's log at three 10 MB files, so a flood of log lines cannot fill the 20 GB disk; Traefik's own access log is rotated separately by logrotate.
- **Kernel settings** (`/etc/sysctl.d/60-casper.conf`, 2026-12-09): strict reverse-path filtering, no ICMP redirects accepted or sent, no source routing, kernel pointers and `dmesg` hidden from unprivileged users, unprivileged BPF off. IP forwarding, which Docker needs, is left to Docker.
- **sshd is left as it is**: key-only root login and the firewall closing port 22 already cover it. `MaxAuthTries` was considered and rejected, because 1Password's SSH agent offers every key it holds, and a low limit would refuse the right key after a few others.
- **Ubuntu from UpCloud's public template** (`Ubuntu Server 24.04 LTS (Noble Numbat)`), configured by cloud-init through UpCloud's metadata service (`metadata = true`), which cloud-init's UpCloud datasource reads. The disk is 20 GB on the Standard tier, the storage the Starter plan includes, so nothing is billed on top.
- **Pangolin's anonymous telemetry is off** (`app.telemetry.anonymous_usage: false`, owner's choice, 2026-12-07).
- **Pangolin's login is limited to 10 attempts a minute** (`rate_limits.auth`, owner, 2026-12-08), against its default of 500, so the public dashboard's password cannot be guessed at speed. Pangolin takes the client address from the one proxy in front of it (`server.trust_proxy`, default 1), Traefik, which sets `X-Forwarded-For` itself and trusts none from clients. Its general API limit (`rate_limits.global`, 500 a minute) is left at the default.
- **What a stolen admin login can do is cut down** (owner, 2026-12-08): `disable_local_sites` removes sites that target `casper` itself, so no resource can publish a container on its Docker network, such as Traefik's API or CrowdSec's; `disable_basic_wireguard_sites` removes plain WireGuard sites; `disable_user_create_org` keeps any other account from creating organizations (the server admin always can). `tom` connects as a Pangolin site through `pangolin-cli`, which none of these touch. `allow_raw_resources: false` (2026-12-08) limits resources to HTTP and HTTPS; `tom`'s blueprint has no other kind, and it closes the one path the connector's NetworkPolicy leaves open, UDP 53 to in-cluster DNS Services ([tom and casper → The trust boundary](tom-casper-tunnel.md#the-trust-boundary)).
- **The stack's own surface is small** (2026-12-08):
  - **Traefik's API and dashboard listen on `127.0.0.1:8080` only**, the `traefik` entry point inside Gerbil's network namespace, which Traefik shares. Pangolin's installer serves them unauthenticated on every address, reachable from every container on the stack's network. Pangolin does not read them and the deploy waits only on health checks; with SSH open, read them with `docker exec traefik wget -qO- http://127.0.0.1:8080/api/http/routers`.
  - **Every service runs with `no-new-privileges`**, so nothing inside a container gains privileges through a setuid binary.
  - **Gerbil has only `NET_ADMIN`**, to create the WireGuard interface. The host loads the `wireguard` module at boot (`/etc/modules-load.d/wireguard.conf`), so Gerbil does not need `SYS_MODULE` to load it (2026-12-09).
- **The admin account has TOTP**, turned on in the dashboard ([create casper](../how-to/create-casper.md) step 14). Pangolin's Community Edition lets each user turn on 2FA but cannot require it; with signup by invite only there are no other accounts. It stays as the break-glass login if a single sign-on provider is added ([backlog](../../work-in-progress/backlog.md)).
- Images are pinned by tag and digest in `apps/casper/docker-compose.yml`, with the Traefik plugin versions in `traefik_config.yml`, matching what Pangolin's installer for that release ships; the [cache](#cache)'s `nginx` is not part of the installer and is pinned on its own. Traefik has a health check (`traefik healthcheck`) so a deploy waits for it, and so has the cache.

---

Up: [Homelab index](../index.md) · Related: [Create casper](../how-to/create-casper.md), [Change casper](../how-to/change-casper.md), [Restore casper](../how-to/restore-casper.md), [tom and casper](tom-casper-tunnel.md), [Architecture](architecture.md)
