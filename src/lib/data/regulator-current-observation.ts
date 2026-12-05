import {hasRecordedLicenseCheck,type LicenseEvidence} from "./broker-license-rules";

export function directRegisterNote(slug:string,r:LicenseEvidence,now=Date.now()){
  const date="2026-12-05";
  const checkedAt=Date.parse("2026-12-05T03:25:12.934529Z");
  if(slug==="ig" && r.regulator==="DFSA" && r.legal_entity==="IG Limited" && r.license_number==="F001780" && r.jurisdiction==="Dubai (DIFC), UAE" && r.verification_url==="https://www.dfsa.ae/public-register/firms/ig-limited" && Date.parse(r.verified_at??"")===checkedAt && hasRecordedLicenseCheck(r,now)){
    return {date, summary:"Authorised Firms listing matched. Retail clients and client assets endorsements; arranging deals, dealing as principal and custody within listed instrument categories. Principal dealing restricted to matched principal. Approved domains not displayed on the reviewed register.", source:"https://www.dfsa.ae/public-register/firms?keywords=IG+Limited", label:"Official authorised-firm listing"};
  }
  if(slug==="squaredfinancial" && r.regulator==="CySEC" && r.legal_entity==="Squared Financial (CY) Ltd" && r.license_number==="329/17" && r.jurisdiction==="Cyprus" && r.verification_url==="https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/" && r.status==="unverified"){
    return {date,summary:"Under examination for voluntary renunciation on the reviewed register. This does not establish active authorization or completed revocation. Approved-domain list matched www.squaredfinancial.com and www.squareddirect.com on that date.",source:"https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/",label:"Official approved-domain list"};
  }
  return null;
}
