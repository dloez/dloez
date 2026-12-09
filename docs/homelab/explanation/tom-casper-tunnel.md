# tom and casper

How the `tom` cluster serves public `enbraile.vip` hostnames through Pangolin on `casper`, and why each piece is declared where it is. For `casper` itself, see [casper](casper.md); to add a hostname, see [expose a service through casper](../how-to/expose-service-through-casper.md); to set the link up the first time, see [connect tom to casper](../how-to/connect-tom-to-casper.md).

## Who dials whom

Nothing on the home network listens for inbound traffic. One pod on `tom`, the site connector in the `pangolin` namespace, dials out to `casper`:

1. It opens a WebSocket to Pangolin's API at `https://pangolin.enbraile.vip` and authenticates with the site's ID and secret.
2. Pangolin answers with Gerbil's address and keys, and the connector opens a WireGuard tunnel to `pangolin.enbraile.vip` on UDP 51820. The tunnel runs in the connector's own userspace network stack, so the pod needs no capability and no host network.
3. It sends its blueprint over the WebSocket (see [Resources are a blueprint](#resources-are-a-blueprint)), and Pangolin creates or updates the resources it declares.

A public request then goes: client → Traefik on `casper` (TLS, CrowdSec, Badger) → Gerbil → the WireGuard tunnel → the connector pod → the target Service in the cluster, by its cluster DNS name. Responses return the same way. Versioned static files of `pkmn.enbraile.vip` and `showdown.enbraile.vip` are answered by the cache on `casper` once stored, without crossing the tunnel ([casper → Cache](casper.md#cache)). If the tunnel drops, the connector reconnects by itself; while it is down, Pangolin's resources for the site fail.

## The connector: `pangolin-cli`, from Pangolin's Helm chart

`apps/tom/pangolin.yaml` runs Pangolin's `pangolin-cli` chart through a Flux `HelmRelease` (owner asked for the official chart, 2026-12-07). Decisions, checked against Pangolin's docs and the chart source on 2026-12-07:

- **`pangolin-cli`, not Newt.** Pangolin's Kubernetes docs call the `pangolin-cli` chart the recommended way to run sites on Kubernetes and keep the Newt chart for existing deployments. Both run the same connector code: `pangolin-cli up site` embeds Newt and accepts the same flags and environment variables, and a site's ID and secret work with either. Choosing the recommended one now avoids a migration later.
- **Chart `0.1.1` from `https://charts.fossorial.io`**, the newest published. The docs page still names `0.1.0`; `0.1.1` only fixes a chart label. The Newt chart is at `1.6.1` (its docs page names `1.6.0`).
- **Image `docker.io/fosrl/pangolin-cli:0.23.0`, pinned by digest.** The chart defaults to `0.20.0`; `0.23.0` is the newest release (2026-11-19), embedding Newt `1.20.1` instead of `1.20.0`. Its manifest list carries `linux/arm64`, checked with `docker buildx imagetools inspect`. The official image never updates itself (it sets `NEWT_SYSTEM_SUBSTRATE=CONTAINER`), so the digest is what runs until a pull request changes it.
- **Restricted Pod Security.** The chart runs as uid 65534 with a read-only root and no capabilities, but sets no seccomp profile, so the container context is restated in `global.securityContext` with `RuntimeDefault`. Pangolin's docs label the namespace `baseline`; `restricted` works because nothing here needs the native WireGuard interface.
- **One replica, `Recreate`.** Pangolin's docs say to run only one connector per site, and the chart has no strategy setting, so a Flux post-renderer sets `Recreate` on its Deployment: an upgrade stops the old pod before the new one connects, a few seconds of downtime instead of two connectors with one identity.
- **Clients and the built-in SSH server off** (`disableClients`, `disableSSH`). The site only serves public resources; Pangolin clients and SSH resources are not used, so the connector offers neither.
- **No Service.** The chart's default Service exposes UDP 51820 for Pangolin clients, which are off, so it is disabled.
- **An `emptyDir` for its config file.** The connector caches its credentials in a config file when it connects; with a read-only root and no writable path it only logs an error. The credentials come from the Secret on every start, so nothing needs to survive a restart and no Longhorn volume is used.

## The site is created by hand once

**The site was meant to create itself with a provisioning key, but provisioning keys are an Enterprise Edition feature** (checked in Pangolin 1.27.2's source, 2026-12-07). The connector side is open source: the `newt/register` exchange of a key for an ID and secret is in the open routes, and the chart has a `provisioningKey` value. But the routes that create, list and delete keys are only in `server/private/`, which the Community Edition image `casper` runs (`fosrl/pangolin:1.27.2`, built with `BUILD=oss`) does not contain, and the dashboard only enables them on the `ee` image with an unlocked license (`tierMatrix.siteProvisioningKeys`). Pangolin's provisioning page does not say this; the source does.

So the site is created once in the dashboard, and its ID and secret go into 1Password ([connect tom to casper](../how-to/connect-tom-to-casper.md)). That is one manual step per site, and a site is long-lived.

Alternatives not taken:

- **Switch `casper` to the Enterprise Edition.** It is free for personal use but needs a license key on the `ee` image. It would also not make provisioning fully declarative here: chart `0.1.1` renders `provisioningKey` as a literal environment value with no Secret reference, so the key would sit in the HelmRelease values or the Deployment, and the generated credentials would need a Longhorn volume (`configPersistence` with a PVC) to survive a reschedule. Reconsider only if a second site is ever needed.
- **Create the site through Pangolin's Integration API.** It is in the Community Edition, but it must be turned on (`flags.enable_integration_api`) and exposed on `casper`, and an API key with rights over the organization would have to live somewhere. That is more exposure than one dashboard click saves.

## Credentials

- **1Password item `Pangolin - Tom Site` in `Homelab - Tom`**, fields `site-id` and `site-secret`, copied from the dashboard when the site is created. The cluster's `ClusterSecretStore` reads them and `ExternalSecret/pangolin-site` writes `Secret/pangolin-site` with `SITE_ID`, `SITE_SECRET` and `PANGOLIN_ENDPOINT`.
- **The endpoint is not secret.** `https://pangolin.enbraile.vip` is a literal in the ExternalSecret's template, because the chart reads all three values from one Secret when `auth.existingSecretName` is set.
- **The site secret is stronger than it looks.** It cannot log in to the dashboard or call Pangolin's API, but a connector holding it can send a blueprint, and Pangolin applies a site's blueprint to the whole organization (`handleApplyBlueprintMessage` passes the site's `orgId`): it can create or overwrite any public resource whose identifier it names, including its authentication settings. Treat it like an admin credential for public resources. The Pangolin admin login itself is the owner's personal credential, in the owner's private vault, not in either homelab vault (owner, 2026-12-07).
- **Rotating the secret:** regenerate it on the site in the dashboard, update the 1Password item, then delete the connector pod once ESO has synced (within a day, or annotate the ExternalSecret with `force-sync`), since environment variables are read only at start.

## Resources are a blueprint

Every public hostname that leads into `tom` is declared in the blueprint in `apps/tom/pangolin.yaml` (`blueprintData` of the site instance), so adding or changing one is a reviewed pull request. The chart writes it to a ConfigMap mounted at `/etc/pangolin/blueprint/blueprint.yaml`, and the connector passes it with `BLUEPRINT_FILE`, Pangolin's declarative mode. What that means, read from Pangolin's docs and the source of Pangolin 1.27.2 and Newt 1.20.1 (2026-12-07):

- **When it is applied.** The connector sends the whole file on every connect and again whenever the file changes (it watches it with fsnotify, debounced half a second). The chart mounts the ConfigMap as a directory, not with `subPath`, so the kubelet's update reaches the pod about a minute after Flux changes the ConfigMap. If a change does not show up, deleting the connector pod applies it on the next connect.
- **Matching.** Each key under `public-resources` is the resource's identifier (`niceId`). Pangolin creates the resource if no resource in the organization has that identifier, and otherwise updates it to match: a dashboard edit to a blueprint resource is overwritten on the next apply. Resources made in the dashboard with other identifiers are left alone.
- **Removing an entry does not delete the resource.** Pangolin's blueprint code never deletes resources; it only prunes targets of a resource it is updating. After removing an entry from the blueprint, delete the resource in the dashboard too, after the connector has sent the new blueprint, or its next reconnect recreates it ([expose a service through casper → Remove a hostname](../how-to/expose-service-through-casper.md#remove-a-hostname)).
- **Its certificate outlives it.** Traefik v3.7 keeps every certificate it issued in `acme.json` and tries to renew each one 30 days before expiry, daily, whether or not a router still uses the hostname (`renewCertificates` in its ACME provider). Once the records are gone every attempt fails HTTP-01, so a removed hostname's certificate is dropped from `acme.json` by hand before then.
- **An empty blueprint is `public-resources: {}`.** The chart refuses a `blueprintFile` with empty `blueprintData`, and Pangolin's schema rejects a section that is `null` (a bare `public-resources:`) but accepts an empty map, which applies nothing. Keeping the mount with an empty map means the first resource is one entry, not a chart change.
- **Targets default to this site.** A target applied from a site's blueprint needs no `site`; it is the site that sent it. Targets name the Service by its full cluster DNS name (`<service>.<namespace>.svc.cluster.local`), which the connector resolves through the pod's DNS.
- **What it can declare for a public HTTP resource** (schema in `server/lib/blueprints/types.ts`): `name`, `mode: http`, `full-domain`, `enabled`, `ssl`, `host-header`, `tls-server-name`, `forward-identity-headers`, `request-headers` and `response-headers`, `load-balancing-strategy`, `rules` (`allow`, `deny` or `pass`, matching `ip`, `cidr`, `path`, `country`, `country_is_not`, `asn`, `region` or `method`), `auth` (`sso-enabled`, `sso-roles`, `sso-users`, `whitelist-users`, `password`, `pincode`, `basic-auth`, `auto-login-idp`) and per-target `healthcheck` (path, port, interval, timeout, expected status, headers). Maintenance pages and mTLS are Enterprise Edition. Passwords and PINs in a blueprint would be in this public repo, so resources here never use them.
- **Pangolin's own authentication is off unless a blueprint turns it on.** `sso-enabled` defaults to `false` in the schema, but each resource sets it explicitly so a reader sees it. The `enbraile` APIs do their own authentication; Pangolin's SSO would put a login page in front of `fetch` calls from browsers and Vercel.

## Rate limits and request size caps

**Neither can be declared per resource in Pangolin 1.27.2** (checked in the blueprint schema and Pangolin's docs, 2026-12-07). There is no rate-limit or body-size field in a blueprint or on a resource. What exists:

- **`traefik.additional_middlewares` in `apps/casper/config/config.yml`** adds Traefik middlewares, defined in `config/traefik/dynamic_config.yml`, to every resource router Pangolin generates. It is global, not per resource, and it is not set today.
- **`traefik.rate_limit`** only rate-limits Pangolin's browser gateway (SSH, RDP and VNC in the browser), not HTTP resources.
- **Resource `rules`** can block by path, method, IP or country, which is access control, not a rate.
- **CrowdSec** already bans abusive clients on every hostname (see [casper → CrowdSec](casper.md#crowdsec)).

So a per-API limit belongs in the API itself on `tom`, and a limit for every public hostname at once would be one change in `apps/casper/` through `additional_middlewares`. Neither is built yet; the backlog tracks it.

## DNS: a wildcard to casper

Each public hostname needs DNS-only A and AAAA records pointing at `casper`, which Traefik needs before it can get the hostname's certificate over HTTP-01. **A wildcard `*.enbraile.vip` gives them to every name at once** (owner, 2026-12-08): `infrastructure/terraform/casper/dns.tf` holds A and AAAA records for the wildcard, the apex `enbraile.vip` (which a wildcard does not cover) and the dashboard `pangolin.enbraile.vip`, plus, for an app with `<role>.<app>` names, its own name and wildcard (below), and nothing per hostname. Exposing a hostname is one blueprint entry ([expose a service through casper](../how-to/expose-service-through-casper.md)).

Why: until then each hostname was a line in `local.app_hostnames` in `dns.tf` (2026-12-07) as well as its blueprint entry, and the records had to be applied before Flux applied the blueprint. Traefik makes its HTTP-01 attempt when the router appears and does not retry a failure by itself, so a blueprint that landed before its records left the hostname on Traefik's default certificate. That happened at the `enbraile` cutover on 2026-12-08, and only restarting Traefik on `casper` made it try again. With the wildcard, every name resolves to `casper` before any blueprint entry exists, so the race cannot happen.

The cost, accepted: every unused name under `enbraile.vip` now reaches `casper`, where scanners and typos get a 404 from the catch-all router, behind CrowdSec, instead of no answer: since 2026-12-09 under a wildcard certificate rather than Traefik's default one ([casper → Certificates](casper.md#certificates)). Per-host certificates are still issued only for names in the blueprint that no wildcard certificate covers.

- **An explicit record overrides the wildcard**, for the name and every name below it. `showdown.enbraile.vip` kept pointing at Vercel for that reason until its `DNSEndpoint` and records went on 2026-12-08.
- **Names follow the app** (owner, 2026-12-08). An app's frontend is `<app>.enbraile.vip`; any other public name of the app is `<role>.<app>.enbraile.vip` (the Showdown server is `server.showdown.enbraile.vip`; a separate pkmn API would be `api.pkmn.enbraile.vip`). The name says which app it belongs to, and a role can be added without inventing a new top-level name.
- **An app with sub-names gets its own records and its own wildcard** (owner, 2026-12-08). `*.enbraile.vip` covers one label only, so `server.showdown.enbraile.vip` needs records of its own. And any record below `showdown.enbraile.vip` makes that name exist in DNS (RFC 4592), so `*.enbraile.vip` stops answering for the frontend `showdown.enbraile.vip` too. Each app in `local.apps_with_subnames` in `dns.tf` (today `dj` and `showdown`) therefore gets A and AAAA records for `<app>.enbraile.vip` (resource `cloudflare_dns_record.app`) and for `*.<app>.enbraile.vip` (`cloudflare_dns_record.app_subnames`), so every later `<role>.<app>` name needs only its blueprint entry. The wildcard depends on the app's records so one apply creates the parent first: if the child existed first, resolvers could cache a negative answer for the live frontend for up to the zone's negative TTL (30 minutes).
- **Alternatives not taken:** keeping one line per hostname, ordered in two pull requests (the race above); and external-dns on `tom` with a `DNSEndpoint` per hostname, because the records belong to `casper`'s root, which must not depend on the cluster ([casper → DNS](casper.md#dns)), external-dns is upsert-only, so a removed hostname would leave its record behind, and it would publish an address OpenTofu owns.

## The trust boundary

- **`casper` sees plaintext.** Traefik on `casper` terminates TLS and forwards requests through the tunnel as HTTP, so anyone controlling `casper` can read and change the traffic of every hostname behind it. That is the price of a front door that is not a CDN, and the reason the server reads only its own vault and its SSH stays closed.
- **The connector reaches whatever its pod reaches.** Pangolin tells the connector which targets to proxy to, and the connector dials them from inside the cluster. Someone with the Pangolin admin login, or control of `casper`, could add a resource in the dashboard that targets any address the pod can reach, such as another namespace's Service or the LAN. The blueprint does not prevent this, since it never removes resources it did not declare. So the NetworkPolicy `pangolin-site` in `apps/tom/pangolin.yaml` limits the pod's egress to `casper`'s IPv4 on UDP 51820 and TCP 443, cluster DNS, and port 8080 of the pods behind the blueprint's targets, and denies it all ingress (owner, 2026-12-08). A resource added in the dashboard then reaches nothing else: no other Service, node or LAN address, except UDP port 53 of in-cluster DNS Services such as `blocky-dns`, which the policy engine does not filter ([architecture → Network policies](architecture.md#network-policies)); only a raw UDP resource could use that, and `casper` allows none (`allow_raw_resources: false`, [casper → Host](casper.md#host)). Every target needs its own egress entry ([expose a service through casper](../how-to/expose-service-through-casper.md) step 3). `casper`'s IPv4 is written into the policy, so a rebuilt `casper` with a new address needs the policy changed before the tunnel comes back ([restore casper](../how-to/restore-casper.md#rebuild-from-nothing)); IPv6 is left out because the cluster is IPv4-only. Enforcement: [architecture → Network policies](architecture.md#network-policies).
- **Whoever controls the blueprint controls public resources.** The blueprint is applied with the site's identity to the whole organization, so merging to `main` (the owner, and Flux's deploy key, which bypasses the ruleset; only `casper`'s own stack is protected from that, see [casper → Trust](casper.md#stack-updates-are-pulled-like-flux)) or holding the site secret is enough to change any public resource on `casper`. The secret therefore lives only in 1Password and the cluster Secret, and the merge stays the review gate, as it is for everything Flux deploys.

## What the first rollout showed

`casper-test.enbraile.vip`, a throwaway resource pointing at a `whoami` echo server in the `pangolin` namespace, proved the path on 2026-12-07 and was then removed. Facts from it:

- **The connector runs on the CM5 nodes.** The `linux/arm64` image of `pangolin-cli` 0.23.0 connected, applied the blueprint and served traffic.
- **WebSockets pass through Pangolin, Badger and CrowdSec.** A WebSocket upgrade to `/echo` on the resource answered `101`, so APIs that need WebSockets (Showdown's, for one) can go behind `casper` unchanged.
- **Latency is small.** The first request through the tunnel took about 0.28 s including a fresh TLS handshake, measured from the owner's home network in Spain, which reaches Madrid and comes back home through the tunnel.
- **A lookup before the records existed was cached as "no such name"** by the cluster's Blocky for up to the zone's negative TTL (1800 seconds). With the [wildcard](#dns-a-wildcard-to-casper) a name under `enbraile.vip` always resolves, so this no longer arises.

To test the path again without a real service, the how-to keeps the echo server as a [temporary recipe](../how-to/expose-service-through-casper.md#a-temporary-echo-server).

---

Up: [Homelab index](../index.md) · Related: [casper](casper.md), [Architecture](architecture.md), [Connect tom to casper](../how-to/connect-tom-to-casper.md), [Expose a service through casper](../how-to/expose-service-through-casper.md)
