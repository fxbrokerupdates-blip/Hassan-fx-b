import {describe,it,expect} from "vitest";
import {eligibleDraftInput,selectNewsDrafts,safeDraftBody,type DraftArticle,type DraftSource} from "../../src/lib/news/ai-draft-policy";
const now=new Date("2026-12-02T12:00:00Z");
const source:DraftSource={id:"s1",name:"Source one",feed_url:"https://www.federalreserve.gov/feeds/press_all.xml",broker_id:null,enabled:true,trusted:true,collection_permitted:true,ai_derivatives_permitted:true};
const article:DraftArticle={id:"a1",title:"Official release",summary:"A source fact.",source_id:"s1",broker_id:null,news_type:"trading",market:"gold",status:"published",content_origin:"source_excerpt",is_sample:false,needs_review_reason:null,original_url:"https://www.federalreserve.gov/newsevents/pressreleases/example.htm",original_published_at:"2026-12-02T09:00:00Z",published_at:"2026-12-02T10:00:00Z"};
describe("AI news draft permission and selection",()=>{
 it("requires explicit derivative and collection rights, a published non-sample excerpt and recent sourced date",()=>{
  expect(eligibleDraftInput(article,source,now)).toBe(true);
  for(const feed_url of ["https://other.com/feed","https://localhost/feed","http://www.federalreserve.gov/feed","https://www.federalreserve.gov:443/feed"])expect(eligibleDraftInput(article,{...source,feed_url},now)).toBe(false);
  expect(eligibleDraftInput({...article,original_url:"https://federalreserve.gov/press/a"},source,now)).toBe(true);
  for(const patch of [{enabled:false},{trusted:false},{collection_permitted:false},{ai_derivatives_permitted:false}])expect(eligibleDraftInput(article,{...source,...patch},now)).toBe(false);
  for(const patch of [{status:"pending_review"},{is_sample:true},{content_origin:"ai_assisted"},{original_url:"https://example.com/a"},{original_published_at:"2026-11-28T00:00:00Z"},{published_at:"2026-12-03T00:00:00Z"},{summary:null},{source_id:"other"},{needs_review_reason:"manual review"},{original_url:"https://unrelated.com/news"},{original_url:"https://www.federalreserve.gov:443/news"},{original_url:"https://www.federalreserve.gov.evil.com/news"}])expect(eligibleDraftInput({...article,...patch},source,now)).toBe(false);
 });
 it("requires two distinct sources for a market draft and honors disabled flags",()=>{
  const first={article,source},duplicate={article:{...article,id:"a2",source_id:"s2"},source:{...source,id:"s2",feed_url:"https://federalreserve.gov/another.xml"}},second={article:{...article,id:"a3",source_id:"s3",original_url:"https://www.ecb.europa.eu/press/release.html"},source:{...source,id:"s3",feed_url:"https://www.ecb.europa.eu/rss/press.html"}};
  expect(selectNewsDrafts([first,duplicate],new Set(),now,{market:true,broker:false}).market).toEqual([]);
  expect(selectNewsDrafts([first,{...second,source:{...second.source,broker_id:"b1"}}],new Set(),now,{market:true,broker:false}).market).toEqual([]);
  expect(selectNewsDrafts([first,first],new Set(),now,{market:true,broker:false}).market).toEqual([]);
  expect(selectNewsDrafts([first,second],new Set(),now,{market:true,broker:false}).market).toEqual([first,second]);
  expect(selectNewsDrafts([first,second],new Set(),now,{market:false,broker:false})).toEqual({market:[],broker:[]});
 });
 it("requires exact active broker and one source excerpt per broker",()=>{
  const mapped={article:{...article,news_type:"broker",broker_id:"b1"},source:{...source,broker_id:"b1"}};
  expect(selectNewsDrafts([mapped,mapped],new Set(["b1"]),now,{market:false,broker:true}).broker).toEqual([mapped]);
  expect(selectNewsDrafts([mapped],new Set(),now,{market:false,broker:true}).broker).toEqual([]);
  expect(selectNewsDrafts([{...mapped,source}],new Set(["b1"]),now,{market:false,broker:true}).broker).toEqual([]);
 });
 it("rejects provider-generated source links, raw HTML and empty or oversized drafts",()=>{
  const valid="This is a sufficiently long editorial draft for review.";
  expect(safeDraftBody(valid)).toBe(valid);
  for(const body of ["",valid+" https://invented.invalid",valid+" www.fake.invalid",valid+" <script>x</script>","x".repeat(8001)])expect(safeDraftBody(body)).toBeNull();
 });
});
