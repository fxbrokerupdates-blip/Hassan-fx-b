import {hasRecordedLicenseCheck,type LicenseEvidence} from "./broker-license-rules";

const cysecReviews=[
  {
    "slug": "admirals",
    "entity": "Admirals Europe Ltd",
    "licence": "201/13",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37716",
    "checked": "2026-12-05T03:41:04.254799+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10 Portfolio management: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.admiralmarkets.com.cy; www.admirals.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "colmex-pro",
    "entity": "Colmex Pro Ltd",
    "licence": "123/10",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37695/",
    "checked": "2026-12-05T03:41:03.068515+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.colmex.com; www.colmexpro.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "errante",
    "entity": "Notely Trading Ltd",
    "licence": "383/20",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86468/",
    "checked": "2026-12-05T03:41:08.858684+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10 Portfolio management: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.errante.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "etoro",
    "entity": "Etoro (Europe) Ltd",
    "licence": "109/10",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/",
    "checked": "2026-12-05T03:41:16.431459+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10 Portfolio management: 1,2,3,4,5,6,7,8,9,10 Investment advice: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.etoro.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "finpros",
    "entity": "Finquotes Financial (Cyprus) Ltd",
    "licence": "418/22",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/94428/",
    "checked": "2026-12-05T03:41:13.000441+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,9 Client order execution: 1,2,9. Approved domains: www.finpros.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "fortrade",
    "entity": "Fortrade Cyprus Ltd",
    "licence": "385/20",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86639/",
    "checked": "2026-12-05T03:41:17.426218+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,9 Client order execution: 1,9 Own-account dealing: 1,9. Approved domains: www.fortrade.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "fxglobe",
    "entity": "FXGLOBE Ltd",
    "licence": "205/13",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37672/",
    "checked": "2026-12-05T03:41:19.685816+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.fxglobe.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "fxopen",
    "entity": "FXOpen EU Ltd",
    "licence": "194/13",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37576/",
    "checked": "2026-12-05T03:41:20.611147+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.fxopen.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "gbe-brokers",
    "entity": "GBE Brokers Ltd",
    "licence": "240/14",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40644/",
    "checked": "2026-12-05T03:41:22.079717+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.gbebrokers.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "go-markets",
    "entity": "GO Markets Ltd",
    "licence": "322/17",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42449/",
    "checked": "2026-12-05T03:41:25.036209+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.gomarkets.eu; www.gomarkets.com/en-eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "iforex",
    "entity": "ICFD Ltd",
    "licence": "143/11",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37660/",
    "checked": "2026-12-05T03:41:30.744676+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,4,5,8,9,10 Client order execution: 1,4,5,8,9,10 Own-account dealing: 1,4,5,8,9,10. Approved domains: www.iforex.eu; https://www.iforex.eu/nl/; https://www.iforex.eu/fr/; https://www.iforex.eu/de/; https://www.iforex.eu/gr/; https://www.iforex.eu/hu/; https://www.iforex.eu/pl/; https://www.iforex.eu/it/; https://www.iforex.eu/es/. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "ingot-brokers",
    "entity": "Ingot Brokers Europe Ltd",
    "licence": "462/25",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/101696/",
    "checked": "2026-12-05T03:41:28.006760+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 9 Client order execution: 9 Own-account dealing: 9. Approved domains: ingotbrokers.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "key-to-trading",
    "entity": "Kleis EU Ltd",
    "licence": "436/23",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/95736/",
    "checked": "2026-12-05T03:41:31.800704+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.keytotrading.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "lirunex",
    "entity": "Lirunex Ltd",
    "licence": "338/17",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/44669/",
    "checked": "2026-12-05T03:41:40.641166+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10 Portfolio management: 1,3,9. Approved domains: www.lirunex.eu; www.lxprime.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "naga",
    "entity": "Naga Markets Europe Ltd",
    "licence": "204/13",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37704/",
    "checked": "2026-12-05T03:41:40.354956+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10 Portfolio management: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.nagamarkets.com; Naga.com/eu; Naga.com/de; Naga.com/it; Naga.com/es; Naga.com/pl; Naga.com/cz; Naga.com/nl; Naga.com/ro; Naga.com/nt. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "oexn",
    "entity": "OEXN Limited",
    "licence": "423/22",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/93856/",
    "checked": "2026-12-05T03:41:48.547664+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: https://www.oexn.com. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  },
  {
    "slug": "xtrend",
    "entity": "Rynat Trading Ltd",
    "licence": "303/16",
    "url": "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/80163/",
    "checked": "2026-12-05T03:41:58.152501+00:00",
    "summary": "Licensed-list entry matched; no flag on reviewed entry and no former-licence match in reviewed list. Services (official instrument codes): Order reception/transmission: 1,2,3,4,5,6,7,8,9,10 Client order execution: 1,2,3,4,5,6,7,8,9,10 Own-account dealing: 1,2,3,4,5,6,7,8,9,10. Approved domains: www.rynattrading.com; www.thextrend.com; www.thextrend.eu; www.xtrend.eu; www.ryninvest.com; www.ryninvest.eu. Scope is limited to the listed activities; confirm eligibility and restrictions directly."
  }
];

const groupReviews=[
  {
    "slug": "anzo-capital",
    "regulator": "CMA",
    "entity": "ANZO CAPITAL LIMITED",
    "licence": "219",
    "jurisdiction": "Kenya",
    "url": "https://licensees.cma.or.ke/licenses/5/?q=219",
    "status": "verified",
    "checked": "2026-12-05T04:19:51.303412+00:00",
    "summary": "Exact current licensed-category and licence search matched. Non-dealing online foreign exchange broker category; no dealing authority inferred. Regulator-listed website: https://www.anzocapital.com/en",
    "source": "https://licensees.cma.or.ke/licenses/5/",
    "label": "Official licensed category listing"
  },
  {
    "slug": "fxpesa",
    "regulator": "CMA",
    "entity": "EGM Securities Limited",
    "licence": "107",
    "jurisdiction": "Kenya",
    "url": "https://licensees.cma.or.ke/licenses/5/?q=107",
    "status": "verified",
    "checked": "2026-12-05T04:19:52.866954+00:00",
    "summary": "Exact current licensed-category and licence search matched. Non-dealing online foreign exchange broker category; no dealing authority inferred. Regulator-listed website: https://www.fxpesa.com/",
    "source": "https://licensees.cma.or.ke/licenses/5/",
    "label": "Official licensed category listing"
  },
  {
    "slug": "windsor-brokers",
    "regulator": "CMA",
    "entity": "Windsor Markets Kenya Limited",
    "licence": "156",
    "jurisdiction": "Kenya",
    "url": "https://licensees.cma.or.ke/licenses/5/?q=156",
    "status": "verified",
    "checked": "2026-12-05T04:19:54.440815+00:00",
    "summary": "Exact current licensed-category and licence search matched. Non-dealing online foreign exchange broker category; no dealing authority inferred. Regulator-listed website: https://en.windsorbrokers.com/contact/",
    "source": "https://licensees.cma.or.ke/licenses/5/",
    "label": "Official licensed category listing"
  },
  {
    "slug": "multibank-group",
    "regulator": "DFSA",
    "entity": "MEX Australia PTY Ltd",
    "licence": "F004403",
    "jurisdiction": "Dubai (DIFC), UAE",
    "url": "https://www.dfsa.ae/alerts/clarification-regulatory-status-mex-australia-pty-ltd",
    "status": "unverified",
    "checked": null,
    "summary": "The DFSA's 8 November 2022 notice records voluntary withdrawal of the MEX Australia PTY Ltd licence. On 5 December 2026 the exact official firm search still listed F004403 as withdrawn. Not an active authorization; does not determine the status of other group entities.",
    "source": "https://www.dfsa.ae/public-register/firms?keywords=MEX+Australia",
    "label": "Official withdrawn firm listing"
  },
  {
    "slug": "interactive-brokers",
    "regulator": "MAS",
    "entity": "Interactive Brokers Singapore Pte. Ltd.",
    "licence": null,
    "jurisdiction": "Singapore",
    "url": "https://eservices.mas.gov.sg/fid/institution/detail/230005-INTERACTIVE-BROKERS-SINGAPORE-PTE-LTD",
    "status": "unverified",
    "checked": null,
    "summary": "Official MAS directory lists this exact entity as a Capital Markets Services Licensee. Dealing in securities, collective investment schemes, exchange-traded and OTC derivatives, leveraged spot FX; product financing and custody. A licence number is not displayed in this directory entry; numbered-licence verification badge withheld. No broader group authorization implied.",
    "source": "https://eservices.mas.gov.sg/fid/institution/detail/230005-INTERACTIVE-BROKERS-SINGAPORE-PTE-LTD",
    "label": "Official MAS directory"
  },
  {
    "slug": "oanda",
    "regulator": "MAS",
    "entity": "OANDA Asia Pacific Pte. Ltd.",
    "licence": null,
    "jurisdiction": "Singapore",
    "url": "https://eservices.mas.gov.sg/fid/institution/detail/1792-OANDA-Asia-Pacific-Pte-Ltd",
    "status": "unverified",
    "checked": null,
    "summary": "Official MAS directory lists this exact entity as a Capital Markets Services Licensee. Dealing in OTC derivatives; exempt financial adviser for OTC derivatives advice and research. A licence number is not displayed in this directory entry; numbered-licence verification badge withheld. No broader group authorization implied.",
    "source": "https://eservices.mas.gov.sg/fid/institution/detail/1792-OANDA-Asia-Pacific-Pte-Ltd",
    "label": "Official MAS directory"
  },
  {
    "slug": "phillip-nova",
    "regulator": "MAS",
    "entity": "Phillip Nova Pte. Ltd.",
    "licence": null,
    "jurisdiction": "Singapore",
    "url": "https://eservices.mas.gov.sg/fid/institution/detail/387-PHILLIP-NOVA-PTE-LTD",
    "status": "unverified",
    "checked": null,
    "summary": "Official MAS directory lists this exact entity as a Capital Markets Services Licensee. Dealing in securities, collective investment schemes, exchange-traded and OTC derivatives, leveraged spot FX; product financing, custody and specified exempt advisory activities. A licence number is not displayed in this directory entry; numbered-licence verification badge withheld. No broader group authorization implied.",
    "source": "https://eservices.mas.gov.sg/fid/institution/detail/387-PHILLIP-NOVA-PTE-LTD",
    "label": "Official MAS directory"
  },
  {
    "slug": "saxo",
    "regulator": "MAS",
    "entity": "Saxo Capital Markets Pte. Ltd.",
    "licence": null,
    "jurisdiction": "Singapore",
    "url": "https://eservices.mas.gov.sg/fid/institution/detail/1553-SAXO-CAPITAL-MARKETS-PTE-LTD",
    "status": "unverified",
    "checked": null,
    "summary": "Official MAS directory lists this exact entity as a Capital Markets Services Licensee. Dealing in securities, collective investment schemes, exchange-traded and OTC derivatives, leveraged spot FX; product financing, custody and specified exempt research activities. A licence number is not displayed in this directory entry; numbered-licence verification badge withheld. No broader group authorization implied.",
    "source": "https://eservices.mas.gov.sg/fid/institution/detail/1553-SAXO-CAPITAL-MARKETS-PTE-LTD",
    "label": "Official MAS directory"
  }
];

export function directRegisterNote(slug:string,r:LicenseEvidence,now=Date.now()){
  const date="2026-12-05";
  const group=groupReviews.find(x=>x.slug===slug && x.regulator===r.regulator && x.entity===r.legal_entity && x.licence===r.license_number && x.jurisdiction===r.jurisdiction && x.url===r.verification_url && x.status===r.status && (x.checked===null?r.verified_at===null:Date.parse(x.checked)===Date.parse(r.verified_at??"")));
  if(group && (group.status==="unverified"||hasRecordedLicenseCheck(r,now)))return {date,summary:group.summary,source:group.source,label:group.label};
  const cy=cysecReviews.find(x=>x.slug===slug && x.entity===r.legal_entity && x.licence===r.license_number && x.url===r.verification_url && Date.parse(x.checked)===Date.parse(r.verified_at??""));
  if(cy && r.regulator==="CySEC" && r.jurisdiction==="Cyprus" && hasRecordedLicenseCheck(r,now))return {date,summary:cy.summary,source:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/",label:"Official approved-domain list"};
  const checkedAt=Date.parse("2026-12-05T03:25:12.934529Z");
  if(slug==="ig" && r.regulator==="DFSA" && r.legal_entity==="IG Limited" && r.license_number==="F001780" && r.jurisdiction==="Dubai (DIFC), UAE" && r.verification_url==="https://www.dfsa.ae/public-register/firms/ig-limited" && Date.parse(r.verified_at??"")===checkedAt && hasRecordedLicenseCheck(r,now)){
    return {date, summary:"Authorised Firms listing matched. Retail clients and client assets endorsements; arranging deals, dealing as principal and custody within listed instrument categories. Principal dealing restricted to matched principal. Approved domains not displayed on the reviewed register.", source:"https://www.dfsa.ae/public-register/firms?keywords=IG+Limited", label:"Official authorised-firm listing"};
  }
  if(slug==="amana" && r.regulator==="DFSA" && r.legal_entity==="Amana Financial Services (Dubai) Limited" && r.license_number==="F003269" && r.jurisdiction==="Dubai (DIFC), UAE" && r.verification_url==="https://www.dfsa.ae/public-register/firms/amana-financial-services-dubai-limited" && Date.parse(r.verified_at??"")===Date.parse("2026-12-05T03:32:20.626108+00:00") && hasRecordedLicenseCheck(r,now)){
    return {date,summary:"Authorised Firms listing matched. Retail-client and client-assets endorsements; arranging deals in listed investments and principal dealing in futures, options and shares. Principal dealing limited to matched principal. Approved domains not displayed on the reviewed register.",source:"https://www.dfsa.ae/public-register/firms?keywords=Amana+Financial+Services+%28Dubai%29+Limited",label:"Official authorised-firm listing"};
  }
  if(slug==="axi" && r.regulator==="DFSA" && r.legal_entity==="AxiCorp Financial Services Pty Ltd" && r.license_number==="F003742" && r.jurisdiction==="Dubai (DIFC), UAE" && r.verification_url==="https://www.dfsa.ae/public-register/firms/axicorp-financial-services-pty-ltd" && Date.parse(r.verified_at??"")===Date.parse("2026-12-05T03:32:22.518214+00:00") && hasRecordedLicenseCheck(r,now)){
    return {date,summary:"Authorised Firms listing matched. Retail-client endorsement and arranging deals in futures. This entry does not establish principal dealing or custody permissions. Approved domains not displayed on the reviewed register.",source:"https://www.dfsa.ae/public-register/firms?keywords=AxiCorp+Financial+Services+Pty+Ltd",label:"Official authorised-firm listing"};
  }
  if(slug==="cmc-markets" && r.regulator==="DFSA" && r.legal_entity==="CMC Markets Middle East Limited" && r.license_number==="F002740" && r.jurisdiction==="Dubai (DIFC), UAE" && r.verification_url==="https://www.dfsa.ae/public-register/firms/cmc-markets-middle-east-limited" && Date.parse(r.verified_at??"")===Date.parse("2026-12-05T03:32:26.730161+00:00") && hasRecordedLicenseCheck(r,now)){
    return {date,summary:"Authorised Firms listing matched. Retail-client and client-assets endorsements; arranging deals, dealing as principal or agent, and arranging custody for futures, options and shares. Principal dealing restricted to matched principal. Approved domains not displayed on the reviewed register.",source:"https://www.dfsa.ae/public-register/firms?keywords=CMC+Markets+Middle+East+Limited",label:"Official authorised-firm listing"};
  }
  if(slug==="avatrade" && r.regulator==="CMA" && r.legal_entity==="Ava Trade Kenya Limited" && r.license_number==="262" && r.jurisdiction==="Kenya" && r.verification_url==="https://licensees.cma.or.ke/licenses/5/?q=262" && Date.parse(r.verified_at??"")===Date.parse("2026-12-05T03:38:37.751981Z") && hasRecordedLicenseCheck(r,now)){
    return {date,summary:"Current listing matched in the non-dealing online foreign exchange broker category. The listing does not establish dealing permissions. No approved domain or further entity-specific conditions were displayed in the reviewed row.",source:"https://licensees.cma.or.ke/licenses/5/",label:"Official licensed category listing"};
  }
  if(slug==="squaredfinancial" && r.regulator==="CySEC" && r.legal_entity==="Squared Financial (CY) Ltd" && r.license_number==="329/17" && r.jurisdiction==="Cyprus" && r.verification_url==="https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/" && r.status==="unverified"){
    return {date,summary:"Under examination for voluntary renunciation on the reviewed register. This does not establish active authorization or completed revocation. Approved-domain list matched www.squaredfinancial.com and www.squareddirect.com on that date.",source:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/",label:"Official approved-domain list"};
  }
  return null;
}
