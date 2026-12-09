#!/usr/bin/env bash
# Local full-stack test environment without Docker:
# PostgreSQL 15/16 (system) + Supabase Auth (GoTrue) + PostgREST + a tiny gateway on :54321.
# Downloads binaries from GitHub releases into .stack/ (gitignored). For testing only.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
S="$ROOT/.stack"; mkdir -p "$S"; cd "$S"
PGBIN="${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)}"
# Keep the pinned release and validate the archive before extracting the binary.
# Retry transient HTTP/format errors; never continue with an incomplete executable.
fetch_binary() {
  local name="$1" url="$2" format="$3" attempt tmp
  if [ -x "$name" ]; then return 0; fi
  tmp="$(mktemp -d "$S/download-$name.XXXXXX")"
  for attempt in 1 2 3; do
    rm -f "$tmp/archive"
    if curl --fail --silent --show-error --location --connect-timeout 15 --max-time 90 --retry 2 --retry-delay 1 --output "$tmp/archive" "$url" \
      && tar "$format" -tf "$tmp/archive" >/dev/null \
      && tar "$format" -xf "$tmp/archive" -C "$tmp" "$name" \
      && [ -f "$tmp/$name" ] && [ ! -L "$tmp/$name" ] && [ -x "$tmp/$name" ]; then
      mv "$tmp/$name" "$S/$name"
      rm -rf "$tmp"
      return 0
    fi
    echo "Pinned $name download/format validation failed (attempt $attempt/3)" >&2
    rm -f "$tmp/$name"
    sleep "$attempt"
  done
  rm -rf "$tmp"
  echo "Unable to obtain valid pinned $name release" >&2
  return 1
}
fetch_binary postgrest https://github.com/PostgREST/postgrest/releases/download/v12.2.3/postgrest-v12.2.3-linux-static-x64.tar.xz -J
fetch_binary auth https://github.com/supabase/auth/releases/download/v2.180.0/auth-v2.180.0-x86.tar.gz -z
node "$ROOT/tests/e2e/local-stack/keys.mjs" > keys.env; source keys.env
RUN=""; [ "$(id -u)" = "0" ] && RUN="runuser -u postgres --"
rm -rf pgdata; mkdir pgdata; [ -n "$RUN" ] && chown postgres pgdata
$RUN "$PGBIN/initdb" -D "$S/pgdata" -U postgres -A trust >/dev/null
$RUN "$PGBIN/pg_ctl" -D "$S/pgdata" -o "-p 55433 -k /tmp -c listen_addresses=localhost" -l "$S/pgdata/log" start >/dev/null; sleep 2
P="psql -h localhost -p 55433 -U postgres -v ON_ERROR_STOP=1 -q"
$P -c "create database app"
$P -d app <<'SQL'
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create role authenticator login password 'authpw' noinherit; grant anon, authenticated, service_role to authenticator;
create role supabase_auth_admin login password 'authadmin' createrole; create schema auth authorization supabase_auth_admin;
grant usage on schema auth to anon, authenticated, service_role; alter role supabase_auth_admin set search_path = auth;
create schema storage; create table storage.buckets (id text primary key, name text, public boolean);
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid);
alter table storage.objects enable row level security;
create function storage.foldername(name text) returns text[] language sql immutable as $$ select string_to_array(name, '/') $$;
create publication supabase_realtime;
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
SQL
export GOTRUE_DB_DRIVER=postgres DATABASE_URL="postgres://supabase_auth_admin:authadmin@localhost:55433/app?search_path=auth&sslmode=disable"
export GOTRUE_JWT_SECRET="$SECRET" GOTRUE_JWT_EXP=3600 GOTRUE_JWT_AUD=authenticated GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated GOTRUE_JWT_ADMIN_ROLES=service_role
export API_EXTERNAL_URL=http://localhost:54321/auth/v1 GOTRUE_SITE_URL=http://localhost:3100 GOTRUE_URI_ALLOW_LIST="http://localhost:3100/**"
export GOTRUE_API_HOST=localhost PORT=9999 GOTRUE_MAILER_AUTOCONFIRM=true GOTRUE_EXTERNAL_EMAIL_ENABLED=true GOTRUE_SMTP_ADMIN_EMAIL=admin@example.com
if [ "${FX_TEST_EMAIL_VERIFICATION:-0}" = "1" ]; then
  test "${FX_ISOLATED_STACK:-0}" = "1"
  test -n "${FX_EMAIL_CAPTURE_DIR:-}" && test -d "$FX_EMAIL_CAPTURE_DIR"
  export GOTRUE_MAILER_AUTOCONFIRM=false GOTRUE_SMTP_HOST=127.0.0.1 GOTRUE_SMTP_PORT=25252
  export GOTRUE_SMTP_ADMIN_EMAIL=fixture-sender@test.local GOTRUE_SMTP_MAX_FREQUENCY=1s
  export GOTRUE_MAILER_TEMPLATES_CONFIRMATION=http://127.0.0.1:25253/confirmation.html
  python3 "$ROOT/tests/e2e/local-stack/smtp-capture.py" > "$S/email-fixture.log" 2>&1 &
  for i in $(seq 1 20); do
    if curl -fsS http://127.0.0.1:25253/ready >/dev/null 2>&1; then break; fi
    sleep .25
  done
  curl -fsS http://127.0.0.1:25253/ready >/dev/null
