# Financial data provenance and acceptance evidence — 2026-12-02

Read-only production database inspection; no refresh triggered or records changed. Supabase project reports 735 ECB FX rows (latest observation 2026-12-01), 371 CFTC rows (2026-11-24), and 3577 macro rows (BIS 3028, ECB 406, World Bank 143). The latest three FX dates and COT report dates each have seven distinct stored currencies. Provider health recorded success at 2026-12-01 17:00 UTC for all five feeds, no reported error. Existing macro and market refresh schedules are active every 15 minutes. This is scheduler configuration and recorded success, not proof of every fetch or license compliance.

## Sources and use boundaries

- ECB official daily reference rates: https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html . Official search-indexed 1 December 2026 publication matches stored USD 1.0907 and GBP 0.83543 per EUR. These are reference observations, not executable bid/ask prices. Copyright and disclaimer: https://www.ecb.europa.eu/services/using-our-site/disclaimer/html/index.en.html . Direct retrieval was unavailable in this inspection; no comprehensive permission or seven-value verification claimed.
- CFTC public data: https://www.cftc.gov/data and https://publicreporting.cftc.gov/stories/s/Public-Reporting-FAQ/inwp-fmhz/ . Official pages provide public download and API access. Search-indexed futures-only report dated 24 November 2026 matches latest stored report date; direct full report fetch unavailable, numeric contract match still open. Confirm futures-only series and identifiers before accepting.
- BIS permitted use: https://www.bis.org/about/legal/permitted-use-statistics . Commercial use is conditional; do not charge additionally for access to BIS data, verify applicable attribution and current terms. No paywall or new subscription added.
- World Bank dataset terms: https://www.worldbank.org/ext/en/legal/terms-conditions/datasets . Generally CC BY 4.0 with additional attribution and dataset exceptions. Existing annual indicators labeled as World Development Indicators; confirm upstream data source and exact attribution before final acceptance.
- TradingView display widgets: https://www.tradingview.com/widget/ and https://www.tradingview.com/policies/ . Default branding retained, explicit user load, display only, not extraction, database input, automated alerts, or universal live quotes. Data may be delayed or unavailable. No new paid entitlement or direct exchange data agreement. Actual third-party render and symbol coverage acceptance still outstanding.

Production FX, COT, macro observations and source-health tables have RLS enabled with public SELECT policies; macro_latest is a security-invoker view. No database changes in this batch. Existing worker SQL and schema reproducibility, provider terms, data accuracy, freshness monitoring and live/official-source acceptance must be completed before full Phase 3 signoff.


## Additional acceptance — 2026-12-02

Official ECB December 1 indexed reference table cross-check: AUD 1.6403, CAD 1.5550, CHF 0.9193, GBP 0.83543, JPY 174.37, NZD 2.0037, USD 1.0907, all seven match stored values. ECB ESCB statistical reuse policy: https://www.ecb.europa.eu/stats/ecb_statistics/governance_and_quality_framework/html/escb_public_commitment_on_european_statistics.en.html ; see also site copyright/disclaimer and source attribution. Read-only query returned 21 complete positive-rate dates; independent eight-currency basket calculations for 1/5/20 intervals finite (comparison dates Nov 30, Nov 24, Nov 3). Full exact 8b8dc7e CI and preview accepted; currency strength only marked complete under daily reference-based scope. No production data mutation.


### 2026-12-02 CFTC numerical cross-check

Production read-only query returned all seven 2026-11-24 futures-only rows. Official CFTC financial futures long-report indexed excerpts (https://www.cftc.gov/dea/futures/financial_lf.htm) matched EUR, AUD, CAD, CHF and JPY open interest and both long/short participant pairs, and GBP/NZD participant pairs. The directly retrieved report was stale and GBP/NZD open interest was not independently confirmed in the excerpts. Do not mark full numerical source acceptance or live refresh based on this partial comparison. No production records altered.


## December 2 successor acceptance candidate

Production read-only inspection reproduced exact columns, primary keys, value checks, public SELECT RLS and security-invoker latest macro view in isolated financial-observation-schema.sql. No new production migration. New independent browser/DB acceptance uses explicitly synthetic historical fixtures (not real prices), verifies actual COT table net and change arithmetic, latest macro projection, historical labels, public read-only authorization and session clock. Existing chart fixture now uses actual isolated schema and deletes only its own rows; no DROP or production writes. Source comparison update: current indexed CFTC November 24 futures-only report confirms GBP open interest 258,288; NZD open interest still not independently matched. Exact acceptance pending.
