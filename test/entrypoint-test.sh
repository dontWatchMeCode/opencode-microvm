#!/usr/bin/env bash
# Offline tests for docker-entrypoint.sh. Run: bash test/entrypoint-test.sh
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
ep="$root/docker-entrypoint.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset GITEA_URL GITEA_TOKEN GITEA_USER GITEA_LOGIN GITEA_INSECURE GITEA_FORCE_CONFIG
fail=0
t=""

eq() { [[ "$1" == "$2" ]] || { echo "FAIL($t): expected [$2], got [$1]" >&2; fail=1; }; }
has() { grep -qF -- "$2" "$1" || { echo "FAIL($t): $1 lacks [$2]" >&2; fail=1; }; }
lacks() { grep -qF -- "$2" "$1" && { echo "FAIL($t): $1 has [$2]" >&2; fail=1; }; }
mode() { stat -c %a "$1"; }
newhome() { h="$work/h$RANDOM$RANDOM"; mkdir -p "$h"; export HOME="$h"; }

stub="$work/stub"
mkdir -p "$stub"
cat >"$stub/curl" <<'STUB'
#!/usr/bin/env bash
[[ -n ${STUB_LOG:-} ]] && echo "$*" >>"$STUB_LOG"
cat >/dev/null 2>&1 || true
[[ -n ${FAIL_CURL:-} ]] && exit 22
printf '{"id":1,"login":"alice","login_name":"alice"}\n'
STUB
chmod +x "$stub/curl"

# dockerd/docker stubs: the entrypoint starts the daemon and polls `docker info`.
# STUB_DOCKER_READY=1 keeps the unrelated tests past the poll without waiting.
cat >"$stub/dockerd" <<'STUB'
#!/usr/bin/env bash
[[ -n ${STUB_DOCKER_LOG:-} ]] && echo "dockerd $*" >>"$STUB_DOCKER_LOG"
[[ ${STUB_DOCKER_EXIT:-0} == 0 ]] || exit 1
trap 'kill "$sleeper" 2>/dev/null; [[ -z ${STUB_DOCKER_LOG:-} ]] || echo daemon-stopped >>"$STUB_DOCKER_LOG"; exit 0' TERM
/bin/sleep 60 &
sleeper=$!
wait "$sleeper"
STUB
cat >"$stub/docker" <<'STUB'
#!/usr/bin/env bash
[[ -n ${STUB_DOCKER_LOG:-} ]] && echo "docker $*" >>"$STUB_DOCKER_LOG"
[[ ${STUB_DOCKER_READY:-0} == 1 ]]
STUB
chmod +x "$stub/dockerd" "$stub/docker"
export STUB_DOCKER_READY=1
# A fast clock for failure-path checks.
fast="$work/fast"
mkdir -p "$fast"
printf '#!/usr/bin/env bash\nexec /bin/sleep 0.02\n' >"$fast/sleep"
chmod +x "$fast/sleep"
export PATH="$stub:$PATH"

