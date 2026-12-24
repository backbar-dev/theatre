#!/usr/bin/env bash
# CI check for the declared alert token (run from the repo root):
#
#   bash apps/ntfy/smoke-declared-token.sh
#
# Starts the ntfy image this repo pins, through apps/ntfy/docker-compose.yml,
# with the admin user declared in NTFY_AUTH_USERS (bcrypt hash) and the token
# in NTFY_AUTH_TOKENS, exactly as `setup.sh ntfy-password` and the deploy
# render them. It then checks, against a deny-all server, that the token reads
# /v1/account (200), that publishing with the token succeeds (200) and that
# publishing without credentials is refused (403). A ntfy release that changes
# how declared users or tokens are read fails here, in the pull request that
# bumps the digest, and not at stage 9 of a provision.
set -euo pipefail

cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
project="ntfysmoke$$"
port="${NTFY_SMOKE_PORT:-18093}"
env_file=apps/ntfy/.env
[[ ! -e "$env_file" ]] || { echo "smoke: $env_file exists; refusing to overwrite it" >&2; exit 2; }
# shellcheck disable=SC2329  # run by the EXIT trap
cleanup() {
  rm -f "$env_file"
  DOMAIN=smoke.test docker compose -p "$project" -f apps/ntfy/docker-compose.yml -f "$work/override.yml" down -v >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

image="$(sed -n 's/^[[:space:]]*image: \(binwiederhier\/ntfy:[^[:space:]]*\)$/\1/p' apps/ntfy/docker-compose.yml | head -1)"
[[ -n "$image" ]] || { echo "smoke: no ntfy image in apps/ntfy/docker-compose.yml" >&2; exit 2; }

password="$(openssl rand -base64 33)"
token="tk_$(openssl rand -hex 15 | cut -c1-29)"
deploy_token="tk_$(openssl rand -hex 15 | cut -c1-29)"
# The hash is made by the pinned image itself, with the password on stdin.
# shellcheck disable=SC2016  # a regular expression, not an expansion
hash="$(printf '%s\n%s\n' "$password" "$password" | docker run --rm -i "$image" user hash 2>/dev/null | grep -Eo '\$2[ayb]\$[0-9]+\$[./A-Za-z0-9]{53}' | tail -1)"
[[ -n "$hash" ]] || { echo "smoke: could not make a bcrypt hash with $image" >&2; exit 1; }
( umask 077
  {
    printf 'NTFY_ADMIN_PASSWORD=%s\n' "$password"
    printf "NTFY_AUTH_USERS='admin:%s:admin,deploy-trigger:%s:user'\n" "$hash" "$hash"
    printf 'NTFY_AUTH_TOKENS=admin:%s,deploy-trigger:%s\n' "$token" "$deploy_token"
    printf 'NTFY_AUTH_ACCESS=deploy-trigger:deploy-smoke:rw\n'
  } > "$env_file" )
cat > "$work/override.yml" <<YML
services:
  ntfy:
    ports: !override
      - "127.0.0.1:${port}:8080"
YML

DOMAIN=smoke.test docker compose -p "$project" -f apps/ntfy/docker-compose.yml -f "$work/override.yml" up -d --wait ntfy >/dev/null 2>&1

# The token goes to curl as a config file on stdin, never as an argument.
status() {  # status <label> <with token: 1|0> <curl args...>
  local with="$2" code; shift 2
  if [[ "$with" == 1 ]]; then
    code="$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -s -o /dev/null -w '%{http_code}' -K - "$@")"
  else
    code="$(curl -s -o /dev/null -w '%{http_code}' "$@")"
  fi
  printf '%s' "$code"
}
fail=0
check() { if [[ "$2" == "$3" ]]; then echo "ok: $1 ($2)"; else echo "FAIL: $1: wanted $3, got $2"; fail=1; fi; }
check "GET /v1/account with the declared token" "$(status account 1 "http://127.0.0.1:$port/v1/account")" 200
check "publish with the declared token" "$(status publish 1 -d hi "http://127.0.0.1:$port/alerts")" 200
check "publish without credentials" "$(status anon 0 -d hi "http://127.0.0.1:$port/alerts")" 403
# The deploy-trigger user, as setup.sh deploy-trigger declares it, may use its
# own topic and no other.
token="$deploy_token"
check "publish to the deploy topic as deploy-trigger" "$(status deploy 1 -d hi "http://127.0.0.1:$port/deploy-smoke")" 200
check "publish to the alerts topic as deploy-trigger" "$(status other 1 -d hi "http://127.0.0.1:$port/alerts")" 403
exit "$fail"
