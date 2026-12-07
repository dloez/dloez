# Recover a failed Talos upgrade

Bring a CM5 node back to its previous Talos build after an upgrade left it unbootable, keeping its machine config and etcd data. The node's NVMe is fixed offline from a WSL machine. For why the node cannot fall back by itself, see [Talos upgrades](../explanation/talos-upgrades.md).

## Prerequisites

- The node has stayed unreachable for 10+ minutes after the upgrade and after one power-cycle (no ping, no Talos API).
- An etcd snapshot taken before the upgrade (`etcd-backup-*.db`), for the fallback path.
- The fork build the node ran before the upgrade, and its `metal-arm64-rpi5.raw.xz` downloaded from [yama6a releases](https://github.com/yama6a/talos-raspberry-pi5/releases), checksum verified, and decompressed.
- A USB NVMe enclosure, and a Windows host with WSL (or any Linux machine).
- `sudo` in WSL. `mtools` is optional, for reading the EFI partition without mounting.

## Steps

1. Power the node off and move its NVMe to the USB enclosure. Leave the other node running.

2. Attach the disk to WSL. In PowerShell, find the disk by size and model (`Get-Disk`), then in an **admin** PowerShell:

   ```powershell
   wsl --mount \\.\PHYSICALDRIVE<N> --bare
   ```

   In WSL, `lsblk -o NAME,SIZE,PARTLABEL` must show the Talos layout: `EFI`, `BIOS`, `BOOT`, `META`, `STATE`, `EPHEMERAL`.

3. Back up everything before EPHEMERAL (GPT, EFI, BOOT, META, STATE — about 2.2 GiB). STATE holds the machine config with its secrets, so keep the image private:

   ```sh
   sudo dd if=/dev/sdX of=~/cp-recovery/disk-head.img bs=1M count=2203 conv=fsync status=progress
   sudo chown "$USER" ~/cp-recovery/disk-head.img && chmod 600 ~/cp-recovery/disk-head.img
   ```

4. Confirm the diagnosis. The WSL 5.15 kernel cannot mount Talos's XFS partitions (`unknown incompatible features`), but the EFI partition is FAT. Compare its device trees against the previous build's image, and read the GRUB default from the backup:

   ```sh
   grep -aoE 'set default="[^"]*"|menuentry "[^"]*"' ~/cp-recovery/disk-head.img | sort -u
   ```

   An upgrade-caused failure shows EFI files dated at upgrade time that differ from the old image, and `set default` naming the new slot.

5. Check the partition geometry matches the image: `sfdisk -d <image>.raw` and `/sys/block/sdX/sdX{1,3}/start` and `size` must agree for EFI and BOOT. Then write **both** EFI and BOOT from the old image as a pair (GRUB finds BOOT by filesystem UUID, so never mix an image's EFI with the disk's BOOT). Do not touch META, STATE or EPHEMERAL:

   ```sh
   sudo dd if=<image>.raw of=/dev/sdX1 bs=1M iflag=skip_bytes,count_bytes skip=$((EFI_START*512)) count=$((EFI_SIZE*512)) conv=fsync
   sudo dd if=<image>.raw of=/dev/sdX3 bs=1M iflag=skip_bytes,count_bytes skip=$((BOOT_START*512)) count=$((BOOT_SIZE*512)) conv=fsync
   ```

   Verify each with `cmp -n <bytes> -i 0:<offset> /dev/sdXn <image>.raw`.

6. Detach (`wsl --unmount \\.\PHYSICALDRIVE<N>` in admin PowerShell), refit the NVMe and power the node on. It boots the old build against its existing STATE and EPHEMERAL.

7. Uncordon the node. `talosctl upgrade` cordons it before rebooting and only uncordons on success, so it stays `SchedulingDisabled`:

   ```sh
   kubectl uncordon <node>
   ```

   After a cold boot, the worker's pods show `Unknown` for a few minutes until the kubelet recreates them against the restored API server; this is expected.

8. **Fallback**, if the node comes up in maintenance mode or etcd refuses its data: reflash the whole old image, apply the existing node config, and restore etcd from the snapshot. Never run a plain `bootstrap` on a control plane with a snapshot to restore — it starts an empty cluster:

   ```sh
   talosctl apply-config --insecure -n 192.168.1.10 --file controlplane.yaml
   talosctl -n 192.168.1.10 bootstrap --recover-from=./etcd-backup-<date>.db
   ```

## Verification

- The node answers and runs the old build:

  ```sh
  talosctl -n 192.168.1.10 version --short
  ```

- etcd is healthy with its existing members:

  ```sh
  talosctl -n 192.168.1.10 etcd status
  talosctl -n 192.168.1.10 etcd members
  ```

- Both nodes are `Ready`, the worker's Talos API answers again (it needs the control plane to issue its certificate), and Flux is `Ready`:

  ```sh
  kubectl get nodes
  talosctl -n 192.168.1.11 version --short
  flux get kustomizations
  ```

---

Up: [Homelab index](../index.md)
