# Environment Variables

Copy `.env.example` to `.env.local` for development. Set separately per environment in Vercel. Variables prefixed `NEXT_PUBLIC_` are visible in the browser — never put secrets there.

| Variable | Required | Scope | Description |
|---|---|---|---|
| `NEXT_PUBLIC_SITE_URL` | yes | public | Canonical URL, e.g. `https://www.fxbrokerupdates.com` (used for sitemaps, auth redirects, emails) |
| `NEXT_PUBLIC_APP_ENV` | yes | public | `development` or `production`. Development enables labelled sample content when Supabase is absent, disallows indexing and never sends email |
| `NEXT_PUBLIC_SUPABASE_URL` | yes* | public | Supabase project URL |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | yes* | public | Supabase anon key (RLS applies) |
| `SUPABASE_SERVICE_ROLE_KEY` | yes* | **server secret** | Bypasses RLS — used only in server code for analytics ingestion, jobs, AI logging, admin user operations |
| `CRON_SECRET` | prod | **server secret** | ≥16 random chars; `Authorization: Bearer` for `/api/cron/*`; also salts rate-limit hashes |
| `GEMINI_API_KEY` | optional | **server secret** | Google Gemini |
| `OPENAI_API_KEY` | optional | **server secret** | OpenAI |
| `ANTHROPIC_API_KEY` | optional | **server secret** | Anthropic |
| `OPENAI_COMPATIBLE_API_KEY` / `OPENAI_COMPATIBLE_BASE_URL` | optional | **server secret** | Any OpenAI-compatible endpoint (base URL ending in `/v1`) |
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` / `TURNSTILE_SECRET_KEY` | optional | public / secret | Cloudflare Turnstile bot protection on registration and contact |
| `EMAIL_PROVIDER` | optional | server | `resend` to enable newsletter sending |
| `RESEND_API_KEY` | optional | **server secret** | Resend API key |
| `EMAIL_FROM` | optional | server | Sender, e.g. `FX Broker Updates <news@fxbrokerupdates.com>` |
| `NEXT_PUBLIC_ONESIGNAL_APP_ID` / `ONESIGNAL_REST_API_KEY` | optional | public / secret | Web push (architecture prepared) |
| `NEXT_PUBLIC_GOOGLE_SITE_VERIFICATION` | optional | public | Search Console meta tag |

\* Without Supabase the public site runs in preview mode only.

Auth emails (verification, reset) are sent by **Supabase Auth** — configure SMTP in the Supabase dashboard, not here.

## Optional Google Analytics 4
The integration sends limited public page-category events using Google's Measurement Protocol, not an automatically loaded browser tag. It requires the public `NEXT_PUBLIC_GA_MEASUREMENT_ID`, server-only `GA4_API_SECRET`, and explicit `FX_GA4_PRODUCTION_READY=1` on the canonical production deployment. Create the Measurement Protocol API secret directly in GA4 Admin → Data Streams → web stream → Measurement Protocol API secrets. A separately authorized isolated preview may use `GA4_TEST_MEASUREMENT_ID` and `GA4_TEST_API_SECRET` with `FX_GA4_PREVIEW_READY=1`; the test measurement ID must differ from the configured production ID. Preview events use debug mode. Do not send real events from local tests. GA4 receives only fixed public route categories; query strings, titles, account identifiers, member/admin/auth pages and private data are excluded. First-party consent alone does not authorize Google; a separate choice on the privacy page is required. Google Measurement Protocol is intended to supplement automatic collection; this deliberately limited implementation does not claim full attribution, geography, enhanced measurement or a verified GA4 property. Validate actual DebugView and reports before acceptance. No live key or property has been configured here.
