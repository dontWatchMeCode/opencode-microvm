# opencode container

Debian 13 image running `opencode serve` with the Gitea CLI (`tea`), the GitHub
CLI (`gh`) and git HTTPS credentials configured from the environment at
startup, plus Docker and Podman engines for running containers inside the `krun`
guest.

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
`/root/.local/share/opencode`, `/root/.config/tea` and `/root/.config/gh` in
named volumes. It mounts `${HOME}/Projects` at `/mnt/host/Projects` (the image
`WORKDIR`) and
`${HOME}/Container` at `/mnt/host/Container`, with the entrypoint at
`/usr/local/bin/docker-entrypoint.sh` and `opencode serve` on port 4096,
published on `127.0.0.1:4096`. `.env` supplies secrets; Compose also sets
`CLAUDE_CONFIG_DIR=/root/.claude`.

## Tools

Pinned via mise: node 26.13.1, go 1.27.4, python 3.15.2, bun 1.4.5, rtk 1.2.1,
agent-browser 0.44.0, tea 0.16.0; opencode 2.4.1. Claude Code 2.1.332 uses the
native installer, with auto-updates disabled to keep the image version pinned.
GitHub CLI 2.106.1 is installed from its release tarball, with pinned SHA-256
hashes for amd64 and arm64 (updating it requires updating both hashes).
pnpm 12.23.0 and GOST 3.3.3 are also baked into the image.
pnpm uses `PNPM_CONFIG_STORE_DIR=/pnpm/store`, persisted in the `pnpm-store`
named volume, rather than creating a shared store in host `~/Projects`.
Packages are copied across the volume/project filesystem boundary instead of
hardlinked. GOST archives have pinned SHA-256 hashes for amd64 and arm64;
updating GOST requires updating the matching hashes too.
Debian packages add procps
(ps/top), ripgrep, jq, fd, tree, less, file, nano, wget, rsync, lsof,
ip/ping/dig/nc, strace, tmux, ffmpeg and ImageMagick. Chrome for Testing is
installed by `agent-browser install --with-deps` at build time and lives in the
image layer. Docker Engine 26.1.5, Compose 2.26.1, Buildx 0.13.1 and Podman
5.4.2 come from Debian 13 and follow the base image's distribution.

Run `claude` inside the container and follow the login prompt, or provide
`ANTHROPIC_API_KEY` through `.env`. No credentials are baked into the image.
Claude authentication, settings, and session history persist in the
`claude-config` volume at `/root/.claude`. `CLAUDE_CONFIG_DIR` keeps
`.claude.json` in that volume too. Apply with `docker compose up -d`, then
log in inside the recreated container. Do not remove the volume if you want
to retain the login.

Run `gh auth login` inside the container, or provide `GH_TOKEN` through `.env`.
Login state (`hosts.yml`) persists in the `gh-config` volume at
`/root/.config/gh`; removing the volume logs `gh` out.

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

## Host proxy (GOST)

Compose runs GOST as a separate service from the same `opencode-tools:local`
image, with `restart: unless-stopped`. Both services declare `build: .` so
either can be started standalone; the shared tag and build cache avoid a second
build. Binaries survive recreation because they are in the Dockerfile;
configuration stays in the host `.env`. No proxy state volume needed.
GOST runs as UID/GID 65534 with capabilities dropped and no new privileges.

Optional `.env` settings:

```dotenv
GOST_HOST_PORT=1080
GOST_LISTEN=auto://0.0.0.0:1080
GOST_LOGGER_LEVEL=info
# Optional upstream proxy:
# GOST_FORWARD=socks5://upstream.example:1080
# Optional client authentication (URL-encode special characters):
# GOST_LISTEN=auto://username:password@0.0.0.0:1080
```

`auto` accepts HTTP and SOCKS5 on the same TCP port. Keep the container listener
on `0.0.0.0:1080`; `GOST_HOST_PORT` changes only the host port. Only host
localhost is published, not the LAN. Other local users can use an unauthenticated
proxy; enable authentication if needed. These plain proxy protocols do not
encrypt credentials, so do not expose them to untrusted networks.
The proxy is also reachable by other services on the Compose network at
`gost:1080`. Credentials in proxy URLs are visible in container inspection and
process arguments, and may appear in logs; treat those as sensitive.

Apply **on the host**, in `~/Container`:

```sh
docker compose up -d --build
docker compose logs gost
```

Use **on the host** (adjust port/authentication if configured):

```sh
export http_proxy=http://127.0.0.1:1080
export https_proxy="$http_proxy"
export HTTP_PROXY="$http_proxy"
export HTTPS_PROXY="$https_proxy"
export ALL_PROXY=socks5h://127.0.0.1:1080
export NO_PROXY=localhost,127.0.0.1,::1
export no_proxy="$NO_PROXY"
curl https://example.com
```

