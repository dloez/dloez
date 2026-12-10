# Change casper

Change `casper` once it exists: the Pangolin stack (image versions, Pangolin, Traefik, CrowdSec or cache config), the infrastructure (DNS hostnames, server plan, firewall), or the host files cloud-init wrote. For why changes flow this way, see [casper](../explanation/casper.md#stack-updates-are-pulled-like-flux).

| What changes | Where | How it reaches the server |
|--------------|-------|---------------------------|
| Stack: Compose, images, Pangolin/Traefik/CrowdSec/cache config, the ACME account email | `homelab/apps/casper/` | `casper-sync` pulls `main` within about five minutes |
| The monitoring server's stack: Compose, images, Caddy, both vmauths (ingest and the UI router), VictoriaMetrics, Alloy and Perses config, Perses' datasources and dashboards, its Pangolin site's blueprint, the heartbeat, the sully exporter (which also reads Vultr's billing), the alert rules and Alertmanager's routing | `homelab/apps/casper-monitoring/` | Its own `casper-sync` pulls `main` within about five minutes ([Change the monitoring stack](#change-the-monitoring-stack)) |
| Infrastructure: hostnames, server plans, firewalls, the VPC | `homelab/infrastructure/terraform/casper/*.tf`, `casper.auto.tfvars` | GitHub Actions plans the pull request and applies on `main` after the merge |
| Host files: `casper-sync` and its settings, `casper-apply`, `casper-render`, `casper-geoip`, units, apt, sshd, logrotate | `homelab/infrastructure/terraform/casper/files/`, and `local.sync_settings` in `main.tf` (the monitoring server's: `local.monitoring_managed_files` and `local.monitoring_sync_settings` in `monitoring.tf`) | `sync-host.sh` from the owner's machine with SSH open, or a new server |
| Traefik's ACME token | 1Password item `Cloudflare - Casper DNS Token` (OpenTofu's token, reused) | `sync-host.sh` from the owner's machine with SSH open ([Place or rotate the ACME token](#place-or-rotate-the-acme-token)) |

## Prerequisites

- The `otofu` and `otofu_init` wrappers from [create casper](create-casper.md), for the local steps.

## Change the stack

