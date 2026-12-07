# casper

Why the homelab has a second location, `casper`, beside the `tom` cluster, and why it is shaped the way it is. `casper` is one Hetzner Cloud server running Pangolin, the public front door for the `enbraile.vip` APIs that run on `tom`. Its infrastructure is the OpenTofu root `infrastructure/terraform/casper/`, its stack is `apps/casper/`, and both deploy from GitHub. To build, change or restore it, see [create casper](../how-to/create-casper.md), [change casper](../how-to/change-casper.md) and [restore casper](../how-to/restore-casper.md).

## Why a VPS front door

The `enbraile` apps are moving their APIs, Postgres and buckets off Vercel, Neon and B2 onto `tom`, and the friends' browsers and Vercel must reach those APIs on `*.enbraile.vip` hostnames. Every other way of getting there is ruled out:

- **The home network is never exposed.** No router port forward, and the home IP stays private.
- **No Cloudflare proxy or Tunnel.** Spanish ISPs block Cloudflare's IPs, and other shared CDNs, during LaLiga matches. This is the same reason every `enbraile.vip` record is DNS-only (see [External DNS](architecture.md#external-dns)).
- **No Tailscale Funnel.** It serves only `*.ts.net` names, not custom domains. `dj` and `showdown` use it today because their clients can live with a `ts.net` URL; the new APIs need `enbraile.vip`.

A rented server with its own public IP fills the gap: it terminates HTTPS for the public hostnames, and `tom` dials out to it, so nothing at home listens for inbound traffic.

## Why Pangolin

