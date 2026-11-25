FROM ghcr.io/jdx/mise:2026.11.12-debian
# Debian 13 + mise; the base also provides curl, git and libatomic1 (needed by
# Node 26). openssh-client is for git/tea over ssh.
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential unzip openssh-client \
    && rm -rf /var/lib/apt/lists/*

# Tool versions are pinned; tea = Gitea's official CLI (module path gitea.dev/tea)
ARG TEA_VERSION=0.16.0
ARG OPENCODE_VERSION=2.4.1

RUN mise use -g node@26.13.1 go@1.27.4 python@3.15.2 bun@1.4.5

# needs go above; compiles from source (~3 min)
RUN mise use -g go:gitea.dev/tea@${TEA_VERSION} \
    && ln -sf "$(mise which tea)" /usr/local/bin/tea

RUN curl -fsSLo /tmp/install.sh https://opencode.ai/v2/install \
    && bash /tmp/install.sh --version ${OPENCODE_VERSION} --no-modify-path \
    && rm /tmp/install.sh
ENV PATH="/root/.opencode/bin:${PATH}"

# Configures `tea` + git HTTPS auth from GITEA_URL/GITEA_TOKEN at startup
# (see .env.example and docker-entrypoint.sh); best effort, the command still runs
COPY --chmod=0755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

WORKDIR /mnt/host/Projects
EXPOSE 4096
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4096"]
