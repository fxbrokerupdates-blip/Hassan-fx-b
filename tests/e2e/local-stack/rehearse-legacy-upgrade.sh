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
pg_restore --exit-on-error --no-owner -d "$db" "$ROOT/.stack/legacy-fixture.dump"
# Compare all original broker rows and article IDs/content before and after the actual upgrade.
fingerprint(){ psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" <<'SQL'
select md5(coalesce(string_agg((to_jsonb(b)-'profile_facts')::text,E'\n' order by id),'')) from public.brokers b;
select md5(coalesce(string_agg(to_jsonb(a)::text,E'\n' order by id),'')) from public.news_articles a;
select count(*) from public.brokers where slug='legacy-recovery-fixture' and is_sample;
SQL
}
fingerprint > "$root/before"
[[ "$(tail -1 "$root/before")" == 1 ]]
# Extract only explicit version-controlled candidate paths, not SQL tests or shell commands.
mapfile -t chain < <(sed -n '/^# BEGIN REVIEWABLE UPGRADE CHAIN$/,/^# END REVIEWABLE UPGRADE CHAIN$/p' "$ROOT/tests/e2e/local-stack/start.sh" | sed -n 's|^\$P -d app -f "\$ROOT/\(supabase/[a-zA-Z0-9._-]*\.sql\)".*$|\1|p')
[[ "${#chain[@]}" -ge 12 ]]
for path in "${chain[@]}"; do
  echo "Applying $path to disposable restored database"
  psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/$path" >/dev/null
done
fingerprint > "$root/after"
diff -u "$root/before" "$root/after"
for test in security_boundary_audit.sql active_private_workspace.sql personal_alert_active_member.sql web_push_boundary.sql notification_email_boundary.sql privileged_rpc_role_matrix.sql broker_promotion_regional_filter.sql; do
  psql -X -q -v ON_ERROR_STOP=1 -d "$db" -f "$ROOT/tests/db/$test"
done
echo "PASS restored legacy fixture candidate-chain migration, original broker/article data preservation, private permissions and rollback role acceptance"
