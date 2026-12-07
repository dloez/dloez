# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Should the site connector's egress be restricted?

The connector on `tom` dials whatever targets Pangolin gives it, so whoever holds the Pangolin admin login, controls `casper` or holds the site secret can publish any address its pod reaches: other namespaces' Services, the LAN, the node IPs. See [tom and casper → The trust boundary](../homelab/explanation/tom-casper-tunnel.md#the-trust-boundary). A NetworkPolicy allowing egress only to `casper`, cluster DNS and the Services that have resources would close that, if the cluster's CNI enforces NetworkPolicy, which has not been checked. Decide before the first real API goes behind `casper`.

### Where do rate limits and request size caps go?

Pangolin 1.27.2 cannot declare either per resource (see [tom and casper → Rate limits and request size caps](../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)). Choose between limits in each API on `tom`, a global Traefik middleware on `casper` through `traefik.additional_middlewares`, or both, and which numbers, before the first real API goes public.

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with UpCloud Simple Backup on the Week plan (seven dailies at 03:00, +20% on the plan's price, kept as on-demand backups if the server is deleted) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: whether Simple Backup is really offered on Starter plans and whether its time is UTC (check in the Control Panel at creation), and whether a copy off UpCloud (for example the database to a `sully` bucket) is wanted so one provider's loss does not take the data with it.

## Tasks

### Drop `casper-test`'s certificate from casper's Traefik

`casper-test.enbraile.vip` is gone, but its Let's Encrypt certificate (valid until 2027-03-07) stays in `/srv/pangolin/config/letsencrypt/acme.json`, and Traefik will try to renew it daily from about 2027-02-05, failing HTTP-01 each time since the records are deleted. Next time SSH is open, and before 2027-02-05, drop it with the script in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname) (step 5, hostname `casper-test.enbraile.vip`).

### Retire the old state bucket after 2026-12-14

`casper`'s state moved to `dloez-homelab-tofu-state` on 2026-12-07 with a new key restricted to `casper/`. After a week of clean `Casper OpenTofu` plans, delete the old hand-made state bucket (it still holds casper's older state versions) and casper's old unrestricted state key in Backblaze, and any snapshot made for the copy.

### Rename casper's GitHub environment to `casper`

Environments are named after their location in lowercase (`sully`, 2026-12-07), but casper's is `Casper`. GitHub cannot rename an environment, and it silently creates a missing one without protection when a workflow references it, so do it when no `Casper OpenTofu` run is queued: delete `Casper`, create `casper` at once with the owner as required reviewer and deployments limited to `main`, then change `environment: Casper` in `.github/workflows/casper.yaml` and every `Casper` environment mention in the docs (`ci.md`, `create-casper.md`, `change-casper.md`) in one pull request. Names match case-insensitively, so the old workflow keeps working in between. Do it once the tom backups work is done.

### Back up tom's volumes to sully

Decided with the owner on 2026-12-07: one mechanism for everything stateful on `tom`, Longhorn recurring backups to `sully`'s `dloez-tom-backups` bucket; no app-level dumps. Production data for the `enbraile` APIs (SQLite on Longhorn) must not land before this works and one restore has passed. The bucket, Longhorn's key, the encrypted default class, the backup target and `RecurringJob/nightly-backup` are in place ([architecture → Backups](../homelab/explanation/architecture.md#backups)); what remains is the proof.

- **Proof:** `BackupTarget` shows available and stays set after a `longhorn-manager` restart (the chart's `defaultBackupStore` is empty), a manual backup of `dj-data` appears in the bucket (Longhorn's docs never name B2, so this is the compatibility test), and a restore of it to a spare volume passes `PRAGMA integrity_check;` in a throwaway pod. Also back up and restore a throwaway volume on `longhorn-encrypted`, to prove an encrypted backup restores with the key from 1Password. Write that restore as a how-to to repeat now and then.

### Decide where non-secret identifiers live: git or 1Password

Bucket names, B2 regions and endpoints are stored twice or inconsistently (2026-12-07): `dloez-tom-backups` and `eu-central-003` are committed in `BackupTarget/default`'s URL (Longhorn cannot read it from a Secret), while `Backblaze - Tom Backups` also holds `region` for the `ExternalSecret` that builds `AWS_ENDPOINTS`, and the state items (`Backblaze - Tofu Casper State`, `Backblaze - Tofu Sully State`) hold `bucket` and `region` because the backend cannot take them from variables and `backend.hcl` must not be committed. Pick one rule and apply it everywhere. Recommended: git holds non-secret identifiers and 1Password only secrets, so the endpoint becomes a literal in the `ExternalSecret`, `region` leaves the Longhorn item, and `tofu-init.sh` carries the state bucket and region (changing the root `CLAUDE.md` rule on `backend.hcl` and the [casper → State](../homelab/explanation/casper.md#state) choice to keep the state bucket's name out of git). Rejected: Flux `postBuild.substituteFrom` from an ESO-made Secret, because ESO is installed by Flux later in the same chain and a fresh bootstrap would stall.

## Ideas
