# AGENTS.md

## Repo structure

- `setup.sh` — single-file modular bootstrap (1475 lines, 29 modules)
- `README.md` — usage docs

No tests, no CI, no build step. All changes go into `setup.sh`.

## Architecture

Two-phase dispatch via `main()`:
- **Root phase** (10 modules): runs as root inline
- **User phase** (19 modules): hands off via `sudo -u yan` with a staged copy of the script in `/tmp`

Module catalog is ordered — execution order matches catalog order regardless of selection order.

## Key gotchas

- **Never use `bash <(curl ...)` process substitution** — `$0` becomes `/dev/fd/63` and phase 2's `cp "$0"` fails silently. Download to a file first (`curl -fsSL ... -o /tmp/setup.sh`).
- **`sudo -u` does NOT use `-E`** — only `DOTFILES_TOKEN` is forwarded via `env`. Root's `HOME` is not leaked to the user phase.
- **User-phase modules** run without a user D-Bus session after `sudo` handoff. `mod_syncthing` sets `XDG_RUNTIME_DIR` explicitly for `systemctl --user`.
- **GitHub API rate limit** — `github_latest_asset_url()` hits the unauthenticated API (60 req/hr). A full run makes 5 calls. Set `GITHUB_TOKEN` to raise the limit.
- **`mod_vnstat`** warns if `telebash` wasn't selected in the same run (cron needs it).
- **`mod_telebash`** and `ensure_local_bin()` both write `/etc/profile.d/yan-local-bin.sh` and `/etc/zsh/zprofile`.
- **`mod_cli_tools`** symlinks `fdfind` → `fd` in `~/.local/bin` (Debian names it fdfind).
- **`mod_node`** bootstraps via apt Node.js, then removes the apt packages after `n lts`.
- **`mod_tui_tools`** handles helix manually (binary is `hx`, needs `runtime/` dir).
- **`mod_agent_memory`** prefers SSH (`git@github.com`), falls back to `DOTFILES_TOKEN` HTTPS, else warns and returns 0 instead of aborting.
- **`mod_refs`** and **`mod_project_status`** soft-skip (return 0) when the dotfiles output (`~/refs/sync.sh`, `~/.local/bin/sync-project-status`) is missing.
- **`mod_ccusage`** sets `XDG_RUNTIME_DIR` like `mod_syncthing`, uses `sudo npm` only if `/usr/local/lib/node_modules` is not writable, and enables the ai-usage timers only if their unit files exist (dotfiles).
- **`mod_gui`** (root, opt-in only) installs Openbox + xrdp (localhost-only `port=tcp://.:3389` in `/etc/xrdp/xrdp.ini`) + Chrome, with Claude Desktop only if `WITH_CLAUDE_DESKTOP=1`. It is **excluded from `all`** — both `all` paths filter it out (`main()` for the literal argument, `interactive_select()` for the checklist `all`), not in `all_module_names()` (which `interactive_select()` indexes for checklist numbering, so explicit number selection still runs `gui`). It soft-skips with a warning on non-amd64 (no Chrome ARM build) and if `yan` doesn't exist yet, warns (but doesn't block) if `yan` has no usable Linux password (`passwd -S` field 2 is `L`/`NP` — the common case, since `mod_user` uses `--disabled-password`), and has **no swap step** (that would duplicate `mod_swap`'s 2G swap — deliberate).

## Conventions

- All modules are **idempotent** — guard with `command -v`, file/dir existence, or `grep -qF` before acting.
- User-phase helpers: `ensure_local_bin`, `release_arch_pattern`, `github_latest_asset_url`, `install_github_binary`.
- Module names use hyphens in the catalog, function names use underscores (`mod_name` → `mod_name` transforms inside phase2 dispatch).
