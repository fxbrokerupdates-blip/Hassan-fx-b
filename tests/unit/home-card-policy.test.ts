import {describe,expect,it} from "vitest";
import {safePartnerDestination,safeCardImage,validateHomepageCards} from "@/lib/home-card-policy";
describe("homepage card policy",()=>{
  it("rejects unsafe destinations and known placeholders",()=>{
    for(const url of ["javascript:alert(1)","data:text/html,x","https://user:pass@site.org/","http://site.org/","https://example.com/path","https://www.facebook.com/","https://linkedin.com","https://phase1.test.invalid/facebook","https://site.org\\evil"]) expect(safePartnerDestination(url,false)).toBe(false);
    expect(safePartnerDestination("https://www.facebook.com/real-page",false)).toBe(true);
    expect(safePartnerDestination("https://phase1.test.invalid/facebook",true)).toBe(true);
  });
  it("only accepts local artwork or configured public storage",()=>{
    expect(safeCardImage("/images/dott-plus.png")).toBe(true);
    expect(safeCardImage("/images/../private")).toBe(false);
    expect(safeCardImage("https://other.org/p.png","https://project.supabase.co")).toBe(false);
    expect(safeCardImage("https://project.supabase.co/storage/v1/object/public/media/logo.png","https://project.supabase.co")).toBe(true);
  });
  it("allows legacy disabled placeholders for restoration and rejects unsafe edits or duplicate cards",()=>{
    const card={key:"facebook",title:"Facebook",description:"Updates",href:"https://www.facebook.com/"};
    expect(validateHomepageCards("social_cards",{cards:[card]})).toBeNull();
    expect(validateHomepageCards("social_cards",{cards:[{...card,href:"data:text/html,x"}]})).not.toBeNull();
    expect(validateHomepageCards("social_cards",{cards:[card,card]})).not.toBeNull();
    expect(validateHomepageCards("daily_tools",{cards:[{key:"banner",title_line1:"Daily",title_line2:"Prompts",description:"Prompts",href:"/admin"}]})).not.toBeNull();
  });
});
