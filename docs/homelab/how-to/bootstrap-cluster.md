# Bootstrap the tom cluster

Bring `tom` up from bare Talos nodes to a Flux install reconciling this repo. Run once per cluster rebuild.

## Prerequisites

- Both nodes booted on **Talos 1.14** (the build recorded in the [homelab index](../index.md)). Talos ships no CM5 image, so flash the [yama6a community build](https://github.com/yama6a/talos-raspberry-pi5/releases) (raw disk image; tracks upstream Talos, bundles `iscsi-tools` for Longhorn) to each node's NVMe.
- `talosctl` matching the image's Talos version (client and node must be within one minor).
- A Talos `secrets.yaml` in `homelab/infrastructure/talos/tom/`, generated with:

  ```sh
  talosctl gen secrets --talos-version=1.13
  ```

  It is gitignored — keep it out of commits. `--talos-version` here and in step 3 is the **config contract**, not the nodes' Talos version: keep it at `1.13` while the patches are v1alpha1 (see [Change a node's Talos config](change-talos-config.md#the-config-contract)).
- A **GitHub PAT** for Flux with admin rights on `dloez/dloez` (bootstrap writes a deploy key to the existing repo).
- A **1Password service-account token** with read/write on the `Homelab - Tom` vault (the vault behind `ClusterSecretStore/1password`).
- CLIs installed: `kubectl`, `flux`, `talosctl`.

## Steps

1. Flash the community Talos image to every NVMe drive and boot the nodes.
2. Find the DHCP addresses of the two nodes and export them. Scan the LAN and probe candidates — a Talos node in maintenance mode answers the insecure version call on its API port:

   ```sh
   nmap -sn 192.168.1.0/24
   talosctl version --insecure --nodes <candidate IP>
   ```

   The probe returns the server's Talos version (confirming it is the freshly flashed node and which image it booted) and errors on anything else on the network. Then:

   ```sh
   export CONTROLPLANE_IP=<IP>
   export WORKER_IP=<IP>
   ```

3. From `homelab/infrastructure/talos/tom/`, generate the configs, apply them, and bootstrap etcd:

   ```sh
   talosctl gen config tom https://192.168.1.10:6443 --talos-version 1.13 --with-secrets secrets.yaml --config-patch-control-plane @controlplane1.patch.yaml --config-patch-worker @worker1.patch.yaml --config-patch @base.patch.yaml
   talosctl apply-config --insecure --nodes $CONTROLPLANE_IP --file controlplane.yaml
   talosctl apply-config --insecure --nodes $WORKER_IP --file worker.yaml
   talosctl --talosconfig ./talosconfig config endpoints 192.168.1.10
   talosctl --nodes 192.168.1.10 --talosconfig=./talosconfig bootstrap
   talosctl kubeconfig --nodes 192.168.1.10 --talosconfig=./talosconfig
   ```

   This writes the node configs, applies the patches — setting hostnames `controlplane1.tom` / `worker1.tom` and static IPs `192.168.1.10` / `192.168.1.11` — bootstraps Kubernetes, and merges the kubeconfig into your local config.

4. Seed the 1Password token secret that ESO authenticates with:

   ```sh
   kubectl create namespace external-secrets
   kubectl create secret generic 1password-service-token-tom -n external-secrets --from-literal=token=<1Password service account token>
   ```

5. From `homelab/`, set `GITHUB_TOKEN=<GitHub PAT>` and bootstrap Flux with the image controllers enabled:

   ```sh
   flux bootstrap github \
       --context tom \
       --owner dloez \
       --repository https://github.com/dloez/dloez \
       --branch main \
       --personal \
       --path homelab/clusters/tom \
       --components-extra image-reflector-controller,image-automation-controller \
       --read-write-key
   ```

   Then make the deploy key independent of the PAT, and delete the PAT. A deploy key made through a token can go with that token: on 2026-12-08 deleting the bootstrap PAT removed Flux's key, and Flux lost access to the repo until the key was added again by hand. In the repo's Settings → Deploy keys, delete the key bootstrap made and add it again by hand under the title `flux-tom` with **Allow write access** (image automation pushes with it), pasting the public key from the cluster:

   ```sh
   kubectl -n flux-system get secret flux-system -o jsonpath='{.data.identity\.pub}' | base64 -d
   ```

   Then delete the PAT; Flux never uses it after bootstrap.

6. Watch the reconciliation settle:

   ```sh
   flux get kustomizations --watch
   ```

7. Once Longhorn is up (`infra-platform-controllers` Ready), register the worker's data disk with it — Longhorn only auto-registers its default disk (`/var/lib/longhorn/`, on the 100 GB `EPHEMERAL` volume), and the 895 GB `persistent-cluster-data` Talos user volume must be added to the Longhorn node by hand:

   ```sh
   kubectl patch nodes.longhorn.io worker1 -n longhorn-system --type merge -p '{"spec":{"disks":{"persistent-cluster-data":{"allowScheduling":true,"diskType":"filesystem","evictionRequested":false,"path":"/var/mnt/persistent-cluster-data","storageReserved":0,"tags":[]}}}}'
   ```

   Skipping this step leaves large PVCs unschedulable (`precheck new replica failed: insufficient storage`, volumes `faulted`).

## Verification

- Talos reports healthy:

  ```sh
  talosctl --nodes 192.168.1.10 --talosconfig ./talosconfig health
  ```

- Both nodes are `Ready`:

  ```sh
  kubectl get nodes
  ```

- Every Flux `Kustomization` is `Ready`, in order — `infra-platform-crds`, `infra-platform-controllers`, `infra-platform-configs`, then `apps`:

  ```sh
  flux get kustomizations
  ```

- The seeded token flows through ESO — `ExternalSecret`s report `SecretSynced`:

  ```sh
  kubectl get externalsecrets -A
  ```

For why the stages reconcile in that order, see [architecture](../explanation/architecture.md).

---

Up: [Homelab index](../index.md)
