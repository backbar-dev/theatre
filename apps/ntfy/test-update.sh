#!/usr/bin/env bash
# CI check for an ntfy update (run from the repo root, with git history):
#
#   bash apps/ntfy/test-update.sh [EARLIER_IMAGE]
#
# docker-compose.yml declares that an earlier ntfy reads the data a later one
# writes (vps-scaffold.deploy.migration: compatible), and a server rolls a
# failed update back on the strength of that. A server may skip versions, so
# this goes through every version this repository pinned in the last 90 days
# and the one in force when they began. ntfy keeps two SQLite databases, the
# message cache and the accounts. For each earlier version this starts it on
# new volumes, moves to the pinned one, then goes back, and checks each time
# that every message, account and token is there. A database marked for a newer
# ntfy must then be refused, which shows that the check can fail.
#
# With EARLIER_IMAGE, only that version is tried. Without it, all are tried at
# once, each with volumes and a port of its own.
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
# before_history: what ntfy released before the first pin here, from
# v2.31.1. An earlier version refuses the data that the pinned one writes, so a
# server that still runs one cannot go back by itself. No pin here was that old.
before_history=(
  v2.38.2@sha256:ca35419d29a834824db2440fa9320897fbe40b026c5fc2360c76ed3501b5e716
  v2.38.1@sha256:038da2be5e668fee6d36a62884eea48975e1b71c29a56964e5298c1b9165a573
  v2.38.0@sha256:771309aecfce18d8fe2bfb8069994ddd6be6ca6ccdd7badace3d791a0045ff0d
  v2.37.2@sha256:1875ddcf815c8a3c981d6d78c67a93452d0abba79b1ab9520b1f5f5238902bd7
  v2.37.1@sha256:a1dde1f3210b68ac0c29e53298c96a988d06c320d1201d72f3e8e224d1a546f3
  v2.37.0@sha256:3176f6f3f0a111c7915a102b94976be92d590b6ff9da198c3d48fa9e50f1b2ef
  v2.36.0@sha256:fb48c413eb11d50339962b5d62cddce0f800e7f77c626d638a7c20cb7e9c4465
  v2.35.0@sha256:6f0c9abab7b99a978d816611cc90dabb4849b81f60c53114e91cd07931085dc0
  v2.34.0@sha256:901e14503d3f605f445be0e68f2ac71f0aa73391897ce6ceb599f8c48d8b3792
  v2.33.1@sha256:29bc952294d58957f6ca6638eca9a653a33555989224edbdf4bb9433ee606497
  v2.33.0@sha256:98e6ba316c1cda52438e66f8f73d41e2f8ff5a6e76ea8af603988c44202532ca
  v2.32.0@sha256:59250e1d8be2ee2186c4560322f625faef22ace380331f05b63f8842dbd62602
  v2.31.1@sha256:91bb7fa607b02006c119bb4a31032923b414a713a032ecb40f0c5d6bfd5b7e40
)
# earlier_versions: each version a server could be running, newest first. A
# digest that moved under an unchanged tag is the same version.
earlier_versions() {
  local start commit when was seen=" ${new%%@*} " found=0
  start=$(( $(date +%s) - 90 * 86400 ))
  while read -r commit when; do
    was="$(git show "$commit:$compose_file" 2>/dev/null | pin)"
    if [[ -n "$was" && "$was" != *$'\n'* && "$seen" != *" ${was%%@*} "* ]]; then
      seen+="${was%%@*} "; found=1; echo "$was"
    fi
    if (( when < start )); then break; fi
  done < <(git log --first-parent --format='%H %ct' -- "$compose_file")
  # The public history begins on 14 December 2026. Until it covers the 90
  # days, the versions before it count too, and afterwards the newest of them
  # stands in while the history has no other.
  for was in "${before_history[@]}"; do
    (( start < 1797206400 || ! found )) || break
    found=1
    [[ "$seen" == *" binwiederhier/ntfy:${was%%@*} "* ]] || echo "binwiederhier/ntfy:$was"
  done
}
# start IMAGE: what a deploy does, bring the service up and wait for health.
start() {
  cat > "$work/override.yml" <<YML
services:
  ntfy-init:
    image: $1
  ntfy:
    image: $1
    ports: !override ["127.0.0.1:$port:8080"]
    healthcheck: {interval: 2s, start_interval: 500ms}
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

# go_and_come_back IMAGE: from IMAGE to the pinned ntfy and back to IMAGE.
go_and_come_back() {
  local old="$1" was="${1%%@*}" alice bob
  was="${old%%@*}"
  start "$old" || { cat "$work/up.log" >&2; fail "$was did not start"; }
  alice="$(account alice)"
  [[ -n "$alice" ]] || fail "$was gave no token"
  publish alice m1
  [[ "$(messages "$alice")" == m1 ]] || fail "$was did not keep a message"

  start "$new" || { cat "$work/up.log" >&2; fail "the pinned ntfy did not start on the data of $was"; }
  [[ "$(messages "$alice")" == m1 ]] || fail "the pinned ntfy lost a message or an account of $was"
  bob="$(account bob)"
  [[ -n "$bob" ]] || fail "the pinned ntfy gave no token"
  publish alice m2
  publish bob m3

  if ! start "$old"; then
    cat "$work/up.log" >&2
    fail "$was does not start on the pinned ntfy's data, so a server that runs $was could not go back. A person must decide whether to take this version. The declaration in $compose_file does not change this result"
  fi
  [[ "$(messages "$alice")" == "m1 m2 m3" && "$(messages "$bob")" == "m1 m2 m3" ]] \
    || fail "$was lost a message or an account the pinned ntfy wrote"
  publish bob m4
  refused || fail "the topic is readable without an account"
  ok "the pinned ntfy reads the data of $was, and $was starts again with every message, account and token"
}

if [[ -n "${1:-}" ]]; then
  go_and_come_back "$1"
  exit 0
fi

[[ "$(git rev-parse --is-shallow-repository)" == false ]] || { echo "update: needs the whole git history (fetch-depth: 0)" >&2; exit 2; }
earlier="$(earlier_versions)"
echo "ntfy: $new, from and back to:"$'\n'"$earlier"
# shellcheck disable=SC2016  # the child shell expands these
awk -v port="$port" '{ print port + NR, $0 }' <<<"$earlier" | xargs -P 0 -n 2 bash -c \
  'out="$(NTFY_SMOKE_PORT="$1" bash apps/ntfy/test-update.sh "$2" 2>&1)"; rc=$?; echo "$out"; exit "$rc"' sh \
  || fail "a server could not take this version, or could not go back from it (above)"

# The check can fail: the pinned ntfy refuses a database that says it needs
# a newer one. (ntfy v2.31.1 opens such a database and only warns.)
for db in /var/cache/ntfy/cache.db /var/lib/ntfy/user.db; do
  start "$new" || fail "the pinned ntfy did not start"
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
  if start "$new"; then fail "ntfy opened a $(basename "$db") that needs a newer version"; fi
  [[ "$(compose logs ntfy 2>&1)" == *"database schema version 999 needs ntfy"* ]] || fail "ntfy stopped for another reason than the schema"
  compose stop ntfy >/dev/null 2>&1
  docker cp -q "$work/kept.db" "$(compose ps -aq ntfy):$db"
done
ok "a message cache or an account database that needs a newer ntfy is refused, and this check sees it"
