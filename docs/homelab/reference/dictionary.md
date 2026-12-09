# Homelab dictionary

Austere lookup for terms, hostnames, and conventions used across `homelab/`.

| Term | Definition |
|------|------------|
| **tom** | The single Kubernetes cluster in this repo (named after the owner's cat). One control plane + one worker. Flux entrypoint: `homelab/clusters/tom/`. |
| **Talos** | Talos Linux — the immutable, API-managed OS the nodes run (v1.14, [yama6a community CM5 build](https://github.com/yama6a/talos-raspberry-pi5)). No SSH or shell; configured entirely via `talosctl` and machine-config YAML. |
| **Flux** | Flux CD — the GitOps controller set. Watches this repo and reconciles the cluster to match `homelab/`. |
| **Kustomization (Flux)** | A `kustomize.toolkit.fluxcd.io` resource telling Flux to apply a repo path, with `dependsOn`, `wait`, `interval`, and `prune`. The four in `clusters/tom` drive the reconcile chain. |
| **`kustomization.yaml`** | The upstream Kustomize file (`kustomize.config.k8s.io`) listing the `resources:` in a directory. Plain manifest bundling — not a Flux resource. |
| **HelmRelease** | A `helm.toolkit.fluxcd.io` resource; Flux's declarative `helm install/upgrade`. Every controller (external-secrets, cert-manager, MetalLB, Traefik, Longhorn, external-dns) is one. |
| **ClusterSecretStore** | ESO resource defining where secrets come from — here the `Homelab - Tom` 1Password vault, authenticated by the `1password-service-token-tom` secret. |
| **ExternalSecret** | ESO resource that reads keys from a store and creates a native Kubernetes `Secret`. Keeps plaintext out of git. |
| **ClusterIssuer** | cert-manager resource that issues certificates cluster-wide. `cloudflare-issuer` uses Let's Encrypt ACME with a Cloudflare DNS-01 solver. |
| **MetalLB pool** | An `IPAddressPool` (+ `L2Advertisement`) of LAN IPs MetalLB assigns to `LoadBalancer` services — bare metal's stand-in for a cloud LB. Pool `basic` = `192.168.1.18`, `192.168.1.19`. |
| **Gateway / HTTPRoute** | Gateway API resources. A `Gateway` binds listeners (`web`/HTTP, `websecure`/HTTPS+TLS) to the `traefik` class; `HTTPRoute`s attach hostnames and routing/redirect rules to it. |
| **Longhorn** | Distributed block storage providing dynamic PVs. Default class `longhorn-encrypted` (one replica, LUKS-encrypted); `longhorn-single-replica` keeps one replica (single worker). |
| **ImagePolicy** | Flux rule selecting the wanted image tag from a scanned `ImageRepository` — blocky uses semver release tags (`vX.Y.Z`), newest wins. |
| **ImageUpdateAutomation** | Flux resource that rewrites the `# {"$imagepolicy": ...}`-marked tag in the repo and pushes the change to an image-automation branch. |
| **`image-automation-<cluster>-<app>`** | Branch naming for Flux image bumps (e.g. `image-automation-tom-blocky`). CI parses it into a PR title and deletes the branch on merge. |
| **`controlplane1.tom` / `worker1.tom`** | The two node hostnames, set by the Talos patches. Static IPs `192.168.1.10` (control plane) and `192.168.1.11` (worker). |
| **casper** | The homelab's second location: one UpCloud server (zone `es-mad1`, Madrid) running Pangolin as the public front door for `tom`'s `enbraile.vip` APIs. Infrastructure `homelab/infrastructure/terraform/casper/`, stack `homelab/apps/casper/`, vault `Homelab - Casper`. |
| **sully** | The homelab's third location: the owner's Backblaze B2 account, owning every bucket except OpenTofu's state bucket. Infrastructure `homelab/infrastructure/terraform/sully/`, vault `Homelab - Sully`. |
| **`dloez-tom-backups`** | `sully`'s private B2 bucket for Longhorn backups of `tom`'s volumes. |
| **Pangolin** | Self-hosted tunnelled reverse proxy running on `casper`: dashboard and API at `pangolin.enbraile.vip`, plus Gerbil and Traefik. |
| **`casper-sync`** | Systemd timer and script on `casper` that pulls `homelab/apps/casper/` from `main` every five minutes, checks it was merged through a pull request by an account in `/etc/casper-sync/allowed-mergers`, validates it, deploys it and rolls back if the stack is unhealthy. Casper's Flux. |
| **`casper-apply`** | Script `casper-sync` runs to apply a new release of the stack in place: it recreates only changed services and restarts only those whose config changed, or exits 3 when the change needs the whole stack restarted. See [casper → Applying in place](../explanation/casper.md#stack-updates-are-pulled-like-flux). |
| **`X-Casper-Revision`** | Response header on `pangolin.enbraile.vip` naming the commit `casper` runs. |
| **`X-Casper-Cache`** | Response header from `casper`'s nginx cache (`MISS`, `HIT` and the like) on the paths it serves; absent on every other path. See [casper → Cache](../explanation/casper.md#cache). |
| **Gerbil** | Pangolin's WireGuard tunnel manager; site connectors dial it on UDP 51820. Traefik shares its network namespace. |
| **Badger** | Pangolin's Traefik plugin that enforces resource authentication. |
| **Newt / site connector** | The agent on a private network that dials Gerbil over WireGuard and serves Pangolin resources. On `tom` it is `pangolin-cli up site` (which embeds Newt), the Deployment `pangolin-site-pangolin-cli-tom` in namespace `pangolin`. |
| **Site (`tom`)** | The Pangolin site the connector on `tom` authenticates as. Created once in the dashboard; ID and secret in the 1Password item `Pangolin - Tom Site` (fields `site-id`, `site-secret`, vault `Homelab - Tom`). |
| **Blueprint** | Pangolin's YAML for resources as code. `tom`'s lives in `blueprintData` in `homelab/apps/tom/pangolin.yaml` and is applied by the connector on every connect and file change; each key under `public-resources` is a resource identifier. |
| **Provisioning key** | Pangolin token a connector exchanges for its own site ID and secret. Enterprise Edition only, so not used here. |
| **`*.enbraile.vip`** | Wildcard DNS-only A and AAAA records to `casper`, in `casper`'s `dns.tf`: every name under `enbraile.vip`, at any depth, resolves to `casper` unless it or a name between it and the wildcard has a record of its own (RFC 4592), where a name without a blueprint resource gets the catch-all `unknown-name`'s 404. Does not cover the apex. Also a wildcard certificate (with the apex as SAN), from the `letsencrypt-dns` resolver. |
| **`letsencrypt-dns`** | `casper` Traefik's DNS-01 resolver through Cloudflare, with the token in `/srv/pangolin/secrets/acme/`; issues only the wildcard certificates listed in the router `unknown-name`'s `tls.domains`. `letsencrypt` is the HTTP-01 resolver for per-host certificates. |
| **`unknown-name`** | Catch-all Traefik router on `casper` (`dynamic_config.yml`): any name under `enbraile.vip` no other router claims gets an empty 404 at priority 1, behind CrowdSec; its `tls.domains` is the list of wildcard certificates. |
| **Cloudflare - Casper DNS Token** | 1Password item (`Homelab - Casper`, field `password`): `casper`'s Cloudflare token, Zone:Read and DNS:Edit on `enbraile.vip` and `dloez.dev`, no IP filter. OpenTofu and CI use it through `op.env`, and since 2026-12-09 Traefik on `casper` uses it for DNS-01, placed in `/srv/pangolin/secrets/acme/` by `sync-host.sh`. |
| **`*.<app>.enbraile.vip`** | Per-app wildcard A and AAAA records to `casper` for each app in `local.apps_with_subnames` in `casper`'s `dns.tf` (today `dj` and `showdown`), beside explicit records for `<app>.enbraile.vip` itself. `*.enbraile.vip` already answers `<role>.<app>.enbraile.vip` (a DNS wildcard matches at any depth while no name in between exists), so these records are not what makes role names resolve: they keep `<app>.enbraile.vip` answering once anything exists below it, such as the `_acme-challenge.<app>` TXT record of the app's wildcard certificate. Also the name of that certificate, listed in `unknown-name`'s `tls.domains` once the app's records exist, since a certificate's wildcard covers one label. |
| **`casper-test.enbraile.vip`** | Throwaway public resource that proved the tunnel and WebSockets on 2026-12-07, then removed. |
| **`enbraile.vip`** | The `enbraile` root site in production, page and sign-in API: blueprint resource `home`, the base domain itself, served from the `home-api` Service in namespace `home`. Has its own A and AAAA records in `casper`'s `dns.tf`, since the wildcard does not cover the apex. |
| **`dj.enbraile.vip`** | The `enbraile` DJ panel: blueprint resource `dj`, served from the `dj-panel-web` Service in namespace `dj`, whose nginx passes `/api/` to `dj-panel-api`. Resolves to `casper` through its own A and AAAA records in `casper`'s `dns.tf`, which it needs since names exist below it; the panel's live socket goes to the bot at `bot.dj.enbraile.vip`. |
| **`bot.dj.enbraile.vip`** | The `enbraile` group's Discord bot, `Enbraile`, whose live socket the panel's browsers open and which the owner's PC dials for hearing and speech: blueprint resource `bot`, served from the `dj` Service (port 8080) in namespace `dj`. Named `<role>.<app>` and resolves to `casper` through the per-app wildcard `*.dj.enbraile.vip` in `casper`'s `dns.tf`; it replaced the Funnel host `dj.<tailnet>.ts.net` on 2026-12-09. |
| **`pkmn.enbraile.vip`** | The `enbraile` pkmn site in production: blueprint resource `pkmn`, served from the `pkmn-web` Service in namespace `pkmn`, whose nginx passes `/api/` to `pkmn-api`. Resolves to `casper` through the wildcard `*.enbraile.vip`. |
| **`showdown.enbraile.vip`** | The client of the `enbraile` group's private Pokémon Showdown: blueprint resource `showdown-web`, served from the `showdown-web` Service in namespace `showdown`, whose nginx passes `/~~<id>/action.php` and `/replays/<id>` to `pkmn-api`. Resolves to `casper` through its own A and AAAA records in `casper`'s `dns.tf`, which it needs since names exist below it; the server it connects to is `server.showdown.enbraile.vip`. |
| **`server.showdown.enbraile.vip`** | The server of the `enbraile` group's private Pokémon Showdown, which the client's WebSocket connects to: blueprint resource `showdown-server`, served from the `showdown` Service (port 8000) in namespace `showdown`. Named `<role>.<app>` by the owner's rule (2026-12-08) and resolves to `casper` through the per-app wildcard `*.showdown.enbraile.vip` in `casper`'s `dns.tf`; it replaced the Funnel host `showdown.<tailnet>.ts.net` on 2026-12-08. IPv4 only: its own A record in `dns.tf` and no AAAA, since Showdown does not support IPv6 addresses (2026-12-09). |
| **Local site** | A Pangolin site with no tunnel, serving resources that run on `casper` itself. Turned off on `casper` (`disable_local_sites`). |
| **`/srv/pangolin`** | On `casper`'s root disk: the rendered Compose project, Pangolin config and database, certificates, CrowdSec data, generated secrets (`secrets/`), Traefik's ACME token placed by `sync-host.sh` (`secrets/acme/`) and database copies (`backup/`). |
| **`<app>.dloez.dev`** | Public hostname pattern for each web app (`longhorn.dloez.dev`), served over HTTPS via Traefik with a cert-manager certificate. |
| **`blocky.dloez.dev`** | Blocky's DNS over TLS hostname. Blocky itself answers it with `192.168.1.18` (LAN only); its certificate is `blocky-tls` in the `blocky` namespace. |

---

Up: [Homelab index](../index.md)
