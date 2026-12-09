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
install -d -m 0700 "$secrets" /srv/pangolin/backup
for name in server_secret traefik_config_token crowdsec_bouncer_key; do
  if [ ! -s "$secrets/$name" ]; then
    openssl rand -hex 32 > "$secrets/$name.tmp"
    mv "$secrets/$name.tmp" "$secrets/$name"
  fi
done

public_ipv4=$(ip -4 -o route get 192.0.2.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' || true)
if [ -z "$public_ipv4" ]; then
  echo "casper-render: no source address for the default IPv4 route" >&2
  exit 1
fi

install -d -m 0755 "$dest"
env_tmp="$dest/.casper-render.env.tmp"
printf 'CASPER_PUBLIC_IPV4=%s\n' "$public_ipv4" > "$env_tmp"
if cmp -s "$env_tmp" "$dest/.env"; then
  rm -f "$env_tmp"
else
  mv -f "$env_tmp" "$dest/.env"
fi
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
