#!/usr/bin/env bash
# Isolated restore rehearsal only. Never upload the provider cache or fixture DB.
set -euo pipefail
test "${FX_ISOLATED_STACK:-}" = 1
test "${NEXT_PUBLIC_SUPABASE_URL:-}" = http://localhost:54321
test "${CRON_SECRET:-}" = local-cron-secret-0123456789abcdef
umask 077
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/fx-calendar-restore.XXXXXX")
p=(psql -X -h localhost -p 55433 -U postgres -v ON_ERROR_STOP=1)
restore_db=fx_calendar_restore_check
cleanup(){ "${p[@]}" -d postgres -q -c "DROP DATABASE IF EXISTS $restore_db" >/dev/null 2>&1 || true; rm -rf -- "$work"; }
trap cleanup EXIT
# A separate database, never the source database.
"${p[@]}" -d postgres -q -c "CREATE DATABASE $restore_db"
pg_dump -h localhost -p 55433 -U postgres -Fc -d app -f "$work/calendar.dump"
test -s "$work/calendar.dump"
sha256sum "$work/calendar.dump" > "$work/sha256"
sha256sum -c "$work/sha256"
pg_restore -h localhost -p 55433 -U postgres -d "$restore_db" --exit-on-error "$work/calendar.dump"
tables=(economic_calendar_collected economic_calendar_source_health bls_series_history international_series_history economic_secondary_cache economic_calendar_version economic_employment_releases)
for table in "${tables[@]}"; do
  # Compare deterministic complete row hashes, not merely counts.
  q="SELECT count(*) || ':' || md5(coalesce(string_agg(j::text,E'\\n' ORDER BY j::text),'')) FROM (SELECT to_jsonb(t) j FROM public.$table t) s"
  src=$("${p[@]}" -d app -Atc "$q")
  dst=$("${p[@]}" -d "$restore_db" -Atc "$q")
  test "$src" = "$dst"
  printf 'RESTORE_MATCH %s %s rows\n' "$table" "${src%%:*}"
done
# Confirm the restored roles still cannot modify official history or read the private cache.
"${p[@]}" -d "$restore_db" -Atc "SELECT NOT has_table_privilege('anon','public.economic_secondary_cache','SELECT') AND NOT has_table_privilege('anon','public.economic_employment_releases','INSERT') AND NOT has_table_privilege('service_role','public.economic_employment_releases','UPDATE')" | grep -qx t
echo "PASS independent isolated database restoration with exact calendar row hashes and grants"
