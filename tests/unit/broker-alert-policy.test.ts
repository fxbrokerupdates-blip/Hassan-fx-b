import {describe,it,expect} from "vitest";
import {brokerAlertCandidate,type BrokerAlertArticle,type BrokerAlertSource} from "../../src/lib/news/broker-alert-policy";

const broker="00000000-0000-4000-8000-000000000001";
const source:BrokerAlertSource={id:"source",name:"Isolated source",feed_url:"https://example.invalid/feed.xml",source_type:"broker_press",broker_id:broker,enabled:true,trusted:true,collection_permitted:true,auto_publish:true,news_type:"broker"};
const article:BrokerAlertArticle={id:"00000000-0000-4000-8000-000000000002",slug:"isolated-fixture",title:"Isolated fixture",summary:"Synthetic test only",broker_id:broker,source_id:source.id,status:"published",news_type:"broker",is_sample:false,content_origin:"source_excerpt",needs_review_reason:null,published_at:"2026-12-02T05:00:00Z",original_published_at:"2026-12-02T04:00:00Z",original_url:"https://example.invalid/news/fixture"};
const now=new Date("2026-12-02T06:00:00Z"),active=new Set([broker]);
describe("automated broker notice eligibility",()=>{
 it("retains a stable shared manual/automatic dedupe key, broker followers and in-app only delivery",()=>{
  const result=brokerAlertCandidate(article,source,active,now);
  expect(result).toMatchObject({dedupe_key:"article:"+article.id,category:"followed_broker",audience:{type:"broker_followers",broker_id:broker},link:"/news/isolated-fixture",channels:["in_app"],status:"draft"});
 });
 it("rejects draft, sample, unreviewed-risk, unlinked and unsafe source articles",()=>{
  for(const change of [{status:"pending_review"},{is_sample:true},{needs_review_reason:"Review required"},{broker_id:null},{source_id:"other"},{content_origin:"manual"},{original_url:"http://example.invalid/a"},{original_url:"https://foreign.invalid/a"},{slug:"../../admin"}]){
   expect(brokerAlertCandidate({...article,...change},source,active,now)).toBeNull();
  }
  expect(brokerAlertCandidate(article,source,new Set(),now)).toBeNull();
 });
 it("requires explicit broker press/RSS provenance and current source permissions",()=>{
  for(const change of [{trusted:false},{enabled:false},{collection_permitted:false},{auto_publish:false},{broker_id:null},{source_type:"regulator"},{news_type:"trading"}]){
   expect(brokerAlertCandidate(article,{...source,...change},active,now)).toBeNull();
  }
 });
 it("rejects future, invalid or stale article and original publication timestamps",()=>{
  for(const change of [{published_at:"2026-12-03T00:00:00Z"},{published_at:"invalid"},{published_at:"2026-11-30T05:00:00Z",original_published_at:"2026-11-30T04:00:00Z"},{original_published_at:null},{original_published_at:"2026-11-20T00:00:00Z"},{original_published_at:"2026-12-02T05:01:00Z"}]){
   expect(brokerAlertCandidate({...article,...change},source,active,now)).toBeNull();
  }
 });
});
