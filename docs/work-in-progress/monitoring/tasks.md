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

## Give monitoring.dloez.dev a starting page

The owner wants an easier way into the dashboards and the explorers (2026-12-10): `/logs/` and `/metrics/` are only found by typing them, and the bare `/logs` and `/metrics` land on Perses (a blank page, and Perses' own `/metrics` endpoint).

**Do:**
- [ ] Add a "Start here" dashboard to the `homelab` project (`perses/dashboards/start-here.yaml`) built from Perses' Markdown panel: a link and one line for every dashboard (Nodes, Kubernetes, Logs, Storage, GitOps, LAN Edge, Public Edge, Home Line, Costs, Self-health) and for the two explorers (`/logs/`, `/metrics/`) with a starter LogsQL and MetricsQL query each. Check in the pinned Perses whether a project can open on a chosen dashboard and set it if so; otherwise make its name sort first.
- [ ] Make the bare `/logs` and `/metrics` reach the explorers in `config/vmauth-ui/auth.yml` (exact-path routes to the UIs' entry, or whatever the pinned vmauth supports that lands the browser on `/logs/vmui/` and `/metrics/vmui/`), so Perses' own `/metrics` is no longer reachable through the UI name.
- [ ] Document both in `casper.md` and `change-casper.md`.

**Acceptance:**
- Claude-run: `percli lint`; the stack gate; locally with the pinned images, `/logs` and `/metrics` without the slash reach the explorers, writes are still refused, Perses still loads at `/`.
- Human-run: opening `https://monitoring.dloez.dev/` and the Start here dashboard reaches every dashboard and both explorers in one click.
- Reuse: Perses' Markdown panel; the `vmauth-ui` routes.
- Neighbors: `homelab/apps/casper-monitoring/config/vmauth-ui/auth.yml`.
- Forbidden: a new UI service; any write path through the UI name.

**Touches:** `homelab/apps/casper-monitoring/perses/dashboards/`, `homelab/apps/casper-monitoring/config/vmauth-ui/`, `docs/homelab/`

## Alert on certificates, backups, public 5xx and the home line

The owner wants the alert gaps listed on 2026-12-10 covered (2026-12-10). Four of them need only metrics already collected; the fifth, probing the public apps, is the next entry.

**Do:**
- [ ] Add rules to `homelab/apps/casper-monitoring/config/vmalert/metrics.yaml`:
  - `CertificateExpiringSoon`: a certificate Traefik serves expires within 14 days (`traefik_tls_certs_not_after`, `tom`'s and `casper`'s; cert-manager and Traefik renew at 30 days, so 14 means renewal is failing), warning; and within 3 days, critical.
  - `BackupTooOld`: a Longhorn volume's newest backup is older than 26 hours (`longhorn_volume_last_backup_at`, and `sully_longhorn_backup_last_timestamp_seconds` as the copy B2 actually holds), warning. Check which volumes are expected to have backups so a volume that never had one does not fire forever, or say so in the rule.
  - `PublicErrorRate`: more than 5% of requests served by `casper`'s apps answered `5xx` over 15 minutes, with at least 20 requests in that window so a quiet hour cannot fire on one error (`traefik_service_requests_total{location="casper"}`), warning.
  - `HomeLineDown`: the `home-line` probes to `casper` and the public target both fail while the router answers, for 5 minutes (the line is down), warning; `RouterUnreachable` when the router probe fails for 5 minutes, warning. Note that alerts raised from `tom` while the line is down arrive once it is back, as remote write catches up.
- [ ] List them in `casper.md`'s curated set.

**Acceptance:**
- Claude-run: the `vmalert -dryRun` and `amtool` checks in the root `CLAUDE.md` table; each rule's expression run against live VictoriaMetrics returns nothing today (no false positives) and its metric exists.
- Human-run: unplugging the WAN for 6 minutes raises `HomeLineDown` once the line is back, then resolves.
- Reuse: the existing rule groups and their label conventions.
- Neighbors: `homelab/apps/casper-monitoring/config/vmalert/metrics.yaml`.
- Forbidden: thresholds that fire on today's healthy data.

**Touches:** `homelab/apps/casper-monitoring/config/vmalert/`, `docs/homelab/explanation/casper.md`

## Alert when a public app is down from the outside

`casper`'s metrics show requests that arrive, not whether a public app answers: a dead app with no visitors looks quiet, not down. The owner wants this covered (2026-12-10).

**Do:**
- [ ] Probe every public `enbraile.vip` app from the monitoring server, which is outside both `tom` and the Pangolin server: a blackbox HTTP probe in the monitoring server's Alloy (`prometheus.exporter.blackbox`, as `tom`'s home-line probes) of each app's health path through its public name (the blueprints in `homelab/apps/tom/` name the hostnames and the health paths Pangolin already checks), every 60s, as `job="public-apps"` with an `app` label. Probes come from a non-Spanish-blocked address? Check: the Spain-only rule refuses non-Spanish clients, and the monitoring server is in Madrid, so its address should pass; verify rather than assume.
- [ ] Add `PublicAppDown` (a probe failing for 5 minutes, critical) to the curated rules, an "Apps from outside" panel row to Public Edge, and the docs (`casper.md`).

**Acceptance:**
- Claude-run: `alloy fmt`; the `vmalert -dryRun` check; `percli lint`; the stack gate.
- Human-run: after deploy every app probe reads up; scaling one staging app to 0 for 6 minutes raises `PublicAppDown` for it, then resolves after scaling back.
- Reuse: `tom`'s blackbox config in `homelab/infrastructure/platform/config/monitoring.yaml`; the monitoring server's Alloy config.
- Neighbors: `homelab/apps/casper-monitoring/config/alloy/config.alloy`.
- Forbidden: probing through the VPC or `tom`'s Services (it must be the public path); probe traffic that CrowdSec could ban (check the request rate stays well under its scenarios).

**Touches:** `homelab/apps/casper-monitoring/`, `docs/homelab/explanation/casper.md`
**After:** Alert on certificates, backups, public 5xx and the home line

