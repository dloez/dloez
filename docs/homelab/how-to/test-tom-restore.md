# Test a restore of tom's backups

Prove that a Longhorn backup in `sully`'s `dloez-tom-backups` bucket restores into a working volume: restore it next to the original, open the data on it, check it, and delete everything again. The original volume and its app are never touched. Do it after setting backups up, after a Longhorn or Talos upgrade, and every few months; a backup that has never been restored is not known to work. Why backups work this way: [architecture → Backups](../explanation/architecture.md#backups).

Everything here is created by hand with `kubectl`, outside Flux, and deleted at the end. Nothing is committed.

## Prerequisites

- `kubectl` against `tom`, and the cluster healthy (`flux get kustomizations` all Ready).
- `kubectl -n longhorn-system get backuptarget default` shows `AVAILABLE` `true`.

## Steps

1. **Pick the backup.** List the backups and their volumes; a volume's PVC is in its `status.kubernetesStatus`:

    ```sh
    kubectl -n longhorn-system get backups.longhorn.io
    kubectl -n longhorn-system get volumes.longhorn.io -o custom-columns=VOLUME:.metadata.name,PVC:.status.kubernetesStatus.pvcName,NS:.status.kubernetesStatus.namespace
    ```

    To test the newest data instead of last night's, take a backup now (`V` is the Longhorn volume name):

    ```sh
    V=pvc-...
    kubectl apply -f - <<EOF
    apiVersion: longhorn.io/v1beta2
    kind: Snapshot
    metadata: {name: restore-test, namespace: longhorn-system}
    spec: {volume: $V, createSnapshot: true}
    ---
    apiVersion: longhorn.io/v1beta2
    kind: Backup
    metadata: {name: restore-test, namespace: longhorn-system, labels: {backup-volume: $V}}
    spec: {snapshotName: restore-test}
    EOF
    kubectl -n longhorn-system get backups.longhorn.io restore-test -w
    ```

    Wait for `Completed`. Then set `B` to the backup's name and read its URL:

    ```sh
    B=restore-test
    URL=$(kubectl -n longhorn-system get backups.longhorn.io $B -o jsonpath='{.status.url}')
    ```

2. **Create a StorageClass that restores the backup.** Longhorn restores through a class whose `fromBackup` is the URL. Leave `SIZE` at the original PVC's size.

    - For a volume on `longhorn-single-replica`:

        ```sh
        kubectl apply -f - <<EOF
        apiVersion: storage.k8s.io/v1
        kind: StorageClass
        metadata: {name: restore-test}
        provisioner: driver.longhorn.io
        reclaimPolicy: Delete
        parameters: {numberOfReplicas: '1', staleReplicaTimeout: '2880', fsType: ext4, fromBackup: '$URL'}
        EOF
        ```

    - For a volume on `longhorn-encrypted`, the restored volume must be encrypted with the same key, or it will not mount. Add the same parameters `longhorn-encrypted` has:

        ```sh
        kubectl apply -f - <<EOF
        apiVersion: storage.k8s.io/v1
        kind: StorageClass
        metadata: {name: restore-test}
        provisioner: driver.longhorn.io
        reclaimPolicy: Delete
        parameters:
          numberOfReplicas: '1'
          staleReplicaTimeout: '2880'
          fsType: ext4
          fromBackup: '$URL'
          encrypted: 'true'
          csi.storage.k8s.io/provisioner-secret-name: longhorn-crypto
          csi.storage.k8s.io/provisioner-secret-namespace: longhorn-system
          csi.storage.k8s.io/node-publish-secret-name: longhorn-crypto
          csi.storage.k8s.io/node-publish-secret-namespace: longhorn-system
          csi.storage.k8s.io/node-stage-secret-name: longhorn-crypto
          csi.storage.k8s.io/node-stage-secret-namespace: longhorn-system
        EOF
        ```

3. **Restore into a throwaway namespace and check the data.** The pod mounts the restored volume at `/data` and runs the check. For an app on SQLite, `PRAGMA integrity_check` must print `ok`; set `DB` to the database's path inside the volume (for `dj-data`, `dj.db`). SQLite replays a `-wal` file it finds next to the database, which is why a backup taken while the app writes still opens.

    ```sh
    SIZE=1Gi DB=dj.db
    kubectl apply -f - <<EOF
    apiVersion: v1
    kind: Namespace
    metadata: {name: restore-test}
    ---
    apiVersion: v1
    kind: PersistentVolumeClaim
    metadata: {name: restored, namespace: restore-test}
    spec:
      accessModes: [ReadWriteOnce]
      storageClassName: restore-test
      resources: {requests: {storage: $SIZE}}
    ---
    apiVersion: v1
    kind: Pod
    metadata: {name: check, namespace: restore-test}
    spec:
      restartPolicy: Never
      containers:
        - name: c
          image: docker.io/library/alpine:3.21
          command: [sh, -c, 'apk add -q sqlite >/dev/null && ls -la /data && sqlite3 /data/$DB "PRAGMA integrity_check;"']
          volumeMounts: [{name: d, mountPath: /data}]
      volumes: [{name: d, persistentVolumeClaim: {claimName: restored}}]
    EOF
    kubectl -n restore-test get pod check -w
    kubectl -n restore-test logs check
    ```

    Restoring takes a few seconds per hundred MiB. The pod runs as root to install `sqlite`, so the API server prints a Pod Security warning; it is only a warning. For data that is not SQLite, replace the command with whatever opens it.

4. **Delete everything.** Deleting the namespace deletes the restored volume.

    ```sh
    kubectl delete ns restore-test
    kubectl delete storageclass restore-test
    ```

    If step 1 took a backup, delete it and its snapshot too. Deleting a `Backup` deletes it from B2; never delete a `BackupVolume`, which deletes every backup of that volume.

    ```sh
    kubectl -n longhorn-system delete backups.longhorn.io restore-test
    kubectl -n longhorn-system delete snapshots.longhorn.io restore-test --wait=false
    ```

    A snapshot of an attached volume is only marked removed and its `Snapshot` object stays until Longhorn purges it, at the volume's next snapshot or backup; `--wait=false` keeps the command from hanging on it.

## Verification

- Step 3's log ends with `ok` (or your own check passes).
- `kubectl get ns restore-test`, `kubectl get storageclass restore-test` and `kubectl get pv | grep restore-test` find nothing.
- `kubectl -n longhorn-system get volumes.longhorn.io` lists only the volumes that were there before.
- The original app's pods kept running throughout.

## Record

| Date | Backup of | Encrypted | Result |
|------|-----------|-----------|--------|
| 2026-12-07 | `dj-data` (84 MiB) | no | restored in about 20 s, `PRAGMA integrity_check` `ok` |
| 2026-12-07 | a throwaway volume on `longhorn-encrypted` | yes | restored onto an encrypted volume (`/dev/mapper/…`), test file read back |

Also checked on 2026-12-07: `BackupTarget/default` kept its URL after the `longhorn-manager` pods were deleted and recreated, so the chart's empty `defaultBackupStore` does not reset it.

---

Up: [Homelab index](../index.md)
