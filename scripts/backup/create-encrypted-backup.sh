#!/usr/bin/env bash
# Operator-run development backup. No production or external destinations by default.
set -euo pipefail
umask 077
die(){ printf '%s\n' "$1" >&2; exit 1; }
mode="${FX_BACKUP_MODE:-}"
if [[ "$mode" == isolated-test ]]; then
 [[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || die "Isolated test stack required"
 [[ "${PGHOST:-}" == localhost && "${PGPORT:-}" == 55433 && "${PGUSER:-}" == postgres ]] || die "Unexpected fixture database endpoint"
 db=app
elif [[ "$mode" == development ]]; then
 dev="${FX_BACKUP_DEV_REF:-}"; prod="${FX_BACKUP_PRODUCTION_REF:-}"
 [[ "$dev" =~ ^[a-z0-9]{20}$ && "$prod" =~ ^[a-z0-9]{20}$ && "$dev" != "$prod" ]] || die "Distinct reviewed project refs required"
 [[ "${PGHOST:-}" == "db.$dev.supabase.co" && "${PGPORT:-5432}" == 5432 && "${PGSSLMODE:-}" == verify-full ]] || die "Expected direct TLS-verified development endpoint"
 [[ "${FX_BACKUP_ALLOW_DEVELOPMENT:-}" == 1 && -n "${PGUSER:-}" && -f "${PGPASSFILE:-/nonexistent}" ]] || die "Development backup credentials not authorized"
 [[ "$(stat -c %a "$PGPASSFILE")" == 600 ]] || die "PGPASSFILE must be private"
 db=postgres
else
 die "Explicit isolated-test or development mode required"
fi
# Ignore overrides that could silently select another server.
unset PGSERVICE PGSERVICEFILE PGDATABASE PGHOSTADDR PGOPTIONS PGPASSWORD
primary="${FX_BACKUP_PRIMARY_DIR:-}"; secondary="${FX_BACKUP_SECONDARY_DIR:-}"; key="${FX_BACKUP_KEY_FILE:-}"
[[ "$primary" == /* && "$secondary" == /* && "$key" == /* ]] || die "Absolute backup and key paths required"
[[ -d "$primary" && -d "$secondary" && -f "$key" && ! -L "$key" ]] || die "Pre-existing backup directories and key required"
primary="$(realpath "$primary")"; secondary="$(realpath "$secondary")"; key="$(realpath "$key")"
[[ "$primary" != "$secondary" && "$primary/" != "$secondary/"* && "$secondary/" != "$primary/"* ]] || die "Backup directories must be independent"
[[ "$key" != "$primary/"* && "$key" != "$secondary/"* && "$(stat -c %a "$key")" == 600 && $(wc -c < "$key") -ge 32 ]] || die "Private separate encryption key required"
[[ "$(stat -c %a "$primary")" == 700 && "$(stat -c %a "$secondary")" == 700 ]] || die "Backup directories must be private"
if [[ "$mode" == development ]]; then
 [[ "${FX_BACKUP_OFFSITE_APPROVED:-}" == 1 ]] || die "Approved offsite mount required"
 command -v findmnt >/dev/null || die "Mount verification unavailable"
 fs="$(findmnt -n -o FSTYPE --target "$secondary")"
 case "$fs" in nfs|nfs4|cifs|fuse.sshfs) ;; *) die "Secondary storage is not a recognized remote filesystem";; esac
 [[ "$(stat -c %d "$primary")" != "$(stat -c %d "$secondary")" ]] || die "Secondary must be a separate mounted filesystem"
fi
keep="${FX_BACKUP_KEEP:-7}"
[[ "$keep" =~ ^[0-9]+$ && "${#keep}" -le 2 ]] || die "Invalid retention"
keep=$((10#$keep))
(( keep >= 2 && keep <= 30 )) || die "Retention must be 2-30 complete generations"
exec 9>"$primary/.fx-backup.lock"
flock -n 9 || die "Backup already running"
# Directory names are unique, sortable, and never caller-controlled.
stamp="$(date -u +%Y%m%dT%H%M%S)-$(openssl rand -hex 6)"
work="$(mktemp -d "$primary/.pending.XXXXXXXX")"
copy="$(mktemp -d "$secondary/.pending.XXXXXXXX")"
cleanup(){ rm -rf -- "$work" "$copy"; }
trap cleanup EXIT
gpg_options=(--batch --no-tty --no-symkey-cache --pinentry-mode loopback)
# No unencrypted dump is written to either backup destination.
pg_dump --format=custom --no-owner --dbname="$db" |
 gpg "${gpg_options[@]}" --passphrase-file "$key" --cipher-algo AES256 --s2k-digest-algo SHA256 --symmetric --output "$work/app.dump.gpg"
test -s "$work/app.dump.gpg"
(cd "$work" && sha256sum app.dump.gpg > manifest.sha256 && sha256sum -c manifest.sha256 >/dev/null)
# Authenticate ciphertext and prove the payload is a readable PG archive.
gpg "${gpg_options[@]}" --passphrase-file "$key" --decrypt "$work/app.dump.gpg" | { pg_restore --list >/dev/null && cat >/dev/null; }
cp -- "$work/app.dump.gpg" "$work/manifest.sha256" "$copy/"
(cd "$copy" && sha256sum -c manifest.sha256 >/dev/null)
gpg "${gpg_options[@]}" --passphrase-file "$key" --decrypt "$copy/app.dump.gpg" | { pg_restore --list >/dev/null && cat >/dev/null; }
mv -T -- "$copy" "$secondary/$stamp"
mv -T -- "$work" "$primary/$stamp"
# Only prune complete, checksummed, strictly named generations after both new
# copies are verified. Unknown files and incomplete/corrupt generations remain.
for dir in "$primary" "$secondary"; do
 mapfile -t complete < <(find "$dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort -r | while IFS= read -r n; do
   [[ "$n" =~ ^[0-9]{8}T[0-9]{6}-[a-f0-9]{12}$ ]] || continue
   [[ -f "$dir/$n/app.dump.gpg" && -f "$dir/$n/manifest.sha256" && ! -L "$dir/$n/app.dump.gpg" && ! -L "$dir/$n/manifest.sha256" ]] || continue
   [[ "$(wc -l < "$dir/$n/manifest.sha256")" == 1 ]] && grep -Eq '^[a-f0-9]{64}  app\.dump\.gpg
   printf '%s\n' "$n"
 done)
 for ((i=keep;i<${#complete[@]};i++)); do
   n="${complete[i]}"
   [[ "$n" != "$stamp" ]] || continue
   rm -- "$dir/$n/app.dump.gpg" "$dir/$n/manifest.sha256"
   rmdir -- "$dir/$n" || true
 done
done
printf '%s\n' "$stamp"
 "$dir/$n/manifest.sha256" || continue
   (cd "$dir/$n" && sha256sum -c manifest.sha256 >/dev/null 2>&1) || continue
   printf '%s\n' "$n"
 done)
 for ((i=keep;i<${#complete[@]};i++)); do
   n="${complete[i]}"
   rm -- "$dir/$n/app.dump.gpg" "$dir/$n/manifest.sha256"
   rmdir -- "$dir/$n" || true
 done
done
printf '%s\n' "$stamp"
