#!/usr/bin/env bash
# Actual systemd timer invocations, runner-local database only, synthetic archive for off-runner recovery.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 && "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == fxbrokerupdates-blip/Hassan-fx-b ]] || exit 1
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOSTADDR PGOPTIONS
# Refuse any non-fixture auth account before remote artifact publication.
[[ "$(psql -X -qAt -d app -c 'select count(*) from auth.users')" == 0 ]]
umask 077
root="$RUNNER_TEMP/fx-scheduled-backup"
mkdir -m 700 "$root" "$root/primary" "$root/secondary" "$root/status" "$root/keys" "$root/gnupg" "$root/offsite"
# Public reproducible TEST-ONLY key, never usable for real database backup.
printf 'synthetic-recovery-only-%s-%s\n' "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT" | sha256sum | cut -d ' ' -f1 > "$root/keys/key"
invoke(){
 local num="$1" key="$2" want="$3"
 local unit="fx-backup-${GITHUB_RUN_ID}-$num"
 sudo systemd-run --unit="$unit" --on-active=2s --timer-property=AccuracySec=1s --property="User=$(id -un)" --property="WorkingDirectory=$ROOT" \
   /usr/bin/env FX_ISOLATED_STACK=1 NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321 PGHOST=localhost PGPORT=55433 PGUSER=postgres GNUPGHOME="$root/gnupg" FX_BACKUP_MODE=isolated-test FX_BACKUP_PRIMARY_DIR="$root/primary" FX_BACKUP_SECONDARY_DIR="$root/secondary" FX_BACKUP_KEY_FILE="$key" FX_BACKUP_KEEP=2 FX_BACKUP_STATUS_FILE="$root/status/$num" bash "$ROOT/scripts/backup/run-scheduled-backup.sh"
 for i in $(seq 1 90); do [[ -s "$root/status/$num" ]] && break; sleep 1; done
 [[ "$(cut -d ' ' -f1 "$root/status/$num")" == "$want" ]]
 sudo systemctl stop "$unit.timer" 2>/dev/null || true
}
invoke 1 "$root/keys/key" success
invoke 2 "$root/keys/key" success
invoke 3 "$root/keys/key" success
invoke 4 "$root/keys/missing" failure
first="$(awk '{print $3}' "$root/status/1")"; newest="$(awk '{print $3}' "$root/status/3")"
for dir in "$root/primary" "$root/secondary"; do
 [[ ! -e "$dir/$first" && -d "$dir/$newest" ]]
 [[ "$(find "$dir" -mindepth 1 -maxdepth 1 -type d | wc -l)" == 2 ]]
 (cd "$dir/$newest" && sha256sum -c manifest.sha256)
done
cp "$root/secondary/$newest/app.dump.gpg" "$root/secondary/$newest/manifest.sha256" "$root/offsite/"
psql -X -qAt -v ON_ERROR_STOP=1 -d app > "$root/offsite/expected.txt" <<'SQL'
select count(*) from public.brokers;
select count(*) from public.news_articles;
select count(*) from auth.users;
select count(*) from pg_policies where schemaname='public';
select md5(coalesce(string_agg(id::text||slug,E'\n' order by id),'')) from public.brokers;
SQL
rm -rf "$root/primary/$newest"
echo "PASS three actual timer executions, failure status monitoring, integrity and two-generation retention; primary copy removed"
