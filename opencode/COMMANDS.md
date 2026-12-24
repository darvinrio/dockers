# COMMANDS.md — opencode sandbox quick reference

Dockerized dev sandbox: Alpine + git + opencode CLI + pi CLI + Antigravity CLI (`agy`) + Node.js + bun + uv + Rust (rustup stable, musl) + Laravel CLI (Rust apps, built from source) + Worktrunk (`wt`, git worktrees) + agent-browser (headless Chromium) + dropbear SSH (key-only, port 2222). Container user `sudeep`, work volume at `/workspace`, GitHub PAT at `/run/secrets/github_pat`. Chat history lives in named volumes, so it survives rebuilds. Rationale/threat depth: see `SANDBOXING.md`.

## Build & run

```sh
docker compose build --pull --no-cache   # build image (latest opencode, pi, antigravity, bun, uv, Rust, Worktrunk, agent-browser; Laravel CLI tag-pinned)
docker compose up -d                     # start persistent container (SSH daemon host)
docker compose down                      # stop & remove container (volumes survive)
```

A plain `docker compose build` reuses cached layers, keeping whatever was current when first built — use `--no-cache` to fetch newer opencode/pi/antigravity/bun/uv/Rust/Worktrunk/agent-browser. `--pull` alone does nothing: the base image is digest-pinned (`alpine:3.25`). Exception: Laravel CLI is built from source at pinned tag `v0.5.2`, so `--no-cache` rebuilds that same tag — bump `--tag` in the Dockerfile to upgrade it. The digest itself needs a deliberate bump when Alpine cuts a new image (see Updating).

## Shells inside the container

```sh
docker compose run --rm sudeep-agent               # ephemeral interactive bash (opencode TUI works)
docker compose exec sudeep-agent bash              # extra shell in the running (up -d) container
docker compose run --rm sudeep-agent opencode --version
```

## Persistent chat history

All agents keep state in named volumes, so sessions/snapshots/logins survive `down`, `up --force-recreate` and rebuilds (but not `down -v` / `docker volume rm`).

| Volume | Container path | Holds |
|--------|----------------|-------|
| `opencode_opencode_data` | `~/.local/share/opencode` | `opencode.db` (sessions/messages/credentials), `storage/`, `snapshot/`, `tool-output/`, `shell/`, `log/` |
| `opencode_opencode_state` | `~/.local/state/opencode` | prompt/up-arrow history, last model, TUI tabs, frecency, lock/heartbeat dirs |
| `opencode_pi_data` | `~/.pi` | pi agent dir: session JSONL, `settings.json`, `mcp.json`, `auth.json` (provider credentials), package installs |
| `opencode_antigravity_data` | `~/.gemini` | agy auth token, `settings.json`, `hooks.json`, `mcp_config.json`, conversations/brain, plugins |

Still ephemeral (rebuilt from image): `~/.config/opencode` (incl. `opencode.global.json`), `~/.opencode/bin`, `~/.local/bin`, `~/.cache/opencode`. Edit config in this repo and rebuild.

Back up each history volume:

```sh
docker run --rm -v opencode_opencode_data:/data -v "$PWD:/backup" alpine:3.25 \
  tar czf /backup/opencode-data-$(date +%F).tgz -C /data .
docker run --rm -v opencode_opencode_state:/data -v "$PWD:/backup" alpine:3.25 \
  tar czf /backup/opencode-state-$(date +%F).tgz -C /data .
docker run --rm -v opencode_pi_data:/data -v "$PWD:/backup" alpine:3.25 \
  tar czf /backup/pi-data-$(date +%F).tgz -C /data .
docker run --rm -v opencode_antigravity_data:/data -v "$PWD:/backup" alpine:3.25 \
  tar czf /backup/antigravity-data-$(date +%F).tgz -C /data .
```

Reset one agent without touching the other:

```sh
docker compose down
docker volume rm opencode_opencode_data opencode_opencode_state   # or opencode_pi_data / opencode_antigravity_data
docker compose up -d
```

