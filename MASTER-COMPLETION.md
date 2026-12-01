# FX Broker Updates — master completion tracker

Updated 2026-12-01. Completion requires implementation, actual acceptance evidence and deployment verification. Owner authorized Phase 2 development while Phase 1 owner-dependent gates remain pending (2026-12-01). No mobile redesign or production promotion.

| Phase | Scope | Required | Verified complete | State |
|---|---|---:|---:|---|
| 1 | Premium Desktop UI | 7 | 5 | In progress |
| 2 | Broker Directory & Safety | 7 | 0 | In progress |
| 3 | Live Financial Data | 8 | 0 | Not started in this program |
| 4 | News & AI Automation | 8 | 0 | Not started in this program |
| 5 | Trader Workspace | 7 | 0 | Not started in this program |
| 6 | IB Portal | 5 | 0 | Not started in this program |
| 7 | User Accounts & Member Dashboard | 6 | 0 | Not started in this program |
| 8 | Admin & Super Admin | 8 | 0 | Not started in this program |
| 9 | Notifications | 4 | 0 | Not started in this program |
| 10 | SEO & Website Growth | 6 | 0 | Not started in this program |
| 11 | Security & Performance | 6 | 0 | Not started in this program |
| 12 | Premium Mobile UI | 5 | 0 | Not started in this program |
| 13 | Final Production Launch | 5 | 0 | Not started in this program |
| **Total** | | **82** | **5** | |

Verified counts reflect independently accepted checkpoints, not the amount of existing functionality. Prior functionality and prior test reports are retained.

## Phase 1 — PR #5

| ID | Requirement | Status | Evidence and remaining gate |
|---|---|---|---|
| 1.1 | Homepage and member dashboard against approved PNGs | Partial — owner visual acceptance | Exact 9335602 run 46658895148 passed horizontal CMS navigation, hero chips, full-width editorial landing and news-first ordering at all five widths. Compared actual 1440px screenshot against recovered landing PNG: same horizontal navigation, hero artwork, partner/creator strips, gold news bar and paired news panels; typography, spacing, empty states and additional market sections differ. Inner desktop/member terminal retained. Exact approved member reference unavailable. Owner visual acceptance required; no pixel parity claim. |
| 1.2 | Dott Plus, partners, prompt and script cards; admin controls | Partial — owner URLs only | Exact 1726357 run passed structured URL/title editing, per-card visibility, unique field IDs, raw CMS save/restore, public/member link rendering and safe external targets, center Dott Plus, image and creator customization. Real official Facebook, Dott Plus and LinkedIn URLs still unavailable; placeholder links intentionally disabled. Owner-approved destinations and actual click verification required. |
| 1.3 | Every desktop page | Complete (be6443d) | Run 46643334238: 580 route-width visits, zero failed layout/runtime checks. All 87 page templates represented in 116-route inventory; all 40 admin sidebar links. Reviewed all 13 contact sheets of actual 1440px captures (116 routes) across public, auth, member and admin: consistent desktop shell, forms, cards and tables; empty fixture states visible. Component and functional suite passed. This accepts desktop layout and exercised workflows, not production data/integrations or exact homepage/member reference parity (1.1). |
| 1.4 | Navigation, search, profile and footer | Complete (416a2a4) | Run 46637088485 both jobs passed: five-width route/search/active More and member menu checks, focused guest sidebar keyboard/skip link, actual privacy footer link, public account Enter/Escape focus restoration, notification/saved-content links and member global search navigation. Independent notification/profile functional checks passed. No fake external footer links. Real partner destinations remain separately tracked in 1.2. |
| 1.5 | Component quality and states | Complete (be6443d) | Run 46643334238 full component acceptance passed: populated/empty charts, periods, filters, calculator valid/invalid/recovery and exact lots, news apply/clear/empty, admin table selection and no-selection feedback, cancelled status confirmation, CMS invalid JSON validation and save/restore, theme rendering; independent 35/35 workflow checks. No runtime errors. No claim of untested third-party integrations or all destructive admin operations. |
| 1.6 | Theme and accessibility | Complete (8fddc97) | Exact run 46646820068 attempt 2 passed full desktop suite, including representative public creator CTA and focus, public global search text/placeholder, active gold submenu icon/focus, authentication inputs, member search and profile dropdown, admin search and present status badges, reduced motion and theme CMS save/restore. Desktop-only scope; no claim of comprehensive WCAG certification. |
| 1.7 | Browser screenshots at five widths | Complete (2faafa0) | Exact revision 2faafa0 passed guest and authenticated Chromium sweeps across 1024, 1280, 1366, 1440 and 1920 px. Artifact 15482300149: 46 genuine PNGs, including 45 representative route-width captures and one populated chart fixture. Downloaded and visually reviewed the five-width contact sheet and full 1024/1440 homepage captures. No consent overlay in either reviewed home capture. Compared with recovered landing PNG: hero, gold CTAs, centered Dott Plus, light creator cards and gold news bar now aligned; sidebar/ticker and later panels differ. Exact reference-design parity remains open under 1.1, not certified by screenshot acceptance. Exact preview READY. Successor regression in progress. |

