# casper on OVH: discovery

## Goal

`casper` runs on an OVH VPS-1 LZ in OVH's Madrid Local Zone instead of UpCloud `es-mad1`, built by the same OpenTofu root and fed by the same `apps/casper/` stack, with Pangolin's data, certificates and secrets carried over. UpCloud is gone afterwards, and `casper` limits request rates itself. Done means every public hostname, the `tom` tunnel and the LAN's secondary resolver answer from the OVH server, the old addresses appear nowhere in either repository, and no UpCloud resource, token or mention is left.

## Why OVH

Decided by the owner on 2026-12-09, after UpCloud's support confirmed there is no other route: traffic from Spanish ISPs reaches UpCloud Madrid through Frankfurt, about 47 ms from the owner's home line, while OVH Madrid answered in 6.5 ms and Vultr Madrid in 14 ms from the same line. No measurement from a second Spanish ISP existed when the owner decided; the switch entry measures the new server's own address from two ISPs before anything moves.

Against Vultr, which fits casper's current OpenTofu almost unchanged for about $10, OVH costs less (€5.49 plus €1.10 for seven daily backups, excl. VAT), gives 2 vCore, 4 GB and 40 GB NVMe instead of 1 vCPU and 2 GB, and is closer; the price is a different bootstrap and a host firewall. The owner chose OVH knowing that.

Facts read on 2026-12-09:

