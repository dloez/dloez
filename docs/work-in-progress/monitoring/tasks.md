# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Map the ingest name on the LAN

Both Blockies answer every `dloez.dev` name without its own mapping with `192.168.1.19`, so `tom` cannot reach `ingest.monitoring.dloez.dev` until it is mapped to the monitoring server's addresses ([casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server)).

**Needs the author:** the monitoring server's public IPv4 and IPv6 (`otofu output monitoring_ipv4` / `monitoring_ipv6`), which exist only after the `Casper OpenTofu` apply of the monitoring server.

**Do:**
- [ ] Add `ingest.monitoring.dloez.dev: <monitoring_ipv4>,<monitoring_ipv6>` to `customDNS.mapping` in `homelab/apps/tom/blocky-config.yaml` and `homelab/apps/casper/config/blocky/config.yml`, as `pangolin.dloez.dev` is, and name it among the exceptions in `architecture.md`'s Blocky section.

**Acceptance:**
- Claude-run: the YAML gate; `python3 scripts/check-blocky-config.py`.
- Human-run: from the LAN, `dig +short ingest.monitoring.dloez.dev @192.168.1.18` returns the monitoring server's addresses, and the create-casper Verification curls work without `--resolve`.
- Reuse: the `pangolin.dloez.dev` mapping.
- Neighbors: both Blocky configs.
- Forbidden: a public `*.dloez.dev` record.

**Touches:** `homelab/apps/tom/blocky-config.yaml`, `homelab/apps/casper/config/blocky/config.yml`, `docs/homelab/explanation/architecture.md`, `docs/homelab/how-to/create-casper.md`

## Run Perses on the monitoring server with its datasources

Perses runs in the monitoring stack with VictoriaMetrics and VictoriaLogs as file-provisioned datasources and dashboards from git, reachable only on the server (no public port) until the Pangolin route below lands ([discovery → Interfaces](discovery.md#interfaces)). Split off the Pangolin entry, which waits on the author (2026-12-09).

**Do:**
- [ ] Add Perses to `homelab/apps/casper-monitoring/` (file-provisioned datasources, dashboards from `homelab/apps/casper-monitoring/perses/`, no published port) and a dashboard showing VictoriaMetrics' and VictoriaLogs' own health.
- [ ] Document it in `casper.md`'s monitoring server section and `change-casper.md` (how a dashboard change deploys).

**Acceptance:**
- Claude-run: the gate; `percli lint` (or `percli dac build`) on the dashboards dir passes; a local `docker compose up` of Perses with the provisioning loads the dashboard without errors.
- Human-run: after `casper-sync` deploys it, `ssh -L 8080:<perses>:8080` to the monitoring server shows the self-health dashboard drawing data.
- Reuse: the stack's existing Compose file and `monitoring-render.sh`.
- Neighbors: VictoriaMetrics and VictoriaLogs services in `homelab/apps/casper-monitoring/docker-compose.yml`.
- Forbidden: a published Perses port; Perses' native login as the only gate on a public address.

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/`

## Reach Perses through Pangolin at monitoring.dloez.dev

The owner reaches Perses, and vmui, through a Pangolin resource with SSO on ([discovery → Interfaces](discovery.md#interfaces)).

Decided by the owner (2026-12-09): Pangolin reaches the monitoring server through a `pangolin-cli` connector on it, a second site named `monitoring` with its blueprint in `homelab/apps/casper-monitoring/`, keeping `disable_local_sites: true`; its site ID and secret are issued by Pangolin and copied to the server once by the owner (never in git), and its tunnel dials `pangolin.dloez.dev` publicly. The name is `monitoring.dloez.dev`, made valid by adding `domain2: { base_domain: 'dloez.dev' }` to `homelab/apps/casper/config/config.yml` (accepted cost: the admin login can claim any `dloez.dev` name on `casper`; public resolution still needs a record in `dns.tf`). Both Blocky configs map the name so the LAN does not reach `tom`'s Traefik.

**Do:**
- [ ] Add the `pangolin-cli` connector to the monitoring stack (site credentials from a file the owner places once, documented in `create-casper.md`), its blueprint with the `monitoring.dloez.dev` resource (SSO on) targeting Perses, and vmui behind it if it fits.
- [ ] Add `domain2: dloez.dev` to `casper`'s `config.yml`, the `monitoring.dloez.dev` record in `dns.tf`, and the name in both Blocky configs' `customDNS.mapping`.
- [ ] Document the second site in `tom-casper-tunnel.md`/`casper.md` and the human steps (create the site in Pangolin, copy its ID and secret).

**Acceptance:**
- Claude-run: the gate.
- Human-run: opening `https://monitoring.dloez.dev` from mobile data asks for the Pangolin login, then shows Perses with the self-health dashboard drawing data; from the LAN the same name works; the monitoring server's firewall still has no public UI port.
- Reuse: the blueprint/resource pattern in [expose a service through casper](../../homelab/how-to/expose-service-through-casper.md).
- Neighbors: the `pangolin.dloez.dev` dashboard name handling in `casper.md`.
- Forbidden: Perses' native login as the only gate; a UI port on the public interface.

**Touches:** `homelab/apps/casper-monitoring/`, `homelab/apps/casper/`, `homelab/apps/tom/blocky-config.yaml`, `homelab/infrastructure/terraform/casper/dns.tf`, `docs/homelab/`
**After:** Run Perses on the monitoring server with its datasources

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
**After:** Run Perses on the monitoring server with its datasources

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
**After:** Run Perses on the monitoring server with its datasources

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
