import {pathToFileURL} from "node:url";
import {readFileSync} from "node:fs";
import {assessDatabaseIsolation} from "./check-release-isolation.mjs";
const sha=/^[a-f0-9]{40}$/;
const id=/^dpl_[a-zA-Z0-9]+$/;
const envName=/^[A-Z][A-Z0-9_]*$/;
export const requiredServer=["SUPABASE_SERVICE_ROLE_KEY","CRON_SECRET"];
export const requiredPublic=["NEXT_PUBLIC_SITE_URL","NEXT_PUBLIC_APP_ENV","NEXT_PUBLIC_SUPABASE_URL","NEXT_PUBLIC_SUPABASE_ANON_KEY"];
export const requiredJobs=["desktop","mobile","functional","email"];
/** Review-only. No network, credential reads, deployment or database mutation.
 * Input is explicitly redacted evidence acquired from authenticated control planes.
 * A passing result is not an authorization to deploy. */
export function assessRelease(m,now=Date.now()){
 const blockers=[];
 const check=(condition,code)=>{if(!condition)blockers.push(code)};
 const a=m?.candidate??{},p=m?.production??{},ci=m?.acceptance??{},db=m?.database??{},host=m?.hosting??{},configuration=m?.configuration??{},external=m?.external??{};
 check(sha.test(a.sha??"")&&id.test(a.id??"")&&a.state==="READY"&&a.target===null,"CANDIDATE_NOT_EXACT_READY_PREVIEW");
 check(sha.test(p.sha??"")&&id.test(p.id??"")&&p.state==="READY"&&p.target==="production"&&p.sha!==a.sha&&p.id!==a.id,"ROLLBACK_DEPLOYMENT_NOT_ESTABLISHED");
 check(ci.sha===a.sha&&requiredJobs.every(k=>ci.jobs?.[k]==="success"),"MANDATORY_ACCEPTANCE_INCOMPLETE");
 check(host.domain==="forexbrokerupdates.com"&&host.verified===true&&host.https===true,"DOMAIN_OR_TLS_UNVERIFIED");
 check(assessDatabaseIsolation(db.productionUrl,db.previewUrl).ok&&db.previewRefApproved===true,"DATABASE_ISOLATION_UNVERIFIED");
 check(db.productionReadOnlyConnectivity===true&&db.previewConnectivity===true,"DATABASE_CONNECTIVITY_UNVERIFIED");
 check(db.productionMigrationCompatible===true&&db.isolatedUpgradePassed===true,"MIGRATION_NOT_ACCEPTED");
 check(db.independentRestorePassed===true&&db.operationalOffsiteReady===true,"RECOVERY_NOT_READY");
 const names=Array.isArray(configuration.productionNames)?configuration.productionNames.filter(x=>typeof x==="string"&&envName.test(x)):[];
 for(const k of [...requiredPublic,...requiredServer])check(names.includes(k),"MISSING_PRODUCTION_"+k);
 check(configuration.authRedirectsReviewed===true,"AUTH_REDIRECTS_UNVERIFIED");
 check(configuration.runtimeSecretsVerified===true,"RUNTIME_SECRET_BINDINGS_UNVERIFIED");
 for(const k of ["financialData","ai","news","scheduler","email","push","oauth","analytics","searchConsole","ibContact"])check(external[k]===true,"INTEGRATION_"+k+"_NOT_ACCEPTED");
 const catalog=m?.catalog??{};
 check(catalog.brokerProfilesAccepted===true,"BROKER_PROFILE_VERIFICATION_INCOMPLETE");
 check(catalog.regulatoryAuthorizationAccepted===true,"REGULATORY_AUTHORIZATION_INCOMPLETE");
 check(catalog.partnerDestinationsVerified===true,"PARTNER_DESTINATIONS_UNVERIFIED");
 check(m?.rollback?.isolatedRehearsalPassed===true,"ROLLBACK_REHEARSAL_UNVERIFIED");
 check(m?.approval?.authorized===true&&m.approval.sha===a.sha,"OWNER_RELEASE_APPROVAL_MISSING");
 // Bind the approved rollback baseline to a fresh, independent live-domain observation.
 // The historical READY deployment record alone does not prove it still owns the domain.
 const live=m?.liveDomainObservation??{};
 check(live.domain===host.domain&&live.id===p.id&&live.sha===p.sha&&live.state==="READY"&&live.target==="production","LIVE_PRODUCTION_BASELINE_MISMATCH");
 // A baseline observation is usable only for a short, explicit review window.
 const observed=typeof live.observedAt==="string"&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?Z$/.test(live.observedAt)?Date.parse(live.observedAt):NaN;
 check(Number.isFinite(now)&&Number.isFinite(observed)&&observed<=now&&now-observed<=15*60*1000,"LIVE_PRODUCTION_OBSERVATION_STALE_OR_INVALID");
 check(m?.approval?.productionId===p.id&&m?.approval?.productionSha===p.sha,"OWNER_APPROVAL_ROLLBACK_BASELINE_MISMATCH");
 return {ready:blockers.length===0,blockers,mode:"review-only"};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 try{
  if(process.argv.length!==3)throw Error("manifest required");
  const m=JSON.parse(readFileSync(process.argv[2],"utf8"));
  const result=assessRelease(m);console.log(JSON.stringify(result,null,2));if(!result.ready)process.exitCode=1;
 }catch{console.log(JSON.stringify({ready:false,blockers:["INVALID_RELEASE_MANIFEST"],mode:"review-only"}));process.exitCode=1;}
}
