import assert from "node:assert/strict";
import {audit,snapshotHash} from "./check-broker-profile-fields.mjs";
const date="2026-12-05",site="https://broker-review.example.dev/",entity="Synthetic fixture Ltd",jurisdiction="Fixture jurisdiction";
const fact=(field,category,account)=>({field,category,entity,jurisdiction,account,value:field==="Account types"?"Standard":"Fixture value",source:site,checkedOn:date,status:"source_disclosure",restrictions:"Synthetic tests only"});
const row={slug:"fixture",name:"Fixture",website_url:site,logo:true,logo_url:"/images/fixture.jpg",dated:true,verified_at:date,research:{url:site,facts:[...["Exact legal entity","Account types","Instrument categories","Deposit methods","Withdrawal methods","Regional restrictions","Support channels"].map(f=>fact(f,"overview")),...["Minimum deposit","Spread","Commission","Maximum leverage","Account platform availability"].map(f=>fact(f,"account","Standard"))]}};
const approval={slug:row.slug,decision:"approved",reviewer:"Test fixture reviewer",reviewedOn:date,snapshotSha256:snapshotHash(row),scopes:[{entity,jurisdiction,entityRosterConfirmed:true,accountRosterConfirmed:true,conditionsReviewed:true,restrictionsReviewed:true,entitySource:site,accountSource:site,accounts:["Standard"]}],logo:{path:row.logo_url,source:site,sha256:"1".repeat(64),approved:true},acceptance:{runId:1,snapshotSha256:snapshotHash(row),databasePersistence:true,publicDisplay:true,adminControls:true}};
const count=(r,a,logo=()=>true)=>audit([r],date,a,logo).fullyAccepted;
assert.equal(count(row,[]),0);
assert.equal(count(row,[approval]),1);
assert.equal(count(row,[approval,approval]),0);
assert.equal(count(row,[{...approval,decision:"pending"}]),0);
assert.equal(count(row,[{...approval,acceptance:{...approval.acceptance,databasePersistence:false}}]),0);
assert.equal(count(row,[{...approval,scopes:[]}]),0);
assert.equal(count(row,[{...approval,reviewedOn:"2026-12-06"}]),0);
assert.equal(count(row,[approval],()=>false),0);
for(const field of ["Minimum deposit","Spread","Commission","Maximum leverage","Account platform availability","Deposit methods","Withdrawal methods","Regional restrictions","Support channels","Account types","Exact legal entity","Instrument categories"]){
 const changed=structuredClone(row);changed.research.facts=changed.research.facts.filter(f=>f.field!==field);
 const hash=snapshotHash(changed);
 assert.equal(count(changed,[{...approval,snapshotSha256:hash,acceptance:{...approval.acceptance,snapshotSha256:hash}}]),0,field);
}
const conflict=structuredClone(row);conflict.research.facts[0].status="conflicting";
assert.equal(count(conflict,[approval]),0);
console.log("PASS manual approval count, snapshot invalidation, every required field, explicit scope, logo, acceptance and duplicate guards");

const textRow={...row,logo:false,logo_url:null};
const textApproval={...approval,publicationMode:"text_only",logo:null,snapshotSha256:snapshotHash(textRow),acceptance:{...approval.acceptance,snapshotSha256:snapshotHash(textRow),textPlaceholderVerified:true}};
assert.equal(count(textRow,[textApproval],()=>false),1,"Explicit text-only acceptance");
assert.equal(count(textRow,[{...textApproval,acceptance:{...textApproval.acceptance,textPlaceholderVerified:false}}]),0);
assert.equal(count(textRow,[{...textApproval,publicationMode:undefined}]),0);
assert.equal(count(row,[{...textApproval,snapshotSha256:snapshotHash(row),acceptance:{...textApproval.acceptance,snapshotSha256:snapshotHash(row)}}]),0,"Mapped image cannot masquerade as text-only");
const textMissing=structuredClone(textRow);textMissing.research.facts=textMissing.research.facts.filter(f=>f.field!=="Commission");
assert.equal(count(textMissing,[{...textApproval,snapshotSha256:snapshotHash(textMissing),acceptance:{...textApproval.acceptance,snapshotSha256:snapshotHash(textMissing)}}]),0,"Text-only never waives field requirements");
console.log("PASS explicit text-only approval, image denial and missing-field guard");
