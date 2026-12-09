# Restore casper

Bring `casper` back after data loss or a broken server: roll the server back to a Vultr backup, restore only Pangolin's database, or rebuild the server from a backup or from nothing. For what is backed up and how consistent it is, see [casper → Backups](../explanation/casper.md#backups).

## Prerequisites

- The `otofu` and `otofu_init` wrappers from [create casper](create-casper.md), and SSH open from this machine where a step needs it ([open SSH temporarily](create-casper.md#open-ssh-temporarily)).
- Access to the server in Vultr's console (Products → Compute → `dloez-casper-pangolin-server`).

## Restore the server from a Vultr backup

Use this when the server boots but its data is bad (a broken upgrade, a mistaken change in the dashboard). It overwrites the whole server, so everything since the backup is lost, including any secrets or certificates issued since.

1. In Vultr's console, open the server → **Backups**, and pick the backup from before the problem.
2. Click **Restore**. Vultr overwrites the server with the backup ("any data on your Cloud Compute instance is overwritten", Vultr's backups FAQ). The server keeps its ID and addresses, so OpenTofu sees nothing new.
3. The backup was taken from a running server, so prefer the database copy it contains, which is consistent: open SSH, then

   ```sh
   ssh root@$(otofu output -raw ipv4) 'systemctl stop pangolin && cp /srv/pangolin/backup/db.sqlite /srv/pangolin/config/db/db.sqlite && systemctl start pangolin'
   ```

4. `casper-sync` redeploys `main` within five minutes if the backup held an older release.
5. If Traefik's ACME token was rotated after the backup, the server holds the old one: place the current one with [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token), steps 2 to 5.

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

## Rebuild from a backup or from nothing

Use this when the server is gone or cannot be repaired. A backup can only be restored onto the server it belongs to, so the data goes to a new server through a snapshot. The new server gets new addresses, and the same apply moves the DNS records to them.

1. While the old server still exists, open it in Vultr's console → **Backups**, and **Convert** the newest good backup to a snapshot; note the snapshot's ID under Orchestration → Snapshots. Vultr's docs do not say what happens to a server's backups when it is deleted, so convert first. If there is no backup and no snapshot, there is no copy of Pangolin's data: skip to step 3 and run it without `-var snapshot`, then set Pangolin up again from [create casper](create-casper.md) step 11, and re-create the site and its connector credentials. A new database gives the resources new IDs: read them and update the three fill routers and `casper-monitoring` in `homelab/apps/casper/config/traefik/dynamic_config.yml` ([casper → Rate limits](../explanation/casper.md#rate-limits)).
2. Delete the old server in Vultr's console (it is protected only by `prevent_destroy` in OpenTofu, not in Vultr) and wait until it is gone.
3. Create the replacement from the snapshot. The server is missing from Vultr, so the plan creates it and updates the A and AAAA records; `snapshot` is read only at creation:

   ```sh
   otofu_init
   otofu apply -var snapshot=<snapshot-id>
   ```

   The firewall group and SSH key stay as they were and are attached to the new server. Not verified: that cloud-init runs again on a server created from a snapshot (it is a new instance, so it should), rewriting the host files and starting the stack on the data the snapshot carried; `casper-render` finds the secrets already there and keeps them, Traefik's ACME token included, and writes the new IPv4 into `.env`. Vultr's docs warn that a server created from a snapshot "may take an additional 10-15 minutes" (Vultr's snapshot restore guide).

   Without a backup there is no token on the server: place it with [change casper → Place or rotate the ACME token](change-casper.md#place-or-rotate-the-acme-token), steps 2 to 5. Nor is the collector's settings file: place it with [create casper → Send casper's metrics and logs](create-casper.md#send-caspers-metrics-and-logs), step 2, then recreate `alloy`; until then Alloy idles.
4. The site connector on `tom` may only reach `casper`'s IPv4 written in the NetworkPolicy `pangolin-site` in `homelab/apps/tom/pangolin.yaml`. Replace the `ipBlock` with the new address (`otofu output -raw ipv4`, as `/32`), and in the same pull request replace `pangolin.dloez.dev`'s and `monitoring.dloez.dev`'s addresses in Blocky's mapping in `homelab/apps/tom/blocky-config.yaml` and `homelab/apps/casper/config/blocky/config.yml` with the new IPv4 and IPv6 (`otofu output -raw ipv6`), so the LAN finds the dashboard too, `dns.dloez.dev`'s with the new IPv4 in both, and the address in [upgrade Talos](upgrade-talos.md)'s check; merge it. Blocky's port 53 needs no change: `casper-render` writes the new server's own IPv4 into `/srv/pangolin/.env` on every start ([architecture → Secondary resolver on casper](../explanation/architecture.md#secondary-resolver-on-casper)). Set the router's DHCP second DNS server to the new IPv4 too.
5. After the DNS TTL (300 seconds, in public DNS and in Blocky), `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` answers, and the site connector reconnects by itself once the name resolves to the new address and Flux has applied the policy, since its credentials are in Pangolin's database.
6. Delete the snapshot in Vultr's console once the server is back: "Vultr charges $0.05/GB per month for the compressed size of your Snapshots" (Vultr's snapshots FAQ).

The next CI apply runs without `-var snapshot`, and `snapshot_id` and `os_id` are in `ignore_changes`, so it does not try to rebuild the server from Ubuntu.

## Verification

- `curl -sS -o /dev/null -w '%{http_code}\n' https://pangolin.dloez.dev/` prints `200`, and the certificate is still valid (`openssl s_client` as in [create casper](create-casper.md#verification)).
- The admin login from the owner's private vault works, and the organization's sites and resources are listed.
- The workflow's plan on `main` reports no changes.
- The server's Backups tab in Vultr's console shows automatic backups on, daily.

---

Up: [Homelab index](../index.md) · Related: [casper](../explanation/casper.md), [Create casper](create-casper.md), [Change casper](change-casper.md)
