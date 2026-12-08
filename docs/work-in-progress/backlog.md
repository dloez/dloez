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

### Drop the certificates of removed hostnames from casper's Traefik

The `enbraile` staging names `api-staging.enbraile.vip`, `api-staging.pkmn.enbraile.vip` and `staging.pkmn.enbraile.vip` went on 2026-12-08 (their resources deleted in Pangolin, so they answer 404), but Traefik still serves their certificates; drop them in the same session. `casper-test.enbraile.vip` is gone, but its Let's Encrypt certificate (valid until 2027-03-07) stays in `/srv/pangolin/config/letsencrypt/acme.json`, and Traefik will try to renew it from about 2027-02-05. With the wildcard `*.enbraile.vip` (2026-12-08) the name resolves to casper again, so a renewal may succeed and keep an unused certificate alive, or fail HTTP-01 daily if Traefik does not answer the challenge for a name with no router; either way it should go. Next time SSH is open, and before 2027-02-05, drop it with the script in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname) (step 5, hostname `casper-test.enbraile.vip`).

### Retire the old state bucket after 2026-12-14

`casper`'s state moved to `dloez-homelab-tofu-state` on 2026-12-07 with a new key restricted to `casper/`. After a week of clean `Casper OpenTofu` plans, delete the old hand-made state bucket (it still holds casper's older state versions) and casper's old unrestricted state key in Backblaze, and any snapshot made for the copy.

### Decide where non-secret identifiers live: git or 1Password

Bucket names, B2 regions and endpoints are stored twice or inconsistently (2026-12-07): `dloez-tom-backups` and `eu-central-003` are committed in `BackupTarget/default`'s URL (Longhorn cannot read it from a Secret), while `Backblaze - Tom Backups` also holds `region` for the `ExternalSecret` that builds `AWS_ENDPOINTS`, and the state items (`Backblaze - Tofu Casper State`, `Backblaze - Tofu Sully State`) hold `bucket` and `region` because the backend cannot take them from variables and `backend.hcl` must not be committed. Pick one rule and apply it everywhere. Recommended: git holds non-secret identifiers and 1Password only secrets, so the endpoint becomes a literal in the `ExternalSecret`, `region` leaves the Longhorn item, and `tofu-init.sh` carries the state bucket and region (changing the root `CLAUDE.md` rule on `backend.hcl` and the [casper → State](../homelab/explanation/casper.md#state) choice to keep the state bucket's name out of git). Rejected: Flux `postBuild.substituteFrom` from an ESO-made Secret, because ESO is installed by Flux later in the same chain and a fresh bootstrap would stall.

### Move `dj-data` onto `longhorn-encrypted`

`dj-data` (the dj bot's SQLite, 1 Gi) is the last volume on the unencrypted `longhorn-single-replica`, so its backups in `sully` are readable with the bucket's key ([architecture → Storage](../homelab/explanation/architecture.md#storage)). Longhorn cannot encrypt a volume in place: create a new PVC on `longhorn-encrypted`, scale the bot to 0, copy `/data` (including `dj.db-wal`) with a one-off pod mounting both volumes, point `homelab/apps/tom/dj.yaml` at the new claim, scale back up, check the bot, and only then delete the old PVC; its last backup in `sully` stays as a fallback until it ages out. Expect a few minutes of bot downtime. Since this touches `dj.yaml`, rename its 1Password item `discord-bot-enbraile` to `<Service> - <Purpose>` and its `remoteRef` keys in the same change (owner, 2026-12-07). Afterwards `longhorn-single-replica` holds nothing and can be removed, and the architecture and dictionary entries for it updated.

### Bring `pkmn-site-enbraile` under `sully`, or replace it

The `enbraile` pkmn site's production bucket, `pkmn-site-enbraile`, was made by hand before `sully` existed and breaks the [naming convention](../general/reference/conventions.md#resource-names). `sully` only reads it to restrict `dloez-tom-pkmn-site` to it ([sully → Buckets](../homelab/explanation/sully.md#buckets)). After the `enbraile` cutover of home and pkmn to `tom`, decide: import it into `sully` as it is (with `prevent_destroy`, its CORS rule for `https://pkmn.enbraile.vip` and a lifecycle rule that deletes hidden versions, since the site's deletes only hide files), or copy it to a new `dloez-tom-pkmn-site` bucket and switch the key and `S3_BUCKET` in `homelab/apps/tom/pkmn.yaml`. The `enbraile` repo's later entry that moves pkmn's files to a bucket store on `tom` may make the question moot; decide with it in view. The owner's call (2026-12-08).

### Rename B2 fields in 1Password to `b2-*`

The [1Password naming rule](../general/reference/conventions.md#1password-names) (owner, 2026-12-07) wants Backblaze fields named `b2-<what>`. Items still on bare names (`key-id`, `application-key`, `bucket`, `region`): `Backblaze - Tofu Casper State` (`Homelab - Casper`), `Backblaze - Tofu Sully State` and `Backblaze - Sully IaC` (`Homelab - Sully`), `Backblaze - Tom Backups` (`Homelab - Tom`). In one pull request per vault, rename the fields and change their readers: `homelab/infrastructure/terraform/casper/op.env`, `homelab/infrastructure/terraform/sully/op.env`, the `remoteRef` keys in `homelab/infrastructure/platform/config/longhorn-backup-target.yaml`, and the field names in `create-casper.md`, `change-casper.md`, `create-sully.md`, `sully.md` and `architecture.md` → Backups. Rename in 1Password right before merging, and for `casper`/`sully` re-run `otofu_init` and a plan afterwards; for `tom`, check `ExternalSecret/longhorn-backup-target` is `SecretSynced`. Do it at the end of the `tom` migration, or earlier when one of these items is touched.

## Ideas