[Pangolin](https://docs.pangolin.net/) is a self-hosted tunnelled reverse proxy: Pangolin (dashboard and API), Gerbil (WireGuard tunnel manager) and Traefik (the proxy, with Pangolin's Badger auth plugin) in one Docker Compose stack. A site connector on the private side (Newt, or the newer `pangolin-cli`) dials out to Gerbil over WireGuard, and resources are added in the dashboard by hostname. That is exactly the shape needed, with no CDN in the path and certificates issued on the box.

## Layout

`casper` follows `tom`'s split between infrastructure and what runs on it:

| Path | Holds | Deployed by |
|------|-------|-------------|
| `infrastructure/terraform/casper/` | OpenTofu root: server, primary IPs, firewall, SSH key, Cloudflare records, and the host files cloud-init writes (`files/`). | GitHub Actions (`casper.yaml`), approved per apply |
| `apps/casper/` | The Pangolin stack: Compose file, Pangolin, Traefik and CrowdSec config. No secrets. | `casper-sync` on the server, pulling `main` |

`apps/casper/` sits beside `apps/tom/` but Flux never reads it: Flux's `apps` Kustomization points at `apps/tom` only. Its YAML is still formatted by the [format workflow](../../general/reference/ci.md) like the rest of `homelab/`.

## Credentials and the two vaults

- **`casper` reads only its own vault, `Homelab - Casper`** (2026-12-07): the Hetzner token (`Hetzner - IaC token`), a Cloudflare token of its own (`Cloudflare - Casper DNS Token`, Zone:Read and DNS:Edit on `enbraile.vip` only), the B2 state key (`Backblaze - Tofu State`), the state passphrase (`Tofu - Casper State`), the SSH key (`Casper - SSH Key`, a 1Password SSH Key item whose public key OpenTofu installs and whose private key never leaves 1Password), and the Pangolin admin login (`Pangolin - Casper Admin`). It never reads `Homelab - Tom`.
- **`tom` needs none of casper's credentials.** The only thing the cluster will hold is the site connector's own ID and secret, issued by Pangolin when the site is created. They belong in the `Homelab - Tom` vault and reach the connector through an `ExternalSecret`, like every other cluster secret (see [Secret flow](architecture.md#secret-flow)). That is the next step, not part of this one.
- **One source for local runs and CI.** `op.env` holds only `op://` references; locally `op run --env-file=op.env` resolves them with the owner's 1Password login, and in CI with a 1Password service account that can only read `Homelab - Casper`. It is the same trust root as the cluster's (a service account token), so 1Password stays the one place credentials live. The vault name appears only in `op.env`.
- **No secret Pangolin needs crosses OpenTofu or git.** On first start, `casper-render` generates the server secret, the Traefik config token and the CrowdSec bouncer key with `openssl rand` into `/srv/pangolin/secrets/` (mode 0600) and reuses them afterwards. Pangolin reads the server secret through `SERVER_SECRET_FILE`; CrowdSec registers the bouncer from a Compose secret and Traefik's plugin reads it with `crowdsecLapiKeyFile`; the config token is written into `config.yml` and `traefik_config.yml`, which have no file-reference option for it.

## State

- **State on Backblaze B2 through the `s3` backend**, with OpenTofu state and plan encryption (PBKDF2 passphrase, AES-GCM, `enforced`). B2 has no AWS STS, IAM or EC2 metadata API and uses its own region names, so the backend skips the credentials, region, account-ID and metadata checks; it also skips the newer AWS upload checksums (`skip_s3_checksum`), which S3-compatible stores do not all accept. Bucket and region come from the `Backblaze - Tofu State` item through `op.env`; `tofu-init.sh` derives the endpoint from the region (`https://s3.<region>.backblazeb2.com`, Backblaze's documented form) and passes all three to `tofu init`, which stores them in `.terraform/`, so later commands need nothing more.
- **The state bucket is the one bucket made by hand** (owner, 2026-12-07). State cannot live in a bucket that the same code creates, so the B2 bucket and its bucket-restricted key are a documented bootstrap step ([create casper](../how-to/create-casper.md) step 5). Every later bucket (backups of `tom`'s volumes and databases, and the like) must be created by IaC, with Backblaze's official `Backblaze/b2` provider (v0.15.0, released 2026-12-02): its `b2_bucket` resource calls `b2_create_bucket`, which needs an application key with the `writeBuckets` capability. That is a separate key from the state key, which is restricted to the state bucket and cannot create buckets. Tracked in the [backlog](../../work-in-progress/backlog.md).
- **No state locking** (2026-12-07). OpenTofu's S3 locking needs `If-None-Match` conditional writes, and B2 support for them could not be verified, so `use_lockfile` is off. Instead, CI runs every job in one concurrency group, and the owner does not run `tofu apply` locally while a workflow runs.
- **What state holds:** resource IDs, the IPs, the SSH public key and the `user_data` hash. None is a credential, but state is still kept private, so state is encrypted client-side.

## A server that keeps its data

Pangolin's database, config, certificates, CrowdSec data and generated secrets live on the server's root disk at `/srv/pangolin`, because Hetzner backs up root disks but not volumes (2026-12-07). The server is therefore not disposable, and the code makes sure nothing replaces it by accident:

- **`prevent_destroy`, delete protection and rebuild protection** on the server, and on the standalone primary IPv4 and IPv6, which outlive any server.
- **`ignore_changes = [user_data, image, ssh_keys]`.** Those are the server arguments the hcloud provider marks `ForceNew` besides `location`; changing any of them would otherwise replace the server and its data. `user_data` is read only when a server is created, so cloud-init only installs Docker, the host files and the updater, and every later stack change arrives through `apps/casper/` instead.
- **`server_type` changes in place.** The provider powers the server off, changes the type and boots it again, a few minutes of downtime. `keep_disk = true` keeps the disk at its original size, so the type can be lowered again later (a disk can never shrink).
- **`location` still forces replacement**, and `prevent_destroy` blocks that plan on purpose: moving location means a new server, new IPs and a restore.

### Backups

Hetzner Backups are on (`backups = true`). From Hetzner's docs (checked 2026-12-07): seven daily backups are kept per server, the oldest dropped first; Hetzner picks the time and it cannot be chosen; a backup copies the whole disk of the running server; backups are deleted with the server, so one must be converted to a snapshot first to outlive it; and they cost a flat 20% of the server's price according to the billing FAQ, which dates from 2020 and could not be confirmed against a current price list.

Hetzner does not guarantee consistency for a backup of a running server and recommends powering off. SQLite is designed to survive a crash, so a point-in-time disk image should open, but Hetzner does not say its image is point-in-time. To not depend on that, `casper-db-backup.timer` copies the database every 15 minutes with SQLite's online backup API to `/srv/pangolin/backup/db.sqlite` and checks it with `PRAGMA integrity_check`, so every Hetzner backup holds a consistent copy at most 15 minutes old. Pangolin's database uses the default rollback journal, not WAL.

## Stack updates are pulled, like Flux

The server's SSH is closed, CI never opens it, and `user_data` is ignored after creation, so CI cannot push a stack change. Instead `casper-sync.timer` runs `casper-sync` every five minutes, as Flux does for `tom`:

1. `git fetch --depth 1` of `main` from the public repository over HTTPS, into a bare repository under `/var/lib/casper-sync`. No credentials live on the box.
2. If the git tree of `apps/casper/` is the one already deployed (or the one last rejected), stop. Commits elsewhere in the repo never touch the server.
3. Export that tree with `git archive` into a temporary directory and rename it into `releases/<tree>`, so a release directory is always complete.
4. Render it into a scratch directory and validate it: `docker compose config` and a YAML parse of every file. Failure rejects the commit.
5. Take a consistent copy of the database (`backup/db-before-<commit>.sqlite`, the last three kept), switch the `current` symlink atomically, and restart `pangolin.service`, which renders `current` into `/srv/pangolin` and runs `docker compose up --wait`, so it succeeds only when every service with a health check is healthy.
6. If the restart fails, switch `current` back to the previous release and restart again.

Failure cases:

| Case | What happens |
|------|--------------|
| A bad commit (invalid YAML or Compose) | Rejected before anything stops; the running stack is untouched. The tree is remembered and not retried until `main` changes `apps/casper/` again. |
| A commit that starts but is unhealthy within five minutes | Rolled back to the previous release automatically. |
| GitHub unreachable | The fetch fails, the unit is marked failed, and the stack keeps running on the last release; the next timer run retries. |
| A partial fetch | Git verifies every object, so a fetch either completes or changes nothing, and a release only appears once fully extracted. |
| An upgrade that migrates the database | Pangolin migrates on start and cannot run on a database migrated by a newer version. If the new version is unhealthy after migrating, the automatic rollback restarts the old version on the migrated database, which may not start. The pre-upgrade copy `db-before-<commit>.sqlite` is the way back, restored by hand (see [restore casper](../how-to/restore-casper.md)). Read the migration notes before merging an upgrade. |
| A change to a host file (`files/`) | Not pulled. It reaches a running server only through `sync-host.sh`, run from the owner's machine with SSH opened (see [change casper](../how-to/change-casper.md)), or with a new server. `sync-host.sh check` reports drift. |

**Trust.** The server runs whatever is in `apps/casper/` on `main`, as `tom` runs whatever is in `apps/tom/`. Anyone who can push to `main` can change it, which today means the owner, and Flux on `tom`, whose deploy key pushes the dj and showdown image bumps straight to `main`. Fetching is HTTPS from github.com with certificate verification and no other check; signed-commit verification would be the next step if that ever is not enough.

**Seeing what runs without SSH.** Every dashboard response carries `X-Casper-Revision: <commit>`, set from the deployed release, so `curl -sI https://pangolin.enbraile.vip/ | grep -i x-casper-revision` shows the commit the box runs. If it lags the last commit that touched `apps/casper/`, a deploy was rejected or rolled back, and the journal of `casper-sync.service` says why.

## Deploying from GitHub Actions

`casper.yaml` plans every pull request that touches the OpenTofu root and applies on `main` after approval. Details are in the [CI reference](../../general/reference/ci.md#casperyaml--casper-opentofu). The repository is public, which shapes it (2026-12-07):

- **No `pull_request_target`**, so a pull request never runs with secrets on code from a fork. Fork pull requests get no secrets anyway, and the plan job is skipped for them rather than failing.
- **Plans stay in the job log**, never in a pull request comment or artifact.
- **The SSH allow-list is never in CI.** `ssh_allowed_cidrs` would carry the owner's home IP; it is `sensitive`, CI always runs with it empty, and opening SSH is a local operation from the owner's machine. A CI apply while SSH is open closes it again.
- **`ssh_public_key` is `sensitive`**, so plans show `(sensitive value)` for it. `op run` also masks every value it resolved from 1Password in the log. `server_type` is not secret and is committed in `casper.auto.tfvars` (owner, 2026-12-07): a public plan shows it anyway.
- **What a public plan log does show:** the server's public IPv4 and IPv6 (public anyway, they are in DNS), the server type, location, image and labels, the Hetzner and Cloudflare resource IDs, the Cloudflare zone ID, the firewall rules (without the SSH rule) and the hostnames. None grants access.

## Firewall

The `hcloud_firewall` admits only what Pangolin documents for sites: TCP 80 (Let's Encrypt HTTP-01 and the redirect), TCP 443, UDP 51820 (site tunnels), and ICMP. UDP 21820 stays closed because the docs need it only for Pangolin *clients* relaying to sites, which this setup does not use; Gerbil still binds it inside the box. HTTP/3 (UDP 443) is off, as in the manual Compose guide. SSH is closed unless opened from the owner's machine; root login is key-only.

## Certificates

Traefik issues one Let's Encrypt certificate per hostname over the **HTTP-01** challenge, which is what Pangolin's installer and manual Compose guide set up. `tom` uses DNS-01 instead (see [Ingress and TLS](architecture.md#ingress-and-tls)) because it must not expose an inbound endpoint; casper exposes port 80 anyway, and HTTP-01 means no Cloudflare token ever sits on a public server. The cost is no wildcard certificate, which Pangolin only needs for wildcard resources.

**The ACME account email is `info@dloez.dev`, committed in `apps/casper/config/traefik/traefik_config.yml`** (owner, 2026-12-07). The owner did not want a Let's Encrypt account without a contact, and chose a non-personal address that may be public, so it needs no variable, 1Password field or host file. Let's Encrypt no longer sends expiry emails (ended 2025-06-04) and no longer stores account emails, so expiry is caught by the certificate check in [create casper → Verification](../how-to/create-casper.md#verification). Setting an email also avoids a Traefik v3.7.20 behaviour read from its source: with an empty email it registers a new Let's Encrypt account on every start.

## DNS

- **The Cloudflare provider in the OpenTofu root owns the records** (2026-12-07), not an external-dns `DNSEndpoint` in the cluster: casper must come up while `tom` is being upgraded, and the records point at IPs the same root creates.
- **external-dns does not fight it.** It reads only `DNSEndpoint` objects, never deletes, and only touches names it owns through its `_externaldns.` TXT records. Never declare the same hostname in both places.
- **Always DNS-only** (`proxied = false`), for the LaLiga reason above.
- `pangolin.enbraile.vip` gets A and AAAA records; each app hostname is one entry in `local.app_hostnames` in `dns.tf`, so adding one is a reviewed pull request.
- **The Compose network has IPv6 enabled**, as the installer's default does. Without it Docker would answer IPv6 clients through its userland proxy, so Traefik would see the bridge gateway (inside CrowdSec's trusted `172.16.0.0/12`) instead of the client, and the AAAA records would bypass CrowdSec.

## CrowdSec

CrowdSec runs in the stack as Pangolin's installer sets it up with `--crowdsec`: Traefik writes JSON access logs that CrowdSec reads, and the bouncer plugin plus AppSec checks every request on the HTTPS entrypoint. Pangolin's CrowdSec page is a community guide that defers to the installer, so the installer's templates are the reference. Differences, on purpose (2026-12-07):

- **No captcha profile and no bot detection.** The hostnames are APIs called by browsers' `fetch`, Vercel and scripts, which cannot solve a captcha; remediations are 4-hour bans only.
- **No `forwardedHeadersTrustedIPs: 0.0.0.0/0`.** Nothing sits in front of Traefik, so trusting `X-Forwarded-For` from anyone would let a client choose the IP CrowdSec sees.
- **No published metrics port (6060)** and no `-t` command argument, which the image's entrypoint ignores.
- **Fail-closed.** `crowdsecAppsecUnreachableBlock` is kept: if CrowdSec is down, Traefik blocks requests rather than serving them unchecked.
- Access logs rotate daily, seven kept, through `/etc/logrotate.d/pangolin-traefik`.

## Host

- Ubuntu 24.04 LTS, Docker Engine from Docker's own apt repository, and a 2 GB swapfile, since the smallest suitable types have exactly Pangolin's documented minimum of 2 GB RAM and CrowdSec adds to it (2026-12-07).
- **Unattended upgrades cover security updates and Docker's repository, with automatic reboots at 04:30 UTC** (2026-12-07). `pangolin.service` brings the stack back after a reboot.
- **x86, by the owner's choice** (2026-12-07), not Hetzner's Arm types. **`server_type` has no default:** availability cannot be checked without an API token, and on 2026-12-07 the Console offered no cost-optimized (CX/CAX) type at all, the cheapest orderable one costing about €6 a month. The owner picks the smallest x86 type the Console offers in the location with at least 1 vCPU and 2 GB RAM, and commits it in `casper.auto.tfvars`, the one tracked tfvars file.
- **Pangolin's anonymous telemetry is off** (`app.telemetry.anonymous_usage: false`, owner's choice, 2026-12-07).
- Images are pinned by tag and digest in `apps/casper/docker-compose.yml`, with the Traefik plugin versions in `traefik_config.yml`, matching what Pangolin's installer for that release ships. Traefik has a health check (`traefik healthcheck`) so a deploy waits for it.

---

Up: [Homelab index](../index.md) · Related: [Create casper](../how-to/create-casper.md), [Change casper](../how-to/change-casper.md), [Restore casper](../how-to/restore-casper.md), [Architecture](architecture.md)
