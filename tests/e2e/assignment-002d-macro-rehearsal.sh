#!/usr/bin/env bash
# Rehearse exact PR103 candidate DDL in disposable PG17, with cron registration omitted.
# No collectors are scheduled; no production credentials are used.
set -euo pipefail
test "${FX_TEST_EXTERNAL_PG:-}" = 1
test "$(psql -h localhost -p 55433 -U postgres -d app -Atc 'show server_version_num')" -ge 170000
ref=a9d3b75d9ce8d3ef1c6f9357ac5b84d11b8177ea
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
git archive "$ref" supabase/economic-intelligence | tar -x -C "$dir"
P=(psql -X -h localhost -p 55433 -U postgres -d app -v ON_ERROR_STOP=1)
for file in "$dir"/supabase/economic-intelligence/*.candidate.sql; do
  # Only strip the exact top-level cron registration statements from the immutable source.
  # Real DDL/RPC implementations are otherwise unchanged.
  sed '/^select cron\.schedule(/d' "$file" > "$dir/isolated.sql"
  "${P[@]}" -f "$dir/isolated.sql" >/dev/null
  echo "PASS pinned PR103 candidate $(basename "$file") (no cron registration)"
done
"${P[@]}" -c "notify pgrst,'reload schema';"
sleep 1
