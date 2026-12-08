# Premium UI V3 — progress ledger

Functional acceptance baseline: 67/82 (unchanged).
UI V3 accepted: 0/40. Step 01 implementation candidate; not accepted until all gates pass. Step 02 not started.

Integration baseline: 68b61cb87efc53ba78290106c63dbc19bfe7879d
Pre-V3 staging baseline: 71f4127a6821a296e55e07bf3a496f6516468299
Existing staging broker comparison changes preserved. No production deployment, external API activation, security or database changes.

## Step 01 implementation
- Imported shared premium-v3.css after existing global CSS; preserves CMS legacy variables and approved individual page layouts.
- Palette, spacing, font sizes, control sizes, financial numerals, panel/button/table/focus and mobile touch rules.
- Existing broker directory CSS module uses shared tokens without changing its behavior.
- Contrast-safe variants for market indicators, preserving semantic green/red.
- Existing isolated desktop/functional/email/mobile test workflow cloned for staging, plus before/after Chromium capture at all nine requested viewport widths on seven public routes.
- Potential unnamed buttons and horizontal overflow are reported by the new browser gate. This is targeted accessibility testing, not a complete accessibility audit.

## Acceptance outstanding
- All staging workflow jobs must finish successfully; inspect real before/after screenshot artifacts and manual accessibility/component consistency.
- Verify Dott Plus remains homepage-only, legal notices and chart space, menu clipping, text wrapping, and all shared component variants, including authenticated views.
- Verify preview isolation and URL before publishing any preview link.
- Fix actual failures, then integrate accepted staging revisions into PR #5 without altering functional completion.
- Do not advance UI progress to 1/40 until every requirement is verified.

## Regression recovery — run 47979023965
- Before job 147183526841: shallow checkout could not restore baseline layout; screenshot artifact consequently absent.
- After job 147183529350: 63 files captured, but 27 visits used incorrect route aliases (/markets, /calendar, /tools) and returned HTTP errors. Not valid visual acceptance.
- Recovery verifies full history and baseline files, checks out the exact pre-V3 application before installing/building, retains the candidate test harness separately, and records the application SHA in evidence.
- Canonical routes: /market-quotes, /economic-calendar, /trading-calculators. Both before and after require successful HTTP and exact route.
- Successor adds loopback-only browser traffic, targeted opaque contrast, keyboard focus, visible names, legal navigation, promotional placement, calculator touch sizing and 14 authenticated supplemental captures. Existing desktop component tests cover interaction states and CMS.
- Automated metrics are not a replacement for human visual inspection or full accessibility review. UI remains 0/40.
