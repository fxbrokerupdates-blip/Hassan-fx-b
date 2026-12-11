#!/usr/bin/env bash
# Disposable loopback-only encryption and restore acceptance, not a production job.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || { echo "Refusing non-isolated backup" >&2; exit 1; }
umask 077
export PGHOST=localhost PGPORT=55433 PGUSER=postgres
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOSTADDR PGOPTIONS
root="$(mktemp -d)"
target="fx_encrypted_restore_${BASHPID}"
created=0
cleanup() {
  if [[ "$created" == 1 ]]; then dropdb --if-exists "$target" >/dev/null 2>&1 || true; fi
  rm -rf -- "$root"
}
trap cleanup EXIT
mkdir -m 700 "$root/gnupg" "$root/primary" "$root/secondary" "$root/keys"
export GNUPGHOME="$root/gnupg"
openssl rand -hex 32 > "$root/keys/key"
openssl rand -hex 32 > "$root/keys/wrong"
gpg_options=(--batch --no-tty --no-symkey-cache --pinentry-mode loopback)
# Use the same executable backup implementation intended for the operator's
# development runner. Actual offsite mounting remains a separate gate.
export FX_BACKUP_MODE=isolated-test FX_BACKUP_PRIMARY_DIR="$root/primary" FX_BACKUP_SECONDARY_DIR="$root/secondary" FX_BACKUP_KEY_FILE="$root/keys/key" FX_BACKUP_KEEP=2
runner="$(cd "$(dirname "$0")/../../.." && pwd)/scripts/backup/create-encrypted-backup.sh"
if FX_BACKUP_MODE=development bash "$runner" >/dev/null 2>&1; then echo "Unsafe development target accepted" >&2; exit 1; fi
bash -n "$runner"
# Verify actual runner retention, preserving unrelated and corrupt generations.
mkdir -m 700 "$root/primary/unrelated" "$root/secondary/unrelated"
for dir in "$root/primary" "$root/secondary"; do
  mkdir -m 700 "$dir/20000101T000000-aaaaaaaaaaaa"
  printf 'corrupt archive' > "$dir/20000101T000000-aaaaaaaaaaaa/app.dump.gpg"
  printf '%064d  app.dump.gpg\n' 0 > "$dir/20000101T000000-aaaaaaaaaaaa/manifest.sha256"
done
first="$(bash "$runner")"
sleep 1
second="$(bash "$runner")"
sleep 1
generation="$(bash "$runner")"
for dir in "$root/primary" "$root/secondary"; do
  [[ ! -e "$dir/$first" && -d "$dir/$second" && -d "$dir/$generation" ]]
  [[ -d "$dir/unrelated" && -f "$dir/20000101T000000-aaaaaaaaaaaa/app.dump.gpg" ]]
  (cd "$dir/$second" && sha256sum -c manifest.sha256)
  (cd "$dir/$generation" && sha256sum -c manifest.sha256)
done
echo "PASS actual reusable backup retention and corrupt/unrelated generation preservation"
test -s "$root/primary/$generation/app.dump.gpg"
(cd "$root/primary/$generation" && sha256sum -c manifest.sha256)
(cd "$root/secondary/$generation" && sha256sum -c manifest.sha256)
# Simulate primary loss; restore from independently copied encrypted archive.
rm -- "$root/primary/$generation/app.dump.gpg" "$root/primary/$generation/manifest.sha256"
archive="$root/secondary/$generation/app.dump.gpg"
if gpg "${gpg_options[@]}" --passphrase-file "$root/keys/wrong" --decrypt "$archive" >/dev/null 2>&1; then
  echo "Wrong encryption key was accepted" >&2; exit 1
fi
head -c -12 "$archive" > "$root/truncated.gpg"
if gpg "${gpg_options[@]}" --passphrase-file "$root/keys/key" --decrypt "$root/truncated.gpg" >/dev/null 2>&1; then
  echo "Truncated ciphertext was accepted" >&2; exit 1
fi
# Verify authenticated decryption completed before creating/restoring a fresh DB.
gpg "${gpg_options[@]}" --passphrase-file "$root/keys/key" --decrypt "$archive" > "$root/recovery.dump"
test -s "$root/recovery.dump"
createdb "$target"
created=1
pg_restore --exit-on-error --no-owner --dbname="$target" "$root/recovery.dump"
rm -- "$root/recovery.dump"
for db in app "$target"; do
  psql -X -qAt -v ON_ERROR_STOP=1 -d "$db" > "$root/$db.check" <<'SQL'
select 'brokers:'||count(*) from public.brokers;
select 'articles:'||count(*) from public.news_articles;
select 'auth_users:'||count(*) from auth.users;
select 'roles:'||count(*) from public.roles;
select 'jobs:'||count(*) from public.scheduled_jobs;
select schemaname||'.'||tablename||':'||policyname||':'||cmd||':'||coalesce(qual,'')||':'||coalesce(with_check,'') from pg_policies where schemaname='public' order by tablename,policyname;
SQL
done
diff -q "$root/app.check" "$root/$target.check"
echo "PASS isolated encrypted archive, checksum, wrong key and truncation rejection, separate recovery copy and restored data/policy parity"
