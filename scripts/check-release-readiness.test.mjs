import {test} from "node:test";
import assert from "node:assert/strict";
import {assessRelease,requiredPublic,requiredServer} from "./check-release-readiness.mjs";
const fixture=()=>({candidate:{sha:"a".repeat(40),id:"dpl_candidate",state:"READY",target:null},production:{sha:"b".repeat(40),id:"dpl_previous",state:"READY",target:"production"},acceptance:{sha:"a".repeat(40),jobs:{desktop:"success",mobile:"success",functional:"success",email:"success"}},hosting:{domain:"forexbrokerupdates.com",verified:true,https:true},database:{productionUrl:"https://"+"a".repeat(20)+".supabase.co",previewUrl:"https://"+"b".repeat(20)+".supabase.co",previewRefApproved:true,productionReadOnlyConnectivity:true,previewConnectivity:true,productionMigrationCompatible:true,isolatedUpgradePassed:true,independentRestorePassed:true,operationalOffsiteReady:true},configuration:{productionNames:[...requiredPublic,...requiredServer],authRedirectsReviewed:true,runtimeSecretsVerified:true},external:Object.fromEntries(["financialData","ai","news","scheduler","email","push","oauth","analytics","searchConsole","ibContact"].map(k=>[k,true])),catalog:{brokerProfilesAccepted:true,regulatoryAuthorizationAccepted:true,partnerDestinationsVerified:true},rollback:{isolatedRehearsalPassed:true},liveDomainObservation:{observedAt:new Date().toISOString(),domain:"forexbrokerupdates.com",id:"dpl_previous",sha:"b".repeat(40),state:"READY",target:"production"},approval:{authorized:true,sha:"a".repeat(40),productionId:"dpl_previous",productionSha:"b".repeat(40)}});
test("valid synthetic release evidence only returns review verdict",()=>assert.deepEqual(assessRelease(fixture()),{ready:true,blockers:[],mode:"review-only"}));
test("missing evidence fails closed",()=>{const r=assessRelease({});assert.equal(r.ready,false);assert.ok(r.blockers.length>15)});
test("exact revision and four mandatory jobs",()=>{let m=fixture();m.acceptance.sha=m.production.sha;m.acceptance.jobs.email="in_progress";assert.ok(assessRelease(m).blockers.includes("MANDATORY_ACCEPTANCE_INCOMPLETE"));});
test("preview cannot be production or shared database",()=>{let m=fixture();m.candidate.target="production";m.database.previewUrl=m.database.productionUrl;const b=assessRelease(m).blockers;assert.ok(b.includes("CANDIDATE_NOT_EXACT_READY_PREVIEW"));assert.ok(b.includes("DATABASE_ISOLATION_UNVERIFIED"));});
test("rollback previous deployment must be distinct",()=>{let m=fixture();m.production.id=m.candidate.id;assert.ok(assessRelease(m).blockers.includes("ROLLBACK_DEPLOYMENT_NOT_ESTABLISHED"))});
test("missing secrets and independent offsite gate",()=>{let m=fixture();m.configuration.productionNames=requiredPublic;m.database.operationalOffsiteReady=false;const b=assessRelease(m).blockers;assert.ok(b.includes("MISSING_PRODUCTION_CRON_SECRET"));assert.ok(b.includes("MISSING_PRODUCTION_SUPABASE_SERVICE_ROLE_KEY"));assert.ok(b.includes("RECOVERY_NOT_READY"))});
test("approval tied to exact commit; no implicit activation",()=>{let m=fixture();m.approval.sha=m.production.sha;assert.ok(assessRelease(m).blockers.includes("OWNER_RELEASE_APPROVAL_MISSING"))});
test("result does not disclose URL, secret, malformed input or candidate SHA",()=>{let m=fixture();m.database.previewUrl="https://secret-token@example.org";m.configuration.productionNames.push("secret-token");m.candidate.sha="secret-token";const out=JSON.stringify(assessRelease(m));assert.ok(!out.includes("secret-token"));assert.ok(!out.includes("supabase.co"));});

test("incomplete broker catalog or deferred destinations prevent production readiness",()=>{
 const gates={brokerProfilesAccepted:"BROKER_PROFILE_VERIFICATION_INCOMPLETE",regulatoryAuthorizationAccepted:"REGULATORY_AUTHORIZATION_INCOMPLETE",partnerDestinationsVerified:"PARTNER_DESTINATIONS_UNVERIFIED"};
 for(const [key,code] of Object.entries(gates)){
  const m=fixture();delete m.catalog[key];
  assert.ok(assessRelease(m).blockers.includes(code),key);
  m.catalog[key]="true";
  assert.ok(assessRelease(m).blockers.includes(code),key+" must be boolean true");
 }
 const m=fixture();delete m.catalog;assert.equal(assessRelease(m).ready,false);
});

test("a changed live production alias cannot reuse an older rollback approval",()=>{
 const m=fixture();
 m.liveDomainObservation.id="dpl_newLive";m.liveDomainObservation.sha="c".repeat(40);
 assert.ok(assessRelease(m).blockers.includes("LIVE_PRODUCTION_BASELINE_MISMATCH"));
 m.production.id=m.liveDomainObservation.id;m.production.sha=m.liveDomainObservation.sha;
 assert.ok(assessRelease(m).blockers.includes("OWNER_APPROVAL_ROLLBACK_BASELINE_MISMATCH"));
 m.approval.productionId=m.production.id;m.approval.productionSha=m.production.sha;
 assert.equal(assessRelease(m).ready,true);
});
test("missing live domain lookup or a preview target fails closed",()=>{
 const m=fixture();delete m.liveDomainObservation;
 assert.ok(assessRelease(m).blockers.includes("LIVE_PRODUCTION_BASELINE_MISMATCH"));
 const n=fixture();n.liveDomainObservation.target=null;
 assert.ok(assessRelease(n).blockers.includes("LIVE_PRODUCTION_BASELINE_MISMATCH"));
});

test("live production observation requires a fresh UTC timestamp",()=>{
 const now=Date.parse("2026-12-05T04:00:00Z");
 for(const value of [undefined,"invalid","2026-12-05T04:00:01Z","2026-12-05T03:44:59Z","2026-12-05T04:00:00+00:00"]){const m=fixture();m.liveDomainObservation.observedAt=value;assert.ok(assessRelease(m,now).blockers.includes("LIVE_PRODUCTION_OBSERVATION_STALE_OR_INVALID"));}
 const m=fixture();m.liveDomainObservation.observedAt="2026-12-05T03:45:00Z";assert.equal(assessRelease(m,now).ready,true);
});
