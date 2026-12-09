# casper on Vultr: discovery

## Goal

`casper` runs on a Vultr `vc2-1c-2gb` in Madrid instead of UpCloud `es-mad1`, built by the same OpenTofu root and fed by the same `apps/casper/` stack, with Pangolin's data, certificates and secrets carried over. UpCloud is gone afterwards, and `casper` limits request rates itself. Done means every public hostname, the `tom` tunnel and the LAN's secondary resolver answer from the Vultr server, the old addresses appear nowhere in the repository, and no UpCloud resource, token or mention is left.

## Why Vultr

UpCloud's support confirmed on 2026-12-09 that there is no other route: traffic from Spanish ISPs reaches UpCloud Madrid through Frankfurt, about 47 ms from the owner's home line, while OVH Madrid answered in 6.5 ms and Vultr Madrid in 14 ms from the same line. The owner first chose an OVH VPS-1 LZ in OVH's Madrid Local Zone (2 vCore, 4 GB, €5.49 plus backups), then Vultr the same day (owner, 2026-12-09): OVH's public availability API (`GET /vps/order/rule/datacenter?ovhSubsidiary=ES&planCode=…`, read 2026-12-09) reported every Local Zone, Madrid included, `out-of-stock` for VPS-1 and VPS-2 LZ 2027 and VPS-1 LZ 2026, with no delivery date. No measurement from a second Spanish ISP existed when the owner decided; the switch entry measures the new server's own address from two ISPs before anything moves.

Facts read on 2026-12-09:

