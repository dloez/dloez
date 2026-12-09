# casper on Vultr: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Create casper's Vultr server from OpenTofu beside UpCloud

A second server, the Vultr one, comes up in the same root beside the UpCloud one, which keeps serving: created by OpenTofu with Ubuntu 24.04, bootstrapped by the existing cloud-config through `user_data`, behind a Vultr firewall group with UpCloud's rules ([discovery → Server and bootstrap](discovery.md#server-and-bootstrap), [→ Firewall and access](discovery.md#firewall-and-access)). The stack starts on it with a fresh, empty Pangolin, which nobody can claim without the setup token in its log; no name points at it yet.

**Do:**
- [ ] Owner: in Vultr, a policy allowing `compute.instance.*`, `compute.sshkey.*`, `compute.backup.*` and `network.firewall.*`, a user `dloez-casper-iac` with only that policy, and its API key in the item `Vultr - IaC` (field `api-key`) in `Homelab - Casper`; add `VULTR_API_KEY` to `op.env`.
- [ ] Add `vultr/vultr` to `versions.tf`, pinned; a `vultr_ssh_key` from `var.ssh_public_key`; a `vultr_instance` (`vc2-1c-2gb`, region `mad`, Ubuntu 24.04's `os_id` from the `vultr_os` data source, `enable_ipv6`, daily `backups_schedule`, `user_data = local.user_data`, hostname `casper`, label per the resource-name rule) with `prevent_destroy` and `ignore_changes = [user_data, os_id, ssh_key_ids]`.
- [ ] Add a `vultr_firewall_group` and `vultr_firewall_rule`s carrying `upcloud_firewall_rules`' rules for IPv4 and IPv6 from the same locals (`open_ports`, `resolver_ports`, `ssh_rules`), and attach it to the instance.
- [ ] Output the Vultr server's IPv4 and IPv6 beside UpCloud's; the DNS records stay on UpCloud's. Let `sync-host.sh` target the Vultr server when asked (for example `CASPER_TARGET=vultr`).
- [ ] On the first boot, read what cloud-init did (`cloud-init status --long`, `/var/log/cloud-init-output.log`, `ip -6 addr`) and adapt the template where it assumes UpCloud; check whether DNS and NTP replies reach the server without UpCloud's reply rules, and add them only if not.
- [ ] Document the Vultr server where the docs describe the server, firewall and credentials (`casper.md`, `create-casper.md`, `change-casper.md`, dictionary), saying UpCloud still serves until the switch.

**Acceptance:**
- Claude-run: the root `CLAUDE.md` gate (`tofu fmt -check -recursive homelab/infrastructure/terraform`, `tofu init -backend=false && tofu validate` in `casper/`, shellcheck on `casper/*.sh` and `casper/files/*.sh`, `docker compose -f homelab/apps/casper/docker-compose.yml config --quiet`, `python3 scripts/check-blocky-config.py`); the pull request's plan comment creates the Vultr server, key and firewall, changes nothing on UpCloud or in DNS, and shows no home address.
- Human-run: with SSH opened from this machine, `ssh root@<vultr-ipv4>` works and `cloud-init status --long` says done; `docker compose ps` in `/srv/pangolin` shows every service healthy and `/srv/pangolin/.env` holds the Vultr IPv4; from mobile data, ports 22, 53 and 853 time out while `curl -sk https://<vultr-ipv4>/ -o /dev/null -w '%{http_code}'` answers; `curl -6 -sk https://[<vultr-ipv6>]/` answers from a machine with IPv6; after the next CI apply SSH is closed again; a `tofu plan` with a changed cloud-config shows an in-place `user_data` change ignored, no replacement.
- Reuse: `files/cloud-init.yaml.tftpl` and `local.managed_files` as the one bootstrap; the firewall locals in `main.tf`; `sync-host.sh`; `op.env`; `home_ipv4` and `ssh_allowed_cidrs` from `variables.tf`.
- Neighbors: the `upcloud_server` block and its `lifecycle`, and `upcloud_firewall_rules`, in `main.tf`.
- Forbidden: a second bootstrap format; a key with more than the four action groups; the home address or a credential in a non-sensitive output or on a command line.

**Touches:** `homelab/infrastructure/terraform/casper/`, `docs/homelab/`

## Switch casper to the Vultr server

Every name, the tunnel and the LAN's secondary resolver move to the Vultr server with Pangolin's data, certificates and secrets from UpCloud ([discovery → Cutover](discovery.md#cutover)). Downtime is accepted.

**Do:**
- [ ] Measure first: a player on each of the two ISPs pings and traceroutes the Vultr server's own IPv4 (Windows: `ping -4 -n 20 <vultr-ipv4>` and `tracert -4 <vultr-ipv4>` in cmd); if either is worse than UpCloud's `pangolin.dloez.dev` from the same line, stop and tell the owner.
- [ ] Owner, SSH open on both: stop `pangolin.service` on both servers, replace Vultr's `/srv/pangolin` wholesale with UpCloud's through the owner's machine (`ssh … tar` to `ssh … tar`, owners and modes kept), and start it on Vultr only, which renders `.env` with its own address.
- [ ] One pull request: `dns.tf`'s locals and every output to the Vultr addresses; `pangolin-site`'s `ipBlock` in `homelab/apps/tom/pangolin.yaml`; `pangolin.dloez.dev` and `dns.dloez.dev` in both Blocky configs; the address in `docs/homelab/how-to/upgrade-talos.md` and any other doc that names the active server.
- [ ] Owner: set the router's DHCP second DNS server to the Vultr IPv4.
- [ ] Run `sync-host.sh check` against the Vultr server and place the ACME token with `sync-host.sh apply` if it differs.

**Acceptance:**
- Claude-run: the gate; `git grep -n '<upcloud-ipv4>'` and the IPv6 return nothing outside UpCloud's own resources; `dig +short pkmn.enbraile.vip pangolin.dloez.dev dns.dloez.dev @1.1.1.1` give the Vultr address after the TTL.
- Human-run: `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` answers; the admin login works and lists the site online; each public app name answers with a valid certificate (`openssl s_client` as in create casper's verification), Showdown included over its WebSocket; from home `dig @dns.dloez.dev example.com` and `dig +tls @dns.dloez.dev example.com` answer, and from mobile data they time out; `flux get kustomizations` is ready and the connector pod logs a connected tunnel.
- Reuse: [restore casper → Rebuild from nothing](../../homelab/how-to/restore-casper.md#rebuild-from-nothing) steps 4 and 5 for the NetworkPolicy, Blocky and DNS checks; `scripts/check-blocky-config.py`.
- Neighbors: `dloez` #99's change to the Blocky configs and Compose file.
- Forbidden: merging Vultr's first-start secrets or database with UpCloud's; deleting anything on UpCloud in this entry.

**Touches:** `homelab/infrastructure/terraform/casper/`, `homelab/apps/casper/`, `homelab/apps/tom/pangolin.yaml`, `homelab/apps/tom/blocky-config.yaml`, `docs/homelab/`
**After:** Create casper's Vultr server from OpenTofu beside UpCloud

## Delete UpCloud and every trace of it

The UpCloud server goes as soon as the switch's checks pass (owner, 2026-12-09), and with it the provider, its firewall rules, backups, token and every mention.

**Do:**
- [ ] One pull request: remove `upcloud_server`, `upcloud_firewall_rules`, the provider and its `prevent_destroy`, `UPCLOUD_TOKEN` from `op.env`, and the UpCloud outputs; the apply deletes the server.
- [ ] Owner: delete the server's on-demand backups in UpCloud's Control Panel, the `UpCloud - IaC` item in 1Password, and the API user or token; close the account if nothing else uses it.
- [ ] Rewrite the docs for Vultr: `casper.md` (why Vultr in Madrid as a dated decision, server and data, backups, firewall, host), `restore-casper.md` from Vultr's own backup docs (restore onto the server, and a new server from a backup), `create-casper.md`, `change-casper.md`, `architecture.md`, the dictionary, `docs/general/reference/ci.md` and the root `CLAUDE.md` layout row; reword the backlog question "Are casper's backups enough?" for Vultr.

**Acceptance:**
- Claude-run: the gate; `git grep -n -i upcloud` returns nothing outside git history; the plan comment destroys only UpCloud resources.
- Human-run: UpCloud's Control Panel shows no server, storage or backup; the workflow's plan on `main` reports no changes; `curl -sSI https://pangolin.dloez.dev/` still answers.
- Reuse: none
- Neighbors: [create casper](../../homelab/how-to/create-casper.md)'s structure for the rewritten how-tos.
- Forbidden: running this before the switch's human checks pass; leaving an UpCloud backup billed.

**Touches:** `homelab/infrastructure/terraform/casper/`, `docs/`, `CLAUDE.md`
**After:** Switch casper to the Vultr server

## Decide casper's rate limits and request size caps

**Needs the author:** Pangolin 1.27.2 cannot declare either per resource ([tom and casper → Rate limits and request size caps](../../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)), and nothing in front of `casper` sheds a flood (Vultr's DDoS protection is a paid option this idea leaves out). Choose where they go (limits in each API on `tom`, a Traefik middleware on `casper`'s `websecure` entry point through `traefik.additional_middlewares`, or both) and the numbers: requests per second and burst per client address (Traefik `rateLimit`), concurrent requests (`inFlightReq`), and the request body cap. Mind what shares or bypasses a limit: the cache's fills reach Traefik from the stack's own address (exempt them, [casper → Cache](../../homelab/explanation/casper.md#cache)); Showdown and the bot hold long WebSockets; several players may share one public address at home or behind an ISP's NAT. Recommended: a global per-address `rateLimit` and `inFlightReq` on `casper`, with numbers taken from the load check's request rates in `enbraile`'s hosting doc times a safety margin.

**Touches:** `docs/work-in-progress/casper-vultr/`

## Limit request rates on casper's public entry point

Traefik answers `429` past the limits the entry above decides, before Pangolin or the tunnel, and CrowdSec bans repeat offenders ([discovery → Scope](discovery.md#scope)).

**Do:**
- [ ] Add the middlewares the decision names to `apps/casper/config/traefik/` and attach them where it says, exempting the cache's fills.
- [ ] Document the limits in `tom-casper-tunnel.md` and `casper.md`.

**Acceptance:**
- Claude-run: the gate; `docker compose … config --quiet`; a local Traefik v3.7.20 with the config answers `429` past the limit (`for i in $(seq 1 200); do curl -s -o /dev/null -w '%{http_code}\n' …; done | sort | uniq -c`).
- Human-run: on the live server the same loop from one address gets `429`s while a second address is unaffected; a Showdown battle and the bot's panel keep working through a game night.
- Reuse: Traefik's `rateLimit` and `inFlightReq` middlewares; the existing `security-headers` middleware's place in `dynamic_config.yml`.
- Neighbors: the `casper-cache-*` routers and the `X-Casper-Cache-Fill` exemption in `dynamic_config.yml`.
- Forbidden: a limit that applies to the cache's fills; numbers not from the decision.

**Touches:** `homelab/apps/casper/config/traefik/`, `docs/homelab/`
**After:** Decide casper's rate limits and request size caps; Switch casper to the Vultr server
