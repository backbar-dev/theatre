#!/usr/bin/env bash
# Release hook for the sign-in gateway, run from the repo root before any
# container starts or changes. It changes no setting. It stops the deploy, and
# says what to do, when:
#   - no site asks the gateway who may enter, so the gateway would not start;
#   - a setting the gateway needs is missing;
#   - the gateway's public key list is missing;
#   - outbound access is limited and the scaffold-egress marker in
#     apps/auth/docker-compose.yml does not name the mail relay;
#   - this is the gateway's first start, and its own check finds a fault.
# On a later deploy, that check is run through the vps-scaffold.deploy.precheck
# label in docker-compose.yml, so a fault leaves the running gateway in place.
set -euo pipefail

# One line for each enabled app, such as
#   auth: enforced; granted smtp.example.org:587
status="$(python3 -I -B scaffold/docker/render-egress.py --status .)"
line="$(sed -n 's/^auth: //p' <<<"$status")"
[[ -n "$line" ]] || exit 0  # sign-in is off

sops=secrets/apps/auth/.env.sops
guide='RUNBOOK.md, "Email for sign-in codes", gives the steps.'
stop() { printf 'auth: %s\n' "$@" >&2; exit 1; }

# Read the settings as data, in the forms Compose accepts; never source the
# file, because this runs as root.
env_value() {
  [[ -f apps/auth/.env ]] || return 0
  { grep -E "^[[:space:]]*(export[[:space:]]+)?$1[[:space:]]*=" apps/auth/.env || true; } | tail -n 1 | cut -d= -f2- |
    sed -E -e "s/^[[:space:]]+//" -e "t v" -e ":v" -e "s/^\"([^\"]*)\".*/\1/" -e t -e "s/^'([^']*)'.*/\1/" -e t \
      -e "s/[[:space:]]+#.*//" -e "s/[[:space:]]+\$//"
}

grep -qE '^[^#@[:space:]]' .generated/caddy/app-roles.tsv 2>/dev/null ||
  stop "no site in this repository is behind the sign-in, and the gateway does not start without one. Guard a site with import role or import role_gate, as README.md, \"Add an app\", describes, then run bash scaffold/docker/render-caddy-routes.sh, commit .generated/ and deploy again."

backend="$(env_value EMAIL_BACKEND | tr '[:upper:]' '[:lower:]')"
need=(ADMIN_EMAILS SESSION_SECRET DATA_ENCRYPTION_KEY AUTH_SIGNING_KEY EMAIL_BACKEND)
case "$backend" in
  log | capture) ;;  # these send no email
  resend) need+=(EMAIL_FROM RESEND_API_KEY) ;;
  *) need+=(EMAIL_FROM SMTP_HOST) ;;
esac
missing=()
for key in "${need[@]}"; do [[ -n "$(env_value "$key")" ]] || missing+=("$key"); done
if ((${#missing[@]})); then
  list="$(printf ', %s' "${missing[@]}")"
  if [[ " ${missing[*]} " == *" AUTH_SIGNING_KEY "* ]]; then
    guide="For a new gateway, run bash scripts/setup.sh gateway-keys on the setup computer. If the gateway already has session or data keys, that command does not add a signing key. Follow Interlock's README as described in RUNBOOK.md under \"The gateway's signing key\"."
  fi
  stop "the gateway cannot start, because these settings are missing from $sops: ${list:2}. $guide Then commit, push and deploy again."
fi

pub=apps/auth/signing-keys.pub
if [[ ! -f "$pub" || -L "$pub" ]]; then
  stop "$pub must be a regular file. Check the path on the setup computer. If the file is missing, run bash scripts/setup.sh gateway-keys auth --public-line to add the stored signing key's public line. Review the public lines, commit and deploy again."
fi

# A setting is printed only once it has the form of what it should hold,
# because a password can be pasted into the wrong setting.
want=""
case "$backend" in
  log | capture) ;;
  resend) want=api.resend.com ;;
  smtp)
    host="$(env_value SMTP_HOST | tr '[:upper:]' '[:lower:]')"; port="$(env_value SMTP_PORT)"
    host="${host%.}"; port="${port:-587}"
    label='[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?'
    ((${#host} <= 253)) && [[ "$host" =~ ^($label\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$ ]] ||
      stop "SMTP_HOST in $sops is not a host name such as smtp.example.org, so nobody could be sent a sign-in code. Correct it, commit, push and deploy again."
    if [[ "$port" != 587 && "$port" != 465 ]]; then
      why="SMTP_PORT in $sops is not a port number"
      if [[ "$port" =~ ^[0-9]{1,5}$ ]]; then why="SMTP_PORT is $port in $sops, but the server does not allow mail on that port"; fi
      stop "$why, so nobody could be sent a sign-in code. Set SMTP_PORT to 587, which most mail relays accept, and name $host:587 in the scaffold-egress marker in apps/auth/docker-compose.yml."
    fi
    want="$host:$port" ;;
  *) stop "EMAIL_BACKEND in $sops must be smtp or resend. Correct it, commit, push and deploy again." ;;
esac
if [[ "$line" == enforced* && -n "$want" && " $line " != *" $want "* ]]; then
  echo "auth: the gateway sends mail through $want, but the scaffold-egress marker in apps/auth/docker-compose.yml does not name it, so nobody could be sent a sign-in code. Add this comment line to that file, run bash scaffold/docker/render-caddy-routes.sh, commit both and deploy again:" >&2
  echo "# scaffold-egress: $want -- the gateway sends sign-in codes by email" >&2
  exit 1
fi

# The first start. The gateway reads its settings as a start would, without
# serving, sending mail or writing its database. Quoted text in its answer can
# be a setting's value, so it is not repeated here.
containers="$(docker compose ps --all --quiet auth)"
[[ -z "$containers" ]] || exit 0
if ! report="$(docker compose run --rm --no-deps -T auth -check-config 2>&1)"; then
  echo "auth: the gateway cannot start with the settings in $sops. Its own check says:" >&2
  { grep '^problem:' <<<"$report" || tail -n 3 <<<"$report"; } | sed -E 's/".*"/"(not shown)"/' >&2
  exit 1
fi
if grep -q 'there is no database at' <<<"$report" && [[ -z "$(env_value TOTP_SETUP_CODE)" ]]; then
  stop "TOTP_SETUP_CODE is missing from $sops. The first administrator needs that code once, to set up an authenticator, and could not open the administration pages without it. Run this command, then commit, push and deploy again:" \
    "openssl rand -hex 16 | bash scripts/set-app-secret.sh auth TOTP_SETUP_CODE"
fi
