"""Build local WebP reference photos only from the reviewed rights manifest."""
import hashlib, io, json, pathlib, re, time, urllib.parse, urllib.request, urllib.error
from PIL import Image, ImageOps
from news_bulk_discovery import robots_rules

ROOT=pathlib.Path(__file__).resolve().parents[1]
OUT=ROOT/"pages/images/editorial"
MAX_BYTES=16_000_000
Image.MAX_IMAGE_PIXELS=110_000_000
AGENT="FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)"

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None
OPENER=urllib.request.build_opener(NoRedirect())
def fetch(url, limit):
    p=urllib.parse.urlsplit(url)
    if p.scheme!="https" or p.hostname!="upload.wikimedia.org" or p.username or p.password or p.port not in (None,443):
        raise ValueError("Unapproved image host")
    with OPENER.open(urllib.request.Request(url,headers={"User-Agent":AGENT}),timeout=30) as r:
        if r.status!=200: raise ValueError("HTTP "+str(r.status))
        data=r.read(limit+1)
        if len(data)>limit: raise ValueError("Oversize response")
        return data
def main():
    manifest=json.loads((OUT/"rights-manifest.json").read_text())
    try:
        robots=fetch("https://upload.wikimedia.org/robots.txt",1_000_000).decode("utf-8","replace")
    except urllib.error.HTTPError as e:
        if e.code!=404: raise
        robots=""
    results=[]
    for row in manifest["images"]:
        ident=row["id"]; name=row["file"]
        if not re.fullmatch(r"[a-z0-9-]+",ident) or "/" in name or row["license"] not in {"CC0-1.0","CC-BY-2.0","CC-BY-4.0","CC-BY-SA-3.0","CC-BY-SA-4.0","CC-BY-SA-2.0","OGL-3.0"}:
            raise ValueError("Unreviewed manifest entry")
        if not all(row.get(k) for k in ("creator","source_url","license_url","modifications","disclosure")): raise ValueError("Missing rights evidence")
        h=hashlib.md5(name.encode("utf-8")).hexdigest()
        original_url="https://upload.wikimedia.org/wikipedia/commons/"+h[0]+"/"+h[:2]+"/"+urllib.parse.quote(name,safe="")
        url="https://upload.wikimedia.org/wikipedia/commons/thumb/"+h[0]+"/"+h[:2]+"/"+urllib.parse.quote(name,safe="")+"/960px-"+urllib.parse.quote(name,safe="")
        print("Fetching reviewed reference thumbnail:",ident,flush=True)
        if not robots_rules(robots,url): raise ValueError("Robots restriction: "+ident)
        raw=fetch(url,MAX_BYTES)
        with Image.open(io.BytesIO(raw)) as im:
            if im.format not in ("JPEG","PNG"): raise ValueError("Unexpected image format")
            im=ImageOps.exif_transpose(im).convert("RGB")
            variants=[]
            for width in row["widths"]:
                if width not in (360,960,1536): raise ValueError("Unexpected width")
                copy=im.copy()
                copy.thumbnail((width,10000),Image.Resampling.LANCZOS)
                dest=OUT/(ident+"-"+str(width)+".webp")
                copy.save(dest,"WEBP",quality=82,method=6)
                with Image.open(dest) as check:
                    assert check.format=="WEBP" and check.width>0 and check.width<=width
                variants.append({"file":dest.name,"width":copy.width,"height":copy.height,"bytes":dest.stat().st_size,"sha256":hashlib.sha256(dest.read_bytes()).hexdigest()})
        results.append({"id":ident,"original_url":original_url,"input_url":url,"input_sha256":hashlib.sha256(raw).hexdigest(),"variants":variants})
        time.sleep(2)
    (OUT/"asset-manifest.json").write_text(json.dumps({"version":1,"assets":results},indent=2)+"\n")
    print("Verified WebP variants:",sum(len(x["variants"]) for x in results))
if __name__=="__main__": main()
