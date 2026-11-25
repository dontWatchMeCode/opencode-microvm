#!/usr/bin/env bash
# Wraps agent-browser for containers: 0.44.0 auto-launch races in slow VMs (it
# connects as soon as Chrome's DevToolsActivePort file appears, before the CDP
# socket listens). Start Chrome once and attach over CDP instead; the CLI reads
# the target from AGENT_BROWSER_CDP (set in the image).
set -euo pipefail

real=${AGENT_BROWSER_REAL:-/mise/shims/agent-browser}
port=${AGENT_BROWSER_PORT:-9222}
profile=${AGENT_BROWSER_PROFILE:-/tmp/agent-browser-profile}
wait_tries=${AGENT_BROWSER_WAIT_TRIES:-40}
chrome=${AGENT_BROWSER_CHROME:-}

if [[ -z $chrome ]]; then
  for candidate in /root/.agent-browser/browsers/chrome-*/chrome /usr/bin/chromium; do
    if [[ -x $candidate ]]; then chrome=$candidate; break; fi
  done
fi

if [[ ! -x $real ]]; then
  echo "agent-browser: $real not found" >&2
  exit 1
fi

# commands that never launch or attach to a browser
case "${1:-}" in
  "" | -h | --help | -V | --version | read | doctor | install | upgrade | skills | state | session | connect)
    exec "$real" "$@"
    ;;
esac

if [[ -z $chrome ]]; then
  echo "agent-browser: no Chrome found; using the built-in launcher" >&2
  exec "$real" "$@"
fi

ready() { curl -sf -m 1 -o /dev/null "http://127.0.0.1:${port}/json/version"; }

if ! ready; then
  "$chrome" --headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage \
    --remote-debugging-port="$port" --user-data-dir="$profile" about:blank \
    >/tmp/agent-browser-chrome.log 2>&1 &
  for _ in $(seq 1 "$wait_tries"); do
    if ready; then break; fi
    sleep 0.25
  done
fi
if ! ready; then
  echo "agent-browser: Chrome did not accept CDP connections on port $port" >&2
  tail -n 20 /tmp/agent-browser-chrome.log >&2 2>/dev/null || true
  exit 1
fi

exec "$real" "$@"
