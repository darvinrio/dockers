# SPEC — opencode sandbox

- What: Alpine container running opencode + pi + Antigravity (`agy`) agents, gh/git, Rust, bun, uv,
  Laravel CLI, Worktrunk (`wt`), agent-browser/Chromium, dropbear SSH — as user `sudeep` (uid 1000)
- Companion docs: `../COMMANDS.md` (operations), `../SANDBOXING.md` (threats/controls)

## Flows

### Build (`Dockerfile`)
1. Pinned base `alpine:3.25@sha256:694479…`; `apk upgrade` + install packages
2. Build fails if removed eMudhra roots reappear (system bundle check) or if
   opencode/Bun/uv/Node/pi are below patched floors (embedded trust stores)
3. Installers (all via `retry 3 <label> "<cmd>"`, latest-at-build except Laravel
   tag-pinned `v0.5.2`): opencode (V2 channel only), pi (→ `/opt/pi`, off-volume),
   agent-browser (linux-musl binary → distro chromium), worktrunk (`wt` linux-musl
   binary), antigravity (`agy` glibc release via manifest + sha512, using Debian
   glibc runtime copied from the `glibc` build stage), bun, uv, rustup (musl host,
   minimal + clippy/rustfmt), Laravel CLI (cargo from git tag)
4. Global configs baked in: opencode MCP (`opencode.global.json`), pi MCP
   (`pi.mcp.json`), Worktrunk plugins for opencode/pi/antigravity (`wt config
   plugins … install`; OpenCode in `~/.config/opencode`, pi/agy staged under
   `/opt/pi/` + `/opt/antigravity/`, re-applied at start), bash `wt` wrapper
   (`~/.bashrc` + `~/.bash_profile`); pi keybindings staged at `/opt/pi/` (re-applied at start)
5. Tools symlinked into `/usr/local/bin` (login shells reset `PATH`)

### Start (`sandbox-entry`, container CMD)
1. Copy pi keybindings → `~/.pi/agent/` and staged Worktrunk plugins →
   `~/.pi/agent/extensions/` and `~/.gemini/config/plugins/` (volumes mask image copies; re-apply)
2. Generate dropbear host key if missing (`ssh_keys` volume persists it); start dropbear :2222, key-only
3. Source `/usr/local/lib/gh-bash-env.sh` → exports `GH_TOKEN` from `/run/secrets/github_pat`
4. If `OPENCODE_SERVE=1` and nothing listening on :4096: set optional password
   (`OPENCODE_PASSWORD`), hostname `0.0.0.0`, port 4096, start shared service
5. TTY → interactive bash; no TTY (`up -d`) → `sleep infinity` keeper

### Shells & secrets
| Shell type | `GH_TOKEN` source |
|---|---|
| Interactive (entry `exec bash`) | `sandbox-entry` sourcing `gh-bash-env.sh` |
| Non-interactive bash (agent tools, `exec bash -c`) | `BASH_ENV=/usr/local/lib/gh-bash-env.sh` (daemon filters env, path survives) |
| `docker compose exec` interactive | Neither — per-command `GH_TOKEN=$(cat /run/secrets/github_pat) gh ...` |

- Plain `git` never uses `GH_TOKEN`: `gh-askpass` reads the same secret on demand
- Secrets are compose secrets (tmpfs, 0400, uid 1000): `github_pat`, `authorized_keys`
- Git identity single source: image `git config --system` (`sudeep` / `yohermesbot@gmail.com`)

### Persistence (named volumes, VM ext4 — never host bind mounts)
- `work` → `/workspace` (projects) · `ssh_keys` → `~/.ssh`
- `opencode_data` / `opencode_state` → opencode sessions, DB, logins, history
- `pi_data` → `~/.pi` (pi sessions/auth/config; release itself stays in image at `/opt/pi`)
- `antigravity_data` → `~/.gemini` (agy auth/settings/conversations; binary stays in image at `~/.local/bin/agy`)

## Invariants
- Ports published on `127.0.0.1` only; container listener binds `0.0.0.0` (Docker forwards to eth0)
- `cap_drop: ALL`, `no-new-privileges`, 4 GB / 2 CPU / 256 pids, log rotation
- No host bind mounts — host↔container transfer only via `sandbox-cp` (tar over exec)
- Worktrunk worktrees default to repo siblings, so they stay in the `work` volume; `wt` shell wrapper is interactive/login only (agent tool shells use raw binary + `--no-cd`)
- Rebuild with `--no-cache` to float tool versions; Laravel CLI + base digest move only by deliberate edit

## File map
| File | Role |
|---|---|
| `Dockerfile` | Image build; comments = load-bearing "why" only |
| `docker-compose.yaml` | Service, volumes, secrets, limits, ports |
| `retry` | Shared installer retry helper (3 attempts, 5s backoff) |
| `sandbox-entry` | Start-up sequence above |
| `gh-bash-env.sh` | `GH_TOKEN` export for non-interactive bash (`BASH_ENV`) |
| `gh-askpass` | Git credential askpass reading `github_pat` |
| `sandbox-cp` | Host↔`/workspace` tar streaming |
| `opencode.global.json` / `pi.mcp.json` | agent-browser MCP registration (per-agent formats) |
| `pi.keybindings.json` | pi keybindings, staged outside the volume |
