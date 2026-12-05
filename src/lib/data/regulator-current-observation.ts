import {hasRecordedLicenseCheck,type LicenseEvidence} from "./broker-license-rules";

export function directRegisterNote(slug:string,r:LicenseEvidence,now=Date.now()){
  const date="2026-12-05";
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
