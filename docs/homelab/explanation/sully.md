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

- **Consumers' keys are created by `sully`, and their secret is copied once by hand** (owner, 2026-12-07). Each is a `b2_application_key` restricted to its bucket with only the capabilities its consumer needs, so the limits are in code and reviewed in pull requests. After the apply the owner copies the secret from `sully`'s sensitive outputs into the consumer's vault, again at each rotation. The secret also sits in `sully`'s state, which is encrypted before upload. `sully` never writes to another vault: that would need its CI service account to have write access to `Homelab - Tom`, which could then read or change every cluster secret.
- **Rotating a consumer's key** means replacing it: B2 keys cannot be edited, so `otofu apply -replace=b2_application_key.<name>` (or a pull request that changes one of its forcing attributes) creates a new key and deletes the old one, and the consumer fails until the new secret is copied into its vault.
- **The provider's key needs `writeKeys` and `deleteKeys`** besides the bucket capabilities, or applies that create or replace consumers' keys fail; a plan cannot tell.
- **`sully` has its own state key**, separate from `casper`'s `Backblaze - Tofu Casper State`: both reach the same state bucket, but each only under its own prefix (see [State](#state)). Each location can be revoked alone, and neither can read or overwrite the other's state.
- `op.env` holds only `op://` references, as in [casper](casper.md#credentials-and-the-two-vaults); the vault name appears only there.

## State

`sully`'s state lives in the hand-made state bucket under `sully/terraform.tfstate`, beside `casper/terraform.tfstate`, with its own passphrase and a key restricted to the `sully/` prefix; `workspace_key_prefix = "sully"` keeps the workspace listing `tofu init` does inside that prefix. The backend, encryption and lack of locking are the same as [casper's](casper.md#state), and so is the one-key-per-location rule. The state bucket stays the one bucket made by hand: `sully` cannot create the bucket its own state lives in.

## Buckets

| Bucket | For | Settings |
|--------|-----|----------|
| `dloez-tom-backups` | Longhorn backups of `tom`'s volumes | private, SSE-B2, keep only the last version |
| `dloez-tom-pkmn-staging` | the `enbraile` pkmn site's files at staging (`pkmn-staging` on `tom`), a scratch copy of its production bucket; delete after the pkmn cutover | private, SSE-B2, keep only the last version, CORS for `https://staging.pkmn.enbraile.vip` alone, no `prevent_destroy` |

- **Keep only the last version** (`days_from_hiding_to_deleting = 1`). B2 keeps every version of a file by default, so a delete through the S3 API may only hide a file. With this rule a hidden or replaced version is deleted a day later, so Longhorn's own retention really frees space. Unfinished large uploads are cancelled after a day.
- **`prevent_destroy`** on every bucket but scratch ones: removing one from the code fails the plan instead of deleting backups.
- **CORS only where a browser needs it.** Browsers upload to and download from `dloez-tom-pkmn-staging` with presigned URLs, so its rule allows `s3_head`, `s3_put` and `s3_get`, any header, the `ETag` exposed (written `etag`, the lowercase form B2 stores, so plans show no drift; header names are case-insensitive), for the staging frontend's origin and nothing else. It is a copy of the rule the `enbraile` repo gives its production bucket.
- **Scratch buckets meant to be deleted, such as `dloez-tom-pkmn-staging`, carry no `prevent_destroy`.** A bucket must be emptied before it is removed from the code: B2 refuses to delete a bucket that holds files, so the apply would fail.
- **`dloez-tom-pkmn-staging`'s key holds only what the pkmn API's S3 calls need** (Backblaze's [S3-compatible app keys](https://www.backblaze.com/docs/cloud-storage-s3-compatible-app-keys)): `listFiles` for listing objects and open multipart uploads, `readFiles` for reads, heads and presigned downloads, `writeFiles` for puts, multipart uploads (presigned parts included), aborts and deletes by name, which B2 turns into hidden versions that the lifecycle rule removes, and `listAllBucketNames`, which Backblaze requires of a bucket-restricted key for S3 SDKs. No `deleteFiles`, which only deletes a specific version, and no `listBuckets`.
- **`dloez-tom-pkmn-site` is production's key for the `enbraile` pkmn site's bucket, `pkmn-site-enbraile`, which `sully` does not manage.** The bucket predates this root and was made by hand from the `enbraile` repo, so the root only reads it (`data "b2_bucket"`) to restrict the key to it, and never imports, changes or deletes it. The key has the staging key's four capabilities; a delete by name through the staging key was checked on 2026-12-08 to hide the file (its presigned link then answered 404) without `deleteFiles`. Whether `pkmn-site-enbraile` later removes hidden versions depends on its own hand-made lifecycle setting, not on this root. The owner copies the key from the sensitive outputs `tom_pkmn_site_application_key_id` and `tom_pkmn_site_application_key` into the `Enbraile - Pkmn API` item in `Homelab - Tom`, read by the `pkmn` app on `tom`. The bucket's name breaks the [naming convention](../../general/reference/conventions.md#resource-names); what to do about it is a [backlog task](../../work-in-progress/backlog.md#bring-pkmn-site-enbraile-under-sully-or-replace-it) for after the cutover.
- **Known gap:** the consumer's key needs delete rights for its retention, so a compromised cluster could delete its own backups. B2 Object Lock would stop that but conflicts with Longhorn's retention; accepted for now (2026-12-07).

## Cost

B2 charges for storage ($6.95 per TB a month after the first 10 GB) and for downloads beyond three times what is stored ($0.01 per GB). Class A, B and C requests are free (Backblaze's pricing page, read 2026-12-07), so requests to a private bucket cost nothing whoever sends them, and only a key holder can upload or download. That is why bucket names are committed even though the repo is public. Data caps on storage and downloads (B2 → Caps & Alerts, an account setting the provider does not manage) guard against a runaway backup job or a leaked key.

---

Up: [Homelab index](../index.md)
