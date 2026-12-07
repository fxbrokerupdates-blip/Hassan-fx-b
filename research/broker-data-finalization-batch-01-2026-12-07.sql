-- Development/disposable database only. Production activation requires approval.
-- Publisher disclosures and historical snapshots, not full profile approval or register verification.
-- Verified on development: 11 additions across 10 brokers; all 100 profile arrays pass existing shape validation.
BEGIN;
DO $batch$
DECLARE incoming jsonb := '[
  {
    "slug": "activtrades",
    "fact": {
      "field": "Published opening-deposit jurisdiction exception",
      "value": "Help centre states USD 250 minimum in certain jurisdictions despite the general no-minimum activation policy.",
      "entity": "Not established",
      "source": "https://help.activtrades.com/hc/activtrades-help-center/en/categories/payments-deposits",
      "status": "source_disclosure",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Certain jurisdictions not identified",
      "restrictions": "Exact jurisdictions not disclosed in this article; earlier conflicting record retained."
    }
  },
  {
    "slug": "activtrades",
    "fact": {
      "field": "Published withdrawal processing",
      "value": "Request handled within one business day; bank receipt may take 3–5 business days.",
      "entity": "Not established",
      "source": "https://help.activtrades.com/hc/activtrades-help-center/articles/1760105894-withdrawals-how-long-does-it-take-to-process-my-withdrawal-request",
      "status": "source_disclosure",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Not established",
      "restrictions": "Publisher article updated 2026-06-08; bank processing and regional eligibility vary."
    }
  },
  {
    "slug": "acy",
    "fact": {
      "field": "Published Basic and ProZero opening amounts",
      "value": "Comparison advertises Basic $50 and ProZero $200 opening minimums.",
      "entity": "Not established",
      "source": "https://acy.com/en/platforms/compare-account-types/?Tradingcup=footer&futures=acy_futures_page",
      "status": "historical",
      "category": "overview",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Not established",
      "restrictions": "Indexed broker comparison; entity, currency and eligibility unresolved; not a global minimum."
    }
  },
  {
    "slug": "admirals",
    "fact": {
      "field": "Published spot energy and cash index commission method",
      "value": "Zero.MT4 and Zero.MT5 use flat commissions for spot energy and cash index CFDs rather than volume tiers.",
      "entity": "Not established",
      "source": "https://admiralmarkets.com/start-trading/account-types",
      "status": "historical",
      "category": "overview",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Not established",
      "restrictions": "Cached publisher table notes; rates and entity unresolved."
    }
  },
  {
    "slug": "amana",
    "fact": {
      "field": "Published local deposit availability",
      "value": "Contact FAQ lists local deposits for residents of UAE, UK and Cyprus.",
      "entity": "Not established",
      "source": "https://amana.app/company/contact-us",
      "status": "historical",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "UAE; UK; Cyprus",
      "restrictions": "Cached publisher FAQ; account eligibility and entity require confirmation."
    }
  },
  {
    "slug": "anzo-capital",
    "fact": {
      "field": "Published MYR payment minimum",
      "value": "Broker help article advertises a USD 15 equivalent minimum for listed MYR bank transfer, QR and e-wallet methods.",
      "entity": "Not established",
      "source": "https://www.anzocapital.com/en/help-center/how-to-deposit-myr",
      "status": "historical",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Malaysia (MYR funding methods)",
      "restrictions": "Indexed publisher article; exact contracting entity unresolved; not a universal opening minimum."
    }
  },
  {
    "slug": "atfx",
    "fact": {
      "field": "Published UK FCA firm reference",
      "value": "Broker identifies AT Global Markets (UK) Ltd with FCA firm reference 760555.",
      "entity": "AT Global Markets (UK) Ltd",
      "source": "https://www.atfx.com/en/legal?setEntity=mu",
      "status": "source_disclosure",
      "category": "overview",
      "checkedOn": "2026-12-07",
      "jurisdiction": "United Kingdom",
      "restrictions": "Broker disclosure only; not independent regulator confirmation."
    }
  },
  {
    "slug": "avatrade",
    "fact": {
      "field": "Published EU compensation arrangement",
      "value": "Broker comparison identifies the Irish Investor Compensation Company scheme for its Europe column.",
      "entity": "Ava Trade EU Ltd",
      "source": "https://www.avatrade.com/about-avatrade/compare-regulation",
      "status": "historical",
      "category": "overview",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Ireland / Europe",
      "restrictions": "Cached publisher comparison; current scheme membership and eligibility require independent confirmation."
    }
  },
  {
    "slug": "axi",
    "fact": {
      "field": "Published retail negative balance protection",
      "value": "Australian and New Zealand retail clients are described as receiving negative balance protection.",
      "entity": "AxiCorp Financial Services Pty Ltd",
      "source": "https://www.axi.com/au/trading-accounts",
      "status": "historical",
      "category": "overview",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Australia; New Zealand",
      "restrictions": "Cached entity-specific publisher disclosure; not a professional or offshore guarantee."
    }
  },
  {
    "slug": "axiory",
    "fact": {
      "field": "Published bank-wire funding minimum",
      "value": "FAQ states USD 100 bank-wire deposit minimum versus the general USD 10 deposit minimum.",
      "entity": "Not established",
      "source": "https://www.axiory.com/who-we-are/faqs/funding-methods-fees/",
      "status": "historical",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Not established",
      "restrictions": "Cached funding FAQ; entity and method eligibility unresolved."
    }
  },
  {
    "slug": "blackbull",
    "fact": {
      "field": "Published funding-method minimum caveat",
      "value": "Help centre states funding methods may impose their own minimum despite no broker opening deposit requirement.",
      "entity": "Not established",
      "source": "https://blackbull.com/en/support/how-to-deposit-funds/",
      "status": "historical",
      "category": "payment",
      "checkedOn": "2026-12-07",
      "jurisdiction": "Not established",
      "restrictions": "Indexed broker help text; exact payment limits and legal entity unresolved."
    }
  }
]'::jsonb;
BEGIN
 IF (SELECT count(*) FROM public.brokers WHERE NOT is_sample AND slug IN (SELECT x->>'slug' FROM jsonb_array_elements(incoming) x)) <> 10 THEN RAISE EXCEPTION 'Expected 10 genuine broker identities'; END IF;
 WITH candidates AS (
 SELECT x->>'slug' slug,x->'fact' fact FROM jsonb_array_elements(incoming) x
 ), additions AS (
 SELECT b.id,jsonb_agg(i.fact ORDER BY i.fact->>'field') facts
 FROM public.brokers b JOIN candidates i ON i.slug=b.slug
 WHERE NOT b.is_sample AND jsonb_typeof(b.profile_facts)='array'
 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(b.profile_facts) f WHERE f->>'field'=i.fact->>'field')
 GROUP BY b.id
 )
 UPDATE public.brokers b SET profile_facts=b.profile_facts||a.facts FROM additions a WHERE b.id=a.id;
 IF EXISTS (
 SELECT 1 FROM jsonb_array_elements(incoming) x
 WHERE NOT EXISTS(SELECT 1 FROM public.brokers b CROSS JOIN LATERAL jsonb_array_elements(b.profile_facts) f WHERE NOT b.is_sample AND b.slug=x->>'slug' AND f=x->'fact')
 ) THEN RAISE EXCEPTION 'Batch evidence mismatch: preserve existing conflicting facts and review'; END IF;
END $batch$;
COMMIT;
