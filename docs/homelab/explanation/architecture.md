# Homelab architecture

Why the `tom` cluster is shaped the way it is. For what each file declares, read the manifests; this page covers the decisions between them.

## The reconcile chain

Flux applies four `Kustomization`s in a fixed order via `dependsOn`, defined in `clusters/tom/platform.yaml` (platform) and `clusters/tom/apps.yaml` (apps):

`infra-platform-crds` → `infra-platform-controllers` → `infra-platform-configs` → `apps`

Each stage produces the API types or running controllers the next one needs, so the order is a hard dependency, not a preference:

| Stage | Path | Produces | Next stage needs it because |
|-------|------|----------|-----------------------------|
| crds | `infrastructure/platform/crds` | Gateway API CRDs + Traefik gateway RBAC | controllers install resources of these kinds. |
| controllers | `infrastructure/platform/controllers` | external-secrets, cert-manager, MetalLB, Traefik, Longhorn (Helm) | configs are custom resources those controllers own. |
| configs | `infrastructure/platform/config` | `ClusterSecretStore`, `ClusterIssuer`, MetalLB pools, Traefik service, Longhorn `StorageClass` + gateway | apps consume all of these. |
| apps | `apps/tom` | blocky, dj, showdown, pangolin, home, pkmn | — |

- The crds and controllers stages set `wait: true`, so Flux blocks until each is *Ready* — CRDs established, HelmReleases healthy — before starting the next. The configs stage does not, so apps starts as soon as configs is applied, not when its HelmReleases are healthy. This trades a slower first bootstrap for a deterministic one: a config CR applied before its controller exists would only error and retry-loop.
- Ordering is enforced by `dependsOn`, not filesystem layout — the split into `crds` / `controllers` / `config` directories mirrors the three phases so the boundary is obvious.
- cert-manager's own CRDs ship with its Helm chart (`crds.enabled: true`), so only Gateway API CRDs need the dedicated first stage.
- **The Gateway API bundle version is coupled to Traefik's minor version.** Traefik pins the spec version it supports (v3.7 → Gateway API v1.5, standard channel — check the shipped Traefik image version, not the chart docs, which can lag) and its provider silently stops programming Gateways when a CRD it watches is missing — the symptom is every `Gateway` stuck at `Waiting for controller` and Traefik serving its default self-signed certificate. Bump the `standard-install.yaml` URL in `crds/gateway-api/` in the same change as any Traefik chart major.

## Secret flow

No plaintext secret lives in git. Secrets are pulled from 1Password at runtime by the External Secrets Operator (ESO):

1. One bootstrap secret is seeded by hand: `1password-service-token-tom` (a 1Password service-account token) in the `external-secrets` namespace. This is the single trust root.
2. `ClusterSecretStore/1password` (`config/1password-cluster-secret-store.yaml`) uses that token via the 1Password SDK to read the `Homelab - Tom` vault.
3. `ExternalSecret`s reference the store and materialize native Kubernetes `Secret`s (`creationPolicy: Owner`) — e.g. the Cloudflare API token for cert-manager, and the Discord webhook for Flux alerts. Each sets `refreshInterval: 24h`.

Decisions:

- **One human-provided secret.** Everything else derives from the vault, so rotating a credential happens in 1Password and propagates on the next sync — nothing to re-commit.
- **Every `ExternalSecret` refreshes once a day (`refreshInterval: 24h`), and a changed item is pulled at once by a forced sync:** `kubectl -n <namespace> annotate externalsecret <name> force-sync=$(date +%s) --overwrite`. **Why:** 1Password caps service accounts at 1,000 requests per 24 hours for the whole account on a personal plan, shared by the cluster's token and the `casper` and `sully` CI tokens. The 1Password SDK provider makes at least one request per `remoteRef`, so the cluster's 38 fields refreshed hourly used at least 912 a day and, on 2026-12-08, exhausted the cap: every `ExternalSecret` showed `SecretSyncedError` and both workflows failed to plan. Daily, it uses about 38 plus retries. A `Secret` keeps its last synced value while its `ExternalSecret` is in error, so an outage of 1Password or of the cap delays only rotation. Once the cap resets, ESO may keep failing with "rate limit exceeded" without sending a request (`op service-account ratelimit` shows nothing used): its cached 1Password client keeps the error. Restart it with `kubectl -n external-secrets rollout restart deploy/external-secrets`, which reconciles every `ExternalSecret` at once (seen 2026-12-08). A new or changed `remoteRef` syncs when Flux applies it, since a spec change triggers a refresh.
- **ESO must be up before any `ExternalSecret`**, which is why external-secrets is a controller (stage 2) and the store is a config (stage 3).
- **No `ExternalSecret` may live in `clusters/tom/`.** The flux-system Kustomization dry-runs everything it applies, so on a fresh cluster an `ExternalSecret` there fails validation before ESO's CRDs exist and deadlocks the entire chain at bootstrap. The Discord-webhook `ExternalSecret` therefore lives in the config stage (`config/flux-discord-webhook.yaml`); `alerts.yaml` keeps only the `Provider`/`Alert`, whose CRDs ship with Flux itself.

## Ingress and TLS

