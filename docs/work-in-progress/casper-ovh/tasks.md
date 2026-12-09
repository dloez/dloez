# casper on OVH: tasks

Highest priority first. Decisions and facts: [discovery.md](discovery.md).

## Order casper's OVH server from OpenTofu, booted from casper's cloud-config behind a host firewall

A second server, the OVH one, comes up in the same root beside the UpCloud one, which keeps serving: ordered by OpenTofu, installed with Ubuntu 24.04, bootstrapped by the existing cloud-config through OVH's post-install script, and closed by an nftables firewall from its first boot ([discovery → Server and bootstrap](discovery.md#server-and-bootstrap), [→ Firewall and access](discovery.md#firewall-and-access)). The stack starts on it with a fresh, empty Pangolin, which nobody can claim without the setup token in its log; no name points at it yet.

**Do:**
- [ ] Owner: create the OVH API credentials (application key, secret, consumer key with rights limited to ordering, reading, rebuilding and terminating the VPS, and reading notification emails for termination) and store them in a new item in `Homelab - Casper`; add the references to `op.env`.
- [ ] Add `ovh/ovh` to `versions.tf`, pinned below 3.0, and an `ovh_vps` for `vps-2027-model1.LZ` in `EU-SOUTH-LZ-MAD`, Ubuntu 24.04, the seven-rotation backup option and the `Casper - SSH Key` public key; read `ovh/resource_vps.go` for every attribute that reaches `/rebuild` or forces replacement and put them in `ignore_changes`, with `prevent_destroy`; name it per the resource-name rule.
- [ ] Add a script in the root that calls `POST /vps/{serviceName}/rebuild` with `postInstallScript` (the rendered cloud-config written for cloud-init and run on that boot), signing the request with `curl` and `openssl`, taking every value from the environment, never the command line; run it from a `terraform_data` keyed to the server's ID only. If OVH refuses the script for a Local Zone VPS or its size, record that here and use the fallback: the owner pushes the rendered cloud-config over SSH.
- [ ] Adapt the cloud-config for OVH where it assumes UpCloud (datasource, network, swap), from what the first boot shows.
- [ ] Add the nftables ruleset as a managed host file rendered with `home_ipv4`: own table, input and forward chains as in discovery; mark `managed_files` sensitive and check `sync-host.sh` still reads it.
- [ ] Output the OVH server's IPv4 and IPv6 beside UpCloud's; the DNS records stay on UpCloud's.
- [ ] Document the OVH server where the docs describe the server, firewall and credentials (`casper.md`, `create-casper.md`, `change-casper.md`, dictionary), saying UpCloud still serves until the switch.

**Acceptance:**
- Claude-run: the root `CLAUDE.md` gate (`tofu fmt -check -recursive homelab/infrastructure/terraform`, `tofu init -backend=false && tofu validate` in `casper/`, shellcheck on `casper/*.sh` and `casper/files/*.sh`, `docker compose -f homelab/apps/casper/docker-compose.yml config --quiet`, `python3 scripts/check-blocky-config.py`); the pull request's plan comment shows the new server and no change to the UpCloud server or the DNS records, and no home address.
- Human-run: after the apply, from home `ssh root@<ovh-ipv4>` works and `cloud-init status --long` says done; from mobile data, port 22 and 53 time out while `curl -sk https://<ovh-ipv4>/ -o /dev/null -w '%{http_code}'` answers; `nft list ruleset` shows Docker's tables and casper's own; `docker compose ps` in the stack shows every service healthy; `curl -6 -sk https://[<ovh-ipv6>]/` answers from a machine with IPv6 outside home. Lockout drill: with SSH closed to you (for example from mobile data), get a root shell through OVH's console or rescue mode; if that is impossible, stop and add a `**Needs the author:**` entry above the switch, since it reopens the SSH decision. A second `tofu plan` with a changed cloud-config shows no reinstall.
- Reuse: `files/cloud-init.yaml.tftpl` and `local.managed_files` in `main.tf` as the one bootstrap; `sync-host.sh` for host-file updates; `op.env` for credentials; `home_ipv4` from `variables.tf`.
- Neighbors: the `upcloud_server` block and its `lifecycle` in `main.tf`; `sync-host.sh` for passing secrets through the environment.
- Forbidden: Ansible or a second bootstrap format; `flush ruleset`; a `terraform_data` keyed to the cloud-config; a credential or the home address on a command line or in a non-sensitive output; the provider at 3.x.

**Touches:** `homelab/infrastructure/terraform/casper/`, `docs/homelab/`

## Switch casper to the OVH server

