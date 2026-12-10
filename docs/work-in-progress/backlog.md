# Backlog

Work and decisions that belong to no idea yet. Layout and rules: the `scope` skill's "The work-in-progress layout" section.

## Questions

## Tasks

### Drop the certificates of removed hostnames from casper's Traefik

The `enbraile` staging names `api-staging.enbraile.vip`, `api-staging.pkmn.enbraile.vip` and `staging.pkmn.enbraile.vip` went on 2026-12-08 (their resources deleted in Pangolin, so they answer 404), but Traefik still serves their certificates; drop them in the same session. `casper-test.enbraile.vip` is gone, but its Let's Encrypt certificate (valid until 2027-03-07) stays in `/srv/pangolin/config/letsencrypt/acme.json`, and Traefik will try to renew it from about 2027-02-05. With the wildcard `*.enbraile.vip` (2026-12-08) the name resolves to casper again, so a renewal may succeed and keep an unused certificate alive, or fail HTTP-01 daily if Traefik does not answer the challenge for a name with no router; either way it should go. If its renewal fails, `CertificateExpiringSoon` fires for it from about 2027-02-21 (14 days before expiry, warning) and critical from 2027-03-04, if `traefik_tls_certs_not_after` covers a certificate no router uses (not checked; the three staging names' certificates likewise). Next time SSH is open, and before 2027-02-05, drop it with the script in [Expose a service through casper → Remove a hostname](../homelab/how-to/expose-service-through-casper.md#remove-a-hostname) (step 5, hostname `casper-test.enbraile.vip`).

### Decide where non-secret identifiers live: git or 1Password

Bucket names, B2 regions and endpoints are stored twice or inconsistently (2026-12-07): `dloez-tom-backups` and `eu-central-003` are committed in `BackupTarget/default`'s URL (Longhorn cannot read it from a Secret), while `Backblaze - Tom Backups` also holds `b2-region` for the `ExternalSecret` that builds `AWS_ENDPOINTS`, and the state items (`Backblaze - Tofu Casper State`, `Backblaze - Tofu Sully State`) hold `b2-bucket` and `b2-region` because the backend cannot take them from variables and `backend.hcl` must not be committed. Pick one rule and apply it everywhere. Recommended: git holds non-secret identifiers and 1Password only secrets, so the endpoint becomes a literal in the `ExternalSecret`, `region` leaves the Longhorn item, and `tofu-init.sh` carries the state bucket and region (changing the root `CLAUDE.md` rule on `backend.hcl` and the [casper → State](../homelab/explanation/casper.md#state) choice to keep the state bucket's name out of git). Rejected: Flux `postBuild.substituteFrom` from an ESO-made Secret, because ESO is installed by Flux later in the same chain and a fresh bootstrap would stall.

### Move `dj-data` onto `longhorn-encrypted`

