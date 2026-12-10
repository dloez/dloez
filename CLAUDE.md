# CLAUDE.md

Operating manual for this personal monorepo. Rules live here; rationale lives in [docs/](docs/index.md). Per-area `CLAUDE.md` files defer to this one.

## Documentation-First Rule

Before touching an area, read in this order: [docs/index.md](docs/index.md) → the area index (`docs/<area>/index.md`) → the code. Docs are Diátaxis-structured per area:

- `explanation/` — why/rationale/decisions.
- `how-to/` — numbered, prerequisite-gated task steps with a Verification section.
- `reference/` — austere lookup tables; each area may have a `dictionary.md`.

Docs cover what code cannot show (architecture, decisions, conventions, gotchas). Do not restate code in docs.

## Keep Documentation Updated

After any change, `grep` `docs/` for the area you touched and fix stale docs in the same change. A new **rule** goes in a `CLAUDE.md`; a new **concept** goes in `docs/`. Never let code and docs drift.

## Markdown Line Wrapping

Do NOT hard-wrap prose in `CLAUDE.md` or `docs/`. Write each paragraph, list item, or table row as a single physical line and let it soft-wrap in the editor — never insert manual line breaks to hit a column width. Fenced code blocks keep their own line breaks.

## Memory Policy

Do NOT rely on private or session memory for durable rules. Anything that must persist belongs in checked-in `CLAUDE.md`, `docs/`, or `.claude/skills/`. If you learn a rule mid-task, write it down here or in docs before finishing.

## Repository Layout

| Area | What | Docs |
|------|------|------|
| `homelab/` | Talos + Flux GitOps k8s, one cluster `tom`; plus the Vultr VPS location `casper` (OpenTofu + pulled Compose stacks, `casper`'s and its monitoring server's) and the Backblaze B2 location `sully` (OpenTofu). | [homelab/CLAUDE.md](homelab/CLAUDE.md), [docs/homelab/](docs/homelab/index.md) |
| `terminal/` | Portable zsh/starship dotfiles + `install.sh` bootstrap + CI. | [terminal/CLAUDE.md](terminal/CLAUDE.md), [docs/terminal/](docs/terminal/index.md) |
| `scripts/` | Repo tooling (e.g. `add-yaml-markers.sh`, `check-blocky-config.py`), run by CI. | [docs/general/reference/ci.md](docs/general/reference/ci.md) |

## Commit & PR Conventions

- Commit messages: imperative one-liners — `add X`, `fix Y`, `update Z`.
- NEVER add `Co-Authored-By` or "Generated with Claude" attribution. History stays authored by the human.
- NEVER force-push.
- PRs target `main` and are **draft by default**.
- `main` is protected by a ruleset: no direct pushes, every change lands through a PR (only Flux's deploy key bypasses it).
- Version bumps arrive as draft PRs from Renovate, configured in `renovate.json`; nothing auto-merges. Pin every new dependency where Renovate finds it, or add a manager for it, and pin actions as `@<sha> # <version>`. See [docs/general/reference/renovate.md](docs/general/reference/renovate.md).

## YAML & Formatting

- Every hand-authored `homelab/**/*.yaml` starts with a `---` document marker and is prettier-formatted: 2-space indent, single quotes, no trailing commas.
- CI auto-fixes both on PRs; do not fight it.
- Exempt: `flux-system/`, `talos/`, `terraform/`.
- Details and rationale: [docs/general/reference/conventions.md](docs/general/reference/conventions.md).

## Resource Names

- Resources created at a provider (buckets, API keys, servers, subaccounts, tokens) are named `dloez-<location>-<resource>`, where the location is the one the resource serves (`dloez-tom-backups`, `dloez-sully-iac`). Resources every location shares use `homelab` (`dloez-homelab-tofu-state`). Not for 1Password vaults or items, nor Kubernetes objects. When you find a provider resource that breaks the convention, propose a rename, or a migration when the provider cannot rename. Details: [docs/general/reference/conventions.md](docs/general/reference/conventions.md#resource-names).

## 1Password Names

- Items are `<Service> - <Purpose>`; fields holding Backblaze values are `b2-<what>` (`b2-key-id`, `b2-application-key`, `b2-bucket`, `b2-region`). Renaming one changes every reference (`op.env`, `ExternalSecret` keys, docs) in the same pull request. Details: [docs/general/reference/conventions.md](docs/general/reference/conventions.md#1password-names).

## Secrets

- NEVER commit OpenTofu state, `*.tfvars`, `backend.hcl` or plan files; each root's `.gitignore` covers them. The one exception is a root's `*.auto.tfvars` holding only non-secret, non-personal settings (region, plans), un-ignored by name in that root's `.gitignore`, as `casper.auto.tfvars` is. Values that are personal but not secret (emails, SSH public keys, home IPs) stay out of git too: they live in 1Password and reach OpenTofu as `sensitive` variables.
- NEVER commit Talos `secrets.yaml`, `talosconfig`, or generated node configs (`controlplane*.yaml`, `worker*.yaml`), `**/id_rsa`, or any real secret.
- Cluster secrets are delivered via 1Password + the External Secrets Operator, not checked into git.
- The repo is public. Docs and commit messages must not reveal financial details (amounts held, staked or earned, wallet addresses, account or validator identifiers) or other personal information.

## Checks & Verification

| Purpose | Command |
|---------|---------|
| Terminal install test (clean container) | `sh terminal/test.sh` |
| Terminal assertions | `sh terminal/verify.sh` |
| Shell lint | `shellcheck --severity=warning terminal/install.sh terminal/test.sh terminal/verify.sh terminal/config/claude/statusline.sh` |
| OpenTofu roots (`casper`, `sully`; format + validate; CI also plans) | `tofu fmt -check -recursive homelab/infrastructure/terraform` and, in each root, `tofu init -backend=false && tofu validate` |
| casper shell lint | `shellcheck --severity=warning homelab/infrastructure/terraform/casper/*.sh homelab/infrastructure/terraform/casper/files/*.sh` |
| sully shell lint | `shellcheck --severity=warning homelab/infrastructure/terraform/sully/*.sh` |
| casper stack | `docker compose -f homelab/apps/casper/docker-compose.yml config --quiet` |
| monitoring stack | `docker compose -f homelab/apps/casper-monitoring/docker-compose.yml config --quiet` |
| monitoring alert rules and routing (when `config/vmalert/` or `config/alertmanager/` change) | the pinned `vmalert -dryRun` and `amtool check-config` runs in [change casper → Change the monitoring stack](docs/homelab/how-to/change-casper.md#change-the-monitoring-stack) |
| World-map Perses plugin (in `homelab/apps/casper-monitoring/perses-plugins/worldmap/`; tools in its README) | `npm ci && npm run lint && npm run format:check && npm run type-check && npm test`, then `percli plugin test-schemas && percli plugin build` |
| Blocky configs agree (tom and casper) | `python3 scripts/check-blocky-config.py` |
| Renovate config (when `renovate.json` changes) | the `renovate-config-validator` run in [change Renovate](docs/general/how-to/change-renovate.md#change-the-configuration) |
| Homelab (no test suite) | verify on the live cluster with `flux get kustomizations` |

## Work in Progress

Work in progress lives in `docs/work-in-progress/`: a `backlog.md` plus one dir per idea with its `discovery.md` and `tasks.md`. The `scope`, `next-task`, and `work-queue` skills own that layout — see [docs/work-in-progress/index.md](docs/work-in-progress/index.md).

---

Start at [docs/index.md](docs/index.md).
