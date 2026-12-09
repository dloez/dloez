# homelab/

**MANDATORY** rules when working in `homelab/`.

## Shared rules (deferred up)

- YAML markers + prettier — see root CLAUDE.md → "YAML & Formatting".
- Secrets — see root CLAUDE.md → "Secrets".
- Commits & PRs — see root CLAUDE.md → "Commit & PR Conventions".
- Checks & verification — see root CLAUDE.md → "Checks & Verification".

## Homelab-specific rules

- `apps/casper/` is not Flux's: it is the Pangolin stack `casper-sync` deploys to `casper`'s Pangolin server from `main`. It must never hold a secret (the repo is public); secrets are generated on the server. Infrastructure for `casper` changes only through `infrastructure/terraform/casper/` and the `Casper OpenTofu` workflow, and SSH to it is opened only from the owner's machine, never in CI. `casper-sync` deploys `apps/casper/` only from a pull request GitHub squash-merged, merged by an account in `infrastructure/terraform/casper/files/allowed-mergers`, so never push or merge-commit changes to it. The same holds for `apps/casper-monitoring/`, the monitoring server's stack: no secrets (its ingest tokens are generated on the server), squash-merge only.
- Every Backblaze B2 bucket except OpenTofu's state bucket is created in `infrastructure/terraform/sully/`, never by hand or by another root. Keys that can manage buckets live only in `Homelab - Sully`; every consumer gets a `b2_application_key` declared in `sully`, whose secret the owner copies once from `sully`'s sensitive outputs into the consumer's vault (`Homelab - Tom` for `tom`, `Homelab - Casper` for `casper`). A consumer's key is restricted to its bucket; the one exception is `casper`'s monitoring key (`dloez-casper-monitoring-b2`), which may list every bucket but has only `listBuckets` and `listFiles`, never a read, write or delete capability. `sully` never writes to another vault.
- New apps go under `apps/tom/` and must be wired in via `apps/tom/kustomization.yaml` — an unlisted manifest is never applied.
- Respect the reconcile ordering **crds → controllers → configs → apps**. A resource that needs a CRD, controller, or config CR must land in a later stage than what it depends on; add `dependsOn` if you introduce a new stage.
- Cluster secrets come from 1Password via the External Secrets Operator — add an `ExternalSecret`, never a literal `Secret` in git.
- **Talos versions: upgrade to a proven release, never the newest**, unless the user explicitly asks for it. Pick a yama6a build that is not the latest release, has been published for at least two weeks, and has no open boot or upgrade issues; never skip a Talos minor. Follow [upgrade Talos](../docs/homelab/how-to/upgrade-talos.md): etcd snapshot first, `worker1` before `controlplane1`, digest-only image refs, and record the exact build afterwards. Why: [Talos upgrades](../docs/homelab/explanation/talos-upgrades.md).
- There is **no test suite**. Verify against the live cluster:

  ```sh
  flux get kustomizations
  flux reconcile kustomization <name> --with-source
  ```

## Documentation → see docs/homelab/

- [Overview](../docs/homelab/index.md)
- [Architecture](../docs/homelab/explanation/architecture.md)
- [Talos upgrades](../docs/homelab/explanation/talos-upgrades.md)
- [Bootstrap the cluster](../docs/homelab/how-to/bootstrap-cluster.md)
- [Upgrade Talos](../docs/homelab/how-to/upgrade-talos.md)
- [Change a node's Talos config](../docs/homelab/how-to/change-talos-config.md)
- [Recover a failed Talos upgrade](../docs/homelab/how-to/recover-failed-talos-upgrade.md)
- [casper](../docs/homelab/explanation/casper.md)
- [Create casper](../docs/homelab/how-to/create-casper.md)
- [Change casper](../docs/homelab/how-to/change-casper.md)
- [Restore casper](../docs/homelab/how-to/restore-casper.md)
- [tom and casper](../docs/homelab/explanation/tom-casper-tunnel.md)
- [Connect tom to casper](../docs/homelab/how-to/connect-tom-to-casper.md)
- [Expose a service through casper](../docs/homelab/how-to/expose-service-through-casper.md)
- [sully](../docs/homelab/explanation/sully.md)
- [Create sully](../docs/homelab/how-to/create-sully.md)
- [Test a restore](../docs/homelab/how-to/test-tom-restore.md)
- [Dictionary](../docs/homelab/reference/dictionary.md)
