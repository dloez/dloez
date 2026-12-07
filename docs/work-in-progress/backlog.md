# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Do Pangolin resources proxy WebSockets?

Pangolin's docs (checked 2026-12-07) mention WebSockets only for the site and client control channel, never for proxied resources, though Traefik passes upgrades by default. Some `enbraile` APIs may need them (Showdown connects over websockets). Settle it with the whoami `/echo` check in [Create casper → Verification](../homelab/how-to/create-casper.md#verification) before moving such an API behind Pangolin.

### Which site connector runs on `tom`: Newt or `pangolin-cli`?

Pangolin's docs now recommend `pangolin-cli` for new sites and keep Newt as the standalone connector, with a Helm chart for each. The docs say nothing about arm64 for Newt's image, but Docker Hub publishes `fosrl/newt:1.21.0` and `fosrl/pangolin-cli:0.23.0` for `linux/amd64`, `linux/arm64` and `linux/arm/v7` (checked 2026-12-07), so both fit the CM5 nodes. Decide when the cluster upgrade is done.

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with UpCloud Simple Backup on the Week plan (seven dailies at 03:00, +20% on the plan's price, kept as on-demand backups if the server is deleted) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: whether Simple Backup is really offered on Starter plans and whether its time is UTC (check in the Control Panel at creation), and whether a copy off UpCloud (for example the database to a `sully` bucket) is wanted so one provider's loss does not take the data with it.

## Tasks

### Retire the old state bucket after 2026-12-14

`casper`'s state moved to `dloez-homelab-tofu-state` on 2026-12-07 with a new key restricted to `casper/`. After a week of clean `Casper OpenTofu` plans, delete the old hand-made state bucket (it still holds casper's older state versions) and casper's old unrestricted state key in Backblaze, and any snapshot made for the copy.

### Back up tom's volumes to sully

Decided with the owner on 2026-12-07: one mechanism for everything stateful on `tom`, Longhorn recurring backups to `sully`'s `dloez-tom-backups` bucket; no app-level dumps. Production data for the `enbraile` APIs (SQLite on Longhorn) must not land before this works and one restore has passed. Needs [create sully](../homelab/how-to/create-sully.md) done first.

- **Longhorn's key:** `dloez-tom-longhorn`, made by hand in B2, restricted to `dloez-tom-backups`, read and write; item `Backblaze - Tom Backups` in `Homelab - Tom` with `key-id`, `application-key` and `endpoint` (`https://s3.<region>.backblazeb2.com`).
- **Cluster, in `platform/config/`:** an `ExternalSecret` creating `longhorn-backup-target` in `longhorn-system` with `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_ENDPOINTS`; the Longhorn-created `BackupTarget/default` managed directly (`backupTargetURL: s3://dloez-tom-backups@<region>/`, trailing slash required; `credentialSecret: longhorn-backup-target`), because Longhorn 1.12's docs do not say whether the chart's `defaultBackupStore` values update an existing target; a `RecurringJob` `nightly-backup` with `task: backup`, `cron: '0 5 * * *'` (UTC), `groups: [default]`, `retain: 14`, `concurrency: 1` (one volume at a time, for worker1's NVMe). Volumes with no recurring job join the `default` group by themselves.
- **Proof:** `BackupTarget` shows available and stays set after a `longhorn-manager` restart (the chart's `defaultBackupStore` is empty), a manual backup of `dj-data` appears in the bucket (Longhorn's docs never name B2, so this is the compatibility test), and a restore of it to a spare volume passes `PRAGMA integrity_check;` in a throwaway pod. Write that restore as a how-to to repeat now and then.
- **Separately, before the enbraile data:** the cluster's default `StorageClass` is the chart's 3-replica `longhorn`, not `longhorn-single-replica` as [architecture → Storage](../homelab/explanation/architecture.md#storage) says. Set `persistence.defaultClass: false` and make `longhorn-single-replica` the default. The [dictionary](../homelab/reference/dictionary.md) makes the same claim.

## Ideas
