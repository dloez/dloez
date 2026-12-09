# casper on Vultr: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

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
