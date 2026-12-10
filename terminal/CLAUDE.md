# terminal/

**MANDATORY** rules when working in `terminal/`.

## Shared rules (deferred up)

- Checks & verification — see root CLAUDE.md → "Checks & Verification".
- Commits & PRs — see root CLAUDE.md → "Commit & PR Conventions".

## Terminal-specific rules

- `install.sh` must stay **POSIX sh** (`#!/usr/bin/env sh`, `set -eu`), remain **idempotent** (safe to re-run), and stay **shellcheck-clean** at `--severity=warning`.
- After changing any of `install.sh`, `verify.sh`, or `test.sh`, re-run the container test and shellcheck (commands in Checks & verification above) before committing.
- Config files under `config/` are symlinked **individually**, never as whole directories. When adding a config file, add its `link_file` line in `install.sh` and its symlink assertion in `verify.sh`.
- **Tool versions are pinned** at the top of `install.sh` (`STARSHIP_VERSION`, `FZF_VERSION`, `NVIM_VERSION`, `ZSH_*_REF`). Every run compares the installed copy against its pin and installs or replaces it on any mismatch; never go back to "skip if already installed" or to fetching `latest`. `verify.sh` reads the pins out of `install.sh` with `sed -n 's/^NAME=//p'`, so keep each one a bare `NAME=value` line. Add any new tool the shell loads the same way: a pin, an `ensure_tool`/`ensure_plugin` call, and a `verify.sh` assertion. See [docs/terminal/reference/layout-and-testing.md](../docs/terminal/reference/layout-and-testing.md#pinned-versions).
- **Bumping `STARSHIP_VERSION` means re-running `verify.sh` as a non-root user.** Starship can change its output bytes between releases (1.28.0 did), and only a non-root run reaches the read-only lock case; the Ubuntu container runs as root. The macOS CI job is the automated non-root coverage, and it runs only on schedule or manual dispatch.
- **`remove_retired` cleans up after the removed herdr and `cc-resume` layer** on machines that ran an older installer. It must stay idempotent and must only remove what that layer created: symlinks pointing into `terminal/config/`, the `cc-resume` unit or LaunchAgent, `~/.local/bin/herdr`, and `settings.json` hooks containing `stop-failure.sh`. The status line came from that layer but is managed again, so `remove_retired` must not touch it.
- `~/.claude/settings.json` is edited with `jq`, never symlinked, because Claude Code writes to it. `register_statusline` must stay idempotent and must never replace a foreign `statusLine` or change any other key.
- `config/claude/statusline.sh` follows the same rules as `install.sh`: POSIX sh and shellcheck-clean. A new script there goes in both the CI lint step and the root `CLAUDE.md` lint command.
- The Claude Code download cannot be reached by CI (`test.sh` sets `INSTALL_CLAUDE_CLI=0` on purpose); test it by hand when you touch it.
- `~/.zshenv` is the **one** managed file that is appended to, not symlinked (other tools like rustup own it too). `install.sh`'s `ensure_skip_global_compinit` idempotently appends `skip_global_compinit=1` there; `verify.sh` asserts it. That line is what lets `completion.zsh`'s `compinit -C` fast path actually pay off — do not remove it. See [docs/terminal/explanation/startup-performance.md](../docs/terminal/explanation/startup-performance.md).
- Never touch zsh's `${commands[...]}` / `${+commands[...]}` in the `zshrc` startup path — the first access rehashes the whole `PATH`, which on WSL means statting `/mnt/c` over 9p (~38ms). Use `command -v` for a lazy single-command check.
- Generated init caches (`~/.cache/zsh/*-init.zsh`) are invalidated by `install.sh` (it deletes them each run). Plugin `.zwc` files self-heal on mtime via `_zsource`. If you add another `_zsource_gen` cache, make sure `install.sh` clears it.
- The async prompt skips its background render when the render **signature** (the `starship prompt` flag set plus `$PWD`) is unchanged. Any new starship flag that affects the first prompt line must be added to `_async_prompt_flags` so the signature invalidates correctly.
- Any interactive prompt in `install.sh` must read from `/dev/tty` — probe with `(exec </dev/tty) 2>/dev/null`, default to "no", and never block. The installer is run piped (`curl | sh`, and the container test with no tty), so `read` from stdin would consume the script or hang. Never probe the tty with a special built-in like `:` — a redirection failure on a special built-in makes non-interactive `dash` exit the whole script.
- Keep `starship.toml`, `starship-fast.toml`, and the pure-zsh instant paint in `config/zsh/async-prompt.zsh` **mutually in sync** — the full `starship.toml` render swaps in over the pure-zsh paint, and `starship-fast.toml` is the spec the paint must reproduce, so a mismatch makes the prompt jump. `verify.sh` asserts the paint matches `starship-fast.toml` byte-for-byte; run it after touching any of the three.

## Documentation → see docs/terminal/

- [Overview](../docs/terminal/index.md)
- [Bootstrap a machine](../docs/terminal/how-to/bootstrap-machine.md)
- [Async prompt design](../docs/terminal/explanation/async-prompt.md)
- [WSL host setup](../docs/terminal/explanation/wsl-host-setup.md)
- [Interactive features](../docs/terminal/reference/interactive-features.md)
- [Layout and testing](../docs/terminal/reference/layout-and-testing.md)
