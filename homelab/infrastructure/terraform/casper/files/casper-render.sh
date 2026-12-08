#!/bin/bash
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: $0 <release dir> <destination dir>" >&2
  exit 2
fi
src=$1
dest=$2
secrets=/srv/pangolin/secrets

umask 077
install -d -m 0700 "$secrets" "$secrets/acme" /srv/pangolin/backup
for name in server_secret traefik_config_token crowdsec_bouncer_key; do
  if [ ! -s "$secrets/$name" ]; then
    openssl rand -hex 32 > "$secrets/$name.tmp"
    mv "$secrets/$name.tmp" "$secrets/$name"
  fi
done

install -d -m 0755 "$dest"
for dir in config config/db config/letsencrypt config/traefik config/traefik/logs config/crowdsec config/crowdsec/acquis.d config/crowdsec/db; do
  install -d -m 0755 "$dest/$dir"
done

token=$(cat "$secrets/traefik_config_token")
revision=$(cat "$src/.revision")
while IFS= read -r -d '' file; do
  tmp="$(dirname "$dest/$file")/.casper-render.$(basename "$file").tmp"
  install -D -m 0600 "$src/$file" "$tmp"
  sed -i \
    -e "s|@@TRAEFIK_CONFIG_TOKEN@@|$token|g" \
    -e "s|@@CASPER_REVISION@@|$revision|g" \
    "$tmp"
  if cmp -s "$tmp" "$dest/$file"; then
    rm -f "$tmp"
  else
    mv -f "$tmp" "$dest/$file"
  fi
done < <(cd "$src" && find . -type f -not -name '.*' -printf '%P\0')
