# CI

Six GitHub Actions workflows live in [`.github/workflows/`](../../../.github/workflows). This page is a lookup for what each does and the gotchas that bite — the exact triggers, job names, action versions, and step details are readable in the YAML itself, so they are not restated here. Version bumps in them come from [Renovate](renovate.md), which is a GitHub App, not a workflow.

## `format.yaml` — Format files

Enforces the YAML conventions on PRs (see [conventions.md](conventions.md)): a marker job inserts missing `---` markers via `scripts/add-yaml-markers.sh`, then a prettier job reformats. Both push their fixes back to the PR head branch as `github-actions[bot]`.

### Gotchas

- **Ordering:** prettier runs only when the marker job pushed nothing. If markers were added, the marker commit re-triggers the workflow; prettier runs on that next pass. So a PR needing both fixes takes two workflow runs to settle.
- Expect bot commits on your PR — pull before pushing more.
- Skipped on Renovate's pull requests ([Renovate → Gotchas](renovate.md#gotchas)).

## `casper.yaml` — Casper OpenTofu

Plans and applies the OpenTofu root `homelab/infrastructure/terraform/casper/` (see [casper](../../homelab/explanation/casper.md)). Runs on pull requests and pushes to `main` that touch the root or the workflow, and on manual dispatch. `check` runs `tofu fmt -check` and `validate` with no credentials; `plan` initialises the B2 backend and plans; `apply` re-plans and applies, on `main` only. Changes to `homelab/apps/casper/` and `homelab/apps/casper-monitoring/` do not run it: each server pulls its own stack.

### Gotchas

- **One environment, for the job that deploys.** An environment is only for a job that actually deploys (owner, 2026-12-07), so `plan` runs in none and `apply` runs in `casper`, which is limited to `main`. It has no required reviewer (owner, 2026-12-07): the review of the pull request, with its plan comment, is the gate, so merging is approving and `apply` starts right after the merge. Both read one repository secret, `CASPER_OP_SERVICE_ACCOUNT_TOKEN`, passed to the 1Password CLI as `OP_SERVICE_ACCOUNT_TOKEN`, for a 1Password service account that can only read the `Homelab - Casper` vault; every other value comes from `op.env` through `op run`, as it does locally.
- **Public repository.** Never `pull_request_target`. Fork pull requests get no secrets, so `plan` is skipped for them by its `if:` rather than failing. It is skipped for Renovate's pull requests too, which would otherwise run unread versions with the token; plan those with a manual dispatch on their branch ([Renovate → Gotchas](renovate.md#gotchas)). The plan is also posted as one comment on its pull request, rewritten on each push (owner, 2026-12-07): it holds nothing the public job log does not, and for that the `plan` job alone gets `pull-requests: write`. No plan file is kept as an artifact. `ssh_allowed_cidrs` is never set in CI, so the owner's IP never reaches a log, and a CI apply closes SSH if it was opened locally. Sensitive variables print as `(sensitive value)`, and `op run` masks every value it resolved.
- **The same-repo PR trust gap.** The token is a repository secret, so a workflow change on a branch of this repository could read it, and the vault it opens holds tokens that can write. Only the owner and the Renovate app can push branches here; forks cannot. The owner chose this over read-only credentials for planning, which would close the gap at the cost of a second vault, three more tokens and a second service account (2026-12-07).
- **One concurrency group, `casper-tofu`, never cancelled.** State locking is off on B2, so no two runs may overlap. GitHub keeps only the newest of the runs queued behind a running one.
- **The apply job re-plans.** No plan file is passed between jobs, so what is applied is a fresh plan of the same commit, which can differ from the one reviewed on the pull request if something changed outside OpenTofu in between, or if `main` moved after the pull request was last planned.
- **Pinned:** actions by commit SHA with the release in a comment, OpenTofu (`TOFU_VERSION`) and the 1Password CLI (`OP_CLI_VERSION`) exactly. `tofu_wrapper: false`, so output is plain.

## `sully.yaml` — Sully OpenTofu

Plans and applies the OpenTofu root `homelab/infrastructure/terraform/sully/` (see [sully](../../homelab/explanation/sully.md)). A copy of `casper.yaml` with every name changed: environment `sully`, repository secret `SULLY_OP_SERVICE_ACCOUNT_TOKEN` for a service account that can only read `Homelab - Sully`, concurrency group `sully-tofu`, and plan comments marked `<!-- sully-plan -->`. Every `casper.yaml` gotcha above applies unchanged; a fix to one workflow belongs in both.

## `blocky-config.yaml` — Blocky config

On pull requests touching either Blocky config, its script or itself, runs `scripts/check-blocky-config.py`, which fails when `tom`'s and `casper`'s Blocky configs differ in `upstreams`, `bootstrapDns`, `customDNS`, `blocking` or `caching` ([architecture → Secondary resolver on casper](../../homelab/explanation/architecture.md#secondary-resolver-on-casper)). No secrets. It does not compare the image.

## `perses-plugins.yaml` — Perses plugins

Builds the monitoring server's own Perses plugins (`homelab/apps/casper-monitoring/perses-plugins/worldmap/`) and keeps their archives in git ([casper → The monitoring server](../../homelab/explanation/casper.md#the-monitoring-server)). On pull requests and pushes to `main` touching the plugin, its archives, the monitoring Compose file or itself, `build` runs the plugin's checks (the root `CLAUDE.md` row), `percli plugin build`, and compares the archive's unpacked contents with `config/perses/plugins/<Name>-<version>.tar.gz`. On a pull request from this repository, `commit` pushes a fresh archive to the head branch as `github-actions[bot]` when the committed one is missing or differs, deleting the plugin's older versions; on `main` or a fork's pull request a stale archive fails `build`.

### Gotchas

- **The write token never meets `npm`.** `build` runs `npm ci` and the build with `contents: read` and no persisted credentials, and hands the archive over as an artifact; only `commit`, which runs no package code, has `contents: write`.
- **Tools are pinned to the stack.** `percli` is copied out of the Perses image the Compose file pins, by digest, and `cue` is a release checked against `CUE_SHA256`; actions are pinned by commit SHA.
- **Contents, not bytes.** The build's tar and gzip carry timestamps, so the archives are compared unpacked; a rebuild of unchanged source commits nothing.
- **The bot's commit runs no workflow** (`GITHUB_TOKEN`), so the pull request's checks stay those of the commit before it, and the push to `main` after the merge is what checks the committed archive. Expect the commit on your branch and pull before pushing more.
- **The Compose mount names the version.** `build` fails when `docker-compose.yml` does not mount the archive it built, so a version bump without the mount cannot merge with a missing file, which Docker would replace with an empty directory.

## `test-install.yaml` — Test terminal install

Validates the terminal bootstrap: `shellcheck` lint, an `ubuntu:24.04` container test (`sh terminal/test.sh`), and a macOS run of `install.sh` + `verify.sh`. See [layout and testing](../../terminal/reference/layout-and-testing.md) for the per-job breakdown.

### Gotchas

- **macOS is gated off `push`** — it runs only on schedule and manual dispatch, because macOS can't run the container test and the runners are slow/scarce.

See also: [conventions.md](conventions.md), [docs index](../../index.md).