1. Edit `homelab/apps/casper/` on a branch and open a pull request. Nothing in it may be secret; the placeholders `@@TRAEFIK_CONFIG_TOKEN@@` and `@@CASPER_REVISION@@` are filled in on the server.
2. Check it locally the way the server will: `docker compose -f homelab/apps/casper/docker-compose.yml config --quiet` fails only on a broken file (the missing `secrets/` files are fine).
3. **Squash-merge** it. `casper-sync` deploys only a pull request that GitHub squash- or rebase-merged, merged by an account in `homelab/infrastructure/terraform/casper/files/allowed-mergers` ([casper → Trust](../explanation/casper.md#stack-updates-are-pulled-like-flux)); a merge commit is rejected. Within about five minutes `casper-sync` validates the new tree, copies the database, applies it in place (restarting only the services the change needs) and waits for the stack to be healthy, or rolls back. What each kind of change costs, from nothing for `dynamic_config.yml` to a full restart for Gerbil or a path without a rule, is in [casper → Applying in place](../explanation/casper.md#stack-updates-are-pulled-like-flux); a change that restarts Traefik or the whole stack drops every WebSocket, so merge those when nobody is connected.
4. Confirm the server runs the merge commit: `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision`. If it still shows the previous commit after ten minutes, the change was rejected (not merged through a pull request by an account in `files/allowed-mergers`, or invalid) or rolled back; open SSH and read `journalctl -u casper-sync`. A commit GitHub does not yet link to its pull request is not rejected but asked about again for 15 minutes ([casper → Stack updates](../explanation/casper.md#stack-updates-are-pulled-like-flux)). A rejected tree is not retried until `main` changes `apps/casper/` again; to retry the same tree after fixing the cause (for example a new name in `allowed-mergers`), delete `/var/lib/casper-sync/rejected`. `casper-sync verify` prints whether the tip of `main` would pass the pull-request check, without deploying.

## Change the monitoring stack

1. Edit `homelab/apps/casper-monitoring/` on a branch and open a pull request. Nothing in it may be secret; the placeholders `@@INGEST_TOKEN_TOM@@` and `@@INGEST_TOKEN_CASPER@@` in `config/vmauth/auth.yml` are filled in on the server. A new sender needs its name added to `senders` in `files/monitoring-render.sh` (a host file, below) and a user with its placeholder in `auth.yml`, in that order.
   A Perses plugin of our own is changed in its source under `perses-plugins/`, with its version bumped in `package.json` and the archive name in the Compose file's mount changed to match. Do not build or commit the archive: the `Perses plugins` workflow checks and builds it on the pull request and commits `config/perses/plugins/<Name>-<version>.tar.gz` to the branch, so pull before pushing more ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)).
   A dashboard is a Perses `Dashboard` resource in project `homelab`, one YAML file in `perses/dashboards/`, using the global datasources `victoriametrics` and `victorialogs`. A new dashboard also gets a row in `perses/dashboards/start-here.yaml`, the starting page. Perses' UI is read-only, so a dashboard drafted in another Perses has to be exported as YAML and committed; there is no saving from the server's UI.
2. Check it: `docker compose -f homelab/apps/casper-monitoring/docker-compose.yml config --quiet`, and `npx prettier@3 --check` on the changed YAML (the format workflow formats only `*.yaml`). For a change under `perses/`, lint it from the repo root with the pinned image's `percli` against the plugins that image ships and our own archives in `config/perses/plugins/` (the version is the one in the Compose file):

   ```sh
   IMG=docker.io/persesdev/perses:v0.55.1
   P=$(mktemp -d); cid=$(docker create $IMG)
   docker cp $cid:/etc/perses/plugins-archive - | tar -x -C "$P"; docker rm $cid
   cp homelab/apps/casper-monitoring/config/perses/plugins/*.tar.gz "$P/plugins-archive/"
   for a in "$P"/plugins-archive/*.tar.gz; do d="$P/plugins/$(basename "$a" .tar.gz)"; mkdir -p "$d"; tar -xzf "$a" -C "$d"; done
   docker run --rm --user "$(id -u)" -v "$P/plugins:/plugins" -v "$PWD/homelab/apps/casper-monitoring/perses:/res:ro" --entrypoint /bin/percli $IMG lint -d /res --plugin.path /plugins
   ```

   It prints `your resources look good`.

   An alert rule is a vmalert rule in `config/vmalert/metrics.yaml` (MetricsQL, against VictoriaMetrics) or `config/vmalert/logs.yaml` (LogsQL, against VictoriaLogs); routing to Discord is `config/alertmanager/alertmanager.yaml`. For a change to either, check it from the repo root with the pinned images (the versions are the ones in the Compose file); each vmalert run ends without a `fatal` line, and `amtool` prints `SUCCESS`:

   ```sh
   C=$PWD/homelab/apps/casper-monitoring/config
   docker run --rm -v "$C/vmalert:/r:ro" docker.io/victoriametrics/vmalert:v1.158.0 -dryRun -rule=/r/metrics.yaml
   docker run --rm -v "$C/vmalert:/r:ro" docker.io/victoriametrics/vmalert:v1.158.0 -dryRun -rule=/r/logs.yaml -rule.defaultRuleType=vlogs
   docker run --rm -v "$C/alertmanager:/a:ro" --entrypoint /bin/amtool docker.io/prom/alertmanager:v0.35.1 check-config /a/alertmanager.yaml
   ```

3. **Squash-merge** it, as for `apps/casper/`. The monitoring server has no `casper-apply`, so every deploy restarts the whole stack: ingest is down for under a minute, and senders retry. A dashboard change deploys the same way: Perses provisions `perses/` again when it restarts.
4. Check from home that ingest still answers `401` without a token ([create casper → Create the monitoring server](create-casper.md#create-the-monitoring-server), Verification). If it does not after ten minutes, open SSH and read `journalctl -u casper-sync` on the monitoring server.
5. For a dashboard change, look at it at `https://monitoring.dloez.dev`, behind Pangolin's login ([create casper → Reach Perses through Pangolin](create-casper.md#reach-perses-through-pangolin)). When Pangolin or the site is down, with SSH open ([Open SSH temporarily](create-casper.md#open-ssh-temporarily)) tunnel to Perses' address on the `monitoring` network and open `http://localhost:8080`:

   ```sh
   MON=$(otofu output -raw monitoring_ipv4)   # in homelab/infrastructure/terraform/casper
   PERSES=$(ssh root@$MON "docker inspect -f '{{(index .NetworkSettings.Networks \"monitoring\").IPAddress}}' perses")
   ssh -N -L 8080:$PERSES:8080 root@$MON
   ```

   The project `Homelab` lists the dashboard, and its panels draw data. On the self-health dashboard, the panels counting log lines stay empty until a sender ships logs.

## Explore logs and metrics

Dig into logs and metrics ad hoc, outside the dashboards, with the backends' own UIs on the dashboards' name, behind the same Pangolin login ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). Nothing to deploy: this is how to use them. The `★ Start here` dashboard, listed on Perses' home page, links both with a starter query filled in.

1. **Logs:** open `https://monitoring.dloez.dev/logs/`, which lands on VictoriaLogs' UI at `/logs/vmui/`. Pick the time range at the top, type a LogsQL query, and run it; the left sidebar lists stream fields and their values, and the bar chart groups hits by a field. `casper`'s access log is `job:traefik-access`, one field per Traefik JSON key (`DownstreamStatus`, `ClientHost`, `RouterName`, `RequestHost`, `country`…). Errors by status, then by client:

   ```logsql
   job:traefik-access | stats by (DownstreamStatus) count() hits | sort by (hits desc)
   job:traefik-access DownstreamStatus:>=400 | stats by (ClientHost) count() hits | sort by (hits desc) | limit 20
   job:traefik-access DownstreamStatus:>=400 ClientHost:"<an address from the last query>" | fields _time, RequestHost, RouterName, DownstreamStatus
   ```

2. **Metrics:** open `https://monitoring.dloez.dev/metrics/`, which lands on vmui at `/metrics/vmui/`. Query tabs, Explore (metrics by job and instance), Cardinality, and Top and Active queries work; the vmalert pages do not.

Only reads pass through: a write, an import, an insert or an admin call under these paths answers Perses' `404` or `405` and never reaches VictoriaMetrics or VictoriaLogs. `/logs` and `/metrics` work with or without the trailing slash.

## Upgrade Pangolin, Gerbil, Traefik, CrowdSec or the cache

1. Read the release notes of the target [Pangolin release](https://github.com/fosrl/pangolin/releases) and its `server/setup/migrationNotes/` for config changes. Database migrations run on start and cannot be undone.
2. Take the versions the installer of that release uses: Traefik in `install/config/docker-compose.yml`, the CrowdSec bouncer plugin in `install/config/crowdsec/traefik_config.yml`, and the newest [Gerbil](https://github.com/fosrl/gerbil/releases) and [Badger](https://github.com/fosrl/badger/releases) releases.
3. Resolve each image's multi-arch digest:

   ```sh
   docker buildx imagetools inspect docker.io/fosrl/pangolin:<version> --format '{{json .Manifest.Digest}}'
   ```

   The cache's `nginx` is not in the installer: take a stable `docker.io/library/nginx:<version>-alpine` tag and resolve its digest the same way.

4. Update the `image:` lines (tag and digest) in `homelab/apps/casper/docker-compose.yml`, the plugin versions in `config/traefik/traefik_config.yml`, and anything the migration notes require, then follow [Change the stack](#change-the-stack). `casper-sync` keeps the database as it was before the upgrade in `/srv/pangolin/backup/db-before-<commit>.sqlite`; if the new version migrated the database and then failed, restore that copy as in [restore casper](restore-casper.md#restore-the-database-from-a-pre-upgrade-copy).

## Change the infrastructure

1. Edit the `.tf` files on a branch and open a pull request. App hostnames need no change here: the wildcard record already covers them ([expose a service through casper](expose-service-through-casper.md)). The `Casper OpenTofu` workflow formats, validates and plans it; read the plan in its pull request comment. Merging applies it.
2. Merge. The workflow plans again on `main` and applies.
3. **Server plan (resize).** Change `plan` in `casper.auto.tfvars` in the same kind of pull request, to a plan `https://api.vultr.com/v2/plans` lists in `mad`. The plan must show `vultr_instance.pangolin` updated **in place**. How long the resize takes, and whether Vultr allows a smaller plan, is not checked: expect downtime and resize only upward.
4. A plan that wants to **replace or destroy** the server fails on `prevent_destroy`. That is the guard working: find out why before touching the lifecycle block. Changing `region` is the one way to get there on purpose. `hostname` is in `ignore_changes`, so a new one reaches only a new server ([Rename the Pangolin server's hostname](#rename-the-pangolin-servers-hostname)).

## Change a host file

Host files are written by cloud-init only when a server is created, and `user_data` changes are ignored afterwards, so a merged change to `files/` does not reach the running server by itself.

1. Merge the change and let the workflow apply it (it updates the `managed_files` output, nothing else).
2. Open SSH from this machine ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)).
3. See what differs, then push it; `apply` writes the files, applies the kernel settings (`sysctl --system`), loads `wireguard`, reloads Docker so `live-restore` is on, then restarts it (the containers keep running; the log limits are read only at start), reloads systemd, enables the timers (`casper-db-backup`, `casper-sync`, `casper-geoip`), and restarts the stack, so the recreated containers get the log limits; that restart fetches the GeoLite2 databases if they are not there yet ([casper → GeoIP](../explanation/casper.md#geoip)). It takes the whole stack down for about a minute and drops every WebSocket, so run it when nobody is connected. On WSL, prefix both with `SSH=ssh.exe` ([create casper → Log in over SSH](create-casper.md#log-in-over-ssh)):

   ```sh
   op run --env-file=op.env -- ./sync-host.sh check
   op run --env-file=op.env -- ./sync-host.sh apply
   ```

   For the monitoring server, name it first: `./sync-host.sh monitoring check` and `./sync-host.sh monitoring apply` (the server defaults to `pangolin`). There `apply` writes its files, applies the kernel settings, restarts Docker, reloads systemd, enables `casper-sync.timer` and `monitoring.service`, and restarts `monitoring.service`; it places no ACME token and needs no `CLOUDFLARE_API_TOKEN`.

4. Close SSH with `otofu apply`.

A stack change in `apps/casper/` that needs a host-file change, such as a Compose file reading a variable `casper-render` writes into `/srv/pangolin/.env`, goes in a second pull request, merged only after `sync-host.sh check` prints `server matches the repo`: `casper-sync` deploys `main` within five minutes of a merge, with whatever host files the server has, and an old `casper-render` writes no `.env`, so Blocky would publish port 53 on `127.0.0.1` only and the LAN's secondary resolver would stop answering.

`casper-sync` stops at once if `/etc/casper-sync/settings` is missing or lacks `subdir`, `stack` or `unit`. `sync-host.sh` writes files in path order, so `/etc/casper-sync/settings` lands before `/usr/local/sbin/casper-sync` and a timer run in between still finds it.

`sync-host.sh` also places Traefik's ACME token whenever it differs from 1Password, so it needs the item to exist and the 1Password CLI signed in ([Place or rotate the ACME token](#place-or-rotate-the-acme-token)). When only the token differed, `apply` restarts Traefik alone.

`sync-host.sh check` is also the drift check: it exits 1 and lists every host file, and the token's path, that differs from the repo or from `CLOUDFLARE_API_TOKEN`. It does not cover what cloud-init did besides writing files (packages, the Docker apt source, swap, the hostname); those only change with a new server.

## Rename the Pangolin server's hostname

Once, after the change that named the Pangolin server after its role (2026-12-09; [casper → Why Vultr in Madrid](../explanation/casper.md#why-vultr-in-madrid)). `hostname` forces a new server in `vultr/vultr` v2.34.0, so OpenTofu ignores it and the running server keeps `casper` until it is renamed on the box. A rebuilt server gets `pangolin` from cloud-init and needs none of this.

1. **Check the apply.** The change's `Casper OpenTofu` plan must show the server and its firewall group moved to `vultr_instance.pangolin` and `vultr_firewall_group.pangolin`, in-place updates only (the label, the firewall group's description and the tags) and 0 to destroy. Merge it and let the workflow apply.
2. **Open SSH** from this machine ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)).
3. **Rename it**, and change the old name to the new one in `/etc/hosts` if it is there (check first with `ssh root@$(otofu output -raw ipv4) grep -n casper /etc/hosts`):

   ```sh
   ssh root@$(otofu output -raw ipv4) "hostnamectl set-hostname pangolin && sed -i 's/\<casper\>/pangolin/g' /etc/hosts; hostname; cat /etc/hosts"
   ```

   cloud-init's per-boot hostname module leaves it alone afterwards: when the system's hostname differs from the one it last set (`/var/lib/cloud/data/previous-hostname`), it assumes the owner changed it and writes nothing (`update_hostname` in `cloudinit/distros/__init__.py`, read at cloud-init 24.4). Not verified on the box across a reboot.

4. **Close SSH** with `otofu apply`.

## Place or rotate the ACME token

Traefik's `letsencrypt-dns` resolver issues the wildcard certificates with OpenTofu's Cloudflare token, `Cloudflare - Casper DNS Token`, which `op.env` resolves as `CLOUDFLARE_API_TOKEN` ([casper → Credentials](../explanation/casper.md#credentials-and-the-two-vaults), [casper → Certificates](../explanation/casper.md#certificates)). Do this once after creating `casper` or rebuilding it without a backup, and every time that token is rotated: CI reads the item directly, but `casper` keeps its own copy. Until the token is on the box, unknown names get Traefik's default certificate and everything else works.

1. **When rotating**, first put the new token in the `password` field of `Cloudflare - Casper DNS Token` in `Homelab - Casper`, and keep the old token valid in Cloudflare until step 4 passes.
2. **Open SSH** from this machine ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)).
3. **Place it.** `check` lists `/srv/pangolin/secrets/acme/cloudflare_dns_token` when the box's copy is missing or differs; `apply` writes it (mode 0600, never echoed) and restarts Traefik, which then orders any wildcard it lacks:

   ```sh
   op run --env-file=op.env -- ./sync-host.sh check
   op run --env-file=op.env -- ./sync-host.sh apply
   ```

4. **Check the wildcards** within a few minutes ([Verification](#verification)). If they did not issue, read `docker compose logs traefik | grep -i letsencrypt-dns` on the box: `some credentials information are missing` means the file is empty or missing, and an authentication error from Cloudflare means the token on the box is not a valid one (revoked or rotated without this procedure).
5. **Close SSH** with `otofu apply`. When rotating, revoke the old token in Cloudflare only now, once both CI and `casper` use the new one.

## Add a wildcard certificate for an app with role names

A wildcard certificate covers one label, so each app with `<role>.<app>` names needs its own `*.<app>.enbraile.vip` in the wildcard list, for unknown names under it to get a 404 with a valid certificate and for its new role names to ride the wildcard instead of HTTP-01.

1. **First give the app its own records**: it must be in `local.apps_with_subnames` in `homelab/infrastructure/terraform/casper/dns.tf`, applied ([expose a service through casper → Add a `<role>.<app>` name](expose-service-through-casper.md#add-a-roleapp-name)). Each order writes a TXT record at `_acme-challenge.<app>.enbraile.vip`, which without those records would take `<app>.enbraile.vip` and every name below it out of the DNS wildcard while the challenge runs ([casper → Certificates](../explanation/casper.md#certificates)).
2. In `homelab/apps/casper/config/traefik/dynamic_config.yml`, add `- main: '*.<app>.enbraile.vip'` to the `tls.domains` of the router `unknown-name`. That list is the one place the wildcards are named; keep it in step with the apps in `local.apps_with_subnames` in `homelab/infrastructure/terraform/casper/dns.tf`.
3. Open the pull request and squash-merge it like any [stack change](#change-the-stack). `dynamic_config.yml` reloads without a restart, and Traefik orders the new certificate at once.
4. Check it: `echo | openssl s_client -connect casper-check.<app>.enbraile.vip:443 -servername casper-check.<app>.enbraile.vip 2>/dev/null | openssl x509 -noout -ext subjectAltName` shows `DNS:*.<app>.enbraile.vip`.

## Rotate the state key

Replace the B2 key in `Backblaze - Tofu Casper State`, for example before it leaks or when its owner changes ([casper → State](../explanation/casper.md#state)). Nothing else changes: the bucket, the state and the passphrase stay.

1. In Backblaze, **Application Keys** → **Add a New Application Key**: **Name of Key** `dloez-casper-tofu-state`, **Allow access to Bucket(s)** the state bucket, **Type of Access** **Read and Write**, **File name prefix** `casper/`, **Duration** empty. Keep the page open.
2. In `Homelab - Casper`, edit `Backblaze - Tofu Casper State`: replace `b2-key-id` and `b2-application-key` with the new `keyID` and `applicationKey`. Leave `b2-bucket` and `b2-region` as they are.
3. Check the new key works before removing the old one:

    ```sh
    rm -rf .terraform
    otofu_init
    otofu plan
    ```

    It must initialise and plan no changes.
4. Re-run the latest `Casper OpenTofu` workflow on `main`; its plan job must also plan no changes.
5. In Backblaze, delete the old key.

## Verification

- `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` shows the last commit that touched `homelab/apps/casper/`.
- The latest `Casper OpenTofu` run on `main` succeeded, and a manual re-run plans no changes.
- After renaming the Pangolin server's hostname, Vultr's console lists `dloez-casper-pangolin-server`, `ssh root@$(otofu output -raw ipv4) hostname` prints `pangolin` (SSH open), and `curl -sSI https://pangolin.dloez.dev/` still answers.
- After a host-file change or placing the ACME token, `op run --env-file=op.env -- ./sync-host.sh check` prints `server matches the repo`.
- An unknown name answers `404` under a wildcard certificate, through the catch-all router: `curl -sI https://casper-check.enbraile.vip/` shows `HTTP/2 404` and an `x-casper-revision` header, and `echo | openssl s_client -connect casper-check.enbraile.vip:443 -servername casper-check.enbraile.vip 2>/dev/null | openssl x509 -noout -subject -issuer -ext subjectAltName` shows an issuer of Let's Encrypt and the names `DNS:enbraile.vip, DNS:*.enbraile.vip` (the subject, if Let's Encrypt still sets one, is `CN = enbraile.vip`). Run the same for `casper-check.<app>.enbraile.vip` for each app in the wildcard list (today `dj` and `showdown`).

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Create casper](create-casper.md), [Restore casper](restore-casper.md)
