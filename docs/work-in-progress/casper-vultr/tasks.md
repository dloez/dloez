# casper on Vultr: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Delete UpCloud and every trace of it

The UpCloud server goes as soon as the switch's checks pass (owner, 2026-12-09), and with it the provider, its firewall rules, backups, token and every mention.

**Do:**
- [ ] One pull request: remove `upcloud_server`, `upcloud_firewall_rules` and their locals, variables and outputs; the apply deletes the server and its firewall. The UpCloud provider, its lock entry and `UPCLOUD_TOKEN` stay in this one, since OpenTofu needs them to destroy what the state still holds.
- [ ] A second pull request, after that apply: remove the provider from `versions.tf`, its lock entry, `UPCLOUD_TOKEN` from `op.env`, and the `UpCloud - IaC` clause in casper.md's credentials bullet.
- [ ] Owner: remove `/srv/pangolin.first-boot` on the Vultr server.
- [ ] Owner: delete the server's on-demand backups in UpCloud's Control Panel, the `UpCloud - IaC` item in 1Password, and the API user or token; close the account if nothing else uses it.
- [ ] Rewrite the docs for Vultr: `casper.md` (why Vultr in Madrid as a dated decision, server and data, backups, firewall, host), `restore-casper.md` from Vultr's own backup docs (restore onto the server, and a new server from a backup), `create-casper.md`, `change-casper.md`, `architecture.md`, the dictionary, `docs/general/reference/ci.md` and the root `CLAUDE.md` layout row; reword the backlog question "Are casper's backups enough?" for Vultr.

**Acceptance:**
- Claude-run: the gate; `git grep -n -i upcloud` finds only dated history (casper's decisions and this idea); the first plan comment destroys only `upcloud_server.casper` and `upcloud_firewall_rules.casper`, the second plans no change.
- Human-run: UpCloud's Control Panel shows no server, storage or backup; the workflow's plan on `main` reports no changes; `curl -sSI https://pangolin.dloez.dev/` still answers.
- Reuse: none
- Neighbors: [create casper](../../homelab/how-to/create-casper.md)'s structure for the rewritten how-tos.
- Forbidden: running this before the switch's human checks pass; leaving an UpCloud backup billed.

**Touches:** `homelab/infrastructure/terraform/casper/`, `docs/`, `CLAUDE.md`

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
**After:** Decide casper's rate limits and request size caps
