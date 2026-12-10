// Read-only comparison of independently collected source snapshots and DB exports.
// All numeric values should be exported as decimal strings, with identical units.
// Extra DB observations are NOT verified by this comparison. No automatic writes.
import {readFileSync} from "node:fs";
function reconcile(expected,actual,identity,valueFields){
 const key=row=>JSON.stringify(identity.map(f=>{if(typeof row[f]!=="string"||!row[f].trim())throw Error("Missing identity "+f);return row[f]}));
 const decimal=v=>{const m=String(v).match(/^([+-]?)(\d+)(?:\.(\d+))?$/);if(!m)throw Error("Invalid decimal");const i=m[2].replace(/^0+(?=\d)/,""),f=(m[3]||"").replace(/0+$/,"");return (m[1]==="-"&&(i!=="0"||f)?"-":"")+i+(f?"."+f:"")};
 const index=(rows,label)=>{const map=new Map();for(const row of rows){const k=key(row);if(map.has(k))throw Error("Duplicate "+label+" "+k);map.set(k,row);for(const f of valueFields){if(row[f]==null)throw Error("Missing "+f);decimal(row[f])}}return map};
 if(!Array.isArray(expected)||!expected.length||!Array.isArray(actual)||!identity.length||!valueFields.length)throw Error("Missing input");
 const e=index(expected,"expected"),a=index(actual,"actual"),missing=[],discrepancies=[];
 let matched=0;for(const [k,row] of e){const found=a.get(k);if(!found){missing.push(k);continue}const changes=valueFields.filter(f=>decimal(row[f])!==decimal(found[f])).map(f=>({field:f,expected:String(row[f]),actual:String(found[f])}));if(changes.length)discrepancies.push({identity:JSON.parse(k),changes});else matched++}
 return {checked:e.size,matched,missing,discrepancies,extra:[...a.keys()].filter(k=>!e.has(k)).length};
}
function selfTest(){
 const ids=["currency","period"],values=["value"],e=[{currency:"USD",period:"2026-07-08",value:"1.1700"},{currency:"CHF",period:"2026-07-08",value:"0.9"}];
 const x=reconcile(e,[{...e[0],value:"1.17"},{...e[1],value:"0.91"}],ids,values);if(x.matched!==1||x.discrepancies.length!==1)throw Error("mismatch test");
 const y=reconcile(e,[e[0]],ids,values);if(y.missing.length!==1)throw Error("missing test");
 let duplicate=false;try{reconcile(e,[e[0],e[0]],ids,values)}catch{duplicate=true}if(!duplicate)throw Error("duplicate test");
 let bad=false;try{reconcile(e,[{...e[0],value:"NaN"}],ids,values)}catch{bad=true}if(!bad)throw Error("invalid test");return "4/4 passed";
}
const [dataset,sourcePath,storedPath]=process.argv.slice(2);
if(dataset==="--self-test"){console.log(selfTest());}else{
 const specs={fx:[["currency","period"],["value"]],cot:[["currency","period"],["open_interest","asset_long","asset_short","leveraged_long","leveraged_short"]],macro:[["provider","area","indicator","period"],["value"]]};
 if(!Object.hasOwn(specs,dataset)||!sourcePath||!storedPath)throw Error("Usage: node scripts/reconcile-financial-observations.mjs fx|cot|macro source.json stored.json");
 const source=JSON.parse(readFileSync(sourcePath,"utf8")),stored=JSON.parse(readFileSync(storedPath,"utf8"));
 const [ids,fields]=specs[dataset];const report=reconcile(source,stored,ids,fields);console.log(JSON.stringify(report,null,2));if(report.missing.length||report.discrepancies.length)process.exitCode=1;
}
