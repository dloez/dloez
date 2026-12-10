# Monitoring: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Alert when casper's access log stops arriving

`casper`'s Traefik access log (`job:traefik-access`) is the only source of Public Edge's country map and table and of Pangolin's refusals per router, but nothing alerts when it stops reaching VictoriaLogs: `NoLogsFromTom` covers only `tom`'s pod lines (`config/vmalert/logs.yaml`), and `NoDataFromCasper` watches `up`, which keeps arriving if only the log pipeline breaks (for example the tail losing its place across logrotate's daily `copytruncate`, `files/logrotate-pangolin-traefik`, or VictoriaLogs refusing the lines). The log has a steady floor: the monitoring server's `public-apps` probes send seven requests a minute through `casper`'s Traefik, and their `2xx` (and `pkmn-files`' `403`) answers pass the access log's status filter ([casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server), [Collector](../../homelab/explanation/casper.md#collector)), so 30 minutes without a line means the pipeline is broken, not that the edge is quiet. That floor holds only while the monitoring server's own Alloy runs the probes; if it stops, a quiet edge can empty the window too, and the alert fires beside `NoDataFromMonitoringCollector`, which names the real cause.

**Do:**
- [ ] Add `NoLogsFromCasper` to `homelab/apps/casper-monitoring/config/vmalert/logs.yaml`, the same shape as `NoLogsFromTom`: `_time:30m {location="casper", server="pangolin", job="traefik-access"} | stats count() as lines | filter lines:=0`, severity `warning`, label `location: casper`.
- [ ] List it in `casper.md`'s curated set beside `NoLogsFromTom`.

**Acceptance:**
- Claude-run: the `vmalert -dryRun` (with `-rule.defaultRuleType=vlogs`) and `amtool` checks in the root `CLAUDE.md` table; the stack gate; on a local VictoriaLogs at the pinned version, the query returns one row with `lines` 0 over an empty window and none once a line with those stream fields is inserted.
- Human-run: after the deploy the alert does not fire; with SSH open, `docker stop alloy` on the Pangolin server for 35 minutes raises `NoLogsFromCasper` (beside `NoDataFromCasper`), and `docker start alloy` resolves both.
- Reuse: `NoLogsFromTom`'s rule and its empty-window behaviour (`stats count()` returns a 0 row).
- Neighbors: `homelab/apps/casper-monitoring/config/vmalert/logs.yaml`.
- Forbidden: a window shorter than `NoLogsFromTom`'s 30 minutes, which quiet minutes could empty if the probes ever back off; a rule on the funnel's metrics, which do not tell a broken log apart from a quiet edge.

**Touches:** `homelab/apps/casper-monitoring/config/vmalert/`, `docs/homelab/explanation/casper.md`
