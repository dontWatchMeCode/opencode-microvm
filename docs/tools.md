# Installed tools

The [Dockerfile](../Dockerfile) lists exact pins for OpenCode, Claude Code,
GitHub CLI, tea, agent-browser, GOST, and the mise-managed development tools.
Docker Engine, Compose, Buildx, and Podman come from Debian 13. Other packages
include ripgrep, jq, fd, network diagnostics, tmux, FFmpeg, and ImageMagick.

- Claude Code uses the native installer with auto-updates disabled.
  Authentication, settings, and history persist in `claude-config` at
  `/root/.claude`; `CLAUDE_CONFIG_DIR` also keeps `.claude.json` there.
- GitHub CLI login state (`hosts.yml`) persists in `gh-config` at
  `/root/.config/gh`. [Setup](setup.md#environment-variables) lists login
  alternatives for both tools.
- pnpm stores packages in the `pnpm-store` volume at `/pnpm/store`. It copies
  packages into host-mounted projects across the filesystem boundary.
- When updating GitHub CLI or GOST, update both the amd64 and arm64 checksums.

## Browser

Chrome for Testing is installed during the build. The
[agent-browser wrapper](../agent-browser-wrapper.sh) starts Chrome on CDP port
9222 because agent-browser 0.44.0's auto-launch can race on slow VMs. Commands
that don't use a browser, such as `--version`, `doctor`, and `skills`, pass
through unchanged.

- `--allowed-domains` is rejected in CDP mode. Use `--action-policy` or
  `--confirm-actions`.
- Launch-only flags are ignored: `--profile`, `--state`, `--proxy`,
  `--user-agent`, `--extension`, `--args`, `--executable-path`, and `--webgpu`.
- All sessions share one browser and profile. Use `--pin-tab` for parallel work.
- `close` detaches and leaves Chrome running. To stop it, use
  `pkill -f remote-debugging-port=9222` inside the guest.
- The wrapper launches Chrome with `--no-sandbox`. It can access files exposed
  to the guest; review host mounts before opening untrusted pages.
