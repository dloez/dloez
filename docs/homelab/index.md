# Homelab

GitOps Kubernetes homelab: bare Talos nodes reconciled to a git-declared desired state by Flux CD. One cluster today — **tom** — named after the owner's cat, plus one VPS location, **casper**, that is the public front door for `tom`'s `enbraile.vip` APIs, and one storage location, **sully**, the Backblaze B2 account that holds `tom`'s backups.

## The tom cluster

- **Topology:** one control plane + one worker.
  - `controlplane1.tom` — `192.168.1.10`
  - `worker1.tom` — `192.168.1.11`
- **OS:** Talos Linux 1.14 (immutable, API-driven). Talos ships no CM5 image, so the [yama6a community build](https://github.com/yama6a/talos-raspberry-pi5/releases) is used (tracks upstream Talos, bundles `iscsi-tools` for Longhorn). Both nodes run build `v1.14.5-5` (`ghcr.io/yama6a/talos-raspberry-pi5@sha256:1d76b4126ff19c7ac63fc1b9411133e8c18b861e55e9df5d4c9e9edece0253f7`), upgraded 2026-12-07.
- **Kubernetes:** 1.37.2. Managed by Talos, not Flux: upgrade with `talosctl upgrade-k8s` after the Talos upgrade.
- **Hardware:** 2× Raspberry Pi CM5 on 2× [Compute Blades](https://computeblade.com/) with TPM (secure boot) and RTC.
- **Stack:** Talos + Flux CD + Kustomize + Helm.

## The casper VPS

- **What:** one Vultr server, running Pangolin (with Gerbil, Traefik, CrowdSec and an nginx cache for static files) as the public front door for the `enbraile.vip` API hostnames, with its dashboard at `pangolin.dloez.dev`; `tom` dials out to it over WireGuard from the `pangolin` site connector, and the public hostnames are declared in a blueprint in git, answer only Spain and are rate-limited per client address. See [tom and casper](explanation/tom-casper-tunnel.md).
- **Location:** Vultr region `mad` (Madrid), plan `vc2-1c-2gb`, since 2026-12-09; its public IPv4 and IPv6 belong to the server.
- **OS:** Ubuntu 24.04 LTS with Docker Engine; Pangolin's data on the server's disk at `/srv/pangolin`, with Vultr's daily automatic backups on.
- **Deploy:** infrastructure by OpenTofu from GitHub Actions (`infrastructure/terraform/casper/`), the stack pulled from `main` by `casper-sync` on the server (`apps/casper/`). See [casper](explanation/casper.md).
- **The monitoring server:** a second Vultr server in the same root, `monitoring`, running VictoriaMetrics and VictoriaLogs (7 days) behind vmauth at `ingest.monitoring.dloez.dev`, which only the home IPv4 can reach, and Perses for dashboards, reached at `monitoring.dloez.dev` through Pangolin with SSO; its stack is `apps/casper-monitoring/`, with its own Alloy for its host and containers and for probes of every public app from outside, a heartbeat to an external dead-man's switch, an exporter of `sully`'s bucket sizes and newest backup that also reads Vultr's charges for a Costs dashboard, and vmalert and Alertmanager, which send a curated set of alerts to a Discord channel of their own. `tom` sends it host and Kubernetes metrics, pod logs (without Blocky's query lines), Kubernetes events, Talos node logs and probes of the home router and line ([architecture → Monitoring](explanation/architecture.md#monitoring)). See [casper → The monitoring server](explanation/casper.md#the-monitoring-server).

## The sully location

- **What:** the owner's Backblaze B2 account. Every bucket except OpenTofu's hand-made state bucket is created by its root; the first, `dloez-tom-backups`, holds Longhorn backups of `tom`'s volumes.
- **Deploy:** OpenTofu from GitHub Actions (`infrastructure/terraform/sully/`), reading only the `Homelab - Sully` vault. See [sully](explanation/sully.md).

## GitOps model

- Flux watches this repo and reconciles the cluster to match `homelab/`; nothing is applied by hand after bootstrap.
- Cluster entrypoint: `homelab/clusters/tom/` — the `--path` given to `flux bootstrap`.
- Reconciliation is ordered by Flux `Kustomization` `dependsOn`: `infra-platform-crds` → `infra-platform-controllers` → `infra-platform-configs` → `apps`. See [architecture](explanation/architecture.md) for why.
- Container image bumps arrive as CI-opened PRs, not hand edits — see the image-automation lifecycle in [architecture](explanation/architecture.md).

## Directory layout

| Path | Holds |
|------|-------|
| `clusters/tom/` | Flux entrypoint: the `Kustomization` chain (`platform.yaml`, `apps.yaml`), image automation, and the `flux-system/` bootstrap output (its `kustomization.yaml` patches the controllers to be scraped). |
| `infrastructure/platform/crds/` | Cluster CRDs applied first: Gateway API + Traefik gateway RBAC. |
| `infrastructure/platform/controllers/` | Helm-installed operators: external-secrets, cert-manager, MetalLB, Traefik, Longhorn. |
| `infrastructure/platform/config/` | Cluster-scoped config the controllers consume: 1Password store, Cloudflare issuer, MetalLB pools, Traefik service, the `*.dloez.dev` catch-all gateway, Longhorn storage + gateway; the `k8s-monitoring` chart, which sends `tom`'s metrics and logs to the monitoring server; and the admission policy that refuses older `enbraile` images. |
| `infrastructure/terraform/casper/` | OpenTofu root for `casper` (Vultr): servers (`pangolin` and `monitoring`), their VPC, firewall rules, Cloudflare records, the host files cloud-init writes (`files/`), `op.env` and `sync-host.sh`. Applied by GitHub Actions. |
| `infrastructure/terraform/sully/` | OpenTofu root for `sully` (Backblaze B2): the buckets and their consumers' keys, `op.env` and `tofu-init.sh`. Applied by GitHub Actions. |
| `infrastructure/talos/tom/` | Talos machine config — only `*.patch.yaml` inputs are committed; secrets and generated node configs are gitignored. |
| `apps/casper/` | `casper`'s Pangolin stack (Compose, Pangolin, Traefik, CrowdSec and cache config). Not read by Flux; pulled by `casper-sync` on the server. |
| `apps/casper-monitoring/` | The monitoring server's stack (Compose, Caddy, vmauth, Alloy and Perses config, Perses dashboards in `perses/`, the source of our own Perses plugins in `perses-plugins/` and their CI-built archives in `config/perses/plugins/`, the heartbeat, the sully exporter, which also reads Vultr's billing, and the alert rules and Alertmanager config). Not read by Flux; pulled by `casper-sync` on that server. |
| `apps/tom/` | Workloads: `blocky` (the LAN's DNS server and ad blocker, with `blocky-ui`, its web UI at `blocky-ui.dloez.dev` for pausing the filter), `dj` (the friends' Discord music bot at `bot.dj.enbraile.vip` and its web panel at `dj.enbraile.vip`, both through `casper`) and `showdown` (their private Pokémon Showdown server at `server.showdown.enbraile.vip` and its client at `showdown.enbraile.vip`, both through `casper`), both from the `enbraile` repo, `home` (the `enbraile` root site and sign-in API at `enbraile.vip`) and `pkmn` (the `enbraile` pkmn site's API and frontend at `pkmn.enbraile.vip`), both public through `casper`, and `pangolin` (the site connector to `casper` and its blueprint). |

## Documents

| Document | Type | Covers |
|----------|------|--------|
| [Architecture](explanation/architecture.md) | Explanation | The reconcile ordering, secret flow, ingress/cert model, image automation, monitoring, and storage — and why each is shaped that way. |
| [Talos upgrades](explanation/talos-upgrades.md) | Explanation | Why upgrades target proven releases, and why a failed CM5 upgrade cannot fall back by itself (2026-12-07 incident). |
| [Bootstrap the cluster](how-to/bootstrap-cluster.md) | How-to | Bring `tom` up from bare Talos nodes to a reconciling Flux install. |
| [Upgrade Talos](how-to/upgrade-talos.md) | How-to | Move both nodes to a newer yama6a build, worker first. |
| [Change a node's Talos config](how-to/change-talos-config.md) | How-to | Regenerate the node configs from the patches (1.13 contract), dry-run and apply them. |
| [Recover a failed Talos upgrade](how-to/recover-failed-talos-upgrade.md) | How-to | Restore an unbootable node's previous build offline, keeping its config and etcd. |
| [casper](explanation/casper.md) | Explanation | Why `casper` exists, its layout, credentials, backups, pull-based stack deploys and public CI. |
| [Create casper](how-to/create-casper.md) | How-to | Build `casper` from nothing and hand it to GitHub Actions; add the monitoring server, its external heartbeat, its view of `sully`, its cost figures and its Discord alerts. |
| [Change casper](how-to/change-casper.md) | How-to | Change the stack, the infrastructure or the host files, and upgrade Pangolin. |
| [Restore casper](how-to/restore-casper.md) | How-to | Restore from a Vultr backup or a database copy, or rebuild from a backup or from nothing. |
| [tom and casper](explanation/tom-casper-tunnel.md) | Explanation | How `tom` reaches `casper`: the connector, the hand-made site, credentials, the blueprint, Spain only, the rate limits, DNS and the trust boundary. |
| [Connect tom to casper](how-to/connect-tom-to-casper.md) | How-to | One-time setup: create the site, store its credentials, roll out the connector and the test hostname. |
| [Expose a service through casper](how-to/expose-service-through-casper.md) | How-to | Add or remove a public hostname: blueprint entry, the names the wildcard does not cover, verification. |
| [sully](explanation/sully.md) | Explanation | Why B2 is a location of its own, its buckets, vaults, state and cost. |
| [Create sully](how-to/create-sully.md) | How-to | Create `sully`'s vault, keys and CI, and apply its buckets. |
| [Test a restore](how-to/test-tom-restore.md) | How-to | Restore a Longhorn backup from `sully` next to the original, check the data, clean up. |
| [Dictionary](reference/dictionary.md) | Reference | Terms, hostnames, IPs, and naming conventions used across the homelab. |

---

Up: [Documentation index](../index.md)
