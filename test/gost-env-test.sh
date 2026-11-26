#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset GOST_LISTEN GOST_FORWARD
cat >"$work/gost" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$GOST_TEST_ARGS"
exit "${GOST_TEST_EXIT:-0}"
EOF
chmod +x "$work/gost"
export PATH="$work:$PATH" GOST_TEST_ARGS="$work/args"

bash "$root/gost-env.sh"
printf '%s\n' -L auto://0.0.0.0:1080 >"$work/expected"
diff -u "$work/expected" "$work/args"

GOST_LISTEN='http://user:password@0.0.0.0:1080' \
  GOST_FORWARD='socks5://upstream:1080?timeout=10s&keepalive=true' \
  bash "$root/gost-env.sh" -D
printf '%s\n' -L 'http://user:password@0.0.0.0:1080' \
  -F 'socks5://upstream:1080?timeout=10s&keepalive=true' -D >"$work/expected"
diff -u "$work/expected" "$work/args"

# Metacharacters must remain literal, not execute.
# shellcheck disable=SC2016
GOST_LISTEN='$(exit 99); echo unsafe' bash "$root/gost-env.sh"
# shellcheck disable=SC2016
printf '%s\n' -L '$(exit 99); echo unsafe' >"$work/expected"
diff -u "$work/expected" "$work/args"

status=0
GOST_TEST_EXIT=42 bash "$root/gost-env.sh" || status=$?
[[ "$status" == 42 ]]
echo 'GOST environment tests passed'
