# Documentation

Docs for the `dloez/dloez` personal monorepo. Rules and workflow live in the root [CLAUDE.md](../CLAUDE.md); this tree explains the *why* and provides lookup reference. Default branch: `main`.

## Documentation system

Docs follow [Diátaxis](https://diataxis.fr/), split per area into three kinds:

- **explanation/** — rationale, decisions, background.
- **how-to/** — numbered steps with prerequisites and a Verification section.
- **reference/** — austere lookup tables and dictionaries.

Docs cover what code cannot: architecture, decisions, conventions, and gotchas.

## Homelab

Talos + Flux GitOps Kubernetes, one cluster (`tom`), plus one VPS location (`casper`, Vultr in Madrid) and one Backblaze B2 location (`sully`), both managed with OpenTofu.

| Document | Type | Description |
|----------|------|-------------|
| [homelab/index.md](homelab/index.md) | Index | Overview of the homelab area and its docs. |
| [homelab/explanation/architecture.md](homelab/explanation/architecture.md) | Explanation | How Talos, Flux, and the cluster layout fit together, and why. |
| [homelab/explanation/talos-upgrades.md](homelab/explanation/talos-upgrades.md) | Explanation | Why Talos upgrades target proven releases and why a failed CM5 upgrade needs offline recovery. |
| [homelab/how-to/bootstrap-cluster.md](homelab/how-to/bootstrap-cluster.md) | How-to | Stand up the `tom` cluster from bare Talos nodes to a reconciling Flux install. |
| [homelab/how-to/upgrade-talos.md](homelab/how-to/upgrade-talos.md) | How-to | Upgrade both nodes to a newer yama6a Talos build, worker first. |
| [homelab/how-to/change-talos-config.md](homelab/how-to/change-talos-config.md) | How-to | Apply a Talos patch change to the running nodes, with the 1.13 config contract. |
| [homelab/how-to/recover-failed-talos-upgrade.md](homelab/how-to/recover-failed-talos-upgrade.md) | How-to | Restore an unbootable node's previous Talos build offline, keeping config and etcd. |
| [homelab/explanation/casper.md](homelab/explanation/casper.md) | Explanation | Why the `enbraile.vip` APIs reach `tom` through `casper`, a Vultr VPS in Madrid running Pangolin, and how it keeps data, credentials and deploys. |
| [homelab/how-to/create-casper.md](homelab/how-to/create-casper.md) | How-to | Create `casper` from nothing and hand it to GitHub Actions. |
| [homelab/how-to/change-casper.md](homelab/how-to/change-casper.md) | How-to | Change `casper`'s stack, infrastructure or host files, and upgrade Pangolin. |
| [homelab/how-to/restore-casper.md](homelab/how-to/restore-casper.md) | How-to | Restore `casper` from a Vultr backup or a database copy, or rebuild it from a backup or from nothing. |
| [homelab/explanation/tom-casper-tunnel.md](homelab/explanation/tom-casper-tunnel.md) | Explanation | How `tom` connects to Pangolin on `casper`, what is declared where, and the trust boundary. |
| [homelab/how-to/connect-tom-to-casper.md](homelab/how-to/connect-tom-to-casper.md) | How-to | Set up the tunnel from `tom` to `casper` the first time. |
| [homelab/how-to/expose-service-through-casper.md](homelab/how-to/expose-service-through-casper.md) | How-to | Give a `tom` Service a public `enbraile.vip` hostname through `casper`, or remove one. |
| [homelab/explanation/sully.md](homelab/explanation/sully.md) | Explanation | Why Backblaze B2 is a location of its own, `sully`, and how its buckets, credentials and state are kept. |
| [homelab/how-to/create-sully.md](homelab/how-to/create-sully.md) | How-to | Create `sully`'s vault, keys and CI, and apply its buckets. |
| [homelab/how-to/test-tom-restore.md](homelab/how-to/test-tom-restore.md) | How-to | Restore a Longhorn backup of `tom` next to the original, check it, and clean up. |
| [homelab/reference/dictionary.md](homelab/reference/dictionary.md) | Reference | Terms, hostnames, IPs, and paths used across the homelab. |

## Terminal

Portable zsh/starship dotfiles, a one-command bootstrap, and CI.

| Document | Type | Description |
|----------|------|-------------|
| [terminal/index.md](terminal/index.md) | Index | Overview of the terminal area and its docs. |
| [terminal/explanation/async-prompt.md](terminal/explanation/async-prompt.md) | Explanation | Why the prompt renders in two passes (pure-zsh first paint + background git). |
| [terminal/explanation/wsl-host-setup.md](terminal/explanation/wsl-host-setup.md) | Explanation | Why and how bootstrap touches the Windows host under WSL. |
| [terminal/reference/layout-and-testing.md](terminal/reference/layout-and-testing.md) | Reference | Config-to-`$HOME` symlink map and the test/verify commands. |
| [terminal/how-to/bootstrap-machine.md](terminal/how-to/bootstrap-machine.md) | How-to | Bootstrap a fresh Linux/macOS/WSL machine. |

## General

Repo-wide conventions and CI, shared by every area.

| Document | Type | Description |
|----------|------|-------------|
| [general/reference/conventions.md](general/reference/conventions.md) | Reference | Commit/PR style, YAML markers + prettier, and the secrets policy. |
| [general/reference/ci.md](general/reference/ci.md) | Reference | The GitHub workflows and their gotchas. |
| [general/how-to/change-renovate.md](general/how-to/change-renovate.md) | How-to | Install the Renovate app, and check a change to its configuration. |
| [general/reference/renovate.md](general/reference/renovate.md) | Reference | What Renovate updates, what it leaves alone, when, and its gotchas. |

## Work in progress

| Document | Type | Description |
|----------|------|-------------|
| [work-in-progress/index.md](work-in-progress/index.md) | Index | Non-authoritative ideas (discovery + task queue per dir) and the backlog. |
