#!/usr/bin/env bash
# Timer-safe wrapper; only approved isolated/development backup modes are supported by the underlying runner.
set -euo pipefail
umask 077
status="${FX_BACKUP_STATUS_FILE:-}"
[[ "$status" == /* && ! -L "$status" && -d "$(dirname "$status")" && "$(stat -c %a "$(dirname "$status")")" == 700 ]] || { echo "Private backup status directory required" >&2; exit 1; }
root="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp "$(dirname "$status")/.status.XXXXXXXX")"
trap 'rm -f -- "$tmp"' EXIT
if generation="$(bash "$root/create-encrypted-backup.sh")"; then
  printf 'success %s %s\n' "$(date -u +%FT%TZ)" "$generation" > "$tmp"
  mv -T -- "$tmp" "$status"
  echo "Backup completed: $generation"
else
  printf 'failure %s\n' "$(date -u +%FT%TZ)" > "$tmp"
  mv -T -- "$tmp" "$status"
  echo "Backup failed; inspect protected operator logs" >&2
  exit 1
fi
