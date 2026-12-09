import base64
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

AUTH_URL = os.environ.get("B2_AUTH_URL", "https://api.backblazeb2.com/b2api/v4/b2_authorize_account")
VULTR_URL = os.environ.get("VULTR_URL", "https://api.vultr.com/v2/account")
IMPORT_URL = os.environ.get("IMPORT_URL", "http://victoriametrics:8428/api/v1/import/prometheus")
INTERVAL = int(os.environ.get("INTERVAL", "3600"))
TIMEOUT = 60
B2_PRICE_PER_TB = float(os.environ.get("B2_PRICE_PER_TB", "6.95"))
B2_FREE_BYTES = int(os.environ.get("B2_FREE_BYTES", "10000000000"))
LONGHORN_BACKUP = re.compile(r"(?:^|/)backupstore/volumes/[0-9a-f]{2}/[0-9a-f]{2}/([^/]+)/backups/backup_[^/]+\.cfg$")


def call(url, token, body=None):
    headers = {"Authorization": token}
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    request = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return json.load(response)


def authorize(key_id, key):
    basic = "Basic " + base64.b64encode(f"{key_id}:{key}".encode()).decode()
    auth = call(AUTH_URL, basic)
    return auth["accountId"], auth["authorizationToken"], auth["apiInfo"]["storageApi"]["apiUrl"]


def scan_bucket(api_url, token, bucket_id):
    total_bytes = 0
    files = 0
    backups = {}
    start_name = None
    start_id = None
    while True:
        body = {"bucketId": bucket_id, "maxFileCount": 10000}
        if start_name is not None:
            body["startFileName"] = start_name
            if start_id is not None:
                body["startFileId"] = start_id
        page = call(f"{api_url}/b2api/v4/b2_list_file_versions", token, body)
        for item in page["files"]:
            if item.get("action") != "upload":
                continue
            files += 1
            total_bytes += item.get("contentLength", 0)
            match = LONGHORN_BACKUP.search(item["fileName"])
            if match:
                volume = match.group(1)
                backups[volume] = max(backups.get(volume, 0), item["uploadTimestamp"])
        start_name = page.get("nextFileName")
        start_id = page.get("nextFileId")
        if start_name is None:
            return total_bytes, files, backups


def label(value):
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def collect(key_id, key):
    account_id, token, api_url = authorize(key_id, key)
    buckets = call(f"{api_url}/b2api/v4/b2_list_buckets", token, {"accountId": account_id})["buckets"]
    lines = []
    account_bytes = 0
    for bucket in sorted(buckets, key=lambda b: b["bucketName"]):
        name = label(bucket["bucketName"])
        total_bytes, files, backups = scan_bucket(api_url, token, bucket["bucketId"])
        account_bytes += total_bytes
        lines.append(f'sully_bucket_bytes{{bucket="{name}"}} {total_bytes}')
        lines.append(f'sully_bucket_files{{bucket="{name}"}} {files}')
        for volume, stamp in sorted(backups.items()):
            lines.append(f'sully_longhorn_backup_last_timestamp_seconds{{bucket="{name}",volume="{label(volume)}"}} {stamp / 1000:.3f}')
    cost = max(0, account_bytes - B2_FREE_BYTES) / 1e12 * B2_PRICE_PER_TB
    lines.append(f"sully_storage_estimated_monthly_cost_usd {cost:.4f}")
    lines.append(f"sully_exporter_last_success_timestamp_seconds {time.time():.3f}")
    return lines


def collect_vultr(api_key):
    request = urllib.request.Request(VULTR_URL, headers={"Authorization": f"Bearer {api_key}"})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        account = json.load(response)["account"]
    return [
        f"vultr_pending_charges_usd {float(account['pending_charges'])}",
        f"vultr_balance_usd {float(account['balance'])}",
        f"vultr_exporter_last_success_timestamp_seconds {time.time():.3f}",
    ]


def push(lines, location):
    query = urllib.parse.urlencode([("extra_label", "job=sully-exporter"), ("extra_label", f"location={location}")])
    request = urllib.request.Request(f"{IMPORT_URL}?{query}", data=("\n".join(lines) + "\n").encode(), method="POST")
    with urllib.request.urlopen(request, timeout=TIMEOUT):
        pass


def main():
    key_id = os.environ.get("B2_APPLICATION_KEY_ID", "")
    key = os.environ.get("B2_APPLICATION_KEY", "")
    vultr_key = os.environ.get("VULTR_API_KEY", "")
    b2 = bool(key_id and key)
    if not b2:
        print("no key in secrets/sully-exporter.env; skipping sully", file=sys.stderr, flush=True)
    if not vultr_key:
        print("no key in secrets/vultr-billing.env; skipping vultr", file=sys.stderr, flush=True)
    if not b2 and not vultr_key:
        print("no keys; idling", file=sys.stderr, flush=True)
        while True:
            time.sleep(2147483)
    while True:
        if b2:
            try:
                push(collect(key_id, key), "sully")
            except Exception as error:
                print(f"collection failed: {type(error).__name__}: {error}", file=sys.stderr, flush=True)
        if vultr_key:
            try:
                push(collect_vultr(vultr_key), "casper")
            except Exception as error:
                print(f"vultr collection failed: {type(error).__name__}: {error}", file=sys.stderr, flush=True)
        time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
