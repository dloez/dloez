# Talos upgrades

Why `tom` upgrades Talos conservatively, and why a failed upgrade on a CM5 node cannot fall back by itself.

## The 2026-12-07 incident

`controlplane1` was upgraded from Talos v1.13.8 to the yama6a build `v1.14.7-2`, the latest release at the time, published three days earlier. The node never came back: no ARP reply, no Talos API, through a power-cycle. Reading its NVMe offline showed that the upgrade had rewritten the whole EFI partition (all `bcm2712*.dtb` device trees, 85 of the overlays, `u-boot.bin`, `BOOTAA64.efi`) and pointed GRUB at slot B. The cluster lost its API and, after a power-cycle, every workload, because `worker1` cannot get pod specs or its own API certificate without the control plane.

Upstream issue [yama6a/talos-raspberry-pi5#74](https://github.com/yama6a/talos-raspberry-pi5/issues/74), opened the day before, reports the same release leaving Pi 5 NVMe nodes unbootable: the v1.14.7 kernel and its new device-tree set hang at RP1 init (RP1 carries both Ethernet and the PCIe path to NVMe). The exact failure on the CM5 was not observed on a console, so the root cause is probable, not proven. The node was recovered with [recover a failed Talos upgrade](../how-to/recover-failed-talos-upgrade.md): restoring the v1.13.8 EFI and BOOT partitions offline brought it back with its config and etcd data intact, so the etcd snapshot was not needed.

## Why A/B slots do not save a CM5 node

Talos keeps the previous release in slot A of the BOOT partition and can boot it again. On the Pi 5 / CM5 build that is not enough: the firmware loads the device trees, overlays and U-Boot from the **shared EFI partition**, which every upgrade overwrites with the new release's set. Falling back to the old kernel then runs it against the new device trees, which upstream reports also fails. Recovery therefore means restoring the EFI and BOOT partitions *together* from the old release's image, offline.

There is no remote path either: `talosctl rollback` needs the node's API, and the blades have no HDMI or serial console attached.

## Why we upgrade to proven releases, not the newest

- The yama6a build is a single-maintainer community fork that rebuilds on a moving Raspberry Pi kernel tree. A release can ship without having been boot-tested on CM5 + NVMe.
- One control plane means a bad control-plane upgrade takes the whole cluster down, and recovery needs physical access to the NVMe.
- Letting a release age gives other users time to hit and report boot failures before we do. The policy itself is a rule in [homelab/CLAUDE.md](../../../homelab/CLAUDE.md).

## Why the exact build is recorded

The cluster ran "v1.13.8" with no record of which of the eleven `v1.13.8-N` fork builds. Recovery had to assume they were equivalent (they share kernel commit and overlay pin). Recording the full tag and digest makes a restore exact.

---

Up: [Homelab index](../index.md)
