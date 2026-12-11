-- Development/disposable only; preserve missing licence numbers and current status.
BEGIN;
DO $reg$
DECLARE incoming jsonb := '[
  {
    "slug": "phillip-nova",
    "regulator": "MAS",
    "fact": {
      "category": "overview",
      "field": "MAS register scope (dated snapshot)",
      "value": "Capital Markets Services Licensee; dealing in securities, collective investment schemes, exchange-traded and OTC derivatives, leveraged spot FX; product financing and custody.",
      "entity": "Phillip Nova Pte. Ltd.",
      "jurisdiction": "Singapore",
      "source": "https://eservices.mas.gov.sg/fid/institution/detail/387-PHILLIP-NOVA-PTE-LTD",
      "status": "historical",
      "restrictions": "Directory snapshot last updated 17 July 2026. No numbered licence visible; current status and restrictions require recheck.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "oanda",
    "regulator": "MAS",
    "fact": {
      "category": "overview",
      "field": "MAS register scope (dated snapshot)",
      "value": "Capital Markets Services Licensee for OTC derivatives dealing; exempt financial adviser for OTC derivatives.",
      "entity": "OANDA Asia Pacific Pte. Ltd.",
      "jurisdiction": "Singapore",
      "source": "https://eservices.mas.gov.sg/fid/institution/detail/1792-OANDA-Asia-Pacific-Pte-Ltd",
      "status": "historical",
      "restrictions": "Directory snapshot last updated 4 August 2026. No numbered licence visible; do not infer separate leveraged spot FX permission.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "saxo",
    "regulator": "MAS",
    "fact": {
      "category": "overview",
      "field": "MAS register scope (dated snapshot)",
      "value": "Capital Markets Services Licensee; securities, collective investment schemes, exchange-traded/OTC derivatives and leveraged spot FX; product financing and custody.",
      "entity": "Saxo Capital Markets Pte. Ltd.",
      "jurisdiction": "Singapore",
      "source": "https://eservices.mas.gov.sg/fid/institution/detail/1553-SAXO-CAPITAL-MARKETS-PTE-LTD",
      "status": "historical",
      "restrictions": "Directory snapshot last updated 5 July 2026. No numbered licence visible; current status requires recheck.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "interactive-brokers",
    "regulator": "MAS",
    "fact": {
      "category": "overview",
      "field": "MAS register index evidence",
      "value": "Official indexed directory entry names the entity as a Capital Markets Services Licensee.",
      "entity": "Interactive Brokers Singapore Pte. Ltd.",
      "jurisdiction": "Singapore",
      "source": "https://eservices.mas.gov.sg/fid/institution/detail/230005-INTERACTIVE-BROKERS-SINGAPORE-PTE-LTD",
      "status": "historical",
      "restrictions": "Search index retrieved, full detail page inaccessible on this check. Number and exact activity scope not confirmed.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "d-prime",
    "regulator": "VFSC",
    "fact": {
      "category": "overview",
      "field": "VFSC dealer register listing",
      "value": "Official list records Active, classes A/B/C, dated 17 April 2023; company number 700238.",
      "entity": "D Prime Vanuatu Limited",
      "jurisdiction": "Vanuatu",
      "source": "https://www.vfsc.vu/financial-dealers-licensee-list/",
      "status": "source_disclosure",
      "restrictions": "700238 is explicitly labelled company number, not an independent licence number. Vanuatu listing is distinct from UK authorization.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "d-prime",
    "regulator": "FCA",
    "fact": {
      "category": "restriction",
      "field": "FCA warning register listing",
      "value": "FCA warning glossary lists the entity on 13 November 2026.",
      "entity": "D Prime Vanuatu Limited",
      "jurisdiction": "United Kingdom",
      "source": "https://www.fca.org.uk/news-warnings-glossary/d",
      "status": "source_disclosure",
      "restrictions": "Warning index is not an authorization or a licence number. Consult the detailed official notice for scope.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "trive",
    "regulator": "MFSA",
    "fact": {
      "category": "restriction",
      "field": "MFSA restrictions and supervisory appointment",
      "value": "September 2026 directives halted new-client onboarding and incoming/outgoing client-account transactions; competent person appointed 7 October 2026.",
      "entity": "Trive Financial Services Europe Limited",
      "jurisdiction": "Malta",
      "source": "https://www.mfsa.mt/publication/regulatory-action-against-trive-financial-services-europe-limited-the-company/",
      "status": "source_disclosure",
      "restrictions": "Official notice dates 1 and 24 September; appointment on 7 October. Subsequent lifting of restrictions not established; no active unrestricted authorization claim.",
      "checkedOn": "2026-12-07"
    }
  },
  {
    "slug": "tmgm",
    "regulator": "FSA",
    "fact": {
      "category": "overview",
      "field": "FSA capital-markets directory listing",
      "value": "Official capital-markets directory lists the exact entity with trade name TMGM.",
      "entity": "Trademax Global Markets (SE) Limited",
      "jurisdiction": "Seychelles",
      "source": "https://fsaseychelles.sc/regulated-entities/capital-markets",
      "status": "historical",
      "restrictions": "Indexed official listing; numbered licence and current restrictions not established.",
      "checkedOn": "2026-12-07"
    }
  }
]'::jsonb; rec record;
BEGIN
 FOR rec IN SELECT x->>'slug' slug,x->>'regulator' regulator,x->'fact' fact FROM jsonb_array_elements(incoming) x LOOP
  IF (SELECT count(*) FROM public.brokers b JOIN public.broker_regulations r ON r.broker_id=b.id WHERE b.slug=rec.slug AND NOT b.is_sample AND r.regulator=rec.regulator AND r.legal_entity=rec.fact->>'entity' AND r.jurisdiction=rec.fact->>'jurisdiction')<>1 THEN RAISE EXCEPTION 'Exact regulator entity mismatch: % %',rec.slug,rec.regulator;END IF;
  UPDATE public.brokers b SET profile_facts=b.profile_facts||jsonb_build_array(rec.fact) WHERE b.slug=rec.slug AND NOT b.is_sample AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(b.profile_facts) f WHERE f=rec.fact);
 END LOOP;
END $reg$;
COMMIT;