Every name, the tunnel and the LAN's secondary resolver move to the OVH server with Pangolin's data, certificates and secrets from UpCloud ([discovery → Cutover](discovery.md#cutover)). Downtime is accepted.

**Do:**
- [ ] Measure first: a player on each of the two ISPs pings and traceroutes the OVH server's own IPv4 (Windows: `ping -4 -n 20 <ovh-ipv4>` and `tracert -4 <ovh-ipv4>` in cmd); if either is worse than UpCloud's `pangolin.dloez.dev` from the same line, stop and tell the owner.
- [ ] Owner, SSH open on both: stop `pangolin.service` on both servers, replace OVH's `/srv/pangolin` wholesale with UpCloud's through the owner's machine (`ssh … tar` to `ssh … tar`, owners and modes kept), and start it on OVH only.
- [ ] One pull request: `dns.tf`'s locals and every output to the OVH addresses; `pangolin-site`'s `ipBlock` in `homelab/apps/tom/pangolin.yaml`; `pangolin.dloez.dev` and `dns.dloez.dev` in both Blocky configs; the address in `docs/homelab/how-to/upgrade-talos.md` and any other doc that names the active server.
- [ ] Owner: set the router's DHCP second DNS server to the OVH IPv4.
- [ ] Run `sync-host.sh check` against the OVH server and place the ACME token with `sync-host.sh apply` if it differs.

**Acceptance:**
- Claude-run: the gate; `git grep -n '<upcloud-ipv4>'` and the IPv6 return nothing outside UpCloud's own resources; `dig +short pkmn.enbraile.vip pangolin.dloez.dev dns.dloez.dev @1.1.1.1` give the OVH address after the TTL.
- Human-run: `curl -sSI https://pangolin.dloez.dev/ | grep -i x-casper-revision` answers; the admin login works and lists the site online; each public app name answers with a valid certificate (`openssl s_client` as in create casper's verification), Showdown included over its WebSocket; from home `dig @dns.dloez.dev example.com` and `dig +tls @dns.dloez.dev example.com` answer, and from mobile data they time out; `flux get kustomizations` is ready and the connector pod logs a connected tunnel.
- Reuse: [restore casper → Rebuild from nothing](../../homelab/how-to/restore-casper.md#rebuild-from-nothing) steps 4 and 5 for the NetworkPolicy, Blocky and DNS checks; `scripts/check-blocky-config.py`.
- Neighbors: `dloez` #99's change to the Blocky configs and Compose file.
- Forbidden: merging OVH's first-start secrets or database with UpCloud's; deleting anything on UpCloud in this entry.

**Touches:** `homelab/infrastructure/terraform/casper/`, `homelab/apps/casper/`, `homelab/apps/tom/pangolin.yaml`, `homelab/apps/tom/blocky-config.yaml`, `docs/homelab/`
**After:** Order casper's OVH server from OpenTofu, booted from casper's cloud-config behind a host firewall

## Delete UpCloud and every trace of it

The UpCloud server goes as soon as the switch's checks pass (owner, 2026-12-09), and with it the provider, its firewall rules, backups, token and every mention.

**Do:**
- [ ] One pull request: remove `upcloud_server`, `upcloud_firewall_rules`, the provider and its `prevent_destroy`, `UPCLOUD_TOKEN` from `op.env`, and the UpCloud outputs; the apply deletes the server.
- [ ] Owner: delete the server's on-demand backups in UpCloud's Control Panel, the `UpCloud - IaC` item in 1Password, and the API user or token; close the account if nothing else uses it.
- [ ] Rewrite the docs for OVH: `casper.md` (why OVH in Madrid as a dated decision, server and data, backups, firewall, host), `restore-casper.md` from OVH's own backup docs (restore and, if offered, recovery into a new VPS), `create-casper.md`, `change-casper.md`, `architecture.md`, the dictionary, `docs/general/reference/ci.md` and the root `CLAUDE.md` layout row; reword the backlog question "Are casper's backups enough?" for OVH.

**Acceptance:**
- Claude-run: the gate; `git grep -n -i upcloud` returns nothing outside git history; the plan comment destroys only UpCloud resources.
- Human-run: UpCloud's Control Panel shows no server, storage or backup; the workflow's plan on `main` reports no changes; `curl -sSI https://pangolin.dloez.dev/` still answers.
- Reuse: none
- Neighbors: [create casper](../../homelab/how-to/create-casper.md)'s structure for the rewritten how-tos.
- Forbidden: running this before the switch's human checks pass; leaving an UpCloud backup billed.

**Touches:** `homelab/infrastructure/terraform/casper/`, `docs/`, `CLAUDE.md`
**After:** Switch casper to the OVH server

## Decide casper's rate limits and request size caps

**Needs the author:** Pangolin 1.27.2 cannot declare either per resource ([tom and casper → Rate limits and request size caps](../../homelab/explanation/tom-casper-tunnel.md#rate-limits-and-request-size-caps)), and on OVH's Local Zone nothing in front of `casper` sheds a flood. Choose where they go (limits in each API on `tom`, a Traefik middleware on `casper`'s `websecure` entry point through `traefik.additional_middlewares`, or both) and the numbers: requests per second and burst per client address (Traefik `rateLimit`), concurrent requests (`inFlightReq`), and the request body cap. Mind what shares or bypasses a limit: the cache's fills reach Traefik from the stack's own address (exempt them, [casper → Cache](../../homelab/explanation/casper.md#cache)); Showdown and the bot hold long WebSockets; several players may share one public address at home or behind an ISP's NAT. Recommended: a global per-address `rateLimit` and `inFlightReq` on `casper`, with numbers taken from the load check's request rates in `enbraile`'s hosting doc times a safety margin.

**Touches:** `docs/work-in-progress/casper-ovh/`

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
**After:** Decide casper's rate limits and request size caps; Switch casper to the OVH server
