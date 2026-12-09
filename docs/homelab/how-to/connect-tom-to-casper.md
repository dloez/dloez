# Connect tom to casper

Set up the tunnel from `tom` to Pangolin on `casper`: create the site by hand, store its credentials, and let Flux roll out the connector. It was first done on 2026-12-07; repeat it only for a new site, or after the site was deleted or `casper` was rebuilt without its database. Every hostname is then added through git ([expose a service through casper](expose-service-through-casper.md)). For why it is built this way, see [tom and casper](../explanation/tom-casper-tunnel.md).

The site is created in the dashboard because provisioning keys, which would let the connector create it, are Enterprise Edition only and `casper` runs the Community Edition ([tom and casper → The site is created by hand once](../explanation/tom-casper-tunnel.md#the-site-is-created-by-hand-once)).

## Prerequisites

- `casper` built and serving its dashboard at `https://pangolin.dloez.dev` ([create casper](create-casper.md)), with the admin account and the organization created.
- The Pangolin admin login from the owner's private vault.
- Write access to the `Homelab - Tom` vault in 1Password.
- `kubectl` and `flux` pointed at `tom`.

## Steps

1. **Create the site.** In the dashboard, open the organization, then Sites → Add Site. Name it `tom`, choose **Pangolin Site (Recommended)**, leave the advanced address alone, and create it. The dashboard shows the site's ID and secret once.

2. **Store the credentials.** In 1Password, create (or update) the item `Pangolin - Tom Site` in the `Homelab - Tom` vault with two fields, `site-id` (the ID) and `site-secret` (the secret, as a concealed field). The endpoint is not stored; it is a literal in the ExternalSecret. Check that it reads back:

   ```sh
   op read "op://Homelab - Tom/Pangolin - Tom Site/site-id"
   ```

   The site stays offline in the dashboard until the connector runs.

3. **Roll out the connector.** `homelab/apps/tom/pangolin.yaml` is listed in `apps/tom/kustomization.yaml`, so Flux applies it on its next run (at most ten minutes), or now:

   ```sh
   flux reconcile kustomization apps --with-source
   ```

   A connector that was already running reads the Secret only at start: once the ExternalSecret has synced (within a day, or at once after `kubectl -n pangolin annotate externalsecret pangolin-site force-sync=$(date +%s) --overwrite`), delete its pod with `kubectl -n pangolin delete pod -l app.kubernetes.io/component=site`.

   The `apps` Kustomization waits for everything it applies to be ready, so if the 1Password item is missing or the connector cannot connect, `apps` turns not ready, which also holds back changes to `dj`, `showdown` and `blocky` until it is fixed.

4. **Watch the connector come up.**

   ```sh
   kubectl -n pangolin get externalsecret pangolin-site
   kubectl -n pangolin get helmrelease pangolin-site
   kubectl -n pangolin logs deploy/pangolin-site-pangolin-cli-tom --tail=50
   ```

   The ExternalSecret reports `SecretSynced`, the HelmRelease is ready, and the log shows the WebSocket connecting, the tunnel coming up and the blueprint being sent, with no `Blueprint application failed` line.

## Verification

- The connector is ready and runs under the `restricted` policy:

  ```sh
  kubectl -n pangolin get pods
  kubectl -n pangolin get events --field-selector type=Warning
  ```

  `pangolin-site-pangolin-cli-tom-…` is `Running` and ready, with no warnings about Pod Security.

- In the dashboard, the site `tom` is online, and every resource the blueprint declares is listed on it.

- To prove the path end to end, expose a hostname and run [expose a service through casper → Verification](expose-service-through-casper.md#verification). With no real service to expose yet, use the [temporary echo server](expose-service-through-casper.md#a-temporary-echo-server) described there.

---

Up: [Homelab index](../index.md) · Related: [tom and casper](../explanation/tom-casper-tunnel.md), [Expose a service through casper](expose-service-through-casper.md), [Create casper](create-casper.md)
