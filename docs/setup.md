# Setup

## Prerequisites

- An amd64 or arm64 Linux host with Docker Engine, Docker Compose, OpenSSL, and
  KVM available to the runtime (`/dev/kvm`).
- [`krun`](https://github.com/containers/crun/blob/1.31/krun.1.md): install
  [`libkrunfw` and `libkrun`](https://github.com/containers/libkrun/blob/v1.19.8/README.md#building-and-installing)
  and a `crun` build with `--with-libkrun` support. `krun --version` should
  list `+LIBKRUN`. Register the absolute path to the `krun` executable under
  `runtimes.krun.path` in the
  [Docker daemon config](https://docs.docker.com/engine/daemon/alternative-runtimes/#configure-runc-drop-in-replacements),
  then reload the daemon. `docker info` should list `krun` under `Runtimes`.
- Clone the repo to `~/Container` and create `~/Projects`. Compose mounts both
  read-write at `/mnt/host/Container` and `/mnt/host/Projects`, respectively.
  The latter is the working directory. If you clone elsewhere, update the
  checkout mount in [`compose.yml`](../compose.yml). Mount only directories
  you want the agent to be able to modify.

## Start OpenCode

From the checkout, create `.env` (gitignored, mode 600) if it doesn't exist:

```sh
(
  umask 077
  set -C
  password=$(openssl rand -hex 32) &&
    printf 'OPENCODE_PASSWORD=%s\n' "$password" > .env
)
```

If an older quick start left `$(openssl rand -hex 32)` literally in `.env`,
replace that value with the output of `openssl rand -hex 32`.

Add any [optional settings](#environment-variables), then run:

```sh
docker compose up -d --build
```

Connect with `opencode --server http://127.0.0.1:4096` and the same
`OPENCODE_PASSWORD` in the client's environment. Named volumes persist OpenCode
configuration and data, plus tea, GitHub CLI, and Claude Code login settings.

## Environment variables

Set `OPENCODE_PASSWORD` in `.env` for a fixed server password. All other
settings are optional:

| Variable | Value |
| --- | --- |
| `GITEA_URL`, `GITEA_TOKEN` | Set both to enable Gitea setup. Use `https://host[/path]` and a personal access token. |
| `GITEA_USER` | Gitea username. Looked up via the API if omitted. |
| `GITEA_LOGIN` | Local tea login name. Defaults to `default`. |
| `GITEA_FORCE_CONFIG` | Set to `1` to replace an existing tea config that the entrypoint didn't create. |
| `GITEA_INSECURE` | Set to `1` to permit HTTP and disable TLS verification for Gitea. |
| `GH_TOKEN` | GitHub CLI token. Alternatively, run `gh auth login` inside the container. |
| `ANTHROPIC_API_KEY` | Anthropic API key. Alternatively, run `claude` and log in. |

See [proxy settings](proxy.md#settings) for the `GOST_*` variables.

## Gitea startup

The [entrypoint](../docker-entrypoint.sh) warns if setup fails and still runs
the requested command.

- Writes tea login settings to `${XDG_CONFIG_HOME:-$HOME/.config}/tea/config.yml`
  with mode 0600. A `.entrypoint-managed` marker identifies files created by the
  entrypoint.
- Leaves an unchanged managed file alone, including any extra logins. A changed
  token rewrites the managed file. An existing unmarked file is preserved
  unless `GITEA_FORCE_CONFIG=1`; git auth is still registered.
- If the Gitea API is unreachable, set `GITEA_USER` to skip the username lookup.
- Registers a URL-scoped git credential helper using `tea login helper`. It
  does not write `~/.git-credentials`.
- A secure run removes the git `sslVerify` override for the configured URL
  after an earlier `GITEA_INSECURE` run.