fi
export GOTRUE_MFA_TOTP_ENROLL_ENABLED=true GOTRUE_MFA_TOTP_VERIFY_ENABLED=true GOTRUE_RATE_LIMIT_EMAIL_SENT=1000 GOTRUE_LOG_LEVEL=warn
./auth migrate >/dev/null && (./auth serve > auth.log 2>&1 &)
# The rehearsal baseline precedes all December candidate migrations. Normal
# browser acceptance retains the original numbered migration order.
for f in "$ROOT"/supabase/migrations/*.sql "$ROOT"/supabase/seed.sql; do
  if [[ "${FX_REHEARSE_LEGACY:-0}" == 1 && "$(basename "$f")" == 202612*.sql ]]; then continue; fi
  $P -d app -f "$f" >/dev/null
done
# Reproduce existing workspace schema in isolated stack only.
$P -d app -f "$ROOT/supabase/personal-trader-schema.sql" >/dev/null
$P -d app -f "$ROOT/supabase/ib-portal-schema.sql" >/dev/null
if [[ "${FX_REHEARSE_LEGACY:-0}" != 1 ]]; then
  $P -d app -f "$ROOT/supabase/ib-verification-candidate.sql" >/dev/null
fi
$P -d app -f "$ROOT/supabase/financial-observation-schema.sql" >/dev/null
$P -d app -f "$ROOT/supabase/isolated-schema-reconciliation.sql" >/dev/null
if [[ "${FX_REHEARSE_LEGACY:-0}" != 1 ]]; then
  $P -d app -f "$ROOT/supabase/isolated-preview-reconciliation.sql" >/dev/null
fi
# Optional legacy rehearsal uses only generated fixture data, before the current candidate chain.
if [ "${FX_REHEARSE_LEGACY:-0}" = 1 ]; then
  test "${FX_ISOLATED_STACK:-0}" = 1
  umask 077
  $P -d app -f "$ROOT/tests/db/legacy-release-fixtures.sql" >/dev/null
  $P -d app -f "$ROOT/tests/db/legacy-release-production-shape.sql" >/dev/null
  $P -d app -f "$ROOT/tests/db/legacy-release-baseline.sql" >/dev/null
  pg_dump -h localhost -p 55433 -U postgres --format=custom -d app > "$S/legacy-fixture.dump"
  # Keep legacy synthetic identities confined to the private snapshot. The
  # ordinary acceptance DB and public synthetic backup must remain account-free.
  $P -d app -c "delete from public.ai_usage_logs where feature='legacy_release_fixture'; delete from auth.users where id in ('10000000-0000-4000-8000-000000000201','10000000-0000-4000-8000-000000000202'); delete from public.ib_programs where id='10000000-0000-4000-8000-000000000206'; delete from public.news_articles where id='10000000-0000-4000-8000-000000000205'; delete from public.brokers where id='10000000-0000-4000-8000-000000000203';" >/dev/null
  test "$($P -d app -tAc 'select count(*) from auth.users')" = 0
fi
# The following explicitly ordered prelude is only needed for the older
# representative production-shaped baseline; the normal stack installed these
# files before seeding. The same list is parsed by the isolated replay driver.
if [[ "${FX_REHEARSE_LEGACY:-0}" == 1 ]]; then
# BEGIN REVIEWABLE UPGRADE PRELUDE
$P -d app -f "$ROOT/supabase/migrations/20261201000100_broker_member_eligibility.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261201000200_regulatory_source_permission.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261201000300_broker_regulated_entity.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000100_member_feature_access.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000200_role_changes.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000300_news_source_url_dedupe.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000400_notification_eligibility.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000500_ai_attempt_budget.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000600_broker_offer_scope.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000700_broker_offer_evidence_parity.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000800_sec_broker_source_candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261202000900_ai_news_derivative_permission.sql" >/dev/null
$P -d app -f "$ROOT/supabase/migrations/20261205033805_broker_regulation_licence_identity.sql" >/dev/null
$P -d app -f "$ROOT/supabase/ib-verification-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/isolated-preview-reconciliation.sql" >/dev/null
# END REVIEWABLE UPGRADE PRELUDE
fi
# BEGIN REVIEWABLE UPGRADE CHAIN
$P -d app -f "$ROOT/supabase/ib-public-review-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/isolated-security-hardening.sql" >/dev/null
$P -d app -f "$ROOT/supabase/ib-direct-boundary-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/broker-profile-facts-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/broker-promotion-open-identity-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/broker-promotion-archive-only-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/broker_promotion_archive_only.sql"
$P -d app -f "$ROOT/supabase/broker-promotion-regional-filter-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/broker_promotion_regional_filter.sql"
$P -d app -f "$ROOT/supabase/price-alert-engine-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/price_alert_engine.sql"
$P -d app -f "$ROOT/supabase/economic-alert-preferences-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-alert-dispatch-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/economic_alert_preferences.sql"
$P -d app -f "$ROOT/supabase/personal-alert-active-member-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/personal_alert_active_member.sql"
$P -d app -f "$ROOT/supabase/active-private-workspace-candidate.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/active_private_workspace.sql"
$P -d app -f "$ROOT/supabase/web-push-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/notification-email-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/launch-content-boundary-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/ib-forwarding-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/ib-forwarding-security-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/editorial-attestation-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-calendar-collection-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/regulatory-withdrawal-status-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-calendar-bea-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/regulatory-disposition-observation-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-secondary-cache-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/bls-series-history-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/international-series-history-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-calendar-realtime-candidate.sql" >/dev/null
$P -d app -f "$ROOT/supabase/economic-employment-results-candidate.sql" >/dev/null
# END REVIEWABLE UPGRADE CHAIN
$P -d app -f "$ROOT/tests/db/web_push_boundary.sql"
$P -d app -f "$ROOT/tests/db/notification_email_boundary.sql"
$P -d app -f "$ROOT/tests/db/privileged_rpc_role_matrix.sql"
$P -d app -f "$ROOT/tests/db/broker_profile_boundary.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/ib_direct_boundary.sql" >/dev/null
$P -d app -f "$ROOT/tests/db/privileged_rpc_boundary.sql" >/dev/null
# Real-profile route fixture for production-mode browser acceptance, never live data.
if [ "${FX_ISOLATED_STACK:-0}" = "1" ]; then
  $P -d app -c "insert into brokers(slug,name,is_sample) values ('desktop-profile-fixture','Desktop Profile Fixture',false);" >/dev/null
  $P -d app -f "$ROOT/tests/db/broker_promotion_open_identity.sql"
  $P -d app -f "$ROOT/tests/db/seo-fixtures.sql" >/dev/null
  if [ "${FX_SEO_PAGINATION_FIXTURE:-0}" = "1" ]; then
    $P -d app -f "$ROOT/tests/db/seo-pagination-fixtures.sql" >/dev/null
  fi
  $P -d app -f "$ROOT/tests/db/launch-content-fixtures.sql" >/dev/null
  $P -d app -f "$ROOT/tests/db/launch-content-boundary.sql"
  $P -d app -f "$ROOT/tests/db/financial-fixtures.sql" >/dev/null
  if [ "${FX_SEED_HISTORICAL_RATES:-1}" = "1" ]; then
    $P -d app -f "$ROOT/tests/db/historical-fx-fixtures.sql" >/dev/null
  fi
fi
printf 'db-uri = "postgres://authenticator:authpw@localhost:55433/app"\ndb-schemas = "public"\ndb-anon-role = "anon"\njwt-secret = "%s"\nserver-port = 3002\nserver-host = "127.0.0.1"\n' "$SECRET" > pgrst.conf
if [ "${FX_ISOLATED_STACK:-0}" = "1" ] && [ "${FX_SEO_PAGINATION_FIXTURE:-0}" = "1" ]; then printf 'db-max-rows = 200\n' >> pgrst.conf; fi
(./postgrest pgrst.conf > pgrst.log 2>&1 &); (node "$ROOT/tests/e2e/local-stack/proxy.mjs" > proxy.log 2>&1 &); sleep 3
cat > "$S/app.env" <<ENV
export NEXT_PUBLIC_SITE_URL=http://localhost:3100
export NEXT_PUBLIC_APP_ENV=production
export NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321
export NEXT_PUBLIC_SUPABASE_ANON_KEY=$ANON
export SUPABASE_SERVICE_ROLE_KEY=$SERVICE
export CRON_SECRET=local-cron-secret-0123456789abcdef
ENV
echo "Stack ready. Next: source .stack/app.env && npm run build && npx next start -p 3100 & python3 tests/e2e/run.py"
