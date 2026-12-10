-- Candidate migration. Apply only after production backup/restore and authorization.
-- Official release observations only; no third-party consensus redistribution.
BEGIN;
CREATE SCHEMA fx_calendar_history;
REVOKE ALL ON SCHEMA fx_calendar_history FROM PUBLIC, anon, authenticated;
CREATE TABLE fx_calendar_history.release_observation (
  observation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  provider text NOT NULL CHECK (provider IN ('BLS','BEA','ONS','Bank of Canada','Federal Reserve','ECB','Bank of England','Bank of Japan','Reserve Bank of Australia','Reserve Bank of New Zealand','Swiss National Bank','Eurostat','Statistics Canada','Statistics New Zealand','Australian Bureau of Statistics','National Bureau of Statistics of China')),
  currency text NOT NULL CHECK (currency IN ('USD','EUR','GBP','JPY','CAD','AUD','NZD','CHF','CNY')),
  series_key text NOT NULL CHECK (length(series_key) BETWEEN 1 AND 160),
  reference_period text NOT NULL CHECK (reference_period ~ '^[0-9]{4}(-(0[1-9]|1[0-2]|Q[1-4]|W[0-9]{2}|[0-9]{2}-[0-9]{2}))?$'),
  release_stage text NOT NULL CHECK (release_stage IN ('initial','advance','second','third','revised','decision','final')),
  released_at timestamptz NOT NULL,
  observed_at timestamptz NOT NULL DEFAULT now(),
  value_kind text NOT NULL CHECK (value_kind IN ('actual','previous','revised_previous')),
  metric text NOT NULL CHECK (length(metric) BETWEEN 1 AND 160),
  value_text text NOT NULL CHECK (length(value_text) BETWEEN 1 AND 100),
  source_url text NOT NULL CHECK (length(source_url)<=1000 AND source_url ~ '^https://[a-zA-Z0-9.-]+(/|$)' AND source_url !~ '[[:space:]]'),
  source_policy text NOT NULL CHECK (source_policy='official_storage_authorized'),
  CHECK (observed_at >= released_at),
  UNIQUE (provider,currency,series_key,reference_period,release_stage,released_at,value_kind,metric,value_text,source_url)
);
CREATE INDEX release_history_lookup ON fx_calendar_history.release_observation(currency,series_key,released_at DESC,observation_id DESC);
CREATE INDEX release_history_time ON fx_calendar_history.release_observation(released_at DESC);
ALTER TABLE fx_calendar_history.release_observation ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA fx_calendar_history FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA fx_calendar_history FROM PUBLIC, anon, authenticated;
-- No public access or runtime writer provisioned by this candidate.
-- Ingestion must use a dedicated least-privilege backend identity after review.
COMMIT;
