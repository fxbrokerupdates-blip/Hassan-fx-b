/** Only eligible, published, explicitly broker-linked source excerpts may auto-notify. */
export type BrokerAlertSource={id:string;name:string;feed_url:string;source_type:string;broker_id:string|null;enabled:boolean;trusted:boolean;collection_permitted:boolean;auto_publish:boolean;news_type:string};
export type BrokerAlertArticle={id:string;slug:string;title:string;summary:string|null;broker_id:string|null;source_id:string|null;status:string;news_type:string;is_sample:boolean;content_origin:string;needs_review_reason:string|null;published_at:string|null;original_published_at:string|null;original_url:string|null};
export function brokerAlertCandidate(article:BrokerAlertArticle,source:BrokerAlertSource,activeBrokers:ReadonlySet<string>,now=new Date()){
 const validId=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
 if(!validId.test(article.id)||!article.broker_id||!validId.test(article.broker_id)||!activeBrokers.has(article.broker_id))return null;
 if(article.source_id!==source.id||source.broker_id!==article.broker_id||!source.enabled||!source.trusted||!source.collection_permitted||!source.auto_publish||source.news_type!=="broker"||!["broker_rss","broker_press"].includes(source.source_type))return null;
 if(article.status!=="published"||article.news_type!=="broker"||article.is_sample!==false||article.content_origin!=="source_excerpt"||article.needs_review_reason!==null||!article.title.trim()||!article.slug.match(/^[a-z0-9][a-z0-9-]*$/))return null;
 const time=now.getTime(),published=Date.parse(article.published_at??""),original=Date.parse(article.original_published_at??"");
 if(!Number.isFinite(time)||!Number.isFinite(published)||!Number.isFinite(original)||original>published||published>time||time-published>86400000||time-original>72*3600000)return null;
 try{const url=new URL(article.original_url??"");const feed=new URL(source.feed_url);if(url.protocol!=="https:"||feed.protocol!=="https:"||url.username||url.password||feed.username||feed.password||!url.hostname||url.hostname.replace(/^www\./,"")!==feed.hostname.replace(/^www\./,""))return null;}catch{return null;}
 return {dedupe_key:"article:"+article.id,title:article.title.slice(0,160),body:article.summary?.slice(0,300)??null,link:"/news/"+article.slug,category:"followed_broker",audience:{type:"broker_followers",broker_id:article.broker_id},channels:["in_app"],status:"draft"};
}
