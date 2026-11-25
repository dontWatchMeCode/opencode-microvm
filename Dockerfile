# Untested, assembled from official docs
FROM ghcr.io/jdx/mise:2026.11.12-debian
# already has Debian 13, mise, curl, git, libatomic1 (needed by Node 26)

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential unzip \
    && rm -rf /var/lib/apt/lists/*

RUN mise use -g node@26 go@latest python@latest bun@latest

RUN curl -fsSL https://opencode.ai/v2/install | bash
ENV PATH="/root/.opencode/bin:${PATH}"

WORKDIR /projects
EXPOSE 4096
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4096"]
