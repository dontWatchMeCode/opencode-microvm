# OpenCode MicroVM

Debian 13 image for running OpenCode in a `krun` guest with Claude Code, GitHub
and Gitea CLIs, Docker, Podman, and browser tooling.

- [Setup and environment variables](docs/setup.md)
- [Installed tools and browser behavior](docs/tools.md)
- [Host proxy and access to dev servers](docs/proxy.md)
- [Docker and Podman inside the guest](docs/containers.md)

## Tests

```sh
bash test/entrypoint-test.sh
bash test/gost-env-test.sh
bash test/agent-browser-wrapper-test.sh
```

These tests run without containers or network access.

[MIT License](LICENSE)
