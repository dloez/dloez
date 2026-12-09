#!/bin/bash
set -euo pipefail

base=https://github.com/GitSquared/node-geolite2-redist/raw/refs/heads/master/redist
stack=/srv/pangolin
dest=$stack/config
timeout=300
editions=(Country ASN)

log() {
  echo "casper-geoip: $*" >&2
}

if [ "${1:-}" = --if-missing ]; then
  missing=0
  for edition in "${editions[@]}"; do
    if [ ! -s "$dest/GeoLite2-$edition.mmdb" ]; then
      missing=1
    fi
  done
  if [ "$missing" -eq 0 ]; then
    exit 0
  fi
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() {
  curl --fail --silent --show-error --location --max-time 120 --retry 3 -o "$work/$1" "$base/$1"
}

for edition in "${editions[@]}"; do
  name=GeoLite2-$edition
  fetch "$name.tar.gz"
  fetch "$name.tar.gz.sha256"
  fetch "$name.mmdb.sha384"
  if [ "$(sha256sum < "$work/$name.tar.gz" | cut -d' ' -f1)" != "$(head -c 64 "$work/$name.tar.gz.sha256")" ]; then
    log "$name.tar.gz does not match its SHA-256"
    exit 1
  fi
  tar -xzO -f "$work/$name.tar.gz" --wildcards "*/$name.mmdb" > "$work/$name.mmdb"
  if [ "$(sha384sum < "$work/$name.mmdb" | cut -d' ' -f1)" != "$(head -c 96 "$work/$name.mmdb.sha384")" ]; then
    log "$name.mmdb does not match its SHA-384"
    exit 1
  fi
  if ! grep -qaF 'MaxMind.com' "$work/$name.mmdb"; then
    log "$name.mmdb has no MaxMind metadata"
    exit 1
  fi
done

install -d -m 0755 "$dest"
changed=()
for edition in "${editions[@]}"; do
  name=GeoLite2-$edition
  if cmp -s "$work/$name.mmdb" "$dest/$name.mmdb"; then
    continue
  fi
  if [ -f "$dest/$name.mmdb" ]; then
    cp -p "$dest/$name.mmdb" "$work/$name.mmdb.previous"
  fi
  install -m 0644 "$work/$name.mmdb" "$dest/.$name.mmdb.tmp"
  mv -f "$dest/.$name.mmdb.tmp" "$dest/$name.mmdb"
  changed+=("$name")
done

if [ ${#changed[@]} -eq 0 ]; then
  exit 0
fi
log "updated ${changed[*]}"

if [ "${1:-}" = --if-missing ]; then
  exit 0
fi
if ! grep -qE '^\s*maxmind_(db|asn)_path:' "$dest/config.yml" 2>/dev/null; then
  exit 0
fi
cd "$stack"
if [ -z "$(docker compose ps --status running --quiet pangolin)" ]; then
  exit 0
fi

log "restarting pangolin"
if docker compose restart pangolin && docker compose up --detach --wait --wait-timeout "$timeout"; then
  exit 0
fi

log "pangolin is not healthy with the new databases; putting the previous ones back"
for name in "${changed[@]}"; do
  if [ -f "$work/$name.mmdb.previous" ]; then
    install -m 0644 "$work/$name.mmdb.previous" "$dest/.$name.mmdb.tmp"
    mv -f "$dest/.$name.mmdb.tmp" "$dest/$name.mmdb"
  fi
done
docker compose restart pangolin && docker compose up --detach --wait --wait-timeout "$timeout" || true
exit 1
