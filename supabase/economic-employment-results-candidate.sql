-- Isolated candidate: immutable first observed official release, separate from revisable series.
BEGIN;
CREATE TABLE IF NOT EXISTS public.economic_employment_releases (
 release_date date PRIMARY KEY,
 reference_period date NOT NULL UNIQUE CHECK(extract(day from reference_period)=1),
 scheduled_utc timestamptz NOT NULL,
 observed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 payrolls integer NOT NULL CHECK(abs(payrolls::bigint)<=10000000),
 previous_payrolls integer,
 revised_previous integer,
 unemployment numeric CHECK(unemployment BETWEEN 0 AND 100),
 source_url text NOT NULL,
 CHECK(observed_at>=scheduled_utc),
 CHECK((scheduled_utc AT TIME ZONE 'UTC')::date=release_date),
 CHECK(reference_period<release_date),
 CHECK((previous_payrolls IS NULL)=(revised_previous IS NULL)),
 CHECK(source_url='https://www.bls.gov/news.release/archives/empsit_'||to_char(release_date,'MMDDYYYY')||'.htm')
);
ALTER TABLE public.economic_employment_releases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.economic_employment_releases FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON public.economic_employment_releases TO anon,authenticated,service_role;
GRANT INSERT ON public.economic_employment_releases TO service_role;
DROP POLICY IF EXISTS employment_release_read ON public.economic_employment_releases;
CREATE POLICY employment_release_read ON public.economic_employment_releases FOR SELECT TO anon,authenticated USING(true);
INSERT INTO public.scheduled_jobs(key,name,description,enabled,interval_minutes)
VALUES('economic_employment_release','Official employment results','Embargo-aware official BLS release collector; disabled until accepted',false,15)
ON CONFLICT(key) DO NOTHING;
DROP TRIGGER IF EXISTS calendar_version_changed ON public.economic_employment_releases;
CREATE TRIGGER calendar_version_changed AFTER INSERT ON public.economic_employment_releases FOR EACH STATEMENT EXECUTE FUNCTION public.bump_economic_calendar_version();
COMMIT;
