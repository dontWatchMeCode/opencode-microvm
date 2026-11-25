#!/usr/bin/env bash
# Generates the Gitea CLI (tea) login and git credential helper from the
# environment, then hands off to the container command.
# - Config: ${XDG_CONFIG_HOME:-$HOME/.config}/tea/config.yml, mode 0600. A
#   `.entrypoint-managed` sidecar marks a config written here; foreign configs
#   are kept and an unchanged managed config is not rewritten.
# - Git: a URL-scoped credential.<url>.helper runs `tea login helper`, so no
#   plaintext ~/.git-credentials is written.
# Variable reference: README ("Startup configuration"). Setup is best effort: failures warn and
# the command still runs.
set -euo pipefail

warn() { echo "entrypoint: $*" >&2; }

truthy() { case "${1:-0}" in 1 | [Tt][Rr][Uu][Ee] | [Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac; }

valid_name() { [[ ${1:-} =~ ^[A-Za-z0-9_.@-]+$ ]]; }

yaml_q() { printf "'%s'" "${1//\'/\'\'}"; }

trim() {
  local s=$1
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

resolve_tea() {
  if [[ -x /usr/local/bin/tea ]]; then
    printf '%s' /usr/local/bin/tea
  else
    command -v tea 2>/dev/null || true
  fi
}

setup_git_auth() {
  local url=$1 insecure=$2 all_logins=$3 tea_bin

  # insecure also relaxes git's TLS check for this URL (and is unset on a later
  # secure run, see configure_gitea)
  if [[ $insecure -eq 1 ]]; then
    git config --global "http.${url}.sslVerify" false || warn "could not disable TLS verification for ${url}"
  fi

  tea_bin=$(resolve_tea)
  if [[ -z $tea_bin ]]; then
    warn "tea not found; git HTTPS auth is not configured"
    return 0
  fi
  if [[ $all_logins -eq 1 ]]; then
    "$tea_bin" logins helper setup >/dev/null 2>&1 ||
      warn "could not register the git credential helper; run 'tea logins helper setup' manually"
  fi
  git config --global --replace-all "credential.${url}.helper" "!${tea_bin} login helper" ||
    warn "could not register the git credential helper for ${url}"
}

# true when the managed config already holds the requested login, so it is left
# untouched (extra logins added by tea survive restarts)
config_current() {
  local name_line url_line token_line user_line
  name_line="  - name: $(yaml_q "$login")"
  url_line="    url: $(yaml_q "$url")"
  token_line="    token: $(yaml_q "$token")"
  user_line="    user: $(yaml_q "$user")"

  grep -qxF "$name_line" "$tea_config" &&
    grep -qxF "$url_line" "$tea_config" &&
    grep -qxF "$token_line" "$tea_config" &&
    grep -qxF "$user_line" "$tea_config" || return 1

  if [[ $insecure -eq 1 ]]; then
    grep -qxF "    insecure: true" "$tea_config"
  else
    if grep -qxF "    insecure: true" "$tea_config"; then return 1; fi
    return 0
  fi
}

configure_gitea() {
  local url token login user insecure=0 managed=0 scheme
  local curl_args tea_dir tea_config sidecar tmp

  url=$(trim "${GITEA_URL:-}")
  token=$(trim "${GITEA_TOKEN:-}")
  login=$(trim "${GITEA_LOGIN:-default}")
  user=$(trim "${GITEA_USER:-}")

  if [[ -z $url || -z $token ]]; then
    warn "GITEA_URL and GITEA_TOKEN must be set together; skipping Gitea setup"
    return 0
  fi
  if [[ ! $token =~ ^[A-Za-z0-9_.~+/=-]+$ ]]; then
    warn "ignoring GITEA_TOKEN: unexpected characters"
    return 0
  fi

  if truthy "${GITEA_INSECURE:-0}"; then insecure=1; fi

  if [[ $url != *://* ]]; then
    if [[ $url == *:* ]]; then
      warn "ignoring invalid GITEA_URL (expected https://host[/path])"
      return 0
    fi
    url="https://${url}"
  fi
  scheme=${url%%://*}
  url="${scheme,,}${url#"$scheme"}"
  while [[ $url == */ ]]; do url=${url%/}; done

  if [[ ! $url =~ ^https?://[^/[:space:]@]+(/[^[:space:]]*)?$ ]]; then
    warn "ignoring invalid GITEA_URL (expected https://host[/path])"
    return 0
  fi
  if [[ ${url%%://*} != https && $insecure -eq 0 ]]; then
    warn "ignoring GITEA_URL using ${url%%://*}: refusing to send the token unencrypted (set GITEA_INSECURE=1 to allow)"
    return 0
  fi
  if ! valid_name "$login"; then
    warn "ignoring GITEA_LOGIN: allowed characters are letters, digits, _ . @ -"
    return 0
  fi

  # keep a previous insecure run from leaving TLS verification off
  if [[ $insecure -eq 0 ]]; then
    git config --global --unset-all "http.${url}.sslVerify" 2>/dev/null || true
  fi

  if [[ -z $user ]]; then
    curl_args=(-fsS --max-time 10)
    if [[ $insecure -eq 1 ]]; then curl_args+=(-k); fi
    user=$(printf 'header = "Authorization: token %s"\n' "$token" |
      curl "${curl_args[@]}" --config - "${url}/api/v1/user" 2>/dev/null |
      python3 -c 'import json,sys; print(json.load(sys.stdin).get("login", ""))' 2>/dev/null || true)
    user=$(trim "${user:-}")
    if [[ -z $user ]]; then
      warn "could not determine the Gitea user from ${url}; set GITEA_USER and restart"
      return 0
    fi
  fi
  if ! valid_name "$user"; then
    warn "ignoring invalid Gitea username; set GITEA_USER"
    return 0
  fi

  tea_dir="${XDG_CONFIG_HOME:-${HOME:-/root}/.config}/tea"
  tea_config="${tea_dir}/config.yml"
  sidecar="${tea_dir}/.entrypoint-managed"

  if [[ -d $tea_config ]]; then
    warn "${tea_config} is a directory; skipping Gitea setup"
    return 0
  fi
  if [[ -f $sidecar ]]; then managed=1; fi
  # A foreign config (no sidecar) is never touched unless GITEA_FORCE_CONFIG is
  # set; git auth is still registered below so the token stays usable.
  if [[ -e $tea_config && $managed -eq 0 ]] && ! truthy "${GITEA_FORCE_CONFIG:-0}"; then
    warn "keeping existing ${tea_config} (not managed here); set GITEA_FORCE_CONFIG=1 to replace it"
    setup_git_auth "$url" "$insecure" 1
    return 0
  fi
  if [[ $managed -eq 1 ]] && [[ -f $tea_config ]] && config_current; then
    setup_git_auth "$url" "$insecure" 0
    return 0
  fi

  if ! mkdir -p "$tea_dir"; then
    warn "cannot create ${tea_dir}; skipping Gitea setup"
    return 0
  fi
  if ! tmp=$(mktemp "${tea_dir}/.config.XXXXXX"); then
    warn "cannot write to ${tea_dir}; skipping Gitea setup"
    return 0
  fi
  if ! {
    echo "logins:"
    echo "  - name: $(yaml_q "$login")"
    echo "    url: $(yaml_q "$url")"
    echo "    token: $(yaml_q "$token")"
    echo "    user: $(yaml_q "$user")"
    if [[ $insecure -eq 1 ]]; then echo "    insecure: true"; fi
    echo "    default: true"
  } >"$tmp"; then
    warn "cannot write ${tea_config}; skipping Gitea setup"
    rm -f "$tmp"
    return 0
  fi
  if ! mv -fT "$tmp" "$tea_config"; then
    warn "cannot replace ${tea_config}; skipping Gitea setup"
    rm -f "$tmp"
    return 0
  fi
  rm -f "$sidecar"
  (umask 077 && : >"$sidecar") || warn "cannot mark ${tea_config} as managed"

  setup_git_auth "$url" "$insecure" 0
}

if [[ -n "${GITEA_URL:-}" || -n "${GITEA_TOKEN:-}" ]]; then
  configure_gitea
fi

if [[ $# -eq 0 ]]; then
  warn "no command supplied"
  exit 1
fi

exec "$@"
