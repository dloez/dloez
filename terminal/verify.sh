#!/usr/bin/env sh

set -u

REPO="${1:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)}"
fail=0

check() {
  desc=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'PASS  %s\n' "$desc"
  else
    printf 'FAIL  %s\n' "$desc"
    fail=1
  fi
}

link_into_repo() {
  target=$(readlink "$1" 2>/dev/null) || return 1
  case "$target" in
    "$REPO"/*) return 0 ;;
    *) return 1 ;;
  esac
}

pinned() {
  sed -n "s/^$1=//p" "$REPO/terminal/install.sh"
}

tool_version() {
  "$HOME/.local/bin/$1" --version 2>/dev/null |
    sed -n '1s/^[^0-9]*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p'
}

plugin_ref() {
  git -C "$HOME/.local/share/zsh/plugins/$1" rev-parse HEAD 2>/dev/null
}

current_shell() {
  user=$(id -un)
  if command -v getent >/dev/null 2>&1; then
    getent passwd "$user" | cut -d: -f7
  elif command -v dscl >/dev/null 2>&1; then
    dscl . -read "/Users/$user" UserShell 2>/dev/null | awk '{print $2}'
  else
    printf '%s\n' "${SHELL:-}"
  fi
}

statusline_registered() {
  jq -e --arg command "$HOME/.claude/statusline.sh" \
    '.statusLine.command == $command' "$HOME/.claude/settings.json"
}

statusline_renders() {
  out=$(printf '%s' '{"model":{"display_name":"M"},"context_window":{"used_percentage":23.4},"rate_limits":{"seven_day":{"used_percentage":41.9}}}' |
    "$HOME/.claude/statusline.sh")
  test "$out" = "M · 23% ctx · week 41%"
}

check "git installed"      command -v git
check "curl installed"     command -v curl
check "zsh installed"      command -v zsh
check "jq installed"       command -v jq
check "starship at pinned version" test "$(tool_version starship)" = "$(pinned STARSHIP_VERSION)"
check "fzf at pinned version"      test "$(tool_version fzf)" = "$(pinned FZF_VERSION)"
check "nvim at pinned version"     test "$(tool_version nvim)" = "$(pinned NVIM_VERSION)"
check "nvim config present" test -d "$HOME/.config/nvim"

for f in .zshrc \
         .config/starship.toml \
         .config/starship-fast.toml \
         .config/zsh/cursor.zsh \
         .config/zsh/perf.zsh \
         .config/zsh/completion.zsh \
         .config/zsh/history-search.zsh \
         .config/zsh/async-prompt.zsh \
         .config/zsh/transient-prompt.zsh; do
  check "symlink $f" link_into_repo "$HOME/$f"
done

check "plugin zsh-autosuggestions at pinned ref"     test "$(plugin_ref zsh-autosuggestions)" = "$(pinned ZSH_AUTOSUGGESTIONS_REF)"
check "plugin zsh-syntax-highlighting at pinned ref" test "$(plugin_ref zsh-syntax-highlighting)" = "$(pinned ZSH_SYNTAX_HIGHLIGHTING_REF)"
check "herdr removed"     test ! -e "$HOME/.local/bin/herdr"
check "cc-resume removed" test ! -e "$HOME/.local/bin/cc-resume"

if [ "${INSTALL_CLAUDE:-}" = "1" ]; then
  if [ -d "$REPO/.claude/skills" ]; then
    skills_list="$REPO/.claude/skills/essential-skills.txt"
    if [ -f "$skills_list" ]; then
      tmp_skills=$(mktemp)
      sed -e 's/#.*//' -e 's/[[:space:]]//g' "$skills_list" | grep -v '^$' >"$tmp_skills" || true
      while IFS= read -r s; do
        check "skill symlink .claude/skills/$s" link_into_repo "$HOME/.claude/skills/$s"
      done <"$tmp_skills"
      rm -f "$tmp_skills"
    fi
  fi
  check "symlink .claude/statusline.sh" link_into_repo "$HOME/.claude/statusline.sh"
  check "status line registered"        statusline_registered
  check "status line renders"           statusline_renders
  case "${INSTALL_CLAUDE_CLI:-1}" in
    0 | n | N | no | NO | false | FALSE) ;;
    *) check "claude installed" command -v claude ;;
  esac
  check "nvim learning plugin present"  test -f "$HOME/.config/nvim/plugin/learning.lua"
  check "learning loop enabled"         test -f "$HOME/.config/nvim/.learning-enabled"
