# Untested, assembled from official docs
FROM ghcr.io/jdx/mise:2026.11.12-debian
# already has Debian 13, mise, curl, git, libatomic1 (needed by Node 26)

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential unzip \
    && rm -rf /var/lib/apt/lists/*

# tea = Gitea's official CLI (module was renamed to gitea.dev/tea)
ARG TEA_VERSION=0.16.0

RUN mise use -g node@26 go@latest python@latest bun@latest

# needs go above; compiles from source (~3 min)
RUN mise use -g go:gitea.dev/tea@${TEA_VERSION}

RUN curl -fsSL https://opencode.ai/v2/install | bash
ENV PATH="/root/.opencode/bin:${PATH}"

# Configures `tea` + git HTTPS auth from GITEA_URL/GITEA_TOKEN at startup
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

WORKDIR /projects
EXPOSE 4096
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4096"]
