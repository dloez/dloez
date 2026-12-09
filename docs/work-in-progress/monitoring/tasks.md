# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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

