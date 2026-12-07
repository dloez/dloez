# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Do Pangolin resources proxy WebSockets?

Pangolin's docs (checked 2026-12-07) mention WebSockets only for the site and client control channel, never for proxied resources, though Traefik passes upgrades by default. Some `enbraile` APIs may need them (Showdown connects over websockets). Settle it with the whoami `/echo` check in [Create casper → Verification](../homelab/how-to/create-casper.md#verification) before moving such an API behind Pangolin.

### Which site connector runs on `tom`: Newt or `pangolin-cli`?

Pangolin's docs now recommend `pangolin-cli` for new sites and keep Newt as the standalone connector, with a Helm chart for each. The docs say nothing about arm64 for Newt's image, but Docker Hub publishes `fosrl/newt:1.21.0` and `fosrl/pangolin-cli:0.23.0` for `linux/amd64`, `linux/arm64` and `linux/arm/v7` (checked 2026-12-07), so both fit the CM5 nodes. Decide when the cluster upgrade is done.

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with UpCloud Simple Backup on the Week plan (seven dailies at 03:00, +20% on the plan's price, kept as on-demand backups if the server is deleted) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: whether Simple Backup is really offered on Starter plans and whether its time is UTC (check in the Control Panel at creation), and whether a copy off UpCloud (for example the database to B2) is wanted so one provider's loss does not take the data with it.

## Tasks

### Create B2 buckets with OpenTofu

Every Backblaze B2 bucket after casper's state bucket must be created by IaC (owner, 2026-12-07); the first ones will hold backups of `tom`'s volumes and databases. Use Backblaze's official `Backblaze/b2` provider (v0.15.0 on 2026-12-07, pinned exactly) with its `b2_bucket` resource, authenticated through `B2_APPLICATION_KEY_ID` and `B2_APPLICATION_KEY` from 1Password by `op run`. It needs a new application key with the `writeBuckets` capability (plus whatever the buckets' lifecycle and keys need), separate from the bucket-restricted `Backblaze - Tofu State` key, which cannot create buckets. Decide which OpenTofu root owns them, and where its state lives, before starting. See [casper → State](../homelab/explanation/casper.md#state).

## Ideas
