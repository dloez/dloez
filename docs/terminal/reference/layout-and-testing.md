# Layout and testing

## Symlink map

`config/` mirrors `$HOME`. Each file is symlinked **individually** (never whole directories), so any unmanaged dotfile alongside them stays independent.

| Repo file | Symlinked to |
|-----------|--------------|
| `config/zshrc` | `~/.zshrc` |
| `config/starship.toml` | `~/.config/starship.toml` |
| `config/starship-fast.toml` | `~/.config/starship-fast.toml` |
| `config/zsh/cursor.zsh` | `~/.config/zsh/cursor.zsh` |
| `config/zsh/perf.zsh` | `~/.config/zsh/perf.zsh` |
| `config/zsh/completion.zsh` | `~/.config/zsh/completion.zsh` |
| `config/zsh/history-search.zsh` | `~/.config/zsh/history-search.zsh` |
| `config/zsh/async-prompt.zsh` | `~/.config/zsh/async-prompt.zsh` |
| `config/zsh/transient-prompt.zsh` | `~/.config/zsh/transient-prompt.zsh` |

`fzf` is not symlinked: the installer downloads its binary to `~/.local/bin/fzf` (alongside starship) and `zshrc` sources `fzf --zsh` at startup when the binary is present. See [Interactive features](interactive-features.md).

## Pinned versions

Every tool the shell loads is pinned at the top of `install.sh`. Each run compares what is installed against the pin and installs or replaces it only on a mismatch, so updating a machine is `git pull` in the checkout followed by `sh terminal/install.sh`.

| Pin | What | Installed to | Checked by |
|-----|------|--------------|------------|
| `STARSHIP_VERSION` | starship release | `~/.local/bin/starship` | `starship --version` |
| `FZF_VERSION` | fzf release | `~/.local/bin/fzf` | `fzf --version` |
| `NVIM_VERSION` | Neovim release | `~/.local/share/nvim-dist`, linked from `~/.local/bin/nvim` | `nvim --version` |
| `ZSH_AUTOSUGGESTIONS_REF` | commit SHA | `~/.local/share/zsh/plugins/zsh-autosuggestions` | `git rev-parse HEAD` |
| `ZSH_SYNTAX_HIGHLIGHTING_REF` | commit SHA | `~/.local/share/zsh/plugins/zsh-syntax-highlighting` | `git rev-parse HEAD` |

Releases come straight from each project's GitHub release assets (Linux and macOS, `x86_64` and `arm64`); no upstream install script runs. An exact match is required, so a pin can move a machine backwards as well as forwards. Only the copies in `~/.local/bin` count: a starship from Homebrew or apt elsewhere on `PATH` is ignored. [Renovate](../../general/reference/renovate.md) opens a pull request when a pin falls behind. To bump one by hand, edit the variable, re-run the installer and `verify.sh`, and re-check the instant paint when starship moves (see [Async prompt design](../explanation/async-prompt.md)).

Not pinned: Claude Code (it updates itself), the kickstart fork (cloned once, then yours), the Nerd Font on WSL (installed once if missing), and the system packages from `ensure_deps`.

`install.sh` also removes what the retired herdr and `cc-resume` layer left on a machine: the watcher's systemd unit or LaunchAgent, its symlinks, `~/.local/bin/herdr`, its state directory, and its hook entries in `~/.claude/settings.json`. The hook entries are matched on `stop-failure.sh`, so other hooks and settings are left alone.

`~/.zshenv` is the one managed file that is **appended to, not symlinked** — the installer adds `skip_global_compinit=1` to it (creating it if absent), preserving any existing content such as rustup's `. "$HOME/.cargo/env"`. It must be sourced before `/etc/zsh/zshrc`, which a symlink of a repo file could not guarantee without clobbering the user's own `~/.zshenv`. See [Startup performance](../explanation/startup-performance.md).

## Neovim + kickstart

