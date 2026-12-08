#!/bin/bash
# shellcheck disable=SC2029
set -euo pipefail

usage() {
  echo "usage: $0 check|apply" >&2
  exit 2
}

[ $# -eq 1 ] || usage
action=$1
case "$action" in
  check | apply) ;;
  *) usage ;;
esac

cd "$(dirname "$0")"
host="root@$(tofu output -raw ipv4)"
files=$(tofu output -json managed_files)
ssh_cmd=${SSH:-ssh}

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

if [ "$drift" -eq 0 ]; then
  echo "server matches the repo"
  exit 0
fi

if [ "$action" = check ]; then
  exit 1
fi

"$ssh_cmd" "$host" "sysctl --quiet --system && modprobe wireguard && systemctl reload docker && systemctl restart docker && systemctl daemon-reload && systemctl enable --now casper-db-backup.timer casper-sync.timer && systemctl restart pangolin.service && cd /srv/pangolin && docker compose ps"
