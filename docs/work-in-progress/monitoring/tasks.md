# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Keep casper's rate limits from throttling Perses

Opening a Perses dashboard at `monitoring.dloez.dev` gave `429`s in some panels (owner, 2026-12-09): every Pangolin router carries `rate-limit` (average 20, burst 60) and `in-flight-limit` (30) from `traefik.additional_middlewares` ([casper → Rate limits](../../homelab/explanation/casper.md#rate-limits)), and a dashboard fires all its panel queries at once.

Decided by the owner (2026-12-09): raise the limits for the `monitoring` resource only, keeping the global ones for every other resource: its own `rate-limit-monitoring` (average 200, burst 500) and `in-flight-limit-monitoring` (100) in place of the global pair, applied through a router of `casper`'s own as the cache's fills are exempted (same failure mode when the resource's ID or name changes). The numbers are a first guess sized for a dashboard's burst of panel queries; adjust if `429`s remain.

The `monitoring` resource's Traefik service on `casper` is `12-monitoring-service@http` (read on the server by the owner, 2026-12-09).

Build notes from the first pass (2026-12-09): the router needs `badger@http` before the two new middlewares (Perses has no login of its own); `in-flight-limit-monitoring` keeps the global one's `ipStrategy.depth: 0`; priority above Pangolin's 100; `tls` as Pangolin's own router for a `dloez.dev` name, not the `enbraile.vip` routers'; `config.yml` unchanged; check `expose-service-through-casper.md` and `tom-casper-tunnel.md#rate-limits-and-request-size-caps` for staleness.

**Do:**
- [ ] Add the monitoring-only middlewares and the router that applies them to `monitoring.dloez.dev` in `homelab/apps/casper/config/traefik/dynamic_config.yml` (and `config.yml` if needed), and document them in `casper.md`'s Rate limits section.

**Acceptance:**
- Claude-run: the gate; a local Traefik with the config answers the other routers with `429` past the global limit and the monitoring router only past its own.
- Human-run: reloading the Kubernetes and Nodes dashboards several times shows no `429`; another resource still gets `429` past the limit.
- Reuse: the cache's fill-router exemption.
- Neighbors: `casper-cache-*` routers in `dynamic_config.yml`.
- Forbidden: removing the limits from the public apps.

**Touches:** `homelab/apps/casper/config/`, `docs/homelab/explanation/casper.md`

## Make the self-health Up panel fit its data

The owner found the self-health dashboard's Up panel does not fit its data (2026-12-09): it is a `StatChart` on a bare `up` in a 12×4 tile, so it shows every scrape target with a sparkline each, two today and every target of every sender once `tom` writes. It should show only the monitoring server's own components (`job=~"victoriametrics|victorialogs"`, and later the server's own collector) in a form that reads at a glance.

**Do:**
- [ ] Scope the query to the monitoring server's own jobs and pick a panel the pinned Perses v0.55.1 offers that fits a few up/down values (for example a `StatusHistoryChart` per job, or a `StatChart` without sparklines and with value mappings `1 → up`, `0 → down`), resizing its grid item if needed. Check the plugin's schema in the pinned image rather than guessing.

**Acceptance:**
- Claude-run: the gate; `percli lint` on `perses/` with the pinned image's plugins (as `change-casper.md` shows); the dashboard provisions in a local Perses v0.55.1 and the panel renders both jobs.
- Human-run: after deploy, the Up panel shows VictoriaMetrics and VictoriaLogs legibly, and stays the same once `tom`'s targets exist.
- Reuse: the existing self-health dashboard.
- Neighbors: `homelab/apps/casper-monitoring/perses/dashboards/nodes.yaml`'s up panel.
- Forbidden: a bare `up` query on this dashboard.

**Touches:** `homelab/apps/casper-monitoring/perses/dashboards/self-health.yaml`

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

## Monitor the monitoring server, with a dead-man's switch

**Do:**
- [ ] Add Alloy (or vmagent) on the monitoring server for its host and containers onto the self-health dashboard (VictoriaMetrics already scrapes itself and VictoriaLogs through `config/victoriametrics/scrape.yaml`).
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

## Read the home router over SNMP

The owner wants per-port traffic and the router's CPU and memory from the home router, a ZTE F8648P (owner, 2026-12-09), on top of the probes.

**Do:**
- [ ] Verify first whether the F8648P (an ISP-supplied ONT router) offers SNMP that can be turned on from its admin page; if it cannot, stop and return a `block` naming what was found, since the fallback is the owner's call.
- [ ] Add an SNMP scrape (Alloy's `prometheus.exporter.snmp` with the `if_mib` module) on `tom`, the community from an `ExternalSecret`, and router panels on the Home Line dashboard.

**Acceptance:**
- Claude-run: the YAML gate.
- Human-run: after turning SNMP on in the router (LAN side only), `ifHCInOctets` for the WAN port is queryable and moves with a download.
- Reuse: the probe entry's dashboard and the chart's values.
- Neighbors: `homelab/infrastructure/platform/config/monitoring.yaml`.
- Forbidden: SNMP reachable from the WAN; a community string in git.

**Touches:** `homelab/infrastructure/platform/config/monitoring.yaml`, `homelab/apps/casper-monitoring/perses/`, `docs/homelab/`
**After:** Probe the home router and internet line

## Alert on the curated rules

vmalert and Alertmanager on the monitoring server, rules in git: node down, disk over 85%, memory pressure, crash-looping, Longhorn degraded or faulted, PVC almost full, no data from a target ([discovery → Alerts](discovery.md#alerts)).

**Do:**
- [ ] Add vmalert (metrics and LogsQL rules) and Alertmanager with a Discord receiver on a new channel kept apart from Flux's (owner, 2026-12-09); its webhook lives in `casper`'s vault as `Discord - Homelab Alerts` and reaches the server like the stack's other owner-copied secrets, never git.
- [ ] Add an alert-state panel to the self-health dashboard.

**Acceptance:**
- Claude-run: `vmalert -dryRun` (or `promtool check rules`) on the rules; stack gate.
- Human-run: scaling a test Deployment into a crash loop sends a Discord alert and its resolution.
- Reuse: the stack's owner-copied secret pattern.
- Neighbors: Flux's `Provider/discord` in `homelab/clusters/tom/alerts.yaml`.
- Forbidden: the kubernetes-mixin's full rule set.

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/`
**After:** Monitor the monitoring server, with a dead-man's switch

## Replace Flux's Discord notifications with monitoring alerts

Flux's events already reach VictoriaLogs as Kubernetes events, and its reconcile state reaches VictoriaMetrics once Flux is scraped, so the monitoring alerts replace Flux's own Discord notifications, and the Flux webhook and channel go (owner, 2026-12-09).

**Do:**
- [ ] Add Flux rules to the curated set: a Kustomization, HelmRelease, GitRepository or image automation not Ready for longer than 10 minutes (`gotk_reconcile_condition`), and reconcile failures from Flux's `Warning` events in VictoriaLogs; and a Flux events panel on the GitOps dashboard.
- [ ] Remove `homelab/clusters/tom/alerts.yaml` (the `Provider/discord` and `Alert/discord`) and `homelab/infrastructure/platform/config/flux-discord-webhook.yaml` with its kustomization line, and update `architecture.md` (secret flow, the `clusters/tom/` rule's example), the homelab index's `clusters/tom/` row, and `conventions.md` if it still names the item.
- [ ] Document the owner's cleanup in the alerts how-to: delete the Flux webhook and channel in Discord and the `Discord - Flux Alerts` item in `Homelab - Tom`, after the merge.

**Acceptance:**
- Claude-run: the gate; `kubectl kustomize homelab/infrastructure/platform/config`; `git grep -n 'discord-webhook\|Discord - Flux Alerts'` finds nothing outside history-bearing docs.
- Human-run: suspending a test Kustomization (or breaking one on a branch) for over 10 minutes sends an alert to the homelab alerts channel and its resolution; `flux get alert-providers -A` lists nothing; nothing posts to the old Flux channel.
- Reuse: the alert entry's vmalert and Alertmanager; the GitOps dashboard.
- Neighbors: `homelab/clusters/tom/alerts.yaml`.
- Forbidden: removing Flux's notifications before the replacement alerts fire in a real test.

**Touches:** `homelab/clusters/tom/`, `homelab/infrastructure/platform/config/`, `homelab/apps/casper-monitoring/`, `docs/homelab/`, `docs/general/reference/conventions.md`
**After:** Alert on the curated rules
**After:** Scrape Flux, with a GitOps dashboard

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
