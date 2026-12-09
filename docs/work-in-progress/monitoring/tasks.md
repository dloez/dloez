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

## Show casper's Blocky on the Public Edge dashboard

`casper`'s Blocky, the LAN's secondary resolver (plain DNS and DoT from the home IPv4 only), answers outside Traefik, so none of its queries reach the Public Edge funnel, and it exports no metrics: its config has no `prometheus` block and `casper`'s Alloy does not scrape it (checked 2026-12-09). The owner wants its requests on Public Edge (2026-12-09).

**Do:**
- [ ] Turn on Blocky's Prometheus metrics in `homelab/apps/casper/config/blocky/config.yml` on an HTTP port that is never published (the Compose network only), keeping `scripts/check-blocky-config.py` green (metrics are already a permitted difference between the two configs).
- [ ] Scrape it from `casper`'s Alloy as `job="blocky"` with `location="casper"`, dropping `blocky_query_total` and `blocky_client_response_total` as `tom`'s scrape does, since their `client` label is a device's address.
- [ ] Add a "DNS (secondary resolver)" row to `public-edge.yaml`: queries, blocked share, cache hits, answers by type and code, from `blocky_response_total{location="casper"}`; and keep LAN Edge's Blocky panels on `tom` only (add `cluster="tom"` to their selectors) so the two resolvers stay apart. Update `casper.md` and `architecture.md`'s secondary resolver section.

**Acceptance:**
- Claude-run: the casper stack gate; `python3 scripts/check-blocky-config.py`; `alloy fmt`; `percli lint`.
- Human-run: after deploy, `up{location="casper",job="blocky"}` is 1, Public Edge's DNS row counts queries from home, and `blocky_query_total{location="casper"}` does not exist.
- Reuse: `tom`'s Blocky scrape and drop rule in `homelab/infrastructure/platform/config/monitoring.yaml`; LAN Edge's Blocky panels.
- Neighbors: the `crowdsec` scrape in `homelab/apps/casper/config/alloy/config.alloy`.
- Forbidden: publishing Blocky's metrics port; per-client labels.

**Touches:** `homelab/apps/casper/`, `homelab/apps/casper-monitoring/perses/dashboards/`, `docs/homelab/explanation/`

