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

## Tools

Pinned via mise: node 26.13.1, go 1.27.4, python 3.15.2, bun 1.4.5, rtk 1.2.1,
agent-browser 0.44.0, tea 0.16.0; opencode 2.4.1. Debian packages add procps
(ps/top), ripgrep, jq, fd, tree, less, file, nano, wget, rsync, lsof,
ip/ping/dig/nc, strace, tmux, ffmpeg and ImageMagick. Chrome for Testing is
installed by `agent-browser install --with-deps` at build time and lives in the
image layer.

`/usr/local/bin/agent-browser` wraps the CLI: 0.44.0's auto-launch races on slow
VMs, so the wrapper starts the installed Chrome on CDP port 9222 and the CLI
attaches to it (`AGENT_BROWSER_CDP=9222`). Commands that do not use a browser
(`--version`, `read`, `doctor`, `skills`, `state`, `connect`, ...) pass through
unchanged. Consequences of driving Chrome over CDP:

- `--allowed-domains` is rejected by agent-browser in CDP mode; use its
  `--action-policy`/`--confirm-actions` instead.
- Launch-only flags are ignored: `--profile`, `--state`, `--proxy`, `--user-agent`,
  `--extension`, `--args`, `--executable-path`, `--webgpu`.
- `close` detaches; Chrome keeps running (with `/tmp/agent-browser-profile`) for
  reuse. Kill it with `pkill -f remote-debugging-port=9222`.
- All sessions share one browser and profile; use `--pin-tab` for parallel work.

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
