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

RUN curl -fsSLo /tmp/install.sh https://opencode.ai/v2/install \
    && bash /tmp/install.sh --version ${OPENCODE_VERSION} --no-modify-path \
    && rm /tmp/install.sh
# /usr/local/bin first: agent-browser wrapper and tea symlink must win over shims
ENV PATH="/root/.opencode/bin:/usr/local/bin:${PATH}"

# Configures `tea` + git HTTPS auth from GITEA_URL/GITEA_TOKEN at startup
# (see README and docker-entrypoint.sh); best effort, the command still runs
COPY --chmod=0755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
# Workaround for agent-browser 0.44.0 auto-launch failing in slow VMs
COPY --chmod=0755 agent-browser-wrapper.sh /usr/local/bin/agent-browser
ENV AGENT_BROWSER_CDP=9222

WORKDIR /mnt/host/Projects
EXPOSE 4096
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4096"]
