# Expose a service through casper

Give a Service running on `tom` a public `enbraile.vip` hostname through Pangolin on `casper`, or take one away. Each hostname is two reviewed lines: its records in `casper`'s OpenTofu root and its resource in the connector's blueprint. For why, see [tom and casper](../explanation/tom-casper-tunnel.md).

## Prerequisites

- The tunnel set up once ([connect tom to casper](connect-tom-to-casper.md)): the site `tom` online in the dashboard.
- The Service running in the cluster, answering plain HTTP on a known port. Note its full name, `<service>.<namespace>.svc.cluster.local`.
- Approval rights on the `Casper` GitHub environment, and `kubectl` pointed at `tom`.

## Add a hostname

1. **Add the records.** On a branch, add the hostname to `local.app_hostnames` in `homelab/infrastructure/terraform/casper/dns.tf`, one line:

   ```hcl
   app_hostnames = [
     "casper-test.enbraile.vip",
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

3. **Add the resource.** On a new branch, add an entry under `public-resources` in the `blueprintData` of `homelab/apps/tom/pangolin.yaml`. The key is the resource's permanent identifier; keep it short, lowercase and stable, because renaming it creates a new resource:

   ```yaml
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

Removing an entry from the blueprint does not delete the resource in Pangolin, so removal has three parts:

1. Delete the entry from `blueprintData` (and, for the test hostname, the `whoami` Deployment and Service in `pangolin.yaml`) in a pull request and merge it.
2. In the dashboard, open Resources and delete the resource with that identifier. Until then it keeps routing to its target.
3. Remove the hostname from `local.app_hostnames` in a second pull request, merge it and approve the apply, which deletes its A and AAAA records. Records go last, the reverse of adding, so a live resource is never left without its name.

## Verification

- The hostname answers through the tunnel with its own Let's Encrypt certificate:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' https://api.enbraile.vip/healthz
  echo | openssl s_client -connect api.enbraile.vip:443 -servername api.enbraile.vip 2>/dev/null | openssl x509 -noout -subject -issuer
  ```

  Expect the API's own status code, and a subject of the hostname issued by Let's Encrypt. A `302` to `pangolin.enbraile.vip/auth/…` means the resource still has Pangolin's authentication on; a certificate error or a `404` from Traefik means the resource does not exist yet; a `502` or `503` means the connector cannot reach the target or its health check fails.

- If the API uses WebSockets, the upgrade passes:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' --max-time 5 https://api.enbraile.vip/<websocket path>
  ```

  Expect `101`.

- The dashboard lists the resource on site `tom` with the declared settings, and no resource exists for a hostname you removed.

- After a removal, `dig +short A <hostname>` prints nothing.

---

Up: [Homelab index](../index.md) · Related: [tom and casper](../explanation/tom-casper-tunnel.md), [Connect tom to casper](connect-tom-to-casper.md), [Change casper](change-casper.md)
