# Set up or change Renovate

What Renovate does and why: [Renovate](../reference/renovate.md).

## Prerequisites

- Docker, for checking `renovate.json`.
- Admin rights on `dloez/dloez`, for installing the app.

## Change the configuration

1. Edit `renovate.json` on a branch.
2. Validate it, from the repository root:

   ```sh
   docker run --rm -v "$PWD/renovate.json:/r/renovate.json:ro" -w /r --entrypoint renovate-config-validator renovate/renovate:45 --strict --no-global
   ```

3. Dry-run it on a copy of the tracked files (`git add` new ones first). It needs no credentials and writes nothing to GitHub. Without a GitHub token it finds the dependencies hosted there but reports `github-token-required` instead of looking up their releases.

   ```sh
   D=$(mktemp -d); git ls-files -z | xargs -0 cp --parents -t "$D"; git -C "$D" init -q; git -C "$D" add -A; chmod -R a+rwX "$D"
   docker run --rm -v "$D:/repo" -w /repo -e LOG_LEVEL=debug renovate/renovate:45 --platform=local --dry-run=lookup
   ```

4. Open a pull request and merge it.

## Install the app

1. Merge `renovate.json` first, so the app skips its onboarding pull request.
2. Install [Renovate](https://github.com/apps/renovate) with **Only select repositories** → `dloez/dloez`.
3. In the repository's settings, keep Issues on (the dashboard is one) and turn on Dependabot **alerts**, not its security or version updates, which would open pull requests of their own.

## Verification

- The validator prints `Config validated successfully`.
- The dry run's `packageFiles with updates` entry lists the dependency you changed, with no unexpected `skipReason`.
- After the app's next run, the **Dependency Dashboard** issue lists every dependency and shows no configuration or lookup warning.