## Verification and rollback

- Starting branch head: 661154b8b8b4932be1bdf5d00b3f96717cb0c966; prior main: 282cf9e99aa4877b4b21372eb701f8b054214c34.
- Vercel project: fx-broker-updates-nextjs-test; prior main deployment dpl_BXTKyDKeTtkKW3bHeX9xDmTp7cnm reported READY and rollback candidate. Do not promote an unverified preview.
- No PR workflow runs/statuses returned for starting head. No new build/browser success is claimed. Run lint, typecheck, unit tests, build and desktop sweep on exact candidate; retain failure output and screenshots. Run authenticated/admin acceptance with isolated disposable accounts and data only. Never share storage state or screenshots containing private production account details.
- Recovered original landing PNG compared with actual captures; exact design parity and approved member dashboard reference remain open under 1.1. Five-width browser screenshot evidence accepted independently under 1.7.
- No data migrations, paid services, mobile redesign, main merge or production changes in this increment.

## Phase 1 acceptance follow-up

- Repository visibility confirmed public; standard GitHub-hosted Linux runner selected (free compute). No paid runner, new subscription or billing change. Screenshot upload is limited to representative pages with one-day retention; session state excluded.
- Local environment has Chromium/Playwright but cannot resolve github.com; connected browser unavailable without originating extension context. New branch-scoped isolated acceptance workflow runs lint, units, typecheck, build, public/auth/member/admin browser sweeps and existing functional E2E. This is a test implementation, not a passing result until the run completes.
- Prior preview for exact commit 33c79f158d61b0320d979124bc260f526a6fbde3: dpl_2Uvv8m3eAB7fqTnfrcpWs1dxz3Y3 READY; build/TypeScript passed; 32 public HTTP checks passed; no need to repeat HTTP-only checks. Production remains unchanged.
- Placeholder partner destinations are deliberately disabled in desktop cards until real owner-managed destinations are provided; the exact original member dashboard PNG remains unavailable. Neither dependency is fabricated.

## Phase 1 — 2026-12-01 acceptance evidence

