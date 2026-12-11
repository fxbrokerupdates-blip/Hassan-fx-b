#!/usr/bin/env bash
# Apply the actual isolated candidate chain to a restored pre-candidate synthetic database.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || exit 1
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
[[ -s "$ROOT/.stack/legacy-fixture.dump" ]] || { echo "Legacy fixture snapshot missing"; exit 1; }
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOSTADDR PGOPTIONS
umask 077
db="fx_upgrade_${BASHPID}"
root="$(mktemp -d)"
created=0
cleanup(){ if [[ "$created" == 1 ]]; then dropdb --if-exists "$db"; fi; rm -rf "$root"; }
trap cleanup EXIT
createdb "$db"; created=1
pg_restore --exit-on-error -d "$db" "$ROOT/.stack/legacy-fixture.dump"
fingerprint(){ psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/legacy-release-fingerprint.sql"; }
fingerprint > "$root/before"
[[ "$(tail -1 "$root/before")" == 1 ]]
psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" -c "select count(*) from auth.users where email like 'release-legacy-%@test.local'" | grep -qx 2
psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/legacy-release-baseline.sql"
quota(){ psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/legacy-release-quota.sql"; }
# Simulate a crash after the original AI backfill transaction has committed.
set +e
bash "$ROOT/tests/e2e/local-stack/apply-release-candidate.sh" "$db" --interrupt-after-ai > "$root/interruption" 2>&1
status=$?
set -e
[[ "$status" == 75 ]]
grep -q 'Fixture interruption after committed AI migration' "$root/interruption"
quota
if bash "$ROOT/tests/e2e/local-stack/apply-release-candidate.sh" "$db" > "$root/refused" 2>&1; then
  echo 'Unsafe replay of pending migration' >&2; exit 1
fi
grep -q 'Refusing interrupted or modified candidate: supabase/migrations/20261202000500_ai_attempt_budget.sql' "$root/refused"
quota
# Recover by discarding the disposable DB and restoring the original backup.
dropdb "$db"; created=0
createdb "$db"; created=1
pg_restore --exit-on-error -d "$db" "$ROOT/.stack/legacy-fixture.dump"
psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/legacy-release-baseline.sql"
fingerprint > "$root/restored"
diff -u "$root/before" "$root/restored"
bash "$ROOT/tests/e2e/local-stack/apply-release-candidate.sh" "$db"
quota
psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" -c "select count(*) from public.broker_regulations r join public.brokers b on b.id=r.broker_id where b.slug='legacy-verified-fixture' and r.license_number='LEGACY-201' and r.legal_entity is null" | grep -qx 1
echo "PASS committed AI interruption refused, isolated restore recovered, historical usage backfill exact"
fingerprint > "$root/after"
diff -u "$root/before" "$root/after"
bash "$ROOT/tests/e2e/local-stack/apply-release-candidate.sh" "$db"
quota
fingerprint > "$root/replay"
diff -u "$root/after" "$root/replay"
# Compare schemas with the fresh installed application reference, excluding
# the isolated ledger and dump-session random restriction token.
# PostgreSQL restores a flat AND expression from its serialized equivalent.
# Normalize ONLY the one known, reviewed constraint representation; all other
# schema definitions, ownership-derived grants, and policies remain compared.
schema(){ pg_dump --schema-only --no-owner --schema=public --schema=fx_private --schema=auth --schema=storage -d "$1" | sed -E '/^\\(un)?restrict /d'; }
for name in app "$db"; do
  psql -X -qAt -v ON_ERROR_STOP=1 -d "$name" -c "select convalidated::text || ':' || regexp_replace(pg_get_constraintdef(oid), '[()[:space:]]', '', 'g') from pg_constraint where conrelid='public.ib_verification_evidence'::regclass and conname='ib_verification_evidence_source_url_check'" > "$root/$name.constraint"
done
[[ "$(cat "$root/app.constraint")" == true:* ]]
diff -u "$root/app.constraint" "$root/$db.constraint"
# The checked constraint differs only in grouping of identical conjunctions.
schema app | sed '/^    CONSTRAINT ib_verification_evidence_source_url_check CHECK /d' > "$root/reference-schema"
schema "$db" | sed '/^    CONSTRAINT ib_verification_evidence_source_url_check CHECK /d' > "$root/upgraded-schema"
diff -u "$root/reference-schema" "$root/upgraded-schema"
psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/legacy-release-catalog.sql"
echo "PASS complete isolated schema convergence and 19 business/identity fingerprints; exact candidate replay is a no-op"
for test in security_boundary_audit.sql active_private_workspace.sql personal_alert_active_member.sql web_push_boundary.sql notification_email_boundary.sql privileged_rpc_role_matrix.sql broker_promotion_regional_filter.sql economic_secondary_cache.sql bls_series_history.sql international_series_history.sql economic_calendar_realtime.sql economic_employment_results.sql; do
  psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/$test"
done
echo "PASS restored synthetic legacy fixture candidate chain, identity and business data preservation, role boundaries and isolated rollback rehearsal"
