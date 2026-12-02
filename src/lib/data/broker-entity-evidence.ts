/** Manually retrieved public regulator snapshots, not live authorization checks.
 * Keep brand mapping separate from database-verified status and contracting entity.
 */
export type EntityEvidence={slug:string;brand:string;entity:string;licence:string;register:string;domains:readonly string[];disclosure:string;disclosureUrl:string;registerSnapshot:string};
export const ENTITY_EVIDENCE:readonly EntityEvidence[]=[
 {slug:"ic-markets",brand:"IC Markets",entity:"IC Markets (EU) Ltd",licence:"362/18",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80418/",domains:["www.icmarkets.eu","www.ic.com/eu"],disclosure:"EU entity describes Standard and Raw Spread accounts. Platform and product availability depends on the account.",disclosureUrl:"https://www.icmarkets.eu/en/help-resources/faqs",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"pepperstone",brand:"Pepperstone",entity:"Pepperstone EU Limited",licence:"388/20",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/88151/",domains:["pepperstone.com"],disclosure:"The EU site describes its own trading platform and MetaTrader 4. Check entity-specific account terms.",disclosureUrl:"https://pepperstone.com/en-eu/",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"exness",brand:"Exness",entity:"Exness (Cy) Ltd",licence:"178/12",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37681/",domains:["www.exness.eu"],disclosure:"The broker states that its Cyprus and UK entities do not provide trading services to retail clients.",disclosureUrl:"https://www.exness.com/regulation/",registerSnapshot:"Retrieved copy reported approximately three months old"},
 {slug:"xm",brand:"XM",entity:"Trading Point Of Financial Instruments Ltd",licence:"120/10",register:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37582",domains:["www.trading-point.com","www.xm.com","www.pipaffiliates.com"],disclosure:"The group identifies the Cyprus entity separately from Trading Point MENA Limited; group membership does not establish the contracting entity.",disclosureUrl:"https://www.xm.com/mena/about",registerSnapshot:"Retrieved copy reported approximately 1.8 years old"}
];
export const ENTITY_EVIDENCE_RESEARCH_DATE="2026-12-02";
export function entityEvidenceFor(b:{slug:string;name:string;is_sample:boolean}):EntityEvidence[]{
 if(b.is_sample!==false)return [];
 return ENTITY_EVIDENCE.filter(e=>e.slug===b.slug&&e.brand.toLowerCase()===b.name.trim().toLowerCase());
}
