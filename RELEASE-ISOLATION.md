# Release isolation and IB schema preflight

2026-12-02: read-only inspection of the exact Vercel project showed both production and preview NEXT_PUBLIC_SUPABASE_URL values point at the same canonical Supabase project. No credentials or URLs disclosed. The matching Supabase project was ACTIVE_HEALTHY. Metadata-only SQL returned 83 application tables with RLS enabled, 141 policies, and no browser execution grant on the enumerated service RPCs. The deployed IB evidence table was absent. The legacy directory_public SELECT policy includes authenticated, whose user_id column grant permits reading approved applicants' private identifiers. Anonymous user_id read is denied.

**Release is blocked.** Do not run authenticated writes, signup, analytics, cron, migrations or fixtures against the shared preview database. Do not promote or modify production. Public preview build readiness alone does not prove database isolation.

## Preflight
Run scripts/check-release-isolation.mjs with FX_RELEASE_PRODUCTION_SUPABASE_URL and FX_RELEASE_PREVIEW_SUPABASE_URL set privately to the canonical public project URLs. Output contains only a result code, never the URLs. Missing, unsupported or same-project URLs exit 1. Distinct canonical refs are necessary, not sufficient: separately confirm preview credentials belong to that project, authentication redirects, migration state, no production secrets, and disposable data.

No service key required. Do not store real URLs or secrets in Git or logs. Current real-world result: SHARED_DATABASE_PROJECT.

## Reviewable schema correction
supabase/ib-verification-candidate.sql contains the previously accepted private evidence schema plus atomic legacy directory policy correction. The disposable schema fixture reproduces the actual legacy SELECT policy, and the candidate immediately narrows it before the application starts. The SQL refuses unexpected policy/grant drift. Run existing direct anonymous/private-subject and staff lifecycle tests against a separately authorized isolated database before any release. This candidate is intentionally outside automatic migrations, and must not be applied to production without separately authorized migration rehearsal, backup, rollback and release approval. Existing production evidence table absent, so no real IB verification status or badge certified.

Preflight local Node 22 tests passed 4/4, same-project CLI exited 1 and distinct-project CLI exited 0 using synthetic URLs. The actual PostgreSQL migration rehearsal awaits successor CI. No external service activated, no production data read, no production mutation.
