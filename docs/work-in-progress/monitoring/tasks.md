# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