- Volumes are **sensitive**: all are readable by the agent (transcripts can contain code, tokens, PII); opencode credentials are in `opencode.db`, pi's in `~/.pi/agent/auth.json`, agy's in `~/.gemini/antigravity-cli/antigravity-oauth-token`.
- Named volumes, not host bind mounts: SQLite locking/fsync against VirtioFS is slow and error-prone. Docker initializes a new volume from the image path; the Dockerfile pre-creates the four paths owned by `sudeep` so the volume root is writable.
- `docker compose down -v` wipes the `work` volume too — do not use it casually.
- pi itself is **not** on a volume: the release lives in `/opt/pi/agent` in the image layer, so `--no-cache` upgrades it; a volume at `~/.pi` would mask a freshly baked version. Upgrading from omp: `opencode_omp_data` is orphaned and unreadable by pi — `docker volume rm opencode_omp_data`.

## SSH access (from the Mac)

```sh
ssh -p 2222 -i ~/.ssh/opencode_container sudeep@localhost
ssh opencode   # with the ~/.ssh/config entry below
```

`~/.ssh/config`:

```
Host opencode
    HostName localhost
    Port 2222
    User sudeep
    IdentityFile ~/.ssh/opencode_container
    IdentitiesOnly yes
```

Passphrase: typed on each connect (or `ssh-add --apple-use-keychain ~/.ssh/opencode_container` once).

## Zed remote

1. `ctrl-cmd-shift-O` (Remote Projects) → Connect New Server
2. Enter: `ssh opencode`  (or `ssh sudeep@localhost -p 2222`)
3. Open `/workspace/<project>` — Zed installs its server into `~/.zed_server` in the container
4. Zed's terminal runs inside the container → `opencode` there (CLI shortcut: `zed ssh://opencode/workspace/<project>`)

## opencode CLI (inside container)

```sh
opencode                 # TUI in a project dir
opencode --version
opencode serve           # foreground HTTP server (alternative to the shared service on port 4096, see Web UI)
```

### Two install channels — don't mix them

| URL | Line | Notes |
|-----|------|-------|
| `https://opencode.ai/v2/install` | V2 | What this image uses |
| `https://opencode.ai/install` | V1 | **Downgrade trap** — resolves to 1.x |

Pointing the Dockerfile at the bare `opencode.ai/install` URL silently replaces V2 with V1 (`opencode.ai/install` is the V1 channel). If `opencode --version` reports `1.x`, check the install URL in `Dockerfile`.

## pi CLI (inside container)

pi is installed from its official installer (`https://pi.dev/install.sh`); it is a Node.js program (image ships Alpine `nodejs` + `npm`), shares `/workspace` and the PAT, and is unpinned (see Build & run for `--no-cache`).

```sh
pi                       # TUI in a project dir
pi -c                    # continue the most recent session for this directory
pi -r                    # pick a session to resume
pi --version
pi -p "summarize this repo"   # print mode, one-off, no TUI
pi mcp list              # check MCP servers (agent-browser)
pi update                # WILL FAIL: the release is root-owned in /opt/pi — rebuild instead
```

Sessions, `settings.json`, `mcp.json`, `auth.json` live in `~/.pi/agent/` (persisted by `pi_data`); log in with `/login` in the TUI, `/mcp` inspects/reloads MCP servers, `/reload` re-reads config. Release is off-volume in `/opt/pi/agent` (see Persistent chat history), so upgrades are rebuilds and `pi update` fails. Worktrunk extension is staged at `/opt/pi/worktrunk.ts` and re-applied to `~/.pi/agent/extensions/worktrunk.ts` on start (volume masks image copy).

## Antigravity CLI (`agy`, inside container)

Google Antigravity CLI; OAuth login required (no API-key path). Upstream ships glibc-only Linux builds and its installer rejects Alpine/musl — the Dockerfile copies Debian's glibc runtime from the `glibc` build stage (separate `/lib/*-linux-gnu` + loader, musl untouched) and verifies the release tarball's sha512 from upstream's manifest.

```sh
agy --version
agy login --no-browser      # prints Google OAuth URL; paste the code back (better for SSH)
agy login --status
agy                         # TUI in a project dir
agy --print "summarize this repo"
agy models                  # list model ids for --model
agy mcp list                # list MCP servers
```

