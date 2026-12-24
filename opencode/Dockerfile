# Antigravity CLI is glibc-only (upstream installer rejects musl); borrow Debian's
# runtime here and install it beside musl in the image (separate loader, no clash).
# Digest-pinned like the Alpine base; apt-get upgrade patches glibc as apk upgrade does musl.
# Rotate deliberately via `docker buildx imagetools inspect debian:bookworm-slim`.
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS glibc
RUN DEBIAN_FRONTEND=noninteractive apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* \
    && set -eu; \
    case "$(dpkg --print-architecture)" in \
        arm64) triple=aarch64; ld=ld-linux-aarch64.so.1 ;; \
        amd64) triple=x86_64; ld=ld-linux-x86-64.so.2 ;; \
        *) echo "unsupported arch: $(dpkg --print-architecture)" >&2; exit 1 ;; \
    esac; \
    mkdir -p /glibc/lib/$triple-linux-gnu; \
    cp -L /lib/$triple-linux-gnu/$ld \
          /lib/$triple-linux-gnu/libc.so.6 \
          /lib/$triple-linux-gnu/libm.so.6 \
          /lib/$triple-linux-gnu/libpthread.so.0 \
          /lib/$triple-linux-gnu/libdl.so.2 \
          /lib/$triple-linux-gnu/librt.so.1 \
          /lib/$triple-linux-gnu/libresolv.so.2 \
          /lib/$triple-linux-gnu/libgcc_s.so.1 \
          /glibc/lib/$triple-linux-gnu/; \
    ln -s $triple-linux-gnu/$ld /glibc/lib/$ld

# Digest-pinned base (multi-arch index); rotate deliberately via:
#   docker buildx imagetools inspect alpine:3.25
FROM alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

