# Expose a service through casper

Give a Service running on `tom` a public `enbraile.vip` hostname through Pangolin on `casper`, or take one away. Each hostname is two reviewed lines: its records in `casper`'s OpenTofu root and its resource in the connector's blueprint. For why, see [tom and casper](../explanation/tom-casper-tunnel.md).

## Prerequisites

- The tunnel set up once ([connect tom to casper](connect-tom-to-casper.md)): the site `tom` online in the dashboard.
- The Service running in the cluster, answering plain HTTP on a known port. Note its full name, `<service>.<namespace>.svc.cluster.local`.
- Approval rights on the `Casper` GitHub environment, and `kubectl` pointed at `tom`.

## Add a hostname

**Do not look the hostname up before its records exist.** A lookup that gets "no such name" is cached by every resolver on the way, the cluster's Blocky included, for up to the zone's negative TTL (the SOA minimum of `enbraile.vip`, 1800 seconds), so the name keeps failing for up to 30 minutes after the records appear. If it happens, clear Blocky's cache with `kubectl -n blocky exec deploy/blocky -- /app/blocky cache flush`, or test against a resolver that never saw the name (`dig @1.1.1.1 …`).

1. **Add the records.** On a branch, add the hostname to `local.app_hostnames` in `homelab/infrastructure/terraform/casper/dns.tf`, one line:

   ```hcl
   app_hostnames = [
     "api.enbraile.vip",
   ]
   ```

   Open a pull request. The `Casper OpenTofu` plan must add exactly an A and an AAAA `cloudflare_dns_record.pangolin` for the hostname, `proxied = false`, and change nothing else. Merge it and approve the `apply` job. Records go first because Flux applies the blueprint as soon as it is on `main`, and Traefik on `casper` needs the name to resolve to it to pass the HTTP-01 challenge.

2. **Check the records** once the apply has finished:

   ```sh
   dig +short A api.enbraile.vip
   dig +short A pangolin.enbraile.vip
   ```

   Both print the same address.

3. **Add the resource.** On a new branch, add an entry under `public-resources` in the `blueprintData` of `homelab/apps/tom/pangolin.yaml`, replacing the `{}` while the blueprint is empty. The key is the resource's permanent identifier; keep it short, lowercase and stable, because renaming it creates a new resource:

   ```yaml
   public-resources:
     api:
       name: api
       mode: http
       full-domain: api.enbraile.vip
       auth:
         sso-enabled: false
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
   - `sso-enabled: false` serves the API without Pangolin's login. Set it to `true` only for a page people open in a browser and should sign in to Pangolin for.
   - The health check is optional. While it fails, Pangolin takes the target out of service and the hostname returns errors, so point it at a path that answers 200 without credentials, or leave it out.
   - Never put `password`, `pincode` or `basic-auth` in the blueprint: the repository is public.
   - Rate limits and request size caps cannot be declared here at Pangolin 1.27.2; see [tom and casper → Rate limits and request size caps](../explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps).

4. **Open the pull request and merge it.** Flux updates the blueprint ConfigMap on its next run (`flux reconcile kustomization apps --with-source` to hurry it), the kubelet refreshes the mounted file within about a minute, and the connector resends the blueprint.

5. **Confirm Pangolin accepted it:**

   ```sh
   kubectl -n pangolin logs deploy/pangolin-site-pangolin-cli-tom --since=10m | grep -i blueprint
   ```

   `Blueprint file changed, resending...` with no `Blueprint application failed` line means it was applied; a failure line carries Pangolin's validation message. If nothing was resent after a few minutes, delete the connector pod; it sends the blueprint again when it reconnects.

## Remove a hostname

Removing an entry from the blueprint does not delete the resource in Pangolin, and Traefik on `casper` keeps the hostname's certificate after the resource is gone. The order matters:

1. **Merge the blueprint change.** Delete the entry from `blueprintData` (put back `public-resources: {}` if it was the last one) and anything that only served it, in a pull request. The hostname's line in `dns.tf` can go in the same pull request, since its apply waits for approval. Merge it.
2. **Wait until the connector has the new blueprint:** the log shows `Blueprint file changed, resending...` after the merge, or delete the connector pod. Deleting the resource before that is undone: the connector would send the old blueprint again on its next reconnect and recreate it.
3. **Delete the resource in the dashboard.** Open Resources and delete the resource with that identifier. Until then it keeps routing to its target.
4. **Approve the `Casper OpenTofu` apply** (or merge the `dns.tf` change now, if it was kept separate), which deletes the A and AAAA records. Records go last, the reverse of adding, so a live resource is never left without its name.
5. **Drop the certificate from Traefik's store.** Traefik v3.7 renews every certificate in `acme.json` whether or not a router still uses it, starting 30 days before expiry and retrying daily, and with the records gone every attempt fails HTTP-01. Before then, with SSH open ([create casper → Open SSH temporarily](create-casper.md#open-ssh-temporarily)):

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

- The hostname answers through the tunnel with its own Let's Encrypt certificate, without Pangolin's login in front:

  ```sh
  curl -sS -o /dev/null -w '%{http_code} %{time_total}s\n' https://api.enbraile.vip/healthz
  echo | openssl s_client -connect api.enbraile.vip:443 -servername api.enbraile.vip 2>/dev/null | openssl x509 -noout -subject -issuer -dates
  ```

  Expect the API's own status code, and a subject of the hostname issued by Let's Encrypt. A `302` to `pangolin.enbraile.vip/auth/…` means the resource has Pangolin's authentication on; a certificate error or a `404` from Traefik means the resource does not exist yet; a `502` or `503` means the connector cannot reach the target or its health check fails. For scale, the first request to the test hostname took about 0.28 s including a fresh TLS handshake, from the owner's home network in Spain.

- If the API uses WebSockets, the upgrade passes:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' --max-time 5 https://api.enbraile.vip/<websocket path>
  ```

  Expect `101`. Frames can be exchanged by hand with `npx wscat -c wss://api.enbraile.vip/<websocket path>`.

- The dashboard lists the resource on site `tom` with the declared settings, and no resource exists for a hostname you removed.

- After a removal, `dig @1.1.1.1 +short A <hostname>` prints nothing.

## A temporary echo server

To test the path before a real service exists, expose `whoami` (`docker.io/traefik/whoami`, published for `linux/arm64`), which answers `/` with the request as it saw it, `/health` with 200, and `/echo` with a WebSocket echo. Add these to `homelab/apps/tom/pangolin.yaml` with a hostname such as `casper-test.enbraile.vip`, following [Add a hostname](#add-a-hostname); remove all of it afterwards following [Remove a hostname](#remove-a-hostname).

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