Every web app is reached over HTTPS at `<app>.dloez.dev` through the same four pieces:

- **MetalLB** (L2) hands out LAN IPs from a pool (`config/ip-pools.yaml`). Bare metal has no cloud load balancer, so MetalLB fills that role. `traefik-custom` pins `192.168.1.19` as the single ingress entrypoint; blocky's DNS service pins `192.168.1.18`.
- **Traefik** is the `GatewayClass` (`gatewayClassName: traefik`). It runs with the Kubernetes Gateway provider **on** and the legacy Ingress provider **off** — the cluster is Gateway-API-only. Traefik's built-in service is disabled in favor of the explicit `traefik-custom` service so the MetalLB IP is declared, not guessed.
- **cert-manager** issues a per-host certificate through `ClusterIssuer/cloudflare-issuer` (Let's Encrypt ACME, **DNS-01** via Cloudflare). DNS-01 was chosen over HTTP-01 so certificates issue without exposing an inbound HTTP challenge endpoint.
- Each app declares a `Gateway` (a `web`/HTTP + `websecure`/HTTPS listener) and `HTTPRoute`s. HTTP→HTTPS is redirected twice over: a Traefik entrypoint redirect (`web`→`websecure`) and a per-route `RequestRedirect` (301). The Gateway terminates TLS with the secret cert-manager wrote.
- **A catch-all for unknown names.** `*.dloez.dev` resolves to `192.168.1.19` for any name, so a mistyped or retired host still reaches Traefik. The one exception is `pangolin.dloez.dev`, `casper`'s dashboard, whose own public records point at `casper` ([casper → DNS](casper.md#dns)). `config/wildcard-gateway.yaml` adds a `*.dloez.dev` HTTPS listener with a wildcard certificate and no routes: an unknown name gets a valid certificate and Traefik's plain 404 instead of a warning about `TRAEFIK DEFAULT CERT`. Each app's own listener has an exact hostname, which Traefik prefers, so apps keep their own certificates.

Why Gateway API over Ingress: it is the successor API, keeps routing — redirects and path rewrites — declarative and portable, and avoids Traefik-proprietary CRDs.

## Network policies

NetworkPolicy is enforced (2026-12-08) by [kube-network-policies](https://kube-network-policies.sigs.k8s.io/), which Talos deploys beside Flannel because `base.patch.yaml` sets `cluster.network.cni.flannel.kubeNetworkPoliciesEnabled`. Before that, Flannel accepted policies and enforced none.

- **Only pods a policy selects are restricted.** Today that is Flux's own policies in `flux-system` and the site connector's in `pangolin` ([tom and casper → The trust boundary](tom-casper-tunnel.md#the-trust-boundary)).
- **Traffic from root processes on the node is never filtered**, which covers the kubelet's probes (an explicit `meta skuid 0 accept` rule in its nftables setup, read in the project's source; on v1.1.2 the Flux controllers, behind an ingress policy that does not list the node, kept passing their probes after enforcement went on).
- **It runs as a `kube-network-policies` container in Talos's `kube-flannel` DaemonSet**, (v1.1.2 on Talos 1.14.5) with the project's default flags, so it fails open (`--fail-open` defaults to true): if the container is down, traffic passes unfiltered. Turning the option on or off reaches the cluster only through `talosctl upgrade-k8s`, which re-applies Talos's bootstrap manifests (run with the current version to change nothing else).
- **UDP to port 53 of a ClusterIP Service is not filtered** (observed 2026-12-08 on v1.1.2): a pod whose egress policy allows only `kube-dns` still got an answer from `blocky-dns`'s ClusterIP, and the agent logged no verdict for it, while the same query to blocky's pod IP, its LAN IP or `8.8.8.8` was dropped. It matches the agent's DNS workaround for a netfilter conntrack race (`--netfilter-bug-1766-fix`, on by default, which Talos does not let us change). Count every in-cluster DNS server as reachable from every pod.
- **Talos 1.14's `KubeFlannelCNIConfig` document is not used.** It is accepted only on control plane machines and refuses to coexist with `cluster.network` in the v1alpha1 config, which holds the pod and service subnets; the legacy `cluster.network.cni` field still works and is one line in the shared patch.

## Image automation

blocky's container tag is updated by Flux, but changes land through a reviewed PR, never a direct push to `main`:

1. `ImageRepository/blocky` scans `ghcr.io/0xerr0r/blocky` every 5m.
2. `ImagePolicy/blocky` picks the newest release tag (`vX.Y.Z`, semver).
3. `ImageUpdateAutomation/blocky` rewrites the tag on the line marked `# {"$imagepolicy": "flux-system:blocky"}` in `apps/tom/blocky.yaml` (Setters strategy) and pushes it to the branch **`image-automation-tom-blocky`** — not `main`.
4. CI turns that branch into a titled, `dloez`-assigned PR; on merge Flux reconciles `main` and rolls blocky forward, and CI deletes the branch. Branch naming is `image-automation-<cluster>-<app>` — see the [general CI reference](../../general/reference/ci.md).

Decisions:

- **PR-gated, not auto-merged** — for blocky. A homelab still wants a human glance at an image bump before it hits the only DNS server on the network.
- **dj and showdown are the exception: their automations push straight to `main`.** `ImageUpdateAutomation/dj` (`clusters/tom/dj-image-automation.yaml`, and `lyrics-timer` beside it for `ghcr.io/dloez/enbraile-lyrics-timer`) follows `ghcr.io/dloez/enbraile-dj-bot`, built by the `enbraile` repo on every push to its `main`, and commits the newest `main-<timestamp>-<sha>` tag directly, so the bot deploys on push like the rest of `enbraile`. This works under the `main` ruleset only because Flux pushes with its deploy key, which the ruleset lets bypass (see [conventions](../../general/reference/conventions.md#pull-requests)); their review gate is `enbraile`'s own `main`. `ImageUpdateAutomation/showdown` (`clusters/tom/showdown-image-automation.yaml`) does the same for `ghcr.io/dloez/enbraile-showdown`, and `ImageUpdateAutomation/enbraile-production` (`clusters/tom/enbraile-image-automation.yaml`) deploys the `enbraile` apps, home, pkmn, the Showdown client and the DJ panel, through six policies (`enbraile-home-api`, `enbraile-pkmn-api`, `enbraile-pkmn-web`, `enbraile-showdown-web`, `enbraile-dj-panel-api`, `enbraile-dj-panel-web`) sharing the `app: enbraile-production` label. The Showdown client joined `enbraile-production` rather than the server's `showdown` automation because its commit message template separates several changed tags, and the client and server images can be built from the same `enbraile` push. Each automation carries a `policySelector` on its policy's `app` label; without it, the blocky automation would also rewrite dj's tag onto the blocky PR branch, since both scan `homelab/apps/tom`.
- The `image-automation-<cluster>-<app>` convention encodes enough for CI to generate the PR title and to scope branch cleanup.

## The blocky app

The LAN's DNS server and ad blocker: one [Blocky](https://0xerr0r.github.io/blocky/) pod behind the MetalLB IP `192.168.1.18`, which the router's DHCP hands out. It replaced Pi-hole in December 2026.

- **Why Blocky over Pi-hole.** Its whole state is one YAML file (`apps/tom/blocky-config.yaml`), with no web UI, database or init script to keep in step, and it serves DNS over TLS (DoT) itself. DoT matters for Android: with Private DNS on *Automatic* (the default), Android probes every DHCP-provided server on port 853 and sends its queries, encrypted, to the ones that answer. While the LAN also handed out `1.1.1.1` and the filter had no DoT, phones sent everything to Cloudflare and skipped the filter. Offering DoT on the filter was not enough on its own: Android split its encrypted queries between Blocky and Cloudflare, so the router also blocks encrypted DNS to `1.1.1.1` (next point).
- **The router rule.** `1.1.1.1` stays in DHCP as a plain-DNS fallback for when Blocky is down, so the router (its admin login, *IP Filter*) has a rule that discards TCP and UDP from LAN to `1.1.1.1/32` on ports `443`–`853`. Android's DoT (853) and DoH (443) checks against Cloudflare fail, Blocky is the only encrypted server left, and plain DNS on port 53 still reaches `1.1.1.1` when Blocky is down. Without this rule, phones on *Automatic* leak again; recreate it after a router swap or factory reset.
- **No web UI.** Every query is logged to the pod's stdout (`kubectl -n blocky logs deploy/blocky`), with the client IP, the answer and why (`BLOCKED (ads: …)`, `CUSTOM DNS`, `CACHED`). `externalTrafficPolicy: Local` keeps the real client IP in those lines.
- **Lists.** StevenBlack's hosts plus HaGeZi Pro (`ads`, the same two lists Pi-hole ran) and HaGeZi's encrypted-DNS list (`encrypted-dns`), which blocks the names of public DoH/DoT resolvers so browsers cannot switch to them behind the filter's back. The cost: a device with Private DNS pinned to a public provider (`dns.google`, `one.one.one.one`) cannot resolve that name at home and loses DNS until it is set back to *Automatic* or *Off*. Lists reload every 4h; on startup the pod does not answer until they have loaded.
- **Local names.** `customDNS` answers `controlplane1.tom`, `worker1.tom` and `blocky.dloez.dev` (the DoT hostname, for a device that pins Private DNS to it).
- **Upstreams are DoT** (`1.0.0.1`, `8.8.8.8`; not `1.1.1.1`, whose encrypted ports the router rule blocks), and `bootstrapDns` names plain IPs so Blocky never depends on itself to download its lists.
- **Unprivileged ports.** The container runs as non-root under the `restricted` Pod Security level, so it listens on `5353` and `8853`; the Service maps them to `53` and `853`.
- **Config changes restart the pod.** The ConfigMap comes from a `configMapGenerator` in `apps/tom/kustomization.yaml`, so its name carries a content hash and editing the file rolls the Deployment. Blocky does not reload its config on its own.
- **Assume the DoT certificate is read only at startup.** cert-manager renews `blocky-tls` 30 days before it expires, and Blocky's docs describe no certificate reload, so it likely keeps serving the old one until the pod restarts. Image bumps restart it often enough; Android's *Automatic* mode does not check the certificate anyway, only a device pinned to `blocky.dloez.dev` does.

## The dj app

The `enbraile` group's Discord music bot: one Node pod (gateway, voice, yt-dlp, ffmpeg, SQLite on a 1 Gi `longhorn-single-replica` volume), a `lyrics-timer` pod, and beside them its web panel, `dj-panel-web` and `dj-panel-api`. Its owning docs are in the `enbraile` repo (`docs/dj/bot/`, `docs/dj/timer/`, `docs/dj/panel/`).

- **The bot is public through `casper` at `bot.dj.enbraile.vip`** (owner, 2026-12-09). Listeners' browsers open the bot's live socket, and the owner's PC dials the bot for hearing and speech, so the bot needs a public name. The blueprint resource `bot` serves `bot.dj.enbraile.vip` (a `<role>.<app>` name, resolved by the wildcard `*.dj.enbraile.vip` in `casper`'s `dns.tf`; [tom and casper → DNS](tom-casper-tunnel.md#dns-a-wildcard-to-casper)) from `dj.dj.svc.cluster.local:8080`, with SSO off since the bot checks its own tickets and `INTERNAL_SECRET`, and its health check on `/healthz`, the path its readiness probe uses. The bot's `PUBLIC_URL` is that name, so the live-socket URL it hands browsers is `wss://bot.dj.enbraile.vip/<module>/live`. It replaced a Tailscale Funnel at `dj.<tailnet>.ts.net` (a `tailscale` pod with its own RBAC, ConfigMap and auth key), so no app on `tom` uses Tailscale any more. Traefik on `casper` keeps WebSockets open past its 30-minute `readTimeout`, as for the Showdown server.
- **`lyrics-timer` times song lyrics on the CPU, beside the bot.** It runs Whisper on `worker1`, the only node that takes workloads, so it is held to 2 CPUs (`limits.cpu`) and runs at the lowest priority (`nice 19`), leaving the bot's audio the rest; it needs no Service, since it dials the bot at `http://dj.dj.svc.cluster.local:8080/dj/connect` with `INTERNAL_SECRET`. Its image, `ghcr.io/dloez/enbraile-lyrics-timer`, deploys like the bot's (`clusters/tom/lyrics-timer-image-automation.yaml`). Timing on the owner's PC was ruled out by the owner (2026-12-02).
- **Secrets from the `Enbraile - Discord Bot` 1Password item** (read by the `ExternalSecret` and `Secret` that keep the Kubernetes name `discord-bot-enbraile`) (`bot-token` and `internal-secret`) through the usual ExternalSecret.
- **`Recreate`, one replica:** two copies would both join voice with the same bot token.
- **The panel is public through `casper`, in the bot's namespace.** The blueprint resource `dj` serves `dj.enbraile.vip` from `dj-panel-web.dj.svc.cluster.local:8080` (nginx with the panel's static build on port 8080), with SSO off and its health check on `/api/health`, which nginx passes to `dj-panel-api`. The API has no public name of its own: it reads the reader from `home-api` in-cluster and calls the bot at `http://dj.dj.svc.cluster.local:8080` with `INTERNAL_SECRET`, read from the bot's own `discord-bot-enbraile` Secret, as `lyrics-timer` does, so it adds no 1Password read. The browser's live socket goes to the bot at `bot.dj.enbraile.vip`, also through `casper`. Both panel images come from `enbraile-production`. It lives in `dj` because, as with pkmn's frontend and API in `pkmn`, an app's pieces share its namespace, and the panel's only backend is the bot.

## The showdown app

The `enbraile` group's private Pokémon Showdown: the server (one Node pod on port 8000) and, beside it, its client (`showdown-web`, nginx serving the static build on port 8080). Its owning docs are in the `enbraile` repo (`docs/pkmn/showdown/`).

- **The server is public through `casper`, like the client** (owner, 2026-12-08). The blueprint resource `showdown-server` serves `server.showdown.enbraile.vip` (a `<role>.<app>` name, resolved by the wildcard `*.showdown.enbraile.vip` in `casper`'s `dns.tf`; [tom and casper → DNS](tom-casper-tunnel.md#dns-a-wildcard-to-casper)) from `showdown.showdown.svc.cluster.local:8000`, with SSO off and its health check on `/`, the path the pod's probes use. The client, served at `showdown.enbraile.vip`, has players' browsers connect there over websockets on 443. It replaced a Tailscale Funnel at `showdown.<tailnet>.ts.net`, so the group's Showdown no longer depends on Tailscale and every public name it has is under `enbraile.vip`. Traefik on `casper` keeps WebSockets open past its 30-minute `readTimeout` (the connector's own WebSocket to `casper` stayed connected 43 and 80 minutes on 2026-12-08); a player's connection held over 30 minutes is checked after the merge.
- **The server's name is IPv4 only** (2026-12-09). Showdown does not support IPv6 addresses: at the pinned server commit `ip-tools.ts` `ipToNumber` returns null for one ("IPv6, which PS does not support") and `getHost` throws `Bad IP address`, so a player whose browser reached `casper` over IPv6 crashed the server's `socketConnect` and `User.rename` for that connection, and their challenges never arrived. Through Funnel every player had come over IPv4. `server.showdown.enbraile.vip` therefore has its own A record in `dns.tf` (`local.ipv4_only_hostnames`) and no AAAA: a name with its own record is not answered by the `*.showdown` wildcard, so an IPv6 lookup finds nothing and browsers connect over IPv4, which Traefik forwards as the player's address. The client, `showdown.enbraile.vip`, keeps IPv6.
- **No volume.** The server keeps nothing it cannot rebuild, so a restart loses only live battles.
- **`SHOWDOWN_PROXY_IPS` is the pod network (`10.244.0.0/16`).** The site connector, whose pod is on that network, passes on the `X-Forwarded-For` Traefik on `casper` sets, so with it set the server sees each player's public IP rather than the connector's (checked with `/whois` through the former Funnel on 2026-11-30). Without it, every player would share one address for Showdown's per-address limits and locks.
- **Secrets from the `Enbraile - Showdown` 1Password item** (`login-public-key`, `site-secret`).
- **A `startupProbe` guards the liveness probe**, giving the first boot up to three minutes before liveness can restart the pod. This is a precaution. Nobody has measured the arm64 boot time.
- **The client is public through `casper` too.** The blueprint resource `showdown-web` serves `showdown.enbraile.vip` from `showdown-web.showdown.svc.cluster.local:8080`, with SSO off and its health check on `/`. Its `DNSEndpoint` (a CNAME to the client's former Vercel project) was removed on 2026-12-08; since the server's name sits below it, it has its own A and AAAA records to `casper` in `casper`'s `dns.tf` rather than relying on `*.enbraile.vip`.
- **The client's nginx passes `/~~<id>/action.php` and `/replays/<id>` to pkmn's API in-cluster** (`SITE_API_URL`, `http://pkmn-api.pkmn.svc.cluster.local:8080`), and fetches the sprites and sounds the build does not ship from the public B2 mirror (`SHOWDOWN_ASSETS_URL`). It renders its config from those two values at start into `/tmp`, an `emptyDir`, so the root filesystem stays read-only.

## The pangolin app

The site connector that links `tom` to Pangolin on `casper`, from Pangolin's `pangolin-cli` Helm chart. It dials out, so it needs no Gateway or open port, and it serves `enbraile.vip` hostnames, declared in a blueprint in its HelmRelease. Its owning doc is [tom and casper](tom-casper-tunnel.md).

## The home app

The `enbraile` root site in production: the sign-in API (Better Auth over a SQLite file of its own), which also serves the root site's one page, at the apex `enbraile.vip`. One Node pod in namespace `home`. Its owning docs are in the `enbraile` repo (`docs/home/site/`, and `docs/general/how-to/cut-home-and-pkmn-over-to-tom.md` for the cutover).

- **Public through `casper`, not Funnel.** Its name sits under `enbraile.vip`, where the apps' sign-in cookie lives, so it is served by Pangolin, with Pangolin's SSO off since the API signs people in itself.
- **The blueprint resource `home`** has `full-domain: enbraile.vip`, the base domain itself: Pangolin 1.27.2 accepts the apex for the config-file domain and routes `Host(enbraile.vip)`, and Traefik gets its certificate over HTTP-01 like any other name. It targets `home-api.home.svc.cluster.local:8080` with its health check on `/api/health`, which answers without credentials, as the pod's readiness probe does.
- **A second, internal port, 8081, on the Service and never in the blueprint.** It serves the identity API that pkmn's API calls in-cluster with `internal-secret` as a bearer token; with the secret unset the app does not open it.
- **Secrets from the `Enbraile - Home API` 1Password item** (`better-auth-secret`, production's own value, which signs every session cookie and must never change; `discord-client-id`, `discord-client-secret`, `internal-secret`).
- **Its cookie is production's:** `AUTH_COOKIE_PREFIX=enbraile` on `AUTH_COOKIE_DOMAIN=enbraile.vip`, and `TRUSTED_ORIGINS` names the pkmn and DJ panel sites, whose readers start and finish their Discord sign-in here.
- **A SQLite file on a 1 Gi `longhorn-encrypted` volume (`home-api-data`, backed up nightly with every other volume), opened by one process,** so `Recreate` and one replica: the old pod closes the file before the new one opens it. The app runs its migrations at start, and closes the file on `SIGTERM`, folding its write-ahead log back in. The manifest landed with `replicas: 0`, and the data, converted from Neon's Postgres, was loaded in the cutover window before the first start.
- **A memory limit and no CPU limit**, as the gnosis lessons below say, and a read-only root filesystem: the app writes only to `/data`.

## The pkmn app

The `enbraile` pkmn site in production at `pkmn.enbraile.vip`: its API (one Node pod over a SQLite file) and its frontend (nginx serving the static build on the same origin, passing `/api/` and `/.well-known/` to the `pkmn-api` Service, the latter for the site's MCP clients), in namespace `pkmn`. Its owning docs are in the `enbraile` repo (`docs/pkmn/site/`).

- **One blueprint resource, `pkmn`,** targets the frontend, `pkmn-web.pkmn.svc.cluster.local:8080`, with SSO off and its health check on `/api/health`, which nginx passes to the API. The API has no public name of its own.
- **Its sign-in is home's, in-cluster** (`home-api.home.svc.cluster.local`, 8080 and 8081), and `HOME_INTERNAL_SECRET` is read from `Enbraile - Home API`'s `internal-secret`. The Showdown server is reached in-cluster too (`SHOWDOWN_SERVER_URL`), and `SHOWDOWN_SECRET` is read from `Enbraile - Showdown`'s `site-secret`, so neither shared value is copied.
- **Secrets from the `Enbraile - Pkmn API` 1Password item:** `oauth-client-secret`, `b2-key-id`, `b2-application-key`, `b2-region` (`sully`'s `dloez-tom-pkmn-site`, restricted to the hand-made production bucket `pkmn-site-enbraile`), `showdown-login-key` (its public half lives only in `Enbraile - Showdown`, as the server's `login-public-key`). The ExternalSecret builds `S3_ENDPOINT` as `https://s3.<region>.backblazeb2.com`, and the bucket's name is a plain value in the manifest.
- **A SQLite file on a 2 Gi `longhorn-encrypted` volume (`pkmn-api-data`, backed up nightly with every other volume), opened by one process,** so `Recreate` and one replica. The app migrates the file at start, sweeps the bucket in-process every day at 04:00 UTC, and closes the file on `SIGTERM`. The API landed with `replicas: 0`, because an API started over an empty file would sweep the production bucket at 04:00 UTC and delete every file older than a day that no row names, which with an empty file is every file. Only a converted file may ever be under it.
- **Its object store, `pkmn-files`, in the same namespace** (`apps/tom/pkmn-files.yaml`, 2026-12-09), to take the site's files over from B2: PGSTY Silo (the maintained MinIO fork, `pgsty/silo` pinned by tag and digest, arm64 published) in one pod on a 20 Gi `longhorn-encrypted` volume, `pkmn-files-data`, which the nightly backup covers like every volume. It sits beside the API because it serves only pkmn. It runs as uid 1000 with a read-only root filesystem, stores under `/data/store` (not the volume's root, which holds `lost+found`), turns its console off (`MINIO_BROWSER=off`) and limits its global CORS fallback to `https://pkmn.enbraile.vip`. A `setup` container beside it runs `apps/tom/pkmn-files-setup.sh` from a generated ConfigMap at every start, so a change to the script rolls the pod and applies again: it makes the bucket `pkmn-site-enbraile`, refuses to go on if the bucket's versioning is on (a delete must remove the file), writes the policy `pkmn-site-enbraile` (list the bucket and its open multipart uploads; get, put, delete and abort uploads under it), adds the API's user and attaches it, and sets the bucket's CORS rule (`PUT`, `GET`, `HEAD`, any header, `ETag` exposed, max age 3600, origin `https://pkmn.enbraile.vip`); then it sleeps. Every step is idempotent, checked by running it twice locally. Its secrets come from the `Enbraile - Pkmn Files` item: `root-user`, `root-password` (the store's admin), `api-key-id`, `api-secret-key` (the API's user).
- **The store's public name, `files.pkmn.enbraile.vip`,** is the blueprint resource `pkmn-files` on port 9000, because browsers upload and download straight from it with presigned URLs. The DNS wildcard `*.enbraile.vip` answers it, since nothing else exists below `pkmn.enbraile.vip`; pkmn is not in `apps_with_subnames` or the wildcard-certificate list, so the name gets a certificate of its own over HTTP-01. Until the site's `S3_*` move to it, production's files stay on B2 and nothing uses the store.
- **Memory limits and no CPU limits,** sized from a local run of the image: the API peaked at about 215 MiB ingesting a save zip and 115 MiB under a burst of page reads, against a 512 Mi limit; nginx stays near 25 MiB. Both run with a read-only root filesystem: the API writes only to `/data`, nginx only to an `emptyDir` at `/tmp`.

## DNS records

Nothing on `tom` writes DNS records. Every record is declared in git, in one of two places:

- **Public records are in `casper`'s OpenTofu root** (`infrastructure/terraform/casper/dns.tf`): every `enbraile.vip` record and the dashboard's `pangolin.dloez.dev`, applied by the `Casper OpenTofu` workflow ([casper → DNS](casper.md#dns)). A new public app name needs no record, since `*.enbraile.vip` covers it ([tom and casper → DNS](tom-casper-tunnel.md#dns-a-wildcard-to-casper)).
- **LAN names are Blocky's**, its `customDNS` in `apps/tom/blocky-config.yaml` ([The blocky app](#the-blocky-app), [Ingress and TLS](#ingress-and-tls)).
- **Never proxied.** Every public record stays DNS-only (grey cloud), because Spanish ISPs block Cloudflare's IPs during LaLiga matches.

Decisions:

- **external-dns was removed** (owner, 2026-12-09). It ran in the config stage from 2026-11-30 (`crd` source, `upsert-only`, TXT registry with owner `tom` and prefix `_externaldns.`, `enbraile.vip` only) to publish one `DNSEndpoint`, `showdown.enbraile.vip`'s CNAME to Vercel, which went on 2026-12-08. Every other public record belongs to `casper`'s root, because `casper` must come up while `tom` is down, so external-dns had nothing left to publish while it kept a token with DNS:Edit on `enbraile.vip` inside the cluster. Its chart's CRDs (`dnsendpoints.externaldns.k8s.io`, `dnsrecords.externaldns.k8s.io`) came from the chart's `crds/` directory, and Helm never deletes those on uninstall, so removing the HelmRelease left them behind to delete by hand. The manifest is in git history.
- **cert-manager's Cloudflare token reaches `dloez.dev` only** (owner, 2026-12-09). `Cloudflare - Cert Manager Token` is read only by `ClusterIssuer/cloudflare-issuer`, which issues `dloez.dev` certificates (`blocky.dloez.dev`, `longhorn.dloez.dev`, `*.dloez.dev`), so it holds Zone:Read and DNS:Edit on `dloez.dev` alone. Both are needed: cert-manager's Cloudflare solver looks the zone up before it writes the `_acme-challenge` TXT record ([cert-manager → Cloudflare](https://cert-manager.io/docs/configuration/acme/dns01/cloudflare/) lists `Zone - DNS - Edit` and `Zone - Zone - Read`, and names a missing Zone:Read as the cause of its "requires permission ... to list zones" error). A certificate for another zone needs that zone added to the token first.

## The retired gnosis app

From August to November 2026 `apps/tom/gnosis.yaml` ran a Gnosis Chain validator: Nethermind (execution), a Lighthouse beacon (consensus), and a Lighthouse validator client, with keys delivered through the usual ESO flow. It was the cluster's heaviest workload and the reason worker1's storage was sized as it is. It was removed after the validator was voluntarily exited, because Gnosis governance (GIP-153) retires the chain's own validator set when Gnosis Chain becomes a rollup settled on Ethereum. The manifest is in git history.

What it taught, still true for any workload here:

- **Never run a signing key "highly available".** A validator ran `replicas: 1`, `strategy: Recreate`, and Lighthouse doppelganger protection, because a rolling-update overlap with two live signers is slashable.
- **A CPU *limit* throttles even when the node is idle.** The chain clients set CPU requests but no limits: a limit held them in CFS throttle with spare cores on the node and starved their APIs. Requests already guarantee a fair share under contention; memory limits stay, since OOM is a real failure mode and throttling is only latency.
- **The memory *request* sets eviction order.** The kubelet ranks Burstable pods by usage above request, so a request well below real usage makes the most important pod the first to be evicted. Size requests at real usage.
- **Read `anon` in `memory.stat`, not `memory.current`.** `memory.current` counts reclaimable page cache, so a healthy database always looks nearly full. On this drive, though, a cache too small for its working set shows up as I/O pressure, so read the reclaim rate against `io.pressure` before shrinking or growing anything.
- **Memory can be resized in place** with `kubectl patch pod <pod> --subresource resize`, without a restart. It edits the Pod, not the Deployment, so the same value must also be committed or the next recreation reverts it.
- **Don't mutate Flux-owned objects from inside the cluster.** A `CronJob` that ran `kubectl rollout restart` stamped the pod template, Flux reverted it, and every run restarted the pod twice.
- **Pin by digest when a tag floats.** A fix that existed only on Lighthouse's `unstable` channel was pinned by image digest, because the floating tag would have moved onto arbitrary development builds.

## Storage

Longhorn provides dynamic block storage. The default `StorageClass` is `longhorn-encrypted`: one replica, encrypted (owner, 2026-12-07).

| Class | Replicas | Encrypted | Use |
|-------|----------|-----------|-----|
| `longhorn-encrypted` | 1 | yes | default; every new volume |
| `longhorn-single-replica` | 1 | no | volumes created before 2026-12-07 (`dj-data`) |
| `longhorn` | 3 | no | the chart's own class; never used |

- **Encrypted by default because the volumes leave the house.** Longhorn backs every volume up to `sully` ([sully](sully.md)); a backup of an encrypted volume stays encrypted, so B2 holds only ciphertext and a leaked bucket key reads nothing. Longhorn encrypts with LUKS (`aes-xts-plain64`), worker1's CPU has the ARMv8 AES instructions, and an encrypted test volume attached and wrote on Talos 1.14 (2026-12-07): Talos ships `dm_crypt`, and Longhorn handles the rest.
- **One key for every volume.** The passphrase lives in the `Longhorn - Volume Encryption` item of `Homelab - Tom` (with a copy in the owner's private vault) and reaches Longhorn as `Secret/longhorn-crypto` through an `ExternalSecret` whose `deletionPolicy: Retain` keeps the Secret if the item vanishes. **Losing it makes every encrypted volume and every backup of one unreadable.** A PVC on the class stays `Pending` until that Secret exists.
- **Existing volumes cannot be encrypted in place.** `dj-data` stays on `longhorn-single-replica` until it is migrated by copying its data to a new volume.
- **The chart's own `longhorn` class still exists but is never the default** (`persistence.defaultClass: false`). The chart marks it default unless told otherwise, and it asks for 3 replicas, which one worker can never place. Until 2026-12-07 it was the cluster's default by mistake. `longhorn-manager` renders it from the chart's `longhorn-storageclass` ConfigMap, so it changes only through Helm values.
- With a **single worker**, cross-node replication is impossible — extra replicas would only duplicate data on the same disk. One replica is the honest setting and saves space.
- Trade-off: no in-cluster redundancy; losing the worker's disk loses volume data. Acceptable for a homelab, and the worker reserves a Talos user volume (`persistent-cluster-data`) for it.
- **worker1's drive is the weak point: a DRAM-less QLC NVMe that stalls under sustained write load.** All replicas run in the one `instance-manager` process on worker1, so a stall takes every volume down at once, ext4 journals abort, and Longhorn auto-salvages them on recovery. It happened several times in 2026 while the gnosis app was running, in two forms:
  - *Controller reset:* `nvme nvme0: ... QID 0 timeout, reset controller` in `talosctl dmesg`. `engineReplicaTimeout` is raised to 30s (default 8s) to ride this out. The setting is read when an engine starts, so an attached volume keeps its old value until it is detached and reattached.
  - *Silent stall:* nothing from the `nvme` driver, SMART `NumErrLogEntries` ticks up by one, the Longhorn iSCSI devices (`sd*`) fail with I/O errors and remount read-only, and the node's own filesystems can wedge too (`kubectl logs`/`exec` time out, pods stuck in D state, sometimes the node goes `NotReady`). Only a power-cycle recovers that case; a graceful `talosctl reboot` cannot unmount the stuck filesystems. `talosctl reboot --mode powercycle` has also returned success without rebooting, so confirm uptime afterwards.
  - The durable fix is a drive with DRAM/PLP or a second node so `numberOfReplicas` can be 2.
- **`nodeDrainPolicy` is `always-allow`.** Longhorn's default, `block-if-contains-last-replica`, keeps a zero-disruption PodDisruptionBudget on the `instance-manager` of any node holding a volume's last replica. With one worker that is every volume, and the replica has nowhere to move, so the policy protects nothing and only makes every drain hang — including the one `talosctl upgrade` runs. Draining `worker1` takes the volumes offline until it returns; their data stays on its disk. Revert to the default once a second worker lets `numberOfReplicas` be 2.
- **Most platform controllers run BestEffort and yield first under contention.** MetalLB, cert-manager, and the Longhorn CSI sidecars set no requests, so an unbounded workload squeezes them first. Longhorn's `instance-manager` carries its own request, which keeps a guaranteed share of the disk path. MetalLB's `speaker` is the one to watch, since it answers ARP for the LoadBalancer IPs; the `frr` container's restart count is cosmetic because the pools use `L2Advertisement`, not BGP.
- **The `persistent-cluster-data` disk is registered with Longhorn imperatively, not via GitOps** — Longhorn's `Node` CR is created at runtime by the manager, so the disk is added by a `kubectl patch` in the [bootstrap how-to](../how-to/bootstrap-cluster.md) (step 7). This is the one post-bootstrap manual step besides the 1Password token seed; forgetting it faults every PVC larger than the 100 GB default disk.


### Backups

Every Longhorn volume is backed up to `sully`'s `dloez-tom-backups` bucket, and that is the only backup mechanism on `tom` (owner, 2026-12-07): no app-level dumps or per-app jobs. How much can be lost is set by the job's schedule alone; raise the schedule rather than add dumps.

- **`RecurringJob/nightly-backup`:** `task: backup`, `cron: '0 5 * * *'` (UTC), `retain: 14`, `concurrency: 1`, group `default`. Longhorn puts every volume that has no recurring job into the `default` group, so new volumes are covered without labels. One volume at a time, at night, because worker1's NVMe stalls under sustained writes (above). Backups are incremental after the first.
- **`BackupTarget/default`** points at `s3://dloez-tom-backups@eu-central-003/` with `Secret/longhorn-backup-target`. It is managed directly, not through the chart's `defaultBackupStore` values, because Longhorn's docs do not say whether those values update a target that already exists.
- **Credentials:** the `dloez-tom-longhorn` B2 key, declared in `sully` and restricted to the bucket ([sully → Credentials](sully.md#credentials-and-vaults)), copied into `Backblaze - Tom Backups` (`b2-key-id`, `b2-application-key`, `b2-region`) in `Homelab - Tom`. The `ExternalSecret` builds `AWS_ENDPOINTS` from the region as `https://s3.<region>.backblazeb2.com`.
- **What a restore gives back:** a whole volume as of the last backup, so up to 24 hours are lost. Backups are in Longhorn's format, so reading them needs a Longhorn cluster, and a backup of an encrypted volume needs `Secret/longhorn-crypto` too.
- **Proof:** a backup counts only once it has been restored. [Test a restore](../how-to/test-tom-restore.md) restores one next to the original and checks it; first done 2026-12-07 for `dj-data` and for an encrypted volume. Repeat it after Longhorn or Talos upgrades and every few months.
- **Retention:** Longhorn deletes backups beyond 14; the bucket's lifecycle rule then deletes the hidden versions a day later ([sully → Buckets](sully.md#buckets)).

---

Up: [Homelab index](../index.md) · Related: [Bootstrap](../how-to/bootstrap-cluster.md), [Dictionary](../reference/dictionary.md)