fi

zsh_path=$(command -v zsh || echo zsh)
check "default shell is zsh" test "$(current_shell)" = "$zsh_path"
check "zshenv skips global compinit" grep -qE '^[[:space:]]*(export[[:space:]]+)?skip_global_compinit=1' "$HOME/.zshenv"
check "zsh sources config cleanly" zsh -i -c 'command -v starship >/dev/null'

paint_matches_starship_fast() {
  command -v zsh >/dev/null 2>&1 || return 0
  test -x "$HOME/.local/bin/starship" || return 0
  test -f "$HOME/.config/starship-fast.toml" || return 0
  test -f "$HOME/.config/zsh/async-prompt.zsh" || return 0
  zsh -f <<'ZEOF'
emulate -L zsh
export PATH="$HOME/.local/bin:$PATH"
source "$HOME/.config/zsh/async-prompt.zsh"
fc="$HOME/.config/starship-fast.toml"
paint() {
  local REPLY dir char
  _async_prompt_dir; dir=$REPLY
  _async_prompt_char; char=$REPLY
  print -rn -- $'\n'$dir$'\n'$char
}
repo="$HOME/.cache/starship-drift-check"
rm -rf "$repo"; mkdir -p "$repo/inner/deep"
(cd "$repo" && git init -q) 2>/dev/null
dirs=( "$HOME" / /usr/share /etc /tmp "$repo" "$repo/inner/deep" )
fails=0
for d in $dirs; do
  [[ -d $d ]] || continue
  cd $d || continue
  for st in 0 1; do
    STARSHIP_CMD_STATUS=$st
    [[ "$(paint)" == "$(STARSHIP_SHELL=zsh STARSHIP_CONFIG=$fc starship prompt --terminal-width=120 --status=$st)" ]] || (( fails++ ))
  done
done
rm -rf "$repo"
exit $(( fails > 0 ))
ZEOF
}
check "instant paint matches starship-fast" paint_matches_starship_fast

async_skips_redundant_render() {
  command -v zsh >/dev/null 2>&1 || return 0
  test -f "$HOME/.config/zsh/async-prompt.zsh" || return 0
  zsh -f <<'ZEOF'
emulate -L zsh
source "$HOME/.config/zsh/async-prompt.zsh"
starship() { print -n '' }
zle() { : }
STARSHIP_CMD_STATUS=0
COLUMNS=80
cd /tmp || exit 2
k="$COLUMNS:$PWD"
_async_prompt_cache[$k]='cached-dir-line'
_async_prompt_precmd
if (( _async_prompt_fd )); then exec {_async_prompt_fd}<&- 2>/dev/null; _async_prompt_fd=0; fi
_async_prompt_precmd
exit $(( _async_prompt_fd != 0 ))
ZEOF
}
check "async skips redundant render" async_skips_redundant_render

echo "-- second install (idempotency) --"
if out=$(sh "$REPO/terminal/install.sh" 2>&1); then
  if printf '%s\n' "$out" | grep -qE '(Installing|Updating) (starship|fzf|nvim|zsh-)'; then
    echo "FAIL  re-run reinstalled a pinned tool"
    printf '%s\n' "$out" | grep -E '(Installing|Updating) (starship|fzf|nvim|zsh-)'
    fail=1
  else
    echo "PASS  re-run keeps every pinned tool"
  fi
else
  echo "FAIL  re-run exited non-zero"
  printf '%s\n' "$out"
  fail=1
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "ALL CHECKS PASSED"
else
  echo "SOME CHECKS FAILED"
fi
exit "$fail"
