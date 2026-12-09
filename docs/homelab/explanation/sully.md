# sully

Why Backblaze B2 is the homelab's third location, `sully`, and why it is shaped the way it is. `sully` is the owner's B2 account seen as a place, like `tom` (the cluster) and `casper` (the VPS): it holds buckets other locations use. Its infrastructure is the OpenTofu root `infrastructure/terraform/sully/`, applied by GitHub Actions. To build it, see [create sully](../how-to/create-sully.md).

## Why a location of its own

Every B2 bucket after OpenTofu's state bucket is created by IaC (owner, 2026-12-07). The first one holds backups of `tom`'s Longhorn volumes, so it could have lived in a `tom` root. It was made a location instead (owner, 2026-12-07) for two reasons:

- **Credentials split by who reads them.** Creating buckets needs a B2 key for all buckets with `writeBuckets`, which can also delete any bucket in the account, `tom`'s backups and the state bucket included. The cluster's `ClusterSecretStore/1password` reads the whole `Homelab - Tom` vault and sets no namespace conditions, so any `ExternalSecret` in any namespace can read any item there. A key that can delete the backups must not sit where the cluster it protects can read it, and `casper` reads only its own vault, so the key gets a vault of its own: `Homelab - Sully`.
- **One owner for B2.** Later buckets, for `casper` or anything else, land in the same root instead of each location growing a B2 provider.

## Layout

| Path | Holds | Deployed by |
|------|-------|-------------|
| `infrastructure/terraform/sully/` | OpenTofu root: the B2 buckets and the keys their consumers use. | GitHub Actions (`sully.yaml`), applied on merge |

## Credentials and vaults

| Vault | Read by | Holds |
|-------|---------|-------|
| `Homelab - Sully` | the owner's `op run`, and the `GitHub - sully` service account in CI | `Backblaze - Sully IaC` (all buckets, read and write: the provider's key), `Backblaze - Tofu Sully State` (a key restricted to the state bucket and the prefix `sully/`, with the bucket and region), `Tofu - Sully State` (state passphrase) |
| `Homelab - Tom` | the cluster, through External Secrets | the bucket-restricted key each consumer on `tom` uses, such as Longhorn's |
| `Homelab - Casper` | the owner, who places the key on the monitoring server over SSH | `Backblaze - Monitoring`, the monitoring server's list-only key ([Monitoring](#monitoring)) |