As part of the default setup, the installer downloads the pinned Neovim release into `~/.local` (symlinking `~/.local/bin/nvim`) and clones the personal kickstart fork [`dloez/kickstart.nvim`](https://github.com/dloez/kickstart.nvim) into `~/.config/nvim` **only if that directory is absent** (an existing config is left untouched).

The fork carries the customizations directly, so nothing is layered in at install time. `init.lua` stays byte-for-byte upstream and changes live in `after/plugin/*.lua` (overrides) and `lua/custom/plugins/*.lua` (new plugins), so `git merge upstream/master` never conflicts. The keylogger (`plugin/learning.lua`) and journal template ship in the fork too, dormant until the learning loop is enabled (below).

## Claude Code setup (opt-in)

On request the installer wires up the Claude Code layer. This is **opt-in**: `install.sh` prompts once (reading from `/dev/tty`), or runs without prompting when `INSTALL_CLAUDE=1` is set; with no tty and no env var it is skipped. It covers four things, and grows as more Claude tooling is added:

- **Claude Code itself** — runs the official native installer (`https://claude.ai/install.sh`, which needs `bash`), skipped when `claude` is already on `PATH`. That installer manages `~/.local/bin/claude` as a symlink into `~/.local/share/claude/versions/` and auto-updates in the background. A failure here **warns and continues** rather than aborting the bootstrap, since the rest of the layer still works against a Claude Code installed by Homebrew or npm. Set `INSTALL_CLAUDE_CLI=0` to skip it — `test.sh` does, because the download is large and CI does not need it.
- **Skills** — symlinks each skill listed in `.claude/skills/essential-skills.txt` (one directory name per line) into `~/.claude/skills/<name>`, reusing the individual-symlink, back-up-on-conflict logic of the config files. Edit that list to change which skills are promoted system-wide. Because the links point back into the checkout, a `git pull` there updates them in place.
- **Status line** — symlinks `statusline.sh` and points `statusLine` in `~/.claude/settings.json` at it. It shows the model, the context used, the five-hour usage with its reset time, and the weekly usage. Claude Code sends the two usage figures only to Pro and Max subscribers, and only after a session's first response; a figure that is missing is left out. `settings.json` is edited with `jq` rather than symlinked because Claude Code writes to it. A `statusLine` of your own is kept, with a warning.
- **nvim learning loop** — creates the `~/.config/nvim/.learning-enabled` marker, which activates the keylogger + journal bootstrap that already ship in the nvim fork. `LEARNING.md` is the private, device-local journal (bootstrapped from `LEARNING.template.md` on first launch, git-ignored by the fork) and is never committed or synced.

| Repo path | Symlinked to |
|-----------|--------------|
| `.claude/skills/<name>` | `~/.claude/skills/<name>` |
| `terminal/config/claude/statusline.sh` | `~/.claude/statusline.sh` |

## Commands

Run from the repo root.

| Purpose | Command |
|---------|---------|
| Full container test | `sh terminal/test.sh` |
| Assert post-install state | `sh terminal/verify.sh [repo]` |
| Lint the shell scripts | `shellcheck --severity=warning terminal/install.sh terminal/test.sh terminal/verify.sh terminal/config/claude/statusline.sh` |
| Benchmark the prompt | `zsh terminal/benchmark.sh <label>` |

- **`test.sh`** runs `install.sh` in a clean `ubuntu:24.04` Docker container (the default run installs Neovim and clones the kickstart fork), then runs `verify.sh` against it, then repeats both with `INSTALL_CLAUDE=1 INSTALL_CLAUDE_CLI=0` to link the skills, set the status line and enable the learning loop without pulling Claude Code. Requires Docker. Accepts an optional image argument (defaults to `ubuntu:24.04`). It cannot cover the Claude Code download (skipped on purpose) or the macOS release assets; the macOS runner in CI covers the latter.
- **`verify.sh`** asserts deps present, starship, fzf and nvim at their pinned versions, both plugins at their pinned commits, herdr and `cc-resume` gone, the kickstart config and all symlinks in place, zsh is the default shell, `~/.zshenv` sets `skip_global_compinit`, the config sources cleanly, that the pure-zsh instant paint matches `starship-fast.toml` byte-for-byte across a directory matrix (so the async swap never jumps — see [Async prompt design](../explanation/async-prompt.md)), that the async hook skips a redundant background render when its inputs are unchanged (the held-Enter fork-flood guard — see [Async prompt design](../explanation/async-prompt.md)), and that a **second** `install.sh` run is idempotent (installs or updates none of the pinned tools). When `INSTALL_CLAUDE=1`, it also asserts the `~/.claude/skills/<name>` symlinks for each skill in `essential-skills.txt`, that `claude` is on `PATH` (unless `INSTALL_CLAUDE_CLI=0`), that the status line is linked, registered and renders, plus the learning plugin in the clone and the `.learning-enabled` marker. `[repo]` defaults to the parent of the script.
- **`benchmark.sh`** needs [hyperfine](https://github.com/sharkdp/hyperfine). Writes to `terminal/bench-results/<label>.md`, which is gitignored. It measures `home` and the repo itself by default; set `BENCH_REPO=/path/to/repo` to add a third (larger or language-heavy) repo to the render and module-timing runs. See [Async prompt design](../explanation/async-prompt.md) and [Startup performance](../explanation/startup-performance.md) for what it measures.

## CI

The `Test terminal install` GitHub workflow runs these on push (when `terminal/**` changes), daily, and on demand:

- **lint** — `shellcheck` on the three installer scripts and the status line.
- **ubuntu-test** — the container test.
- **macos-test** — `install.sh` + `verify.sh` on a `macos-latest` runner (schedule and manual only; macOS cannot run in a container).

See [CI reference](../../general/reference/ci.md).

---

Up: [Terminal](../index.md)
