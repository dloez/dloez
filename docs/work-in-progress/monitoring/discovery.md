# Monitoring: discovery

Decisions behind monitoring the homelab, settled with the owner on 2026-12-08 and 09. Tasks: [tasks.md](tasks.md).

## Goal

One self-hosted place to see the whole homelab: `tom`'s nodes and workloads (host metrics included), both `casper` servers, `sully`, the home line, and what the homelab costs, with 7 days of metrics and logs. Done when every target below reports into the monitoring server, each area has a Perses dashboard, the public request path is visible layer by layer (Traefik → CrowdSec → Pangolin → the app) with a per-country view, and alerts reach the owner.

## Backend

- **Q: Hosted or self-hosted?** A: Self-hosted on a VPS (owner, 2026-12-09). Grafana Cloud's free tier was the first choice (2026-12-08) and was dropped. Why: measured on 2026-12-08, `tom` alone would produce about 47k raw active series against Free's 10k, and its about 78 containers would use about 57k container-hours a month against Free's 37,944. Pro would cost between about $65 and $275 a month unfiltered, depending on whether Kubernetes Monitoring's container-hours cover its series, which Grafana's docs leave open. A VPS costs $10 and has no caps. The `tujito` location named for the Grafana Cloud stack was never created, so there is nothing of it to remove.
- **Q: Which stack?** A: VictoriaMetrics (metrics), VictoriaLogs (logs), vmalert and Alertmanager (alerts), Perses (dashboards) (owner, 2026-12-09). Why: lighter than Grafana and much lighter than SigNoz, whose ClickHouse wants about 8 GB of RAM. VictoriaLogs has a native Perses plugin (Perses v0.53.0-beta.2 and later), and vmalert runs LogsQL rules against it. Rejected: Grafana (heavier, though it has Geomap), SigNoz (heavy, OpenTelemetry-first, thin Kubernetes infra views), OpenObserve, Beszel (hosts only), Netdata.
- **Q: Retention?** A: 7 days for metrics and logs (owner, 2026-12-09).

## Sizing

Measured on the live cluster on 2026-12-08, from one 24-hour sample:

