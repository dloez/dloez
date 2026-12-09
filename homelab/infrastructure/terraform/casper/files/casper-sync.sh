#!/bin/bash
set -euo pipefail

repo=dloez/dloez
repo_url=https://github.com/$repo.git
api=https://api.github.com/repos/$repo
branch=main
settings=/etc/casper-sync/settings
mergers=/etc/casper-sync/allowed-mergers
pr_grace=900
state=/var/lib/casper-sync
git_dir=$state/repo.git
releases=$state/releases

log() {
  echo "casper-sync: $*" >&2
}

git_() {
  git --git-dir="$git_dir" "$@"
}

api_get() {
  curl --fail --silent --show-error --max-time 20 --retry 2 \
    -H 'Accept: application/vnd.github+json' -H 'User-Agent: casper-sync' "$api/$1"
}

# Prints the commit that last changed $subdir as of $1 and when it was merged, if
# it is the squash or rebase merge of a pull request into $branch, merged by an
# account in $mergers and not before the release already deployed.
# Returns 1 when it is not, 2 when GitHub could not be asked, 3 when GitHub lists
# no pull request yet for a commit made less than $pr_grace seconds ago.
verify() {
  local tip=$1 tree source committed pr merged_by fields head merged_at status
  tree=$(git_ rev-parse "$tip:$subdir")
  read -r source committed < <(api_get "commits?sha=$tip&path=$subdir&per_page=1" |
    python3 -c 'import json, sys; c = json.load(sys.stdin)[0]; print(c["sha"], c["commit"]["committer"]["date"])') || return 2
  [ -n "$source" ] || return 2
  git_ fetch --quiet --depth 1 "$repo_url" "$source" || return 2
  if [ "$(git_ rev-parse "$source:$subdir")" != "$tree" ]; then
    log "$source, the last commit to change $subdir, does not hold tree $tree"
    return 1
  fi
  pr=$(api_get "commits/$source/pulls" | python3 -c '
import json, sys
repo, branch, sha = sys.argv[1:]
for p in json.load(sys.stdin):
    if p.get("merged_at") and p.get("merge_commit_sha") == sha and p["base"]["ref"] == branch and p["base"]["repo"]["full_name"] == repo:
        print(p["number"])
        break
' "$repo" "$branch" "$source") || return 2
  if [ -z "$pr" ]; then
    if [ $(($(date +%s) - $(date -d "$committed" +%s))) -lt "$pr_grace" ]; then
      log "GitHub lists no pull request yet for $source, committed at $committed; checking again next run"
      return 3
    fi
    log "$source was not merged into $branch through a pull request"
    return 1
  fi
  fields=$(api_get "pulls/$pr" | python3 -c '
import json, sys
p = json.load(sys.stdin)
print(p["head"]["sha"], p["merged_at"], (p.get("merged_by") or {}).get("login") or "-")
') || return 2
  read -r head merged_at merged_by <<<"$fields"
  if ! grep -qxF -- "$merged_by" "$mergers"; then
    log "$source came from pull request #$pr, merged by '$merged_by', who is not in $mergers"
    return 1
  fi
  status=$(api_get "compare/$head...$source" |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["status"])') || return 2
  if [ "$status" != diverged ]; then
    log "pull request #$pr's head $head is part of $branch's history, so it was merged by a push or a merge commit, not squashed or rebased on GitHub"
    return 1
  fi
  if [ -f "$state/merged-at" ] && [[ "$merged_at" < "$(cat "$state/merged-at")" ]]; then
    log "pull request #$pr was merged at $merged_at, before the deployed release ($(cat "$state/merged-at")); refusing to go back"
    return 1
  fi
  log "$source came from pull request #$pr, merged by $merged_by at $merged_at"
  echo "$source $merged_at"
}

setting() {
  local value
  value=$(sed -n "s/^$1=//p" "$settings" | tail -n 1)
  if [ -z "$value" ]; then
    log "$1 is not set in $settings"
    exit 1
  fi
  echo "$value"
}

subdir=$(setting subdir)
stack=$(setting stack)
unit=$(setting unit)

install -d -m 0755 "$state" "$releases"
if [ ! -d "$git_dir" ]; then
  git init --quiet --bare "$git_dir"
fi

git_ fetch --quiet --depth 1 "$repo_url" "+refs/heads/$branch:refs/remotes/origin/$branch"
tip=$(git_ rev-parse "refs/remotes/origin/$branch")

if [ "${1:-}" = verify ]; then
  if [ -n "${2:-}" ]; then
    git_ fetch --quiet --depth 1 "$repo_url" "$2"
    tip=$(git_ rev-parse "$2^{commit}")
  fi
  verify "$tip"
  exit
fi

tree=$(git_ rev-parse "$tip:$subdir")

previous=""
if [ -L "$state/current" ]; then
  previous=$(basename "$(readlink "$state/current")")
fi
if [ "$tree" = "$previous" ]; then
  exit 0
fi
if [ -f "$state/rejected" ] && [ "$(cat "$state/rejected")" = "$tree" ]; then
  log "main still has rejected tree $tree ($tip); waiting for a new commit"
  exit 0
fi

verified=0
accepted=$(verify "$tip") || verified=$?
if [ "$verified" -eq 0 ]; then
  read -r commit merged_at <<<"$accepted"
elif [ "$verified" -eq 2 ]; then
  log "could not check $tip with GitHub; keeping the running release until the next run"
  exit 1
elif [ "$verified" -eq 3 ]; then
  exit 0
else
  log "rejected tree $tree ($tip): not merged through a pull request by an allowed account"
  echo "$tree" > "$state/rejected"
  exit 1
fi

release=$releases/$tree
if [ ! -d "$release" ]; then
  tmp=$(mktemp -d "$releases/.incoming.XXXXXX")
  git_ archive "$commit" "$subdir" | tar -x -C "$tmp" --strip-components="$(awk -F/ '{print NF}' <<<"$subdir")"
  echo "$commit" > "$tmp/.revision"
  mv "$tmp" "$release"
fi

check=$(mktemp -d)
trap 'rm -rf "$check"' EXIT
/usr/local/sbin/casper-render "$release" "$check"
ln -s "$stack/secrets" "$check/secrets"
if ! docker compose --project-directory "$check" config --quiet ||
  ! find "$check" -name '*.y*ml' -print0 | xargs -0 python3 -c 'import sys, yaml; [list(yaml.safe_load_all(open(f))) for f in sys.argv[1:]]'; then
  log "rejected $commit: the stack does not validate"
  echo "$tree" > "$state/rejected"
  exit 1
fi

if [ -n "$previous" ] && [ -x /usr/local/sbin/casper-db-backup ]; then
  /usr/local/sbin/casper-db-backup
  if [ -f "$stack/backup/db.sqlite" ]; then
    cp "$stack/backup/db.sqlite" "$stack/backup/db-before-$commit.sqlite"
  fi
fi

in_place=false
if [ -n "$previous" ] && [ -x /usr/local/sbin/casper-apply ] && systemctl is-active --quiet "$unit"; then
  in_place=true
fi

ln -sfn "$release" "$state/current.new"
mv -T "$state/current.new" "$state/current"
log "deploying $commit (tree $tree)"
status=3
if [ "$in_place" = true ]; then
  /usr/local/sbin/casper-apply "$releases/$previous" "$release" && status=0 || status=$?
fi
if [ "$status" -eq 3 ]; then
  log "restarting the whole stack"
  if systemctl restart "$unit"; then
    status=0
  else
    status=1
  fi
fi
if [ "$status" -eq 0 ]; then
  rm -f "$state/rejected"
  echo "$merged_at" > "$state/merged-at"
  log "deployed $commit"
  find "$releases" -mindepth 1 -maxdepth 1 -not -name "$tree" -not -name "$previous" -exec rm -rf {} +
  if [ -d "$stack/backup" ]; then
    find "$stack/backup" -name 'db-before-*.sqlite' -printf '%T@ %p\n' | sort -rn | tail -n +4 | cut -d' ' -f2- | xargs -r rm -f
  fi
  exit 0
fi

log "rejected $commit: the stack did not come up healthy"
echo "$tree" > "$state/rejected"
if [ -n "$previous" ]; then
  ln -sfn "$releases/$previous" "$state/current.new"
  mv -T "$state/current.new" "$state/current"
  if ! [ -x /usr/local/sbin/casper-apply ] || ! /usr/local/sbin/casper-apply "$release" "$releases/$previous"; then
    log "rolling back in place did not work; restarting the whole stack on the previous release"
    systemctl restart "$unit" || true
  fi
  log "rolled back to $(cat "$releases/$previous/.revision")"
fi
exit 1
