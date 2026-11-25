#!/usr/bin/env bash
# Generates Gitea CLI (tea) + git credential config from environment variables,
# then hands off to the container command.
#
#   GITEA_URL       base URL, e.g. https://gitea.example.com   (required)
#   GITEA_TOKEN     personal access token                      (required)
#   GITEA_USER      username; discovered via the API if omitted
#   GITEA_LOGIN     name of the tea login entry (default: default)
#   GITEA_INSECURE  set to 1 to skip TLS verification
set -euo pipefail

if [[ -n "${GITEA_URL:-}" && -z "${GITEA_TOKEN:-}" ]] \
  || [[ -z "${GITEA_URL:-}" && -n "${GITEA_TOKEN:-}" ]]; then
  echo "entrypoint: GITEA_URL and GITEA_TOKEN must be set together; skipping tea setup" >&2
fi

if [[ -n "${GITEA_URL:-}" && -n "${GITEA_TOKEN:-}" ]]; then
  url="${GITEA_URL%/}"
  host_path="${url#*://}"
  host="${host_path%%/*}"
  login="${GITEA_LOGIN:-default}"

  user="${GITEA_USER:-}"
  if [[ -z "$user" ]]; then
    user="$(curl -fsS --max-time 10 \
      -H "Authorization: token ${GITEA_TOKEN}" \
      "${url}/api/v1/user" 2>/dev/null \
      | grep -o '"login":"[^"]*"' | head -n1 | cut -d'"' -f4 || true)"
  fi
  user="${user:-gitea}"

  mkdir -p "${HOME}/.config/tea"
  umask 077

  {
    echo "logins:"
    echo "  - name: ${login}"
    echo "    url: ${url}"
    echo "    token: ${GITEA_TOKEN}"
    echo "    user: ${user}"
    if [[ "${GITEA_INSECURE:-0}" == "1" ]]; then
      echo "    insecure: true"
    fi
    echo "    default: true"
  } > "${HOME}/.config/tea/config.yml"

  # Let git push/pull over HTTPS non-interactively with the same token.
  git config --global credential.helper store
  git config --global "credential.${url}.username" "${user}"
  printf 'https://%s:%s@%s\n' "${user}" "${GITEA_TOKEN}" "${host}" \
    > "${HOME}/.git-credentials"

  echo "entrypoint: configured tea login '${login}' for ${url} (user: ${user})"
fi

exec "$@"
