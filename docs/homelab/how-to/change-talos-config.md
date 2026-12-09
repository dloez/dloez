# Change a node's Talos config

Apply a change to a `*.patch.yaml` in `homelab/infrastructure/talos/tom/` to the running nodes. The patches are the source of truth; the node configs are regenerated from them and the gitignored `secrets.yaml`, never edited by hand. For a Talos version change use [upgrade Talos](upgrade-talos.md) instead.

## The config contract

`talosctl gen config --talos-version` picks the **config contract**, the shape of the generated documents, not the Talos version the nodes run. The nodes run Talos 1.14 on a 1.13-contract config: v1alpha1 only. The 1.14 contract splits the config into newer documents (`UnattendedInstallConfig`, `ResolverConfig`, `KubeNetworkConfig`, `KubeFlannelCNIConfig`, `KubeSchedulerConfig`, `KubeControllerManagerConfig`, …) that reject the repo's v1alpha1 patch fields, so a config generated with `--talos-version 1.14` fails `talosctl validate` (checked 2026-12-09 with `talosctl` v1.14.5: 1.13 validates, 1.14 does not). Keep `--talos-version 1.13` until the patches are moved to the new documents.

## Prerequisites

- The change merged to `main`, and a checkout of it.
- `secrets.yaml` and `talosconfig` in `homelab/infrastructure/talos/tom/` (gitignored; see [bootstrap](bootstrap-cluster.md)).
- `talosctl` within one minor of the nodes.
- For a change to `controlplane1`: a quiet moment. Changing `cluster.*` arguments restarts the matching control-plane components on the only control plane, so the API is briefly unavailable; LAN DNS keeps working through `casper`'s Blocky. A `cluster.proxy` change restarts nothing on apply; step 4's manifest sync rolls kube-proxy on both nodes, one at a time.

## Steps

1. Point `talosctl` at the cluster and regenerate the node configs, without overwriting `talosconfig`. Pass the Kubernetes version the cluster runs (`kubectl version` shows it): without it `talosctl` writes its own default, which can be older (v1.37.1 from `talosctl` v1.14.5, while the cluster runs v1.37.2 on 2026-12-09), and applying that would move the control plane and kubelets to it:

   ```sh
   cd homelab/infrastructure/talos/tom
   export TALOSCONFIG=$PWD/talosconfig
   talosctl gen config tom https://192.168.1.10:6443 --talos-version 1.13 --kubernetes-version <current version> --with-secrets secrets.yaml --config-patch-control-plane @controlplane1.patch.yaml --config-patch-worker @worker1.patch.yaml --config-patch @base.patch.yaml --output-types controlplane,worker --force
   talosctl validate --mode metal -c controlplane.yaml
   talosctl validate --mode metal -c worker.yaml
   ```

2. See what would change. The dry run prints the diff against the node's running config and whether it needs a reboot; anything beyond the intended change means the checkout or the patches differ from what the node runs, so stop and find out why:

   ```sh
   talosctl -n 192.168.1.10 apply-config -f controlplane.yaml --dry-run
   talosctl -n 192.168.1.11 apply-config -f worker.yaml --dry-run
   ```

3. Apply it, `worker1` first when both change. The default mode applies without a reboot when it can:

   ```sh
   talosctl -n 192.168.1.11 apply-config -f worker.yaml
   talosctl -n 192.168.1.10 apply-config -f controlplane.yaml
   ```

4. If the change touches a bootstrap manifest — `cluster.proxy` (kube-proxy's DaemonSet) or `cluster.network.cni` (Flannel's) — sync the manifests too. Talos creates a missing manifest on its own but never updates one already in the cluster, so `apply-config` leaves the running DaemonSet as it was. Run `upgrade-k8s` with the version the cluster already runs (`kubectl version` shows it), which re-applies the manifests and should change nothing else; dry-run first:

   ```sh
   talosctl -n 192.168.1.10 upgrade-k8s --to <current version> --dry-run
   talosctl -n 192.168.1.10 upgrade-k8s --to <current version>
   ```

5. If the change touches `cluster.etcd` (for example its `extraArgs`), restart etcd so it reads them: Talos updates etcd's spec on `apply-config` but keeps the running etcd as it was (seen on 2026-12-09: `talosctl get etcdspec` held `listen-metrics-urls` while the process ran without it). On the single control plane this means a short API outage; reboot the node, which is certain to apply it:

   ```sh
   talosctl -n 192.168.1.10 reboot
   ```

## Verification

- `talosctl -n 192.168.1.10 service` lists `etcd` and `kubelet` as `Running` and healthy, and `talosctl -n 192.168.1.10 etcd status` shows the member.
- `kubectl get --raw /readyz` prints `ok`, and `kubectl get nodes` shows both nodes `Ready`.
- `flux get kustomizations` is all Ready.
- Whatever the change was for, for example a new metrics target being `up` in Perses.

---

Up: [Homelab index](../index.md) · Related: [Bootstrap the cluster](bootstrap-cluster.md), [Upgrade Talos](upgrade-talos.md)
