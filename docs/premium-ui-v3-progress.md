# Premium UI V3 — progress ledger

Functional acceptance baseline: 67/82 (unchanged).
UI V3 accepted: 2/40. Steps 01 and 02 accepted and integrated; Step 03 implementation candidate; not accepted.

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

## Second recovery — successor 47979621099
- Exact baseline checkout, build and screenshot inventory passed; 63 before and 63 after public captures returned HTTP 200, plus 14 authenticated captures. All 126 public screenshots reviewed in contact sheets; none of the public routes reported page overflow. 450 targeted opaque contrast checks found no violations.
- Candidate acceptance did not pass: 66 focus-indicator assertions, seven potential control-name findings (five news widths and two member calendar widths), and one 390px admin broker overflow. Explicit skip-link focus ring, date/checkbox accessible names and mobile admin scroll containment added; further acceptance required.
- Visual review found inconsistent image/filter hydration in some captures, existing sparse fixtures and ultrawide margins. Capture now waits for network idle and visible image decoding; no fabricated data introduced. Individual page layout redesign is outside Step 01.
- Hosted preview not yet verified for the corrected revision. No integration or production deployment authorized. UI remains 0/40.

## Third recovery — desktop integration regressions
- Run 47980357381 passed email, mobile, functional, visual-before and visual-after; desktop was still running when inspected. GA4 run 47980357397 failed the obsolete public directory selector after its earlier browser gates passed.
- Member nav resolves one active destination by path/query specificity, with a nonempty path-aware Suspense fallback; mobile drawer includes the existing broker-directory destination. Desktop acceptance requires exactly one correct aria-current link.
- Public cards and member rows expose the same semantic broker identity. Existing 24 + 1 pagination, filtering, ordering, checked/unverified status, selected comparison and sample exclusion checks are retained, and the public live selection count is checked.
- Alert fixtures insert pending collected articles, publish using the authorized authenticated review RPC, verify exact attestations and assert direct worker publication is denied. No production policy or trigger changed.
- Step 01 remains unaccepted until corrected exact-head CI, image review, isolated preview and integrated regression are verified. Step 02 not started.

## Visual evidence and mobile table refinement
- Run 47980357381: verified artifact manifests for exact pre-V3 baseline and revision 8c6198fa. 63 before + 63 after + 14 authenticated PNGs, all HTTP 200, zero automated visual failures, 461 after-state targeted contrast checks. All 140 screenshots inspected via contact sheets.
- Mobile admin broker list no longer overflowed the page but its columns were compressed enough to wrap short labels letter by letter. The table now has a readable minimum width inside the existing keyboard-focusable scroll region, with no column removed. New browser assertions verify containment and minimum width.
- Desktop and integrated regression plus exact latest image inspection and hosted preview remain required. No acceptance promotion.

## Step 01 — accepted 2026-12-08
- Exact integrated revision: c2b6064cbd3e6910e4991fe1a44ab04dca74640f; PR #5 open/draft, 497 commits, staging synchronized.
- All six staging jobs passed in 47981657562 and 47981191077; GA4 47981191073 and broker 47981191070 passed. Integrated run 47988359369 (all four jobs, including desktop 147214240092) and broker 47988359387 passed.
- 63 before + 63 after + 14 authenticated screenshots inspected from exact-head artifacts 16132797063 and 16132917962; zero automated visual failures, readable contained mobile admin table. Targeted accessibility, legal and Dott Plus checks passed; not a claim of complete WCAG conformance.
- Protected Vercel preview dpl_J528R8hL6aCdroAJv7r5YyhUA26e READY at https://fx-broker-updates-nextjs-test-qw6a2qmqw.vercel.app, exact source SHA above; preview-only database endpoint matched approved development project and differs from production. Eight checked development tables have RLS. Authenticated Vercel preview HTTP reads returned 200 for /, /brokers, /market-quotes, /news, /economic-calendar, /trading-calculators, /ib-programs and /login; temporary account-authorized access used, no share token recorded or protection disabled.
- Official UI acceptance: 1/40; functional 67/82 unchanged. No production merge or activation.

## Step 02 — header and navigation candidate
- Centralized eight canonical destinations; deterministic longest-path active groups and CMS secondary links deduplicated by exact destination; disabled optional features and Dott Plus excluded from global navigation.
- One compact 60px global header, dedicated scoped styles, responsive consolidated overflow menu, stable search/account slots, existing logo, notification, sign-in and sign-out functionality. Existing public research sidebar and mobile quick navigation share the registry; existing mobile drawer hook preserved.
- Updated legacy CMS-navigation tests to assert the new visible primary/secondary destinations and keyboard behavior instead of the superseded duplicate menu. No reduction of inventory, security or other functional acceptance.
- Official UI remains 1/40 until exact-head nine-width visual/functional acceptance, protected preview, integration and integrated regression pass.

- Dedicated Step 02 workflow checks exact accepted Step 01 baseline against candidate at nine widths (90 guest/member screenshots per revision), actual primary navigation clicks, menu active states, desktop and mobile popup interactions, keyboard focus, scroll lock, account/notifications and all discovered internal secondary destinations. Existing full V3 regression workflow still runs independently. Acceptance pending.