# Musl Node only (nodejs.org tarballs are glibc-linked); npm >= 11.6 for pi's installer.
# build-base/pkgconf: cc/pkg-config for Rust build scripts. chromium+fonts: agent-browser, no tofu.
# Upgrade first so ca-certificates refreshes (explicit pkgs: no silent regress); fail if eMudhra G3/C1/C3 return.
RUN apk upgrade --no-cache \
    && apk add --no-cache \
    ca-certificates \
    ca-certificates-bundle \
    git \
    openssh-client \
    bash \
    curl \
    tar \
    xz \
    dropbear \
    libstdc++ \
    libgcc \
    git-lfs \
    github-cli \
    chromium \
    font-dejavu \
    font-liberation \
    nodejs \
    npm \
    build-base \
    pkgconf \
    && rm -rf /var/cache/apk/* \
    && [ ! -e /usr/share/ca-certificates/mozilla/emSign_ECC_Root_CA_-_G3.crt ] \
    && [ ! -e /usr/share/ca-certificates/mozilla/emSign_Root_CA_-_C1.crt ] \
    && [ ! -e /usr/share/ca-certificates/mozilla/emSign_ECC_Root_CA_-_C3.crt ]

COPY --from=glibc /glibc/lib/ /lib/
COPY gh-askpass sandbox-entry retry /usr/local/bin/
RUN chmod 0755 /usr/local/bin/gh-askpass /usr/local/bin/sandbox-entry \
        /usr/local/bin/retry \
    && git config --system url."https://github.com/".insteadOf "git@github.com:" \
    && git config --system core.askPass /usr/local/bin/gh-askpass \
    && git config --system user.name "sudeep" \
    && git config --system user.email "yohermesbot@gmail.com"

RUN adduser -D -s /bin/bash sudeep

# /opt/pi sits outside $HOME: ~/.pi is a named volume at runtime, and a volume
# over it would mask the baked-in pi release, pinning pi to its first version.
# /workspace likewise sudeep-owned so its volume inherits that ownership.
RUN mkdir -p /opt/pi /opt/antigravity /workspace \
    && chown sudeep:sudeep /opt/pi /opt/antigravity /workspace

USER sudeep
WORKDIR /home/sudeep

# Must be /v2/install: the bare opencode.ai/install URL is the V1 channel and
# would silently downgrade the sandbox to V1 on the next build.
RUN retry 3 opencode "curl -fsSL https://opencode.ai/v2/install \
        | bash -s -- --no-modify-path" \
    && /home/sudeep/.opencode/bin/opencode --version
ENV PATH="/home/sudeep/.opencode/bin:${PATH}"

# PI_CODING_AGENT_DIR retargets the build-time install to /opt/pi/agent, never
# under the ~/.pi volume (see above); unset at runtime pi uses ~/.pi/agent.
RUN retry 3 pi "curl -fsSL -o /tmp/pi-install.sh https://pi.dev/install.sh \
        && PI_CODING_AGENT_DIR=/opt/pi/agent sh /tmp/pi-install.sh" \
    && rm -f /tmp/pi-install.sh \
    && /opt/pi/agent/bin/pi --version

# Volume mount points must exist in the image, sudeep-owned: Docker copies that
# ownership into a new named volume on first use; missing/root-owned would leave
# the volume root unwritable for opencode/pi/agy session data.
RUN mkdir -p /home/sudeep/.local/share/opencode \
             /home/sudeep/.local/state/opencode \
             /home/sudeep/.pi/agent \
             /home/sudeep/.gemini

# Native musl binary, not the npm node shim. Under $HOME because /usr/local/bin
# is root-owned at this point; symlinked system-wide below.
RUN mkdir -p /home/sudeep/.local/bin \
    && case "$(uname -m)" in \
        aarch64) ab_arch=arm64 ;; \
        x86_64)  ab_arch=x64 ;; \
        *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;; \
    esac \
    && curl -fsSL -o /home/sudeep/.local/bin/agent-browser \
        "https://github.com/vercel-labs/agent-browser/releases/latest/download/agent-browser-linux-musl-$ab_arch" \
    && chmod 0755 /home/sudeep/.local/bin/agent-browser \
    && /home/sudeep/.local/bin/agent-browser --version

# Chrome for Testing is glibc-only and cannot run on Alpine: use distro chromium.
# --no-sandbox: cap_drop:ALL + no-new-privileges block chromium's namespace syscalls.
# --disable-dev-shm-usage: Docker's 64MB /dev/shm is too small for chromium rendering.
ENV AGENT_BROWSER_EXECUTABLE_PATH=/usr/bin/chromium-browser \
    AGENT_BROWSER_ARGS="--no-sandbox,--disable-dev-shm-usage,--disable-gpu"

# Native musl release binary (latest at build, like agent-browser). Worktrees
# default to repo siblings, so under /workspace they stay on the work volume.
RUN set -eu; \
    case "$(uname -m)" in \
        aarch64|x86_64) wt_target="$(uname -m)-unknown-linux-musl" ;; \
        *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;; \
    esac; \
    export wt_target; \
    retry 3 worktrunk "curl -fsSL -o /tmp/worktrunk.tar.xz \
        https://github.com/max-sixty/worktrunk/releases/latest/download/worktrunk-\$wt_target.tar.xz \
        && tar -xJf /tmp/worktrunk.tar.xz -C /tmp \
        && cp /tmp/worktrunk-\$wt_target/wt /home/sudeep/.local/bin/wt \
        && chmod 0755 /home/sudeep/.local/bin/wt" \
    && rm -rf /tmp/worktrunk.tar.xz /tmp/worktrunk-$wt_target \
    && /home/sudeep/.local/bin/wt --version

# Native glibc build (glibc stage); bypasses the installer's musl rejection, and
# verifies upstream's published sha512 like the installer does. Latest at build.
RUN set -eu; \
    case "$(uname -m)" in \
        aarch64) agy_arch=arm64 ;; \
        x86_64)  agy_arch=amd64 ;; \
        *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;; \
    esac; \
    export agy_arch; \
    retry 3 antigravity 'set -eu; \
        manifest=$(curl -fsSL \
            "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_${agy_arch}.json"); \
        url=$(printf "%s\n" "$manifest" | sed -n '\''s/.*"url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'\''); \
        sha=$(printf "%s\n" "$manifest" | sed -n '\''s/.*"sha512"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'\''); \
        [ -n "$url" ] && [ -n "$sha" ]; \
        curl -fsSL -o /tmp/agy.tar.gz "$url"; \
        printf "%s  %s\n" "$sha" /tmp/agy.tar.gz | sha512sum -c -; \
        tar -xzf /tmp/agy.tar.gz -C /tmp antigravity; \
        install -m 0755 /tmp/antigravity /home/sudeep/.local/bin/agy; \
        rm -f /tmp/agy.tar.gz /tmp/antigravity' \
    && /home/sudeep/.local/bin/agy --version

# Install bun (latest)
RUN curl -fsSL https://bun.sh/install | bash -s -- \
    && /home/sudeep/.bun/bin/bun --version

# Install uv (latest); UV_NO_MODIFY_PATH: uv is symlinked system-wide below.
RUN UV_NO_MODIFY_PATH=1 curl -LsSf https://astral.sh/uv/install.sh | sh \
    && /home/sudeep/.local/bin/uv --version

# Musl host pinned: never guess a glibc triple on Alpine. build.jobs=2 caps rustc (nproc ignores cpus:2; 4GB limit).
# RUSTUP_HOME/CARGO_HOME pinned so proxies find the toolchain via symlinks regardless of $HOME, and
# neither is a volume — a ~/.cargo volume would mask the baked-in toolchain (the /opt/pi problem).
ENV RUSTUP_HOME=/home/sudeep/.rustup \
    CARGO_HOME=/home/sudeep/.cargo
RUN set -eu; \
    case "$(uname -m)" in \
        aarch64) rust_host=aarch64-unknown-linux-musl ;; \
        x86_64)  rust_host=x86_64-unknown-linux-musl ;; \
        *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;; \
    esac; \
    retry 3 rustup "curl --proto '=https' --tlsv1.2 -fsSL -o /tmp/rustup-init.sh https://sh.rustup.rs \
        && sh /tmp/rustup-init.sh -y --no-modify-path --default-host $rust_host \
        --default-toolchain stable --profile minimal" \
    && rm -f /tmp/rustup-init.sh \
    && /home/sudeep/.cargo/bin/rustup component add clippy rustfmt \
    && mkdir -p /home/sudeep/.cargo \
    && printf '[build]\njobs = 2\n' > /home/sudeep/.cargo/config.toml \
    && /home/sudeep/.cargo/bin/cargo --version \
    && /home/sudeep/.cargo/bin/rustc --version

# From source: upstream installer is x86_64-musl only (no aarch64-musl build), and laravel/cli is
# publish=false on crates.io, so cargo installs the pinned git tag v0.5.2 — bump deliberately.
# Never self-update in-container (reruns the upstream installer, fails on aarch64-musl); rebuild.
RUN retry 3 laravel "/home/sudeep/.cargo/bin/cargo install \
        --git https://github.com/laravel/cli.git --tag v0.5.2 --locked \
        --root /home/sudeep/.laravel laravel-cli" \
    && rm -rf /home/sudeep/.cargo/registry /home/sudeep/.cargo/git \
    && /home/sudeep/.laravel/bin/laravel --version

# Bun-compiled opencode, Node, Bun and uv embed their own CA stores, bypassing the system bundle.
# Floors: opencode 2.2.0 (first on Bun 1.4.4), pi 1.0.0, bun 1.4.4, uv 0.13.4 — a rollback fails the build.
# Binary greps (Node via rootCertificates: Alpine splits roots into libnode.so) catch old rebuilds; rustup/cargo grepped too.
RUN set -eu; \
    ge() { \
        awk -v a="$1" -v b="$2" 'BEGIN { \
            n = split(a, x, "."); m = split(b, y, "."); \
            for (i = 1; i <= 3; i++) { \
                xi = (i <= n) ? x[i] + 0 : 0; yi = (i <= m) ? y[i] + 0 : 0; \
                if (xi > yi) exit 0; if (xi < yi) exit 1; \
            } exit 0; \
        }'; \
    }; \
    ver=$(/home/sudeep/.opencode/bin/opencode --version | awk '{print $NF}'); ver=${ver#v}; \
    ge "$ver" 2.2.0 || { echo "opencode $ver predates the eMudhra trust-store fix" >&2; exit 1; }; \
    ! grep -q "emSign ECC Root CA - G3" /home/sudeep/.opencode/bin/opencode; \
    node -e 'var roots = require("node:tls").rootCertificates; if (roots.some(function (c) { return c.indexOf("emSign ECC Root CA - G3") !== -1; })) process.exit(1)' \
        || { echo "node's embedded root store still contains emSign ECC Root CA - G3" >&2; exit 1; }; \
    ver=$(/opt/pi/agent/bin/pi --version | awk '{print $NF}'); ver=${ver#v}; \
    ge "$ver" 1.0.0 || { echo "pi $ver predates built-in MCP support" >&2; exit 1; }; \
    ver=$(/home/sudeep/.bun/bin/bun --version); \
    ge "$ver" 1.4.4 || { echo "bun $ver predates the eMudhra trust-store fix" >&2; exit 1; }; \
    ver=$(/home/sudeep/.local/bin/uv --version | awk '{print $2}'); \
    ge "$ver" 0.13.4 || { echo "uv $ver predates the eMudhra trust-store fix" >&2; exit 1; }; \
    ! grep -q "emSign ECC Root CA - G3" /home/sudeep/.cargo/bin/rustup /home/sudeep/.rustup/toolchains/*/bin/cargo