| What | Volume | 7 days on disk |
|------|--------|----------------|
| Metrics, unfiltered, 60s scrape | about 47k series: cAdvisor 17.2k, kubelet 4.8k, Longhorn 3.3k, Flux 3.2k, Traefik 0.25k measured; node-exporter about 3k, kube-state-metrics about 6k, control plane about 7.5k, Alloy about 1.5k estimated | about 200–500 MB, plus about 100 MB of index |
| Logs (pods without Blocky's query lines, events, Talos) | about 20 MB/day raw | about 15–30 MB; allow 150 MB |

RAM is about 0.5–0.7 GB for VictoriaMetrics and VictoriaLogs together. Casper's servers add little to that.

## Placement and the server

- **Q: Where does it run?** A: A second Vultr server in `casper`'s OpenTofu root, named `monitoring` (owner, 2026-12-09). It shares `casper`'s vault, state, CI and pull-based deploys, and has its own firewall and disk, so a monitoring fault cannot take down the public front door. Rejected: adding the stack to `casper`'s server, which is 1 vCPU and 2 GB and already runs Pangolin, CrowdSec and Blocky; a location of its own (`tujito`).
- **Q: Size and backups?** A: `vc2-1c-2gb` in `mad` ($10 a month), Vultr backups off (owner, 2026-12-09). Why: its data is at most a week of history, and its config and dashboards are in git, so a rebuild loses only history.
- **Q: Its stack?** A: A Compose stack in git, pulled from `main` by its own `casper-sync`, as `casper`'s is. `casper-sync` takes the stack's dir, path and unit per server from `/etc/casper-sync/settings` ([casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server)).

## Interfaces

- **Q: How do senders reach it?** A: `casper`'s two servers talk over a Vultr VPC (private, free). `tom` pushes over HTTPS to vmauth at `ingest.monitoring.dloez.dev`, which checks a bearer token per sender, and Vultr's firewall allows that port only from `home_ipv4` (the variable `casper`'s resolver rules already use) (owner, 2026-12-09). Rejected: a WireGuard tunnel (one more thing to run), routing through Pangolin (it would couple monitoring to the thing it monitors).
- **Q: How does the owner reach the UIs?** A: A Pangolin resource on `casper`, `monitoring.dloez.dev`, with Pangolin's SSO on (owner, 2026-12-09). Pangolin reaches Perses through a `pangolin-cli` connector on the monitoring server, a second site named `casper` after its location (owner, 2026-12-09), keeping `disable_local_sites: true`; `dloez.dev` is Pangolin's `domain2` (owner, 2026-12-09, after Pangolin 1.27.2's source showed targets need a site and names need a verified base domain). The connector's target is the read-only UI router `vmauth-ui`, which serves Perses at `/`, VictoriaLogs' UI at `/logs/` and vmui at `/metrics/` (owner, 2026-12-10). The monitoring server publishes no UI itself. Trade-off accepted: when `casper`'s Pangolin is down, the UIs are unreachable too.

## Signals and targets

- **Metrics on `tom`:** node-exporter (both nodes, `controlplane1` included through a toleration for its `NoSchedule` taint), kubelet and cAdvisor, kube-state-metrics, Longhorn, Flux, the control plane (etcd, scheduler, controller-manager), Traefik and Blocky (owner, 2026-12-08).
- **Logs on `tom`:** pod logs, Kubernetes events, Talos node logs (owner, 2026-12-08).
- **Blocky's per-query log lines are dropped** in Alloy, and its other lines kept (owner, 2026-12-08). Why: they are the household's browsing history. This was decided for Grafana Cloud; the owner may revisit it now that the data stays on a server of the homelab's own.
- **The rest of the homelab:** both `casper` servers (host, containers, Traefik and CrowdSec metrics, access logs), `sully` (bucket sizes and the newest Longhorn backup's age), the monitoring server itself with an external dead-man's switch, and the home router and line (owner, 2026-12-09); and every public app, probed from the monitoring server through its public name (owner, 2026-12-10). Router SNMP was dropped: the ZTE F8648P's stock firmware has no SNMP agent, and the ping and HTTP probes are enough (owner, 2026-12-09).
- **Billing:** Vultr's pending charges and balance, and an estimated B2 storage cost from bytes per bucket (owner, 2026-12-09). Out: Cloudflare (free plans) and fixed subscriptions (1Password, domains).
- **Traces:** out; no app emits them.

## The request funnel and the geo view

- **What it shows:** how many requests reach `casper`, how many Traefik's CrowdSec bouncer and AppSec block, how many Pangolin refuses (the Spain-only rule and others), and how many reach each app (owner, 2026-12-09).
- **Pangolin exposes no metrics** (its docs, read 2026-12-09), so the funnel is built from:
  - Traefik's Prometheus metrics, which need `addRoutersLabels: true` for per-router counts
  - CrowdSec's (`cs_appsec_block_total`, `cs_active_decisions`; its port 6060 stays unpublished, and Alloy scrapes it over the Compose network)
  - Traefik's JSON access logs, which `casper` already writes for CrowdSec, shipped to VictoriaLogs; Pangolin's refusals show there as statuses.
- **Countries:** from the access logs, with the GeoLite2 Country database `casper-geoip` already downloads.
- **Q: The map?** A: Perses has no map panel (perses/plugins, read 2026-12-09). A world-map panel plugin of our own, built in CI (owner, 2026-12-09), colouring each country by the share of its requests not served by an app, and a per-country table split into served by an app, refused by Pangolin and other; the per-country bar charts were dropped as redundant (owner, 2026-12-10). Definitions: [casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server). Rejected: a Grafana just for Geomap.

## Collection

- **Grafana Alloy everywhere.** On `tom` it comes from Grafana's official `k8s-monitoring` Helm chart (v4.x), not a hand-written config (owner, 2026-12-08: don't reinvent the wheel). Its Prometheus destination writes to vmauth, and its Loki destination to VictoriaLogs' Loki push endpoint (`/insert/loki/api/v1/push`). On the `casper` servers Alloy is a container in each stack.
- **No filtering for cost.** The chart's default allow-lists are turned off and everything is kept at a 60s scrape, since 7 days of it is about 1 GB. Unused series may still be dropped later for clarity.
- **Chart facts (read 2026-12-09, v4.6.2):**
  - The control plane comes from `clusterMetrics.controlPlane` (scheduler on 10259, controller-manager on 10257, found by pod label), etcd from the `etcd` integration.
  - Longhorn, Flux, Traefik and Blocky are not integrations; they are scraped through `annotationAutodiscovery` (`k8s.grafana.com/scrape`, `…/metrics.portNumber`, and so on), so no Prometheus Operator CRDs are installed.
  - Pod-log stages go in `podLogsViaLoki.extraLogProcessingStages`.
  - `nodeLogs` reads only journald, which Talos does not have. Talos node logs need no receiver, though: since Talos 1.12 they are files under the node's `/var/log`, which `alloy-logs` tails (checked 2026-12-09, [architecture → Monitoring](../../homelab/explanation/architecture.md#monitoring)).
  - The chart installs the Alloy CRD through `alloy-operator`.
- **Checked 2026-12-09:** VictoriaLogs v1.55.0 accepts Alloy v1.22.0's `loki.write` protobuf push ([architecture → Monitoring](../../homelab/explanation/architecture.md#monitoring)).
- **Checked 2026-12-09 (chart 4.6.3):** a destination reads its credentials from an existing Secret (`secret.create: false`), and every image the chart runs has an arm64 build ([architecture → Monitoring](../../homelab/explanation/architecture.md#monitoring)).
- **Checked 2026-12-09:** the scheduler and controller-manager do need a Talos patch to bind beyond localhost, and etcd one for a metrics listener ([architecture → Monitoring](../../homelab/explanation/architecture.md#monitoring)).

## On `tom`

- **Reconcile stage:** the config stage, where external-dns ran until 2026-12-09, for the same reason: the chart needs a secret that only exists once the config stage's `ClusterSecretStore` has synced, and the controllers stage's `wait: true` would deadlock on it ([architecture → Monitoring](../../homelab/explanation/architecture.md#monitoring)).
- **Namespace:** `monitoring`, labelled `privileged` like `longhorn-system`, for node-exporter's host mounts and the log readers' host paths.
- **Secrets:** an `ExternalSecret` from an item in `Homelab - Tom` named under [1Password names](../../general/reference/conventions.md#1password-names). The ingest token is created on the monitoring server's side and copied once by the owner, as `sully`'s consumer keys are.

## Credentials for billing and sully

- **Read-only only.** Vultr: a service user whose one policy allows only `account.billing.Read`, its key allowlisted to the monitoring server's addresses (owner, 2026-12-09), since a full key could delete both servers. B2: a key with only `listBuckets` and `listFiles` over every bucket, the one consumer key not restricted to a bucket (owner, 2026-12-09), created by OpenTofu as a `b2_application_key` in `sully`'s root, never by hand (owner, 2026-12-09, and the rule in `homelab/CLAUDE.md`), whose secret the owner copies from `sully`'s sensitive outputs into `casper`'s vault.

## Alerts

- **Last** (owner, 2026-12-09). vmalert and Alertmanager, a curated set (node down, disk over 85%, memory pressure, crash-looping, Longhorn degraded or faulted, PVC almost full, no data from a target), and a heartbeat to an external dead-man's switch so that the monitoring server's own death is noticed.
- **Where they go:** a Discord channel of their own, and they replaced Flux's own Discord notifications (owner, 2026-12-09). The set grew on 2026-12-10 (certificates, backups, public `5xx`, public apps down, the home line, the secondary resolver); the current list is in [casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server).

## Out of scope

- Grafana and Grafana Cloud.
- Traces.
- Cloudflare and fixed-subscription costs.
- Backups of the monitoring server.
- Long-term retention.

## Verification

- **Gate:** the root `CLAUDE.md` checks table: `tofu fmt`/`validate` for `casper`, shellcheck for its scripts, `docker compose … config --quiet` for each stack, prettier and markers for `homelab/**/*.yaml`.
- **Only the owner can check:**
  - anything on the live cluster (`flux get kustomizations`)
  - anything on the servers
  - anything in the Perses UI
  - applying Talos machine-config patches (`talosctl`)

## References

- `CLAUDE.md`, `homelab/CLAUDE.md`
- `docs/homelab/explanation/architecture.md` (reconcile chain, secret flow, External DNS, Blocky)
- `docs/homelab/explanation/casper.md` (Vultr, firewall, stack updates, dashboard name, CrowdSec, GeoIP)
- `docs/homelab/explanation/sully.md`
- `docs/general/reference/conventions.md` (resource names, 1Password names)
- `homelab/clusters/tom/platform.yaml`, `homelab/infrastructure/platform/controllers/longhorn.yaml`
- `homelab/infrastructure/terraform/casper/` (`vultr.tf`, `dns.tf`, `main.tf`, `files/casper-sync.sh`), `homelab/infrastructure/talos/tom/*.patch.yaml`
- External, read 2026-12-08 and 09:
  - github.com/grafana/k8s-monitoring-helm (chart v4.6.2 and its feature READMEs)
  - grafana.com/pricing and the Kubernetes Monitoring pricing docs
  - docs.victoriametrics.com/victorialogs (data ingestion, vmalert, Perses)
  - github.com/perses/plugins
  - docs.crowdsec.net (Prometheus)
  - Traefik's metrics reference
  - docs.pangolin.net
