#!/usr/bin/env bash
# Keep URLs as individual arguments; never evaluate environment values as shell.
set -euo pipefail

args=(-L "${GOST_LISTEN:-auto://0.0.0.0:1080}")
if [[ -n "${GOST_FORWARD:-}" ]]; then
  args+=(-F "$GOST_FORWARD")
fi
exec gost "${args[@]}" "$@"
