"""Review only exact logo-labelled assets on publisher media resources."""
import urllib.request,urllib.parse,io,base64,json,hashlib
from html.parser import HTMLParser
from PIL import Image
page="https://www.oanda.com/group/media-resource-centre/"
class Images(HTMLParser):
 def __init__(self):super().__init__();self.items=[]
 def handle_starttag(self,tag,attrs):
  a=dict(attrs)
  if tag=="img" and a.get("alt","").strip().lower()=="oanda logo":self.items.append(a)
def fetch(url,limit,hosts):
 with urllib.request.urlopen(urllib.request.Request(url,headers={"User-Agent":"FX Broker Updates editorial media review"}),timeout=20) as resp:
  assert urllib.parse.urlsplit(resp.url).scheme=="https" and urllib.parse.urlsplit(resp.url).hostname in hosts
  data=resp.read(limit+1);assert len(data)<=limit
  return resp.url,data
final,html=fetch(page,8*1024*1024,{"www.oanda.com"})
p=Images();p.feed(html.decode("utf-8",errors="replace"))
urls=[]
for a in p.items:
 for k in ["src","data-src"]:
  u=urllib.parse.urljoin(final,a.get(k,""))
  if urllib.parse.urlsplit(u).hostname=="storage.googleapis.com" and "/web-content.oanda.com/" in u and u not in urls:urls.append(u)
print("OANDA_MEDIA_LOGOS",json.dumps(urls),flush=True)
for u in urls:
 final,data=fetch(u,2*1024*1024,{"storage.googleapis.com"})
 try:
  with Image.open(io.BytesIO(data)) as im:im.verify()
  with Image.open(io.BytesIO(data)) as im:
   if im.format not in ("PNG","WEBP","JPEG") or not 10<=im.width<=2000 or not 10<=im.height<=1000:continue
   im=im.convert("RGBA");im.thumbnail((400,240),Image.Resampling.LANCZOS)
   out=io.BytesIO();im.save(out,format="PNG");png=out.getvalue()
   print("OANDA_ASSET",json.dumps({"source":final,"sourceSha256":hashlib.sha256(data).hexdigest(),"width":im.width,"height":im.height,"sha256":hashlib.sha256(png).hexdigest(),"png":base64.b64encode(png).decode()}),flush=True)
 except OSError:continue
