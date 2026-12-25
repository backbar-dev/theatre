#!/usr/bin/env bash
# CI check for apps/auth/deploy.sh (run from the repo root, with the scaffold
# submodule checked out):
#
#   bash apps/auth/test-deploy.sh
#
# Writes each form of the mail settings that Compose accepts, asks Compose
# what the gateway would be given, and checks that the hook passes when that
# relay is granted and stops the deploy when another one is. It also checks
# that a server that is not fully set up is stopped with the reason, and that
# nothing pasted into the wrong setting is printed. The gateway's own check is
# run in the pinned image, without the rest of the stack.
set -euo pipefail

cd "$(dirname "$0")/../.."
repo="$PWD"
work="$(mktemp -d)"
project="auth-hook-$$"
image="$(sed -n 's/^    image: //p' apps/auth/docker-compose.yml)"
cleanup() {
  (cd "$work" && docker compose -p "$project" down -v --remove-orphans >/dev/null 2>&1) || true
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/apps/auth" "$work/.generated/caddy"
ln -s "$repo/scaffold" "$work/scaffold"
cd "$work"
export COMPOSE_PROJECT_NAME="$project"
enforce() { echo "egress_enforced: $1" > .scaffold-server.yml; }
enforce true
printf 'include:\n  - apps/auth/docker-compose.yml\n' > docker-compose.yml
roles() { cp "$repo/.generated/caddy/app-roles.tsv" .generated/caddy/; }
roles
fails=0

grant() {  # grant HOSTS: the compose file with a marker for them
  cat > apps/auth/docker-compose.yml <<EOF
# scaffold-egress: $1 -- test
services:
  auth:
    image: $image
    env_file: ./.env
    environment:
      - DOMAIN=example.org
      - AUTH_PUBLIC_URL=https://auth.example.org
      - TOTP_ENABLED=true
      - APP_ROLES_FILE=/roles.tsv
      - AUTH_SIGNING_KEYS_FILE=/etc/vps-auth/signing-keys.pub
    volumes:
      - ../../.generated/caddy/app-roles.tsv:/roles.tsv:ro
      - type: bind
        source: ./signing-keys.pub
        target: /etc/vps-auth/signing-keys.pub
        read_only: true
        bind:
          create_host_path: false
EOF
}
session="$(openssl rand -hex 32)"
# A fresh pair for this temporary server only. The first line is private.
pair="$(docker run --rm --network none "$image" -gen-signing-key)"
{ read -r signing; read -r public; } <<<"$pair"
printf '%s\n' "$public" > apps/auth/signing-keys.pub
settings() {  # settings [LINES]: a full set of settings, and LINES after them
  printf '%s\n' ADMIN_EMAILS=alice@example.org "SESSION_SECRET=$session" "DATA_ENCRYPTION_KEY=$(openssl rand -hex 32)" \
    "AUTH_SIGNING_KEY=$signing" \
    "TOTP_SETUP_CODE=$(openssl rand -hex 16)" 'EMAIL_FROM=Sign-in <auth@example.org>' EMAIL_BACKEND=smtp > apps/auth/.env
  printf '%b\n' "${1-SMTP_HOST=smtp.example.org}" >> apps/auth/.env
}
without() { sed -i.bak "/^$1=/d" apps/auth/.env; }
check() {  # check pass|stop NAME [TEXT]: run the hook, and look for TEXT in what it prints
  local got=pass
  bash "$repo/apps/auth/deploy.sh" > out 2>&1 || got=stop
  if [[ "$got" == "$1" ]] && grep -qF -- "${3:-}" <(cat out; echo); then echo "ok: $2"; else
    echo "FAIL: $2: expected $1, got $got: $(cat out)"; fails=$((fails + 1)); fi
}
hidden() {  # hidden TEXT: the last check did not print it
  if grep -qiF -- "$1" out; then echo "FAIL: the hook printed a setting: $(cat out)"; fails=$((fails + 1)); fi
}
form() {  # form SETTINGS: the hook must read them as Compose does
  local relay
  settings "$1"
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

# Resend, and a setting in the wrong place.
settings 'EMAIL_BACKEND=resend\nRESEND_API_KEY=example'
check stop "Resend, not granted" "# scaffold-egress: api.resend.com -- "
grant api.resend.com; check pass "Resend, granted"
grant smtp.example.org:587
settings 'SMTP_HOST=smtp.example.org\nSMTP_PORT=2525'; check stop "a port that cannot be granted" "SMTP_PORT is 2525"
settings 'SMTP_HOST=smtp.example.org\nSMTP_PORT=pass-Word1'; check stop "a password in SMTP_PORT" "Set SMTP_PORT to 587"; hidden pass-word1
settings 'SMTP_HOST=smtp.example.org\nSMTP_PORT=5871234567'; check stop "a long number in SMTP_PORT" "Set SMTP_PORT to 587"; hidden 5871234567
for host in pass-Word1 'pass/word.example' 'a b.example.org' -x.example.org 192.0.2.10; do
  settings "SMTP_HOST=$host"; check stop "SMTP_HOST=$host" "is not a host name"; hidden "$host"
done
settings 'SMTP_HOST=smtp.example.org\nEMAIL_BACKEND=pass-Word1'; check stop "a password in EMAIL_BACKEND" "must be smtp or resend"; hidden pass-word1

# A server that is not fully set up.
rm apps/auth/.env; check stop "no settings at all" "missing from secrets/apps/auth/.env.sops: ADMIN_EMAILS, SESSION_SECRET, DATA_ENCRYPTION_KEY, AUTH_SIGNING_KEY, EMAIL_BACKEND, EMAIL_FROM, SMTP_HOST."
for key in ADMIN_EMAILS SESSION_SECRET DATA_ENCRYPTION_KEY EMAIL_BACKEND EMAIL_FROM SMTP_HOST; do
  settings; without "$key"; check stop "no $key" ".env.sops: $key."
done
settings; without AUTH_SIGNING_KEY
check stop "no signing key" ".env.sops: AUTH_SIGNING_KEY. For a new gateway, run bash scripts/setup.sh gateway-keys"
check stop "existing gateway needs a first signing key" "does not add a signing key. Follow Interlock's README"
settings
mv apps/auth/signing-keys.pub saved.pub
check stop "no public key file" "bash scripts/setup.sh gateway-keys auth --public-line"
mkdir apps/auth/signing-keys.pub
check stop "a folder in place of the key list" "signing-keys.pub must be a regular file"
rmdir apps/auth/signing-keys.pub
ln -s ../../saved.pub apps/auth/signing-keys.pub
check stop "a symbolic link in place of the key list" "signing-keys.pub must be a regular file"
unlink apps/auth/signing-keys.pub
docker run --rm --network none "$image" -gen-signing-key | sed -n '2p' > apps/auth/signing-keys.pub
check stop "the public key of a different gateway" "does not list the public half of AUTH_SIGNING_KEY"
hidden "$signing"
mv saved.pub apps/auth/signing-keys.pub
check pass "the matching signing pair"
settings; without TOTP_SETUP_CODE; check stop "no TOTP_SETUP_CODE before the first start" "set-app-secret.sh auth TOTP_SETUP_CODE"
settings 'SMTP_HOST=smtp.example.org\nSESSION_SECRET=short-Secret1'; check stop "a setting the gateway refuses" "SESSION_SECRET must be at least 32"; hidden short-Secret1
settings 'SMTP_HOST=smtp.example.org\nOTP_TTL=pass-Word1'; check stop "a password in another setting" "OTP_TTL"; hidden pass-Word1
settings; printf '# no app\n@contract\t6\n' > .generated/caddy/app-roles.tsv
check stop "no guarded site" "no site in this repository is behind the sign-in"
roles

# The setup code is removed once it has been used. A gateway that has a
# container is left to the pre-deploy check.
settings; without TOTP_SETUP_CODE; docker compose create auth >/dev/null 2>&1
check pass "no TOTP_SETUP_CODE after the first start"

settings 'SMTP_HOST=smtp.example.org'; grant other.example.org:587
enforce false; check pass "outbound access is open"
rm apps/auth/.env; check stop "outbound access is open, with no settings" "ADMIN_EMAILS"
enforce true
echo 'services: {}' > docker-compose.yml; check pass "sign-in is off"

(( fails == 0 )) || { echo "$fails check(s) failed" >&2; exit 1; }
echo "the gateway's deploy hook reads its settings as Compose does, and stops a server that is not set up"
