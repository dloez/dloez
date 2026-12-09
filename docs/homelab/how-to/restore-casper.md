# Restore casper

Bring `casper` back after data loss or a broken server: roll the server's disk back to an UpCloud backup, restore only Pangolin's database, or rebuild the server from nothing.

**Since the switch to Vultr (2026-12-09) the UpCloud sections below describe the server that serves nothing.** Pangolin's data is on the Vultr server, covered by Vultr's daily automatic backups, which its console restores; this how-to is rewritten for Vultr when the UpCloud server is deleted ([casper → Moving to Vultr in Madrid](../explanation/casper.md#moving-to-vultr-in-madrid)). [Restore the database from a pre-upgrade copy](#restore-the-database-from-a-pre-upgrade-copy) works on either server unchanged. For what is backed up and how consistent it is, see [casper → Backups](../explanation/casper.md#backups).

## Prerequisites

- The `otofu` and `otofu_init` wrappers from [create casper](create-casper.md), and SSH open from this machine where a step needs it ([open SSH temporarily](create-casper.md#open-ssh-temporarily)).
- Access to the server in the UpCloud Control Panel.

## Restore the server from an UpCloud backup

Use this when the server boots but its data is bad (a broken upgrade, a mistaken change in the dashboard). It overwrites the whole disk, so everything since the backup is lost, including any secrets or certificates issued since.

1. In the UpCloud Control Panel, open the `casper` server → Backups, and pick the backup from before the problem. The Week plan keeps the last seven daily backups.
2. Restore it onto the server's disk. UpCloud shuts the server down for the restore, then it can be started again. The server keeps its ID, disk and addresses, so OpenTofu sees nothing new.
3. The backup was taken from a running server, so prefer the database copy it contains, which is consistent: open SSH, then

   ```sh
   ssh root@$IP 'systemctl stop pangolin && cp /srv/pangolin/backup/db.sqlite /srv/pangolin/config/db/db.sqlite && systemctl start pangolin'
   ```

4. `casper-sync` redeploys `main` within five minutes if the backup held an older release.
5. If Traefik's ACME token was rotated after the backup, the disk holds the old one: place the current one with [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token), steps 2 to 5.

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

Use this when the server is gone or cannot be repaired. When a server is deleted, UpCloud keeps its Simple Backups as on-demand backups until they are deleted by hand, so the data outlives the server. The new server gets new addresses, and the same apply moves the DNS records to them.

1. In the UpCloud Control Panel, find the newest good backup of casper's disk (under the server while it exists, under Storage → Backups after), and **clone** it into a new disk in `es-mad1`. Note the new disk's UUID. If there is no backup, there is no copy of Pangolin's data: skip to step 3 and run it without `-var template`, then set Pangolin up again from [create casper](create-casper.md) step 11, and re-create the site and its connector credentials.
2. If the old server still exists, delete it in the Control Panel (it is protected only by `prevent_destroy` in OpenTofu, not in UpCloud) and wait until it is gone.
3. Create the replacement from the cloned disk. The server is missing from UpCloud, so the plan creates it and its firewall rules and updates the A and AAAA records; `template` is read only at creation:

   ```sh
   otofu_init
   otofu apply -var template=<cloned-disk-uuid>
   ```

   cloud-init runs again on the new server (it is a new instance), rewrites the host files, and starts the stack on the data the disk carried; `casper-render` finds the secrets already there and keeps them, Traefik's ACME token included.

   Without a backup there is no token on the disk: place it with [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token), steps 2 to 5.
4. The site connector on `tom` may only reach `casper`'s IPv4 written in the NetworkPolicy `pangolin-site` in `homelab/apps/tom/pangolin.yaml`. Replace the `ipBlock` with the new address (`otofu output -raw ipv4`, as `/32`), and in the same pull request replace `pangolin.dloez.dev`'s addresses in Blocky's mapping in `homelab/apps/tom/blocky-config.yaml` and `homelab/apps/casper/config/blocky/config.yml` with the new IPv4 and IPv6 (`otofu output -raw ipv6`), so the LAN finds the dashboard too, and `dns.dloez.dev`'s with the new IPv4 in both; merge it. Blocky's port 53 needs no change: `casper-render` writes the new server's own IPv4 into `/srv/pangolin/.env` on every start ([architecture → Secondary resolver on casper](../explanation/architecture.md#secondary-resolver-on-casper)).
5. After the DNS TTL (300 seconds, in public DNS and in Blocky), `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` answers, and the site connector reconnects by itself once the name resolves to the new address and Flux has applied the policy, since its credentials are in Pangolin's database.
6. Delete the cloned disk's source backups you no longer need in the Control Panel; on-demand backups are billed until deleted.

The next CI apply runs without `-var template`, and `template` is in `ignore_changes`, so it does not try to rebuild the server from Ubuntu. Not verified without UpCloud's API: that `template.storage` accepts a cloned normal disk's UUID, not only a template's (the provider's description says "a valid storage UUID or template name"). If it refuses, turn the cloned disk into a private template in the Control Panel first and use that template's UUID.

## Verification

- `curl -sS -o /dev/null -w '%{http_code}\n' https://pangolin.dloez.dev/` prints `200`, and the certificate is still valid (`openssl s_client` as in [create casper](create-casper.md#verification)).
- The admin login from the owner's private vault works, and the organization's sites and resources are listed.
- The workflow's plan on `main` reports no changes.
- The server's Backups tab shows Simple Backup on the Week plan.

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Create casper](create-casper.md), [Change casper](change-casper.md)
