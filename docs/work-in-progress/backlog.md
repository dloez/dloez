# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

### Are casper's backups enough?

Pangolin's data sits on `casper`'s disk with Vultr's daily automatic backups (03:00 UTC, +20% on the plan's price) and a consistent SQLite copy every 15 minutes inside them; see [casper → Backups](../homelab/explanation/casper.md#backups). Still open: how many backups Vultr keeps and what happens to them when the server is deleted (not in Vultr's docs; check in its console), and whether a copy off Vultr (for example the database to a `sully` bucket) is wanted so one provider's loss does not take the data with it.

## Tasks

### Drop the certificates of removed hostnames from casper's Traefik

The `enbraile` staging names `api-staging.enbraile.vip`, `api-staging.pkmn.enbraile.vip` and `staging.pkmn.enbraile.vip` went on 2026-12-08 (their resources deleted in Pangolin, so they answer 404), but Traefik still serves their certificates; drop them in the same session. `casper-test.enbraile.vip` is gone, but its Let's Encrypt certificate (valid until 2027-03-07) stays in `/srv/pangolin/config/letsencrypt/acme.json`, and Traefik will try to renew it from about 2027-02-05. With the wildcard `*.enbraile.vip` (2026-12-08) the name resolves to casper again, so a renewal may succeed and keep an unused certificate alive, or fail HTTP-01 daily if Traefik does not answer the challenge for a name with no router; either way it should go. Next time SSH is open, and before 2027-02-05, drop it with the script in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname) (step 5, hostname `casper-test.enbraile.vip`).

### Decide where non-secret identifiers live: git or 1Password

Bucket names, B2 regions and endpoints are stored twice or inconsistently (2026-12-07): `dloez-tom-backups` and `eu-central-003` are committed in `BackupTarget/default`'s URL (Longhorn cannot read it from a Secret), while `Backblaze - Tom Backups` also holds `b2-region` for the `ExternalSecret` that builds `AWS_ENDPOINTS`, and the state items (`Backblaze - Tofu Casper State`, `Backblaze - Tofu Sully State`) hold `b2-bucket` and `b2-region` because the backend cannot take them from variables and `backend.hcl` must not be committed. Pick one rule and apply it everywhere. Recommended: git holds non-secret identifiers and 1Password only secrets, so the endpoint becomes a literal in the `ExternalSecret`, `region` leaves the Longhorn item, and `tofu-init.sh` carries the state bucket and region (changing the root `CLAUDE.md` rule on `backend.hcl` and the [casper → State](../homelab/explanation/casper.md#state) choice to keep the state bucket's name out of git). Rejected: Flux `postBuild.substituteFrom` from an ESO-made Secret, because ESO is installed by Flux later in the same chain and a fresh bootstrap would stall.

### Move `dj-data` onto `longhorn-encrypted`

