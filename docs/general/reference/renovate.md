# Renovate

Renovate watches every version pinned in this repository and opens a draft pull request when a newer one is out. It runs as Mend's hosted GitHub App (free plan), installed on this repository only; its configuration is [`renovate.json`](../../../renovate.json), where each rule's `description` says why it exists. It never merges (owner, 2026-12-10): merging deploys to `tom` or applies OpenTofu, and `casper-sync` deploys only what the owner squash-merged.

## What it watches

| What | Where |
|------|-------|
| Helm charts | `HelmRelease`s in `homelab/apps/tom/` and `homelab/infrastructure/platform/` |
| Flux | `homelab/clusters/tom/flux-system/gotk-components.yaml`, regenerated with the `flux` CLI |
| Container images | `homelab/apps/tom/`, both Compose stacks, and the commands in `docs/homelab/how-to/` |
| Gateway API CRDs, Traefik plugins | Regex managers on their files |
| OpenTofu providers | `versions.tf` and `.terraform.lock.hcl` of `casper` and `sully` |
| GitHub Actions, runner images, Node.js, OpenTofu, the 1Password CLI | `.github/workflows/` |
| npm packages | The world-map Perses plugin |
| starship, fzf, Neovim, the zsh plugins | `terminal/install.sh` |

## What it does not update

| What | Why |
|------|-----|
| `ghcr.io/dloez/*` images | Flux deploys `enbraile`'s builds ([architecture → Image automation](../../homelab/explanation/architecture.md#image-automation)). |
| Talos and Kubernetes | Talos moves to a proven release, never the newest ([Talos upgrades](../../homelab/explanation/talos-upgrades.md)). |
| CUE, and major updates of the plugin's npm packages | Listed on the dashboard; a pull request opens only when its box is ticked. CUE also needs `CUE_SHA256` changed by hand on that branch. |
| The plugin's `peerDependencies` other than `@perses-dev/*`, and React's major version | They are shared with Perses at run time and must stay at what it ships. |
| A rebuilt image under the same tag | It would restart a stack for no new version. |
| Versions named in prose, and the `ubuntu` image in `terminal/test.sh` | Nothing matches them; update prose in the pull request that makes it stale. |

## When

- Pull requests open on Mondays before 09:00, Madrid time, at most 10 at once. Ticking a box on the **Dependency Dashboard** issue opens one at any time.
- A release must be 7 days old. Images whose registry gives no release date (Docker official images, Pangolin, VictoriaMetrics, Perses and everything on `ghcr.io` among them) and the zsh plugins skip the wait, since they would otherwise never update: look at the release's age before merging those.
- Security fixes skip the schedule and the wait, but only for what GitHub reports through Dependabot alerts, which must be on in the repository's settings.

## Gotchas

- **OpenTofu does not plan on its pull requests.** A branch of this repository gets the 1Password token, so a new action or provider version would run with it before anyone read the change. `casper.yaml` and `sully.yaml` skip `plan` when Renovate opened the pull request. Read the change, then run `Casper OpenTofu` or `Sully OpenTofu` from the Actions tab on the Renovate branch: it plans into the job log and cannot apply, since `apply` runs only on `main`. This guards against a bad release, not against the app itself, which can write branches and workflows.
- **`format.yaml` skips its pull requests** for the same reason, as its jobs can write to the repository; Renovate only rewrites a version in place, so there is nothing to format. The `Perses plugins` workflow still runs on them, because its check is the point: `build` has no write access, and `commit`, which has, runs only GitHub's own actions.
- **The Pangolin stack's pull request is a notice, not an upgrade.** Its versions must match the installer of the Pangolin release; follow [change casper → Upgrade](../../homelab/how-to/change-casper.md#upgrade-pangolin-gerbil-traefik-crowdsec-or-the-cache).
- **Anything under `apps/casper/` or `apps/casper-monitoring/` must be squash-merged**, or `casper-sync` rejects it.
- **Blocky gets two pull requests**, `tom`'s and `casper`'s. Merge `tom`'s first and check it, so one resolver always runs a known good version.
- **Merging Flux's pull request upgrades the cluster's Flux controllers and CRDs.** Read the release notes first, and check `flux get kustomizations` after.
- **Longhorn gets one pull request per minor.** Merge them in order, each after the last one is healthy.
- **Commits by `github-actions[bot]` do not count as edits**, so Renovate keeps updating a branch the `Perses plugins` workflow pushed an archive to. It stops updating a branch anyone else pushed to.
- **A pinned action needs its version comment** (`@<sha> # v7.0.1`); without it Renovate cannot tell which release the SHA is and ignores it.
- **`tag` and `digest` as separate keys** in a `HelmRelease`'s values need a regex manager, as `apps/tom/pangolin.yaml` has: the `flux` manager changes only the tag, and the old digest would keep running.

See also: [set up or change Renovate](../how-to/change-renovate.md), [ci.md](ci.md), [conventions.md](conventions.md), [docs index](../../index.md).