- **Plan:** `vps-2027-model1.LZ`, datacenter `EU-SOUTH-LZ-MAD`, 2 vCore, 4 GB, 40 GB NVMe, 500 Mbps unlimited, 1 IPv4 and an IPv6 /128 (`https://eu.api.ovh.com/v1/order/catalog/public/vps?ovhSubsidiary=ES`). The backup option is mandatory: `option-auto-backup-2027-1-model1.LZ` (€0.35) or `-7-` (€1.10).
- **Provider:** `ovh/ovh` v2.26.0 (2026-11-25). `ovh_vps` orders the VPS, takes `public_ssh_key` with `image_id`, and calls `POST /vps/{serviceName}/rebuild` to install it (`ovh/resource_vps.go`); it terminates through OVH's emailed token, which it reads back through the API itself (`ovh/order.go`, `orderDelete`). It has **no user data**. Draft PRs #1627 and #1628 rewrite `ovh_vps` for 3.0.0, breaking, and add `installation.post_installation_script`.
- **Post-install script:** the rebuild endpoint (BETA) takes `postInstallScript`, "Bash script run once on first boot after reinstall" (`https://eu.api.ovh.com/v1/vps.json`). No size limit is documented, and whether a Local Zone VPS accepts it is unknown.
- **No Anti-DDoS on a Local Zone VPS:** "a Local Zone VPS, unlike a regular VPS, does not include security features like Anti-DDoS, or advanced options such as Additional IP and Load Balancer" (OVH's VPS FAQ, updated 2026-07-16). The catalog's "Anti-DDoS: Yes" and OVH's Spanish Local Zone page say otherwise. UpCloud gave `casper` none either, so the accepted flood risk in `enbraile`'s hosting doc stands.
- **Edge Network Firewall:** IPv4 only (`ipOnFirewall: ipv4` in `https://eu.api.ovh.com/v1/ip.json`), stateless, 20 rules per IP, lets through what no rule matches (OVH's guide, updated 2026-11-24); whether it covers Local Zone IPs is not stated. Not used.
- **No WAF or rate limit at OVH** for this server: OWAF is a closed alpha in Gravelines without rate limiting or an API, and the Load Balancer has no rate limit and is not offered with a Local Zone VPS.
- **LaLiga:** no report found of OVH VPS addresses or OVH's CDN being blocked; OONI's 2026 report (2026-06-30) does not list AS16276 among the blocked networks.

## Decisions

### Scope

- **Q:** Does this idea also build the VictoriaMetrics + VictoriaLogs server? **A:** No, only `casper` (owner, 2026-12-09). **Why:** the monitoring idea reuses the OVH account, API key and OpenTofu pattern set up here, and its own design settles separately.
- **Q:** Rate limits here or separately? **A:** Here, after the switch (owner, 2026-12-09). The backlog question "Where do rate limits and request size caps go?" moved into this idea's `tasks.md`. **Why:** a Local Zone VPS has no Anti-DDoS, so `casper` must shed floods itself.
- **Out:** a CDN or proxy in front of `casper` (shared addresses and the LaLiga blocks, [casper → Why a VPS front door](../../homelab/explanation/casper.md#why-a-vps-front-door)); OVH's Edge Network Firewall; a copy of Pangolin's data off OVH (stays the backlog question "Are casper's backups enough?", reworded for OVH by the switch entry).

### Server and bootstrap

- **Q:** Which plan and backups? **A:** VPS-1 LZ in `EU-SOUTH-LZ-MAD`, Ubuntu 24.04, with the seven-rotation backup (owner, 2026-12-09). **Why:** seven dailies match today's UpCloud Week plan.
- **Q:** How does the server get its bootstrap? **A:** The existing `files/cloud-init.yaml.tftpl` stays the one bootstrap, unchanged in substance; no Ansible, no new shell provisioner (agent's proposal, owner agreed, 2026-12-09). It reaches cloud-init through OVH's `postInstallScript`: a small script that writes the rendered cloud-config where cloud-init reads it and runs it on that first boot. The call is made by a script in the root, run from a `terraform_data` keyed to the server's identity only, never to the cloud-config's content, so a changed cloud-config never reinstalls the server. **Fallback**, if the endpoint refuses it for a Local Zone VPS or the size: the owner pushes the same rendered cloud-config over SSH from their machine, as `sync-host.sh` does for host files. CI still never holds SSH.
- **Q:** What keeps OpenTofu from reinstalling or deleting the server? **A:** As for UpCloud ([casper → A server that keeps its data](../../homelab/explanation/casper.md#a-server-that-keeps-its-data)): `prevent_destroy`, and `ignore_changes` on every `ovh_vps` attribute that reaches the rebuild path or forces replacement, read from the provider's source; the provider is pinned below 3.0.
- **Q:** Where do OVH's API credentials live? **A:** A new 1Password item in `Homelab - Casper` named per the [1Password names](../../general/reference/conventions.md#1password-names) rule (for example `OVH - IaC`), with an application key, secret and consumer key whose rights cover only what ordering, reading, rebuilding and terminating the VPS need, reaching OpenTofu and CI through `op.env`. Created by the owner.

### Firewall and access

- **Q:** What replaces UpCloud's firewall? **A:** nftables on the host, as a managed host file (`files/`, written by cloud-init at creation, updated with `sync-host.sh`), in a table of its own: never `flush ruleset`, which would wipe Docker's rules. Inbound: TCP 80 and 443, UDP 51820, ICMP and ICMPv6 (neighbour discovery), established traffic, and SSH, DNS (UDP/TCP 53) and DoT (TCP 853) only from the home IPv4; everything else dropped. Because Docker forwards published ports past the input hook, a forward-hook chain also limits the published 53 and 853 to the home IPv4. Stateful, so UpCloud's reply rules for UDP 53, 123, 67 and 547 go.
- **Q:** How is SSH reached? **A:** Only from the home IPv4 (owner, 2026-12-09). The address is the existing sensitive `home_ipv4`, rendered into the ruleset; `managed_files` becomes a sensitive output, and nothing passes it on a command line, since CI logs and plan comments are public. If home's address changes, the way back in is OVH's console or rescue mode, which the server entry must prove works before the owner relies on it.

### Cutover

- **Q:** How much downtime? **A:** Any time, downtime accepted (owner, 2026-12-09); no window planning.
- **Q:** How does Pangolin's data move? **A:** With the stack stopped on both servers, `/srv/pangolin` on OVH is replaced wholesale by UpCloud's (database, `acme.json`, generated secrets, CrowdSec data, GeoLite2 files), through the owner's machine. Never merged with what the new server generated on its first start, since the database may depend on the old server secret.
- **Q:** When does UpCloud go? **A:** Right after the switch's checks pass (owner, 2026-12-09), as its own step: the server through OpenTofu, its on-demand backups and the API token by hand.
- **Where `casper`'s addresses are written:** `dns.tf` (from the server's outputs), `tom`'s NetworkPolicy `pangolin-site` (`homelab/apps/tom/pangolin.yaml`), the `pangolin.dloez.dev` and `dns.dloez.dev` mappings in both Blocky configs (`homelab/apps/tom/blocky-config.yaml`, `homelab/apps/casper/config/blocky/config.yml`, kept equal by `scripts/check-blocky-config.py`), the `dig @<ipv4>` check in `docs/homelab/how-to/upgrade-talos.md`, and the router's DHCP second DNS server (by hand). The Cloudflare token carries no IP filter today ([casper → Credentials](../../homelab/explanation/casper.md#credentials-and-the-two-vaults)).

### Other anchors

- **Interfaces:** DNS stays DNS-only, TTL 300, from `dns.tf`; the records follow the new outputs. `gerbil.base_endpoint` is a name, so the connector follows DNS.
- **Portability:** the cloud-config was written for UpCloud's datasource (DHCP for IPv4, SLAAC for IPv6). OVH's Ubuntu image, its own cloud-init datasource and its IPv6 setup are unknown until the server entry boots one.
- **Observability:** unchanged; the monitoring idea covers `casper` later.
- **Verification:** the repo's gate in the root `CLAUDE.md` (OpenTofu fmt and validate, shellcheck, Compose config, Blocky check) plus the live checks in each entry.

## References

- `homelab/infrastructure/terraform/casper/` (`main.tf`, `dns.tf`, `variables.tf`, `op.env`, `sync-host.sh`, `files/cloud-init.yaml.tftpl`), `homelab/apps/casper/docker-compose.yml`, `homelab/apps/tom/pangolin.yaml`, `homelab/apps/tom/blocky-config.yaml`
- [casper](../../homelab/explanation/casper.md), [create casper](../../homelab/how-to/create-casper.md), [change casper](../../homelab/how-to/change-casper.md), [restore casper](../../homelab/how-to/restore-casper.md), [architecture → Secondary resolver on casper](../../homelab/explanation/architecture.md#secondary-resolver-on-casper), [tom and casper → Rate limits and request size caps](../../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)
- `ovh/terraform-provider-ovh` at `fc4a216` (`ovh/resource_vps.go`, `ovh/order.go`, `docs/resources/vps.md`), PRs #1627 and #1628
- Pangolin 1.27.2: the first admin needs the setup token printed in its log (`server/routers/auth/setServerAdmin.ts`, `server/setup/ensureSetupToken.ts`), so a fresh Pangolin on a public address cannot be claimed by a stranger
- Traefik v3.7.20: `pkg/middlewares/ratelimiter/`, `pkg/middlewares/inflightreq/`
- `enbraile`'s hosting doc, `docs/general/explanation/hosting.md`, which owns the hosting decision for the group's apps
