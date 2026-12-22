#!/usr/bin/env bash
# CI check for an ntfy update (run from the repo root, with git history):
#
#   bash apps/ntfy/test-update.sh [PREVIOUS_IMAGE]
#
# docker-compose.yml declares that the previous ntfy reads the data its next
# version writes (vps-scaffold.deploy.migration: compatible), and a server
# rolls a failed update back on the strength of that. ntfy keeps two SQLite
# databases, the message cache and the accounts. This starts the ntfy pinned
# before the current one on real volumes, moves to the pinned one, then goes
# back, and checks each time that every message, account and token is there.
# A database marked for a newer ntfy must then be refused, which shows that
# the check can fail.
set -euo pipefail

cd "$(dirname "$0")/../.."
compose_file=apps/ntfy/docker-compose.yml
work="$(mktemp -d)"
port="${NTFY_SMOKE_PORT:-18094}"
[[ ! -e apps/ntfy/.env ]] || { echo "update: apps/ntfy/.env exists; run this in a clean clone" >&2; exit 2; }
export DOMAIN=smoke.test COMPOSE_PROJECT_NAME="ntfyupdate$$"
compose() { docker compose -f "$compose_file" -f "$work/override.yml" "$@"; }
# shellcheck disable=SC2329  # run by the EXIT trap
cleanup() { compose down -v >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; compose logs --tail 20 ntfy >&2 || true; exit 1; }
ok() { echo "ok: $*"; }

pin() { sed -n 's/^ *image: \(binwiederhier\/ntfy:[^ ]*\)$/\1/p' | sort -u; }
new="$(pin < "$compose_file")"
[[ -n "$new" && "$new" != *$'\n'* ]] || { echo "update: ntfy and ntfy-init must pin one image" >&2; exit 1; }
# The image pinned before this one or, until the first update, the release
# before the one pinned when this test began.
old="${1:-}"
if [[ -z "$old" ]]; then
  [[ "$(git rev-parse --is-shallow-repository)" == false ]] || { echo "update: needs the whole git history (fetch-depth: 0)" >&2; exit 2; }
  for commit in $(git log --first-parent --format=%H -- "$compose_file"); do
    was="$(git show "$commit:$compose_file" 2>/dev/null | pin)"
    if [[ -n "$was" && "$was" != "$new" && "$was" != *$'\n'* ]]; then old="$was"; break; fi
  done
fi
old="${old:-binwiederhier/ntfy:v2.38.3@sha256:874299b207a9815e7a0cf551b3a094241db7604fa2d274bbd86f569154b6ea51}"
echo "ntfy: $old -> $new"

# start IMAGE: what a deploy does, bring the service up and wait for health.
start() {
  cat > "$work/override.yml" <<YML
services:
  ntfy-init:
    image: $1
  ntfy:
    image: $1
    ports: !override ["127.0.0.1:$port:8080"]
    healthcheck: {interval: 2s}
YML
  compose up -d --wait --wait-timeout 60 ntfy >"$work/up.log" 2>&1
}
account() {  # account NAME: add an account that may use the alerts topic, and print a token for it
  compose exec -T -e NTFY_PASSWORD="not-a-secret-$1" ntfy ntfy user add "$1" >/dev/null 2>&1
  compose exec -T ntfy ntfy access "$1" alerts read-write >/dev/null 2>&1
  compose exec -T ntfy ntfy token add "$1" 2>&1 | grep -o 'tk_[a-z0-9]*' | head -1
}
publish() { curl -fsS -o /dev/null -u "$1:not-a-secret-$1" -d "$2" "http://127.0.0.1:$port/alerts"; }
messages() {  # messages TOKEN: every cached message, oldest first, on one line
  curl -fsS -H "Authorization: Bearer $1" "http://127.0.0.1:$port/alerts/json?poll=1&since=all" \
    | python3 -c 'import json, sys; print(" ".join(sorted(json.loads(line)["message"] for line in sys.stdin)))'
}
refused() { [[ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/alerts/json?poll=1")" == 403 ]]; }

start "$old" || { cat "$work/up.log" >&2; fail "the previous ntfy did not start"; }
alice="$(account alice)"
[[ -n "$alice" ]] || fail "the previous ntfy gave no token"
publish alice m1
[[ "$(messages "$alice")" == m1 ]] || fail "the previous ntfy did not keep a message"

start "$new" || { cat "$work/up.log" >&2; fail "the pinned ntfy did not start on the previous one's data"; }
[[ "$(messages "$alice")" == m1 ]] || fail "the pinned ntfy lost a message or an account"
bob="$(account bob)"
[[ -n "$bob" ]] || fail "the pinned ntfy gave no token"
publish alice m2
publish bob m3
ok "the pinned ntfy reads the previous one's messages, accounts and tokens"

if ! start "$old"; then
  cat "$work/up.log" >&2
  fail "the previous ntfy does not start on the pinned one's data. Declare vps-scaffold.deploy.migration: incompatible in $compose_file, or do not take this version"
fi
[[ "$(messages "$alice")" == "m1 m2 m3" && "$(messages "$bob")" == "m1 m2 m3" ]] \
  || fail "the previous ntfy lost a message or an account the pinned one wrote"
publish bob m4
refused || fail "the topic is readable without an account"
ok "the previous ntfy starts on the pinned one's data, with every message, account and token"

# The check can fail: a database that says it needs a newer ntfy.
for db in /var/cache/ntfy/cache.db /var/lib/ntfy/user.db; do
  start "$old" || fail "the previous ntfy did not start again"
  compose stop ntfy >/dev/null 2>&1
  id="$(compose ps -aq ntfy)"
  rm -rf "$work/db"; mkdir "$work/db"
  docker cp -q "$id:$(dirname "$db")/." "$work/db"
  cp "$work/db/$(basename "$db")" "$work/kept.db"
  python3 - "$work/db/$(basename "$db")" <<'PY'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("PRAGMA journal_mode=DELETE")
columns = [row[1] for row in db.execute("PRAGMA table_info(schemaVersion)")]
for column in ("version", "min_version"):
    if column in columns:
        db.execute(f"UPDATE schemaVersion SET {column} = 999")
db.commit()
PY
  docker cp -q "$work/db/$(basename "$db")" "$id:$db"
  if start "$old"; then fail "ntfy opened a $(basename "$db") that needs a newer version"; fi
  [[ "$(compose logs ntfy 2>&1)" == *"database schema version 999 needs ntfy"* ]] || fail "ntfy stopped for another reason than the schema"
  compose stop ntfy >/dev/null 2>&1
  docker cp -q "$work/kept.db" "$(compose ps -aq ntfy):$db"
done
ok "a message cache or an account database that needs a newer ntfy is refused, and this check sees it"