- 86dc5facf9506cfeec1bf65aa30216313c3418be: guest/auth/admin coverage, desktop refinements and isolated workflow; initial run 46624627442 failed before jobs due to runner context usage.
- 2d78beee90a88070d18768a6e76798d1d90f4537: fixed runner environment. Run [46624779470](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46624779470): 39/39 units, typecheck and build passed; five lint errors; admin fixture failed; existing E2E passed first four checks then failed at Copy Prompt. No screenshots uploaded.
- 97fee5f63f0dda900e9e3afaf830cb5616159275: corrected lint, explicitly configured authenticated JWT role in isolated GoTrue stack, split guest/auth browser acceptance, added safe fixture diagnostics. Superseded before acceptance.
- a4298d22aa7ad9317f684e36f34f40f597a44d5f: fixed standalone auth error tracking and capture order. [Run 46625789958](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46625789958), job 142567175617: lint, units, typecheck, isolated DB/build, guest browser sweep and disposable session preparation PASSED. Authenticated desktop sweep FAILED; functional E2E still running at this observation; job logs not yet available. Guest sweep covers 190 route-width visits (32 public + 6 auth at five widths), runtime and document overflow checks, plus selected homepage/search/active-link checks; screenshot artifact not yet retrieved. Do not equate automated checks to full visual sign-off.
- Exact a4298d2 preview [READY](https://fx-broker-updates-nextjs-test-i2ybtbaci.vercel.app), dpl_9GqKcWDq3sdnuJBk2SH7UzTaXdH1; non-production target. Prior main production dpl_BXTKyDKeTtkKW3bHeX9xDmTp7cnm remains READY on 282cf9e with existing aliases. No promotion or main merge.
- Homepage original PNGs recovered from prior project library and inspected: FX Broker Updates Landing Page.png (1199 x 1312; SHA256 6add2608579716a12ea9f587cc1a62f2c2374d131a69376a952c50a077b2c160) and FX Broker Updates Landing Page(1).png (1199 x 1312; SHA256 44346f12a4f06d65bfe4aa9a35dd77f06ac7f8b12c8e9220ede556ca31d8379d). Exact approved member dashboard PNG not recovered. No mockup or sample market prices treated as actual data.
- Source route audit: 87 page templates, no unmatched internal hardcoded route patterns across default navigation/footer/public/sidebar/member/admin layout. This is not proof of click/interaction success. Footer still contains a default Dott Plus placeholder; partner destinations require owner-approved URLs.
- Acceptance remains 0/7 fully verified; seven partial. No mobile redesign, paid subscription, production DB mutation or Phase 2 work.

### Completed run 46625789958 — exact a4298d2

- 39/39 unit tests, lint, typecheck, isolated build, guest desktop sweep (0 failed checks) and both disposable sessions passed. Existing functional E2E **35/35 checks passed**, including prompt copy and admin authorization. Local authenticated JWT role confirmed via REST: member 1 role, admin 2 roles and 31 permissions. No live credentials used.
- Authenticated desktop sweep ran at all five widths and failed 66 horizontal-overflow assertions: 15 member news route-width cases and 51 admin table/editor/funnel cases. No other assertion category failed. Screenshots artifact [15475251983](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46625789958/artifacts/15475251983) uploaded, 44 genuine PNGs. Inspected homepage at 1024/1440, member and admin at 1440; fixture data correctly shows unavailable chart observations rather than fabricated prices. Consent overlay and early capture before visible hero art loaded reduced quality of first captures.
- Next candidate corrects mismatched desktop gutters, resource-table positioning/accessible edit header, form sizing, funnel bar scaling to maximum observed step, desktop footer placeholders, and screenshot readiness/overflow diagnostics. These corrections are implemented but not verified until successor CI completes. Retain prior a4298d2 preview and production unchanged.

### Successor b049f1a — rerun

- Source correction commit b049f1ad77a901fcd8267c9b3b92f45fdc9d7c59, [run 46627560323](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46627560323). At last observed status lint, unit tests and typecheck passed. Isolated DB/build, browser and E2E results still pending; no full checkpoint promoted.
- Auditing original run 46625789958 logs: all 21 member destinations visited at each width; admin destinations visited 48 at 1024, 1280, 1440, 1920, but only 9 at 1366. The Suspense navigation discovery was incomplete at 1366. A fixed expected 40-link admin navigation inventory (plus 8 extras) is still required; do not misrepresent this as exhaustive. Browser screenshot archive includes all five viewport widths and is retained in run artifact 15475251983 for its configured one-day retention. 
- External owner inputs: the exact approved member dashboard reference PNG (or explicit selection of the currently implemented terminal design), and official Facebook, Dott Plus and LinkedIn target URLs. Do not invent links. Internal unfinished work: rerun, full deterministic route and component acceptance, real CMS link verification, contrast/focus/keyboard review, exact candidate preview acceptance. No production promotion and no Phase 2.

### Completed run 46627560323 — exact b049f1a

- Lint, 39/39 units, typecheck, isolated build, guest and authenticated desktop sweeps PASSED with zero reported overflow/runtime assertion failures. All 21 member destinations passed at each of five widths. Admin at 1280px discovered 9 destinations instead of 48; other widths discovered 48. Prior 66 overflow failures resolved in exercised routes. E2E 34/35, one intermittent React #418 hydration mismatch. Screenshot artifact [15479520834](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46627560323/artifacts/15479520834) uploaded, 44 PNGs. Do not mark complete based on incomplete inventory.
- Successor replaces nondeterministic server/client live-visitor clock initialization with serialized server timestamp, retains live refresh, cancels deferred refresh on unmount; expands desktop route coverage with deterministic 40-link admin inventory + 8 extras + actual disposable user and broker record, and public detail/exception/auth MFA routes. E2E runtime errors now include route context. These corrections require actual CI before acceptance.

- Prepared focused desktop component/CMS acceptance: genuine admin save/restore of partner URLs, image, visibility, creator content and theme; keyboard focus/contrast and sidebar interaction; empty and populated chart controls using a disposable loopback-only read fixture. No production market feed, credentials or database schema added. Accessibility fixes are scoped to desktop or semantic labels only. Acceptance pending on successor run.

### Run 46631544746 — exact c3f8d60 browser coverage

- Lint, unit tests, typecheck, build, guest and authenticated browser sweeps passed. Both sweeps reported zero failed assertions. At each of 1024, 1280, 1366, 1440 and 1920: 38 public + 7 authentication + 21 member + 50 admin routes (580 route-width visits); all 40 expected admin sidebar links confirmed. Screenshot artifact [15480175912](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46631544746/artifacts/15480175912) contains 45 genuine PNGs. The former 66 overflow failures are resolved in exercised routes.
- Separate functional suite later failed at admin bootstrap after the earlier desktop fixture run, while 16 member checks passed. Its original SQL wrapper suppressed error output; the bootstrap returned no success text and admin requests were denied. Root cause of original reset not proved. Do not change or weaken production one-time bootstrap or permissions. The successor runs desktop and legacy functional E2E in independent fresh GitHub-hosted Linux jobs, each with its own disposable stack. Both must pass. No production account/data actions, no paid runner.
- Component/CMS/keyboard/theme/chart tests added to desktop job; still require actual result. Real partner destinations and exact approved member dashboard reference remain owner dependencies. Full visual signoff still pending.

### Run 46633109745 — exact 1d2b76e

- Independent functional job passed 35/35; desktop job lint/39 units/typecheck/build and all five-width guest/member/admin sweeps passed. CMS component test passed placeholder handling, keyboard skip focus/contrast and submenu navigation, then failed to find updated Facebook card following reported admin save. Artifact [15481141794](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46633109745/artifacts/15481141794). Root cause was not proven by that test (no database/anonymous read assertion).
- Successor changes homepage from ISR to fresh request rendering, requires returned updated homepage row before reporting success, validates raw JSON as edited rather than silently retaining previous value, and verifies database persistence plus anonymous read policy before rendering. These are candidate corrections; require actual component regression test. No schema/RLS changes or live data edits.

### Current acceptance coordination — 06e0c67

- Existing functional job 46633109745 passed 35/35; latest source run [46634561073](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46634561073) at last observation passed lint, unit tests and typecheck, with independent isolated builds in progress. No final CMS pass claimed. Do not cancel or duplicate active jobs.
- Re-reviewed five-width screenshots against original landing artwork. Current research-terminal design materially differs from original full-width landing artwork; consent overlay visible in 1024 homepage screenshot. Preserve functional content and real unavailable-data states; no fabricated market figures. Exact approved member PNG and official three partner URLs remain unavailable after prior-conversation/file search. Dott Plus remains an external promotional link, not a built-in courses/signals service. No Phase 2, mobile redesign or production promotion.

### Desktop reference refinement candidate

- Restored the desktop hero's previously unused CMS-configured primary/secondary actions; preserved the established terminal sidebar, ticker, market panels, partner order, mobile layout and all existing tools. Moved existing desktop news-bar CTA immediately below the creator row; restored the recovered landing artwork's two-line headline, gold badge, light banner/video cards and contrast. These are scoped reference-alignment refinements, not a claim of exact latest PNG parity. New five-width assertions cover hero actions, news bar and consent screenshot readiness. Unique accessible raw JSON validation IDs added. No data or external partner URL invented.

### Completed run 46634561073 — exact 06e0c67

- Lint, unit tests, typecheck, isolated build, all five-width guest and authenticated desktop sweeps and independent functional job passed. Both desktop sweeps reported zero failed checks. CMS regression passed actual social card persistence and anonymous read, public and member external links, Dott Plus center, image change, section visibility, creator customization, theme save/render/restore, keyboard skip contrast, submenu and empty chart state. Populated chart and period/filter assertions reached the GBP/USD locator, whose unescaped slash caused a Playwright selector parsing error. Successor selects the quote button by literal text. No assertion removed. Artifact [15481233401](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46634561073/artifacts/15481233401). Visual refinements and remaining component checks require successor acceptance; no full checkpoint promoted.

### Navigation acceptance candidate

- Public account trigger now has an accessible name and desktop Escape restores focus to the trigger; added real keyboard and link checks for authenticated public header, member notifications/saved content/search, visible footer legal links, risk disclosure and placeholder suppression. This focused candidate requires browser acceptance; no mobile visual redesign. Existing active acceptance must finish before integrating the candidate.

### Passed run 46635692149 — exact 2faafa0

- Both mandatory jobs SUCCESS. Lint, unit tests, typecheck, isolated build, five-width 580 route visits, 20 hero/news/consent assertions and authenticated browser acceptance passed; zero failed checks in both sweeps. Full component/CMS job passed including populated and empty chart, period and symbol filter, category and third-party loading controls, theme restoration and no runtime errors. Independent functional suite passed 35/35. [Screenshot artifact 15482300149](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46635692149/artifacts/15482300149). Exact preview dpl_DwaM5FiHQRwCh7sc58J1m4NCqEe7 READY, target null. No production promotion. Integrate the focused navigation candidate only after this successful result; remaining visual reference signoff and official partner links are not inferred from automated passes.

### Visual evidence review — 2faafa0

- Downloaded artifact 15482300149 and inspected all 45 representative five-width screenshots via contact sheet plus full-size 1024/1440 homepage captures. Archive contains 46 PNG files (including a populated chart fixture). Consent overlay corrected; hero buttons, partner order and creator cards visible. At 1024 creator cards stack intentionally. Current terminal sidebar/ticker and lower market panels do not match the recovered original horizontal-header news landing reference exactly. No fabricated market data or partner links. Mark 1.7 complete for actual five-width browser evidence only; keep 1.1 partial. Latest navigation candidate 416a2a4 is under independent regression in run 46637088485; functional job passed, desktop job in progress. No production change.

### Run 46637088485 — exact 416a2a4

- Both jobs SUCCESS. Five-width sweeps zero failed checks; functional 35/35; complete CMS/chart/component regression passed. Public account keyboard/focus, notifications, saved content, member search and footer disclosure/privacy link passed. Artifact [15482126884](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46637088485/artifacts/15482126884). Mark 1.4 complete independently. 1.7 remains accepted. New focused component tests cover calculator invalid/valid stop, news filter and empty state, table selection, and cancellation of status confirmation (no record mutation). Desktop warm/hot/archived badges receive higher-contrast opaque colors. No new dependencies, schema, mobile design or production changes. Require successor CI before accepting 1.5/1.6.

### Full-page visual review and interaction contrast candidate

- Source inventory independently enumerated 87 Next.js page templates (including dynamic routes); existing 116-route smoke inventory exercises them at five widths, with parameter variants and CMS detail fixtures. New contact-sheet step collects every one of the 116 actual 1440px route screenshots from the already-running isolated smoke sweep, generating 13 bounded JPEG review sheets without extra application browser visits or paid dependencies. It asserts the exact route capture count. No production sessions or private records.
- Corrected generic link-hover override that could make gold hero CTA text gold on gold. Added actual hover/focus style and reduced-motion assertion with worst gold gradient endpoint contrast check. Preserve desktop-only scope. Candidate must pass and visual sheets must be reviewed before final 1.3/1.6 acceptance; no new checkpoint prematurely closed.

### Completed run 46638872665 — exact ef64a95

- Lint, units, typecheck, isolated build, five-width browser sweeps and independent functional job passed. Both sweeps zero failed checks. New component test failed before exercising the calculator because the nested locator redundantly searched for the ancestor calculator board inside its own result card. Successor uses a relative text locator, verifies exactly one result and preserves the exact 0.02-lot assertion. Draft bulk button locator matches the actual title-case label. No application calculation defect established, no assertions removed. Integrate contrast and full 116-route review sheets candidate together with these corrections; require green successor acceptance. Counts remain 2/7 and 2/82. No production changes.

### Completed run 46643334238 — exact be6443d

- Both mandatory jobs SUCCESS. Lint, 39 unit tests, typecheck, build, all five-width desktop sweeps (580 visits; zero failed checks), independent 35/35 functional suite, focused component/CMS suite and complete 116-route review sheet generation passed. [Artifact 15487545895](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46643334238/artifacts/15487545895) downloaded; 59 files (46 PNGs, 13 JPEG contact sheets). Visually reviewed all 13 sheets at 1440px; consistent desktop shell and expected fixture empty/unavailable states. Accept 1.3 and 1.5 for desktop UI and tested workflow scope, not later phase functionality. Four of seven checkpoints verified. Exact preview requested: dpl_6vkKXhq1coPBWa3HzekpUY4n3PHL, target null, INITIALIZING at creation. Remaining 1.1 exact reference parity (member reference unavailable), 1.2 owner partner URLs, 1.6 broader contrast/accessibility. No main merge, mobile redesign or production change.

### Remaining theme/accessibility candidate

- Verified exact be6443d preview dpl_6vkKXhq1coPBWa3HzekpUY4n3PHL READY, non-production. Added desktop-only contrast refinements for selected gold sidebar submenu controls and keyboard focus, light creator cards, search/auth placeholders, warm/hot news badges. Added representative real browser contrast assertions across public homepage/active sidebar, auth form, member search/account dropdown and admin search/present status badges. Opaque text pairs checked from computed styles; known gold gradient endpoint checked explicitly. Preserve current CMS, existing tests and mobile layout. No WCAG certification claimed; require exact successor results before completing 1.6. Partner URLs and exact approved member reference remain owner dependencies.

### Homepage reference alignment candidate

- Restored separate CMS-managed broker/trading news panels directly below the gold news bar; previously desktop ignored configured titles and combined both types into a four-item feed. Preserve all market, calendar and tools sections and news category links. Honor configured per-panel item cap, exclude sample news from desktop as before, show honest empty states. At narrower desktop widths panels stack; existing mobile landing unchanged. Admin guidance explains where official partner links belong, no URLs fabricated. Added isolated title/item-cap/link/visibility and restore regression. Candidate awaits current accessibility run before integration; exact approved design parity still not established.

### Run 46646820068 — exact 8fddc97, retry accepted

- Original desktop attempt failed on upstream invalid PostgREST archive before app startup. Retried only failed desktop job; attempt 2 desktop job 142642133150 SUCCESS, functional job 142642137973 retained SUCCESS (35/35). Zero failed checks in both five-width sweeps; full component and CMS checks, representative contrast and focus checks listed above, and all 116 route review sheets passed. [Artifact 15488262449](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46646820068/artifacts/15488262449). Accept 1.6 scoped to the verified desktop theme/accessibility requirements, not full WCAG certification. Latest previously deployed preview is be6443d READY; new paired-news candidate requires fresh CI and preview acceptance. Counts 5/7, 5/82. Remaining 1.1 exact PNG parity, 1.2 real official partner destinations; no invented URLs, no mobile redesign or production change.

### Structured partner editor acceptance candidate

- Each recursive JSON form field now uses a unique React-generated ID rather than repeating the same root path across separate CMS forms. Array items have named groups; section visibility stays controlled after a form action. Added isolated browser test of actual structured partner URL/title editing and LinkedIn visibility toggle, persisted data and public/member output, then existing raw-CMS tests and restoration. No official destination fabricated or live data changed. This is an unverified candidate; retain 5/7 until exact successor results. Await paired-news CI before integration.

### Run 46648780578 — exact 04f16f8

- Functional and guest desktop suites passed; desktop acceptance failed in isolated session setup at a diagnostic HTTP response that was not JSON, after a successful profile read. Its original HTTP status was obscured by JSONDecodeError; underlying service error is not established. The missing session files caused cascading failures in authenticated sweep, component suite and review-sheet count. Fix diagnostic error parsing without exposing response bodies, retry only loopback read diagnostics for 502/503/504, and fail closed on non-200. Downstream steps require actual session/sweep success; do not skip mandatory checks when prerequisites succeed. Combine with structured CMS editor candidate in one branch push. No database or production authentication changes. Counts remain 5/7, 5/82; fresh mandatory CI required.

### Run 46649639745 — exact 1726357

- Both mandatory jobs SUCCESS, desktop 142650046410 and functional 142650046927 (35/35). Lint/typecheck/unit/build, five-width sweeps zero failures, genuine auth fixtures, all component/CMS tests and 116 route contact-sheet generation passed. New structured partner editor and paired CMS news panels explicitly passed. [Artifact 15488539675](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46649639745/artifacts/15488539675) downloaded. Preview dpl_HzzDVdppAVsWsvcBDVKVN7bDAowW created for exact SHA, target null, INITIALIZING at creation. Remaining owner gates consolidated in tracker 1.1 and 1.2; no redundant implementation or invented URLs. Counts unchanged 5/7, 5/82. No production promotion.

### Landing reference refinement candidate

- Compared the exact 1726357 home/member browser captures against the recovered reference PNGs. Chose the original horizontal CMS navigation and full-width news-first homepage from the two consistent navy/gold landing references; keep the premium terminal/sidebar on inner public and member pages. Restore configured hero chips and category cards before market sections, retain all market tools and reference ticker lower on landing, preserve mobile CSS. Added desktop width checks and keyboard menu acceptance, Escape focus restoration. This is a deliberate scoped visual alignment, not a claim of pixel parity or new member-dashboard approval. Exact preview for 1726357 READY (non-production). Candidate requires CI and visual acceptance. No official partner URLs provided; 5/7 verified. No production change.

### Completed run 46658895148 — exact 9335602

- Both mandatory jobs SUCCESS: desktop 142682728987, functional 142682728509 (35/35). Five-width 580 route visits, zero failed checks; all new full-width landing, horizontal CMS navigation, hero chip and news-before-ticker assertions passed. Component/CMS and review sheet generation passed. [Artifact 15493328649](https://github.com/fxbrokerupdates-blip/Hassan-fx-b/actions/runs/46658895148/artifacts/15493328649) downloaded. Compared genuine 1440px landing viewport with recovered reference; substantial alignment, remaining visual differences documented under 1.1. Preview dpl_8XhtY8okuG1DPC9BMD5i4KTd2G4E exact SHA, target null, READY at inspection. No production change. Remaining owner gates: visual acceptance of landing/member dashboard, three official partner URLs; no redundant UI implementation or invented links. 5/7, 5/82. Read-only Phase 2 inventory identified directory, comparison, licensing, warnings, promotions, reviews/follows and evidence data paths; no Phase 2 changes made before gate.

### Phase 2 read-only readiness audit (before Phase 1 gate)

Existing implementation reviewed at 9023e97; do not rebuild working modules. Proposed work mapping for the existing seven broker checkpoints, subject to original acceptance criteria:

1. Directory: `components/brokers/directory.tsx` and `lib/data/brokers.ts` support filters, sorts, comparison and member directory. Resolve inconsistent inclusion of fictional sample profiles versus production statistics, distinguish query errors from genuinely empty results, enforce bounded pagination beyond current 500 limit, and test public/member filtering.
2. Profiles: entity records, broker sources, reviews, promotions, disclosures and pricing already render. Audit verified status/date/source consistency (profile currently says Verified even without a recorded date), safe evidence/official URL rendering, unavailable/error distinctions and entity-specific source acceptance.
3. Comparison: up to three selections and entity-specific EUR/USD costs implemented. Align sample exclusion across both comparison entrypoints, validate selection/filter preservation, source availability and missing-data calculations; static pricing coverage currently two brands/four account rows.
4. License verification: current lookup is recorded status + non-null date, not verified source or live authorization. Establish evidence validity, exact entity scope, provenance and freshness rules; never equate a brand with a licensed entity.
5. Safety warnings: four regulator links and checklist, external-only; automated alert ingestion explicitly disabled. Verify official sources and implement only supported, accurately attributed warning collection with review controls.
6. Promotions: existing dated/verified/HTTPS evidence eligibility helper; preserve it. Verify real offers/terms and consistent expiry, source, jurisdiction and no-match behavior, including profile revalidation.
7. Member/admin workflows: review submission requires active verified user, feature flag, non-sample active broker and pending moderation. Follow API presently upserts supplied broker ID without explicit active/non-sample lookup, DELETE ignores DB failure. Test actual permissions, deduplication, moderation/follow lifecycle, and evidence management. Do not weaken RLS.

This is source audit only, not seven completed checks, and not a live broker endorsement or external source verification. Phase 1 remains 5/7, latest verified preview 9335602 READY. No Phase 2 source changes or production changes made. Owner visual approval and official partner destinations remain pending; explicit permission required to defer those gates and proceed with Phase 2 independently.

### Phase 2 — authorized first implementation candidate

- Owner authorized independent Phase 2 work with 1.1/1.2 pending. Shared recorded-license evidence predicate now requires explicit checked status, regulator, licence number, jurisdiction, valid non-future timestamp and non-placeholder HTTPS evidence. This validates record completeness, not whether the source is genuinely official or current; external evidence verification remains open. Directory, homepage/member license counts, profile and checker use consistent recorded-check criteria. Profile no longer presents incomplete checked status as verified; unsafe verification links suppressed. Production directory excludes samples, comparison selection rejects sample IDs, inventory batches up to 5,000 with explicit unavailable/capped states. Existing direct sample fixture profiles remain for prior regression compatibility; full production exclusion and DB policies remain to be audited. Four focused unit cases added; full CI pending. No live data, billing or production changes. Phase 2 remains 0/7 until acceptance.

### First Phase 2 regression and populated directory candidate

- Exact b73498f run 46667142882: desktop 142712089978 and functional 142712090465 SUCCESS, 43/43 unit tests (4 license evidence cases), 35/35 functional, both five-width sweeps zero failures. Not full populated broker acceptance yet.
- Added 24-row directory pagination preserving submitted comparison selection and filters; shared bounded inventory for standalone comparison and regulation checker, reject invalid/sample selections before applying three-broker cap. Added isolated actual browser acceptance with 25 synthetic fixture profiles, one complete and one incomplete license record, public/member pagination/filter/selection, standalone valid comparison cap and license checker. Fixtures cleaned in finally; never insert these into production. Fresh CI required before closure. Phase 2 0/7; total 5/82. No production change.

### Phase 2 member broker lifecycle candidate

- Follow API distinguishes unavailable/invalid brokers, active accounts and DB failures; UI surfaces errors and clears busy state after network failure. Sample direct profiles do not offer Follow. Review API maps unique conflicts to 409. Profile is dynamic so review approvals and dated offers need not wait for old 300-second cache. Added migration for unique open user review and DB-boundary review/follow eligibility (no deletion of existing duplicate reviews; preflight required before any live migration); existing own read/delete maintained for retired brokers. Functional suite now follows explicitly isolated non-sample fixture. Added API lifecycle/feature flag/duplicate and actual admin moderation browser assertions. This is an unverified candidate, no live migration. Existing directory CI must finish before branch integration. Counts remain 5/82.

### Run 46668982352 — exact 466ff16

- Functional 142718663870 SUCCESS. Desktop 142718664832 passed lint/unit/typecheck/build, guest and authenticated sweeps, CMS and chart acceptance; populated directory reached valid selection and comparison, then the visible privacy-choice banner intercepted Next pagination click (not a failed server pagination assertion). Full desktop component job FAILED. Use the actual Essential only privacy button and assert the banner disappears in each independent browser context, without force-clicks or removing consent safeguards. Integrate pending 4f890a8 broker eligibility/migration candidate in one normal push. No new checkpoint closure, no production migration or promotion. Fresh CI required.

### Run 46670773575 — exact 5efbbb6

- Functional job 142725057261 SUCCESS, 35/35, including real follow persistence using the isolated non-sample fixture. Desktop job 142725057668 passed lint/43 unit tests/typecheck but failed before test stack start: pinned PostgREST release response was not XZ format. No new desktop or moderation acceptance claimed. Replace streaming extraction with bounded fail-on-HTTP download, archive listing/format validation and expected executable check in disposable temp directory. Keep both pinned versions; no validation bypass or production change. New CI required; 5/82 verified remains unchanged.

### Consolidated Phase 2 evidence, profiles, promotions and safety candidate

- Run 46671912994 recovered from HTTP 618 download using bounded retry; functional passed, desktop component failed because consent becomes visible after hydration. Use existing smoke-test wait-for-visible strategy and actual Essential only button. Do not suppress consent or force clicks.
- Unified non-placeholder HTTPS evidence rules across promotions, licenses, social/source and broker website links; display profile section query failures separately from empty states, add pricing evidence links, checked dates and regulatory source links in comparisons, published country/payment fields. Production sample profile direct URLs and broker listing excluded. Replace old smoke sample route with disposable explicit production-mode fixture, add 404 assertion. Promotion search uses shared inventory. Actual profile/promotion tests with expired, placeholder, unverified and current synthetic offers are isolated and cleaned via broker cascade. No live fixture data.
- Verified public source pages on 1 December 2026: FCA warning list and financial services register; CySEC warning page and Cypriot firm register; Malaysia SC investment checker and alert announcements, 30 November notice; ASIC scam alerts and professional register. Added official SC/ASIC links and dated SC notice, without alleging a specific broker is a scam. Automated ingestion and individual entity verification remain open. Existing DFSA link not reverified in this increment.
- All changes consolidated into one candidate. No checkpoint closure until exact acceptance; 5/82. No production changes, billing, migrations or promotion. Owner gates 1.1 and 1.2 still pending.

### Regulatory warning workflow candidate (not a live feed)

- Official FCA page https://www.fca.org.uk/consumers/warning-list-unauthorised-firms links https://www.fca.org.uk/news/warnings/rss.xml; endpoint identified, RSS body not fetched by web reader. FCA legal terms https://www.fca.org.uk/legal section 4.8 restrict automated collection absent consent. Added disabled/untrusted/non-auto-publishing source entry with collection_permitted=false. No network ingestion or permission claim. Existing manual source action and SQL claim now require recorded permission, and worker independently refuses unpermitted collection. Regulator items always queue for review, no automatic brand match, official warning path/host/date checks. Safety Center displays only recent published, non-sample, dated recognized regulator links with explicit attribution and no claim of live authorization; official link-only access preserved. Added 3 focused provenance/mandatory-review test cases. Official source permission and live feed acceptance remain outstanding. Migration is test candidate only, never applied to production. No new completion claimed.

### Run 46677650839 — c95ef63 partial accepted evidence

- Functional job 142749872393 SUCCESS. Desktop 142749872052 reached and PASSED populated public/member directory pagination/filter/selection, three-valid comparison cap, license evidence consistency, profile/promotion expiry and placeholder exclusion, follow CSRF/eligibility/idempotence/notification/unfollow. Review flag/sample/guest/duplicate/pending visibility assertions reached actual edit save, then failed waiting for new-record-only `saved=1` redirect. Existing edit action returns Saved. status in-place; use genuine status then DB/public assertions, not a redirect. No full combined pass yet.
- Added jurisdiction, descending order and no-match directory assertions plus permission-gated regulator source and reviewed public notice projection in same isolated fixture suite. Integrate 7174268 regulatory candidate without starting a parallel CI cancellation. Phase 2 remains open pending exact successor acceptance and external evidence/source permissions. No production migration, deployment or billing change.

### Entity-level license and admin evidence completion candidate

- Official CySEC register search returned four exact legal entities/licence numbers; recorded in `BROKER-ENTITY-EVIDENCE.md` with direct regulator URLs and limitations. No live register refresh or brand-wide authorization claim. Added nullable legal_entity field preserving existing records, require nonblank exact entity for checked classification, expose it in profile/checker/comparison/admin, validate admin verified record and offer date/source rules. Existing incomplete historic rows remain visible as incomplete, not silently rewritten. Extended focused unit and browser fixtures. Pending combined CI 46680867256 must complete before integrating; no live migration or checkpoint closure.

### Exact accepted broker candidate 156c34e — 46680867256

Both mandatory jobs SUCCESS: desktop 142761520533, functional 142761521461. 46/46 unit tests; 35/35 functional; guest/auth desktop sweeps zero failures. Component log confirms populated directory pagination, filters, comparison selection/cap and license evidence; profile/promotion expiry/placeholder exclusion; unpermitted regulator source disabled and reviewed notice projection; follow eligibility, CSRF, idempotence, notifications, unfollow; review feature flag, sample/guest/duplicate rejection, pending invisibility and real admin approval. Artifact 15504579680 (29,053,861 bytes). This is isolated acceptance, not live regulator retrieval, current broker offers, or a deployed exact candidate. Integrate pending entity-validation candidate 5b697b7 with a normal branch update. Counts remain conservative until successor and preview verified; source permission, live evidence and Phase 1 owner gates remain open. No production mutation.