`dj-data` (the dj bot's SQLite, 1 Gi) is the last volume on the unencrypted `longhorn-single-replica`, so its backups in `sully` are readable with the bucket's key ([architecture → Storage](../homelab/explanation/architecture.md#storage)). Longhorn cannot encrypt a volume in place: create a new PVC on `longhorn-encrypted`, scale the bot to 0, copy `/data` (including `dj.db-wal`) with a one-off pod mounting both volumes, point `homelab/apps/tom/dj.yaml` at the new claim, scale back up, check the bot, and only then delete the old PVC; its last backup in `sully` stays as a fallback until it ages out. Expect a few minutes of bot downtime. Afterwards `longhorn-single-replica` holds nothing and can be removed, and the architecture and dictionary entries for it updated.

### Size lyrics-timer's memory limit from its measured peak

`dj/lyrics-timer` was OOM-killed once on 2026-12-09 at 00:04 UTC against its 1536Mi limit (request 768Mi), most likely timing a long song with Whisper. Read its peak from the monitoring server (`max_over_time(container_memory_working_set_bytes{namespace="dj",container="lyrics-timer"}[7d])` in Perses, and `kube_pod_container_status_last_terminated_reason`), then set the limit about 25% above the real peak and the request at typical usage (the gnosis lessons in [architecture](../homelab/explanation/architecture.md)), in `homelab/apps/tom/dj.yaml`. Keep `limits.cpu: 2` and `nice 19`; `worker1` must keep room for the bot's audio. Acceptance: a week with no `OOMKilled` for it on the Kubernetes dashboard.

### Size pkmn-files' setup sidecar memory limit from its measured peak

The `setup` container of `pkmn/pkmn-files` (`/setup/setup.sh` in the silo image) was OOM-killed once on 2026-12-09 at 12:14 UTC against its 128Mi limit (request 16Mi). Read its peak the same way (`container="setup"`, `namespace="pkmn"`), then size the limit above it (likely 256Mi) and the request at typical usage in `homelab/apps/tom/pkmn-files.yaml`. Acceptance: a week with no `OOMKilled` for it on the Kubernetes dashboard.

### Make the Talos bootstrap config generate valid configs again

`docs/homelab/how-to/bootstrap-cluster.md` step 3 runs `talosctl gen config tom … --talos-version 1.14` with the repo's patches, but Talos 1.14's contract emits the newer multi-document config (`UnattendedInstallConfig`, `ResolverConfig`, `KubeNetworkConfig`, `KubeFlannelCNIConfig`, `KubeSchedulerConfig`, `KubeControllerManagerConfig`, …), which rejects the patches' v1alpha1 fields: `talosctl validate --mode metal` on the generated `controlplane.yaml` fails with 4 errors at `d1b5fe3`'s patches (`.machine.install`, `.machine.network.nameservers`, `cluster.network` twice) and 6 once `controlplane1.patch.yaml` sets `cluster.scheduler` and `cluster.controllerManager` (checked 2026-12-09 with talosctl v1.14.5). The live nodes run a v1alpha1-only config (Talos 1.13's contract), against which the patches validate. Either generate with `--talos-version 1.13` and say why, or move the patches to the new documents (and reconcile with architecture.md's note that `KubeFlannelCNIConfig` is not used). Acceptance: the how-to's command produces configs that `talosctl validate --mode metal` accepts; the architecture.md Monitoring bullet on the control-plane patch still holds.

## Ideas

### Homelab SSO with Zitadel Cloud

One login with central 2FA (passkeys or TOTP) for the homelab's own tools, for 1 to 10 people, from a hosted identity provider rather than one run on `tom` (owner, 2026-12-08: hosted, like hosted monitoring, so the login does not share the cluster's fate). Zitadel Cloud is the pick so far: its login is served from Google Cloud, while Auth0 and WorkOS serve theirs from Cloudflare addresses, which Spanish ISPs block during LaLiga matches ([casper → Why a VPS front door](../homelab/explanation/casper.md#why-a-vps-front-door)); Microsoft Entra ID Free is the fallback. Zitadel is open source, so self-hosting the same product stays an exit.

Scope it before building. Known so far:

- **Check first:** Zitadel Cloud's current free limit (sources disagree: about 100 daily active users in recent ones, monthly figures in older ones) and whether passkeys and TOTP are on the free plan; and whether Pangolin 1.27.2's Community Edition takes a generic OIDC identity provider for its dashboard and for resources with `sso-enabled`. If that is Enterprise-only, `casper`'s dashboard keeps its local login and SSO covers only `tom`'s apps.
- **Consumers:** Pangolin on `casper`; `tom`'s apps with OIDC support directly; apps without a login of their own through a forward-auth proxy on `tom` (for example oauth2-proxy pointed at Zitadel) attached to their `HTTPRoute`s. The client secrets reach the cluster through 1Password and ESO like every other secret.
- **Break-glass:** keep a local Pangolin admin with TOTP in 1Password. Talos, the Kubernetes API, Flux and 1Password itself never go behind SSO, so the cluster can always be recovered without it.
- **Not `enbraile`:** the `enbraile` apps keep their own sign-in (Better Auth in `home-api`, with Discord) for the friends who use them; a homelab admin login and a friend-facing app's login stay separate. At most, Zitadel could later become one more sign-in option in `home-api`, which is work in the `enbraile` repo.
