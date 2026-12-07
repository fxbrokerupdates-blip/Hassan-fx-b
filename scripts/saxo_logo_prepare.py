"""Prepare a single verified publisher digital-use logo. No automatic approval."""
import urllib.request,urllib.parse,io,zipfile,hashlib,base64,json,subprocess,tempfile,pathlib,re
import xml.etree.ElementTree as ET
from PIL import Image
url="https://cdn-storage.saxobank.com/en/logo/Logo.zip"
member="Logo/Logo/Digital use/Cropped/SAXO_be_invested__saxo_blue_logo_rgb.svg"
req=urllib.request.Request(url,headers={"User-Agent":"FX Broker Updates editorial source review"})
with urllib.request.urlopen(req,timeout=30) as resp:
 assert urllib.parse.urlsplit(resp.url).hostname=="cdn-storage.saxobank.com"
 raw=resp.read(32*1024*1024+1)
assert len(raw)<=32*1024*1024
archive_hash=hashlib.sha256(raw).hexdigest()
assert archive_hash=="4dbfebcd813dfd75c6c54eb436ce6956ddc937606e81a15d62574e92d21f7c98","Press archive changed; manual re-review required"
with zipfile.ZipFile(io.BytesIO(raw)) as z:
 assert z.getinfo(member).file_size<=20000
 svg=z.read(member)
assert b"<!DOCTYPE" not in svg.upper() and b"<!ENTITY" not in svg.upper()
root=ET.fromstring(svg)
for el in root.iter():
 tag=el.tag.split("}")[-1]
 assert tag in {"svg","g","path","rect","polygon","polyline","line","circle","ellipse","defs","style","title","desc","clipPath"},tag
 for key,val in el.attrib.items():
  assert not key.split("}")[-1].lower().startswith("on")
  assert key.split("}")[-1] not in ("href","src")
  assert not re.search(r"url\s*\(\s*[^#]",val,re.I)
 if tag=="style":assert not re.search(r"@import|url\s*\(\s*[^#]",el.text or "",re.I)
with tempfile.TemporaryDirectory() as d:
 src=pathlib.Path(d)/"logo.svg";dst=pathlib.Path(d)/"logo.png";src.write_bytes(svg)
 subprocess.run(["rsvg-convert","--width","360","--keep-aspect-ratio","--output",str(dst),str(src)],check=True,timeout=10)
 png=dst.read_bytes()
with Image.open(io.BytesIO(png)) as im:im.verify()
with Image.open(io.BytesIO(png)) as im:
 assert im.format=="PNG" and 40<=im.width<=600 and 10<=im.height<=600
 assert im.convert("RGBA").getchannel("A").getbbox()
 print("SAXO_ASSET",json.dumps({"member":member,"archiveSha256":archive_hash,"sourceSha256":hashlib.sha256(svg).hexdigest(),"width":im.width,"height":im.height,"sha256":hashlib.sha256(png).hexdigest(),"png":base64.b64encode(png).decode()}),flush=True)
