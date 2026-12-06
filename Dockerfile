FROM ghcr.io/jdx/mise:2026.11.12-debian
# Debian 13 + mise; the base also provides curl, git and libatomic1 (needed by
# Node 26). openssh-client for git/tea over ssh; Chrome comes from agent-browser.

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential unzip openssh-client procps \
      ripgrep jq fd-find tree less file nano wget rsync lsof \
      iproute2 iputils-ping dnsutils netcat-openbsd strace tmux \
      ffmpeg imagemagick fonts-liberation fonts-dejavu-core \
    && ln -sf "$(command -v fdfind)" /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

# Tool versions are pinned; tea = Gitea's official CLI (module path gitea.dev/tea)
ARG TEA_VERSION=0.16.0
ARG OPENCODE_VERSION=2.4.1
ARG AGENT_BROWSER_VERSION=0.44.0
ARG CLAUDE_CODE_VERSION=2.1.332

RUN mise use -g node@26.13.1 go@1.27.4 python@3.15.2 bun@1.4.5 rtk@1.2.1 pipx@1.19.1

# needs pipx/node above
RUN mise use -g shellcheck@0.11.0 yamllint@1.38.0

# needs node above
RUN mise use -g npm:agent-browser@${AGENT_BROWSER_VERSION}

# Chrome for Testing (version-matched by agent-browser), baked into the layer
RUN DEBIAN_FRONTEND=noninteractive agent-browser install --with-deps \
    && rm -rf /var/lib/apt/lists/*

# needs go above; compiles from source (~3 min)
RUN mise use -g go:gitea.dev/tea@${TEA_VERSION} \
    && ln -sf "$(mise which tea)" /usr/local/bin/tea

ARG GH_VERSION=2.106.1
ARG GH_SHA256_AMD64=1bbab1a7006c882dcfb729ea48dd592958b0a681b38da26692018f941955266d
ARG GH_SHA256_ARM64=b661012cb007e5bb27ddc95946c1a4280d266f93af0c99cae7623b7480b72024
# Pin archive contents independently of the remote release's checksum file.
RUN set -eu; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
      amd64) checksum="${GH_SHA256_AMD64}" ;; \
      arm64) checksum="${GH_SHA256_ARM64}" ;; \
      *) echo "Unsupported GitHub CLI architecture: $arch" >&2; exit 1 ;; \
    esac; \
    archive="gh_${GH_VERSION}_linux_${arch}.tar.gz"; \
    url="https://github.com/cli/cli/releases/download/v${GH_VERSION}"; \
    mkdir /tmp/gh-install; \
    cd /tmp/gh-install; \
    curl -fsSLO "${url}/${archive}"; \
    printf '%s  %s\n' "$checksum" "$archive" | sha256sum -c -; \
    tar -xzf "${archive}" "gh_${GH_VERSION}_linux_${arch}/bin/gh"; \
    install -m 0755 "gh_${GH_VERSION}_linux_${arch}/bin/gh" /usr/local/bin/gh; \
    cd /; \
    rm -rf /tmp/gh-install

RUN curl -fsSLo /tmp/install.sh https://opencode.ai/v2/install \
    && bash /tmp/install.sh --version ${OPENCODE_VERSION} --no-modify-path \
    && rm /tmp/install.sh
RUN curl -fsSLo /tmp/claude-install.sh https://claude.ai/install.sh \
    && bash /tmp/claude-install.sh "${CLAUDE_CODE_VERSION}" \
    && rm /tmp/claude-install.sh \
    && /root/.local/bin/claude --version | grep -Fx "${CLAUDE_CODE_VERSION} (Claude Code)"
ENV DISABLE_AUTOUPDATER=1
# /usr/local/bin first: agent-browser wrapper and tea symlink must win over shims
ENV PATH="/root/.opencode/bin:/root/.local/bin:/usr/local/bin:${PATH}"

# Keep these versions below expensive Chrome/tea layers to preserve their cache.
ARG PNPM_VERSION=12.23.0
RUN npm install -g --prefix /usr/local --allow-scripts=pnpm pnpm@${PNPM_VERSION} \
    && pnpm --version | grep -Fx "${PNPM_VERSION}"
ENV PNPM_CONFIG_STORE_DIR=/pnpm/store

ARG GOST_VERSION=3.3.3
ARG GOST_SHA256_AMD64=f4c1255dc892a7014c0ad6e5f1c3573108f7bea4403f04f21873406ab58aa666
ARG GOST_SHA256_ARM64=4c704c92df6eeea8a3b08d0de4fd3c44343095a20136b3b6cf334f98d2f174ab
# Pin archive contents independently of the remote release's checksum file.
RUN set -eu; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
      amd64) checksum="${GOST_SHA256_AMD64}" ;; \
      arm64) checksum="${GOST_SHA256_ARM64}" ;; \
      *) echo "Unsupported GOST architecture: $arch" >&2; exit 1 ;; \
    esac; \
    archive="gost_${GOST_VERSION}_linux_${arch}.tar.gz"; \
    url="https://github.com/go-gost/gost/releases/download/v${GOST_VERSION}"; \
    mkdir /tmp/gost-install; \
    cd /tmp/gost-install; \
    curl -fsSLO "${url}/${archive}"; \
    printf '%s  %s\n' "$checksum" "$archive" | sha256sum -c -; \
    tar -xzf "${archive}" gost; \
    install -m 0755 gost /usr/local/bin/gost; \
    cd /; \
    rm -rf /tmp/gost-install

# Docker + Podman engines for the krun guest (no systemd: the entrypoint starts
# dockerd). Their state stays in the container layer and is not persisted.
RUN apt-get update && apt-get install -y --no-install-recommends \
      docker-cli docker.io docker-buildx docker-compose podman aardvark-dns nftables \
    && rm -rf /var/lib/apt/lists/*
# Stock libkrunfw kernels lack the iptables compatibility Docker's NAT rules
# need, so dockerd manages no firewall rules and no default bridge: containers
# use --network host (see README). vfs: overlay on the virtio-fs root is unverified.
COPY docker-daemon.json /etc/docker/daemon.json
COPY containers-storage.conf /etc/containers/storage.conf
# Debian ships no default registry: short image names resolve to Docker Hub.
COPY containers-registries.conf /etc/containers/registries.conf.d/unqualified-search-registries.conf

# Configures `tea` + git HTTPS auth from GITEA_URL/GITEA_TOKEN at startup
# (see README and docker-entrypoint.sh); best effort, the command still runs
COPY --chmod=0755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
COPY --chmod=0755 gost-env.sh /usr/local/bin/gost-env
# Workaround for agent-browser 0.44.0 auto-launch failing in slow VMs
COPY --chmod=0755 agent-browser-wrapper.sh /usr/local/bin/agent-browser
ENV AGENT_BROWSER_CDP=9222

WORKDIR /mnt/host/Projects
EXPOSE 4096
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4096"]
