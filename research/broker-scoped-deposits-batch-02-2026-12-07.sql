-- Development/disposable only; preserve all existing evidence and approval dates.
BEGIN;
DO $batch$
DECLARE incoming jsonb := '[
  {
    "slug": "avatrade",
    "deposit": "100 base-currency units (EU; card); wire 500",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "100 units by card; 500 by wire",
      "entity": "Ava Trade EU Ltd",
      "jurisdiction": "Ireland / EU",
      "account": "Trading account",
      "source": "https://www.avatrade.com/about-avatrade/compare-regulation",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Account currency applies; EU e-payment availability excluded on broker funding FAQ. Margin separate."
    }
  },
  {
    "slug": "cmc-markets",
    "deposit": "No opening minimum (UK CFD, FX Active, spread betting)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "No opening deposit minimum",
      "entity": "CMC Markets UK plc",
      "jurisdiction": "United Kingdom",
      "account": "CFD / FX Active / spread betting",
      "source": "https://www.cmcmarkets.com/en-gb/support/faqs/compare-accounts",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Sufficient margin required to place a trade; not a payment-method minimum."
    }
  },
  {
    "slug": "pepperstone",
    "deposit": "No bank-transfer minimum (UK); other methods GBP 10",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "No minimum for bank transfer; GBP 10 for other methods",
      "entity": "Pepperstone Limited",
      "jurisdiction": "United Kingdom",
      "account": "Trading account",
      "source": "https://pepperstone.com/en-gb/trading/funding-methods",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "UK payment-specific requirements; margin separate; bank fees may apply."
    }
  },
  {
    "slug": "forex-com",
    "deposit": "USD 100 (US individual forex account)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "USD 100 initial deposit",
      "entity": "GAIN Capital Group LLC",
      "jurisdiction": "United States",
      "account": "Individual forex account",
      "source": "https://www.forex.com/en-us/help-and-support/opening-trading-account/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Official indexed US FAQ; full page unavailable on retrieval. Corporate accounts have separate requirements."
    }
  },
  {
    "slug": "fxopen",
    "deposit": "USD 300 (UK ECN; see account currency)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "USD 300 opening minimum",
      "entity": "FXOpen Ltd",
      "jurisdiction": "United Kingdom",
      "account": "ECN",
      "source": "https://fxopen.com/en-gb/funding/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "UK funding page; separate EU entity not covered. MyFXOpen lists current fees."
    }
  },
  {
    "slug": "capital-com",
    "deposit": "GBP/EUR/USD 20 (UK published fee schedule; method conditions apply)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "20 GBP, EUR or USD as published",
      "entity": "Capital Com (UK) Limited",
      "jurisdiction": "United Kingdom",
      "account": "Trading account",
      "source": "https://capital.com/en-gb/ways-to-trade/fees-and-charges",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Official indexed UK schedule; full page unavailable on retrieval; payment-method and entity conditions vary."
    }
  },
  {
    "slug": "ig",
    "deposit": "No bank-transfer minimum (UK CFD account); other methods differ",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "No bank-transfer deposit minimum",
      "entity": "IG Markets Ltd",
      "jurisdiction": "United Kingdom",
      "account": "CFD",
      "source": "https://www.ig.com/uk/help-and-support/articles/685866-what-s-the-minimum-and-maximum-amount-i-can-deposit",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Official indexed UK help article; full page unavailable on retrieval; card and other product minima not inferred."
    }
  },
  {
    "slug": "xtb",
    "deposit": "No opening minimum (UK CFD account)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "No minimum deposit requirement",
      "entity": "XTB Limited",
      "jurisdiction": "United Kingdom",
      "account": "CFD",
      "source": "https://www.xtb.com/en/lp/cfd-trading",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Sufficient funds for required margin; payment-provider restrictions separate."
    }
  },
  {
    "slug": "thinkmarkets",
    "deposit": "No minimum (UK spread betting only); CFD minima under review",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "No minimum deposit to begin spread betting",
      "entity": "TF Global Markets (UK) Limited",
      "jurisdiction": "United Kingdom",
      "account": "Spread betting",
      "source": "https://www.thinkmarkets.com/uk/account-types/spread-betting/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "UK residents only; indexed FAQ answer; other CFD account minima remain conflicting."
    }
  },
  {
    "slug": "errante",
    "deposit": "USD/EUR 50 (Seychelles Standard account)",
    "fact": {
      "category": "account",
      "field": "Published deposit requirement (scoped 2026-12-07)",
      "value": "USD 50 or EUR 50",
      "entity": "Errante Securities (Seychelles) Ltd",
      "jurisdiction": "Seychelles",
      "account": "Standard",
      "source": "https://errante.com/faq/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Other tiers and funding methods may have separate minimums; not EU entity."
    }
  }
]'::jsonb; rec record;
BEGIN
 FOR rec IN SELECT x->>'slug' slug,x->>'deposit' deposit,x->'fact' fact FROM jsonb_array_elements(incoming) x LOOP
  IF (SELECT count(*) FROM public.brokers WHERE slug=rec.slug AND NOT is_sample AND last_verified_at IS NULL AND (min_deposit IS NULL OR min_deposit=rec.deposit))<>1 THEN RAISE EXCEPTION 'Scoped deposit conflict: %',rec.slug;END IF;
  UPDATE public.brokers b SET min_deposit=rec.deposit,profile_facts=case when EXISTS(SELECT 1 FROM jsonb_array_elements(b.profile_facts) f WHERE f=rec.fact) then b.profile_facts else b.profile_facts||jsonb_build_array(rec.fact) end WHERE b.slug=rec.slug AND NOT b.is_sample;
 END LOOP;
END $batch$;
COMMIT;
