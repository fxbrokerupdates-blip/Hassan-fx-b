import { describe, expect, it } from "vitest";
import { isCurrentPromotion, isPublicOfferEvidence, uniqueCurrentPromotions } from "../../src/lib/data/broker-promotion-rules";
const now = Date.parse("2026-11-25T12:00:00Z");
const valid = {status:"active",is_verified:true,starts_at:"2026-11-24T00:00:00Z",ends_at:"2026-11-26T00:00:00Z",source_url:"https://www.fca.org.uk/fixture-offer",terms_url:"https://www.fca.org.uk/fixture-terms",legal_entity:"Fixture entity",eligible_regions:"Fixture jurisdiction",public_listing_permitted:true,checked_at:"2026-11-24T12:00:00Z"};
describe("public broker promotions",()=>{
  it("shows a sourced, checked and current offer",()=>expect(isCurrentPromotion(valid,now)).toBe(true));
  it("hides expired and future offers",()=>{
    expect(isCurrentPromotion({...valid,ends_at:"2026-11-25T12:00:00Z"},now)).toBe(false);
    expect(isCurrentPromotion({...valid,starts_at:"2026-11-26T00:00:00Z"},now)).toBe(false);
  });
  it("hides missing dates, draft and unverified records",()=>{
    expect(isCurrentPromotion({...valid,ends_at:null},now)).toBe(false);
    expect(isCurrentPromotion({...valid,status:"draft"},now)).toBe(false);
    expect(isCurrentPromotion({...valid,is_verified:false},now)).toBe(false);
  });
  it("requires explicit offering entity, scope, public listing rights and dated source check",()=>{
    for(const patch of [{legal_entity:null},{eligible_regions:" "},{public_listing_permitted:false},{checked_at:null},{checked_at:"2026-11-26T00:00:00Z"},{checked_at:"invalid"}]) expect(isCurrentPromotion({...valid,...patch},now)).toBe(false);
  });
  it("requires safe HTTPS evidence and terms",()=>{
    expect(isCurrentPromotion({...valid,source_url:null},now)).toBe(false);
    expect(isCurrentPromotion({...valid,terms_url:"javascript:alert(1)"},now)).toBe(false);
    expect(isCurrentPromotion({...valid,source_url:"https://user:pass@example.com"},now)).toBe(false);
    for(const url of ["https://example.com/offer","https://example.org./terms","https://fixture.test.invalid/offer","https://127.0.0.1/","https://[::1]/","https://localhost/"]) expect(isCurrentPromotion({...valid,source_url:url},now)).toBe(false);
  });
});

describe("shared public-offer URL contract",()=>{
  it("accepts normal public HTTPS links",()=>{
    for(const url of ["https://broker.co.uk/terms","https://WWW.BROKER.COM/path?x=1#terms","https://sub.broker.com","https://broker.com/a%20b"])expect(isPublicOfferEvidence(url)).toBe(true);
  });
  it("rejects credentials, explicit ports, malformed domains, placeholders and private addresses",()=>{
    for(const url of [null,"","https://user@broker.com/","https://broker.com:443/","https://broker.com./","https://-broker.com/","https://broker-.com/","https://example.com/","https://a.example.net/","https://localhost/","https://foo.internal/","https://127.0.0.1/","https://0x7f000001/","https://[::1]/","https://broker.com\\evil","https://broker.com/a b","https://broker.com/\n","http://broker.com/"])expect(isPublicOfferEvidence(url)).toBe(false);
  });
});

it("suppresses duplicate current offers without merging entities, jurisdictions or brokers",()=>{
 const a={...valid,id:"a",title:"Welcome offer",broker_id:"broker-one"};
 const duplicate={...a,id:"b",title:" welcome  OFFER ",checked_at:"2026-11-25T00:00:00Z"};
 const scoped={...a,id:"c",eligible_regions:"Another jurisdiction"};
 const entity={...a,id:"d",legal_entity:"Another entity"};
 const broker={...a,id:"e",broker_id:"broker-two"};
 const expired={...a,id:"f",ends_at:"2026-11-25T00:00:00Z"};
 expect(uniqueCurrentPromotions([a,duplicate,scoped,entity,broker,expired],now).map(x=>x.id)).toEqual(["b","c","d","e"]);
});
