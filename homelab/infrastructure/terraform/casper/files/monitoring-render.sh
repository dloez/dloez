#!/bin/bash
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: $0 <release dir> <destination dir>" >&2
  exit 2
fi
src=$1
dest=$2
secrets=/srv/monitoring/secrets
senders="tom casper"

umask 077
install -d -m 0700 "$secrets"
for sender in $senders; do
  name=ingest_token_$sender
  if [ ! -s "$secrets/$name" ]; then
    openssl rand -hex 32 > "$secrets/$name.tmp"
    mv "$secrets/$name.tmp" "$secrets/$name"
  fi
done

install -d -m 0755 "$dest"
for dir in config data data/victoria-metrics data/victoria-logs data/caddy data/caddy-config; do
  install -d -m 0755 "$dest/$dir"
done

substitutions=()
for sender in $senders; do
  upper=$(tr '[:lower:]' '[:upper:]' <<<"$sender")
  substitutions+=(-e "s|@@INGEST_TOKEN_${upper}@@|$(cat "$secrets/ingest_token_$sender")|g")
done

while IFS= read -r -d '' file; do
  tmp="$(dirname "$dest/$file")/.casper-render.$(basename "$file").tmp"
  install -D -m 0600 "$src/$file" "$tmp"
  case "$file" in
    *.tar.gz) ;;
    *) sed -i "${substitutions[@]}" "$tmp" ;;
  esac
  if cmp -s "$tmp" "$dest/$file"; then
    rm -f "$tmp"
  else
    mv -f "$tmp" "$dest/$file"
  fi
done < <(cd "$src" && find . -path ./perses-plugins -prune -o -type f -not -name '.*' -printf '%P\0')