`dj-data` (the dj bot's SQLite, 1 Gi) is the last volume on the unencrypted `longhorn-single-replica`, so its backups in `sully` are readable with the bucket's key ([architecture → Storage](../homelab/explanation/architecture.md#storage)). Longhorn cannot encrypt a volume in place: create a new PVC on `longhorn-encrypted`, scale the bot to 0, copy `/data` (including `dj.db-wal`) with a one-off pod mounting both volumes, point `homelab/apps/tom/dj.yaml` at the new claim, scale back up, check the bot, and only then delete the old PVC; its last backup in `sully` stays as a fallback until it ages out. Expect a few minutes of bot downtime. Afterwards `longhorn-single-replica` holds nothing and can be removed, and the architecture and dictionary entries for it updated.

### Size lyrics-timer's memory limit from its measured peak

`dj/lyrics-timer` was OOM-killed once on 2026-12-09 at 00:04 UTC against its 1536Mi limit (request 768Mi), most likely timing a long song with Whisper. Read its peak from the monitoring server (`max_over_time(container_memory_working_set_bytes{namespace="dj",container="lyrics-timer"}[7d])` in Perses, and `kube_pod_container_status_last_terminated_reason`), then set the limit about 25% above the real peak and the request at typical usage (the gnosis lessons in [architecture](../homelab/explanation/architecture.md)), in `homelab/apps/tom/dj.yaml`. Keep `limits.cpu: 2` and `nice 19`; `worker1` must keep room for the bot's audio. Acceptance: a week with no `OOMKilled` for it on the Kubernetes dashboard.

### Size pkmn-files' setup sidecar memory limit from its measured peak

The `setup` container of `pkmn/pkmn-files` (`/setup/setup.sh` in the silo image) was OOM-killed once on 2026-12-09 at 12:14 UTC against its 128Mi limit (request 16Mi). Read its peak the same way (`container="setup"`, `namespace="pkmn"`), then size the limit above it (likely 256Mi) and the request at typical usage in `homelab/apps/tom/pkmn-files.yaml`. Acceptance: a week with no `OOMKilled` for it on the Kubernetes dashboard.

### Move off the deprecated v1 Endpoints API

`kubectl -n blocky get endpoints` warns `v1 Endpoints is deprecated in v1.33+; use discovery.k8s.io/v1 EndpointSlice` on Kubernetes 1.37 (owner, 2026-12-09). Find what in the cluster still reads or writes v1 Endpoints, now that the API server is scraped: `sum by (group, version, resource, removed_release) (apiserver_requested_deprecated_apis)` in Perses, and `kubectl get --raw /metrics | grep apiserver_requested_deprecated_apis` for the requesting clients' view. Likely candidates are service-discovery clients such as Alloy's `discovery.kubernetes` with `role = "endpoints"` in the k8s-monitoring chart's rendered config, which can use `endpointslice` instead. Switch each one the repo controls, use `kubectl get endpointslices -l kubernetes.io/service-name=<service>` in any doc or check that lists a Service's endpoints, and note in the docs what remains outside the repo's control (upstream charts). Acceptance: `apiserver_requested_deprecated_apis{resource="endpoints"}` stops increasing for clients the repo configures.

### Stop local and CI applies of casper from racing

On 2026-12-09 the SSH rules a local `otofu apply -var ssh_allowed_cidrs=…` created on both `casper` servers were lost from the state, most likely because a `Casper OpenTofu` CI apply from a merge ran at the same time and wrote its own state over the local one: the `s3` backend on B2 has no locking ([casper → State](../homelab/explanation/casper.md#state)). The rules stayed at Vultr untracked, so closing SSH removed nothing and the next open failed with `This rule is already defined`; the owner deleted them by hand. Choose and apply a guard: OpenTofu's S3-native lock file (`use_lockfile = true`, if B2's S3 API supports the conditional writes it needs; check first), a CI concurrency group plus a documented rule never to apply locally while a `Casper OpenTofu` run is queued, or both. Acceptance: two overlapping applies cannot both write the state, or the docs make the overlap impossible by procedure; `create-casper.md` → Open SSH temporarily says how to recover orphaned rules.

## Ideas

### Homelab SSO with Zitadel Cloud

One login with central 2FA (passkeys or TOTP) for the homelab's own tools, for 1 to 10 people, from a hosted identity provider rather than one run on `tom` (owner, 2026-12-08: hosted, like hosted monitoring, so the login does not share the cluster's fate). Zitadel Cloud is the pick so far: its login is served from Google Cloud, while Auth0 and WorkOS serve theirs from Cloudflare addresses, which Spanish ISPs block during LaLiga matches ([casper → Why a VPS front door](../homelab/explanation/casper.md#why-a-vps-front-door)); Microsoft Entra ID Free is the fallback. Zitadel is open source, so self-hosting the same product stays an exit.

Scope it before building. Known so far:

- **Check first:** Zitadel Cloud's current free limit (sources disagree: about 100 daily active users in recent ones, monthly figures in older ones) and whether passkeys and TOTP are on the free plan; and whether Pangolin 1.27.2's Community Edition takes a generic OIDC identity provider for its dashboard and for resources with `sso-enabled`. If that is Enterprise-only, `casper`'s dashboard keeps its local login and SSO covers only `tom`'s apps.
- **Consumers:** Pangolin on `casper`; `tom`'s apps with OIDC support directly; apps without a login of their own through a forward-auth proxy on `tom` (for example oauth2-proxy pointed at Zitadel) attached to their `HTTPRoute`s. The client secrets reach the cluster through 1Password and ESO like every other secret.
- **Break-glass:** keep a local Pangolin admin with TOTP in 1Password. Talos, the Kubernetes API, Flux and 1Password itself never go behind SSO, so the cluster can always be recovered without it.
- **Not `enbraile`:** the `enbraile` apps keep their own sign-in (Better Auth in `home-api`, with Discord) for the friends who use them; a homelab admin login and a friend-facing app's login stay separate. At most, Zitadel could later become one more sign-in option in `home-api`, which is work in the `enbraile` repo.
