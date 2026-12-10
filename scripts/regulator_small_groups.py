"""Read-only official group observations, no automatic authorization claims."""
import json,re,os,time
from regulator_direct_check import fetch,HOSTS
HOSTS.update({"licensees.cma.or.ke","www.mfsa.mt","eservices.mas.gov.sg","fsaseychelles.sc","register.fca.org.uk","www.fca.org.uk"})
def emit(label,url,terms):
 d,t=fetch(url)
 excerpts={}
 for term in terms:
  m=re.search(re.escape(term),t,re.I)
  if m:excerpts[term]=t[max(0,m.start()-25):m.start()+min(len(t)-m.start(),650)]
 print(json.dumps(dict(group=label,observation=d,excerpts=excerpts),ensure_ascii=False),flush=True)
 time.sleep(.4)
if __name__=="__main__":
 if os.environ.get("FX_REGULATOR_LIVE_CHECK")!="1":raise SystemExit("Explicit review required")
 emit("CMA-index","https://licensees.cma.or.ke/",["NON-DEALING ONLINE FOREIGN EXCHANGE BROKER","DEALING ONLINE FOREIGN EXCHANGE BROKER"])
 emit("CMA-list","https://licensees.cma.or.ke/licenses/5/",["ANZO CAPITAL LIMITED","EGM Securities Limited","Windsor Markets Kenya Limited"])
 for name,n in [("ANZO CAPITAL LIMITED","219"),("EGM Securities Limited","107"),("Windsor Markets Kenya Limited","156")]:
  emit("CMA-exact-"+n,"https://licensees.cma.or.ke/licenses/5/?q="+n,[name,n])
 emit("DFSA-withdrawal","https://www.dfsa.ae/alerts/clarification-regulatory-status-mex-australia-pty-ltd",["MEX Australia PTY LTD has voluntarily withdrawn","no longer authorised","2022"])
 emit("DFSA-list-MEX","https://www.dfsa.ae/public-register/firms?keywords=MEX+Australia",["MEX Australia","Withdrawn Firms"])
 emit("MFSA-restriction","https://www.mfsa.mt/publication/regulatory-action-against-trive-financial-services-europe-limited-the-company/",["24 September 2026","Trive Financial Services Europe Limited","new clients","onboarding","restriction"])
 for slug,path,name in [
 ("interactive-brokers","230005-INTERACTIVE-BROKERS-SINGAPORE-PTE-LTD","INTERACTIVE BROKERS SINGAPORE PTE. LTD."),
 ("oanda","1792-OANDA-Asia-Pacific-Pte-Ltd","OANDA ASIA PACIFIC PTE. LTD."),
 ("phillip-nova","387-PHILLIP-NOVA-PTE-LTD","PHILLIP NOVA PTE. LTD."),
 ("saxo","1553-SAXO-CAPITAL-MARKETS-PTE-LTD","SAXO CAPITAL MARKETS PTE. LTD.")]:
  emit("MAS-"+slug,"https://eservices.mas.gov.sg/fid/institution/detail/"+path,[name,"Capital Markets Services Licensee","Dealing In Capital Markets Products","Leveraged Foreign Exchange Trading","Licence Number","Exempt Financial Adviser"])
 emit("FSA-Seychelles","https://fsaseychelles.sc/regulated-entities/capital-markets",["FBS Trading","Moneta Markets Ltd","PU Prime Limited","Trademax Global Markets","Securities Dealer"])
