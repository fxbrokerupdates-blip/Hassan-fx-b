#!/usr/bin/env bash
# Isolated automation rehearsal only. No network destinations or production credentials.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || exit 1
umask 077
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE
root="$(mktemp -d)"
target="fx_retention_${BASHPID}"
trap 'dropdb --if-exists "$target" >/dev/null 2>&1 || true; rm -rf -- "$root"' EXIT
mkdir "$root/archives" "$root/recovery"
# Each generation is atomically published only after checksum verification.
for generation in 01 02 03; do
  staging="$(mktemp -d "$root/archives/.incomplete.XXXXXX")"
  pg_dump --format=custom --no-owner --file="$staging/app.dump" app
  (cd "$staging" && sha256sum app.dump > manifest.sha256 && sha256sum -c manifest.sha256)
  mv "$staging" "$root/archives/generation-$generation"
done
# Rehearse a second local recovery copy. Not a real offsite backup.
cp -a "$root/archives/generation-03" "$root/recovery/latest"
(cd "$root/recovery/latest" && sha256sum -c manifest.sha256)
# Bounded retention, only completed generation directories in this isolated workspace.
mapfile -t generations < <(find "$root/archives" -mindepth 1 -maxdepth 1 -type d -name 'generation-[0-9][0-9]' -printf '%f\n' | sort -r)
for old in "${generations[@]:2}"; do rm -rf -- "$root/archives/$old"; done
[[ ! -e "$root/archives/generation-01" && -d "$root/archives/generation-02" && -d "$root/archives/generation-03" ]]
# Demonstrate restore from the second copy after loss of the primary generation.
rm -rf -- "$root/archives/generation-03"
createdb "$target"
pg_restore --exit-on-error --no-owner --dbname="$target" "$root/recovery/latest/app.dump"
for db in app "$target"; do
 psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" -c "select count(*) from public.brokers;select count(*) from public.news_articles;select count(*) from public.macro_observations;select count(*) from public.scheduled_jobs;" > "$root/$db.check"
done
diff -q "$root/app.check" "$root/$target.check"
echo "PASS isolated backup generation, retention of two completed archives, secondary local copy and restoration after primary archive loss"
