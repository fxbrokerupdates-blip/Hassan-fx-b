#!/usr/bin/env bash
# Real production-build HTTP guard acceptance on an isolated loopback server.
set -euo pipefail
[[ "${FX_ISOLATED_STACK:-}" == 1 && "${NEXT_PUBLIC_SUPABASE_URL:-}" == http://localhost:54321 ]] || exit 1
root="$(mktemp -d)"
pid=""
cleanup(){ if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi; rm -rf -- "$root"; }
trap cleanup EXIT
VERCEL_ENV=preview FX_RELEASE_PRODUCTION_SUPABASE_URL=https://aaaaaaaaaaaaaaaaaaaa.supabase.co FX_APPROVED_PREVIEW_PROJECT_REF=aaaaaaaaaaaaaaaaaaaa node_modules/.bin/next start -H 127.0.0.1 -p 3101 >"$root/server.log" 2>&1 &
pid=$!
for i in $(seq 1 40); do
 if [[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:3101/)" == 503 ]]; then break; fi
 sleep .5
done
for route in / /login /signup /dashboard /admin /auth/callback /auth/confirm /auth/signout /api/track /api/heartbeat /api/cron/run; do
 status="$(curl -sS -D "$root/headers" -o "$root/body" -w '%{http_code}' "http://127.0.0.1:3101$route")"
 [[ "$status" == 503 ]] || { echo "Unexpected guard status $status for $route"; exit 1; }
 grep -qi 'cache-control: no-store' "$root/headers"
 grep -qi 'x-robots-tag: noindex, nofollow' "$root/headers"
 grep -q 'isolated database configuration required' "$root/body"
done
for route in /api/track /api/heartbeat /api/cron/run /login; do
 [[ "$(curl -sS -X POST -d '{}' -o /dev/null -w '%{http_code}' "http://127.0.0.1:3101$route")" == 503 ]]
done
echo "PASS actual preview HTTP fail-closed guard: 11 GET and 4 POST requests"
