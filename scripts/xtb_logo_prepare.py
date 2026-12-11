"""Review XTB's explicitly downloadable press logo resources. No automatic mapping."""
import urllib.request,urllib.parse,io,zipfile,json,hashlib,base64,re
from html.parser import HTMLParser
from PIL import Image
page="https://www.xtb.com/en/lp/press-office-images"
class Links(HTMLParser):
 def __init__(self):super().__init__();self.links=[];self.current=None
 def handle_starttag(self,tag,attrs):
  if tag=="a" and dict(attrs).get("href"):self.current=[dict(attrs)["href"],""]
 def handle_data(self,data):
  if self.current:self.current[1]+=data
 def handle_endtag(self,tag):
  if tag=="a" and self.current:self.links.append(self.current);self.current=None
def fetch(url,limit,hosts):
 with urllib.request.urlopen(urllib.request.Request(url,headers={"User-Agent":"FX Broker Updates editorial media review"}),timeout=20) as resp:
  assert urllib.parse.urlsplit(resp.url).scheme=="https" and urllib.parse.urlsplit(resp.url).hostname in hosts
  data=resp.read(limit+1);assert len(data)<=limit
  return resp.url,data
final,html=fetch(page,8*1024*1024,{"www.xtb.com"})
p=Links();p.feed(html.decode("utf-8",errors="replace"))
links=[(urllib.parse.urljoin(final,a),b.strip()) for a,b in p.links if re.search(r"logo|logotyp",a+" "+b,re.I)]
print("XTB_PRESS_LINKS",json.dumps(links[:40]),flush=True)
# Select explicit non-inverted color logo download only. Do not use a website header.
candidates=[(url,label) for url,label in links if re.search(r"logo\s*[-–]?\s*colou?r\b",label,re.I) and not re.search("invert",label,re.I)]
if len(candidates)!=1:
 print("XTB_REVIEW_REQUIRED",len(candidates),flush=True);raise SystemExit(0)
url,label=candidates[0]
host=urllib.parse.urlsplit(url).hostname
if not host or not (host=="xtb.com" or host.endswith(".xtb.com") or host=="xtb.scdn5.secure.raxcdn.com"):
 print("XTB_REVIEW_REQUIRED","unreviewed CDN "+str(host),flush=True);raise SystemExit(0)
final,data=fetch(url,8*1024*1024,{host})
files=[]
if zipfile.is_zipfile(io.BytesIO(data)):
 with zipfile.ZipFile(io.BytesIO(data)) as z:
  assert len(z.infolist())<=100 and sum(i.file_size for i in z.infolist())<=24*1024*1024
  for x in z.infolist():
   if "__MACOSX" in x.filename or x.filename.startswith("."):continue
   if x.filename.lower().endswith((".png",".jpg",".jpeg")) and x.file_size<=4*1024*1024:
    files.append((x.filename,z.read(x)))
else:files=[(urllib.parse.urlsplit(final).path.split("/")[-1],data)]
for name,raw in files:
 try:
  with Image.open(io.BytesIO(raw)) as im:im.verify()
  with Image.open(io.BytesIO(raw)) as im:
   if im.format not in ("PNG","JPEG") or im.width*im.height>12_000_000:continue
   im=im.convert("RGBA");im.thumbnail((400,240),Image.Resampling.LANCZOS)
   out=io.BytesIO();im.save(out,format="PNG");png=out.getvalue()
   print("XTB_ASSET",json.dumps({"url":final,"member":name,"label":label,"sourceSha256":hashlib.sha256(raw).hexdigest(),"width":im.width,"height":im.height,"sha256":hashlib.sha256(png).hexdigest(),"png":base64.b64encode(png).decode()}),flush=True)
 except (OSError,ValueError):continue
