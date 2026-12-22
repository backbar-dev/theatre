#!/usr/bin/env bash
# Release hook for the sign-in gateway, run from the repo root. It changes
# nothing. It stops a deploy that would leave the gateway unable to send
# sign-in codes, because outbound access is limited and the scaffold-egress
# marker in apps/auth/docker-compose.yml does not name the mail relay.
set -euo pipefail

# One line for each enabled app, such as
#   auth: enforced; granted smtp.example.org:587
status="$(python3 -I scaffold/docker/render-egress.py --status .)"
line="$(sed -n 's/^auth: //p' <<<"$status")"
[[ "$line" == enforced* ]] || exit 0  # not enabled, or outbound access is open

# Read the settings as data; never source the file, because this runs as root.
env_value() {
  [[ -f apps/auth/.env ]] || return 0
  { grep -E "^$1=" apps/auth/.env || true; } | tail -n 1 | cut -d= -f2- | sed -E "s/[[:space:]]*\$//; s/^[\"']//; s/[\"']\$//"
}
case "$(env_value EMAIL_BACKEND | tr '[:upper:]' '[:lower:]')" in
  resend) want=api.resend.com ;;
  *)
    host="$(env_value SMTP_HOST)"; port="$(env_value SMTP_PORT)"
    if [[ -z "$host" ]]; then
      echo "auth: SMTP_HOST is not set in secrets/apps/auth/.env.sops, so nobody could be sent a sign-in code." >&2
      exit 1
    fi
    want="$(tr '[:upper:]' '[:lower:]' <<<"$host"):${port:-587}" ;;
esac
if [[ " $line " != *" $want "* ]]; then
  echo "auth: the gateway sends mail through $want, but the scaffold-egress marker in apps/auth/docker-compose.yml does not name it, so nobody could be sent a sign-in code. Add this comment line to that file, run bash scaffold/docker/render-caddy-routes.sh, commit both and deploy again:" >&2
  echo "# scaffold-egress: $want -- the gateway sends sign-in codes by email" >&2
  exit 1
fi
