"""Read-only current regulator observation. No database writes or verification badges.

Only fixed official public endpoints are contacted. Cached, stale, ambiguous,
blocked and incomplete responses remain unresolved. A matched result is a
review candidate; a human must inspect scope before any status update.
"""
import argparse
import hashlib
import json
import os
import re
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from html.parser import HTMLParser
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler, ProxyHandler

HOSTS = {"www.dfsa.ae", "dfsa.ae", "www.fma.govt.nz", "fma.govt.nz",
         "www.cysec.gov.cy", "cysec.gov.cy"}
DFSA = [
    ("amana", "Amana Financial Services (Dubai) Limited", "F003269", "amana-financial-services-dubai-limited"),
    ("axi", "AxiCorp Financial Services Pty Ltd", "F003742", "axicorp-financial-services-pty-ltd"),
    ("cmc-markets", "CMC Markets Middle East Limited", "F002740", "cmc-markets-middle-east-limited"),
    ("ig", "IG Limited", "F001780", "ig-limited"),
]
FMA_DETAIL = "https://www.fma.govt.nz/business/licensed-providers/black-bull-group-limited/"
FMA_LIST = "https://www.fma.govt.nz/business/licensed-providers/?BasicSearch=Black+Bull+Group+Limited"
CY_DETAIL = "https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/43653/"
CY_LIST = "https://www.cysec.gov.cy/en-GB/entities/investment-firms/approved-domains/"

def now():
    return datetime.now(timezone.utc)

def allowed(url):
    p = urlsplit(url)
    return (p.scheme == "https" and p.hostname in HOSTS
            and not p.username and not p.password and p.port in (None, 443)
            and not p.fragment)

class SafeRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not allowed(newurl) or urlsplit(newurl).hostname.removeprefix("www.") != urlsplit(req.full_url).hostname.removeprefix("www."):
            raise ValueError("unapproved redirect")
        return super().redirect_request(req, fp, code, msg, headers, newurl)

