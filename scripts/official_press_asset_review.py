"""Fetch publisher-provided press resources, not header screenshots.
No automatic logo selection, publication, or profile approval.
"""
import io, json, zipfile, hashlib, urllib.request, urllib.parse
from html.parser import HTMLParser

class Links(HTMLParser):
 def __init__(self): super().__init__(); self.links=[]
 def handle_starttag(self,tag,attrs):
  a=dict(attrs)
  if tag=="a" and a.get("href"):
   self.links.append(a["href"])

def fetch(url, limit):
 req=urllib.request.Request(url,headers={"User-Agent":"FX Broker Updates editorial source review (public press resource)"})
 with urllib.request.urlopen(req,timeout=20) as response:
  if urllib.parse.urlsplit(response.url).scheme!="https": raise ValueError("HTTPS required")
  data=response.read(limit+1)
  if len(data)>limit: raise ValueError("Resource exceeds review bound")
  return response.url, data

# Only this exact publisher-authorized download is eligible for image-byte inspection.
url="https://cdn-storage.saxobank.com/en/logo/Logo.zip"
try:
 final,data=fetch(url,32*1024*1024)
 if urllib.parse.urlsplit(final).hostname!="cdn-storage.saxobank.com": raise ValueError("Unexpected archive host")
 with zipfile.ZipFile(io.BytesIO(data)) as z:
  names=z.infolist()
  if len(names)>300 or sum(x.file_size for x in names)>100*1024*1024: raise ValueError("Archive expansion limit")
  print("PRESS_ARCHIVE",json.dumps({"slug":"saxo","url":final,"sha256":hashlib.sha256(data).hexdigest(),"entries":[{"name":x.filename,"bytes":x.file_size} for x in names if not x.is_dir()]}),flush=True)
  # Decode and inspect raster candidates only, preserving exact supplied bytes.
  from PIL import Image
  for x in names:
   if not x.filename.lower().endswith(".png") or x.file_size>100000 or x.file_size<100:continue
   raw=z.read(x)
   with Image.open(io.BytesIO(raw)) as im:
    im.verify()
   with Image.open(io.BytesIO(raw)) as im:
    if im.format!="PNG" or not (40<=im.width<=2000 and 10<=im.height<=1000):continue
    import base64
    print("PRESS_RASTER",json.dumps({"slug":"saxo","member":x.filename,"width":im.width,"height":im.height,"sha256":hashlib.sha256(raw).hexdigest(),"png":base64.b64encode(raw).decode()}),flush=True)
except Exception as e:
 print("PRESS_UNAVAILABLE",json.dumps({"slug":"saxo","reason":type(e).__name__,"detail":str(e)[:180]}),flush=True)
# Publisher media links only; no generic website image scraping or screenshot substitution.
for slug,url in [("exness","https://www.exness.com/exness-in-the-media/"),("xtb","https://www.xtb.com/en/press-office"),("trading-212","https://www.trading212.com/press")]:
 try:
  final,raw=fetch(url,8*1024*1024)
  if urllib.parse.urlsplit(final).hostname!=urllib.parse.urlsplit(url).hostname:raise ValueError("Unexpected publisher host")
  p=Links();p.feed(raw.decode("utf-8",errors="replace"))
  links=sorted(set(urllib.parse.urljoin(final,x) for x in p.links if any(k in x.lower() for k in ["press-kit","presskit","media-kit","mediakit","logo","brand","press_kit",".zip","brandfolder"])))
  print("PRESS_LINKS",json.dumps({"slug":slug,"page":final,"links":links[:40]}),flush=True)
 except Exception as e:print("PRESS_UNAVAILABLE",json.dumps({"slug":slug,"reason":type(e).__name__,"detail":str(e)[:180]}),flush=True)
