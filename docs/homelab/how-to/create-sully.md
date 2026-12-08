# Create sully

Set up `sully`, the homelab's Backblaze B2 location, from an account that holds only OpenTofu's hand-made state bucket to a GitHub-applied root that owns every other bucket. For why it is built this way, see [sully](../explanation/sully.md).

Local `tofu` commands run from `homelab/infrastructure/terraform/sully/`, wrapped in `op run --env-file=op.env`, which resolves every credential from the `Homelab - Sully` vault. Define the wrapper once per shell:

```sh
cd homelab/infrastructure/terraform/sully
otofu() { op run --env-file=op.env -- tofu "$@"; }
otofu_init() { op run --env-file=op.env -- ./tofu-init.sh; }
```

## Prerequisites

- OpenTofu 1.10 or newer and the 1Password CLI, signed in to an account that can manage vaults.
- The Backblaze B2 account with OpenTofu's state bucket `dloez-homelab-tofu-state`, created in [create casper](create-casper.md) step 5.
- Admin rights on the `dloez/dloez` GitHub repository.
- The change that adds `homelab/infrastructure/terraform/sully/` and `.github/workflows/sully.yaml` open as a pull request, not yet merged.

## Steps

1. **Create the vault.** In 1Password, create the vault `Homelab - Sully`. Every item below goes in it.

2. **Create the provider's key.** OpenTofu's `Backblaze/b2` provider reads it as `B2_APPLICATION_KEY_ID` and `B2_APPLICATION_KEY`. Never use the account's master application key: it cannot be scoped, and rotating it breaks every other client.
    1. Sign in to the Backblaze web console and open **Application Keys** (under Account in the left menu).
    2. Click **Add a New Application Key** and fill in the form:
        - **Name of Key:** `dloez-sully-iac` ([resource names](../../general/reference/conventions.md#resource-names); letters, numbers and hyphens only).
        - **Allow access to Bucket(s):** **All**. A key restricted to one bucket cannot create buckets, so the provider could never make the first one.
        - **Type of Access:** **Read and Write**.
        - **Allow List All Bucket Names:** leave as it is; it matters only for keys restricted to one bucket.
        - **File name prefix:** empty.
        - **Duration (seconds):** empty, so the key does not expire. Rotation is by hand (step 2 again, then delete the old key).
    3. Click **Create New Key**. The page shows `keyID`, `keyName` and `applicationKey` once; leave it open until the item below is saved.
    4. In the key list, check that the new key's capabilities include `listBuckets`, `writeBuckets`, `deleteBuckets`, `readBucketEncryption`, `writeBucketEncryption`, `writeKeys` and `deleteKeys` (the last two let `sully` create its consumers' keys). Without `writeBuckets` the apply in step 9 fails; the plan before it does not notice.
    5. In 1Password, in `Homelab - Sully`, create an **API Credential** item titled `Backblaze - Sully IaC` with two fields: `b2-key-id`, a text field holding the `keyID`, and `b2-application-key`, a password field holding the `applicationKey`. The field names must match `op.env` exactly.
    6. Check the references resolve, then close the Backblaze page:

        ```sh
        op read "op://Homelab - Sully/Backblaze - Sully IaC/b2-key-id"
        op read "op://Homelab - Sully/Backblaze - Sully IaC/b2-application-key" | wc -c
        ```

        The first prints the keyID; the second prints a non-zero length without printing the key.

3. **Create sully's state key.** The state bucket is shared with `casper`, so this key is restricted to `sully`'s part of it: it can read and write `sully/…` and nothing else, and `casper`'s key cannot touch `sully/…`.
    1. In **Application Keys**, click **Add a New Application Key**: **Name of Key** `dloez-sully-tofu-state`; **Allow access to Bucket(s)** the state bucket; **Type of Access** **Read and Write**; **File name prefix** `sully/` (with the slash, so a future `sullyx/` is not covered); **Duration** empty.
    2. Click **Create New Key** and keep the page open.
    3. In `Homelab - Sully`, create an **API Credential** item `Backblaze - Tofu Sully State` with fields `b2-key-id` (text, the `keyID`), `b2-application-key` (password, the `applicationKey`), `b2-bucket` (text, the state bucket's name) and `b2-region` (text, the part between `s3.` and `.backblazeb2.com` in the bucket's S3 endpoint, shown on the Buckets page). Never copy `casper`'s `Backblaze - Tofu Casper State`: its key covers `casper/` only.

4. **Create the state passphrase.** Save a generated password of at least 32 characters as a Password item `Tofu - Sully State`, field `password`. Losing it makes the state unreadable.

5. **Set data caps.** In Backblaze, Caps & Alerts: set daily caps on storage and on downloads well above what the backups need, with an email alert before each is reached. Class A, B and C transactions are free and need no cap.

6. **Create the CI service account.** In 1Password, Developer → Service Accounts, create `GitHub - sully` with **read-only** access to `Homelab - Sully` and nothing else. Copy its token; it is shown once.

7. **Give GitHub the token and the gate.** In the repository's Settings:
    - Secrets and variables → Actions: add the repository secret `SULLY_OP_SERVICE_ACCOUNT_TOKEN` with the token from step 6.
    - Environments: create `sully` and limit deployment branches to `main`. No required reviewer: the pull request is the gate.

8. **Check the plan locally.**

    ```sh
    otofu_init
    otofu plan
    ```

    It must show 1 to add: `b2_bucket.tom_backups`, private, with SSE-B2 and one lifecycle rule. An authorization error here means the state key, its fields or its prefix from step 3 are wrong; a decryption error means the passphrase from step 4 is. A plan does not create anything, so it cannot catch a provider key without `writeBuckets` or a bucket name already taken in B2 (names are global); both fail only at apply. If the name is taken, change `bucket_name` in `main.tf` and the bucket name in [sully → Buckets](../explanation/sully.md#buckets), the dictionary and the backlog's backup task.

9. **Merge the change that adds sully.** The pull request's `Sully OpenTofu` plan fails until steps 1 to 7 are done; re-run it then. It must match step 8. After merging, the workflow on `main` plans again and applies.

## Verification

- In Backblaze, Buckets lists `dloez-tom-backups` as **Private**, with default encryption on and a lifecycle rule for all files that deletes hidden versions after 1 day.
- The state bucket holds `sully/terraform.tfstate` beside `casper/terraform.tfstate`.
- Nothing drifted: the workflow's plan job reports no changes, and so does `otofu plan`.

---

Up: [Homelab index](../index.md)
