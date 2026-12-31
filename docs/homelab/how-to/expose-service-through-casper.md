# Expose a service through casper

Give a Service running on `tom` a public `enbraile.vip` hostname through Pangolin on `casper`, or take one away. Each hostname is one reviewed entry in the connector's blueprint: the wildcard record `*.enbraile.vip` already resolves every name to `casper`. For why, see [tom and casper](../explanation/tom-casper-tunnel.md).

## Prerequisites

- The tunnel set up once ([connect tom to casper](connect-tom-to-casper.md)): the site `tom` online in the dashboard.
- The Service running in the cluster, answering plain HTTP on a known port. Note its full name, `<service>.<namespace>.svc.cluster.local`.
- `kubectl` pointed at `tom`.
- The hostname is one the wildcard covers (see [Names the wildcard does not cover](#names-the-wildcard-does-not-cover)).

## Names the wildcard does not cover

- **The apex `enbraile.vip`.** A wildcard never matches the name it hangs from, so the apex has its own A and AAAA records in `homelab/infrastructure/terraform/casper/dns.tf`. The dashboard, `pangolin.dloez.dev`, is in another zone with records of its own.
- **A name with a record of its own.** Any record at a name, or at a name below it, wins over the wildcard. A record added by hand in Cloudflare stays until it is deleted there: public records belong in `dns.tf` ([architecture → DNS records](../explanation/architecture.md#dns-records)).
- **A name below a name that exists.** `*.enbraile.vip` answers a name at any depth (`a.b.c.enbraile.vip` resolves to `casper`) only while no name between them exists (RFC 4592). Once anything exists below `<app>.enbraile.vip`, such as the `_acme-challenge.<app>` TXT record of the app's wildcard certificate, the DNS wildcard answers neither `<app>.enbraile.vip` nor the names below it. An app with `<role>.<app>` names therefore gets its own records first; see [Add a `<role>.<app>` name](#add-a-roleapp-name).
- **A name with no blueprint entry is not an error.** It resolves to `casper`, where Traefik's catch-all router `unknown-name` answers it with an empty `404` under a wildcard certificate, through CrowdSec. That is what scanners and typos get. A name deeper than any wildcard certificate (`a.b.enbraile.vip` where `b` has no `*.b.enbraile.vip` certificate) gets the same 404 under Traefik's default certificate ([casper → Certificates](../explanation/casper.md#certificates)).

## Choose the name

An app's frontend is `<app>.enbraile.vip`; any other public name of the app is `<role>.<app>.enbraile.vip`, such as `server.showdown.enbraile.vip` (owner, 2026-12-08; [tom and casper → DNS](../explanation/tom-casper-tunnel.md#dns-a-wildcard-to-casper)).

## Add a `<role>.<app>` name

A `<role>.<app>` name already resolves through `*.enbraile.vip`, but its certificate is another matter: a certificate's wildcard covers one label, so the app needs a wildcard certificate `*.<app>.enbraile.vip` of its own, and issuing that writes a TXT record below `<app>.enbraile.vip`, which takes the app's names out of the DNS wildcard unless the app has records of its own. If the app is already in `local.apps_with_subnames` in `homelab/infrastructure/terraform/casper/dns.tf` and in the wildcard list of the router `unknown-name` (today `dj` and `showdown`), skip to [Add a hostname](#add-a-hostname). An app may also stay out of the list on purpose, as `pkmn` does for `files.pkmn.enbraile.vip` (2026-12-09): while nothing else exists below `<app>.enbraile.vip`, the DNS wildcard answers the role name, which then gets a certificate of its own over HTTP-01 like any name no wildcard certificate covers; adding a second role name, or the app's wildcard certificate later, means the steps below first. Otherwise:

1. **Add the app to the list, in a pull request of its own.** Add `"<app>"` to `local.apps_with_subnames`. One apply then creates A and AAAA records for `<app>.enbraile.vip` and, after them, for `*.<app>.enbraile.vip`. The first pair matters: once anything exists below `<app>.enbraile.vip` (the second pair, or the certificate's challenge record), `*.enbraile.vip` no longer answers for `<app>.enbraile.vip`, so without its own records the app's frontend would stop resolving. Check the plan the `Casper OpenTofu` workflow comments on the pull request.
2. **Merge it and wait for the apply.** The workflow applies on `main`, with `ssh_allowed_cidrs` empty, so it also closes `casper`'s SSH if it was open.
3. **Check both names resolve to casper** before any blueprint entry uses the new name:

   ```sh
   dig @1.1.1.1 +short A <app>.enbraile.vip
   dig @1.1.1.1 +short A <role>.<app>.enbraile.vip
   dig @1.1.1.1 +short A pangolin.dloez.dev
   ```

   All three print the same address.

4. **Give the app its wildcard certificate**, so its role names ride it instead of each waiting on HTTP-01: [change casper → Add a wildcard certificate for an app with role names](change-casper.md#add-a-wildcard-certificate-for-an-app-with-role-names). The certificate `*.enbraile.vip` does not cover `<role>.<app>.enbraile.vip`.
5. Continue with [Add a hostname](#add-a-hostname).

## Add a hostname

1. **Check the name resolves to casper:**

   ```sh
   dig @1.1.1.1 +short A api.enbraile.vip
   dig @1.1.1.1 +short A pangolin.dloez.dev
   ```

   Both print the same address. If they differ, the name has a record of its own; see [Names the wildcard does not cover](#names-the-wildcard-does-not-cover).

2. **Add the resource.** On a branch, add an entry under `public-resources` in the `blueprintData` of `homelab/apps/tom/pangolin.yaml`, replacing the `{}` while the blueprint is empty. The key is the resource's permanent identifier; keep it short, lowercase and stable, because renaming it creates a new resource:

   ```yaml
   public-resources:
     api:
       name: api
       mode: http
       full-domain: api.enbraile.vip
       auth:
         sso-enabled: false
       rules:
         - action: pass
           match: cidr
           value: 172.16.0.0/12
         - action: deny
           match: country_is_not
           value: ES
       targets:
         - hostname: api.api.svc.cluster.local
           port: 8080
           method: http
           healthcheck:
             hostname: api.api.svc.cluster.local
             port: 8080
             path: /healthz
   ```

   - Leave `site` out of the target: it defaults to `tom`, the site applying the blueprint.
   - `sso-enabled: false` serves the API without Pangolin's login. Set it to `true` only for a page people open in a browser and should sign in to Pangolin for. A hostname with a cache router in `homelab/apps/casper/config/traefik/dynamic_config.yml` (today `pkmn`, `dj` and `showdown`) must lose that router before SSO is turned on, because a cached file is served without Pangolin's checks ([casper → Cache](../explanation/casper.md#cache)).
   - Keep both `rules` as they are: they make the hostname answer only Spain, and let `casper`'s cache fill from its own network ([tom and casper → Spain only](../explanation/tom-casper-tunnel.md#spain-only)). Without them it answers every country.
   - The health check is optional. While it fails, Pangolin takes the target out of service and the hostname returns errors, so point it at a path that answers 200 without credentials, or leave it out.
   - Never put `password`, `pincode` or `basic-auth` in the blueprint: the repository is public.
   - Rate limits and request size caps cannot be declared here at Pangolin 1.27.2: every resource router Pangolin generates gets `casper`'s rate limits, 20 requests a second per address with bursts of 60 and 30 at once, and `casper` caps no body size, so the app refuses bodies too large for it ([tom and casper → Rate limits and request size caps](../explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)). A hostname that also gets a cache router needs a fill router named after its resource's ID, and one that needs other limits a router of its own, as `monitoring.dloez.dev` has ([casper → Rate limits](../explanation/casper.md#rate-limits)).

3. **Let the connector reach the target.** In the same file, the NetworkPolicy `pangolin-site` allows the connector's egress only to the pods it lists. Add the target's pods to its last egress rule, a `namespaceSelector` and `podSelector` pair, and the pods' container port to that rule's `ports` if it is not 8080:

   ```yaml
   - namespaceSelector:
       matchLabels:
         kubernetes.io/metadata.name: api
     podSelector:
       matchLabels:
         app: api
   ```

   Without it the connector cannot reach the target: the health check fails and the hostname answers `502` or `503`. The policy matches pods after the Service is resolved, so use the pods' labels and container port, not the Service's.

4. **Open the pull request and merge it.** Flux updates the blueprint ConfigMap on its next run (`flux reconcile kustomization apps --with-source` to hurry it), the kubelet refreshes the mounted file within about a minute, and the connector resends the blueprint. If a wildcard certificate covers the hostname (`<app>.enbraile.vip`, or `<role>.<app>.enbraile.vip` for an app in the wildcard list), Traefik serves it that certificate and orders nothing. Otherwise it requests the hostname's own certificate over HTTP-01, which passes because the name already resolves to it.

5. **Confirm Pangolin accepted it:**

   ```sh
   kubectl -n pangolin logs deploy/pangolin-site-pangolin-cli-tom --since=10m | grep -i blueprint
   ```

   `Blueprint file changed, resending...` with no `Blueprint application failed` line means it was applied; a failure line carries Pangolin's validation message. If nothing was resent after a few minutes, delete the connector pod; it sends the blueprint again when it reconnects.

   **After changing an existing resource, also check that its tunnel listener came back.** The connector closes and reopens a changed target, and may never reopen it (below). Its log then shows `Replacing existing target` with no `Started tcp proxy to <target>` after it, and the hostname answers `502`. Probe it with new connections more than 90 s after the change, because connections `casper` already holds open can keep answering for a while. The fix is to delete the connector pod, which drops every public app of `tom` for a few seconds.

6. **Probe it from outside**, once the hostname answers. In a pull request of its own, add a `target` block for it to `prometheus.exporter.blackbox "public_apps"` in `homelab/apps/casper-monitoring/config/alloy/config.alloy`: `name` and the `app` label are the resource's identifier, `address` is `https://<hostname><path>` with the `healthcheck` path from its blueprint entry, and `module` is `http`, which passes on a `2xx`. A path the resource's rules deny publicly needs another path and a module that tells the app's answer apart, as `pkmn-files`' `http_s3_denied` does ([casper → The monitoring server](../explanation/casper.md#the-monitoring-server)). Squash-merge it ([change casper → Change the monitoring stack](change-casper.md#change-the-monitoring-stack)); within a few minutes the app shows `up` in Public Edge's Apps from outside row. Without it, `PublicAppDown` never fires for the app.

## Remove a hostname

Removing an entry from the blueprint does not delete the resource in Pangolin, and Traefik on `casper` keeps the hostname's certificate after the resource is gone. The name itself keeps resolving to `casper` through the wildcard, so there is no record to remove. The order matters:

1. **Remove its probe, then merge the blueprint change.** First, in a pull request of its own that is squash-merged, remove the hostname's `target` block from `prometheus.exporter.blackbox "public_apps"` in `homelab/apps/casper-monitoring/config/alloy/config.alloy`, or `PublicAppDown` fires for it once the resource is gone. Then delete the entry from `blueprintData` (put back `public-resources: {}` if it was the last one), its pods' entry in the NetworkPolicy `pangolin-site`, and anything that only served it, in a pull request. Merge it.
2. **Wait until the connector has the new blueprint:** the log shows `Blueprint file changed, resending...` after the merge, or delete the connector pod. Deleting the resource before that is undone: the connector would send the old blueprint again on its next reconnect and recreate it.
3. **Delete the resource in the dashboard.** Open Resources and delete the resource with that identifier. Until then it keeps routing to its target.
4. **Drop the certificate from Traefik's store**, if the hostname had one of its own (one issued before the wildcard certificates of 2026-12-09, or a name no wildcard covers); a hostname that rode a wildcard has nothing to drop. Traefik v3.7 renews every certificate in `acme.json` whether or not a router still uses it, starting 30 days before expiry, and the name still resolves to `casper`, so it would go on renewing a certificate nothing serves. Next time SSH is open ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)):

   ```sh
   ssh root@$IP 'cd /srv/pangolin && docker compose stop traefik && python3 - api.enbraile.vip <<"EOF"
   import json, os, sys
   p = "config/letsencrypt/acme.json"
   d = json.load(open(p))
   for r in d.values():
       r["Certificates"] = [c for c in r.get("Certificates") or [] if c["domain"]["main"] != sys.argv[1]]
   t = p + ".new"
   with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
       json.dump(d, f, indent=2)
   os.replace(t, p)
   EOF
   docker compose start traefik'
   ```

   Nothing else needs it: the certificate expires by itself, and a hostname added again later gets a new one.

## Verification

- The hostname answers through the tunnel with a Let's Encrypt certificate, its own or a wildcard that covers it, without Pangolin's login in front:

  ```sh
  curl -sS -o /dev/null -w '%{http_code} %{time_total}s\n' https://api.enbraile.vip/healthz
  echo | openssl s_client -connect api.enbraile.vip:443 -servername api.enbraile.vip 2>/dev/null | openssl x509 -noout -issuer -dates -ext subjectAltName
  ```

  Expect the API's own status code, and a Let's Encrypt certificate naming the hostname or a wildcard that covers it (`*.enbraile.vip`, or `*.<app>.enbraile.vip`). A `302` to `pangolin.dloez.dev/auth/…` means the resource has Pangolin's authentication on; an empty `404` with an `x-casper-revision` header is the catch-all, so the resource does not exist yet; a certificate error means its certificate was not issued (see [Troubleshooting](#troubleshooting)); a `502` or `503` means the connector cannot reach the target or its health check fails. For scale, the first request to the test hostname took about 0.28 s including a fresh TLS handshake, from the owner's home network in Spain.

- If the API uses WebSockets, the upgrade passes:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' --max-time 5 https://api.enbraile.vip/<websocket path>
  ```

  Expect `101`. Frames can be exchanged by hand with `npx wscat -c wss://api.enbraile.vip/<websocket path>`.

- The dashboard lists the resource on site `tom` with the declared settings, and no resource exists for a hostname you removed.

- Public Edge's Apps from outside row shows the new app `up`, and no longer lists one you removed.

- After a removal, the hostname gets the catch-all's empty `404` under a wildcard certificate, like any name without a resource.

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Every name, known or not, under `enbraile.vip` or under an app in the wildcard list gets Traefik's default certificate (`TRAEFIK DEFAULT CERT`), while hostnames with their own certificate work | The wildcard certificates were not issued: the ACME token is missing on `casper`, or the copy there was revoked after a rotation | Place or fix the token: [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token). |
| The hostname still gets Traefik's default certificate (`TRAEFIK DEFAULT CERT`) minutes after its blueprint entry merged and Pangolin accepted it, and no wildcard covers it (or the wildcards are missing, row above) | Traefik tries HTTP-01 when the router appears and again only when its configuration next changes or it restarts, so a failed attempt, for example when the name did not resolve to `casper` yet, can leave it there | Restart Traefik on `casper` with SSH open ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)): `ssh root@$IP 'cd /srv/pangolin && docker compose restart traefik'`. Without SSH, disable the resource in Pangolin's dashboard and enable it again, which also makes Traefik try again. Let's Encrypt allows at most 5 failed validations per hostname per hour, so find why it failed (`docker compose logs traefik`) before retrying more than once or twice. |
| A hostname answers `502` after its blueprint entry changed, while its health check is healthy and the Service answers inside the cluster | The connector closed the target's listener to replace it and did not open it again. Its health check goes straight to the Service, not through the tunnel, so it does not notice. Seen 2026-12-31, when `pkmn`'s health-check path changed: `pkmn.enbraile.vip` was down for about 19 minutes | `kubectl -n pangolin delete pod` the connector's pod, then check that its log has a `Started tcp proxy` line for every target |

## A temporary echo server

To test the path before a real service exists, expose `whoami` (`docker.io/traefik/whoami`, published for `linux/arm64`), which answers `/` with the request as it saw it, `/health` with 200, and `/echo` with a WebSocket echo. Add these to `homelab/apps/tom/pangolin.yaml` with a hostname such as `casper-test.enbraile.vip`, following [Add a hostname](#add-a-hostname), including its entry in the NetworkPolicy `pangolin-site` (namespace `pangolin`, `app: whoami`); remove all of it afterwards following [Remove a hostname](#remove-a-hostname).

```yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: whoami
  namespace: pangolin
spec:
  replicas: 1
  selector:
    matchLabels:
      app: whoami
  template:
    metadata:
      labels:
        app: whoami
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 65534
        runAsGroup: 65534
        seccompProfile:
          type: RuntimeDefault
      automountServiceAccountToken: false
      containers:
        - name: whoami
          image: docker.io/traefik/whoami:v1.12.0@sha256:c4717a8d1f0134a7444e24f881160e033991f23027c6c5a9a3f8fd22e70d1d44
          args: ['--port', '8080']
          ports:
            - name: http
              containerPort: 8080
          resources:
            requests:
              cpu: 5m
              memory: 16Mi
            limits:
              memory: 64Mi
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ['ALL']
---
apiVersion: v1
kind: Service
metadata:
  name: whoami
  namespace: pangolin
spec:
  selector:
    app: whoami
  ports:
    - name: http
      port: 80
      targetPort: http
```

Its blueprint entry targets `whoami.pangolin.svc.cluster.local` on port 80 with `sso-enabled: false`. It runs as uid 65534 on port 8080 because the image is `scratch` and would otherwise run as root on port 80, which the `restricted` namespace rejects. `curl https://<hostname>/` prints the request with `X-Forwarded-For` holding the caller's public address, and the WebSocket check above against `/echo` prints `101`.

---

Up: [Homelab index](../index.md) · Related: [tom and casper](../explanation/tom-casper-tunnel.md), [Connect tom to casper](connect-tom-to-casper.md), [Change casper](change-casper.md)
