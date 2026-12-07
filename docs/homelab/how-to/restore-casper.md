# Restore casper

Bring `casper` back after data loss or a broken server: roll the whole server back to a Hetzner backup, restore only Pangolin's database, or rebuild the server from nothing on the same IPs. For what is backed up and how consistent it is, see [casper → Backups](../explanation/casper.md#backups).

## Prerequisites

- The `otofu` and `otofu_init` wrappers from [create casper](create-casper.md), and SSH open from this machine where a step needs it ([open SSH temporarily](create-casper.md#open-ssh-temporarily)).
- Access to the `casper` project in the Hetzner Console.

## Restore the server from a Hetzner backup

Use this when the server boots but its data is bad (a broken upgrade, a mistaken change in the dashboard). It overwrites the whole disk, so everything since the backup is lost, including any secrets or certificates issued since.

1. In the Hetzner Console, open the `casper` server → Backups, and pick the backup from before the problem. Hetzner keeps the last seven daily backups.
2. Turn off **rebuild protection** for the server (Overview → Protection); the restore is a rebuild.
3. Choose **Rebuild from backup**. The server keeps its ID and IPs, so OpenTofu sees nothing new.
4. Turn rebuild protection back on, or let the next CI apply do it (`rebuild_protection = true`).
5. The backup was taken from a running server, so prefer the database copy it contains, which is consistent: open SSH, then

   ```sh
   ssh root@$IP 'systemctl stop pangolin && cp /srv/pangolin/backup/db.sqlite /srv/pangolin/config/db/db.sqlite && systemctl start pangolin'
   ```

6. `casper-sync` redeploys `main` within five minutes if the backup held an older release.

## Restore the database from a pre-upgrade copy

Use this when an upgrade migrated the database and the stack no longer starts, even after `casper-sync` rolled the files back. Open SSH, then:

1. List the copies; each is named after the commit that was about to be deployed:

   ```sh
   ssh root@$IP 'ls -l /srv/pangolin/backup/'
   ```

2. Make sure the running release is the old one (`readlink /var/lib/casper-sync/current` and its `.revision`); if the bad commit is still on `main`, revert it there first, or `casper-sync` will try it again once `main` changes.
3. Put the copy back and start the stack:

   ```sh
   ssh root@$IP 'systemctl stop pangolin && cp /srv/pangolin/backup/db-before-<commit>.sqlite /srv/pangolin/config/db/db.sqlite && systemctl start pangolin'
   ```

## Rebuild from nothing

Use this when the server is gone or cannot be repaired. Backups are deleted with their server, so first turn one into a snapshot while the server still exists; the new server boots from that snapshot with its data, secrets and certificates, on the same primary IPs.

1. In the Hetzner Console, on the `casper` server → Backups, **Convert to snapshot** on the newest good backup, and note the snapshot's ID. If the server is already gone and no snapshot exists, there is no copy of Pangolin's data: run step 3 without `-var image`, then set Pangolin up again from [create casper](create-casper.md) step 11, and re-create the site and its connector credentials.
2. Turn off delete protection on the server, delete it in the Console, and wait until it is gone. The primary IPs stay; they are protected separately.
3. Create the replacement from the snapshot. The server is missing from Hetzner, so the plan creates it; `image` is read only at creation:

   ```sh
   otofu_init
   otofu apply -var image=<snapshot-id>
   ```

   cloud-init runs again on the new server (it is a new instance), rewrites the host files, and starts the stack on the data the snapshot carried; `casper-render` finds the secrets already there and keeps them.
4. After a minute, `curl -sSI https://pangolin.enbraile.vip/ | grep -i x-casper-revision` answers, and the site connector on `tom` reconnects by itself, since its credentials are in Pangolin's database.
5. Delete the snapshot in the Console when it is no longer needed; snapshots are billed per GB and never expire.

The next CI apply runs without `-var image`, and `image` is in `ignore_changes`, so it does not try to rebuild the server back to Ubuntu.

## Verification

- `curl -sS -o /dev/null -w '%{http_code}\n' https://pangolin.enbraile.vip/` prints `200`, and the certificate is still valid (`openssl s_client` as in [create casper](create-casper.md#verification)).
- The admin from `Pangolin - Casper Admin` can log in, and the organization's sites and resources are listed.
- The workflow's plan on `main` reports no changes.
- The server's Backups tab shows backups enabled, and its protection shows delete and rebuild protection on.

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Create casper](create-casper.md), [Change casper](change-casper.md)
