#!/usr/bin/env sh

set -eu

REPO_URL="https://github.com/dloez/dloez.git"
MANAGED_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dloez"
PLUGIN_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/zsh/plugins"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
NVIM_DIST="${XDG_DATA_HOME:-$HOME/.local/share}/nvim-dist"
KICKSTART_URL="https://github.com/dloez/kickstart.nvim.git"

STARSHIP_VERSION=1.28.0
FZF_VERSION=0.75.0
NVIM_VERSION=0.12.7
ZSH_AUTOSUGGESTIONS_REF=85919cd1ffa7d2d5412f6d3fe437ebdbeeec4fc5
ZSH_SYNTAX_HIGHLIGHTING_REF=e6683f20e5c38d3e5447f45845d04ddda75d0f23

export PATH="$HOME/.local/bin:$PATH"

info() { printf '\033[1;34m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33mWarn:\033[0m %s\n' "$1" >&2; }
err()  { printf '\033[1;31mError:\033[0m %s\n' "$1" >&2; }

run_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    return 1
  fi
}

can_root() {
  [ "$(id -u)" -eq 0 ] || command -v sudo >/dev/null 2>&1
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

pkg_install() {
  if command -v apt-get >/dev/null 2>&1; then
    run_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq \
      && run_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
  elif command -v dnf >/dev/null 2>&1; then
    run_root dnf install -y -q "$@"
  elif command -v pacman >/dev/null 2>&1; then
    run_root pacman -Sy --noconfirm "$@"
  elif command -v zypper >/dev/null 2>&1; then
    run_root zypper --non-interactive --quiet install "$@"
  elif command -v apk >/dev/null 2>&1; then
    run_root apk add --quiet "$@"
  elif command -v brew >/dev/null 2>&1; then
    brew install "$@"
  else
    return 1
  fi
}

ensure_deps() {
  set --
  for c in git curl zsh jq; do
    command -v "$c" >/dev/null 2>&1 || set -- "$@" "$c"
  done
  if [ "$#" -eq 0 ]; then
    return 0
  fi
  if ! can_root && ! command -v brew >/dev/null 2>&1; then
    err "missing: $* — need root/sudo or Homebrew to install them. Install and re-run."
    exit 1
  fi
  info "Installing dependencies: $*"
  dep_log=$(mktemp)
  if pkg_install "$@" >"$dep_log" 2>&1; then
    rm -f "$dep_log"
  else
    err "failed to install: $*"
    cat "$dep_log" >&2
    rm -f "$dep_log"
    exit 1
  fi
}

set_default_shell() {
  zsh_path=$(command -v zsh) || return 0
  if [ "$(current_shell)" = "$zsh_path" ]; then
    return 0
  fi
  if ! grep -qx "$zsh_path" /etc/shells 2>/dev/null; then
    printf '%s\n' "$zsh_path" | run_root tee -a /etc/shells >/dev/null 2>&1 || true
  fi
  if run_root chsh -s "$zsh_path" "$(id -un)" >/dev/null 2>&1; then
    info "Default shell set to zsh — restart your session to take effect"
  else
    warn "Could not set default shell automatically; run: chsh -s $zsh_path"
  fi
}

clone_or_update() {
  url="$1"
  dest="$2"
  if [ -d "$dest/.git" ]; then
    info "Updating $(basename "$dest")"
    git -C "$dest" pull --ff-only --quiet
  else
    info "Cloning $(basename "$dest")"
    git clone --depth 1 --quiet "$url" "$dest"
  fi
}

find_repo_root() {
  script="$0"
  case "$script" in
    */*) : ;;
    *)   return 1 ;;
  esac
  [ -f "$script" ] || return 1
  dir=$(CDPATH='' cd -- "$(dirname -- "$script")" && pwd) || return 1
  while [ "$dir" != "/" ]; do
    if [ -d "$dir/terminal/config" ]; then
      printf '%s\n' "$dir"
      return 0
    fi
    dir=$(dirname -- "$dir")
  done
  return 1
}

link_file() {
  src="$1"
  dest="$2"
  mkdir -p "$(dirname -- "$dest")"

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    info "ok:     ${dest#"$HOME"/}"
    return 0
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    backup="$dest.bak.$(date +%Y%m%d%H%M%S)"
    info "backup: ${dest#"$HOME"/} -> ${backup#"$HOME"/}"
    mv -- "$dest" "$backup"
  fi

  ln -s "$src" "$dest"
  info "linked: ${dest#"$HOME"/}"
}

ensure_skip_global_compinit() {
  zshenv="$HOME/.zshenv"
  if [ -f "$zshenv" ] && grep -qE '^[[:space:]]*(export[[:space:]]+)?skip_global_compinit=1' "$zshenv"; then
    info "ok:     .zshenv skips global compinit"
    return 0
  fi
  info "Adding skip_global_compinit=1 to .zshenv"
  printf 'skip_global_compinit=1\n' >>"$zshenv"
}

platform() {
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    *) os='' ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *) arch='' ;;
  esac
}

tool_version() {
  "$HOME/.local/bin/$1" --version 2>/dev/null |
    sed -n '1s/^[^0-9]*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p'
}

fetch_tarball() {
  ft_url=$1
  ft_dest=$2
  shift 2
  ft_tgz=$(mktemp)
  ft_log=$(mktemp)
  if curl -fsSL "$ft_url" -o "$ft_tgz" 2>"$ft_log" \
     && tar -xzf "$ft_tgz" -C "$ft_dest" "$@" 2>>"$ft_log"; then
    rm -f "$ft_tgz" "$ft_log"
  else
    err "download failed: $ft_url"
    cat "$ft_log" >&2
    rm -f "$ft_tgz" "$ft_log"
    exit 1
  fi
}

install_binary() {
  ib_name=$1
  ib_url=$2
  ib_tmp=$(mktemp -d)
  fetch_tarball "$ib_url" "$ib_tmp"
  mv -f "$ib_tmp/$ib_name" "$HOME/.local/bin/$ib_name"
  rm -rf "$ib_tmp"
}

install_starship() {
  case "$arch" in
    arm64) ss_arch=aarch64 ;;
    *) ss_arch=$arch ;;
  esac
  case "$os" in
    linux) ss_target="$ss_arch-unknown-linux-musl" ;;
    darwin) ss_target="$ss_arch-apple-darwin" ;;
  esac
  install_binary starship \
    "https://github.com/starship/starship/releases/download/v$STARSHIP_VERSION/starship-$ss_target.tar.gz"
}

install_fzf() {
  case "$arch" in
    x86_64) fz_arch=amd64 ;;
    *) fz_arch=$arch ;;
  esac
  install_binary fzf \
    "https://github.com/junegunn/fzf/releases/download/v$FZF_VERSION/fzf-$FZF_VERSION-${os}_$fz_arch.tar.gz"
}

install_nvim() {
  case "$os" in
    darwin) nv_os=macos ;;
    *) nv_os=$os ;;
  esac
  nv_new="$NVIM_DIST.new"
  rm -rf "$nv_new"
  mkdir -p "$nv_new"
  fetch_tarball "https://github.com/neovim/neovim/releases/download/v$NVIM_VERSION/nvim-$nv_os-$arch.tar.gz" \
    "$nv_new" --strip-components=1
  if [ "$os" = darwin ]; then
    xattr -c "$nv_new/bin/nvim" 2>/dev/null || true
  fi
  rm -rf "$NVIM_DIST"
  mv "$nv_new" "$NVIM_DIST"
  ln -sf "$NVIM_DIST/bin/nvim" "$HOME/.local/bin/nvim"
}

ensure_tool() {
  et_name=$1
  et_want=$2
  et_have=$(tool_version "$et_name")
  if [ "$et_have" = "$et_want" ]; then
    info "ok:     $et_name $et_want"
    return 0
  fi
  if [ -z "$os" ] || [ -z "$arch" ]; then
    warn "no $et_name build for $(uname -s)/$(uname -m) — install $et_name $et_want manually"
    return 0
  fi
  if [ -n "$et_have" ]; then
    info "Updating $et_name $et_have -> $et_want"
  else
    info "Installing $et_name $et_want"
  fi
  mkdir -p "$HOME/.local/bin"
  "install_$et_name"
}

ensure_plugin() {
  ep_url=$1
  ep_dest=$2
  ep_ref=$3
  ep_name=$(basename "$ep_dest")
  ep_short=$(printf '%.7s' "$ep_ref")
  if [ -d "$ep_dest/.git" ]; then
    if [ "$(git -C "$ep_dest" rev-parse HEAD 2>/dev/null)" = "$ep_ref" ]; then
      info "ok:     $ep_name $ep_short"
      return 0
    fi
    info "Updating $ep_name -> $ep_short"
  else
    info "Installing $ep_name $ep_short"
    mkdir -p "$ep_dest"
    git -C "$ep_dest" init -q
    git -C "$ep_dest" remote add origin "$ep_url"
  fi
  git -C "$ep_dest" fetch -q --depth 1 origin "$ep_ref"
  git -C "$ep_dest" checkout -q --detach FETCH_HEAD
}

remove_retired() {
  case "$(uname -s)" in
    Darwin)
      rr_plist="$HOME/Library/LaunchAgents/dev.dloez.cc-resume.plist"
      if [ -f "$rr_plist" ]; then
        launchctl bootout "gui/$(id -u)/dev.dloez.cc-resume" >/dev/null 2>&1 ||
          launchctl unload -w "$rr_plist" >/dev/null 2>&1 || true
        rm -f "$rr_plist"
        info "removed: cc-resume LaunchAgent"
      fi
      ;;
    *)
      rr_units="$HOME/.config/systemd/user"
      if systemctl --user is-active --quiet cc-resume.service 2>/dev/null; then
        systemctl --user stop cc-resume.service >/dev/null 2>&1 || true
        info "stopped: cc-resume.service"
      fi
      if [ -e "$rr_units/cc-resume.service" ] || [ -L "$rr_units/cc-resume.service" ] ||
        [ -L "$rr_units/default.target.wants/cc-resume.service" ]; then
        systemctl --user disable cc-resume.service >/dev/null 2>&1 || true
        rm -f "$rr_units/cc-resume.service" "$rr_units/default.target.wants/cc-resume.service"
        systemctl --user daemon-reload >/dev/null 2>&1 || true
        info "removed: cc-resume.service"
      fi
      ;;
  esac

  for rr_link in "$HOME/.claude/hooks/stop-failure.sh" \
                 "$HOME/.local/bin/cc-resume" \
                 "$CONFIG_HOME/herdr/config.toml"; do
    [ -L "$rr_link" ] || continue
    case "$(readlink "$rr_link")" in
      */terminal/config/*)
        rm -f "$rr_link"
        info "removed: ${rr_link#"$HOME"/}"
        ;;
    esac
  done
  rmdir "$CONFIG_HOME/herdr" 2>/dev/null || true
  rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/cc-resume"

  if [ -x "$HOME/.local/bin/herdr" ]; then
    rm -f "$HOME/.local/bin/herdr"
    info "removed: .local/bin/herdr"
  fi

  rr_fzf="${XDG_DATA_HOME:-$HOME/.local/share}/fzf"
  if [ -d "$rr_fzf/.git" ] && [ ! -L "$HOME/.local/bin/fzf" ]; then
    rm -rf "$rr_fzf"
    info "removed: the old fzf clone"
  fi

  rr_settings="$HOME/.claude/settings.json"
  [ -f "$rr_settings" ] || return 0
  jq -e '[.. | .command? | strings | select(contains("stop-failure.sh"))]
         | length > 0' "$rr_settings" >/dev/null 2>&1 || return 0
  rr_tmp="$rr_settings.retire.$$"
  if jq '
      def strip($e):
        if .hooks[$e] == null then .
        else .hooks[$e] = [ .hooks[$e][]
               | .hooks = [ (.hooks // [])[]
                   | select(((.command // "") | contains("stop-failure.sh")) | not) ]
               | select((.hooks | length) > 0) ]
             | if (.hooks[$e] | length) == 0 then del(.hooks[$e]) else . end
        end;
      strip("StopFailure") | strip("Stop")
      | if .hooks == {} then del(.hooks) else . end
    ' "$rr_settings" >"$rr_tmp" 2>/dev/null; then
    mv -f "$rr_tmp" "$rr_settings"
    info "removed: cc-resume hooks from .claude/settings.json"
  else
    rm -f "$rr_tmp"
    warn "could not remove the cc-resume entries from ${rr_settings#"$HOME"/}"
  fi
}

install_claude() {
  if command -v claude >/dev/null 2>&1; then
    info "claude already installed ($(command -v claude))"
    return 0
  fi
  if ! command -v bash >/dev/null 2>&1; then
    warn "Claude Code's installer needs bash; skipping the CLI"
    return 0
  fi
  info "Installing Claude Code"
  mkdir -p "$HOME/.local/bin"
  cc_log=$(mktemp)
  cc_script=$(mktemp)
  if curl -fsSL https://claude.ai/install.sh -o "$cc_script" 2>"$cc_log" &&
    bash "$cc_script" >>"$cc_log" 2>&1; then
    rm -f "$cc_log" "$cc_script"
  else
    warn "Claude Code install failed — install it yourself and re-run:"
    if [ -s "$cc_log" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] && printf '    %s\n' "$line" >&2
      done <"$cc_log"
    fi
    rm -f "$cc_log" "$cc_script"
  fi
}

setup_windows() {
  grep -qi microsoft /proc/version 2>/dev/null || return 0
  if ! command -v powershell.exe >/dev/null 2>&1; then
    warn "WSL detected but powershell.exe is unavailable — skipping Windows font/terminal setup"
    return 0
  fi

  info "WSL detected — configuring JetBrainsMono Nerd Font + Windows Terminal on the host"

  ps_dir=$(dirname "$(command -v powershell.exe)")
  wintmp=$(cd "$ps_dir" && powershell.exe -NoProfile -Command "[Console]::Out.Write(\$env:TEMP)" 2>/dev/null || true)
  wintmp_u=""
  if [ -n "$wintmp" ]; then
    wintmp_u=$(wslpath -u "$wintmp" 2>/dev/null || true)
  fi
  if [ -z "$wintmp_u" ] || [ ! -d "$wintmp_u" ] || [ ! -w "$wintmp_u" ]; then
    warn "could not resolve a writable Windows temp dir — skipping Windows font/terminal setup"
    return 0
  fi

  ps1="$wintmp_u/dotfiles-wt-setup.$$.ps1"
  stf="$wintmp_u/dotfiles-wt-status.$$"
  : >"$stf"
  cat >"$ps1" <<'PS'
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$sp  = $env:DOTFILES_STATUS
$out = @()
$ok  = $true
try {
    $face  = 'JetBrainsMono Nerd Font'
    $size  = 11.5
    $scheme = 'Dark+'
    $glob  = 'JetBrainsMonoNerdFont*.ttf'
    $asset = 'JetBrainsMono.zip'

    $fontDirs = @("$env:WINDIR\Fonts", "$env:LOCALAPPDATA\Microsoft\Windows\Fonts")
    if (@(Get-ChildItem -Path $fontDirs -Filter $glob -ErrorAction SilentlyContinue).Count -gt 0) {
        $out += 'font: already installed'
    } else {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/ryanoasis/nerd-fonts/releases/latest' -Headers @{ 'User-Agent' = 'dotfiles' }
        $url = ($rel.assets | Where-Object { $_.name -eq $asset }).browser_download_url
        if (-not $url) { throw "could not find $asset in the latest nerd-fonts release" }
        $tmp = Join-Path $env:TEMP ('nf-jbm-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        $zip = Join-Path $tmp $asset
        Invoke-WebRequest -Uri $url -OutFile $zip
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $userFonts = "$env:LOCALAPPDATA\Microsoft\Windows\Fonts"
        New-Item -ItemType Directory -Force -Path $userFonts | Out-Null
        $reg = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
        foreach ($ttf in (Get-ChildItem -Path $tmp -Filter '*.ttf')) {
            $dest = Join-Path $userFonts $ttf.Name
            Copy-Item -Path $ttf.FullName -Destination $dest -Force
            New-ItemProperty -Path $reg -Name ($ttf.BaseName + ' (TrueType)') -Value $dest -PropertyType String -Force | Out-Null
        }
        Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
        $out += 'font: installed'
    }

    $candidates = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json",
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json",
        "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
    )
    $settings = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $settings) {
        $out += 'terminal: settings.json not found - skipped'
    } else {
        $json = Get-Content -Raw -Encoding UTF8 -Path $settings | ConvertFrom-Json
        $targets = @($json.profiles.list | Where-Object {
            $_.source -eq 'Microsoft.WSL' -or $_.source -eq 'Windows.Terminal.Wsl' -or $_.name -like '*Ubuntu*'
        })
        $scope = 'WSL profile(s)'
        if ($targets.Count -eq 0) { $targets = @($json.profiles.defaults); $scope = 'profiles.defaults' }

        $changed = $false
        foreach ($p in $targets) {
            if (-not $p) { continue }
            if (-not $p.PSObject.Properties['font']) {
                $p | Add-Member -NotePropertyName font -NotePropertyValue ([pscustomobject]@{})
            }
            if ($p.font.PSObject.Properties['face']) {
                if ($p.font.face -ne $face) { $p.font.face = $face; $changed = $true }
            } else {
                $p.font | Add-Member -NotePropertyName face -NotePropertyValue $face
                $changed = $true
            }
            if ($p.font.PSObject.Properties['size']) {
                if ($p.font.size -ne $size) { $p.font.size = $size; $changed = $true }
            } else {
                $p.font | Add-Member -NotePropertyName size -NotePropertyValue $size
                $changed = $true
            }
            if ($p.PSObject.Properties['colorScheme']) {
                if ($p.colorScheme -ne $scheme) { $p.colorScheme = $scheme; $changed = $true }
            } else {
                $p | Add-Member -NotePropertyName colorScheme -NotePropertyValue $scheme
                $changed = $true
            }
        }

        if (-not $changed) {
            $out += "terminal: profile already set on $scope"
        } else {
            $bak = $settings + '.bak.' + (Get-Date -Format 'yyyyMMddHHmmss')
            Copy-Item -Path $settings -Destination $bak -Force
            $ser = $json | ConvertTo-Json -Depth 32
            $ser = [regex]::Replace($ser, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
            [System.IO.File]::WriteAllText($settings, $ser, (New-Object System.Text.UTF8Encoding($false)))
            $out += "terminal: profile set on $scope (backup: $([System.IO.Path]::GetFileName($bak)))"
        }
    }
} catch {
    $out += "error: $($_.Exception.Message)"
    $ok = $false
}
if (-not [string]::IsNullOrEmpty($sp)) { Set-Content -Path $sp -Value $out -Encoding Ascii }
if (-not $ok) { exit 1 }
PS
  ps1_w=$(wslpath -w "$ps1")

  if ( cd "$ps_dir" && DOTFILES_STATUS="$stf" WSLENV="DOTFILES_STATUS/p${WSLENV:+:$WSLENV}" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$ps1_w" ) >/dev/null 2>&1
  then
    if [ -s "$stf" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] && info "  $line"
      done <"$stf"
    else
      info "  font + Windows Terminal profile configured"
    fi
  else
    warn "Windows-side setup did not complete cleanly:"
    if [ -s "$stf" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] && printf '    %s\n' "$line" >&2
      done <"$stf"
    fi
  fi
  rm -f "$stf" "$ps1"
}

essential_skills() {
  sed -e 's/#.*//' -e 's/[[:space:]]//g' "$1" | grep -v '^$' || true
}

link_skills() {
  skills_src="$REPO_ROOT/.claude/skills"
  skills_list="$skills_src/essential-skills.txt"
  [ -d "$skills_src" ] || return 0
  if [ ! -f "$skills_list" ]; then
    warn "essential-skills.txt not found; skipping skill links"
    return 0
  fi
  info "Linking essential Claude Code skills into ~/.claude/skills"
  essential_skills "$skills_list" | while IFS= read -r name; do
    skill="$skills_src/$name"
    if [ -d "$skill" ]; then
      link_file "$skill" "$HOME/.claude/skills/$name"
    else
      warn "  essential skill '$name' not found in $skills_src (skipping)"
    fi
  done
}

register_statusline() {
  sl_settings="$HOME/.claude/settings.json"
  sl_command="$HOME/.claude/statusline.sh"
  link_file "$CONFIG_DIR/claude/statusline.sh" "$sl_command"

  [ -s "$sl_settings" ] || printf '{}\n' >"$sl_settings"
  if ! jq -e 'type == "object"' "$sl_settings" >/dev/null 2>&1; then
    warn "${sl_settings#"$HOME"/} is not a valid JSON object — leaving it untouched"
    return 0
  fi

  sl_current=$(jq -r '.statusLine.command // empty' "$sl_settings")
  case "$sl_current" in
    "$sl_command")
      info "ok:     .claude/settings.json registers the status line"
      return 0
      ;;
    '' | */.claude/statusline.sh) ;;
    *)
      warn "keeping the existing statusLine in ${sl_settings#"$HOME"/}: $sl_current"
      return 0
      ;;
  esac

  sl_tmp="$sl_settings.statusline.$$"
  if cp -p "$sl_settings" "$sl_tmp" &&
    jq --arg command "$sl_command" \
      '.statusLine = {type: "command", command: $command}' "$sl_settings" >"$sl_tmp"; then
    mv -f "$sl_tmp" "$sl_settings"
    info "set:    statusLine in .claude/settings.json"
  else
    rm -f "$sl_tmp"
    warn "could not set statusLine in ${sl_settings#"$HOME"/}"
  fi
}

