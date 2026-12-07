# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Do Pangolin resources proxy WebSockets?

Pangolin's docs (checked 2026-12-07) mention WebSockets only for the site and client control channel, never for proxied resources, though Traefik passes upgrades by default. Some `enbraile` APIs may need them (Showdown connects over websockets). Settle it with the `/echo` check on `casper-test.enbraile.vip` in [Connect tom to casper → Verification](../homelab/how-to/connect-tom-to-casper.md#verification), which goes through the real tunnel, then record the answer in [tom and casper](../homelab/explanation/tom-casper-tunnel.md) and delete this question.

### Should the site connector's egress be restricted?

The connector on `tom` dials whatever targets Pangolin gives it, so whoever holds the Pangolin admin login, controls `casper` or holds the site secret can publish any address its pod reaches: other namespaces' Services, the LAN, the node IPs. See [tom and casper → The trust boundary](../homelab/explanation/tom-casper-tunnel.md#the-trust-boundary). A NetworkPolicy allowing egress only to `casper`, cluster DNS and the Services that have resources would close that, if the cluster's CNI enforces NetworkPolicy, which has not been checked. Decide before the first real API goes behind `casper`.

### Where do rate limits and request size caps go?

Pangolin 1.27.2 cannot declare either per resource (see [tom and casper → Rate limits and request size caps](../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)). Choose between limits in each API on `tom`, a global Traefik middleware on `casper` through `traefik.additional_middlewares`, or both, and which numbers, before the first real API goes public.

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with UpCloud Simple Backup on the Week plan (seven dailies at 03:00, +20% on the plan's price, kept as on-demand backups if the server is deleted) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: whether Simple Backup is really offered on Starter plans and whether its time is UTC (check in the Control Panel at creation), and whether a copy off UpCloud (for example the database to B2) is wanted so one provider's loss does not take the data with it.

## Tasks

### Remove the `casper-test` resource

Once the tunnel and the WebSocket check have passed and the first real API is behind `casper`, remove `casper-test.enbraile.vip` as in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname): the blueprint entry and the `whoami` Deployment and Service in `homelab/apps/tom/pangolin.yaml`, the resource in the dashboard, then the line in `dns.tf`.

### Create B2 buckets with OpenTofu

Every Backblaze B2 bucket after casper's state bucket must be created by IaC (owner, 2026-12-07); the first ones will hold backups of `tom`'s volumes and databases. Use Backblaze's official `Backblaze/b2` provider (v0.15.0 on 2026-12-07, pinned exactly) with its `b2_bucket` resource, authenticated through `B2_APPLICATION_KEY_ID` and `B2_APPLICATION_KEY` from 1Password by `op run`. It needs a new application key with the `writeBuckets` capability (plus whatever the buckets' lifecycle and keys need), separate from the bucket-restricted `Backblaze - Tofu State` key, which cannot create buckets. Decide which OpenTofu root owns them, and where its state lives, before starting. See [casper → State](../homelab/explanation/casper.md#state).

## Ideas
