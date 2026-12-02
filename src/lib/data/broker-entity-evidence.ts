/** Manually retrieved public regulator snapshots, not live authorization checks.
 * Keep brand mapping separate from database-verified status and contracting entity.
 */
export type EntityEvidence={slug:string;brand:string;entity:string;licence:string;register:string;domains:readonly string[];disclosure:string;disclosureUrl:string;registerSnapshot:string};
export const ENTITY_EVIDENCE:readonly EntityEvidence[]=[
 {slug:"ic-markets",brand:"IC Markets",entity:"IC Markets (EU) Ltd",licence:"362/18",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80418/",domains:["www.icmarkets.eu","www.ic.com/eu"],disclosure:"EU entity describes Standard and Raw Spread accounts. Platform and product availability depends on the account.",disclosureUrl:"https://www.icmarkets.eu/en/help-resources/faqs",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"pepperstone",brand:"Pepperstone",entity:"Pepperstone EU Limited",licence:"388/20",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/88151/",domains:["pepperstone.com"],disclosure:"The EU site describes its own trading platform and MetaTrader 4. Check entity-specific account terms.",disclosureUrl:"https://pepperstone.com/en-eu/",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"exness",brand:"Exness",entity:"Exness (Cy) Ltd",licence:"178/12",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37681/",domains:["www.exness.eu"],disclosure:"The broker states that its Cyprus and UK entities do not provide trading services to retail clients.",disclosureUrl:"https://www.exness.com/regulation/",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"xm",brand:"XM",entity:"Trading Point Of Financial Instruments Ltd",licence:"120/10",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37582",domains:["www.trading-point.com","www.xm.com","www.pipaffiliates.com"],disclosure:"The group identifies the Cyprus entity separately from Trading Point MENA Limited; group membership does not establish the contracting entity.",disclosureUrl:"https://www.xm.com/mena/about",registerSnapshot:"Retrieved copy reported approximately 1.8 years old"},
 {"slug":"fp-markets","brand":"FP Markets","entity":"First Prudential Markets Ltd","licence":"371/18","register":"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/82198/","domains":["www.fpmarkets.eu","www.fpmarkets.com/eu"],"disclosure":"The EU demo registration page identifies this entity and presents MetaTrader 4 and Standard/Raw choices; demo choices do not establish live account eligibility.","disclosureUrl":"https://portal.fpmarkets.eu/eu/demo/register","registerSnapshot":"Opened register copy reported approximately three months old"},
 {"slug":"fxpro","brand":"FxPro","entity":"FXPRO Financial Services Ltd","licence":"078/07","register":"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37670/","domains":["www.fxpro.com","www.fxpro.co.uk","www.fxpro.es","www.fxpro.fr","www.fxpro.ru","www.fxpro.pl","www.fxpro.hu","www.fxpro.de","www.fxpro.it","www.fxpro-vn.com","www.fxpro.vn","www.fxpro.ae","www.fxpro.cn","www.fxpro-thailand.com","www.fxpro.cz","www.fxpro.com.my","fxpro.com.au","fxpro.org.cn","www.fxpro.dk","www.fxpro.no","www.fxpro.ee","www.fxpro.ro","www.fxpro.hr","www.fxpro.se"],"disclosure":"The indexed investment-firm record identifies the Cyprus entity. The listed domains do not establish the contracting entity or permission in the visitor's jurisdiction.","disclosureUrl":"https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/","registerSnapshot":"Official search-index copy reported approximately two weeks old; direct entry unavailable"},
 {"slug":"etoro","brand":"eToro","entity":"Etoro (Europe) Ltd","licence":"109/10","register":"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/","domains":["www.etoro.com"],"disclosure":"The indexed investment-firm record distinguishes the Cyprus investment-firm licence from separately listed crypto-asset authorisations. Product and country eligibility are not inferred.","disclosureUrl":"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot","registerSnapshot":"Official search-index copy reported approximately two weeks old; direct entry unavailable"}
];
export const ENTITY_EVIDENCE_RESEARCH_DATE="2026-12-02";
export function entityEvidenceFor(b:{slug:string;name:string;is_sample:boolean}):EntityEvidence[]{
 if(b.is_sample!==false)return [];
 return ENTITY_EVIDENCE.filter(e=>e.slug===b.slug&&e.brand.toLowerCase()===b.name.trim().toLowerCase());
}

/** Search research snapshots only for exact, non-sample profiles present in the active directory.
 * Research is not a recorded check and must not inflate verified-license totals. */
export function searchEntityEvidence(brokers:readonly {slug:string;name:string;is_sample:boolean}[],query:string,jurisdiction?:string|null):EntityEvidence[]{
 if(jurisdiction&&jurisdiction!=="Cyprus")return [];
 const q=query.trim().toLowerCase();
 return brokers.flatMap(b=>entityEvidenceFor(b)).filter(e=>!q||[e.brand,e.entity,e.licence,"CySEC","Cyprus",...e.domains].join(" ").toLowerCase().includes(q));
}
export function entityDisclosureLabel(e:EntityEvidence):string{
 return new URL(e.disclosureUrl).hostname==="www.cysec.gov.cy"?"Official regulator reference":"Official broker disclosure";
}
