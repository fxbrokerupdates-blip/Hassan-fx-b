// Official BLS Employment Situation summary. Exact release date and reference
// period must both match. Never derive a release value from revised time series.
export const BLS_EMPLOYMENT_SUMMARY="https://www.bls.gov/news.release/empsit.nr0.htm";
const months=["January","February","March","April","May","June","July","August","September","October","November","December"];
const numeric="[+-]?(?:\\d{1,3}(?:,\\d{3})+|\\d+)";
export function parseEmploymentRelease(html:string,releaseDate:string,reference:string){
 if(html.length>2_000_000||!/^\d{4}-\d{2}-\d{2}$/.test(releaseDate)||!/^\d{4}-(0[1-9]|1[0-2])$/.test(reference))throw Error("Invalid release identity");
 const pre=html.match(/<pre\b[^>]*>([\s\S]*?)<\/pre>/i)?.[1];
 if(!pre)throw Error("BLS release text not found");
 const text=pre.replace(/<[^>]*>/g," ").replace(/&nbsp;|&#160;/gi," ").replace(/&minus;|&#8722;/gi,"-").replace(/&ndash;|&mdash;|&#8211;|&#8212;/gi,"-").replace(/[−–—]/g,"-").replace(/\s+/g," ").trim();
 const [year,month]=reference.split("-"),label=months[Number(month)-1],d=new Date(releaseDate+"T00:00:00Z");
 if(!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==releaseDate)throw Error("Invalid release date");
 const dateLabel=months[d.getUTCMonth()]+" "+d.getUTCDate()+", "+d.getUTCFullYear();
 const header=text.split(/THE EMPLOYMENT SITUATION/i)[0];
 if(!header.includes(dateLabel)||!new RegExp("THE EMPLOYMENT SITUATION\\s*-\\s*"+label+" "+year,"i").test(text))throw Error("Release date or reporting period mismatch");
 const lead=text.match(/Total nonfarm payroll employment[^.]{1,350}/i)?.[0];
 if(!lead)throw Error("Payroll headline missing");
 const paren=lead.match(new RegExp("\\(("+numeric+")\\)"));
 const directional=lead.match(new RegExp("(rose|increased|declined|decreased|fell|edged up|edged down) by ("+numeric+")","i"));
 let actual:number;
 if(paren)actual=Number(paren[1].replaceAll(",",""));
 else if(directional){actual=Number(directional[2].replaceAll(",",""));if(/declined|decreased|fell|down/i.test(directional[1]))actual=-Math.abs(actual);}
 else throw Error("Unsupported payroll headline");
 if(!Number.isSafeInteger(actual)||Math.abs(actual)>10000000)throw Error("Invalid payroll result");
 const previousMonth=months[(Number(month)+10)%12];
 const revision=text.match(new RegExp("(?:change for|change in total nonfarm payroll employment for) "+previousMonth+" was revised (?:up|down) by "+numeric+", from ("+numeric+") to ("+numeric+")","i"));
 const previous=revision?Number(revision[1].replaceAll(",","")):null,revisedPrevious=revision?Number(revision[2].replaceAll(",","")):null;
 if(revision&&(!Number.isSafeInteger(previous)||!Number.isSafeInteger(revisedPrevious)))throw Error("Invalid revision");
 const source="https://www.bls.gov/news.release/archives/empsit_"+releaseDate.slice(5,7)+releaseDate.slice(8,10)+releaseDate.slice(0,4)+".htm";
 // Extract the explicitly reported headline unemployment rate only.
 const unemploymentMatch= text.match(/\bunemployment rate (?:changed little|was unchanged|was little changed|was|edged up|edged down|rose|fell|increased|decreased)(?: in [A-Za-z]+)?(?: at| to)? (\d{1,2}\.\d) percent/i);
 const unemployment=unemploymentMatch?Number(unemploymentMatch[1]):null;
 return {reference,releaseDate,actual,previous,revisedPrevious,source,unemployment:unemployment!==null&&unemployment<=100?unemployment:null};
}
