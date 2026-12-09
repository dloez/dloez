# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Stand up the monitoring server with authenticated ingest

A second Vultr server, `monitoring`, in `casper`'s root, running VictoriaMetrics, VictoriaLogs and vmauth from a Compose stack its own `casper-sync` pulls. `ingest.monitoring.dloez.dev` accepts writes with a bearer token, from the home IPv4 only ([discovery → Placement](discovery.md#placement-and-the-server), [Interfaces](discovery.md#interfaces)). `casper-sync` already reads its stack from `/etc/casper-sync/settings`.

**Do:**
- [ ] Add the `monitoring` instance (`vc2-1c-2gb`, `mad`, backups off, same `prevent_destroy`/`ignore_changes` guard as `casper`'s), its own firewall group (TCP 443 only from `home_ipv4`; port 80 open if HTTP-01 is chosen, since TLS-ALPN-01 cannot pass a home-only 443; SSH from `ssh_allowed_cidrs`; ICMP), a Vultr VPC both servers join, and the `ingest.monitoring.dloez.dev` A/AAAA records in `dloez.dev`. Verify in the vultr 2.34.0 provider that adding `vpc_ids` to the existing `vultr_instance.casper` updates in place (a replacement fails on `prevent_destroy`), and whether a running server needs its private interface configured by hand; document that as a human step if so.
- [ ] Give the monitoring server its own `managed_files` (its settings: `homelab/apps/casper-monitoring`, its stack dir and unit; its own `casper-render`; no `casper-db-backup` or `casper-apply`), its own cloud-init `runcmd`, and make `sync-host.sh` take the server to act on, keeping `casper`'s ACME token step to `casper`.
- [ ] Add the stack `homelab/apps/casper-monitoring/`: VictoriaMetrics and VictoriaLogs (7-day retention, data under `/srv/monitoring`, ports unpublished), vmauth in front with one bearer token per sender and `401` without one, and TLS for the ingest name (open-source vmauth does no ACME, so check its docs and put a terminator in front if needed). The tokens are generated on the server by its `casper-render`, never in git; document where the owner reads one to copy it.
- [ ] Document the server in `casper.md`, `create-casper.md`/`change-casper.md`, the dictionary and `docs/homelab/index.md`; add the stack's compose check to root `CLAUDE.md`'s checks table; extend `homelab/CLAUDE.md`'s `apps/casper/` rule (no secrets, squash-merge only) to `apps/casper-monitoring/`.

**Acceptance:**
- Claude-run: `tofu fmt -check -recursive homelab/infrastructure/terraform` and `tofu init -backend=false && tofu validate` in `casper`; casper shellcheck; `docker compose -f homelab/apps/casper-monitoring/docker-compose.yml config --quiet`.
- Human-run: the `Casper OpenTofu` plan updates `vultr_instance.casper` in place and creates the rest; after the apply, from home `curl -s -H "Authorization: Bearer <token>" https://ingest.monitoring.dloez.dev/api/v1/import/prometheus -d 'monitoring_smoke 1'` succeeds and `…/api/v1/query?query=monitoring_smoke` returns it; without the token the answer is `401`; from a phone on mobile data the name does not connect; `casper`'s Pangolin keeps serving throughout. Also, for the landed per-server settings: `sync-host.sh check` lists `/etc/casper-sync/settings`, and a squash-merged `apps/casper/` change still deploys in place.
- Reuse: `vultr.tf`'s firewall locals and instance guard, `files/cloud-init.yaml.tftpl`, `casper-sync`/`casper-render`, `/etc/casper-sync/settings`.
- Neighbors: `casper`'s own instance and stack.
- Forbidden: a secret or token in git; a UI port open to the internet; Vultr backups on; a second OpenTofu root.

**Touches:** `homelab/infrastructure/terraform/casper/`, `homelab/apps/casper-monitoring/`, `docs/homelab/`, `CLAUDE.md`, `homelab/CLAUDE.md`

## Reach Perses through Pangolin at monitoring.dloez.dev

Perses runs on the monitoring server with VictoriaMetrics and VictoriaLogs as datasources, and the owner reaches it, and vmui, through a Pangolin resource with SSO on ([discovery → Interfaces](discovery.md#interfaces)).

**Do:**
- [ ] First verify, from Pangolin 1.27.2's source or docs, that a resource can target a VPC address without a site connector and can use a `dloez.dev` name while the resource domain is `enbraile.vip`. If either fails, stop and add a `**Needs the author:**` entry above this one with the alternatives.
- [ ] Add Perses (file-provisioned datasources, dashboards from `homelab/apps/casper-monitoring/perses/`) and a dashboard showing VictoriaMetrics' and VictoriaLogs' own health.
- [ ] Add the Pangolin resource with SSO on and its DNS record.

**Acceptance:**
- Claude-run: the gate; `percli lint` (or `percli dac build`) on the dashboards dir passes.
- Human-run: opening `https://monitoring.dloez.dev` from mobile data asks for the Pangolin login, then shows Perses with the self-health dashboard drawing data; the monitoring server's firewall still has no public UI port.
- Reuse: the blueprint/resource pattern in [expose a service through casper](../../homelab/how-to/expose-service-through-casper.md).
- Neighbors: the `pangolin.dloez.dev` dashboard name handling in `casper.md`.
- Forbidden: Perses' native login as the only gate; a UI port on the public interface.

**Touches:** `homelab/apps/casper-monitoring/`, `homelab/apps/casper/`, `homelab/apps/tom/pangolin.yaml`, `homelab/infrastructure/terraform/casper/dns.tf`, `docs/homelab/`
**After:** Stand up the monitoring server with authenticated ingest

## Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

The `k8s-monitoring` chart on `tom` sends node-exporter, kubelet, cAdvisor and kube-state-metrics, unfiltered at 60s, to vmauth ([discovery → Collection](discovery.md#collection), [On tom](discovery.md#on-tom)).

**Do:**
- [ ] Verify first: a destination can read credentials from an existing Secret; every image the chart deploys has an arm64 build.
- [ ] Add `homelab/infrastructure/platform/config/monitoring.yaml`: namespace `monitoring` (privileged), `ExternalSecret` for the ingest token, the chart's `HelmRepository` and `HelmRelease` (default allow-lists off, control-plane toleration for node-exporter), listed in the config kustomization.
- [ ] Add a Nodes dashboard (CPU, RAM, SoC temperature, NVMe use and IO pressure per node) and a Kubernetes dashboard (pods by state, restarts, OOM kills, per-namespace usage), starting from Perses community dashboards where they exist.
- [ ] Document it in `architecture.md` (the reconcile table and a monitoring section) and the homelab index.

**Acceptance:**
- Claude-run: prettier and markers on the new YAML; `kustomize build homelab/infrastructure/platform/config` succeeds; `grep -rn 'kind: Secret$' homelab/infrastructure/platform/config/monitoring.yaml` finds nothing.
- Human-run: `flux get kustomizations` all Ready; `kubectl -n monitoring get pods -o wide` shows node-exporter on both `controlplane1` and `worker1`; in Perses the Nodes dashboard draws both nodes and `count({__name__=~".+"})` is about 40–50k.
- Reuse: the `ExternalSecret` → `ClusterSecretStore/1password` flow; external-dns's config-stage placement.
- Neighbors: `homelab/infrastructure/platform/config/external-dns.yaml`.
- Forbidden: Prometheus Operator CRDs; a literal Secret; placing it in the controllers stage.

**Touches:** `homelab/infrastructure/platform/config/`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Reach Perses through Pangolin at monitoring.dloez.dev

## Send tom's pod logs and Kubernetes events, without Blocky's queries

Pod logs and events go to VictoriaLogs; Blocky's per-query lines are dropped in Alloy ([discovery → Signals](discovery.md#signals-and-targets)).

**Do:**
- [ ] Verify first that VictoriaLogs accepts Alloy's `loki.write` payload; if not, use the endpoint or format its docs name.
- [ ] Enable `podLogsViaLoki` and `clusterEvents` with a Loki destination to VictoriaLogs, and a drop stage in `extraLogProcessingStages` for Blocky's query lines only.
- [ ] Add a Logs dashboard (log explorer by namespace, events table).

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: in Perses, logs from `dj` and `flux-system` appear; Blocky's startup and list-reload lines appear but `kubectl -n blocky logs deploy/blocky | tail` query lines from the same minute do not; `kubectl delete pod` on a test pod shows its events.
- Reuse: the chart's `podLogsViaLoki` and `clusterEvents`.
- Neighbors: the previous entry's `HelmRelease`.
- Forbidden: dropping the whole `blocky` namespace.

**Touches:** `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Send Talos node logs

Talos service and kernel logs reach VictoriaLogs through an Alloy receiver, since the chart reads only journald ([discovery → Collection](discovery.md#collection)).

**Do:**
- [ ] Verify Talos 1.14's `machine.logging.destinations` format and an Alloy component that receives it (or VictoriaLogs' own JSON-lines or syslog ingestion directly).
- [ ] Add the receiver and a Talos patch in `homelab/infrastructure/talos/tom/` for both nodes.
- [ ] Add a how-to step for applying the patch (`talosctl apply-config`, worker first) and record it in the docs.

**Acceptance:**
- Claude-run: YAML gate on the manifests; the patch passes `talosctl validate` against a generated config if available locally.
- Human-run: after applying the patch to `worker1` then `controlplane1`, Perses shows `machined` and `kubelet` lines from both nodes; the nodes stay Ready.
- Reuse: the existing `*.patch.yaml` files.
- Neighbors: the Talos patches for `worker1`'s mounts.
- Forbidden: committing generated node configs.

**Touches:** `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/infrastructure/talos/tom/`, `docs/homelab/`
**After:** Send tom's pod logs and Kubernetes events, without Blocky's queries

## Scrape Longhorn, with a Storage dashboard

**Do:**
- [ ] Annotate Longhorn's manager metrics Service or pods for `annotationAutodiscovery` through the Longhorn chart's values.
- [ ] Add a Storage dashboard: volume robustness and state, capacity per volume and node, last backup time per volume.

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: `longhorn_volume_robustness` is queryable for every volume; the dashboard shows `home-api-data` and `pkmn-api-data` healthy with a backup under 24h old.
- Reuse: `annotationAutodiscovery`.
- Neighbors: `homelab/infrastructure/platform/controllers/longhorn.yaml`.
- Forbidden: a `ServiceMonitor`.

**Touches:** `homelab/infrastructure/platform/controllers/longhorn.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Scrape Flux, with a GitOps dashboard

**Do:**
- [ ] Make Flux's controller metrics (port 8080) discoverable, through a Kustomize patch on `flux-system` or the chart's extra discovery, without editing `gotk-components.yaml`.
- [ ] Add a GitOps dashboard: objects not Ready, reconcile durations, image automation runs.

**Acceptance:**
- Claude-run: the YAML gate; `git diff --stat` shows no change to `gotk-components.yaml`.
- Human-run: `gotk_reconcile_condition` is queryable; suspending a Kustomization shows it on the dashboard.
- Reuse: `annotationAutodiscovery`.
- Neighbors: `homelab/clusters/tom/flux-system/kustomization.yaml`.
- Forbidden: editing Flux's generated manifests.

**Touches:** `homelab/clusters/tom/flux-system/kustomization.yaml`, `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Scrape tom's control plane and etcd

**Do:**
- [ ] Verify which Talos keys bind etcd's metrics (`listen-metrics-urls`) and the scheduler and controller-manager (`bind-address`) beyond localhost, and add them to the control-plane patch.
- [ ] Enable `clusterMetrics.controlPlane` and the `etcd` integration.
- [ ] Add control-plane panels to the Kubernetes dashboard.

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: after `talosctl apply-config` on `controlplane1` (it restarts control-plane components on the only control plane, so pick a quiet moment), `etcd_server_has_leader` and `scheduler_pending_pods` are queryable; `kubectl get --raw /readyz` is ok.
- Reuse: the chart's `controlPlane` and `etcd` integration.
- Neighbors: `homelab/infrastructure/talos/tom/` control-plane patch.
- Forbidden: binding these ports on an address reachable outside the LAN.

**Touches:** `homelab/infrastructure/talos/tom/`, `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Scrape tom's Traefik and Blocky, with a LAN Edge dashboard

**Do:**
- [ ] Enable Traefik's Prometheus metrics with `addRoutersLabels: true` and annotate it.
- [ ] Enable Blocky's Prometheus metrics (a config change restarts the LAN's DNS for a few seconds) and annotate it.
- [ ] Add a LAN Edge dashboard: Traefik requests and 5xx per router; Blocky queries, blocks and cache hits (no per-client data).

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: `traefik_router_requests_total` and `blocky_query_total` are queryable; DNS keeps resolving after the rollout.
- Reuse: `annotationAutodiscovery`; Blocky's `configMapGenerator`.
- Neighbors: `homelab/infrastructure/platform/controllers/traefik.yaml`, `homelab/apps/tom/blocky-config.yaml`.
- Forbidden: per-client labels on Blocky metrics.

**Touches:** `homelab/infrastructure/platform/controllers/traefik.yaml`, `homelab/apps/tom/blocky*.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Monitor casper's public path layer by layer, with per-country counts

Alloy on `casper`'s server sends host and container metrics, Traefik's and CrowdSec's metrics, and Traefik's access logs with the client's country, over the VPC; a Public Edge dashboard shows the funnel ([discovery → The request funnel](discovery.md#the-request-funnel-and-the-geo-view)).

**Do:**
- [ ] Add an Alloy container to `homelab/apps/casper/` (host metrics, cAdvisor, Traefik metrics with `addRoutersLabels: true`, CrowdSec's 6060 over the Compose network, Traefik's JSON access logs with a GeoIP country stage reading `casper-geoip`'s GeoLite2 Country file), writing to the monitoring server's VPC address.
- [ ] Add a Public Edge dashboard: requests at the entry point → blocked by CrowdSec/AppSec → refused by Pangolin (statuses from the access logs) → served per app, plus a per-country bar chart and table.
- [ ] Update `casper.md` (CrowdSec, GeoIP, stack services, the apply-impact table).

**Acceptance:**
- Claude-run: the casper stack gate; shellcheck if scripts change.
- Human-run: after `casper-sync` applies it, the funnel shows non-zero counts at each layer for an hour of real traffic; a request from a non-Spanish VPN shows as refused and as that country; Pangolin's apps keep serving during the rollout.
- Reuse: `casper-geoip`'s files; Traefik's existing access log.
- Neighbors: the CrowdSec service in `homelab/apps/casper/docker-compose.yml`.
- Forbidden: publishing 6060 or Alloy's port on the public interface; shipping over the public internet instead of the VPC.

**Touches:** `homelab/apps/casper/`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Reach Perses through Pangolin at monitoring.dloez.dev

## Monitor the monitoring server, with a dead-man's switch

**Do:**
- [ ] Add Alloy (or vmagent) on the monitoring server for its host and containers, and VictoriaMetrics/VictoriaLogs self-metrics, onto the self-health dashboard.
- [ ] Send a heartbeat every few minutes to a free external checker (for example healthchecks.io), whose URL lives in `casper`'s vault.

**Acceptance:**
- Claude-run: the stack gate.
- Human-run: stopping the stack for longer than the checker's grace period makes it report the check down; disk use and RAM show on the dashboard.
- Reuse: the same Alloy config shape as `casper`'s.
- Neighbors: `homelab/apps/casper/` Alloy service.
- Forbidden: a heartbeat URL in git.

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/`
**After:** Monitor casper's public path layer by layer, with per-country counts

## Watch sully's buckets and backup age

**Do:**
- [ ] Add a list-only `b2_application_key` (`dloez-casper-monitoring-b2`, or the convention's name) in `sully`'s OpenTofu root with a sensitive output; never create it by hand.
- [ ] Add a small exporter on the monitoring server (a timer that pushes bucket bytes, file counts and the newest Longhorn backup's time to VictoriaMetrics' import API).
- [ ] Add a Storage panel for `sully`.

**Acceptance:**
- Claude-run: `tofu fmt`/`validate` in `sully`; sully shellcheck; stack gate.
- Human-run: after the `Sully OpenTofu` apply and copying the key into `Homelab - Casper`, bucket sizes show in Perses and match the B2 console within a few percent.
- Reuse: `sully`'s consumer-key pattern (`b2_application_key`, sensitive outputs, copied once).
- Neighbors: `tom`'s Longhorn key in `homelab/infrastructure/terraform/sully/main.tf`.
- Forbidden: a key with write or delete rights; `sully` writing to another vault.

**Touches:** `homelab/infrastructure/terraform/sully/`, `homelab/apps/casper-monitoring/`, `docs/homelab/`
**After:** Stand up the monitoring server with authenticated ingest

## Show what the homelab costs

**Do:**
- [ ] Verify Vultr can give an API key restricted to billing (a sub-user with only the billing ACL). If it cannot, stop and add a `**Needs the author:**` entry above this one.
- [ ] Poll Vultr's pending charges and balance hourly and compute B2's estimated monthly cost from the previous entry's bytes; push both to VictoriaMetrics.
- [ ] Add a Costs dashboard.

**Acceptance:**
- Claude-run: stack gate; shellcheck on new scripts.
- Human-run: the dashboard's Vultr figure matches the Vultr console's pending charges.
- Reuse: the previous entry's exporter.
- Neighbors: the sully exporter.
- Forbidden: a full-access Vultr key on the monitoring server.

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/`
**After:** Watch sully's buckets and backup age

## Probe the home router and internet line

Ping and HTTP probes from `tom` (Alloy's blackbox exporter) to the router, `casper` and a public target, with latency and loss panels.

**Do:**
- [ ] Add the probes to the chart's values and a Home Line dashboard.

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: unplugging the WAN for a minute shows loss on the dashboard.
- Reuse: Alloy's `prometheus.exporter.blackbox`.
- Neighbors: `homelab/infrastructure/platform/config/monitoring.yaml`.
- Forbidden: none.

**Touches:** `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Send tom's host and Kubernetes metrics, with Nodes and Kubernetes dashboards

## Decide whether to read the router over SNMP

**Needs the author:** SNMP gives per-port traffic and the router's own CPU and memory, but depends on the router's model and whether SNMP can be turned on. Which router is it, and is SNMP wanted beyond the probes?

**Touches:** `docs/work-in-progress/monitoring/`

## Decide where alerts go

**Needs the author:** a new Discord channel and webhook kept apart from Flux's (recommended), or Flux's existing webhook. Revisited at the owner's request once everything above lands (2026-12-09).

**Touches:** `docs/work-in-progress/monitoring/`

## Alert on the curated rules

vmalert and Alertmanager on the monitoring server, rules in git: node down, disk over 85%, memory pressure, crash-looping, Longhorn degraded or faulted, PVC almost full, no data from a target ([discovery → Alerts](discovery.md#alerts)).

**Do:**
- [ ] Add vmalert (metrics and LogsQL rules) and Alertmanager with the Discord receiver the decision names.
- [ ] Add an alert-state panel to the self-health dashboard.

**Acceptance:**
- Claude-run: `vmalert -dryRun` (or `promtool check rules`) on the rules; stack gate.
- Human-run: scaling a test Deployment into a crash loop sends a Discord alert and its resolution.
- Reuse: the decided webhook from `casper`'s vault.
- Neighbors: Flux's `Provider/discord` in `homelab/clusters/tom/alerts.yaml`.
- Forbidden: the kubernetes-mixin's full rule set.

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/`
**After:** Decide where alerts go

## Draw requests on a world map in Perses

A Perses panel plugin of our own that colours countries from a query with a `country` label, built in CI and loaded by the monitoring server's Perses ([discovery → The map](discovery.md#the-request-funnel-and-the-geo-view)).

**Do:**
- [ ] Scaffold it with `percli plugin` in `homelab/apps/casper-monitoring/perses-plugins/worldmap/` (React, d3-geo, a bundled world outline).
- [ ] Build it in CI and install the archive into Perses' plugin dir on the server.
- [ ] Use it on the Public Edge dashboard next to the bar chart.

**Acceptance:**
- Claude-run: the plugin's build and tests pass; the stack gate.
- Human-run: the Public Edge dashboard shows Spain coloured and a VPN country appearing after a test request.
- Reuse: the per-country query from the Public Edge entry.
- Neighbors: perses/plugins' `barchart`.
- Forbidden: a Grafana instance.

**Touches:** `homelab/apps/casper-monitoring/perses-plugins/`, `.github/workflows/`, `docs/homelab/`
**After:** Monitor casper's public path layer by layer, with per-country counts
