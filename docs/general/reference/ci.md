# CI

Three GitHub Actions workflows live in [`.github/workflows/`](../../../.github/workflows). This page is a lookup for what each does and the gotchas that bite — the exact triggers, job names, action versions, and step details are readable in the YAML itself, so they are not restated here.

## `flux-image-update-pr.yaml` — Flux auto image update

Turns Flux image-automation pushes into reviewable PRs, and cleans up after merge. On every push to an `image-automation-<cluster>-<app>` branch it opens a titled PR into `main` (e.g. `(TOM) Upgrade Pihole`) assigned to `dloez`, unless one is already open; when such a PR merges it deletes the head branch.

### Gotchas

- **Uses the built-in `GITHUB_TOKEN`, so nothing expires.** It needs the repo setting *Allow GitHub Actions to create and approve pull requests* (Settings → Actions → General). A PR opened with `GITHUB_TOKEN` does not trigger other workflows, so `format.yaml` does not run on these PRs; that is fine because Flux only rewrites a tag in place. This replaced a PAT (`FLUX_GITHUB_TOKEN`) whose expiry silently stalled pihole PRs from May to Dec 2026.
- **No GitHub environment.** Opening a PR is not a deploy; the deploy is Flux reconciling `main` after the PR merges, so the merge is the approval. The job used to run in a `Tom` environment only to read the old PAT; that environment is gone.
- **Not Flux's credential.** Flux itself pulls and pushes over an SSH deploy key (the `flux-system` secret) and cannot open PRs; this workflow is what turns its pushed branch into a PR.
- **Triggers on `push`, not `create`.** Flux keeps pushing onto an existing push branch, so a `create`-only trigger never retries after one failed run; `push` retries on the next bump.
- **Flux never rebases the push branch onto `main`.** If `main` changes the same line meanwhile (e.g. a manual tag bump), the PR conflicts; delete the branch and Flux recreates it from `main` on its next run.

## `format.yaml` — Format files

Enforces the YAML conventions on PRs (see [conventions.md](conventions.md)): a marker job inserts missing `---` markers via `scripts/add-yaml-markers.sh`, then a prettier job reformats. Both push their fixes back to the PR head branch as `github-actions[bot]`.

### Gotchas

- **Ordering:** prettier runs only when the marker job pushed nothing. If markers were added, the marker commit re-triggers the workflow; prettier runs on that next pass. So a PR needing both fixes takes two workflow runs to settle.
- Expect bot commits on your PR — pull before pushing more.

## `test-install.yaml` — Test terminal install

Validates the terminal bootstrap: `shellcheck` lint, an `ubuntu:24.04` container test (`sh terminal/test.sh`), and a macOS run of `install.sh` + `verify.sh`. See [layout and testing](../../terminal/reference/layout-and-testing.md) for the per-job breakdown.

### Gotchas

- **macOS is gated off `push`** — it runs only on schedule and manual dispatch, because macOS can't run the container test and the runners are slow/scarce.

See also: [conventions.md](conventions.md), [docs index](../../index.md).
