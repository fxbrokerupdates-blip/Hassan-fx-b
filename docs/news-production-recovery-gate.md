# Production recovery gate (owner local execution)

Production project: jxmskfnhivbzcbeflzcs. Do not link or restore into production or uunqgrxixpbahftmdigc (development).

1. Use a privately encrypted local directory outside all Git repositories, cloud-sync folders and CI workspaces. Install PostgreSQL 17 client, Docker, and current Supabase CLI. Check `supabase db dump --help` and `supabase --version`. The CLI v4 uses --remote=<URL>; older CLI versions may require --db-url.
2. Open https://supabase.com/dashboard/project/jxmskfnhivbzcbeflzcs and Connect, choose session pooler on port 5432. Enter password only locally, using a secure prompt and URL encoding. Do not paste the connection string into chat, files, logs or screenshots. Disable terminal transcription; local process arguments can be visible to administrators.
3. Arrange a short owner-approved write-quiescence window for a consistent multi-file logical backup, or use a consistent dashboard backup if already available. Never stop production jobs by guessing. Capture aggregate inventory immediately before and after exports. Export roles, schema, data and migration history (commands below). Separately preserve custom auth/storage schema objects, grants and policies, extension versions, cron definitions and external configuration. Record only metadata in shared evidence, never credentials, JWT keys or job commands.
4. Prepare a fresh local Supabase PostgreSQL 17 stack in a separate working directory. Before importing any data, block external network egress at VM/firewall level, disable pg_cron execution and outbound webhooks/pg_net workers and do not configure any production provider keys. The target must be loopback, never a hosted project. Keep backups encrypted offline.
5. Restore roles/schema/data using the official CLI recovery guide with ON_ERROR_STOP=1 and one transaction; resolve platform-specific roles and managed-schema conflicts without dropping original production data. Restore custom auth/storage modifications and migration history explicitly. Keep cron jobs disabled. Compare aggregate row counts, keys, constraints, RLS and grants, auth/identity consistency, bucket counts, extension versions, scheduled job inventory and sample application reads. Confirm no external calls from the restored system.
6. Storage metadata is not a backup of binary objects: independently export any nonempty buckets through authorized Storage API and verify object hashes. Last observed production inventory had two buckets and zero objects; recheck at backup time. Export Auth provider/SMTP/redirect settings, Edge Functions source, environment variable names and secure configuration from their authorized owners. Never put values in source control. Check vault contents and secret restoration requirements; previous observed vault count was zero.
7. Rehearse backend migrations in order on the isolated copy with workers disabled. Verify idempotency, RLS, preserved data and rollback; verify restored admin login with local configuration. Record migration version, timestamps, aggregate inventory checks and redacted pass/fail evidence. No activation on the original project until owner verifies independent restore and approves the maintenance cutover.

## CLI export examples (current v4 syntax)
Use a private local shell with PROD_DB_URL populated securely. On Windows PowerShell use $env:PROD_DB_URL. The CLI prints target information; do not share command transcripts.
```powershell
supabase db dump --remote="$env:PROD_DB_URL" -f roles.sql --role-only
supabase db dump --remote="$env:PROD_DB_URL" -f schema.sql
supabase db dump --remote="$env:PROD_DB_URL" -f data.sql --use-copy --data-only -x "storage.buckets_vectors" -x "storage.vector_indexes"
supabase db dump --remote="$env:PROD_DB_URL" -f history_schema.sql --schema supabase_migrations
supabase db dump --remote="$env:PROD_DB_URL" -f history_data.sql --use-copy --data-only --schema supabase_migrations
Remove-Item Env:PROD_DB_URL
```
For every export verify exit code, nonzero expected files and SHA-256. Check managed schemas and migration-history presence before restoring; empty or absent migration-history schema is not itself an error if documented. Review custom changes using the official instructions rather than blindly importing provider-managed schema definitions. Do not run a remote reset. 
Use https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore and https://supabase.com/docs/guides/self-hosting/restore-from-platform for exact current restore flags.

## Verified starting inventory (not a backup)
73 MB PostgreSQL 17.12; 102 News articles (12 published, 90 pending_review); one auth user and identity; two Storage buckets, no objects; eight active cron jobs; zero Vault secrets. Values must be freshly recorded during backup. Production remains unchanged.