# ~/.ssh is a named volume: host key generated on first start (sandbox-entry)
# and survives rebuilds. authorized_keys is bind-mounted from a compose secret.
RUN mkdir -p /home/sudeep/.ssh && chmod 700 /home/sudeep/.ssh

# Registers agent-browser as an MCP server in every project; a project may
# still override the "agent-browser" server in its own opencode.json.
COPY opencode.global.json /home/sudeep/.config/opencode/opencode.json

# OpenCode plugin: activity markers in `wt list` and routing OpenCode 2
# worktree create/remove through `wt` (config is image-layer, resets on rebuild).
# pi/agy config dirs are named volumes, so their plugins are staged under /opt
# and re-applied by sandbox-entry on each start (like pi keybindings below).
RUN set -eu; \
    wt=/home/sudeep/.local/bin/wt; \
    "$wt" config plugins opencode install --yes; \
    test -f /home/sudeep/.config/opencode/plugins/worktrunk.ts; \
    export HOME=/tmp/wt-home PATH="/home/sudeep/.local/bin:$PATH"; \
    mkdir -p "$HOME"; \
    "$wt" config plugins pi install --yes; \
    "$wt" config plugins antigravity install --yes; \
    test -f /tmp/wt-home/.pi/agent/extensions/worktrunk.ts; \
    test -f /tmp/wt-home/.gemini/config/plugins/worktrunk/.antigravity-plugin/plugin.json; \
    cp /tmp/wt-home/.pi/agent/extensions/worktrunk.ts /opt/pi/worktrunk.ts; \
    cp -R /tmp/wt-home/.gemini/config/plugins/worktrunk /opt/antigravity/worktrunk; \
    rm -rf /tmp/wt-home