# 1. no Gitea vars: no config, command runs with its own status
t="no-vars"; newhome
bash "$ep" bash -c 'exit 42'
eq "$?" 42
[[ -e "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): config created" >&2; fail=1; }

# 2. only one var: warning, no config, still starts
t="one-var"; newhome
err=$(GITEA_URL=https://gitea.example.com bash "$ep" true 2>&1 >/dev/null)
eq "$?" 0
[[ "$err" == *"must be set together"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }
[[ -e "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): config created" >&2; fail=1; }

# 3. both vars: 600 config, quoted, helper registered, nothing else clobbered
t="configure"; newhome
printf '[user]\n\tname = Host User\n' >"$h/.gitconfig"
STUB_LOG="$work/stub.log" GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice \
  bash "$ep" true
eq "$?" 0
cfg="$h/.config/tea/config.yml"
eq "$(mode "$cfg")" 600
has "$cfg" "url: 'https://gitea.example.com'"
has "$cfg" "token: 'tok'"
has "$cfg" "user: 'alice'"
has "$cfg" "default: true"
has "$h/.gitconfig" "name = Host User"
has "$h/.gitconfig" "login helper"
has "$h/.gitconfig" '[credential "https://gitea.example.com"]'
[[ -e "$h/.git-credentials" ]] && { echo "FAIL($t): plaintext credentials written" >&2; fail=1; }
[[ -s "$work/stub.log" ]] && { echo "FAIL($t): discovery ran despite GITEA_USER" >&2; fail=1; }

# 4. user discovery from API JSON
t="discovery"; newhome
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok bash "$ep" true
has "$h/.config/tea/config.yml" "user: 'alice'"

# 5. discovery failure: warn, no config (no invented or empty user)
t="discovery-fail"; newhome
err=$(FAIL_CURL=1 GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok bash "$ep" true 2>&1 >/dev/null)
eq "$?" 0
[[ "$err" == *"set GITEA_USER"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }
[[ -e "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): config written without user" >&2; fail=1; }

# 6. URL normalization and scheme rules
t="url-trim"; newhome
GITEA_URL="  gitea.example.com///  " GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true
has "$h/.config/tea/config.yml" "url: 'https://gitea.example.com'"
t="url-degenerate"; newhome
err=$(GITEA_URL="https://" GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"invalid GITEA_URL"* ]] || { echo "FAIL($t): degenerate URL accepted: $err" >&2; fail=1; }
[[ -e "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): config written" >&2; fail=1; }
t="url-uppercase"; newhome
GITEA_URL=HTTPS://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true
has "$h/.config/tea/config.yml" "url: 'https://gitea.example.com'"
t="url-single-slash"; newhome
err=$(GITEA_URL=https:/gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"invalid GITEA_URL"* ]] || { echo "FAIL($t): single-slash URL accepted: $err" >&2; fail=1; }
t="url-userinfo"; newhome
err=$(GITEA_URL=https://user:tok@gitea.example GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"invalid GITEA_URL"* ]] || { echo "FAIL($t): userinfo URL accepted: $err" >&2; fail=1; }
t="url-http-refused"; newhome
err=$(GITEA_URL=http://plain.example GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"refusing to send the token unencrypted"* ]] || { echo "FAIL($t): http not refused" >&2; fail=1; }
[[ -e "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): http config written" >&2; fail=1; }
t="url-http-insecure"; newhome
GITEA_URL=http://plain.example GITEA_TOKEN=tok GITEA_USER=alice GITEA_INSECURE=1 bash "$ep" true
has "$h/.config/tea/config.yml" "url: 'http://plain.example'"

# 7. invalid values rejected; valid config parses in tea
t="quoting"; newhome
err=$(GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice GITEA_LOGIN='a: b' \
  bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"ignoring GITEA_LOGIN"* ]] || { echo "FAIL($t): bad login accepted" >&2; fail=1; }
t="token-charset"; newhome
err=$(GITEA_URL=https://gitea.example.com GITEA_TOKEN='to#k' GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"unexpected characters"* ]] || { echo "FAIL($t): bad token accepted: $err" >&2; fail=1; }
t="tea-parses"; newhome
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok_1-2.3 GITEA_USER=alice bash "$ep" true
if command -v tea >/dev/null; then
  tea_out=$(HOME="$h" tea logins ls 2>&1)
  [[ "$tea_out" == *alice* ]] || { echo "FAIL($t): tea cannot parse config: $tea_out" >&2; fail=1; }
fi

# 8. foreign config preserved, git helper still registered for our URL
t="foreign"; newhome
mkdir -p "$h/.config/tea"
printf 'logins: []\n' >"$h/.config/tea/config.yml"
err=$(GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
[[ "$err" == *"keeping existing"* ]] || { echo "FAIL($t): no warning" >&2; fail=1; }
eq "$(cat "$h/.config/tea/config.yml")" "logins: []"
has "$h/.gitconfig" "login helper"

# 9. rotation works after the config is rewritten (as tea does), sidecar marker
t="rotation"; newhome
GITEA_URL=https://gitea.example.com GITEA_TOKEN=old GITEA_USER=alice bash "$ep" true
GITEA_URL=https://gitea.example.com GITEA_TOKEN=new GITEA_USER=alice bash "$ep" true
has "$h/.config/tea/config.yml" "token: 'new'"
printf 'logins: []\n' >"$h/.config/tea/config.yml"
GITEA_URL=https://gitea.example.com GITEA_TOKEN=third GITEA_USER=alice bash "$ep" true 2>/dev/null
has "$h/.config/tea/config.yml" "token: 'third'"

# 9b. an unchanged config is left alone, so extra logins survive restarts
t="preserve-logins"; newhome
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true
printf "  - name: 'work'\n" >>"$h/.config/tea/config.yml"
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true
has "$h/.config/tea/config.yml" "name: 'work'"

# 10. umask does not leak into the container command
t="umask"; newhome
parent_umask=$(umask)
child=$(GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" bash -c umask)
eq "$child" "$parent_umask"
eq "$(mode "$h/.config/tea/config.yml")" 600

# 11. config path is a directory: warning, container still starts
t="config-is-dir"; newhome
mkdir -p "$h/.config/tea/config.yml"
err=$(GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>&1 >/dev/null)
eq "$?" 0
[[ "$err" == *"is a directory; skipping Gitea setup"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }

# 12. XDG_CONFIG_HOME without HOME
t="xdg"; newhome
xdg="$work/xdg$RANDOM"
env -i XDG_CONFIG_HOME="$xdg" PATH="$PATH" GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok \
  GITEA_USER=alice bash "$ep" true 2>/dev/null
eq "$?" 0
eq "$(mode "$xdg/tea/config.yml")" 600

# 13. insecure: -k for discovery, sslVerify off, and revoked on a later secure run
t="insecure"; newhome
STUB_LOG="$work/k.log" GITEA_URL=https://selfsigned.example GITEA_TOKEN=tok GITEA_INSECURE=1 \
  bash "$ep" true
has "$work/k.log" "-k"
has "$h/.config/tea/config.yml" "insecure: true"
has "$h/.gitconfig" "sslVerify = false"
GITEA_URL=https://selfsigned.example GITEA_TOKEN=tok GITEA_INSECURE=0 bash "$ep" true
lacks "$h/.gitconfig" "sslVerify = false"

# 14. no command
t="no-command"; newhome
err=$(bash "$ep" 2>&1 >/dev/null)
eq "$?" 1
[[ "$err" == *"no command supplied"* ]] || { echo "FAIL($t): no message" >&2; fail=1; }

# 15. subpath install: helper answers for the host
t="subpath"; newhome
GITEA_URL=https://gitea.example.com/gitea GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true
if command -v tea >/dev/null; then
  out=$(printf 'url=https://gitea.example.com/gitea/repo.git\n\n' | HOME="$h" git credential fill 2>&1)
  [[ "$out" == *"username=alice"* && "$out" == *"password=tok"* ]] ||
    { echo "FAIL($t): helper did not return token: $out" >&2; fail=1; }
fi

# 16. symlinks are never followed (only replaced on a forced write)
t="symlink-config"; newhome
mkdir -p "$h/.config/tea"
victim="$work/victim"
printf 'victim\n' >"$victim"
ln -s "$victim" "$h/.config/tea/config.yml"
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>/dev/null
eq "$(cat "$victim")" "victim"
[[ -L "$h/.config/tea/config.yml" ]] || { echo "FAIL($t): foreign symlink replaced" >&2; fail=1; }
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice GITEA_FORCE_CONFIG=1 \
  bash "$ep" true 2>/dev/null
eq "$(cat "$victim")" "victim"
[[ -L "$h/.config/tea/config.yml" ]] && { echo "FAIL($t): forced write kept symlink" >&2; fail=1; }
eq "$(mode "$h/.config/tea/config.yml")" 600

t="symlink-sidecar"; newhome
mkdir -p "$h/.config/tea"
printf 'keep\n' >"$work/sidecar-victim"
ln -s "$work/sidecar-victim" "$h/.config/tea/.entrypoint-managed"
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice bash "$ep" true 2>/dev/null
eq "$(cat "$work/sidecar-victim")" "keep"

# 17. force replaces a foreign config (truthy flag)
t="force"; newhome
mkdir -p "$h/.config/tea"
printf 'logins: []\n' >"$h/.config/tea/config.yml"
GITEA_URL=https://gitea.example.com GITEA_TOKEN=tok GITEA_USER=alice GITEA_FORCE_CONFIG=true \
  bash "$ep" true
has "$h/.config/tea/config.yml" "token: 'tok'"

# 18. dockerd and its readiness check run before the command; daemon is stopped afterward
t="dockerd-start"; newhome
STUB_DOCKER_LOG="$work/dockerd.log" bash "$ep" "$BASH" -c "echo command >>'$work/dockerd.log'"
eq "$?" 0
has "$work/dockerd.log" "docker --host unix:///var/run/docker.sock info"
has "$work/dockerd.log" "dockerd"
eq "$(tail -n2 "$work/dockerd.log")" $'command\ndaemon-stopped'

# 19. dockerd missing: warning, container still starts
t="dockerd-missing"; newhome
err=$(PATH="$fast" "$BASH" "$ep" "$BASH" -c 'exit 42' 2>&1 >/dev/null)
eq "$?" 42
[[ "$err" == *"dockerd not installed"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }

# 20. dockerd exits: warning without waiting for the readiness deadline
t="dockerd-exited"; newhome
err=$(STUB_DOCKER_EXIT=1 STUB_DOCKER_READY=0 PATH="$fast:$PATH" "$BASH" "$ep" "$BASH" -c 'exit 42' 2>&1 >/dev/null)
eq "$?" 42
[[ "$err" == *"dockerd exited during startup"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }

# 21. dockerd stays alive but does not answer: bounded wait, command still runs
t="dockerd-not-ready"; newhome
err=$(STUB_DOCKER_READY=0 "$BASH" "$ep" "$BASH" -c 'exit 42' 2>&1 >/dev/null)
eq "$?" 42
[[ "$err" == *"dockerd did not become ready"* ]] || { echo "FAIL($t): no warning: $err" >&2; fail=1; }

# 22. TERM is forwarded to the command and dockerd, and the entrypoint waits for both
t="shutdown"; newhome
export shutdown_log="$work/shutdown.log"
STUB_DOCKER_LOG="$shutdown_log" bash "$ep" "$BASH" -c '
  trap "kill \$sleeper 2>/dev/null; echo command-stopped >>\"\$shutdown_log\"; exit 0" TERM
  /bin/sleep 60 &
  sleeper=$!
  echo command-ready >>"$shutdown_log"
  wait "$sleeper"
' &
ep_pid=$!
for _ in {1..100}; do
  grep -q '^command-ready$' "$shutdown_log" 2>/dev/null && break
  sleep 0.02
done
has "$shutdown_log" command-ready
kill -TERM "$ep_pid"
wait "$ep_pid"
eq "$?" 143
has "$shutdown_log" command-stopped
has "$shutdown_log" daemon-stopped

# 23. Running alongside Docker does not consume or close the command's stdin.
t="stdin"; newhome
out=$(printf 'input\n' | bash "$ep" cat)
eq "$?" 0
eq "$out" input

if [[ $fail -ne 0 ]]; then
  echo "FAILED"
  exit 1
fi
echo "PASS"
