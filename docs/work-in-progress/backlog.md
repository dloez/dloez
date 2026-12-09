# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Where do rate limits and request size caps go?

Pangolin 1.27.2 cannot declare either per resource (see [tom and casper → Rate limits and request size caps](../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)). Choose between limits in each API on `tom`, a global Traefik middleware on `casper` through `traefik.additional_middlewares`, or both, and which numbers, before the first real API goes public.

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with UpCloud Simple Backup on the Week plan (seven dailies at 03:00, +20% on the plan's price, kept as on-demand backups if the server is deleted) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: whether Simple Backup is really offered on Starter plans and whether its time is UTC (check in the Control Panel at creation), and whether a copy off UpCloud (for example the database to a `sully` bucket) is wanted so one provider's loss does not take the data with it.

## Tasks

### Point Pangolin at the GeoLite2 databases

Second step of [casper → GeoIP](../homelab/explanation/casper.md#geoip). Do it only after the pull request that added `casper-geoip` is merged, applied, and pushed to the server with `sync-host.sh apply`, and `ssh root@$IP 'ls -l /srv/pangolin/config/GeoLite2-*.mmdb'` shows both files: Pangolin does not start when a path it is given is missing. Then add `maxmind_db_path: './config/GeoLite2-Country.mmdb'` and `maxmind_asn_path: './config/GeoLite2-ASN.mmdb'` under `server` in `homelab/apps/casper/config/config.yml` and squash-merge it, when nobody is connected, like any [stack change](../homelab/how-to/change-casper.md#change-the-stack); it restarts `pangolin` alone. Check that new requests show a country in Pangolin's request log, then delete this entry.

### Drop the certificates of removed hostnames from casper's Traefik

The `enbraile` staging names `api-staging.enbraile.vip`, `api-staging.pkmn.enbraile.vip` and `staging.pkmn.enbraile.vip` went on 2026-12-08 (their resources deleted in Pangolin, so they answer 404), but Traefik still serves their certificates; drop them in the same session. `casper-test.enbraile.vip` is gone, but its Let's Encrypt certificate (valid until 2027-03-07) stays in `/srv/pangolin/config/letsencrypt/acme.json`, and Traefik will try to renew it from about 2027-02-05. With the wildcard `*.enbraile.vip` (2026-12-08) the name resolves to casper again, so a renewal may succeed and keep an unused certificate alive, or fail HTTP-01 daily if Traefik does not answer the challenge for a name with no router; either way it should go. Next time SSH is open, and before 2027-02-05, drop it with the script in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname) (step 5, hostname `casper-test.enbraile.vip`).

### Decide where non-secret identifiers live: git or 1Password

Bucket names, B2 regions and endpoints are stored twice or inconsistently (2026-12-07): `dloez-tom-backups` and `eu-central-003` are committed in `BackupTarget/default`'s URL (Longhorn cannot read it from a Secret), while `Backblaze - Tom Backups` also holds `b2-region` for the `ExternalSecret` that builds `AWS_ENDPOINTS`, and the state items (`Backblaze - Tofu Casper State`, `Backblaze - Tofu Sully State`) hold `b2-bucket` and `b2-region` because the backend cannot take them from variables and `backend.hcl` must not be committed. Pick one rule and apply it everywhere. Recommended: git holds non-secret identifiers and 1Password only secrets, so the endpoint becomes a literal in the `ExternalSecret`, `region` leaves the Longhorn item, and `tofu-init.sh` carries the state bucket and region (changing the root `CLAUDE.md` rule on `backend.hcl` and the [casper → State](../homelab/explanation/casper.md#state) choice to keep the state bucket's name out of git). Rejected: Flux `postBuild.substituteFrom` from an ESO-made Secret, because ESO is installed by Flux later in the same chain and a fresh bootstrap would stall.

### Move `dj-data` onto `longhorn-encrypted`

`dj-data` (the dj bot's SQLite, 1 Gi) is the last volume on the unencrypted `longhorn-single-replica`, so its backups in `sully` are readable with the bucket's key ([architecture → Storage](../homelab/explanation/architecture.md#storage)). Longhorn cannot encrypt a volume in place: create a new PVC on `longhorn-encrypted`, scale the bot to 0, copy `/data` (including `dj.db-wal`) with a one-off pod mounting both volumes, point `homelab/apps/tom/dj.yaml` at the new claim, scale back up, check the bot, and only then delete the old PVC; its last backup in `sully` stays as a fallback until it ages out. Expect a few minutes of bot downtime. Afterwards `longhorn-single-replica` holds nothing and can be removed, and the architecture and dictionary entries for it updated.

### Bring `pkmn-site-enbraile` under `sully`, or replace it

The `enbraile` pkmn site's production bucket, `pkmn-site-enbraile`, was made by hand before `sully` existed and breaks the [naming convention](../general/reference/conventions.md#resource-names). `sully` only reads it to restrict `dloez-tom-pkmn-site` to it ([sully → Buckets](../homelab/explanation/sully.md#buckets)). After the `enbraile` cutover of home and pkmn to `tom`, decide: import it into `sully` as it is (with `prevent_destroy`, its CORS rule for `https://pkmn.enbraile.vip` and a lifecycle rule that deletes hidden versions, since the site's deletes only hide files), or copy it to a new `dloez-tom-pkmn-site` bucket and switch the key and `S3_BUCKET` in `homelab/apps/tom/pkmn.yaml`. The `enbraile` repo's later entry that moves pkmn's files to a bucket store on `tom` may make the question moot; decide with it in view. The owner's call (2026-12-08).

## Ideas

### Homelab SSO with Zitadel Cloud

One login with central 2FA (passkeys or TOTP) for the homelab's own tools, for 1 to 10 people, from a hosted identity provider rather than one run on `tom` (owner, 2026-12-08: hosted, like hosted monitoring, so the login does not share the cluster's fate). Zitadel Cloud is the pick so far: its login is served from Google Cloud, while Auth0 and WorkOS serve theirs from Cloudflare addresses, which Spanish ISPs block during LaLiga matches ([casper → Why a VPS front door](../homelab/explanation/casper.md#why-a-vps-front-door)); Microsoft Entra ID Free is the fallback. Zitadel is open source, so self-hosting the same product stays an exit.

Scope it before building. Known so far:

- **Check first:** Zitadel Cloud's current free limit (sources disagree: about 100 daily active users in recent ones, monthly figures in older ones) and whether passkeys and TOTP are on the free plan; and whether Pangolin 1.27.2's Community Edition takes a generic OIDC identity provider for its dashboard and for resources with `sso-enabled`. If that is Enterprise-only, `casper`'s dashboard keeps its local login and SSO covers only `tom`'s apps.
- **Consumers:** Pangolin on `casper`; `tom`'s apps with OIDC support directly; apps without a login of their own through a forward-auth proxy on `tom` (for example oauth2-proxy pointed at Zitadel) attached to their `HTTPRoute`s. The client secrets reach the cluster through 1Password and ESO like every other secret.
- **Break-glass:** keep a local Pangolin admin with TOTP in 1Password. Talos, the Kubernetes API, Flux and 1Password itself never go behind SSO, so the cluster can always be recovered without it.
- **Not `enbraile`:** the `enbraile` apps keep their own sign-in (Better Auth in `home-api`, with Discord) for the friends who use them; a homelab admin login and a friend-facing app's login stay separate. At most, Zitadel could later become one more sign-in option in `home-api`, which is work in the `enbraile` repo.