- **Consumers' keys are created by `sully`, and their secret is copied once by hand** (owner, 2026-12-07). Each is a `b2_application_key` restricted to its bucket with only the capabilities its consumer needs (the monitoring server's list-only key is the one exception, unrestricted by bucket: [Monitoring](#monitoring)), so the limits are in code and reviewed in pull requests. After the apply the owner copies the secret from `sully`'s sensitive outputs into the consumer's vault, again at each rotation. The secret also sits in `sully`'s state, which is encrypted before upload. `sully` never writes to another vault: that would need its CI service account to have write access to `Homelab - Tom`, which could then read or change every cluster secret.
- **Rotating a consumer's key** means replacing it: B2 keys cannot be edited, so `otofu apply -replace=b2_application_key.<name>` (or a pull request that changes one of its forcing attributes) creates a new key and deletes the old one, and the consumer fails until the new secret is copied into its vault.
- **The provider's key needs `writeKeys` and `deleteKeys`** besides the bucket capabilities, or applies that create or replace consumers' keys fail; a plan cannot tell.
- **`sully` has its own state key**, separate from `casper`'s `Backblaze - Tofu Casper State`: both reach the same state bucket, but each only under its own prefix (see [State](#state)). Each location can be revoked alone, and neither can read or overwrite the other's state.
- `op.env` holds only `op://` references, as in [casper](casper.md#credentials-and-the-two-vaults); the vault name appears only there.

## Monitoring

The monitoring server's `sully-exporter` lists every bucket hourly and pushes each bucket's size and file count, and the upload time of each volume's newest Longhorn backup, to its VictoriaMetrics, drawn in the Storage dashboard's `sully` row, plus an estimate of a month's storage bill from the summed sizes, drawn in the Costs dashboard ([casper → The monitoring server](casper.md#the-monitoring-server)).

- **Its key, `dloez-casper-monitoring-b2`, is the one consumer key not restricted to a bucket** (2026-12-09). It has only `listBuckets` and `listFiles`, so it can list every bucket and every file's name, size and upload time, but cannot read, write, hide or delete a file, change a bucket, or create a key. Every bucket is covered, OpenTofu's state bucket included, so a bucket added later shows up without replacing the key and the totals match what B2 bills, unfinished large uploads aside; a file's name is the most it reveals, and the state bucket's names are already in git.
- **The secret goes into `Homelab - Casper`**, not `Homelab - Tom`: the owner copies the two sensitive outputs `casper_monitoring_application_key_id` and `casper_monitoring_application_key` into the item `Backblaze - Monitoring` (`b2-key-id`, `b2-application-key`), and from there onto the server ([create casper → Watch sully's buckets](../how-to/create-casper.md#watch-sullys-buckets)). `sully` still writes to no vault.
- **Sizes come from listing every file version** (`b2_list_file_versions`), since B2 has no call that returns a bucket's size. Hidden versions count, as B2 bills them; in `dloez-tom-backups` the lifecycle rule deletes them a day later. The parts of an unfinished large upload are not listed and are not counted. Listing calls are Class C transactions, which are free ([Cost](#cost)), and each returns up to 10,000 versions.
- **The newest backup's time is the upload time of its backup file** (`backupstore/volumes/<xx>/<yy>/<volume>/backups/backup_<name>.cfg`), which Longhorn writes once a backup's blocks are in, so it checks what landed in the bucket rather than what Longhorn reports.

## State

`sully`'s state lives in the hand-made state bucket under `sully/terraform.tfstate`, beside `casper/terraform.tfstate`, with its own passphrase and a key restricted to the `sully/` prefix; `workspace_key_prefix = "sully"` keeps the workspace listing `tofu init` does inside that prefix. The backend, encryption and lack of locking are the same as [casper's](casper.md#state), and so is the one-key-per-location rule. The state bucket stays the one bucket made by hand: `sully` cannot create the bucket its own state lives in.

## Buckets

| Bucket | For | Settings |
|--------|-----|----------|
| `dloez-tom-backups` | Longhorn backups of `tom`'s volumes | private, SSE-B2, keep only the last version |

- **Keep only the last version** (`days_from_hiding_to_deleting = 1`). B2 keeps every version of a file by default, so a delete through the S3 API may only hide a file. With this rule a hidden or replaced version is deleted a day later, so Longhorn's own retention really frees space. Unfinished large uploads are cancelled after a day.
- **`prevent_destroy`** on every bucket but scratch ones: removing one from the code fails the plan instead of deleting backups.
- **Scratch buckets meant to be deleted carry no `prevent_destroy`.** A bucket must be emptied, hidden versions included, before it is removed from the code: `b2_bucket` has no force-destroy option (provider 0.15.0 calls `b2_delete_bucket` and nothing else), and B2 refuses to delete a bucket that holds any version of any file (`cannot_delete_non_empty_bucket`), so the apply would fail. The staging copy of the pkmn site's files, `dloez-tom-pkmn-staging`, was the first such bucket; it went with the `enbraile` staging apps after the cutover (2026-12-08).
- **`dloez-tom-pkmn-site`, the `enbraile` pkmn site's key for its hand-made B2 bucket `pkmn-site-enbraile`, is no longer in this root.** `sully` never managed that bucket: it only read it (`data "b2_bucket"`) to restrict the key to it. The site's files moved to its own store on `tom` on 2026-12-09 (`pkmn-files`, [architecture → The pkmn app](architecture.md#the-pkmn-app)), so the key and the data source went together, before the owner deletes the bucket by hand: a data source naming a deleted bucket would fail every plan. The bucket broke the [naming convention](../../general/reference/conventions.md#resource-names) and is not renamed; it goes.
- **Known gap:** the consumer's key needs delete rights for its retention, so a compromised cluster could delete its own backups. B2 Object Lock would stop that but conflicts with Longhorn's retention; accepted for now (2026-12-07).

## Cost

B2 charges for storage ($6.95 per TB a month after the first 10 GB) and for downloads beyond three times what is stored ($0.01 per GB). Class A, B and C requests are free (Backblaze's pricing page, read 2026-12-07), so requests to a private bucket cost nothing whoever sends them, and only a key holder can upload or download. That is why bucket names are committed even though the repo is public. Data caps on storage and downloads (B2 → Caps & Alerts, an account setting the provider does not manage) guard against a runaway backup job or a leaked key.

---

Up: [Homelab index](../index.md)
