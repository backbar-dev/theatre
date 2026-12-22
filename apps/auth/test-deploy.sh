#!/usr/bin/env bash
# CI check for apps/auth/deploy.sh (run from the repo root, with the scaffold
# submodule checked out):
#
#   bash apps/auth/test-deploy.sh
#
# Writes each form of the mail settings that Compose accepts, asks Compose
# what the gateway would be given, and checks that the hook passes when that
# relay is granted and stops the deploy when another one is. It starts no
# container.
set -euo pipefail

cd "$(dirname "$0")/../.."
repo="$PWD"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/apps/auth"
ln -s "$repo/scaffold" "$work/scaffold"
cd "$work"
echo 'egress_enforced: true' > .scaffold-server.yml
printf 'include:\n  - apps/auth/docker-compose.yml\n' > docker-compose.yml
fails=0

grant() {  # grant HOSTS: the compose file with a marker for them
  printf '# scaffold-egress: %s -- test\nservices:\n  auth:\n    image: example\n    env_file: ./.env\n' "$1" > apps/auth/docker-compose.yml
}
check() {  # check pass|stop NAME [TEXT]: run the hook, and look for TEXT in what it prints
  local got=pass
  bash "$repo/apps/auth/deploy.sh" > out 2>&1 || got=stop
  if [[ "$got" == "$1" ]] && grep -qF -- "${3:-}" <(cat out; echo); then echo "ok: $2"; else
    echo "FAIL: $2: expected $1, got $got: $(cat out)"; fails=$((fails + 1)); fi
}
form() {  # form SETTINGS: the hook must read them as Compose does
  local relay
  printf '%b\n' "$1" > apps/auth/.env
  grant smtp.example.org:587
  relay="$(docker compose config --format json | python3 -c '
import json, sys
e = json.load(sys.stdin)["services"]["auth"]["environment"]
print((e.get("SMTP_HOST") or "").lower().rstrip(".") + ":" + (e.get("SMTP_PORT") or "587"))')"
  if [[ "$relay" != smtp.example.org:587 ]]; then
    echo "FAIL: Compose reads $1 as $relay"; fails=$((fails + 1)); return
  fi
  check pass "$1"
  grant other.example.org:587
  check stop "$1, with another relay granted" "# scaffold-egress: smtp.example.org:587 -- "
}

form 'SMTP_HOST=smtp.example.org\nSMTP_PORT=587'
form 'SMTP_HOST=smtp.example.org # the relay\nSMTP_PORT=587 # STARTTLS'
form 'SMTP_HOST="smtp.example.org" # the relay\nSMTP_PORT="587"'
form "SMTP_HOST='smtp.example.org' # the relay\nSMTP_PORT='587'"
form 'SMTP_HOST= smtp.example.org\nSMTP_PORT= "587"'
form 'SMTP_HOST= smtp.example.org # the relay\nSMTP_PORT= 587 # STARTTLS'
form 'SMTP_HOST= smtp.example.org  \nSMTP_PORT= 587  '
form 'export SMTP_HOST=smtp.example.org\nexport SMTP_PORT=587'
form 'SMTP_HOST = smtp.example.org\nSMTP_PORT = 587'
form 'SMTP_HOST=SMTP.example.org.\nSMTP_PORT='
form 'SMTP_HOST=old.example.org\n# SMTP_HOST=older.example.org\nSMTP_HOST=smtp.example.org'

grant other.example.org:587
echo 'EMAIL_BACKEND=log' > apps/auth/.env; check pass "log sends no email"
echo 'EMAIL_BACKEND=capture' > apps/auth/.env; check pass "capture sends no email"
echo 'EMAIL_BACKEND=resend' > apps/auth/.env; check stop "Resend, not granted" "# scaffold-egress: api.resend.com -- "
grant api.resend.com; check pass "Resend, granted"
printf 'SMTP_HOST=smtp.example.org\nSMTP_PORT=2525\n' > apps/auth/.env; check stop "a port that cannot be granted" "Set SMTP_PORT to 587"
echo 'EMAIL_BACKEND=smtp' > apps/auth/.env; check stop "no relay set" "SMTP_HOST is not set"
echo 'egress_enforced: false' > .scaffold-server.yml; check pass "outbound access is open"
echo 'egress_enforced: true' > .scaffold-server.yml
echo 'services: {}' > docker-compose.yml; check pass "sign-in is off"

(( fails == 0 )) || { echo "$fails check(s) failed" >&2; exit 1; }
echo "the gateway's deploy hook reads its mail settings as Compose does"