# `wt switch` needs a shell wrapper to cd the parent shell; ~/.bashrc covers
# interactive shells (compose run/exec), ~/.bash_profile covers SSH login shells.
RUN printf '%s\n' 'eval "$(wt config shell init bash)"' >> /home/sudeep/.bashrc \
    && printf '%s\n' '[ -f ~/.bashrc ] && . ~/.bashrc' > /home/sudeep/.bash_profile

# Same server for pi, from pi's user-level MCP file. A project .pi/mcp.json
# entry of the same name overrides it, read only after trust is granted.
COPY pi.mcp.json /home/sudeep/.pi/agent/mcp.json

# Source outside ~/.pi (the pi_data volume would mask a baked-in file);
# sandbox-entry copies it into ~/.pi/agent on every start. The binding treats
# Zed's ESC+CR Shift+Enter as a newline instead of pi's default Alt+Enter.
COPY pi.keybindings.json /opt/pi/keybindings.json

COPY gh-bash-env.sh /usr/local/lib/gh-bash-env.sh

# Login shells reset PATH via /etc/profile, so symlink the tools system-wide.
USER root
RUN for pair in \
        "/home/sudeep/.opencode/bin/opencode:opencode" \
        "/opt/pi/agent/bin/pi:pi" \
        "/home/sudeep/.bun/bin/bun:bun" \
        "/home/sudeep/.local/bin/uv:uv" \
        "/home/sudeep/.local/bin/uvx:uvx" \
        "/home/sudeep/.local/bin/agent-browser:agent-browser" \
        "/home/sudeep/.local/bin/wt:wt" \
        "/home/sudeep/.local/bin/agy:agy" \
        "/home/sudeep/.laravel/bin/laravel:laravel" \
        "/home/sudeep/.cargo/bin/cargo:cargo" \
        "/home/sudeep/.cargo/bin/rustc:rustc" \
        "/home/sudeep/.cargo/bin/rustfmt:rustfmt" \
        "/home/sudeep/.cargo/bin/rustup:rustup"; \
    do ln -s "${pair%%:*}" "/usr/local/bin/${pair#*:}" || exit 1; done \
    && chown -R sudeep:sudeep /home/sudeep/.config \
        /home/sudeep/.pi
USER sudeep

SHELL ["/bin/bash", "-c"]

# Non-interactive shells source BASH_ENV; it survives the daemon's env filter
# (which drops GH_TOKEN) and exports the secret for gh via gh-bash-env.sh.
ENV BASH_ENV=/usr/local/lib/gh-bash-env.sh

# sandbox-entry starts dropbear, then execs bash (interactive) or idles (up -d).
CMD ["/usr/local/bin/sandbox-entry"]
