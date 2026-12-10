#!/usr/bin/env bash
# Public-catalogue-only isolated acceptance. Never points to a hosted database.
set -euo pipefail
unset PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGPASSWORD PGSERVICE PGSERVICEFILE DATABASE_URL
export PGCONNECT_TIMEOUT=5
psql_local() { sudo -u postgres psql -X -v ON_ERROR_STOP=1 "$@"; }
source_db=broker_public_rehearsal
restore_db=broker_public_restored
fixture=research/broker-public-catalogue-rehearsal-fixture-2026-12-09.sql
candidate=research/broker-production-evidence-snapshot-v5-rehearsal-2026-12-10.sql
schema=supabase/broker-profile-facts-candidate.sql
# Fresh runner only; refuse rather than drop an existing database.
sudo -u postgres createdb "$source_db"
psql_local -d "$source_db" <<'SQL'
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE TABLE public.brokers(
 slug text PRIMARY KEY, name text NOT NULL, website_url text, platforms text[],
 account_types text[], instruments text[], payment_methods text[], min_deposit text,
 founded_year integer, headquarters text, logo_url text, status text NOT NULL,
 is_sample boolean NOT NULL, last_verified_at timestamptz
);
ALTER TABLE public.brokers ENABLE ROW LEVEL SECURITY;
SQL
psql_local -d "$source_db" < "$fixture"
psql_local -d "$source_db" < "$schema"
psql_local -d "$source_db" < "$candidate"
psql_local -d "$source_db" <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM brokers WHERE profile_facts='[]'::jsonb)<>100
 THEN RAISE EXCEPTION 'Default rollback did not preserve original state'; END IF;
END $$;
SQL
# Explicitly commit only in the disposable local database after proving rollback.
test "$(tail -n 1 "$candidate")" = 'ROLLBACK;'
sed '$s/^ROLLBACK;$/COMMIT;/' "$candidate" | psql_local -d "$source_db"
assert_catalogue() {
 psql_local -d "$1" <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM brokers)<>100 OR
    (SELECT sum(jsonb_array_length(profile_facts)) FROM brokers)<>1211 OR
    EXISTS (SELECT 1 FROM brokers WHERE NOT public.valid_broker_profile_facts(profile_facts)
      OR last_verified_at IS NOT NULL OR is_sample OR status<>'active')
 THEN RAISE EXCEPTION 'Catalogue verification failed'; END IF;
 IF has_function_privilege('anon','public.valid_broker_profile_facts(jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Unexpected anon validator privilege'; END IF;
 IF NOT has_function_privilege('authenticated','public.valid_broker_profile_facts(jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'Missing required authenticated validator privilege'; END IF;
 BEGIN
 UPDATE brokers SET profile_facts='[{"unexpected":"private"}]'::jsonb WHERE slug=(SELECT min(slug) FROM brokers);
 RAISE EXCEPTION 'Invalid fact was accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SELECT count(*) AS broker_rows,sum(jsonb_array_length(profile_facts)) AS evidence_facts,
 count(last_verified_at) AS approved_profiles FROM brokers;
SQL
}
assert_catalogue "$source_db"
# Reapplying the candidate must preserve exact facts and leave no new approvals.
psql_local -d "$source_db" < "$candidate"
sudo -u postgres createdb "$restore_db"
# Stream only the disposable local public-catalogue database into independent restore.
sudo -u postgres pg_dump -Fc "$source_db" | sudo -u postgres pg_restore --exit-on-error -d "$restore_db"
assert_catalogue "$restore_db"
fingerprint() {
 psql_local -At -d "$1" -c "SELECT md5(string_agg(to_jsonb(b)::text, E'\\n' ORDER BY slug)) FROM brokers b"
}
test "$(fingerprint "$source_db")" = "$(fingerprint "$restore_db")"
echo 'PUBLIC_CATALOGUE_REHEARSAL_PASS: 100 exact rows, 1211 facts, rollback, validation, isolated restore, matching fingerprints; no production activation'
