# Development history acceptance — 2026-12-10

Development database only (fxbrokerupdates-development):
- Private archive schema applied; RLS and public schema/table denial checked.
- Transactional test checked original/revised observations, uniqueness, non-approved sources and pre-release timestamps. Test fixtures rolled back.
- One real BEA GDP observation retained from live API evidence, source policy https://www.bea.gov/help/faq/147. No consensus archived.
- Private HTTP extension transport; two security-invoker functions; anonymous and authenticated execution denied.
- Positive insert, duplicate, source rejection and stale-payload rollback tests passed.
- Non-login writer role: INSERT only; SELECT, UPDATE, DELETE, bypass-RLS and login denied.
- Manual fixed-origin collection executed as restricted role. No duplicate rows.
- pg_cron 1.6.4 enabled; development job fx-calendar-bea-dev-30m registered active. Scheduled run history still needs acceptance.
- Production schema not activated. No verified production backup/restore or production storage quota. Production archive and scheduling remain blocked until these are satisfied.
- Scope is BEA GDP actual only. No claim of worldwide results, all historical releases or real-time collection.
