#!/usr/bin/env bash
# ONLY disposable restored legacy databases. Deliberately cannot target hosted DBs.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || exit 1
db="${1:-}"
interrupt="${2:-}"
[[ -z "$interrupt" || "$interrupt" == "--interrupt-after-ai" ]] || exit 1
[[ "$#" -le 2 ]] || exit 1
[[ "$db" =~ ^fx_upgrade_[0-9]+$ ]] || exit 1
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOSTADDR PGOPTIONS
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
umask 077
exec 9>"/tmp/fx-migration-$db.lock"
flock -n 9
sql(){ psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" -c "$1"; }
sql "create schema if not exists fx_release_internal; revoke all on schema fx_release_internal from public,anon,authenticated; create table if not exists fx_release_internal.applied (path text primary key, sha256 text not null, state text not null check(state in ('pending','applied')), applied_at timestamptz); revoke all on all tables in schema fx_release_internal from public,anon,authenticated;"
mapfile -t chain < <(sed -n '/^# BEGIN REVIEWABLE UPGRADE PRELUDE$/,/^# END REVIEWABLE UPGRADE PRELUDE$/p; /^# BEGIN REVIEWABLE UPGRADE CHAIN$/,/^# END REVIEWABLE UPGRADE CHAIN$/p' "$ROOT/tests/e2e/local-stack/start.sh" | sed -n 's|^\$P -d app -f "\$ROOT/\(supabase/\(migrations/\)\?[a-zA-Z0-9._-]*\.sql\)".*$|\1|p')
[[ "${#chain[@]}" -eq 35 ]]
[[ "$(printf '%s\n' "${chain[@]}" | sort -u | wc -l)" -eq "${#chain[@]}" ]]
for path in "${chain[@]}"; do
 [[ "$path" =~ ^supabase/(migrations/)?[A-Za-z0-9._-]+\.sql$ ]] || exit 1
 sha="$(sha256sum "$ROOT/$path" | cut -d' ' -f1)"
 existing="$(sql "select sha256||':'||state from fx_release_internal.applied where path='$path'")"
 if [[ -n "$existing" ]]; then
   [[ "$existing" == "$sha:applied" ]] || { echo "Refusing interrupted or modified candidate: $path" >&2; exit 1; }
   echo "Already applied: $path"
   continue
 fi
 # Do not retry or auto-repair a partially applied file. Each existing SQL file
 # owns its transaction; an interrupted application requires isolated restore.
 sql "insert into fx_release_internal.applied(path,sha256,state) values('$path','$sha','pending')"
 psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/$path" >/dev/null
 # Deliberately model a crash after the non-idempotent AI transaction commits,
 # before the ledger can mark it applied. Never automatically replay it.
 if [[ "$interrupt" == "--interrupt-after-ai" && "$path" == "supabase/migrations/20261202000500_ai_attempt_budget.sql" ]]; then
   echo "Fixture interruption after committed AI migration" >&2
   exit 75
 fi
 sql "update fx_release_internal.applied set state='applied',applied_at=now() where path='$path' and sha256='$sha' and state='pending'"
 echo "Applied: $path"
done
sql "select count(*) from fx_release_internal.applied where state='applied'" | grep -qx "${#chain[@]}"
