import "server-only";
import {cache} from "react";
import {createSupabasePublic} from "@/lib/supabase/server";
import {rateSnapshots,crossRate,crossChange,type Rate} from "@/lib/data/market-metrics";
import {listBrokers,listVerifiedLicenseRecords} from "@/lib/data/brokers";
export const homeMarketData=cache(async()=>{
 const db=createSupabasePublic();
 const [result,allBrokers,licenses]=await Promise.all([
 db?db.from("fx_reference_rates").select("currency,period,units_per_eur").in("currency",["AUD","CAD","CHF","GBP","JPY","NZD","USD"]).order("period",{ascending:false}).limit(350):Promise.resolve({data:[]}),
 listBrokers(),listVerifiedLicenseRecords()]);
 const snapshots=rateSnapshots((result.data??[]) as Rate[]);const [current,previous]=snapshots;
 const pairs=[["EUR","USD"],["GBP","USD"],["USD","JPY"],["AUD","USD"],["USD","CAD"],["USD","CHF"],["NZD","USD"]];
 const rates=pairs.map(([base,quote])=>({symbol:base+"/"+quote,value:current?crossRate(current,base,quote):null,change:current&&previous?crossChange(current,previous,base,quote):null,digits:quote==="JPY"?3:5}));
 const brokers=allBrokers.filter(b=>!b.is_sample);const checked=new Set(licenses.map(r=>r.broker_id));
 return {snapshots,current,rates,brokers,checked,licenses};
});
