# Async prompt design

## The problem

starship's stock `starship init zsh` re-runs the `starship` binary **synchronously** on every prompt draw. Inside a git repo that render is ~40ms — and 100ms+ on cold caches — because it shells out to git for branch and status. That delay blocks the shell: you cannot type until the prompt finishes drawing. On every single command, in every repo, it is felt.

Even a git-less "fast" config does not fix this on its own: rendering it still forks and execs the `starship` binary (~2ms warm, and it jitters badly under load — exactly when AI agents are hammering the box). p10k feels instant because its first paint forks **nothing** — it builds the prompt string in pure zsh. That is the bar.

## The approach: two paints

`config/zsh/async-prompt.zsh` replaces the stock init with a hook that paints the prompt twice:

1. **Instant first paint (pure zsh, zero forks).** The `precmd` hook builds `PROMPT` in zsh alone — no subprocess — reproducing starship's default `directory` and `character` modules: bold-cyan path with `~`/truncate-to-repo/read-only-lock, and a green/red `❯` (or `❮` in vi command mode). This lands in ~0.02ms, so the shell is typeable instantly.
2. **Background full render.** The same hook launches `starship prompt` with the full `starship.toml` in a child process, reading its output through a file-descriptor callback (`zle -F`). When the full render — git branch and status, plus language, docker, and cloud modules — is ready, it swaps into `PROMPT` and calls `zle reset-prompt`.

## Repainting from cache

A single starship render in a node repo is ~20ms (the `nodejs` version probe and `git_status` scan dominate, running concurrently). If the instant paint only ever showed the directory, that git/language context would visibly pop in on *every* prompt. So the hook keeps the last full render per `"$COLUMNS:$PWD"` in an in-memory associative array and repaints *that* on the instant paint. After the first visit to a directory, git and language context therefore appear with zero delay on every subsequent prompt; the background render then silently refreshes the cache. This is p10k's instant-prompt trick, minus disk persistence — so the pop-in happens at most once per directory per session, and the shown context can lag real git state by one render (~20ms) right after a state-changing command, exactly as p10k does.

The swap only fires when the full render actually differs from what is painted, avoiding a needless redraw. The redraw is bracketed with synchronized-output and cursor-hide escapes so the git and context info appear in place without flicker. There is no right-prompt render: `starship.toml` sets no `right_format`, so `RPROMPT` is always empty and rendering it was a wasted process spawn.

## Skipping redundant renders

Launching the background render on *every* prompt is the wrong default. Holding Enter on an empty line fires `precmd` dozens of times a second, and each fire used to spawn a fresh `starship prompt` — which itself shells out to `git`. The previous in-flight render was torn down (its fd closed → `SIGPIPE`) before it could finish, so the shell spent its time forking and killing starship + git processes and re-registering `zle -F` callbacks instead of reading input. Keys queued; the prompt stuttered. Measured: N empty Enters spawned N+2 starship processes, linearly.

The hook therefore skips the fork when it would be pointless. It builds a signature from the render inputs — the full starship flag set (terminal width, keymap, exit status, pipestatus, command duration, jobs) plus `$PWD` — and, when that signature matches the last launched render *and* a cached line already exists for the directory, it paints from cache and returns without forking. An empty Enter fires no `preexec`, so starship's own `precmd` leaves duration and status unset: the signature is byte-identical every time, and holding Enter now spawns a constant **2** starship processes instead of one per keystroke. Any real command changes the duration (or status, or `$PWD`), so the signature differs and a fresh render always fires — git and language context stay current after actual work.

The one thing this trades away: git state that changes *without* a command running (an edit made in another window) is not repainted until the next real command, since empty Enters no longer re-render. This is the same one-render lag the in-memory cache already carries, and it self-corrects on any command. Keeping the signature in step with the flags matters — a new starship flag that affects the first prompt line must be added to the flag set (in `_async_prompt_flags`) so the signature invalidates when that input changes.

## Why the paint must match — and how that is enforced

The full render swaps in *over* the instant paint, so the instant paint's directory and character must be **byte-identical** to what starship produces; otherwise text shifts on screen and the prompt visibly jumps. `starship-fast.toml` (format `$directory$line_break$character`) is the spec for that: it renders exactly the directory + character portion of `starship.toml`, and the pure-zsh paint must reproduce it.

Rather than trust that by discipline, `terminal/verify.sh` asserts it: it builds the pure-zsh paint and compares it byte-for-byte against `starship-fast.toml` across a directory matrix (home, repo root, deep-in-repo, read-only, `/`) for both success and error status. Drift therefore fails a check instead of silently making the prompt jump. Keep `starship.toml`, `starship-fast.toml`, and the pure-zsh paint mutually consistent whenever any of the three changes. The paint tracks the bytes of the starship release pinned in `install.sh` (`STARSHIP_VERSION`), so bumping that pin means re-running `verify.sh` **as a non-root user**: only then are `/`, `/etc` and `/usr/share` read-only and the lock exercised. Starship can change its output bytes without changing what the terminal shows: 1.28.0 merges adjacent `%{…%}` escape groups, so the read-only lock became `%{\e[0m\e[31m%}🔒` where it had been `%{\e[0m%}%{\e[31m%}🔒`. Only the macOS CI job reaches the lock case, because the Ubuntu container runs as root and every directory is writable to it.

## Measuring it

`benchmark.sh` quantifies the win (requires [hyperfine](https://github.com/sharkdp/hyperfine)). It measures, per directory:

- full `starship prompt` render time (the background cost),
- the pure-zsh instant-paint time (the first-paint cost, run in-process),
- per-module starship timings,
- interactive shell startup (`zsh -i -c exit`),
- keystroke overhead through syntax-highlighting + autosuggestions.

Results land in `terminal/bench-results/<label>.md` (gitignored). See [Layout and testing](../reference/layout-and-testing.md) for the exact command.

---

Up: [Terminal](../index.md)
