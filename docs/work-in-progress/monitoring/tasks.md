# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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
