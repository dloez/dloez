# casper on Vultr: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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
