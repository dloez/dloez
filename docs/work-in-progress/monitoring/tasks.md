# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Remove Flux's own Discord notifications

The monitoring alerts' Flux rules, `FluxNotReady` and `FluxReconcileFailed`, replace Flux's own Discord notifications, so the Flux webhook and channel go (owner, 2026-12-09), once those rules have fired in a real test ([create casper → Send alerts to Discord](../../homelab/how-to/create-casper.md#send-alerts-to-discord), step 8).

The owner confirmed on 2026-12-09 that both rules fired, and resolved, in the homelab alerts channel in the real test. Also fix the test-alert command in create-casper.md's "Send alerts to Discord" step 5: the remote shell strips the inner double quotes, so `amtool` warns about its matcher parser; pass `--annotation=\"summary=Test from the how-to\"`-style quoting that survives `ssh '…'`.

**Do:**
- [ ] Remove `homelab/clusters/tom/alerts.yaml` (the `Provider/discord` and `Alert/discord`) and `homelab/infrastructure/platform/config/flux-discord-webhook.yaml` with its kustomization line, and update `architecture.md` (secret flow, the `clusters/tom/` rule's example), the homelab index's `clusters/tom/` row, `conventions.md` if it still names the item, and the "kept apart from Flux's" and "replace Flux's own Discord notifications" lines in `casper.md` and `create-casper.md`.
- [ ] Document the owner's cleanup in the alerts how-to: delete the Flux webhook and channel in Discord and the `Discord - Flux Alerts` item in `Homelab - Tom`, after the merge.

**Acceptance:**
- Claude-run: the gate; `kubectl kustomize homelab/infrastructure/platform/config`; `git grep -n 'discord-webhook\|Discord - Flux Alerts'` finds nothing outside history-bearing docs.
- Human-run: `flux get alert-providers -A` lists nothing; nothing posts to the old Flux channel; a Flux failure still reaches the homelab alerts channel.
- Reuse: none.
- Neighbors: `homelab/clusters/tom/alerts.yaml`.
- Forbidden: running this before the owner confirms the Flux rules fired in a real test.

**Touches:** `homelab/clusters/tom/`, `homelab/infrastructure/platform/config/`, `docs/homelab/`, `docs/general/reference/conventions.md`

## Install the world-map plugin and draw requests on it in Perses

Build the world-map plugin (`homelab/apps/casper-monitoring/perses-plugins/worldmap/`) in CI, install the archive into the monitoring server's Perses, and use it on the Public Edge dashboard ([discovery → The map](discovery.md#the-request-funnel-and-the-geo-view)). A single-file mount at `/etc/perses/plugins-archive/Worldmap-0.1.0.tar.gz` loaded it in a local `persesdev/perses:v0.55.1` (listed loaded, `mf-manifest.json` served); the stack keeps a tmpfs over `/etc/perses/plugins`, where archives unpack at start. `monitoring-render.sh` copies every file under `apps/casper-monitoring/` to the server, the plugin source included, so decide whether it goes too. The plugin's checks are in the root `CLAUDE.md` checks table.

**Do:**
- [ ] Build it in CI and install the archive into Perses' plugin dir on the server.
- [ ] Use it on the Public Edge dashboard next to the bar chart (`kind: WorldMap`, `calculation: sum`, a query grouped `by (country)`).
- [ ] Update `casper.md`'s "Perses has no map panel" line and the docs on changing the monitoring stack.

**Acceptance:**
- Claude-run: the plugin's checks; `percli lint` of `perses/` against the image's plugins plus this archive; the stack gate.
- Human-run: the Public Edge dashboard shows Spain coloured and a VPN country appearing after a test request.
- Reuse: the per-country query from the Public Edge entry.
- Neighbors: perses/plugins' `barchart`.
- Forbidden: a Grafana instance.

**Touches:** `homelab/apps/casper-monitoring/perses-plugins/`, `homelab/apps/casper-monitoring/docker-compose.yml`, `homelab/apps/casper-monitoring/config/perses/`, `homelab/apps/casper-monitoring/perses/dashboards/public-edge.yaml`, `homelab/infrastructure/terraform/casper/files/`, `.github/workflows/`, `docs/homelab/`, `CLAUDE.md`
