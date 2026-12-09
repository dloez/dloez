#!/bin/bash
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: $0 <running release dir> <release dir to apply>" >&2
  exit 2
fi
from=$1
to=$2
stack=/srv/pangolin
render=/usr/local/sbin/casper-render
timeout=300

log() {
  echo "casper-apply: $*" >&2
}

full() {
  log "$1: the whole stack must restart"
  exit 3
}

files() {
  (cd "$1" && find . -type f -not -name '.*' -printf '%P\n')
}

compose_changes() {
  python3 - "$from/docker-compose.yml" "$to/docker-compose.yml" <<'EOF'
import sys, yaml

def load(path):
    try:
        with open(path) as f:
            return yaml.safe_load(f) or {}
    except FileNotFoundError:
        return {}

a, b = load(sys.argv[1]), load(sys.argv[2])
services_a, services_b = a.pop("services", {}), b.pop("services", {})
if a != b or services_a.get("gerbil") != services_b.get("gerbil"):
    print("full")
else:
    for name, service in services_b.items():
        if services_a.get(name) != service:
            print(name)
EOF
}

gerbil_section_changed() {
  python3 - "$from/config/config.yml" "$to/config/config.yml" <<'EOF'
import sys, yaml

def load(path):
    try:
        with open(path) as f:
            return yaml.safe_load(f) or {}
    except FileNotFoundError:
        return {}

sys.exit(0 if load(sys.argv[1]).get("gerbil") != load(sys.argv[2]).get("gerbil") else 1)
EOF
}

container_ids() {
  docker compose ps --all --format '{{.Service}} {{.ID}}' | sort
}

restart=()
recreate=()
removed=()
while IFS= read -r file; do
  if cmp -s "$from/$file" "$to/$file"; then
    continue
  fi
  if [ ! -e "$to/$file" ]; then
    removed+=("$file")
  fi
  case "$file" in
    docker-compose.yml)
      changes=$(compose_changes)
      if [ "$changes" = full ]; then
        full "$file changes gerbil or more than service definitions"
      fi
      if [ -n "$changes" ]; then
        mapfile -t recreate <<<"$changes"
      fi
      ;;
    config/traefik/dynamic_config.yml) ;;
    config/traefik/traefik_config.yml) restart+=(traefik) ;;
    config/config.yml)
      if gerbil_section_changed; then
        full "$file changes the gerbil section"
      fi
      restart+=(pangolin)
      ;;
    config/crowdsec/*) restart+=(crowdsec) ;;
    config/cache/*) restart+=(cache) ;;
    config/blocky/*) restart+=(blocky) ;;
    config/alloy/*) restart+=(alloy) ;;
    *) full "$file has no rule" ;;
  esac
done < <({ files "$from"; files "$to"; } | sort -u)

mapfile -t restart < <(printf '%s\n' "${restart[@]}" | sort -u | sed '/^$/d')
log "applying $(cat "$to/.revision") in place over $(cat "$from/.revision"); definitions changed: ${recreate[*]:-none}; config restarts: ${restart[*]:-none}"

"$render" "$to" "$stack"
for file in "${removed[@]}"; do
  rm -f "${stack:?}/$file"
done
cd "$stack"

before=$(container_ids)
for service in "${recreate[@]}"; do
  if ! docker compose up --detach --no-deps --wait --wait-timeout "$timeout" "$service"; then
    log "$service did not come up healthy"
    exit 1
  fi
done
if ! docker compose up --detach --wait --wait-timeout "$timeout" --remove-orphans; then
  log "the stack is not healthy after docker compose up"
  exit 1
fi
after=$(container_ids)
recreated=$(comm -13 <(echo "$before") <(echo "$after") | cut -d' ' -f1)
if [ -n "$recreated" ]; then
  log "docker compose recreated: $(echo "$recreated" | tr '\n' ' ')"
fi

pending=()
for service in "${restart[@]}"; do
  if ! grep -qxF -- "$service" <<<"$recreated"; then
    pending+=("$service")
  fi
done
if [ ${#pending[@]} -eq 0 ]; then
  exit 0
fi

log "restarting ${pending[*]}"
if ! docker compose restart "${pending[@]}" ||
  ! docker compose up --detach --wait --wait-timeout "$timeout"; then
  log "${pending[*]} did not come back healthy"
  exit 1
fi
