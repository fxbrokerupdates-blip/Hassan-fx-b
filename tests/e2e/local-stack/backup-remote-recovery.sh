#!/usr/bin/env bash
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == fxbrokerupdates-blip/Hassan-fx-b ]] || exit 1
umask 077
root="$RUNNER_TEMP/fx-remote-recovery"
archive="$root/app.dump.gpg"
(cd "$root" && sha256sum -c manifest.sha256)
mkdir -m 700 "$root/gnupg"; export GNUPGHOME="$root/gnupg"
printf 'synthetic-recovery-only-%s-%s\n' "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT" | sha256sum | cut -d ' ' -f1 > "$root/key"
gpg --batch --no-tty --pinentry-mode loopback --passphrase-file "$root/key" --decrypt "$archive" > "$root/recovery.dump"
sudo systemctl start postgresql
sudo -u postgres psql -X -v ON_ERROR_STOP=1 <<'SQL'
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create role authenticator nologin noinherit;
create role supabase_auth_admin nologin;
create database fx_remote_recovery;
SQL
sudo -u postgres pg_restore --exit-on-error --no-owner -d fx_remote_recovery < "$root/recovery.dump"
sudo -u postgres psql -X -qAt -v ON_ERROR_STOP=1 -d fx_remote_recovery > "$root/actual.txt" <<'SQL'
select count(*) from public.brokers;
select count(*) from public.news_articles;
select count(*) from auth.users;
select count(*) from pg_policies where schemaname='public';
select md5(coalesce(string_agg(id::text||slug,E'\n' order by id),'')) from public.brokers;
SQL
diff -u "$root/expected.txt" "$root/actual.txt"
sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d fx_remote_recovery < tests/db/security_boundary_audit.sql
sudo -u postgres dropdb fx_remote_recovery
rm -f "$root/key" "$root/recovery.dump"
echo "PASS actual remote artifact retrieval and independent runner restore, row identity and RLS parity"
