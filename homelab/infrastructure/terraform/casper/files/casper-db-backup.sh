#!/bin/bash
set -euo pipefail

db=/srv/pangolin/config/db/db.sqlite
out=/srv/pangolin/backup/db.sqlite

if [ ! -f "$db" ]; then
  exit 0
fi

install -d -m 0700 "$(dirname "$out")"
sqlite3 "$db" ".backup '$out.tmp'"
sqlite3 "$out.tmp" "PRAGMA integrity_check;" | grep -qx ok
mv "$out.tmp" "$out"
