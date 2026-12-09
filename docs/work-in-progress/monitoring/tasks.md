# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

## Serve the logs and metrics explorers at monitoring.dloez.dev/logs and /metrics

The owner wants a Datadog-like ad-hoc flow, filtering and grouping logs and metrics by service, status, client and so on (2026-12-10). Perses' Explore runs queries but has no field sidebar; VictoriaLogs' web UI (field values, hits over time, group by) and VictoriaMetrics' vmui do, but neither is reachable: vmui was left out of Pangolin because exposing VictoriaMetrics whole exposes its write and delete API ([casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server)). Layout decided by the owner (2026-12-10): one name, `monitoring.dloez.dev`, Perses at `/`, the logs explorer at `/logs`, the metrics explorer at `/metrics`, all behind the existing Pangolin resource and its SSO.

**Do:**
- [ ] Verify first, with the stack's pinned images, how VictoriaLogs' UI and vmui run under a path prefix: through a router that strips it (vmauth `drop_src_path_prefix_parts`) or their `-http.pathPrefix` flag, without moving ingest's paths (vmauth's ingest routes and every sender keep working). If neither works, stop and return a `block` with what was found.
- [ ] Add a second vmauth (or the router the check found) to the monitoring stack as the Pangolin target: `/logs/…` only to VictoriaLogs' UI and its read endpoints (`/select/…`), `/metrics/…` only to vmui and VictoriaMetrics' read endpoints (`/api/v1/query*`, `/api/v1/series`, `/api/v1/labels`, `/api/v1/label/…`, `/vmui/…` and whatever vmui calls), everything else to Perses; never `/api/v1/write`, `/api/v1/import*`, `/api/v1/admin/…`, `/insert/…` or delete. Point the `monitoring` blueprint's target at it, keep Perses' health check working, and keep the connector on the `monitoring-ui` network with only the router and Perses.
- [ ] Document it in `casper.md` (The UI through Pangolin, the unsaved-proxy note) and `change-casper.md`, with LogsQL examples of the flow (errors by status, then by client).

**Acceptance:**
- Claude-run: the stack gate; locally with the pinned images, `/logs/` and `/metrics/` load their UIs and run a query, Perses loads at `/`, and a write (`/metrics/api/v1/import/prometheus`, `/logs/insert/jsonline`) and an admin call (`/metrics/api/v1/admin/tsdb/delete_series`) are refused.
- Human-run: from mobile data, after Pangolin's login, `https://monitoring.dloez.dev/logs/` shows VictoriaLogs' UI and runs `job:traefik-access | stats by (DownstreamStatus) count()`; `/metrics/` shows vmui and runs a query; Perses still works at `/`.
- Reuse: vmauth as in the ingest path; the `monitoring` Pangolin blueprint.
- Neighbors: `homelab/apps/casper-monitoring/config/vmauth/`.
- Forbidden: any write, import, insert, admin or delete path reachable through the UI name; a published port.

**Touches:** `homelab/apps/casper-monitoring/`, `homelab/infrastructure/terraform/casper/files/monitoring-render.sh`, `docs/homelab/`