## Step 02 acceptance recovery
- Candidate e0e570b: dedicated before 90/90, after 90/90 captures, 112 recorded interactions; run 47990958290 after failed six assertions (wide viewport focus and three same-document fragments). All 180 captures and nine menu/failure images reviewed. Regression visual-after 77 captures, zero failures. GA4 47990730208 passed on implementation SHA 1d512bf.
- Protected candidate dpl_AX7FfutgSetAunv9c21ujoYh5Gcn READY at exact e0e570b. Development project matched and healthy, distinct production database and guard verified. Twelve authenticated-to-host read-only HTTP route checks returned 200. Temporary account-authorized preview access, protection stays enabled.
- Corrected inherited focus outline rules and desktop mobile-only hamburger visibility. Clarified compact Browse control. Browser tests now verify real keyboard focus modality, exact fragment presence and scrolling after verified HTTP response (rather than requiring a new HTTP response for a same-document hash), required secondary inventory, no desktop hamburger and additional dropdown/drawer screenshots. No security or functional gates removed. New revision requires acceptance and preview verification; 1/40 retained.

## Step 02 keyboard focus recovery — run 47992342435
- Exact d551ae0 after manifest: 90/90 captures and 115 successful interaction records, including all three workspace hash anchors (200 and visible anchor); all required secondary destinations discovered. Desktop hamburger absence and compact Browse verified. Five desktop keyboard controls still reported :focus-visible with zero computed outline width; no other dedicated navigation failures.
- Explicit gold outline longhands with scoped priority, inset contrast ring and exclusion of outline properties from transitions. Acceptance waits for the actual exact outline width/color/style and captures every focus state. No focus assertion removed. New candidate must pass before integration; UI remains 1/40 and Step 03 gated.

## Step 02 — accepted 2026-12-08
- Exact accepted application revision aba0e4b16d8df71118fadc46984234cb9b4ad099. Dedicated nine-width run 47993747672: 2/2 PASS; full candidate regression 47993747712: 6/6 PASS; integrated run 47996960699: 4/4 PASS, including final desktop job 147242568919. Previous GA4/component regression 47990730208 passed.
- Exact-head artifacts 16137418608 (before) and 16138059689 (after) inspected: 90 before, 90 after, 23 keyboard-focus and 31 menu interaction captures, 115 successful navigation records and zero failures. Three workspace fragment anchors, secondary route inventory, desktop hamburger removal, compact Browse, focus and account controls accepted.
- Protected Vercel preview dpl_AgMTeZ3Gc7C9QxLn5Nvay3dgAbyb READY at https://fx-broker-updates-nextjs-test-7qerm7mjm.vercel.app, exact SHA above; 12 hosted read-only route requests returned 200 with real application HTML. Protection enabled; approved development database healthy and distinct from production; isolation guard verified. Account-authorized temporary access used without publishing token.
- Four staging commits integrated into PR #5 (502 commits, staging 0 ahead/behind) via non-force fast-forward. Integrated regression passed. Official UI 2/40; functional 67/82 unchanged. Production untouched. Step 03 authorized after closure.

## Step 03 — shared sidebar implementation candidate
- Shared 210px expanded / 60px collapsed desktop sidebar frame and grouped navigation, per-area browser-local preferences with storage-disabled fallback, accessible icon names and keyboard/hover tooltips, compact rows and consistent icon/active styling.
- Public sidebar retains centralized Step 02 route registry and full-width reference pages, removes redundant decorative workspace promotion; member and admin menus preserve server-filtered route inventories and existing feature/permission checks. Admin gets existing shared mobile drawer focus/scroll behavior. No authentication, database or API changes.
- Focused branch premium-v3-step03-focused starts from accepted ledger 4ba10a0; targeted browser acceptance before staging/full regression. UI remains 2/40 until actual acceptance, preview, integration and integrated regression.

- Focused Step 03 acceptance: exact accepted baseline before and candidate after; 54 before and 84 after screenshots across nine widths and three roles, 27 interaction suites, measured 210/60px widths and content gains, persistence, tooltip/focus, group toggling, route inventory, mobile drawer and unauthorized admin exclusion. Full regression follows focused acceptance; no checkpoint advance yet.

## Step 03 focused recovery — 47999042180
- Baseline job 147249380473 PASS; candidate 147249380836 failed: 80/84 captures, 12/27 interactions. All 12 mobile suites passed; five public comparison visibility failures, eight member/admin nested-locator failures, and two ultrawide member content-gain failures.
- Actual root causes: /compare-brokers had no full-width marker; layout exclusion previously relied on data-premium-page. Explicit data-full-width marker and scoped layout rule now suppress contextual sidebar without changing approved header or comparison theme. Existing desktop contrast assertion moved to /broker-regulation and comparison hidden assertion retained.
- Corrected Playwright has locator to relative candidate scope; require exactly one group, visible active link, keyboard collapse hiding the link, keyboard reopening restoring link and retained focus. All assertions preserved or strengthened.
- Removed 1800px cap only for shared member/admin financial workspace main; test measures actual available grid column and >=145px gain at every desktop width. Article-body prose capped at 78ch, without restricting financial dashboards or tables.
- Focused recovery must pass before staging/full regression. Protected live preview authorized; production remains prohibited. Official UI 2/40, functional 67/82 unchanged.
