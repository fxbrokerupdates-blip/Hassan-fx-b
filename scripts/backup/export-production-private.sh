#!/usr/bin/env bash
# Owner-operated production export. Run ONLY on the private authorized Linux/WSL runner.
# No production restoration, password reset, schema mutation, upload or deletion is performed.
set +x
set -euo pipefail
umask 077
die(){ printf '%s\n' "$1" >&2; exit 1; }
[[ "${FX_PRODUCTION_EXPORT_APPROVED:-}" == jxmskfnhivbzcbeflzcs ]] || die 'Explicit production export approval required'
[[ "${FX_PRIVATE_ENCRYPTED_WORKSPACE:-}" == yes && "${FX_WRITES_QUIESCED:-}" == yes && "${FX_OFFSITE_APPROVED:-}" == yes ]] || die 'Encrypted workspace, consistent snapshot window and approved offsite mount required'
for bin in supabase docker psql python3 gpg tar sha256sum stat realpath findmnt openssl flock; do command -v "$bin" >/dev/null || die "Missing tool: $bin"; done
secret="${FX_PROD_DB_URL_FILE:-}"; key="${FX_BACKUP_KEY_FILE:-}"
primary="${FX_BACKUP_PRIMARY_DIR:-}"; secondary="${FX_BACKUP_SECONDARY_DIR:-}"
for file in "$secret" "$key"; do
 [[ "$file" == /* && -f "$file" && ! -L "$file" && "$(stat -c %a "$file")" == 600 ]] || die 'Credentials and recovery key require private absolute 0600 files'
done
[[ "$(wc -c < "$key")" -ge 32 ]] || die 'Recovery key too short'
for dir in "$primary" "$secondary"; do
 [[ "$dir" == /* && -d "$dir" && ! -L "$dir" && "$(stat -c %a "$dir")" == 700 ]] || die 'Private absolute 0700 backup directories required'
done
primary="$(realpath "$primary")"; secondary="$(realpath "$secondary")"; secret="$(realpath "$secret")"; key="$(realpath "$key")"
[[ "$primary" != "$secondary" && "$primary/" != "$secondary/"* && "$secondary/" != "$primary/"* ]] || die 'Backup locations must be independent'
for file in "$secret" "$key"; do
 [[ "$file" != "$primary/"* && "$file" != "$secondary/"* ]] || die 'Keep credentials and recovery key separate from backups'
done
[[ "$(stat -c %d "$primary")" != "$(stat -c %d "$secondary")" ]] || die 'Offsite must be a separate mounted filesystem'
case "$(findmnt -n -o FSTYPE --target "$secondary")" in nfs|nfs4|cifs|fuse.sshfs) ;; *) die 'Approved private remote mount not detected';; esac
# Validate exact project identity and TLS configuration without printing the URL.
python3 - "$secret" <<'PY'
from pathlib import Path
from urllib.parse import urlsplit, parse_qs, unquote
import sys
try:
    raw=Path(sys.argv[1]).read_text().strip()
    u=urlsplit(raw)
    ref="jxmskfnhivbzcbeflzcs"
    host=u.hostname or ""
    user=unquote(u.username or "")
    direct=host=="db."+ref+".supabase.co" and user=="postgres"
    pooler=host.endswith(".pooler.supabase.com") and user=="postgres."+ref
    opts=parse_qs(u.query)
    assert u.scheme in ("postgresql","postgres") and (direct or pooler) and u.port in (None,5432) and u.path=="/postgres"
    assert u.password and not u.fragment and opts.get("sslmode")==["verify-full"]
    # Only TLS parameters are allowed; no alternate host/options overrides.
    assert set(opts)<= {"sslmode","sslrootcert"}
except Exception:
    print("Database connection does not match the production project/session endpoint and verified TLS.",file=sys.stderr)
    sys.exit(1)
PY
db_url="$(cat "$secret")"
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOST PGHOSTADDR PGPORT PGUSER PGOPTIONS PGPASSWORD PGPASSFILE PGSSLMODE PGSSLROOTCERT
export PGCONNECT_TIMEOUT=15
exec 9>"$primary/.production-export.lock"
flock -n 9 || die 'Export already running'
stamp="$(date -u +%Y%m%dT%H%M%S)-$(openssl rand -hex 6)"
work="$(mktemp -d "$primary/.production-work.XXXXXXXX")"
stage="$(mktemp -d "$secondary/.production-copy.XXXXXXXX")"
cleanup(){ rm -rf -- "$work" "$stage"; }
trap cleanup EXIT
# All CLI/SQL output is confined to the private encrypted work directory.
mkdir -m 700 "$work/payload"
payload="$work/payload"
if ! psql -X -v ON_ERROR_STOP=1 -At --dbname "$db_url" -c "SELECT current_database(), current_setting('server_version'), (SELECT ssl FROM pg_stat_ssl WHERE pid=pg_backend_pid());" >"$payload/server.txt" 2>"$work/preflight.log"; then die 'Database preflight failed; verify credentials and certificate on private runner'; fi
grep -Eq '^postgres\|17\.[^|]+\|t$' "$payload/server.txt" || die 'Unexpected database/version/TLS session'
supabase --version >"$payload/cli-version.txt" 2>"$work/cli.log"
docker info >"$work/docker.log" 2>&1 || die 'Docker engine unavailable'
help="$(supabase db dump --help 2>&1)"
if grep -q -- '--db-url' <<<"$help"; then arg=(--db-url "$db_url"); elif grep -q -- '--remote' <<<"$help"; then arg=("--remote=$db_url"); else die 'Unsupported Supabase CLI; review current dump help'; fi
dump(){ supabase db dump "${arg[@]}" "$@" >>"$work/dump.log" 2>&1 || die 'Export command failed on private runner'; }
dump --role-only -f "$payload/roles.sql"
dump -f "$payload/schema.sql"
dump --data-only --use-copy -x storage.buckets_vectors -x storage.vector_indexes -f "$payload/data.sql"
# Preserve migration history if present; absence is documented rather than creating it.
if [[ "$(psql -X -At --dbname "$db_url" -c "SELECT to_regnamespace('supabase_migrations') IS NOT NULL" 2>"$work/history.log")" == t ]]; then
 dump --schema supabase_migrations -f "$payload/history_schema.sql"
 dump --schema supabase_migrations --data-only --use-copy -f "$payload/history_data.sql"
else printf '%s\n' 'No supabase_migrations schema' >"$payload/history-status.txt"; fi
# Capture managed schema definitions separately for review/diff against the clean restored stack.
dump --schema auth,storage -f "$payload/auth-storage-schema-review.sql"
# The managed schema dump is an inspection reference, not blindly executable over Supabase defaults.
psql -X -v ON_ERROR_STOP=1 -At --dbname "$db_url" -c "SELECT count(*) FROM storage.objects;" >"$payload/storage-object-count.txt" 2>"$work/storage.log" || die 'Cannot inventory storage objects'
[[ "$(cat "$payload/storage-object-count.txt")" == 0 ]] || die 'Storage objects exist: separately export and verify private object bytes before acceptance'
# No plaintext is copied to the offsite location. The work volume must already be encrypted.
for file in roles.sql schema.sql data.sql auth-storage-schema-review.sql; do [[ -s "$payload/$file" ]] || die 'Missing expected dump component'; done
(cd "$payload" && sha256sum -- *.sql *.txt >manifest.sha256 && sha256sum -c manifest.sha256 >/dev/null)
gpg_opts=(--batch --no-tty --no-symkey-cache --pinentry-mode loopback)
tar -C "$payload" -cf - . | gpg "${gpg_opts[@]}" --passphrase-file "$key" --cipher-algo AES256 --symmetric --output "$work/production.tar.gpg" 2>"$work/encryption.log"
gpg "${gpg_opts[@]}" --passphrase-file "$key" --decrypt "$work/production.tar.gpg" 2>"$work/decrypt.log" | tar -tf - >/dev/null
mkdir -m 700 "$work/ready"
mv "$work/production.tar.gpg" "$work/ready/"
(cd "$work/ready" && sha256sum production.tar.gpg >manifest.sha256)
cp "$work/ready/production.tar.gpg" "$work/ready/manifest.sha256" "$stage/"
(cd "$stage" && sha256sum -c manifest.sha256 >/dev/null)
gpg "${gpg_opts[@]}" --passphrase-file "$key" --decrypt "$stage/production.tar.gpg" 2>"$work/offsite-check.log" | tar -tf - >/dev/null
mv -T "$stage" "$secondary/$stamp"
mv -T "$work/ready" "$primary/$stamp"
printf 'Encrypted export generation: %s\n' "$stamp"
printf '%s\n' 'Export only — independent restore and managed-schema/configuration acceptance still required.'
