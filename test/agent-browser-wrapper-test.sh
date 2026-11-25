#!/usr/bin/env bash
# Offline tests for agent-browser-wrapper.sh. Run: bash test/agent-browser-wrapper-test.sh
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
wrap="$root/agent-browser-wrapper.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
t=""

eq() { [[ "$1" == "$2" ]] || { echo "FAIL($t): expected [$2], got [$1]" >&2; fail=1; }; }
has() { grep -qF -- "$2" "$1" 2>/dev/null || { echo "FAIL($t): $1 lacks [$2]" >&2; fail=1; }; }
lacks() { grep -qF -- "$2" "$1" 2>/dev/null && { echo "FAIL($t): $1 has [$2]" >&2; fail=1; }; }

stub="$work/bin"
mkdir -p "$stub"
cat >"$stub/curl" <<'STUB'
#!/usr/bin/env bash
[[ -f ${READY:-/nonexistent} ]] && exit 0
exit 7
STUB
cat >"$stub/real" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$REAL_LOG"
STUB
cat >"$stub/chrome" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$CHROME_LOG"
[[ -n ${MAKE_READY:-} ]] && : >"$MAKE_READY"
STUB
chmod +x "$stub/curl" "$stub/real" "$stub/chrome"
export PATH="$stub:$PATH"
export AGENT_BROWSER_REAL="$stub/real"
export AGENT_BROWSER_CHROME="$stub/chrome"
export AGENT_BROWSER_WAIT_TRIES=2
export READY="$work/ready"
export REAL_LOG="$work/real.log"
export CHROME_LOG="$work/chrome.log"

# 1. browser command: Chrome starts on the wrapper port, CLI args pass through
t="launch"; : >"$REAL_LOG"; : >"$CHROME_LOG"; rm -f "$READY"
MAKE_READY="$READY" bash "$wrap" open https://example.com
eq "$?" 0
has "$CHROME_LOG" "--remote-debugging-port=9222"
has "$CHROME_LOG" "--no-sandbox"
eq "$(cat "$REAL_LOG")" "open https://example.com"

# 2. commands that need no browser skip Chrome
t="pass-through"; : >"$REAL_LOG"; : >"$CHROME_LOG"; rm -f "$READY"
bash "$wrap" --version
eq "$?" 0
eq "$(cat "$REAL_LOG")" "--version"
[[ -s "$CHROME_LOG" ]] && { echo "FAIL($t): Chrome started for --version" >&2; fail=1; }
: >"$REAL_LOG"
bash "$wrap" read https://example.com
eq "$(cat "$REAL_LOG")" "read https://example.com"
: >"$REAL_LOG"
bash "$wrap" connect 9333
eq "$(cat "$REAL_LOG")" "connect 9333"

# 3. Chrome already listening: no relaunch
t="reuse"; : >"$CHROME_LOG"; : >"$REAL_LOG"; : >"$READY"
bash "$wrap" open about:blank
eq "$?" 0
[[ -s "$CHROME_LOG" ]] && { echo "FAIL($t): Chrome relaunched" >&2; fail=1; }

# 4. Chrome never becomes ready: fail loudly with the browser log
t="launch-failure"; rm -f "$READY"; : >"$CHROME_LOG"; : >"$REAL_LOG"
err=$(bash "$wrap" open about:blank 2>&1 >/dev/null)
eq "$?" 1
[[ "$err" == *"did not accept CDP connections"* ]] || { echo "FAIL($t): no error: $err" >&2; fail=1; }
[[ -s "$REAL_LOG" ]] && { echo "FAIL($t): CLI ran without CDP" >&2; fail=1; }

# 5. missing CLI is reported
t="missing-cli"; err=$(AGENT_BROWSER_REAL="$work/nope" bash "$wrap" open about:blank 2>&1 >/dev/null)
eq "$?" 1
[[ "$err" == *"not found"* ]] || { echo "FAIL($t): no error" >&2; fail=1; }

if [[ $fail -ne 0 ]]; then
  echo "FAILED"
  exit 1
fi
echo "PASS"
