# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

## Make the Public Edge funnel add up to the requests in

On 2026-12-09 the funnel showed 77 in, 1 refused and 61 served, with the rest in no bucket (owner). A breakdown of `casper`'s last hour found where they went: `5xx` answered by a middleware before the app (Badger's `500` while Pangolin restarts; router count without a service count), unknown-host `404`s with no router (scanners, typos; they never reach CrowdSec), HTTP→HTTPS `302`s on `web`, client-cancelled `499`s, and `304` revalidations.

**Do:**
- [ ] Add stats to `perses/dashboards/public-edge.yaml` so that "in" equals the sum of the buckets: "no route" (entry-point requests on `websecure` minus router requests, or the access log's lines without `RouterName`), "failed before the app" (`5xx` router requests without a matching service request), "redirected to HTTPS" (`web` entry point), and decide where `499` and `304` count (served, since they reached the app); add a "not accounted" stat equal to in minus every bucket, which should read 0 or near it.
- [ ] Document the buckets and their sources in `casper.md`'s Collector findings.

**Acceptance:**
- Claude-run: `percli lint`; the stack gate; every new query parses in a local VictoriaMetrics v1.158.0.
- Human-run: over an hour of real traffic the buckets sum to "in" and "not accounted" is 0 or within rounding.
- Reuse: the existing funnel queries in `public-edge.yaml`.
- Neighbors: `homelab/apps/casper-monitoring/perses/dashboards/public-edge.yaml`.
- Forbidden: hiding the gap by dropping codes from "in".

**Touches:** `homelab/apps/casper-monitoring/perses/dashboards/public-edge.yaml`, `docs/homelab/explanation/casper.md`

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

## Replace Flux's Discord notifications with monitoring alerts

Flux's events already reach VictoriaLogs as Kubernetes events, and its reconcile state reaches VictoriaMetrics once Flux is scraped, so the monitoring alerts replace Flux's own Discord notifications, and the Flux webhook and channel go (owner, 2026-12-09).

**Do:**
- [ ] Add Flux rules to the curated set: a Kustomization, HelmRelease, GitRepository or image automation not Ready for longer than 10 minutes (`gotk_resource_info{ready!="True"}` from kube-state-metrics, since Flux 2.9 no longer sets `gotk_reconcile_condition`), and reconcile failures from Flux's `Warning` events in VictoriaLogs; and a Flux events panel on the GitOps dashboard.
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
