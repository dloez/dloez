# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

