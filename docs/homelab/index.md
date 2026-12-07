# Homelab

GitOps Kubernetes homelab: bare Talos nodes reconciled to a git-declared desired state by Flux CD. One cluster today — **tom** — named after the owner's cat.

## The tom cluster

- **Topology:** one control plane + one worker.
  - `controlplane1.tom` — `192.168.1.10`
  - `worker1.tom` — `192.168.1.11`
- **OS:** Talos Linux 1.14 (immutable, API-driven). Talos ships no CM5 image, so the [yama6a community build](https://github.com/yama6a/talos-raspberry-pi5/releases) is used (tracks upstream Talos, bundles `iscsi-tools` for Longhorn). Both nodes run build `v1.14.5-5` (`ghcr.io/yama6a/talos-raspberry-pi5@sha256:1d76b4126ff19c7ac63fc1b9411133e8c18b861e55e9df5d4c9e9edece0253f7`), upgraded 2026-12-07.
- **Kubernetes:** 1.37.2. Managed by Talos, not Flux: upgrade with `talosctl upgrade-k8s` after the Talos upgrade.
- **Hardware:** 2× Raspberry Pi CM5 on 2× [Compute Blades](https://computeblade.com/) with TPM (secure boot) and RTC.
- **Stack:** Talos + Flux CD + Kustomize + Helm.

## GitOps model

- Flux watches this repo and reconciles the cluster to match `homelab/`; nothing is applied by hand after bootstrap.
- Cluster entrypoint: `homelab/clusters/tom/` — the `--path` given to `flux bootstrap`.
- Reconciliation is ordered by Flux `Kustomization` `dependsOn`: `infra-platform-crds` → `infra-platform-controllers` → `infra-platform-configs` → `apps`. See [architecture](explanation/architecture.md) for why.
- Container image bumps arrive as CI-opened PRs, not hand edits — see the image-automation lifecycle in [architecture](explanation/architecture.md).

## Directory layout

| Path | Holds |
|------|-------|
| `clusters/tom/` | Flux entrypoint: the `Kustomization` chain (`platform.yaml`, `apps.yaml`), image automation, alerts, and the `flux-system/` bootstrap output. |
| `infrastructure/platform/crds/` | Cluster CRDs applied first: Gateway API + Traefik gateway RBAC. |
| `infrastructure/platform/controllers/` | Helm-installed operators: external-secrets, cert-manager, MetalLB, Traefik, Longhorn. |
| `infrastructure/platform/config/` | Cluster-scoped config the controllers consume: 1Password store, Cloudflare issuer, external-dns, MetalLB pools, Traefik service, Longhorn storage + gateway. |
| `infrastructure/talos/tom/` | Talos machine config — only `*.patch.yaml` inputs are committed; secrets and generated node configs are gitignored. |
| `apps/tom/` | Workloads: `pihole`, `dj` (the friends' Discord music bot) and `showdown` (their private Pokémon Showdown server), both from the `enbraile` repo. |

## Documents

| Document | Type | Covers |
|----------|------|--------|
| [Architecture](explanation/architecture.md) | Explanation | The reconcile ordering, secret flow, ingress/cert model, image automation, and storage — and why each is shaped that way. |
| [Talos upgrades](explanation/talos-upgrades.md) | Explanation | Why upgrades target proven releases, and why a failed CM5 upgrade cannot fall back by itself (2026-12-07 incident). |
| [Bootstrap the cluster](how-to/bootstrap-cluster.md) | How-to | Bring `tom` up from bare Talos nodes to a reconciling Flux install. |
| [Upgrade Talos](how-to/upgrade-talos.md) | How-to | Move both nodes to a newer yama6a build, worker first. |
| [Recover a failed Talos upgrade](how-to/recover-failed-talos-upgrade.md) | How-to | Restore an unbootable node's previous build offline, keeping its config and etcd. |
| [Dictionary](reference/dictionary.md) | Reference | Terms, hostnames, IPs, and naming conventions used across the homelab. |

---

Up: [Documentation index](../index.md)
