import {it,expect} from "vitest";
import {parseBocRate,parseEurostatHicp} from "../../src/lib/data/international-economic-series";
const now=new Date("2026-12-09T13:00:00Z");
const boc=(observations:unknown[])=>JSON.stringify({seriesDetail:{V39079:{label:"Target for the overnight rate"}},observations});
it("validates BoC observations and preserves exact dates",()=>{
 expect(parseBocRate(boc([{d:"2026-12-08",V39079:{v:"2.25"}}]),now).rows).toEqual([{period:"2026-12-08",value:2.25,status:null}]);
 expect(()=>parseBocRate(boc([{d:"2026-12-10",V39079:{v:"2.25"}}]),now)).toThrow();
});
const cat=(index:Record<string,number>)=>({category:{index}});
const euro={id:["freq","unit","coicop18","geo","time"],size:[1,1,1,1,2],dimension:{freq:cat({M:0}),unit:cat({RCH_A:0}),coicop18:cat({TOTAL:0}),geo:cat({EA21:0}),time:cat({"2026-10":0,"2026-11":1})},value:{"0":2.1},status:{"0":"p"}};
it("preserves Eurostat missing observations and provisional status",()=>{
 expect(parseEurostatHicp(JSON.stringify(euro),now).rows).toEqual([{period:"2026-10",value:2.1,status:"p"}]);
 expect(()=>parseEurostatHicp(JSON.stringify({...euro,dimension:{...euro.dimension,geo:cat({EA20:0})}}),now)).toThrow();
});
