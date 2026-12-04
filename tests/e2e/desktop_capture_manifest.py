"""Exact route inventory and isolated capture validation; no browser imports."""
import json
import os
import re
import struct
import zlib
from pathlib import Path

ROUTES = (
    "/", "/brokers", "/compare-brokers", "/broker-regulation",
    "/broker-warnings", "/broker-promotions", "/broker-updates",
    "/trading-updates", "/news", "/economic-calendar", "/market-quotes",
    "/market-intelligence", "/currency-strength", "/market-sentiment",
    "/central-banks", "/macroeconomic-data", "/free-tools",
    "/trading-calculators", "/ib-programs", "/ib-directory", "/community",
    "/search?q=gold", "/about", "/contact", "/legal", "/advertise",
    "/newsletter", "/privacy", "/terms", "/disclaimer",
    "/free-tools/banner-prompts", "/free-tools/video-scripts",
    "/brokers/desktop-profile-fixture", "/news/sample-northbridge-markets-publishes-quarterly-trading-volume-report",
    "/category/broker-news", "/maintenance", "/setup-required", "/account-suspended",
)
WIDTHS = (1024, 1280, 1366, 1440, 1536, 1648, 1920)
MEMBER_ROUTES = (
    "/dashboard", "/dashboard/market-watch", "/dashboard/broker-directory",
    "/dashboard/brokers", "/dashboard/trader", "/dashboard/calendar",
    "/dashboard/news?type=all", "/dashboard/news?type=broker", "/dashboard/news?type=trading",
    "/dashboard/tools", "/dashboard/prompts", "/dashboard/scripts", "/dashboard/studio",
    "/dashboard/ib", "/dashboard/community", "/dashboard/saved", "/dashboard/history",
    "/dashboard/notifications", "/dashboard/profile", "/dashboard/settings", "/dashboard/support",
)
AUTH_ROUTES = ("/login", "/signup", "/forgot-password", "/reset-password", "/verify-email", "/signup/success", "/login/mfa")
ADMIN_NAV = ["/admin","/admin/live","/admin/analytics","/admin/rankings","/admin/content-performance","/admin/r/segments","/admin/reports","/admin/users","/admin/staff","/admin/r/requests","/admin/r/news?news_type=broker","/admin/r/news?news_type=trading","/admin/r/categories","/admin/r/brokers","/admin/r/regulations","/admin/r/promotions","/admin/r/reviews","/admin/ib","/admin/r/prompts","/admin/r/scripts","/admin/r/reports","/admin/community","/admin/media","/admin/r/sources","/admin/jobs","/admin/ai-studio","/admin/ai-settings","/admin/automation","/admin/homepage","/admin/r/ads","/admin/notifications","/admin/r/campaigns","/admin/r/subscribers","/admin/r/messages","/admin/r/enquiries","/admin/settings","/admin/r/flags","/admin/r/redirects","/admin/audit","/admin/health"]
ADMIN_EXTRA = ("/admin/analytics?tab=funnels", "/admin/analytics?tab=retention", "/admin/settings?tab=analytics",
               "/admin/r/news/new", "/admin/r/templates", "/admin/r/navigation", "/admin/r/footer", "/admin/r/social")

REFERENCE_CAPTURES = (
    ('home','public','/',1672,941), ('brokers','public','/brokers',1672,941),
    ('markets','public','/market-quotes',1672,941), ('news','public','/news',1536,1024),
    ('calendar','public','/economic-calendar',1536,1024), ('tools','public','/trading-calculators',1536,1024),
    ('ib','public','/ib-directory',1536,1024), ('workspace','member','/dashboard',1536,1024),
)
def reference_filename(name,w,h):
    return f'reference-{name}-{w}x{h}.png'

def route_filename(width, kind, route):
    name = route.strip("/").replace("/", "-").replace("?", "-").replace("=", "-") or "home"
    return f"{width}-{'auth-' if kind == 'auth' else ''}{name}.png"

def run_identity():
    return [os.environ.get("GITHUB_RUN_ID", "local"), os.environ.get("GITHUB_RUN_ATTEMPT", "1")]

