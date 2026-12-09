# Upgrade Talos on tom

Move both nodes to a newer yama6a Talos build, one node at a time. Upgrades Talos only — Kubernetes is a separate `talosctl upgrade-k8s` step done afterwards. For why the release is chosen this way, see [Talos upgrades](../explanation/talos-upgrades.md).

## Prerequisites

- A target release chosen per the version policy in [homelab/CLAUDE.md](../../../homelab/CLAUDE.md): not the newest, out long enough, and no open boot issues on [yama6a issues](https://github.com/yama6a/talos-raspberry-pi5/issues) for it.
- The target's Talos minor is at most one ahead of the nodes (no skipping minors), and its Talos release supports the cluster's current Kubernetes version.
- The image of the build the nodes run **now** is still downloadable from the fork's releases — it is the recovery path. Note its tag.
- `talosctl` installed at the target Talos version, from the [siderolabs/talos releases](https://github.com/siderolabs/talos/releases) (`talosctl-linux-amd64`, into `/usr/local/bin`).
- The LAN's second DNS server, `casper`'s Blocky, answering (`dig @64.177.33.201 example.com` from home): `tom`'s Blocky is down while `worker1` reboots, and for the whole outage if the control plane fails ([architecture → Secondary resolver on casper](../explanation/architecture.md#secondary-resolver-on-casper)).
- Physical access to the blades during the window.

## Steps

1. Point `talosctl` at the cluster:

   ```sh
   cd homelab/infrastructure/talos/tom
   export TALOSCONFIG=$PWD/talosconfig
   ```

2. Snapshot etcd (gitignored as `etcd-backup-*.db`; it contains every cluster secret — keep it off the repo and off shared storage):

   ```sh
   talosctl -n 192.168.1.10 etcd snapshot ./etcd-backup-$(date +%Y%m%d).db
   ```

3. Read the release notes of the target build and of upstream Talos for its minor, looking for removed config fields and changed defaults.

4. Upgrade `worker1` first. A broken worker costs the apps but not the cluster, and proves the image boots on CM5 + NVMe before the control plane is at risk. Use the **digest-only** reference — `tag@digest` fails with `not found in containerd store`:

   ```sh
   talosctl -n 192.168.1.11 upgrade --image ghcr.io/yama6a/talos-raspberry-pi5@sha256:<digest>
   ```

   If the node is not back within ~10 minutes, stop and follow [recover a failed Talos upgrade](recover-failed-talos-upgrade.md).

5. Check the worker is healthy before going on: `kubectl get nodes` shows the new Talos version and `Ready`, and the Longhorn volumes are `healthy`.

6. Upgrade `controlplane1` the same way with `-n 192.168.1.10`. The Kubernetes API is down for a few minutes while it reboots.

7. Upgrade Kubernetes, if wanted, to a version the new Talos supports (`talosctl upgrade-k8s --help` shows the default; Talos supports it and the five minors before). Apply the same policy — not the newest patch — and move one minor at a time. Dry-run first; it checks for removed APIs and flags. One command covers every node and reboots nothing:

   ```sh
   talosctl -n 192.168.1.10 upgrade-k8s --to <version> --dry-run
   talosctl -n 192.168.1.10 upgrade-k8s --to <version>
   ```

   While the API server restarts, Flux controllers log `forbidden` RBAC errors and back off up to 10 minutes, leaving Kustomizations `Unknown`. Once `kubectl auth can-i` works again, `flux reconcile kustomization flux-system --with-source` clears it.

8. Record the exact build (tag and digest) in [docs/homelab/index.md](../index.md), and bump the Talos version in the [dictionary](../reference/dictionary.md) and [bootstrap](bootstrap-cluster.md) docs.

## Verification

- Both nodes run the target version:

  ```sh
  talosctl -n 192.168.1.10,192.168.1.11 version --short
  kubectl get nodes -o wide
  ```

- Talos reports healthy:

  ```sh
  talosctl -n 192.168.1.10 health
  ```

- Every Flux `Kustomization` is `Ready`:

  ```sh
  flux get kustomizations
  ```

---

Up: [Homelab index](../index.md)
