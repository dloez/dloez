# Connect tom to casper

Set up the tunnel from `tom` to Pangolin on `casper` the first time: create the site by hand, store its credentials, and roll out the connector with the throwaway test hostname `casper-test.enbraile.vip`. Afterwards every hostname is added through git ([expose a service through casper](expose-service-through-casper.md)). For why it is built this way, see [tom and casper](../explanation/tom-casper-tunnel.md).

The site is created in the dashboard because provisioning keys, which would let the connector create it, are Enterprise Edition only and `casper` runs the Community Edition ([tom and casper → The site is created by hand once](../explanation/tom-casper-tunnel.md#the-site-is-created-by-hand-once)).

## Prerequisites

- `casper` built and serving `https://pangolin.enbraile.vip` ([create casper](create-casper.md)), with the admin account and the organization created.
- The Pangolin admin login from the owner's private vault.
- Write access to the `Homelab - Tom` vault in 1Password.
- `kubectl` and `flux` pointed at `tom`, and `dig`, `curl` and `openssl` locally.
- The change that adds `homelab/apps/tom/pangolin.yaml` and the `casper-test.enbraile.vip` line in `homelab/infrastructure/terraform/casper/dns.tf`, not yet merged.

## Steps

1. **Publish the test hostname's records first.** Open a pull request with only the `dns.tf` line (`"casper-test.enbraile.vip"` in `local.app_hostnames`), check that the `Casper OpenTofu` plan adds exactly two `cloudflare_dns_record.pangolin` records (A and AAAA, `proxied = false`), merge it and approve the `apply` job. Doing this before the cluster change means Traefik's HTTP-01 challenge for the hostname can succeed the first time it is tried. Wait until it resolves to `casper`:

   ```sh
   dig +short A casper-test.enbraile.vip
   dig +short A pangolin.enbraile.vip
   ```

   Both must print the same address.

2. **Create the site.** In the dashboard, open the organization, then Sites → Add Site. Name it `tom`, choose **Pangolin Site (Recommended)**, leave the advanced address alone, and create it. The dashboard shows the site's ID and secret once.

3. **Store the credentials.** In 1Password, create an item `Pangolin - Tom Site` in the `Homelab - Tom` vault with two fields, `site-id` (the ID) and `site-secret` (the secret, as a concealed field). The endpoint is not stored; it is a literal in the ExternalSecret. Check that the cluster's service account will find them:

   ```sh
   op read "op://Homelab - Tom/Pangolin - Tom Site/site-id"
   ```

   The site stays offline in the dashboard until the connector runs.

4. **Merge the cluster change.** Merge the pull request with `homelab/apps/tom/pangolin.yaml` and its line in `apps/tom/kustomization.yaml`. Flux applies it on its next run (at most ten minutes), or now:

   ```sh
   flux reconcile kustomization apps --with-source
   ```

   The `apps` Kustomization waits for everything it applies to be ready, so if the 1Password item is missing or the connector cannot connect, `apps` turns not ready, which also holds back changes to `dj`, `showdown` and `pihole` until it is fixed.

5. **Watch the connector come up.**

   ```sh
   kubectl -n pangolin get externalsecret pangolin-site
   kubectl -n pangolin get helmrelease pangolin-site
   kubectl -n pangolin logs deploy/pangolin-site-pangolin-cli-tom --tail=50
   ```

   The ExternalSecret reports `SecretSynced`, the HelmRelease is ready, and the log shows the WebSocket connecting, the tunnel coming up and the blueprint being sent, with no `Blueprint application failed` line. In the dashboard the site `tom` is online and the resource `casper-test` is listed.

## Verification

- The connector is ready and connected, and its pod runs under the `restricted` policy:

  ```sh
  kubectl -n pangolin get pods
  kubectl -n pangolin get events --field-selector type=Warning
  ```

  Both pods (`pangolin-site-pangolin-cli-tom-…` and `whoami-…`) are `Running` and ready, with no warnings about Pod Security.

- The hostname answers through the tunnel with a Let's Encrypt certificate and no Pangolin login in front:

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' https://casper-test.enbraile.vip/
  curl -sS https://casper-test.enbraile.vip/
  echo | openssl s_client -connect casper-test.enbraile.vip:443 -servername casper-test.enbraile.vip 2>/dev/null | openssl x509 -noout -issuer -dates
  ```

  Expect `200`, then whoami's echo of the request (its `Hostname:` is the `whoami-…` pod, and `X-Forwarded-For` holds this machine's public address), and an issuer of Let's Encrypt. A `302` to `pangolin.enbraile.vip/auth/…` means Pangolin's authentication is on for the resource.

- WebSockets pass through a resource, which settles the [backlog question](../../work-in-progress/backlog.md):

  ```sh
  curl -sS -o /dev/null -w '%{http_code}\n' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' --max-time 5 https://casper-test.enbraile.vip/echo
  ```

  `101` means the upgrade reached whoami. For a full echo, `npx wscat -c wss://casper-test.enbraile.vip/echo` and type a line; it comes back. Record the result in the backlog question (or delete the question and note the answer in [tom and casper](../explanation/tom-casper-tunnel.md)).

- A blueprint change reaches Pangolin without a restart: on a branch, change the resource's `name` in `pangolin.yaml`, merge, and within a few minutes of Flux's reconcile the dashboard shows the new name and the connector log shows `Blueprint file changed, resending...`. If it does not, `kubectl -n pangolin delete pod -l app.kubernetes.io/component=site` applies it on reconnect; note in [tom and casper](../explanation/tom-casper-tunnel.md#resources-are-a-blueprint) that the file watcher does not see ConfigMap updates.

---

Up: [Homelab index](../index.md) · Related: [tom and casper](../explanation/tom-casper-tunnel.md), [Expose a service through casper](expose-service-through-casper.md), [Create casper](create-casper.md)
