# Production private export and independent restore

Project: jxmskfnhivbzcbeflzcs. Production PostgreSQL 17.12 observed. No credential is stored in this repository. The export script is an operator-run procedure, not proof of an executed export or restore.

## Owner configuration (one time)
1. Open https://supabase.com/dashboard/project/jxmskfnhivbzcbeflzcs and Connect. On an authorized private Linux/WSL runner use the Session pooler (5432) or direct connection (IPv6 if required), not transaction pooling. Obtain the existing database password from the owner's secure store. Configure verify-full TLS and trusted Supabase CA as needed. Put the complete connection URL only in a private absolute 0600 file outside the checkout and backups. Do not paste it into chat, GitHub, CI or shell history. Do not reset the database password merely to run this procedure.
2. On that runner install/verify Supabase CLI, Docker, compatible PostgreSQL client, Python 3, GPG and the utilities checked by the script. Use an encrypted private working filesystem. Prepare separate 0700 primary and approved private remote mounted secondary directories (NFS/NFS4/CIFS/SSHFS on a separate filesystem); a separate 0600 GPG recovery-key file of at least 32 bytes outside both backup directories. Retain the recovery key separately. Avoid shared process access: database URLs are passed to local CLI processes. No public CI.
3. Authorize a consistent snapshot window and quiesce every production writer and scheduled ingest using existing operational controls. Independently confirm quiescence; the script does not stop writers. Arrange an isolated compatible restore target and keep outgoing jobs, integrations and notifications disabled. Never restore over production.

Set these environment variables on the private runner (values below are paths, not credentials):

```bash
export FX_PRODUCTION_EXPORT_APPROVED=jxmskfnhivbzcbeflzcs
export FX_PRIVATE_ENCRYPTED_WORKSPACE=yes
export FX_WRITES_QUIESCED=yes
export FX_OFFSITE_APPROVED=yes
export FX_PROD_DB_URL_FILE=/private/secrets/production-db-url
export FX_BACKUP_KEY_FILE=/private/secrets/backup-key
export FX_BACKUP_PRIMARY_DIR=/private/encrypted-backups
export FX_BACKUP_SECONDARY_DIR=/private/offsite-mount
bash scripts/backup/export-production-private.sh
```

Set affirmative flags only after the associated condition is actually satisfied. Replace paths with real private locations. Resume writers after export or failure in coordination with the operator. The script checks identity, TLS, permissions, CLI, archive readability and the encrypted offsite copy. If storage objects are present it stops: export their bytes separately with authorized access and verify the manifest before proceeding.

## Independent recovery acceptance

Use the offsite copy, not the primary. Verify outer manifest, decrypt only into a private encrypted temporary directory on the separate recovery environment, and verify the inner manifest. Restore into a clean compatible Supabase environment using the official restore instructions (https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore). Verify the restore destination independently; never use the production URL. Restore roles, schema and data using the documented psql error-stopping single transaction procedure, and migration history as appropriate. Review managed auth/storage definitions against the clean environment; apply only compatible custom policies/triggers/functions, not a blind replacement of managed schemas. Separately recover necessary platform settings, secrets, vault contents, Edge Function configuration and any storage objects using authorized secure exports. Capture these inventories as part of backup completeness; do not commit contents.

Compare production snapshot inventories with restored schema, table counts and data digests, constraints, grants, RLS policies and role visibility; test anonymous/member/admin access and auth behavior on the isolated target. Confirm actual object checksums and no unintended external effects. Keep private logs and manifests with backup. Return only sanitized acceptance evidence (generation ID, time, checksums of encrypted archives, separate restore identity, checks performed and pass/fail); no records or credentials. If any item fails, production migrations and deployment stay blocked.

The script is a prepared export mechanism, not a complete platform disaster-recovery solution until these additional checks pass. No production restore or release was executed by this change.