### Firefox: access container development servers

In Firefox, open **Settings → General → Network Settings → Settings**:

- Select **Manual proxy configuration**.
- SOCKS Host: `127.0.0.1`, Port: `1080` (or `GOST_HOST_PORT`).
- Select **SOCKS v5** and enable **Proxy DNS when using SOCKS v5**.
- Leave HTTP/HTTPS proxy fields empty.
- No proxy for: `localhost, 127.0.0.1, ::1`.

Start a development server inside the `opencode` container, listening on
`0.0.0.0`, then browse to its Compose service name through the proxy.
For example, a Python server on port 8081 is **http://opencode:8081/**.
No additional host port publication is needed: GOST reaches the server over
the Compose network and resolves `opencode` using proxy-side DNS.

`0.0.0.0` is a listen address, not a browser destination. Do not use
`localhost:8081`: Firefox bypasses the proxy for localhost, and proxy-side
localhost would refer to the separate GOST container, not `opencode`.

After rebuilding, check signal handling on the host:

```sh
docker compose stop -t 10 gost
docker compose ps -a gost
docker compose start gost
```

Stopping should complete promptly rather than needing a forced kill.

Do not set those proxy variables in the container `.env`: that would point
containers at their own localhost rather than the host proxy endpoint.

## Docker and Podman

The entrypoint starts `dockerd` in the `krun` guest, which has no systemd;
Podman is daemonless. The entrypoint stops Docker when the command exits or
it receives a stop signal. The tested `krun` runtime (`crun` 1.31 with
`libkrun` 1.19.8) did not forward `podman stop` into the guest: stopping from
the host can force the guest off. Use the inner engines to stop workloads
that need a clean shutdown first. Engine images, containers and volumes
survive a restart in the writable layer, but are lost on recreation. Engine
runtime files under `/run` are reset on each guest boot.

Inside the guest, under stock `krun`:

- **Use host networking everywhere**: `docker run --network host`,
  `network_mode: host` in Compose files, `docker build --network=host` (Podman
  builds have network by default). The guest's default network is a socket
  relay (TSI), not an interface, and the stock guest kernel lacks the iptables
  compatibility Docker's NAT rules need. `dockerd` therefore runs without
  firewall rules or a default bridge (`docker-daemon.json`): bridge networks,
  service-name DNS and `-p` publishing do not work, and `docker build` without
  `--network=host` fails with `network bridge not found`.
- **Host-network containers listen on the container's own ports.** Other
  services reach them as `opencode:<port>`; from the host, go through GOST
  (`http://opencode:<port>`), like any dev server. Give each a distinct port.
  If the `krun` GOST guest cannot resolve `opencode` (observed with Ubuntu's
  rootless Podman 4.9), use the OpenCode container's Compose-network IP
  (`podman inspect <opencode-container>`, under `NetworkSettings.Networks`).
- **Storage is `vfs` for both engines** (`docker-daemon.json`,
  `containers-storage.conf`): uses space in the outer engine's storage and
  is slower than overlay (unverified on the guest's virtio-fs root).
  Podman resolves short image
  names to Docker Hub (`containers-registries.conf`), matching Docker.
- **Builds run inside the container's CPU and memory limits** (4 CPUs, 4 GB by
  default); raise them in `compose.yml` if builds run out.

Check on a host with the `krun` runtime registered:

```sh
docker build -t opencode-tools:local .
docker run --rm --runtime=krun opencode-tools:local docker run --rm --network host hello-world
docker run --rm --runtime=krun opencode-tools:local podman run --rm --network host hello-world
```

Select the runtime with `runtime: krun` alone: the `krun` executable already
sets its handler, and `crun` 1.30 rejects setting it twice.

On rootless Podman, if `/dev/kvm` is group-owned, start from a session with
the `kvm` group and pass `--device /dev/kvm --group-add keep-groups` to the
outer `podman run`. With a Compose provider that passes these options to
local Podman, the equivalents are `devices: ["/dev/kvm"]` and
`group_add: [keep-groups]` on each `krun` service.

If registry lookups time out, test DNS over TCP. On Ubuntu with rootless
Podman, both engines pulled successfully with `--dns none` and a read-only
bind of a resolver file to `/etc/resolv.conf`. Put `nameserver <upstream-ip>`
and `options use-vc` on separate lines, using a reachable upstream resolver
that supports TCP (not the host's loopback stub). This bypasses Compose DNS
for that guest; it does not fix GOST's lookup of Compose service names.

## Tests

```sh
bash test/entrypoint-test.sh
bash test/gost-env-test.sh
bash test/agent-browser-wrapper-test.sh
```

Offline tests for the entrypoint, the agent-browser wrapper, and the GOST
launcher (no container or network needed).