def supplemental_names():
    names = {f"{w}-{kind}-sessions.png" for w in WIDTHS for kind in ("home", "dashboard")}
    names.update(("1440-chart-fixture.png", "1440-cms-home-partners.png", "1440-cms-member-partners.png",
        "1440-home-full.png", "1440-dashboard-full.png", "1440-home-partners.png",
        "1440-home-creators.png", "1440-dashboard-partners.png", "1440-dashboard-creators.png"))
    names.update(reference_filename(name,w,h) for name,_,_,w,h in REFERENCE_CAPTURES)
    return names

def validate_capture_records(records):
    """Exact static routes plus two genuine dynamic admin detail routes per width."""
    expected = {("public", r) for r in ROUTES} | {("auth", r) for r in AUTH_ROUTES} | {("member", r) for r in MEMBER_ROUTES} | {("admin", r) for r in ADMIN_NAV + list(ADMIN_EXTRA)}
    names = set()
    routes = {w: set() for w in WIDTHS}
    for entry in records:
        w, kind, route, filename = entry
        if w not in routes or filename != route_filename(w, kind, route) or filename in names or (kind, route) in routes[w]:
            raise ValueError(f"Unexpected or duplicate route capture: {entry}")
        names.add(filename)
        routes[w].add((kind, route))
    dynamic = None
    for w, actual in routes.items():
        missing = expected - actual
        extra = actual - expected
        user = [r for k, r in extra if k == "admin" and re.fullmatch(r"/admin/users/[^/?]+", r)]
        broker = [r for k, r in extra if k == "admin" and re.fullmatch(r"/admin/r/brokers/[^/?]+", r)]
        if missing or len(extra) != 2 or len(user) != 1 or len(broker) != 1:
            raise ValueError(f"{w}px route inventory mismatch: missing={sorted(missing)}, extra={sorted(extra)}")
        if dynamic is not None and dynamic != extra:
            raise ValueError("Dynamic admin route captures differ across widths")
        dynamic = extra
    return names

def png_dimensions(path):
    with path.open('rb') as f:
        if f.read(8)!=b'\x89PNG\r\n\x1a\n': raise ValueError(f'Invalid PNG: {path.name}')
        dimensions=None; idat=False
        while True:
            header=f.read(8)
            if len(header)!=8: raise ValueError(f'Truncated PNG: {path.name}')
            size,kind=struct.unpack('>I4s',header)
            if size>100_000_000: raise ValueError(f'Invalid PNG chunk: {path.name}')
            data=f.read(size); crc=f.read(4)
            if len(data)!=size or len(crc)!=4 or struct.unpack('>I',crc)[0]!=zlib.crc32(kind+data): raise ValueError(f'Corrupt PNG: {path.name}')
            if dimensions is None:
                if kind!=b'IHDR' or size!=13: raise ValueError(f'Missing IHDR: {path.name}')
                dimensions=struct.unpack('>II',data[:8])
                if min(dimensions)<=0: raise ValueError(f'Invalid dimensions: {path.name}')
            if kind==b'IDAT': idat=True
            if kind==b'IEND':
                if size or not idat or f.read(1): raise ValueError(f'Invalid PNG ending: {path.name}')
                return dimensions

def validate_artifacts(root):
    records = []
    for mode, kinds in (("guest", {"public", "auth"}), ("auth", {"member", "admin"})):
        path = root / f"route-manifest-{mode}.json"
        manifest = json.loads(path.read_text())
        if manifest["run"] != run_identity() or manifest["mode"] != mode:
            raise ValueError(f"Stale or invalid capture manifest: {path.name}")
        if any(entry[1] not in kinds for entry in manifest["records"]):
            raise ValueError(f"Wrong route category in {path.name}")
        records.extend(manifest["records"])
    names = validate_capture_records(records)
    supplemental = supplemental_names()
    if names & supplemental:
        raise ValueError("Route and supplemental filenames collide")
    actual = {p.name for p in root.glob("*.png")}
    expected = names | supplemental
    if actual != expected:
        raise ValueError(f"Screenshot inventory mismatch: missing={sorted(expected-actual)}, unexpected={sorted(actual-expected)}")
    refs={reference_filename(name,w,h):(w,h) for name,_,_,w,h in REFERENCE_CAPTURES}
    for filename in expected:
        dimensions=png_dimensions(root/filename)
        if filename in refs and dimensions!=refs[filename]: raise ValueError(f'Reference dimensions mismatch: {filename}')
    return sorted(root / n for n in names if n.startswith("1440-")), sorted(root / n for n in supplemental if n.startswith("1440-"))
