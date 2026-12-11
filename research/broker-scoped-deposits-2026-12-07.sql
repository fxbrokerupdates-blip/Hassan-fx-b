-- Development/disposable only; no production or full-profile approval.
BEGIN;
DO $scoped$
DECLARE incoming jsonb := '[
  {
    "slug": "oanda",
    "deposit": "No opening minimum (Singapore; Premium criteria differ)",
    "fact": {
      "category": "account",
      "field": "Minimum deposit",
      "value": "No minimum opening deposit or account balance",
      "entity": "OANDA Asia Pacific Pte. Ltd.",
      "jurisdiction": "Singapore",
      "account": "Standard",
      "source": "https://help.oanda.com/sg/en/faqs/minimum-deposit-requirement.htm",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Singapore division only; trading margin and payment-method limits are separate."
    }
  },
  {
    "slug": "oanda",
    "deposit": "No opening minimum (Singapore; Premium criteria differ)",
    "fact": {
      "category": "account",
      "field": "Premium eligibility",
      "value": "SGD 20,000 deposit or USD 30 million+ notional traded in three months",
      "entity": "OANDA Asia Pacific Pte. Ltd.",
      "jurisdiction": "Singapore",
      "account": "Premium",
      "source": "https://help.oanda.com/sg/en/faqs/account-types-and-leverage-sg.htm",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Premium status criteria, not the general opening minimum."
    }
  },
  {
    "slug": "phillip-nova",
    "deposit": "No opening minimum (Singapore Forex/CFD MT5)",
    "fact": {
      "category": "account",
      "field": "Minimum deposit",
      "value": "No minimum deposit required",
      "entity": "Phillip Nova Pte. Ltd.",
      "jurisdiction": "Singapore",
      "account": "Forex and CFD (MT5)",
      "source": "https://www.phillipnova.com.sg/trade-forex-cfds-with-your-trusted-singapore-broker/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Forex and CFD offering only; separate product/account funding and margin conditions may apply."
    }
  },
  {
    "slug": "saxo",
    "deposit": "No minimum funding (Singapore Classic individual)",
    "fact": {
      "category": "account",
      "field": "Minimum deposit",
      "value": "No minimum funding required",
      "entity": "Saxo Capital Markets Pte. Ltd.",
      "jurisdiction": "Singapore",
      "account": "Classic individual",
      "source": "https://www.home.saxo/en-sg/accounts/individual",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Singapore Classic individual account; higher tiers have separate qualification conditions."
    }
  },
  {
    "slug": "roboforex",
    "deposit": "USD/EUR 10 (Belize Prime/Pro/ProCent/ECN); R StocksTrader USD 100",
    "fact": {
      "category": "account",
      "field": "Published account opening minimum",
      "value": "USD 10 or EUR 10",
      "entity": "RoboForex Ltd",
      "jurisdiction": "Belize",
      "account": "Prime",
      "source": "https://roboforex.com/forex-trading/trading/trading-accounts/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Exact Belize account comparison; residence restrictions and payment-method minima may differ."
    }
  },
  {
    "slug": "roboforex",
    "deposit": "USD/EUR 10 (Belize Prime/Pro/ProCent/ECN); R StocksTrader USD 100",
    "fact": {
      "category": "account",
      "field": "Published account opening minimum",
      "value": "USD 10 or EUR 10",
      "entity": "RoboForex Ltd",
      "jurisdiction": "Belize",
      "account": "Pro",
      "source": "https://roboforex.com/forex-trading/trading/trading-accounts/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Exact Belize account comparison; residence restrictions and payment-method minima may differ."
    }
  },
  {
    "slug": "roboforex",
    "deposit": "USD/EUR 10 (Belize Prime/Pro/ProCent/ECN); R StocksTrader USD 100",
    "fact": {
      "category": "account",
      "field": "Published account opening minimum",
      "value": "USD 10 or EUR 10",
      "entity": "RoboForex Ltd",
      "jurisdiction": "Belize",
      "account": "ProCent",
      "source": "https://roboforex.com/forex-trading/trading/trading-accounts/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Exact Belize account comparison; residence restrictions and payment-method minima may differ."
    }
  },
  {
    "slug": "roboforex",
    "deposit": "USD/EUR 10 (Belize Prime/Pro/ProCent/ECN); R StocksTrader USD 100",
    "fact": {
      "category": "account",
      "field": "Published account opening minimum",
      "value": "USD 10 or EUR 10",
      "entity": "RoboForex Ltd",
      "jurisdiction": "Belize",
      "account": "ECN",
      "source": "https://roboforex.com/forex-trading/trading/trading-accounts/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Exact Belize account comparison; residence restrictions and payment-method minima may differ."
    }
  },
  {
    "slug": "roboforex",
    "deposit": "USD/EUR 10 (Belize Prime/Pro/ProCent/ECN); R StocksTrader USD 100",
    "fact": {
      "category": "account",
      "field": "Published account opening minimum",
      "value": "USD 100",
      "entity": "RoboForex Ltd",
      "jurisdiction": "Belize",
      "account": "R StocksTrader",
      "source": "https://roboforex.com/forex-trading/trading/trading-accounts/",
      "checkedOn": "2026-12-07",
      "status": "source_disclosure",
      "restrictions": "Exact Belize account comparison; residence restrictions and payment-method minima may differ."
    }
  }
]'::jsonb; rec record; appended jsonb;
BEGIN
 FOR rec IN SELECT x->>'slug' AS slug,min(x->>'deposit') AS deposit,jsonb_agg(x->'fact') AS facts FROM jsonb_array_elements(incoming) x GROUP BY 1 LOOP
  IF (SELECT count(*) FROM public.brokers WHERE slug=rec.slug AND NOT is_sample AND last_verified_at IS NULL AND (min_deposit IS NULL OR min_deposit=rec.deposit))<>1 THEN RAISE EXCEPTION 'Scoped deposit conflict: %',rec.slug; END IF;
  SELECT coalesce(jsonb_agg(f),'[]'::jsonb) INTO appended FROM jsonb_array_elements(rec.facts) f WHERE NOT EXISTS (SELECT 1 FROM public.brokers b CROSS JOIN LATERAL jsonb_array_elements(b.profile_facts) old WHERE b.slug=rec.slug AND old=f);
  UPDATE public.brokers SET min_deposit=rec.deposit,profile_facts=profile_facts||appended WHERE slug=rec.slug AND NOT is_sample AND last_verified_at IS NULL;
 END LOOP;
END $scoped$;
COMMIT;
