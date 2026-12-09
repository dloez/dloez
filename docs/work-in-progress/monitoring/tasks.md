# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

## Colour the world map by accepted and refused requests

The owner wants the Public Edge world map to show refused requests in red and accepted ones in blue (2026-12-10). The `WorldMap` plugin (`homelab/apps/casper-monitoring/perses-plugins/worldmap/`) colours each country by one value today. Definitions, decided 2026-12-10 after Germany showed 147 requests but 2 refused (most German traffic never reaches Pangolin: unknown names, redirects, the dashboard, cache hits): **accepted** means served by an app (the access log has a `ServiceName` that is a resource's or the cache's, and an `OriginStatus`); **not accepted** is every other request, whatever answered it. The country table shows Requests, Served by an app, Refused by Pangolin (its `401`/`403` on a resource router) and Other (no route, redirects, CrowdSec, Pangolin's dashboard), the last three adding up to Requests.

**Do:**
- [ ] Let the panel take two queries, accepted and refused (or one query with a label that splits them, set in the spec), and colour each country on a blue→red scale by its refused share, with the colour's strength by its total requests, so a country with one refused request does not shout like one with thousands; the tooltip shows accepted, refused and the share. Keep the existing single-value mode working, update the CUE schema, the settings editor, the tests and the README, and bump the plugin version.
- [ ] Rework `public-edge.yaml`'s country queries to those definitions (map: served vs not served; table: the four columns, checking on a local VictoriaLogs that the three outcome columns sum to Requests), use the two-value mode on `countryMap`, and rebuild the archive through the `perses-plugins` workflow (the Compose mount names the archive's version).

**Acceptance:**
- Claude-run: the plugin's checks in the root `CLAUDE.md` table; `percli lint` with the new archive; the stack gate; a render test with a country at 0%, 50% and 100% refused.
- Human-run: Spain shows mostly blue; Germany's table row splits its requests into the three outcomes; a request from a non-Spanish VPN, refused by the Spain-only rule, shows that country in red.
- Reuse: the existing `WorldMap` drawing and country matching; the per-country queries in `public-edge.yaml`.
- Neighbors: `homelab/apps/casper-monitoring/perses-plugins/worldmap/src/panels/world-map/`.
- Forbidden: a Grafana instance; a red/green scale (blue/red reads for colour-blind viewers).

**Touches:** `homelab/apps/casper-monitoring/perses-plugins/`, `homelab/apps/casper-monitoring/config/perses/plugins/`, `homelab/apps/casper-monitoring/docker-compose.yml`, `homelab/apps/casper-monitoring/perses/dashboards/public-edge.yaml`, `docs/homelab/`

