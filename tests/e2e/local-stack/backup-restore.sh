#!/usr/bin/env bash
# A disposable full database archive/restore rehearsal; never accepts a remote DSN.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || { echo "Refusing non-isolated backup" >&2; exit 1; }
umask 077
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE
tmp="$(mktemp -d)"
target="fx_restore_${BASHPID}"
cleanup() { dropdb --if-exists "$target" >/dev/null 2>&1 || true; rm -rf "$tmp"; }
trap cleanup EXIT
# Include schema, contents, constraints, RLS policies, functions and auth records.
pg_dump --format=custom --no-owner --file="$tmp/app.dump" app
test -s "$tmp/app.dump"
(cd "$tmp" && sha256sum app.dump > manifest.sha256 && sha256sum -c manifest.sha256)
createdb "$target"
pg_restore --exit-on-error --no-owner --dbname="$target" "$tmp/app.dump" >"$tmp/restore.log" 2>&1 || { tail -n 15 "$tmp/restore.log"; exit 1; }
# Compare stable application counts and actual policy definitions. The original
# database remains untouched and no credentials or archive bytes are uploaded.
for db in app "$target"; do
  psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" > "$tmp/$db.check" <<'SQL'
select 'brokers:'||count(*) from public.brokers;
select 'articles:'||count(*) from public.news_articles;
select 'auth_users:'||count(*) from auth.users;
select 'roles:'||count(*) from public.roles;
select 'feature_flags:'||count(*) from public.feature_flags;
select 'job_definitions:'||count(*) from public.scheduled_jobs;
select schemaname||'.'||tablename||':'||policyname||':'||cmd||':'||coalesce(qual,'')||':'||coalesce(with_check,'') from pg_policies where schemaname='public' order by tablename,policyname;
SQL
done
diff -q "$tmp/app.check" "$tmp/$target.check"
psql -X -v ON_ERROR_STOP=1 -d "$target" <<'SQL'
begin;
set local role anon;
do $restore_test$
begin
 if exists(select 1 from public.news_articles where status<>'published') then raise exception 'Restored anon RLS leaks drafts';end if;
 if has_function_privilege('anon','public.rate_limit_hit(text,int,int)','execute') then raise exception 'Restored quota RPC exposed';end if;
 if not exists(select 1 from public.brokers where slug='desktop-profile-fixture') then raise exception 'Restored public fixture missing';end if;
end;
$restore_test$;
rollback;
SQL
echo "PASS isolated full archive checksum, separate restore, application counts, policy parity and restored anonymous authorization"