- **Plan:** `vc2-1c-2gb` in region `mad`: 1 vCPU, 2 GB, 55 GB, 2 TB of transfer, $10 a month (`https://api.vultr.com/v2/plans`); the 2-core `vc2-2c-4gb` is $20. "If you enable Automatic Backups, the Cloud Compute instance attracts a 20% monthly/hourly charge" (Vultr's backups FAQ), so $12 with backups. Tax is added on the invoice (Vultr's billing FAQ). The instance gets one public IPv4 at deployment; whether it is billed apart is not stated in Vultr's docs.
- **Provider:** `vultr/vultr` v2.34.0 (2026-12-01). `vultr_instance` takes `user_data` (cloud-init), `enable_ipv6`, `backups` with `backups_schedule`, `firewall_group_id`, `ssh_key_ids` and `ddos_protection`. Changing `os_id`, `region`, `hostname`, `ssh_key_ids`, `image_id`, `app_id`, `snapshot_id`, `script_id`, `reserved_ip_id`, `vpc_only` or `block_devices` replaces the server; `user_data` and `plan` are updated in place (`vultr/resource_vultr_instance.go`), and a new `user_data` is not run again on a running server. `vultr_firewall_group` and `vultr_firewall_rule` take IPv4 and IPv6 rules by protocol, port and source subnet.
- **Firewall:** "Vultr Firewall does not filter outgoing network traffic from your instance", and a group "must contain at least one rule before it is enforced" (Vultr's firewall-groups FAQ). Whether replies to the server's own UDP lookups pass without an inbound rule is not stated.
- **API keys:** a key carries its user's permissions, which IAM policies set by action, chosen in the console by service category then action (`compute.instance.*`, `compute.sshkey.*`, `network.firewall.*`, Vultr's IAM policy actions map); every user's API allowlist starts as any IPv4 and any IPv6.
- **No Anti-DDoS by default:** `ddos_protection` is a paid option whose price is not in Vultr's docs. UpCloud gave `casper` none either, so the accepted flood risk in `enbraile`'s hosting doc stands, and `casper` sheds floods itself.
- **LaLiga:** no report found of Vultr-hosted addresses being blocked; the blocks hit shared CDN and proxy addresses, and `casper` has one of its own ([casper → Why a VPS front door](../../homelab/explanation/casper.md#why-a-vps-front-door)).

## Decisions

### Scope

- **Q:** Does this idea also build the VictoriaMetrics + VictoriaLogs server? **A:** No, only `casper` (owner, 2026-12-09). **Why:** the monitoring idea reuses the Vultr account and the OpenTofu pattern set up here, and its own design settles separately.
- **Q:** Rate limits here or separately? **A:** Here, after the switch (owner, 2026-12-09). The backlog question "Where do rate limits and request size caps go?" moved into this idea's `tasks.md`. **Why:** nothing in front of `casper` sheds a flood.
- **Q:** Where do casper's rate limits and body cap go, and with which values? **A:** On every router Pangolin generates, through `traefik.additional_middlewares`, so cache hits stay unlimited; the cache's own fills are exempt. Per client address: Traefik `rateLimit` with an average of 20 requests per second and a burst of 60, and `inFlightReq` with 30 concurrent requests. No body cap on casper (owner, 2026-12-09): a 32 MiB cap through Traefik's `buffering` was decided first, then dropped the same day, because in Traefik v3.7.20 that middleware also holds every response whole before its first byte (`disableResponseBuffer` cannot be set from a file), measured locally at 5.04 s to first byte for a response streamed over 5 s, against 0.004 s without it; `files.pkmn` downloads would start only once casper held the whole file. **Why:** a flood is cut before the tunnel and `tom`, and six quiz players behind one address peak at about 12 requests per second; bodies stay bounded by the 30 open requests per address and are refused by the app or the store.
- **Out:** a CDN or proxy in front of `casper`; Vultr's paid DDoS protection; a copy of Pangolin's data off the provider (stays the backlog question "Are casper's backups enough?", reworded by the clean-up entry).

### Server and bootstrap

- **Q:** Which plan? **A:** `vc2-1c-2gb` in `mad`, Ubuntu 24.04, with automatic daily backups (owner, 2026-12-09). The same size as today; `plan` resizes in place if a game night needs `vc2-2c-4gb`.
- **Q:** How does the server get its bootstrap? **A:** `user_data`, from the existing `files/cloud-init.yaml.tftpl` and `local.managed_files`, as on UpCloud; cloud-init has a Vultr datasource. Whatever the template assumes of UpCloud's network is adapted from what the first boot shows.
- **Q:** What keeps OpenTofu from replacing the server? **A:** As for UpCloud ([casper → A server that keeps its data](../../homelab/explanation/casper.md#a-server-that-keeps-its-data)): `prevent_destroy`, and `ignore_changes` on `user_data`, `os_id` and `ssh_key_ids`, so a changed cloud-config or key never rebuilds it.
- **Q:** What may the API key do? **A:** It belongs to a user of its own in the Vultr organization, `dloez-casper-iac`, whose one policy allows every action of the console's Instances, SSH Keys and Firewall categories (`compute.instance.*`, `compute.sshkey.*`, `network.firewall.*`) and nothing else; backups are turned on and scheduled through the instance itself; the allowlist stays open, since CI calls from GitHub's runners, which have no fixed address. Stored as `Vultr - IaC`, field `password`, in `Homelab - Casper`, reaching OpenTofu and CI as `VULTR_API_KEY` through `op.env`. Created by the owner.

### Firewall and access

- **Q:** What replaces UpCloud's firewall? **A:** A `vultr_firewall_group` with the same rules, IPv4 and IPv6: TCP 80 and 443, UDP 51820 and ICMP from anywhere; UDP/TCP 53 and TCP 853 from `home_ipv4` only; SSH only from `ssh_allowed_cidrs`, empty by default. UpCloud's reply rules (UDP from 53, 123, 67, 547) and the UDP 53 drop exist because its firewall is stateless; none is carried over, since on the first boot (2026-12-09) DNS resolved and NTP synchronised without them.
- **Q:** How is SSH reached? **A:** As today: closed, and opened from the owner's machine with `-var ssh_allowed_cidrs`, which the next CI apply closes again ([create casper → Open SSH temporarily](../../homelab/how-to/create-casper.md#open-ssh-temporarily)). The owner's earlier choice of SSH from home only answered a host firewall on OVH; with a provider firewall the existing model applies.

### Cutover

- **Q:** How much downtime? **A:** Any time, downtime accepted (owner, 2026-12-09); no window planning.
- **Q:** How does Pangolin's data move? **A:** With the stack stopped on both servers, `/srv/pangolin` on Vultr is replaced wholesale by UpCloud's (database, `acme.json`, generated secrets, CrowdSec data, GeoLite2 files, the ACME token), through the owner's machine, then rendered again so `.env` holds the new address. Never merged with what the new server generated on its first start, since the database may depend on the old server secret.
- **Q:** When does UpCloud go? **A:** Right after the switch's checks pass (owner, 2026-12-09), as its own step: the server through OpenTofu, its on-demand backups and the API token by hand.
- **Where `casper`'s addresses are written:** `dns.tf` (from the server's outputs), `tom`'s NetworkPolicy `pangolin-site` (`homelab/apps/tom/pangolin.yaml`), the `pangolin.dloez.dev` and `dns.dloez.dev` mappings in both Blocky configs (`homelab/apps/tom/blocky-config.yaml`, `homelab/apps/casper/config/blocky/config.yml`, kept equal by `scripts/check-blocky-config.py`), the `dig @<ipv4>` check in `docs/homelab/how-to/upgrade-talos.md`, and the router's DHCP second DNS server (by hand). Blocky's port 53 follows the server through `/srv/pangolin/.env`. The Cloudflare token carries no IP filter today ([casper → Credentials](../../homelab/explanation/casper.md#credentials-and-the-two-vaults)).

### Other anchors

- **Interfaces:** DNS stays DNS-only, TTL 300, from `dns.tf`; the records follow the new outputs. `gerbil.base_endpoint` is a name, so the connector follows DNS.
- **Portability:** the cloud-config was written for UpCloud's datasource (DHCP for IPv4, SLAAC for IPv6); Vultr's network setup is checked on the first boot.
- **Observability:** unchanged; the monitoring idea covers `casper` later.
- **Verification:** the repo's gate in the root `CLAUDE.md` (OpenTofu fmt and validate, shellcheck, Compose config, Blocky check) plus the live checks in each entry.

## References

- `homelab/infrastructure/terraform/casper/` (`main.tf`, `dns.tf`, `variables.tf`, `op.env`, `sync-host.sh`, `files/cloud-init.yaml.tftpl`), `homelab/apps/casper/docker-compose.yml`, `homelab/apps/tom/pangolin.yaml`, `homelab/apps/tom/blocky-config.yaml`
- [casper](../../homelab/explanation/casper.md), [create casper](../../homelab/how-to/create-casper.md), [change casper](../../homelab/how-to/change-casper.md), [restore casper](../../homelab/how-to/restore-casper.md), [architecture → Secondary resolver on casper](../../homelab/explanation/architecture.md#secondary-resolver-on-casper), [tom and casper → Rate limits and request size caps](../../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)
- `vultr/terraform-provider-vultr` v2.34.0 (`vultr/resource_vultr_instance.go`, `website/docs/r/instance.html.markdown`, `website/docs/r/firewall_rule.html.markdown`); Vultr docs: backups FAQ, firewall-groups FAQ and rules, IAM policy actions map, user API access control
- Pangolin 1.27.2: the first admin needs the setup token printed in its log (`server/routers/auth/setServerAdmin.ts`, `server/setup/ensureSetupToken.ts`), so a fresh Pangolin on a public address cannot be claimed by a stranger
- Traefik v3.7.20: `pkg/middlewares/ratelimiter/`, `pkg/middlewares/inflightreq/`
- `enbraile`'s hosting doc, `docs/general/explanation/hosting.md`, which owns the hosting decision for the group's apps
