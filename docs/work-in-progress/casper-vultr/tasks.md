# casper on Vultr: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Limit request rates on Pangolin's routers

Every router Pangolin generates gets a per-address `rateLimit` (average 20/s, burst 60) and an `inFlightReq` (30) through `traefik.additional_middlewares`, so Traefik answers `429` before Pangolin, the tunnel or `tom`; cache hits stay unlimited and the cache's fills are exempt ([discovery → Scope](discovery.md#scope)). CrowdSec still bans repeat offenders.

**Do:**
- [ ] Define the two middlewares in `apps/casper/config/traefik/dynamic_config.yml` and list them in `traefik.additional_middlewares` in `apps/casper/config/config.yml` (a Pangolin restart, [casper → Stack updates](../../homelab/explanation/casper.md#stack-updates-are-pulled-like-flux)).
- [ ] Exempt the cache's fills, which all reach Pangolin's routers from the cache container's one address with `X-Casper-Cache-Fill: 1`. Build choice, read from Pangolin 1.27.2 and Traefik v3.7.20 and tested locally: for example fill routers of our own above Pangolin's (priority 100) that match the header and the stack's network and name Pangolin's services (`<key>-<name>-service`, where `key` carries the resource's database ID), or keying the limits on the visitor's address that nginx forwards, with `forwardedHeaders.trustedIPs` limited to the stack's network. Record the choice and its failure mode in `casper.md`.
- [ ] Document the limits in `tom-casper-tunnel.md` (its Rate limits and request size caps section) and `casper.md`.

**Acceptance:**
- Claude-run: the gate; a local Traefik v3.7.20 with the config answers `429` past the limit from one address (`for i in $(seq 1 200); do curl -s -o /dev/null -w '%{http_code}\n' …; done | sort | uniq -c`) and a burst of fills from the cache's address gets no `429`; a WebSocket upgrade still works through the middlewares.
- Human-run: on the live server the loop run in parallel from one address (`seq 1 200 | xargs -P 8 -I{} curl -s -o /dev/null -w '%{http_code}\n' https://…`; a sequential loop is delayed, not refused) gets `429`s while a second address is unaffected; a save upload, a Showdown battle and the bot's panel keep working through a game night.
- Reuse: Traefik's `rateLimit` and `inFlightReq` middlewares; the existing `security-headers` middleware's place in `dynamic_config.yml`.
- Neighbors: the `casper-cache-*` routers and the `X-Casper-Cache-Fill` handling in `dynamic_config.yml` and `config/cache/`.
- Forbidden: a limit that applies to the cache's fills; numbers not from the decision; trusting forwarded headers from outside the stack's own network.

**Touches:** `homelab/apps/casper/config/`, `docs/homelab/`
