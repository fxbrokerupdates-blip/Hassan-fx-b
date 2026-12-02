import {isHttpsEvidence} from "../data/broker-promotion-rules";

export type DraftSource={id:string;name:string;broker_id:string|null;enabled:boolean;trusted:boolean;collection_permitted:boolean;ai_derivatives_permitted:boolean};
export type DraftArticle={id:string;title:string;summary:string|null;source_id:string|null;broker_id:string|null;news_type:string;market:string|null;status:string;content_origin:string;is_sample:boolean;original_url:string|null;original_published_at:string|null;published_at:string|null};
export type DraftInput={article:DraftArticle;source:DraftSource};
export function eligibleDraftInput(article:DraftArticle,source:DraftSource,now:Date):boolean{
 if(article.source_id!==source.id||!source.enabled||!source.trusted||!source.collection_permitted||!source.ai_derivatives_permitted)return false;
 if(article.is_sample!==false||article.status!=="published"||article.content_origin!=="source_excerpt"||!article.title.trim()||!article.summary?.trim()||!source.name.trim()||!isHttpsEvidence(article.original_url))return false;
 const original=Date.parse(article.original_published_at??""),published=Date.parse(article.published_at??""),t=now.getTime();
 return Number.isFinite(original)&&Number.isFinite(published)&&Number.isFinite(t)&&original<=published&&published<=t&&t-original<=48*3600000;
}
export function selectNewsDrafts(inputs:DraftInput[],activeBrokers:ReadonlySet<string>,now:Date,flags:{market:boolean;broker:boolean}){
 const eligible=inputs.filter(x=>eligibleDraftInput(x.article,x.source,now));
 const distinct=new Map<string,DraftInput>();
 for(const x of eligible)if(x.article.news_type==="trading"&&!distinct.has(x.source.id))distinct.set(x.source.id,x);
 const market=flags.market&&distinct.size>=2?[...distinct.values()].slice(0,4):[];
 const broker:DraftInput[]=[];const seen=new Set<string>();
 for(const x of eligible){
  const b=x.article.broker_id;
  if(!flags.broker||broker.length>=2||x.article.news_type!=="broker"||!b||x.source.broker_id!==b||!activeBrokers.has(b)||seen.has(b))continue;
  seen.add(b);broker.push(x);
 }
 return {market,broker};
}
export function safeDraftBody(value:string):string|null{
 const body=value.trim();
 // No provider-generated source URLs or raw HTML; only our verified links are appended.
 if(body.length<40||body.length>8000||/https?:\/\/|www\.|<[^>]+>/i.test(body))return null;
 return body;
}
