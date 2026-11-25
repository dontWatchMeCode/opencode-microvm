# opencode container

Debian 13 image running `opencode serve` with the Gitea CLI (`tea`) and git
HTTPS credentials configured from the environment at startup.

## Usage

Create a single `.env` file (gitignored, mode 600) next to `compose.yml`, e.g.:

```sh
cat > .env <<'EOF'
OPENCODE_PASSWORD=$(openssl rand -hex 32)
GITEA_URL=https://gitea.example.com
GITEA_TOKEN=your-personal-access-token
EOF
chmod 600 .env
docker compose up -d --build
```

The compose file expects the `krun` runtime and persists `/root/.config/opencode`,
`/root/.local/share/opencode` and `/root/.config/tea` in named volumes. It mounts
`${HOME}/Projects` at `/mnt/host/Projects` (the image `WORKDIR`) and
`${HOME}/Container` at `/mnt/host/Container`, with the entrypoint at
`/usr/local/bin/docker-entrypoint.sh` and `opencode serve` on port 4096,
published on `127.0.0.1:4096`. `.env` is the only env source for the service.

## Startup configuration

`docker-entrypoint.sh` runs before the command and is best effort: any problem
prints a warning and the command still runs (a no-argument exec exits 1).

- **tea login** — written to `${XDG_CONFIG_HOME:-$HOME/.config}/tea/config.yml`
  with mode 0600 from `GITEA_URL`, `GITEA_TOKEN`, `GITEA_USER` and `GITEA_LOGIN`.
  A `.entrypoint-managed` sidecar marks a config written by the container.
  - Unchanged configs are left alone, so extra logins added by `tea` survive
    restarts; a changed token rewrites the file.
  - An existing foreign config is preserved (set `GITEA_FORCE_CONFIG=1` to
    replace it) and git auth is still registered.
  - `GITEA_USER` is looked up via `/api/v1/user` when omitted; if that fails,
    setup is skipped with a warning (set `GITEA_USER` when there is no network).
- **git HTTPS auth** — a URL-scoped `credential.<url>.helper` runs
  `tea login helper`; no plaintext `~/.git-credentials` is written.
- **`GITEA_INSECURE`** — skips TLS verification for the API call and git, and
  allows `http://` URLs (otherwise the token would be sent unencrypted and
  setup is refused). A later secure run removes the `sslVerify` override.

See the comments in `.env` for all variables and their accepted values.

## Tests

```sh
bash test/entrypoint-test.sh
```

Offline tests for the entrypoint (no container or network needed).
