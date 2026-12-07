#!/bin/bash
set -euo pipefail

repo_url=https://github.com/dloez/dloez.git
branch=main
subdir=homelab/apps/casper
state=/var/lib/casper-sync
git_dir=$state/repo.git
releases=$state/releases

log() {
  echo "casper-sync: $*"
}

install -d -m 0755 "$state" "$releases"
if [ ! -d "$git_dir" ]; then
  git init --quiet --bare "$git_dir"
fi

git --git-dir="$git_dir" fetch --quiet --depth 1 "$repo_url" "+refs/heads/$branch:refs/remotes/origin/$branch"
commit=$(git --git-dir="$git_dir" rev-parse "refs/remotes/origin/$branch")
tree=$(git --git-dir="$git_dir" rev-parse "$commit:$subdir")

previous=""
if [ -L "$state/current" ]; then
  previous=$(basename "$(readlink "$state/current")")
fi
if [ "$tree" = "$previous" ]; then
  exit 0
fi
if [ -f "$state/rejected" ] && [ "$(cat "$state/rejected")" = "$tree" ]; then
  log "main still has rejected tree $tree ($commit); waiting for a new commit"
  exit 0
fi

release=$releases/$tree
if [ ! -d "$release" ]; then
  tmp=$(mktemp -d "$releases/.incoming.XXXXXX")
  git --git-dir="$git_dir" archive "$commit" "$subdir" | tar -x -C "$tmp" --strip-components=3
  echo "$commit" > "$tmp/.revision"
  mv "$tmp" "$release"
fi

check=$(mktemp -d)
trap 'rm -rf "$check"' EXIT
/usr/local/sbin/casper-render "$release" "$check"
ln -s /srv/pangolin/secrets "$check/secrets"
if ! docker compose --project-directory "$check" config --quiet ||
  ! find "$check" -name '*.y*ml' -print0 | xargs -0 python3 -c 'import sys, yaml; [list(yaml.safe_load_all(open(f))) for f in sys.argv[1:]]'; then
  log "rejected $commit: the stack does not validate"
  echo "$tree" > "$state/rejected"
  exit 1
fi

if [ -n "$previous" ]; then
  /usr/local/sbin/casper-db-backup
  if [ -f /srv/pangolin/backup/db.sqlite ]; then
    cp /srv/pangolin/backup/db.sqlite "/srv/pangolin/backup/db-before-$commit.sqlite"
  fi
fi

ln -sfn "$release" "$state/current.new"
mv -T "$state/current.new" "$state/current"
log "deploying $commit (tree $tree)"
if systemctl restart pangolin.service; then
  rm -f "$state/rejected"
  log "deployed $commit"
  find "$releases" -mindepth 1 -maxdepth 1 -not -name "$tree" -not -name "$previous" -exec rm -rf {} +
  find /srv/pangolin/backup -name 'db-before-*.sqlite' -printf '%T@ %p\n' | sort -rn | tail -n +4 | cut -d' ' -f2- | xargs -r rm -f
  exit 0
fi

log "rejected $commit: the stack did not come up healthy"
echo "$tree" > "$state/rejected"
if [ -n "$previous" ]; then
  ln -sfn "$releases/$previous" "$state/current.new"
  mv -T "$state/current.new" "$state/current"
  systemctl restart pangolin.service || true
  log "rolled back to $(cat "$releases/$previous/.revision")"
fi
exit 1
