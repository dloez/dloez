#!/bin/bash
# shellcheck disable=SC2029
set -euo pipefail

usage() {
  echo "usage: $0 [pangolin|monitoring] check|apply" >&2
  exit 2
}

case $# in
  1) server=pangolin action=$1 ;;
  2) server=$1 action=$2 ;;
  *) usage ;;
esac
case "$server" in
  pangolin | monitoring) ;;
  *) usage ;;
esac
case "$action" in
  check | apply) ;;
  *) usage ;;
esac

cd "$(dirname "$0")"
ssh_cmd=${SSH:-ssh}
if [ "$server" = pangolin ]; then
  host="root@$(tofu output -raw ipv4)"
  files=$(tofu output -json managed_files)
else
  host="root@$(tofu output -raw monitoring_ipv4)"
  files=$(tofu output -json monitoring_managed_files)
fi
acme_dir=/srv/pangolin/secrets/acme
acme_token=$acme_dir/cloudflare_dns_token

if [ "$server" = pangolin ] && [ -z "${CLOUDFLARE_API_TOKEN:-}" ]; then
  echo "CLOUDFLARE_API_TOKEN is not set; run through op run --env-file=op.env" >&2
  exit 1
fi

drift=0
while IFS= read -r -u 3 path; do
  mode=$(jq -r --arg p "$path" '.[$p].mode' <<<"$files")
  want="$(jq -j --arg p "$path" '.[$p].content' <<<"$files" | sha256sum | cut -d' ' -f1) ${mode#0}"
  have=$("$ssh_cmd" -n "$host" "if [ -f '$path' ]; then echo \"\$(sha256sum < '$path' | cut -d' ' -f1) \$(stat -c %a '$path')\"; fi")
  if [ "$want" = "$have" ]; then
    continue
  fi
  drift=1
  echo "differs: $path"
  if [ "$action" = apply ]; then
    jq -j --arg p "$path" '.[$p].content' <<<"$files" |
      "$ssh_cmd" "$host" "umask 077; tmp=\$(mktemp); cat > \"\$tmp\"; install -D -m '$mode' \"\$tmp\" '$path'; rm -f \"\$tmp\""
  fi
done 3< <(jq -r 'keys[]' <<<"$files")

token_drift=0
if [ "$server" = pangolin ]; then
  token_want="$(printf '%s' "$CLOUDFLARE_API_TOKEN" | sha256sum | cut -d' ' -f1) 600"
  have=$("$ssh_cmd" -n "$host" "if [ -f '$acme_token' ]; then echo \"\$(sha256sum < '$acme_token' | cut -d' ' -f1) \$(stat -c %a '$acme_token')\"; fi")
  if [ "$token_want" != "$have" ]; then
    token_drift=1
    echo "differs: $acme_token"
    if [ "$action" = apply ]; then
      printf '%s' "$CLOUDFLARE_API_TOKEN" |
        "$ssh_cmd" "$host" "umask 077; install -d -m 0700 '$acme_dir'; tmp=\$(mktemp '$acme_dir/.token.XXXXXX'); cat > \"\$tmp\"; mv -f \"\$tmp\" '$acme_token'"
    fi
  fi
fi

if [ "$drift" -eq 0 ] && [ "$token_drift" -eq 0 ]; then
  echo "server matches the repo"
  exit 0
fi

if [ "$action" = check ]; then
  exit 1
fi

if [ "$server" = monitoring ]; then
  "$ssh_cmd" "$host" "sysctl --quiet --system && systemctl reload docker && systemctl restart docker && systemctl daemon-reload && systemctl enable --now casper-sync.timer && systemctl enable monitoring.service && systemctl restart monitoring.service && cd /srv/monitoring && docker compose ps"
  exit 0
fi

if [ "$drift" -eq 0 ]; then
  "$ssh_cmd" "$host" "cd /srv/pangolin && docker compose restart traefik && docker compose ps"
  exit 0
fi

"$ssh_cmd" "$host" "sysctl --quiet --system && modprobe wireguard && systemctl reload docker && systemctl restart docker && systemctl daemon-reload && systemctl enable --now casper-db-backup.timer casper-sync.timer casper-geoip.timer && systemctl restart pangolin.service && cd /srv/pangolin && docker compose ps"