clone_kickstart() {
  nvim_cfg="$CONFIG_HOME/nvim"
  if [ -e "$nvim_cfg" ]; then
    info "nvim config present at ${nvim_cfg#"$HOME"/} — leaving it untouched"
    return 0
  fi
  info "Cloning kickstart.nvim into ${nvim_cfg#"$HOME"/}"
  git clone --quiet "$KICKSTART_URL" "$nvim_cfg" || warn "kickstart.nvim clone failed"
}

enable_learning_loop() {
  nvim_cfg="$CONFIG_HOME/nvim"
  if [ ! -d "$nvim_cfg" ]; then
    warn "no nvim config at ${nvim_cfg#"$HOME"/} — skipping learning loop"
    return 0
  fi
  info "Enabling the nvim learning loop"
  touch "$nvim_cfg/.learning-enabled"
}

claude_setup_steps() {
  case "${INSTALL_CLAUDE_CLI:-1}" in
    0 | n | N | no | NO | false | FALSE)
      info "Skipping the Claude Code CLI (INSTALL_CLAUDE_CLI=0)"
      ;;
    *) install_claude ;;
  esac
  link_skills
  register_statusline
  enable_learning_loop
}

setup_claude() {
  case "${INSTALL_CLAUDE:-ask}" in
    1 | y | Y | yes | YES | true | TRUE)
      claude_setup_steps
      ;;
    ask)
      if (exec </dev/tty) 2>/dev/null; then
        printf '\033[1;34m==>\033[0m Set up Claude Code (CLI + skills + status line + nvim learning loop)? [y/N] ' >/dev/tty
        read -r reply </dev/tty || reply=""
        case "$reply" in
          y | Y | yes | YES) claude_setup_steps ;;
        esac
      fi
      ;;
  esac
}