class Text(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip = 0
        self.parts = []
    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style", "noscript"):
            self.skip += 1
    def handle_endtag(self, tag):
        if tag in ("script", "style", "noscript") and self.skip:
            self.skip -= 1
    def handle_data(self, data):
        if not self.skip:
            self.parts.append(data)
    def result(self):
        return re.sub(r"\s+", " ", " ".join(self.parts)).strip()

def plain(data):
    p = Text()
    p.feed(data)
    return p.result()

def freshness(headers, when):
    try:
        date = parsedate_to_datetime(headers.get("Date", ""))
        if date.tzinfo is None or abs((when-date).total_seconds()) > 600:
            return False
        if int(headers.get("Age", "0")) != 0:
            return False
    except (TypeError, ValueError, OverflowError):
        return False
    cache = " ".join(headers.get(k, "") for k in
                     ("X-Cache", "CF-Cache-Status", "X-Proxy-Cache", "Warning"))
    return not re.search(r"\b(?:hit|stale|110)\b", cache, re.I)

def fetch(url):
    if not allowed(url):
        raise ValueError("unapproved URL")
    request = Request(url, headers={
        "User-Agent": "FXBrokerUpdates-RegisterReview/1.0",
        "Accept": "text/html,application/xhtml+xml",
        "Cache-Control": "no-cache, max-age=0",
        "Pragma": "no-cache",
    })
    try:
        with build_opener(ProxyHandler({}), SafeRedirect()).open(request, timeout=15) as res:
            when = now()
            body = res.read(4_000_001)
            if len(body) > 4_000_000 or res.status != 200 or not allowed(res.url):
                raise ValueError("unexpected response")
            if res.headers.get_content_type() not in ("text/html", "application/xhtml+xml"):
                raise ValueError("not HTML")
            info = {"url": res.url, "httpStatus": res.status,
                    "retrievedAt": when.isoformat(), "responseDate": res.headers.get("Date"),
                    "age": res.headers.get("Age"), "sha256": hashlib.sha256(body).hexdigest(),
                    "fresh": freshness(res.headers, when)}
            decoded = body.decode(res.headers.get_content_charset() or "utf-8", errors="replace")
            title = re.search(r"<title(?:\s[^>]*)?>(.*?)</title\s*>",decoded,re.I|re.S)
            info["pageTitle"] = plain(title.group(1))[:350] if title else ""
            text = plain(decoded)
            return info, text
    except Exception as e:
        # Never print arbitrary response bodies, request credentials or personal details.
        return {"url": url, "retrievedAt": now().isoformat(),
                "fresh": False, "error": type(e).__name__,
                "httpStatus": getattr(e, "code", None)}, ""

def dfsa_identity(text, entity, licence):
    return bool(re.search(r"\bName\s*:?\s*"+re.escape(entity)+r"\s+Legal Status\s*:", text, re.I)
                and re.search(r"\bDFSA Reference Number\s*:?\s*"+re.escape(licence)+r"\b", text, re.I))

def dfsa_listed(text, entity, licence):
    # Match the exact row, not an individual, a similarly named entity, or
    # a withdrawn firm elsewhere on the page.
    return bool(re.search(r"\bName\s*:\s*"+re.escape(entity)+
                         r"\s+Reference number\s*:\s*"+re.escape(licence)+
                         r"\s+Firm [Tt]ype\s*:\s*Authorised Firms(?=\s+(?:Name\s*:|Loading\.\.\. See also\b|$)|$)", text, re.I))

def dfsa_scope(text):
    m = re.search(r"\bEndorsements\b(.{1,3500}?)\b(?:Name\s+Reference number\s+Type of Individual|Type of Individual|Regulatory Actions\s+Date)", text, re.I)
    if not m:
        # The firm page can omit the individual table. Only accept a bounded
        # explicit Restrictions section followed by its own recognizable end.
        m = re.search(r"\bEndorsements\b(.{1,2500}?\bRestrictions\b.{1,800}?)(?=\b(?:Name\s+Reference number|Individuals\s+Regulatory Actions|Contact us|Back to firms)\b)", text, re.I)
    scope = m.group(1).strip() if m else ""
    if not re.search(r"\bFinancial Service\b", scope, re.I):
        return ""
    if not re.search(r"\b(?:Arranging Deals in Investments|Dealing in Investments as Principal|Dealing in Investments as Agent|Providing Custody|Arranging Custody)\b", scope, re.I):
        return ""
    # The text is intentionally limited to the firm permissions, not individuals.
    return scope[:2600]

def fma_active(detail, listing):
    return bool(re.search(r"\bBlack Bull Group Limited\b", detail, re.I)
                and re.search(r"\bFSP\s*No\s*:\s*FSP403326\b", detail, re.I)
                and re.search(r"\bLICENCE CATEGORY\s*:\s*DERIVATIVES ISSUERS\b", detail, re.I)
                and re.search(r"\bLICENCE STATUS\s*:\s*ACTIVE\b", detail, re.I)
                and re.search(r"\bBlack Bull Group Limited\s*,\s*FSP403326\s+is licensed as a derivatives issuer\b", listing, re.I))

def dfsa_check(row):
    slug, entity, licence, suffix = row
    d, t = fetch("https://www.dfsa.ae/public-register/firms/"+suffix)
    a, u = fetch("https://www.dfsa.ae/public-register/firms?keywords="+licence)
    # If the exact number endpoint is unavailable or ambiguous, try the
    # regulator's name-query endpoint; do not substitute an index cache.
    if not a["fresh"] or not dfsa_listed(u, entity, licence):
        from urllib.parse import quote_plus
        alt, alt_text = fetch("https://www.dfsa.ae/public-register/firms?keywords="+quote_plus(entity))
        observations = [d, a, alt]
        a, u = alt, alt_text
    else:
        observations = [d, a]
    identity = dfsa_identity(t, entity, licence)
    listed = dfsa_listed(u, entity, licence)
    scope = dfsa_scope(t) if identity else ""
    # Bounded diagnostic: only the exact matching public firm row, never a whole register.
    pattern = r"\bName\s*:\s*"+re.escape(entity)+r"\s+Reference number\s*:\s*"+re.escape(licence)+r"\s+Firm [Tt]ype\s*:\s*([^:]{1,100})"
    row_match = re.search(pattern,u,re.I)
    list_context = row_match.group(0)[:len(entity)+180] if row_match else ""
    return {"slug": slug, "regulator": "DFSA", "entity": entity, "licence": licence,
            "observations": observations, "identityMatched": identity, "activeListMatched": listed,
            "scope": scope, "listContext": list_context, "approvedDomains": "Not displayed on reviewed firm register",
            "result": "current_observation_review_required" if d["fresh"] and a["fresh"] and identity and listed and scope else "unresolved"}

def fma_check():
    d, t = fetch(FMA_DETAIL)
    a, u = fetch(FMA_LIST)
    matched = fma_active(t, u)
    return {"slug": "blackbull", "regulator": "FMA", "entity": "Black Bull Group Limited",
            "licence": "FSP403326", "observations": [d,a],
            "activeListMatched": matched,
            "scope": "Derivatives issuer licence; ACTIVE" if matched else "",
            "restrictions": "No specific conditions established by these pages; further licence conditions review required",
            "approvedDomains": "Not displayed on reviewed register",
            "result": "current_observation_review_required" if d["fresh"] and a["fresh"] and matched else "unresolved"}

def cysec_restriction_check():
    d, t = fetch(CY_DETAIL)
    a, u = fetch(CY_LIST)
    entity = "Squared Financial (CY) Ltd"
    identity = bool(re.search(re.escape(entity), t, re.I)
                    and re.search(r"\bLicence Number\s*:\s*329/17\b", t, re.I))
    renunciation = identity and bool(re.search(r"329/17.{0,160}under examination for voluntary renunciation", t, re.I))
    domains = bool(re.search(re.escape(entity)+r"\s+www\.squaredfinancial\.com\s*;\s*www\.squareddirect\.com", u, re.I))
    return {"slug": "squaredfinancial", "regulator": "CySEC", "entity": entity,
            "licence": "329/17", "observations": [d,a], "identityMatched": identity,
            "renunciationUnderExamination": renunciation, "approvedDomainListMatched": domains,
            "result": "restriction_observed_review_required" if d["fresh"] and identity and renunciation else "unresolved"}

def self_test():
    from email.utils import format_datetime
    d = now()
    fresh = {"Date": format_datetime(d), "Age": "0"}
    assert freshness(fresh,d)
    assert not freshness({**fresh,"Age":"15"},d)
    assert not freshness({**fresh,"X-Cache":"HIT"},d)
    assert not freshness({},d)
    assert not allowed("http://www.dfsa.ae/")
    assert not allowed("https://www.dfsa.ae.evil.invalid/")
    assert not allowed("https://user@www.dfsa.ae/")
    assert plain("<p>A</p><script>fake active</script><p>B</p>") == "A B"
    good = "Name: IG Limited Reference number: F001780 Firm Type: Authorised Firms"
    assert dfsa_listed(good, "IG Limited","F001780")
    assert dfsa_listed(good+" Loading... See also Frequently Asked Questions", "IG Limited","F001780")
    assert not dfsa_listed(good+" (Withdrawn) Loading... See also", "IG Limited","F001780")
    assert not dfsa_listed(good.replace("Authorised Firms","Withdrawn Firms"),"IG Limited","F001780")
    assert not dfsa_listed(good.replace("F001780","F001781"),"IG Limited","F001780")
    assert not dfsa_listed(good.replace("IG Limited","Other IG Limited"),"IG Limited","F001780")
    detail = "Name IG Limited Legal Status: DIFC Company DFSA Reference Number: F001780 Endorsements Retail Financial Service Arranging Deals in Investments Restrictions matched principal only Name Reference number Type of Individual"
    assert dfsa_identity(detail,"IG Limited","F001780") and "matched principal" in dfsa_scope(detail)
    assert not dfsa_identity(detail,"IG Limited","F001781")
    fma = "Black Bull Group Limited LICENCE CATEGORY: DERIVATIVES ISSUERS FSP No: FSP403326 LICENCE STATUS: ACTIVE"
    listing = "Black Bull Group Limited, FSP403326 is licensed as a derivatives issuer."
    assert fma_active(fma,listing)
    assert not fma_active(fma.replace("ACTIVE","INACTIVE"),listing)
    assert not fma_active(fma,listing.replace("FSP403326","FSP999999"))
    print("PASS direct regulator origin, freshness, exact entity/status, scope and negative fixture checks")

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--self-test",action="store_true")
    p.add_argument("--live",action="store_true")
    args = p.parse_args()
    if args.self_test:
        self_test()
    elif args.live and os.environ.get("FX_REGULATOR_LIVE_CHECK") == "1":
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(dfsa_check,DFSA))
        results += [fma_check(),cysec_restriction_check()]
        for result in results:
            print(json.dumps(result,ensure_ascii=False),flush=True)
        count = sum(x["result"]=="current_observation_review_required" for x in results)
        print(json.dumps({"directCurrentObservationsRequiringReview":count,
                          "checks":len(results),"verifiedAuthorizationsPublished":0}))
        if any(x["result"]=="unresolved" for x in results):
            raise SystemExit(1)
    else:
        p.error("choose --self-test or explicitly enabled --live")
