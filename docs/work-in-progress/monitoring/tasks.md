# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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
