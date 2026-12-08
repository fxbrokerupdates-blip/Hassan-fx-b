# Master 17-reference premium UI — candidate ledger

Owner approved ZIP: FX_Broker_Updates_17_UI_Designs.zip. All 17 originals inspected; illustrative data is not evidence. Baseline: 503 integrated commits, UI V3 2/40, functional 67/82. Parent dc2ff7373fc72487f8e7840356d54ad0391199eb preserves unaccepted Step 03 recovery commits. Reconcile their acceptance before integration. Master scope: 0/17 accepted. No production, external API, secrets or database changes.

| Reference | Existing route / gap | Visual target | Status |
|---|---|---|---|
| 01_Homepage.png | / | News-first three-column board, market cards, comparison/calendar and watchlist | Candidate — not accepted |
| 02_Broker_Directory.png | /brokers | Left filters, central broker table, evidence rail | Mapped — not accepted |
| 03_Broker_Profile.png | /brokers/[slug] | Dynamic profile, tabs and regulation | Mapped — not accepted |
| 04_Broker_Comparison.png | /compare-brokers | Full-width comparison table | Mapped — not accepted |
| 05_Broker_Reviews.png | /brokers/[slug] review sections; standalone pending | Genuine reviews and moderation | Mapped — not accepted |
| 06_Regulatory_Verification.png | /broker-regulation | Legal entities and official sources | Mapped — not accepted |
| 07_Broker_Promotions.png | /broker-promotions | Genuine offers and eligibility | Mapped — not accepted |
| 08_Financial_News.png | /news | Featured article and compact news feed | Mapped — not accepted |
| 09_Markets_Overview.png | /market-quotes; /market-intelligence | Chart-first dashboard | Mapped — not accepted |
| 10_Economic_Calendar.png | /economic-calendar | Date, impact and currency filters | Mapped — not accepted |
| 11_Global_Financial_Data.png | /macroeconomic-data; /central-banks; /market-sentiment | Source-backed datasets | Mapped — not accepted |
| 12_Trading_Tools.png | /trading-calculators | Calculator grid | Mapped — not accepted |
| 13_Member_Dashboard.png | /dashboard | Private workspace | Mapped — not accepted |
| 14_Admin_Control_Panel.png | /admin | Permission-filtered operational controls | Mapped — not accepted |
| 15_News_Article.png | /news/[slug] | Article detail and related news | Mapped — not accepted |
| 16_Market_Instrument.png | /market-quotes asset query; dynamic route pending | Supported instruments | Mapped — not accepted |
| 17_Advanced_Live_Charts.png | /market-quotes#interactive-chart | Existing licensed provider; dedicated workspace pending | Mapped — not accepted |

First batch: brand tokens, desktop two-level header, genuine ECB reference ticker, deferred public IB navigation, homepage news-first board. Existing legacy sections retained below pending visual reconciliation. Remaining header destinations and footer refinement pending. Existing 60px header test and public route contracts must be reconciled with owner override, not removed. All ten responsive widths 360/390/430/768/1024/1280/1366/1440/1920/2560 required. Visual, functional, responsive, data and preview acceptance pending. Dott Plus homepage-only. IB implementation preserved; primary navigation and common home/footer links hidden; remaining CMS/content links audit pending. No mock prices, unsupported Pine, fake reviews or rankings.