- State lives in `~/.gemini/` (persisted by `antigravity_data`): `antigravity-cli/settings.json`, `antigravity-cli/antigravity-oauth-token`, conversation DBs, `config/mcp_config.json`, hooks/plugins. Delete the volume to reset; back it up like the other history volumes above.
- Binary is in the image layer (`~/.local/bin/agy`, symlinked to `/usr/local/bin/agy`); `--no-cache` rebuilds upgrade it. Upstream auto-update/`agy update` may update the binary in the container until recreate — rebuild for a baked upgrade.
- Shared `AGENTS.md`/`GEMINI.md`, MCP servers, plugins and hooks are configured in `~/.gemini/config/` inside the volume (`agy mcp add ...`). Plugin secrets fall back to `~/.config/antigravity/plugin-secrets.json` (image layer, not persisted) — re-authorize after recreate if used.
- Worktrunk plugin is preinstalled (`~/.gemini/config/plugins/worktrunk/` — activity hooks + skills); staged at `/opt/antigravity/worktrunk` and re-applied on start because the `~/.gemini` volume masks image copies. Rebuild to upgrade it.
- Chrome/browser: alpine chromium is installed for agent-browser; `agy` browser tools may need their own setup (not wired like agent-browser's MCP).

## agent-browser (headless browsing, inside container)

Native Rust CLI driving Alpine's `chromium` over CDP. Registered as MCP tools in opencode's global config (`opencode.global.json` → `~/.config/opencode/opencode.json`) and pi's user config (`pi.mcp.json` → `~/.pi/agent/mcp.json`) — so every project gets browser tools (snapshot / click / fill / screenshot / …) — and also usable as a CLI by hand.

```sh
agent-browser --version
agent-browser open https://example.com      # navigate
agent-browser snapshot -i                   # accessibility tree + @refs (best for agents)
agent-browser click @e2
agent-browser screenshot /workspace/shot.png
agent-browser close
```

Typical loop: `open` → `snapshot -i` → act on `@refs` → re-snapshot.

How it is wired:

- Native musl binary (`agent-browser-linux-musl-{arm64,x64}`), not the npm `#!/usr/bin/env node` shim — no runtime deps, and what the MCP config points at.
- Alpine's `chromium` package via `AGENT_BROWSER_EXECUTABLE_PATH=/usr/bin/chromium-browser` — `agent-browser install` fetches Chrome for Testing, which is glibc-only and cannot run on musl.
- `AGENT_BROWSER_ARGS=--no-sandbox,--disable-dev-shm-usage,--disable-gpu` — `--no-sandbox` required because chromium's sandbox needs namespace syscalls blocked by `cap_drop: ALL` + `no-new-privileges` (else it dies with `Failed to move to new namespace`). Override per call with `agent-browser --args "..." <cmd>`.

Fonts: only DejaVu + Liberation installed; **CJK renders as tofu boxes** in screenshots (text extraction via DOM is unaffected) — add a font package and rebuild if needed.

### Check the MCP wiring

```sh
pi mcp list
# agent-browser: connected, N tools

opencode api get /api/mcp
# {"location":{"directory":"..."},"data":[{"name":"agent-browser","status":{"status":"connected"}}]}
```

`pi mcp list` exits 1 if an enabled server fails to connect, so it works as a script check. Opencode gotchas: the first call after a fresh `up -d` can race the handshake and return empty — re-run it; `opencode mcp list` misleadingly reports "No MCP servers configured" even when connected (quirk since 2.0.26) — use `/api/mcp` above or the log line `mcp connected server=agent-browser tools=29`. To change server config, edit `opencode.global.json` / `pi.mcp.json` here and rebuild; a project can override via its own `opencode.json` / `.pi/mcp.json` (pi: trusted projects only), and inside pi `/mcp` or `pi mcp add agent-browser -- agent-browser mcp` can add/disable/reload without a rebuild.

## bun & uv (inside container)

```sh
bun --version && uv --version     # both symlinked into /usr/local/bin
```

Unpinned — see Build & run (`--no-cache` to pick up new releases; Laravel CLI is the pinned exception).

## Rust (cargo/rustc via rustup, inside container)

```sh
cargo --version && rustc --version     # also clippy + rustfmt; all symlinked into /usr/local/bin
cargo new demo && cd demo
cargo test
cargo clippy -- -D warnings
cargo fmt
cargo run
```

- rustup installs latest **stable** for the musl host (`aarch64-`/`x86_64-unknown-linux-musl`, explicit — a glibc triple cannot run on Alpine), minimal profile + `clippy`/`rustfmt`; `build-base` + `pkgconf` cover crates whose build scripts invoke `cc` or probe system libraries.
- Binaries are Linux/musl: they run in this container (or on Linux), **not on macOS** — copying one out via `sandbox-cp` does not make it a Mac binary.
- A project's `rust-toolchain.toml` is honored (proxy downloads into `~/.rustup` on first use); `~/.rustup`/`~/.cargo` are in the image layer, not volumes, so they reset on rebuild/recreate. In-container `rustup update`/`component add`/`target add` work but are lost on recreate — bake permanent changes (e.g. `rust-analyzer` for Zed, not currently installed) into the Dockerfile. `target/` is in the `work` volume, so incremental builds persist (and volume backups include build artifacts).
- `build.jobs = 2` in `~/.cargo/config.toml`: `nproc` reports host CPUs despite the `cpus: 2` quota, and uncapped parallel `rustc` risks the 4 GB limit (override per project with `.cargo/config.toml` or `CARGO_BUILD_JOBS`).
- Scope is pure-Rust: crates needing native libs (openssl, clang/bindgen, cmake, …) require more `apk` packages plus a rebuild.

## Laravel CLI (Rust apps, inside container)

Rust-only scope (`laravel <command>` ≈ `php artisan <command>`; PHP/Go toolchains are not installed). Prerequisites for Rust apps (Rust ≥ 1.99, Node/npm, git, `build-base`) are met; smoke-tested with `laravel new laravel-smoke --rust` + `laravel list`.

```sh
laravel --version            # Laravel CLI 0.5.2 (symlinked into /usr/local/bin)
laravel new example-app --rust
cd example-app
laravel list                 # smoke-tested: builds, then lists commands
laravel route:list
laravel migrate              # needs a database — see caveat below
laravel dev                  # npm run dev; serves on :8000 (not published yet)
```

- **Pinned, built from source:** upstream's installer (`curl -fsSL https://laravel.com/install.sh | sh`) ships glibc/x86_64-musl but **no aarch64-musl build**, so it fails here; the Dockerfile runs `cargo install --git https://github.com/laravel/cli.git --tag v0.5.2` after Rust, landing in `~/.laravel/bin` and symlinking into `/usr/local/bin`. `~/.laravel` is not a volume: plain build reuses the cached layer, `--no-cache` rebuilds the same tag (~1–2 min).
- **Do not accept its self-update prompt:** `laravel new` offers an interactive update that re-runs the upstream installer above, which cannot install here, so it fails — decline it (non-interactive mode just prints a notice). Upgrades are a `--tag` bump in the Dockerfile plus a rebuild, same rule as pi's `pi update`.
- **DB caveat & port:** the skeleton's `.env` defaults to Postgres (`postgres://postgres@127.0.0.1/laravel`) and Redis (`127.0.0.1:6379`), neither of which runs in the sandbox, so `laravel migrate` (and DB-backed `laravel dev`) fail with `couldn't connect to database 'postgres' at '127.0.0.1:5432': Connection refused` — swap to SQLite (Cargo feature + `DB_CONNECTION`/`DATABASE_URL`) or add a database service. Apps serve on `:8000` (`APP_URL=http://localhost:8000`), which compose does not publish yet — add `127.0.0.1:8000:8000` to `ports:` and recreate to reach it from the Mac.

## Worktrunk (`wt`, git worktrees, inside container)

Parallel agent worktrees: `wt` is installed from the latest musl release binary (like agent-browser; `--no-cache` rebuild to upgrade), with its OpenCode, Pi and Antigravity plugins and bash shell integration baked in.

```sh
wt --version
wt switch --create feature-auth          # new branch + sibling worktree, cd into it
wt switch -c -x opencode feature-auth    # create worktree and launch opencode there
wt list                                  # status of every worktree
wt merge                                 # merge current branch and clean up
wt remove                                # remove current worktree (--no-cd outside wrapper)
```

- Default worktree path is a sibling of the repo (`/workspace/project.feature-auth`), so it stays inside the `work` volume and survives recreates. User config at `~/.config/worktrunk/config.toml` is image-layer and resets on rebuild.
- Bash shell integration (`~/.bashrc` + `~/.bash_profile`) wraps `wt` in a function so `wt switch` can change directory. Active in interactive and SSH shells (`type wt` → function); agent tool shells are non-interactive and get the raw binary — use `wt switch --no-cd` there and `cd` yourself.
- Plugins for all three agents: OpenCode at `~/.config/opencode/plugins/worktrunk.ts` (shows agent activity markers in `wt list` and routes OpenCode 2 worktree create/remove through `wt`), Pi extension at `~/.pi/agent/extensions/worktrunk.ts`, Antigravity plugin at `~/.gemini/config/plugins/worktrunk/` (activity hooks + skills). Pi/Antigravity live under named volumes, so their plugins are staged at `/opt/pi/worktrunk.ts` and `/opt/antigravity/worktrunk` and re-copied by `sandbox-entry` on each start; upgrades come from image rebuilds (`--no-cache`).

## Updating the agents and components

```sh
docker compose build --no-cache && docker compose up -d --force-recreate
docker buildx imagetools inspect alpine:3.25   # check for a newer base image (digest pin does not move by itself)
```

The build fails if a bundled CA store is older than the eMudhra fix (opencode 2.2.0 / Bun 1.4.4 / uv 0.13.4 / Node's `tls.rootCertificates`), if the opencode or rustup/cargo binary still contains a removed root, or if pi is older than 1.0 (no built-in MCP) — a failed build means the upstream channel rolled back, not that your machine is broken.

Verify the trust store from inside the container. A nonzero exit alone is not a pass — DNS/network failures also exit nonzero — so check the actual error: `curl` must exit 60 (`curl: (60) ... SSL certificate problem`) and `bun` must reject with a certificate error, not a connection error. The host is the community incident tracker serving the compromised chains:

```sh
docker compose run --rm sudeep-agent \
  sh -c 'curl -sS https://dv-g3b-emudhra.we-have-a-problem.com/; echo "curl exit=$?"'
docker compose run --rm sudeep-agent \
  bun -e 'await fetch("https://dv-g3b-emudhra.we-have-a-problem.com/")'
```

`curl` uses the Alpine bundle; `bun` exercises the embedded store opencode is also compiled with. A 200 from either means the fix did not land.

## SSH keys

```sh
# rotate which key can log in: replace the pub key, then recreate (secrets bind at create)
cp ~/.ssh/new_key.pub secrets/authorized_keys/opencode_container.pub
docker compose up -d --force-recreate
```

- Private key lives on the Mac at `~/.ssh/opencode_container` (never in the repo/image); dropbear host key persists in the `ssh_keys` volume — rebuilds do NOT rotate it; key-only auth (`-s`), port published on `127.0.0.1` only.

## GitHub PAT

`secrets/github_pat` is a compose secret mounted at `/run/secrets/github_pat` (0400, uid 1000). `gh-askpass` reads it whenever git asks for a password, so rotation is a file replace plus a container recreate — no rebuild needed:

```sh
# rotate the token: the file is 0400, so make it writable first
chmod 0600 secrets/github_pat
printf '%s' 'github_pat_...' > secrets/github_pat   # printf, not echo: no trailing newline
chmod 0400 secrets/github_pat
docker compose up -d --force-recreate

# verify git can authenticate with the new token
docker compose exec sudeep-agent git ls-remote https://github.com/<owner>/<repo>.git HEAD
```

- `docker compose restart` is not enough: secrets mount at create, so use `up -d --force-recreate` (or `down` + `up -d`). Revoke the old token on GitHub after switching.
- Not opencode's provider logins: those live in `opencode.db` (`/connect`, `opencode auth`). Prefer a least-privilege, expiring fine-grained token — the agent uid can read the secret and the container has unrestricted egress (`SANDBOXING.md` T1). If `secrets/` moves out of the repo, update `secrets.github_pat.file` in `docker-compose.yaml`.

## GitHub CLI (gh, inside container)

`github-cli` (Alpine package) is in the image; auth needs no login step: `sandbox-entry` exports `GH_TOKEN` from `/run/secrets/github_pat` for the interactive shell, and the image's `BASH_ENV` script (`gh-bash-env.sh`) exports it in every non-interactive bash — how agent tool shells get it, since the opencode daemon spawns them with a filtered environment that drops `GH_TOKEN`. `GH_TOKEN` takes precedence over stored `gh` credentials; plain `git` keeps using `gh-askpass`. Do **not** run `gh auth login --with-token` (stores a second copy in `~/.config/gh/`) or `gh auth setup-git` (would replace the askpass helper for no benefit).

```sh
# In a `docker compose run` shell, or an agent tool call under the service:
gh --version
gh auth status          # authenticates via GH_TOKEN, no stored credentials

# Interactive `docker compose exec` shells inherit neither the entrypoint env nor BASH_ENV (interactive bash does not source it), so use the per-command prefix. Non-interactive `bash -c` exec shells get GH_TOKEN via BASH_ENV:
docker compose exec sudeep-agent sh -c 'GH_TOKEN=$(cat /run/secrets/github_pat) gh auth status'
```

What `gh` can do is bounded by the PAT's permissions/scope (e.g. `gh pr create` without Pull requests: Read/Write fails with 403) — widen by editing the token on GitHub (value unchanged, no file change needed). Rotation is the PAT procedure above: replace `secrets/github_pat`, then `up -d --force-recreate`.

## Web UI & HTTP API (from the Mac)

The container starts opencode's shared background service on `0.0.0.0:4096` and compose publishes it on `127.0.0.1:4096` only — reachable from the Mac, not the LAN — and it is the same server the TUI uses, so web and terminal sessions share the database. Binding `0.0.0.0` inside the container is required: Docker forwards to the container's `eth0`, so a service left on `127.0.0.1` inside is unreachable from the host regardless of `ports:`.

```sh
open http://127.0.0.1:4096                    # web UI (asks for a pairing link/password)
docker compose exec sudeep-agent opencode pair   # one-time login link (5 min TTL)
docker compose exec sudeep-agent opencode service status
curl -u "opencode:$PASSWORD" http://127.0.0.1:4096/api/info   # scripts: Basic auth, user `opencode`, password below
```

No password is configured in the repo, so opencode generates one per container in `~/.config/opencode/service.json` (0600). That path is not on a volume, so a recreate — `up -d --force-recreate`, a rebuild, even `down`/`up` — regenerates the password, signing out existing browser sessions:

```sh
docker compose exec sudeep-agent sed -n 's/.*"password": *"\([^"]*\)".*/\1/p' \
  ~/.config/opencode/service.json
```

For a password you choose, export `OPENCODE_PASSWORD` before creating the container (`docker-compose.yaml` passes it through; `sandbox-entry` writes it into the service config):

```sh
OPENCODE_PASSWORD='a-long-secret' docker compose -f opencode/docker-compose.yaml up -d
```

`docker compose exec ... opencode service set password '...' && opencode service restart` works too, but only until the next recreate. To turn the listener off, set `OPENCODE_SERVE=0` in `docker-compose.yaml` and recreate; or drop the port mapping and forward over SSH instead, which needs no container config:

```sh
ssh -N -L 4096:127.0.0.1:4096 -p 2222 sudeep@localhost
```

## Troubleshooting

```sh
docker compose ps                                    # is it up? ports bound?
docker compose logs --tail=50 sudeep-agent           # sandbox-entry / sleep logs
docker compose restart sudeep-agent                  # restart dropbear keeper
# "REMOTE HOST IDENTIFICATION HAS CHANGED" → stale known_hosts entry
ssh-keygen -R "[localhost]:2222"
# auth debugging: restart dropbear with stderr logging, then reconnect and read log
docker compose exec sudeep-agent sh -c 'kill $(cat ~/.ssh/dropbear.pid); \
  dropbear -E -r ~/.ssh/dropbear_host_ed25519 -p 2222 -s -P ~/.ssh/dropbear.pid 2>/tmp/dropbear.log'
docker compose exec sudeep-agent cat /tmp/dropbear.log
# fingerprint comparison (server vs client key)
docker compose exec sudeep-agent ssh-keygen -lf ~/.ssh/authorized_keys
ssh-keygen -lf ~/.ssh/opencode_container.pub
```

## Ports (all localhost-only)

| Port | Use |
|------|-----|
| 2222 | dropbear SSH |
| 4321 | astro |
| 8080 | litestar |
| 4096 | opencode web UI / HTTP API |