ensure_deps

if REPO_ROOT=$(find_repo_root); then
  info "Using existing checkout: $REPO_ROOT"
else
  clone_or_update "$REPO_URL" "$MANAGED_DIR"
  REPO_ROOT="$MANAGED_DIR"
fi
CONFIG_DIR="$REPO_ROOT/terminal/config"

platform
ensure_tool starship "$STARSHIP_VERSION"
ensure_tool fzf "$FZF_VERSION"
ensure_tool nvim "$NVIM_VERSION"

mkdir -p "$PLUGIN_DIR"
ensure_plugin https://github.com/zsh-users/zsh-autosuggestions \
  "$PLUGIN_DIR/zsh-autosuggestions" "$ZSH_AUTOSUGGESTIONS_REF"
ensure_plugin https://github.com/zsh-users/zsh-syntax-highlighting \
  "$PLUGIN_DIR/zsh-syntax-highlighting" "$ZSH_SYNTAX_HIGHLIGHTING_REF"

clone_kickstart

info "Linking config files"
link_file "$CONFIG_DIR/zshrc"                     "$HOME/.zshrc"
link_file "$CONFIG_DIR/starship.toml"             "$CONFIG_HOME/starship.toml"
link_file "$CONFIG_DIR/starship-fast.toml"        "$CONFIG_HOME/starship-fast.toml"
link_file "$CONFIG_DIR/zsh/cursor.zsh"            "$CONFIG_HOME/zsh/cursor.zsh"
link_file "$CONFIG_DIR/zsh/perf.zsh"              "$CONFIG_HOME/zsh/perf.zsh"
link_file "$CONFIG_DIR/zsh/completion.zsh"        "$CONFIG_HOME/zsh/completion.zsh"
link_file "$CONFIG_DIR/zsh/history-search.zsh"    "$CONFIG_HOME/zsh/history-search.zsh"
link_file "$CONFIG_DIR/zsh/async-prompt.zsh"      "$CONFIG_HOME/zsh/async-prompt.zsh"
link_file "$CONFIG_DIR/zsh/transient-prompt.zsh"  "$CONFIG_HOME/zsh/transient-prompt.zsh"

rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/"*-init.zsh*

ensure_skip_global_compinit

set_default_shell

setup_windows

setup_claude

remove_retired

info "Done. Restart your shell or run: exec zsh"
