"""Desktop component and CMS acceptance, against disposable loopback data only."""
import os
import json
import re
import subprocess
import time
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from playwright.sync_api import sync_playwright, expect, TimeoutError as PlaywrightTimeout

BASE = "http://localhost:3100"
if os.environ.get("FX_ISOLATED_STACK") != "1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL") != "http://localhost:54321":
    raise SystemExit("Refusing component fixture outside the explicit isolated stack")
OUT = Path(os.environ["FX_DESKTOP_ARTIFACTS"])
OUT.mkdir(parents=True, exist_ok=True)
def sql(query):
    return subprocess.check_output(["psql","-h","localhost","-p","55433","-U","postgres","-d","app","-v","ON_ERROR_STOP=1","-tAc",query], text=True).strip()
def passed(label):
    print("PASS " + label, flush=True)
def local_rest(path, token=None, method="GET", payload=None, diagnostic=False):
    # Only loopback test stack; never print tokens or error bodies.
    anon=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
    req=Request("http://localhost:54321"+path,method=method,
        headers={"apikey":anon,"Authorization":"Bearer "+(token or anon),"Content-Type":"application/json","Prefer":"return=representation"},
        data=json.dumps(payload).encode() if payload is not None else None)
    try:
        with urlopen(req,timeout=10) as resp:
            raw=resp.read()
            return resp.status,json.loads(raw) if raw else None
    except HTTPError as err:
        raw=err.read()
        if diagnostic:
            # Only the bounded PostgreSQL/PostgREST code; never log request data or tokens.
            try:
                code=json.loads(raw).get("code", "")
            except (ValueError, AttributeError):
                code=""
            return err.code,code if isinstance(code,str) and re.fullmatch(r"[A-Z0-9]{1,12}",code) else "unknown"
        return err.code,None
def local_token(email):
    status,body=local_rest("/auth/v1/token?grant_type=password",method="POST",payload={"email":email,"password":"DesktopFixture123"})
    assert status==200,"Disposable auth token request failed"
    return body["access_token"],body["user"]["id"]
def section_save(page, title, value, field="content", visible=None):
    page.goto(BASE + ("/admin/homepage" if field=="content" else "/admin/settings?tab=general"))
    card=page.locator(".fx-admin-card").filter(has=page.get_by_role("heading", name=re.compile(title)))
    expect(card).to_have_count(1)
    card.get_by_role("button",name="Advanced: raw JSON").click()
    editor=card.get_by_role("textbox",name="Raw JSON")
    raw=json.dumps(value,ensure_ascii=False,separators=(",",":"))
    editor.fill("{")
    expect(editor).to_have_attribute("aria-invalid","true")
    expect(card.get_by_role("button",name="Save section" if field=="content" else "Save",exact=True)).to_be_disabled()
    editor.fill(raw)
    expect(editor).to_have_attribute("aria-invalid","false")
    editor.blur()
    expect(card.locator(f"input[name='{field}']")).to_have_value(raw)
    if visible is not None:
        card.get_by_label("Section visible on the website").set_checked(visible)
    card.get_by_role("button",name="Save section" if field=="content" else "Save",exact=True).click()
    expect(card.get_by_role("status")).to_contain_text("saved",ignore_case=True,timeout=15000)
    key = {"Social & promotion cards":"social_cards","Daily free content tools":"daily_tools","Today\u0027s updates panels":"todays_updates","Theme colours":"site.theme"}[title]
    if field=="content":
        assert read_section(key)==value, "CMS save did not persist expected content: "+key
        assert sql(f"select is_visible::text from homepage_sections where key='{key}'")==str(visible).lower(), "CMS visibility did not persist"
    else:
        assert json.loads(sql("select value::text from website_settings where key='site.theme'"))==value, "Theme save did not persist"
    # Check the public read policy separately from Next.js rendering.
    table = "homepage_sections" if field=="content" else "website_settings"
    column = "content,is_visible" if field=="content" else "value"
    anon=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
    req=Request(f"http://localhost:54321/rest/v1/{table}?key=eq.{key}&select={column}",headers={"apikey":anon,"Authorization":"Bearer "+anon})
    with urlopen(req,timeout=10) as response:
        rows=json.load(response)
    assert len(rows)==1 and rows[0]["content" if field=="content" else "value"]==value, "Anonymous CMS read mismatch: "+key
    if field=="content": assert rows[0]["is_visible"]==visible
    passed("CMS persisted and anonymously readable: "+key)
def read_section(key):
    return json.loads(sql(f"select content::text from homepage_sections where key='{key}'"))
def open_home(page,path):
    page.goto(BASE+path,wait_until="domcontentloaded")
    page.locator("main#main").wait_for(state="visible")
    return page.locator(".fx-partner-strip:visible")
def verify_card(page,path,expected):
    strip=open_home(page,path)
    cards=[c for c in expected["cards"] if c.get("visible",True) and (path=="/" or c["key"]!="dott_plus")]
    expect(strip.locator(".fx-partner-card")).to_have_count(len(cards))
    for c in cards:
        card=strip.locator(".fx-partner-card").filter(has_text=c["title"])
        expect(card).to_have_attribute("href",c["href"])
        expect(card).to_have_attribute("target","_blank")
        assert "noopener" in card.get_attribute("rel")
    if path=="/" and any(c["key"]=="dott_plus" for c in cards):
        assert strip.locator(".fx-partner-card").first.evaluate("el=>el.classList.contains('fx-partner-feature')")
    if path!="/":
        expect(strip.locator(".fx-partner-feature")).to_have_count(0)
    passed(path+" CMS partner links, safe external targets and owner-approved Dott Plus positioning")
def contrast(page,selector):
    return page.locator(selector).evaluate("""el=>{
      const s=getComputedStyle(el),ctx=document.createElement('canvas').getContext('2d');
      function luminance(c){ctx.clearRect(0,0,1,1);ctx.fillStyle=c;ctx.fillRect(0,0,1,1);
        return Array.from(ctx.getImageData(0,0,1,1).data).slice(0,3).map(x=>x/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4).reduce((a,x,i)=>a+x*[.2126,.7152,.0722][i],0)}
      const a=luminance(s.color),b=luminance(s.backgroundColor);return (Math.max(a,b)+.05)/(Math.min(a,b)+.05)
    }""")
with sync_playwright() as p:
    browser=p.chromium.launch()
    guest=browser.new_context(viewport={"width":1440,"height":900},reduced_motion="reduce")
    member=browser.new_context(viewport={"width":1440,"height":900},storage_state=os.environ["FX_DESKTOP_MEMBER_STATE"])
    admin=browser.new_context(viewport={"width":1440,"height":900},storage_state=os.environ["FX_DESKTOP_ADMIN_STATE"])
    g=guest.new_page();m=member.new_page();a=admin.new_page()
    errors=[]
    for page in (g,m,a):
        page.on("pageerror",lambda e,page=page:errors.append(f"{page.url}: {e}"))
    social=read_section("social_cards")
    daily=read_section("daily_tools")
    updates=read_section("todays_updates")
    updates_visible=sql("select is_visible::text from homepage_sections where key=\x27todays_updates\x27")=="true"
    theme=json.loads(sql("select value::text from website_settings where key='site.theme'"))
    social_visible=sql("select is_visible::text from homepage_sections where key='social_cards'")=="true"
    daily_visible=sql("select is_visible::text from homepage_sections where key='daily_tools'")=="true"
    changed=[]
    fixture_created=False
    broker_fixture_created=False
    try:
        strip=open_home(g,"/")
        expect(strip.locator(".fx-partner-unavailable")).to_have_count(3)
        expect(strip.locator(".fx-partner-card")).to_have_count(3)
        expect(strip.locator(".fx-partner-unavailable a, a.fx-partner-unavailable, .fx-partner-card a, a.fx-partner-card")).to_have_count(0)
        for key in ("dott_plus","facebook","linkedin"):
            disabled=strip.locator(".fx-v2-partner-"+key)
            expect(disabled).to_have_count(1)
            expect(disabled).to_contain_text("Link coming soon")
            assert disabled.evaluate("el=>!el.matches('a,button,[role=link],[tabindex]')&&!el.querySelector('a,button,[role=link],[tabindex]')")
        links=strip.locator("a").evaluate_all("els=>els.map(e=>({href:e.getAttribute('href'),target:e.getAttribute('target'),origin:new URL(e.href).origin}))")
        assert sorted(x["href"] for x in links)==sorted(["/ib-programs","/free-tools","/broker-regulation","/trading-calculators","/ib-programs"]),links
        assert all(x["origin"]==BASE and x["target"] in (None,"_self") for x in links),links
        for href in set(x["href"] for x in links):
            response=g.request.get(BASE+href)
            assert response.ok,(href,response.status)
        passed("Option B: all three unconfigured promotional controls disabled; five actual internal destinations verified: "+str([x["href"] for x in links]))
        member_strip=open_home(m,"/dashboard")
        expect(member_strip.locator(".fx-partner-card")).to_have_count(2)
        expect(member_strip.locator(".fx-partner-feature")).to_have_count(0)
        expect(member_strip.locator("a")).to_have_count(0)
        passed("Dott Plus is homepage-only; both unavailable member social destinations remain disabled")
        g.keyboard.press("Tab")
        skip=g.get_by_role("link",name="Skip to content")
        expect(skip).to_be_focused()
        assert contrast(g,"a[href='#main']")>=4.5
        passed("keyboard skip control and WCAG AA contrast on focused skip link")
        primary=g.locator(".fx-reference-hero-primary")
        expect(primary).to_be_visible()
        primary.hover()
        expect(primary).to_have_css("color","rgb(21, 33, 50)")
        primary.focus()
        expect(primary).to_be_focused()
        expect(primary).to_have_css("color","rgb(21, 33, 50)")
        # Lowest-luminance endpoint of the actual gold CTA gradient.
        def luminance(rgb):
            v=[x/255 for x in rgb]
            return sum((x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4)*w for x,w in zip(v,[.2126,.7152,.0722]))
        assert (luminance((216,161,66))+.05)/(luminance((21,33,50))+.05)>=4.5
        assert g.evaluate("matchMedia('(prefers-reduced-motion: reduce)').matches")
        assert primary.evaluate("el=>parseFloat(getComputedStyle(el).transitionDuration)<.001")
        skip.focus()
        passed("hero CTA hover/focus text contrast and reduced motion")
        # Check opaque computed colours, not transparent defaults or guessed gradient backgrounds.
        def solid_text_ratio(locator, background=None, pseudo=None):
            values=locator.evaluate("""(el,args)=>{
              const ctx=document.createElement('canvas').getContext('2d');
              function rgb(c){ctx.clearRect(0,0,1,1);ctx.fillStyle=c;ctx.fillRect(0,0,1,1);return Array.from(ctx.getImageData(0,0,1,1).data)}
              const style=getComputedStyle(el,args.pseudo);
              const bg=args.background ? document.querySelector(args.background) : el;
              if(!bg)throw Error("Missing contrast background");
              const bs=getComputedStyle(bg);
              if(bs.backgroundImage!=="none")throw Error("Gradient requires explicit endpoint checks");
              return [rgb(style.color),rgb(bs.backgroundColor)];
            }""",{"background":background,"pseudo":pseudo})
            assert values[0][3]==255 and values[1][3]==255, "Contrast pair must be opaque: "+str(values)
            x,y=[luminance(v[:3]) for v in values]
            return (max(x,y)+.05)/(min(x,y)+.05)
        creator=g.locator(".fx-reference-creators>a").first
        creator.focus()
        expect(creator).to_be_focused()
        expect(creator).to_have_css("outline-color","rgb(22, 36, 56)")
        expect(creator).to_have_css("outline-width","3px")
        assert solid_text_ratio(creator.locator(".fx-reference-creator-cta"))>=4.5
        search_input=g.locator(".fx-pro-header-search input")
        assert solid_text_ratio(search_input,".fx-pro-header-search")>=4.5
        assert solid_text_ratio(search_input,".fx-pro-header-search","::placeholder")>=4.5
        assert solid_text_ratio(g.locator(".fx-pro-header-search button"))>=4.5
        passed("public creator CTA, light-card focus, global search text and placeholder contrast")
        skip.focus()
        g.keyboard.press("Enter")
        expect(g).to_have_url(re.compile("#main$"))
        g.locator(".fx-v2-cms-menu summary").click()
        landing_nav=g.get_by_role("navigation",name="Main",exact=True)
        expect(landing_nav).to_be_visible()
        expect(landing_nav.get_by_role("link",name="Home",exact=True)).to_have_attribute("aria-current","page")
        broker_menu=landing_nav.get_by_role("button",name="Broker Updates",exact=True)
        broker_menu.focus()
        g.keyboard.press("Enter")
        expect(landing_nav.get_by_role("link",name="All Broker News",exact=True)).to_be_visible()
        g.keyboard.press("Escape")
        expect(broker_menu).to_be_focused()
        expect(landing_nav.get_by_role("link",name="All Broker News",exact=True)).not_to_be_visible()
        g.goto(BASE+"/broker-updates")
        nav=g.get_by_role("navigation",name="Main desktop navigation")
        expect(nav).to_be_visible()
        expect(g.locator(".fx-public-terminal-sidebar")).not_to_be_visible()
        summary=nav.get_by_role("button",name="Brokers submenu")
        summary.focus()
        g.keyboard.press("Enter")
        compare=nav.get_by_role("link",name="Compare brokers",exact=True)
        expect(compare).to_be_visible()
        compare.click()
        expect(g).to_have_url(re.compile("/compare-brokers$"))
        passed("keyboard-expandable unified public submenu and working destination")
        g.goto(BASE+"/compare-brokers")
        active_summary=g.get_by_role("navigation",name="Main desktop navigation").get_by_role("button",name="Brokers submenu")
        expect(active_summary).to_have_count(1)
        active_summary.focus()
        expect(active_summary).to_have_css("outline-width","2px")
        expect(active_summary).to_have_css("outline-color","rgb(255, 206, 82)")
        assert (luminance((255,206,82))+.05)/(luminance((0,15,29))+.05)>=3
        g.goto(BASE+"/login")
        login_input=g.locator(".fx-auth-shell input.input").first
        expect(login_input).to_be_visible()
        assert solid_text_ratio(login_input)>=4.5
        # Placeholder contrast only applies to an input with a placeholder.
        for field in g.locator(".fx-auth-shell input.input[placeholder]").all():
            assert solid_text_ratio(field,pseudo="::placeholder")>=4.5
        passed("active gold submenu icon/focus and authentication input contrast")
        # Exercise actual public header, member header and footer links, not just HTTP routes.
        g.goto(BASE+"/")
        footer=g.locator(".fx-public-footer")
        expect(footer.get_by_text("Risk Disclaimer:",exact=True)).to_be_visible()
        for link in footer.locator("a:visible").all():
            href=link.get_attribute("href") or ""
            assert "example.com" not in href and href not in ("https://www.facebook.com/","https://www.linkedin.com/"), "visible placeholder footer link: "+href
        footer.get_by_role("navigation",name="Legal").get_by_role("link",name="Privacy Policy").click()
        expect(g).to_have_url(BASE+"/privacy")
        passed("desktop footer disclosure, placeholder suppression and actual privacy navigation")
        m.goto(BASE+"/")
        header=m.locator(".fx-pro-header")
        account=header.get_by_role("button",name="Account menu",exact=True)
        expect(account).to_be_visible(timeout=15000)
        account.focus()
        m.keyboard.press("Enter")
        profile=header.get_by_role("link",name="My Profile",exact=True)
        expect(profile).to_be_visible()
        profile.focus()
        m.keyboard.press("Escape")
        expect(profile).not_to_be_visible()
        expect(account).to_be_focused()
        header.get_by_role("link",name=re.compile("^Notifications")).click()
        expect(m).to_have_url(BASE+"/dashboard/notifications")
        member_header=m.locator(".fx-terminal-topbar")
        member_input=member_header.locator(".fx-terminal-global-search input")
        assert solid_text_ratio(member_input,".fx-terminal-global-search")>=4.5
        assert solid_text_ratio(member_input,".fx-terminal-global-search","::placeholder")>=4.5
        assert solid_text_ratio(member_header.locator(".fx-terminal-global-search button"))>=4.5
        account_summary=member_header.locator(".fx-member-profile-menu summary")
        assert solid_text_ratio(account_summary)>=4.5
        account_summary.focus()
        m.keyboard.press("Enter")
        identity=member_header.locator(".fx-member-profile-identity small")
        expect(identity).to_be_visible()
        assert solid_text_ratio(identity,".fx-member-profile-dropdown")>=4.5
        m.keyboard.press("Escape")
        expect(account_summary).to_be_focused()
        passed("member search and account dropdown text/placeholder contrast")
        member_header.get_by_role("link",name="Saved content",exact=True).click()
        expect(m).to_have_url(BASE+"/dashboard/saved")
        member_header.get_by_role("textbox",name="Search website").fill("gold")
        member_header.get_by_role("button",name="Search",exact=True).click()
        expect(m).to_have_url(BASE+"/search?q=gold")
        passed("public account keyboard focus, notification, member saved-content and global search navigation")
        # Premium V4 public navigation remains available at narrow widths.
        probe=guest.new_page()
        try:
            probe.set_viewport_size({"width":390,"height":844})
            probe.goto(BASE+"/market-quotes")
            assets=probe.get_by_role("navigation",name="Asset classes")
            expect(assets).to_be_visible()
            expect(assets.get_by_role("link")).to_have_count(6)
            expect(assets.get_by_role("link",name="Forex",exact=True)).to_have_attribute("aria-current","page")
            for item in probe.get_by_role("navigation",name="Market page sections").get_by_role("link").all():
                dest=item.get_attribute("href")
                if dest and dest.startswith("#"):
                    expect(probe.locator(dest)).to_have_count(1)
            probe.goto(BASE+"/economic-calendar")
            expect(probe.locator(".fx-v4-calendar-field")).to_have_count(4)
            expect(probe.get_by_role("navigation",name="Calendar date controls").get_by_role("link",name="Next week")).to_be_visible()
            probe.goto(BASE+"/trading-calculators")
            expect(probe.locator(".fx-v4-tools .fx-v2-tools-grid")).to_be_visible()
            probe.goto(BASE+"/ib-directory")
            expect(probe.get_by_role("navigation",name="IB network")).to_be_visible()
            probe.goto(BASE+"/news")
            expect(probe.get_by_role("navigation",name="News categories")).to_be_visible()
            expect(probe.get_by_role("navigation",name="News markets")).to_be_visible()
        finally:
            probe.close()
        passed("Premium V4 mobile market tabs, calendar controls, tools, IB navigation and news categories")
        # Desktop forms, data states, native confirmation and table controls.
        g.goto(BASE+"/trading-calculators")
        shortcuts=g.locator(".fx-v2-tools-grid a")
        expect(shortcuts).to_have_count(8)
        for shortcut in shortcuts.all():
            href=shortcut.get_attribute("href")
            assert href and href.startswith("#"), "Calculator shortcut must target a real section"
            expect(g.locator(href)).to_have_count(1)
        passed("calculator shortcuts resolve to actual result or session sections")
        m.goto(BASE+"/dashboard/settings")
        sections=m.get_by_role("navigation",name="Settings sections")
        expect(sections).to_be_visible()
        for item in sections.get_by_role("link").all():
            target=item.get_attribute("href")
            assert target and target.startswith("#")
            expect(m.locator(target)).to_have_count(1)
        expect(m.locator(".fx-v3-member-nav .fx-v3-nav-caption")).to_have_count(5)
        passed("member navigation groups and settings section destinations")
        calc=g.locator(".fx-calculator-board")
        lots=calc.locator(".fx-calculator-result").filter(has=g.get_by_text("Risk-based lots",exact=True))
        expect(lots).to_have_count(1)
        expect(lots.locator("p").last).to_have_text("0.02")
        calc.get_by_label("Stop loss",exact=True).fill("1.12")
        expect(calc.get_by_role("status")).to_contain_text("Enter a stop below entry")
        expect(lots.locator("p").last).to_have_text("—")
        calc.get_by_label("Stop loss",exact=True).fill("1.095")
        expect(lots.locator("p").last).to_have_text("0.02")
        expect(calc.get_by_role("status")).to_have_count(0)
        assert contrast(g,".fx-calculator-inputs input[type=number] >> nth=0")>=4.5
        passed("calculator valid/invalid input, empty result and restored calculation, input text contrast")
        m.goto(BASE+"/dashboard/news?type=broker")
        filters=m.get_by_role("search",name="Filter news")
        filters.get_by_role("textbox",name="Search",exact=True).fill("fxphase1nomatchingheadline")
        filters.get_by_role("combobox",name="Priority").select_option("hot")
        filters.get_by_role("button",name="Apply",exact=True).click()
        expect(m).to_have_url(re.compile(r"type=broker.*q=fxphase1nomatchingheadline.*priority=hot"))
        expect(m.get_by_text("No articles match these filters yet.",exact=False)).to_be_visible()
        filters.get_by_role("button",name="Clear filters").click()
        expect(m).to_have_url(BASE+"/dashboard/news?type=broker")
        expect(filters.get_by_role("textbox",name="Search",exact=True)).to_have_value("")
        passed("member news filter submission, genuine empty state, clear and preserved news type")
        filters.locator("summary").click()
        filters.get_by_role("textbox",name="Source",exact=True).fill("isolated-visual-source")
        filters.get_by_role("button",name="Apply",exact=True).click()
        expect(m).to_have_url(re.compile(r"source=isolated-visual-source"))
        expect(filters.get_by_role("textbox",name="Source",exact=True)).to_have_value("isolated-visual-source")
        filters.get_by_role("button",name="Clear filters").click()
        expect(m).to_have_url(BASE+"/dashboard/news?type=broker")
        passed("advanced news filter opens, persists and clears")
        # Disposable published articles ensure the compact actionable variant is exercised.
        sql("insert into news_articles(slug,title,news_type,status,published_at,is_sample,noindex) values ('desktop-v2-compact-first','Desktop V2 compact first','broker','published',now(),false,true),('desktop-v2-compact-second','Desktop V2 compact second','broker','published',now()-interval '1 second',false,true)")
        try:
            m.goto(BASE+"/broker-updates")
            item=m.locator("article.fx-v2-compact-action-card").filter(has=m.get_by_role("link",name=re.compile("^Desktop V2 compact (first|second)$"))).first
            expect(item).to_be_visible()
            link=item.get_by_role("link",name=re.compile("^Desktop V2 compact (first|second)$"))
            href=link.get_attribute("href")
            title=link.get_attribute("aria-label")
            assert href in ("/news/desktop-v2-compact-first","/news/desktop-v2-compact-second")
            aid=sql("select id from news_articles where slug='"+href.split("/")[-1]+"'")
            own_token,own_id=local_token("desktop-member@test.local")
            other_token,other_id=local_token("desktop-admin@test.local")
            assert own_id!=other_id
            link.click()
            expect(m).to_have_url(BASE+href)
            expect(m.get_by_role("heading",name=title,exact=True)).to_be_visible()
            m.goto(BASE+"/broker-updates")
            item=m.locator("article.fx-v2-compact-action-card").filter(has=m.get_by_role("link",name=title,exact=True))
            expect(item).to_have_count(1)
            member.grant_permissions(["clipboard-read","clipboard-write"],origin=BASE)
            if not m.evaluate("Boolean(navigator.share)"):
                item.get_by_role("button",name="Share",exact=True).click()
                m.wait_for_function("async path => (await navigator.clipboard.readText()).endsWith(path)",arg=href)
            item.get_by_role("button",name="Save",exact=True).click()
            expect(item.get_by_role("button",name="Remove from saved")).to_have_attribute("aria-pressed","true")
            assert sql(f"select count(*) from saved_content where user_id='{own_id}' and content_id='{aid}' and content_type='article'")=="1"
            m.reload()
            expect(item.get_by_role("button",name="Remove from saved")).to_have_attribute("aria-pressed","true")
            endpoint="/rest/v1/saved_content?content_id=eq."+aid+"&select=user_id,content_id"
            assert local_rest(endpoint,own_token)==(200,[{"user_id":own_id,"content_id":aid}])
            assert local_rest(endpoint,other_token)==(200,[])
            a.goto(BASE+"/broker-updates")
            other_item=a.locator("article.fx-v2-compact-action-card").filter(has=a.get_by_role("link",name=title,exact=True))
            expect(other_item.get_by_role("button",name="Save",exact=True)).to_have_attribute("aria-pressed","false")
            item.get_by_role("button",name="Remove from saved").click()
            expect(item.get_by_role("button",name="Save",exact=True)).to_have_attribute("aria-pressed","false")
            assert local_rest(endpoint,own_token)==(200,[])
            passed("desktop compact article open, share clipboard, save, reload, independent authenticated isolation and unsave")
        finally:
            sql("delete from saved_content where content_id in (select id from news_articles where slug in ('desktop-v2-compact-first','desktop-v2-compact-second')); delete from news_articles where slug in ('desktop-v2-compact-first','desktop-v2-compact-second')")

        a.goto(BASE+"/admin/r/news")
        region=a.get_by_role("region",name="News Articles records")
        expect(region.get_by_role("columnheader",name="Edit",exact=True)).to_be_visible()
        admin_search=a.get_by_role("textbox",name="Search",exact=True)
        assert solid_text_ratio(admin_search)>=4.5
        for badge in region.locator(".fx-admin-status-warm,.fx-admin-status-hot,.fx-admin-status-archived,.fx-admin-status-unsubscribed").all():
            assert solid_text_ratio(badge)>=4.5
        passed("admin search and present opaque status badge text contrast")
        rows=region.locator("input[data-row]")
        assert rows.count()>0, "Expected disposable seeded news rows"
        bulk=a.get_by_role("button",name="Set Draft",exact=True)
        expect(bulk).to_be_visible()
        bulk.click()
        expect(a.get_by_role("status")).to_contain_text("Select at least one row.")
        a.get_by_role("checkbox",name="Select all").check()
        assert region.locator("input[data-row]:checked").count()==rows.count()
        a.get_by_role("checkbox",name="Select all").uncheck()
        assert region.locator("input[data-row]:checked").count()==0
        rows.first.check()
        statuses=region.get_by_role("row").all_text_contents()
        confirmations=[]
        def cancel_status(dialog):
            confirmations.append((dialog.type,dialog.message))
            dialog.dismiss()
        a.once("dialog",cancel_status)
        bulk.click()
        assert len(confirmations)==1 and confirmations[0][0]=="confirm" and "1 record(s)" in confirmations[0][1]
        assert region.get_by_role("row").all_text_contents()==statuses, "Cancelled confirmation changed visible records"
        region.focus()
        expect(region).to_be_focused()
        a.get_by_role("textbox",name="Search",exact=True).fill("fxphase1nomatchingheadline")
        a.get_by_role("button",name="Filter",exact=True).click()
        expect(region.get_by_text("No records yet.",exact=True)).to_be_visible()
        passed("admin table headers, selection, no-selection feedback, cancelled status confirmation and empty search")
        custom=json.loads(json.dumps(social))
        for c in custom["cards"]:
            c["title"]="Fixture "+c["title"]
            c["href"]="https://phase1.test.invalid/"+c["key"]
            c["external"]=True
        changed.append("social")
        a.goto(BASE+"/admin/homepage")
        social_form=a.locator(".fx-admin-card").filter(has=a.get_by_role("heading",name=re.compile("Social & promotion cards")))
        expect(social_form).to_have_count(1)
        ids=a.locator(".fx-admin-card form [id]").evaluate_all("(nodes)=>nodes.map(n=>n.id)")
        assert len(ids)==len(set(ids)), "CMS editor field IDs must be unique across forms"
        group=social_form.get_by_role("group",name="Cards item 1",exact=True)
        expect(group.get_by_label("Key",exact=True)).to_have_value("facebook")
        structured=json.loads(json.dumps(social))
        structured["cards"][0]["href"]="https://phase1.test.invalid/facebook-structured"
        structured["cards"][0]["title"]="Structured Facebook"
        structured["cards"][0]["description"]="Fixture partner description"
        structured["cards"][0]["cta_label"]="Visit fixture page"
        structured["cards"][0]["image_url"]="/images/banner-prompt.png"
        structured["cards"][2]["visible"]=False
        group.get_by_label("Href",exact=True).fill(structured["cards"][0]["href"])
        group.get_by_label("Title",exact=True).fill(structured["cards"][0]["title"])
        group.get_by_label("Description",exact=True).fill(structured["cards"][0]["description"])
        group.get_by_label("Cta Label",exact=True).fill(structured["cards"][0]["cta_label"])
        group.get_by_label("Image Url",exact=True).fill(structured["cards"][0]["image_url"])
        social_form.get_by_role("group",name="Cards item 3",exact=True).get_by_label("Visible",exact=True).uncheck()
        social_form.get_by_label("Section visible on the website").check()
        social_form.get_by_role("button",name="Save section",exact=True).click()
        expect(social_form.get_by_role("status")).to_contain_text("saved",ignore_case=True)
        assert read_section("social_cards")==structured
        for route,viewer in (("/",g),("/dashboard",m)):
            strip=open_home(viewer,route)
            expect(strip.locator(".fx-partner-card")).to_have_count(2 if route=="/" else 1)
            if route!="/": expect(strip.locator(".fx-partner-feature")).to_have_count(0)
            edited=strip.locator(".fx-partner-card").filter(has_text="Structured Facebook")
            expect(edited).to_have_attribute("href",structured["cards"][0]["href"])
            expect(edited).to_have_attribute("target","_blank")
            expect(edited).to_contain_text("Fixture partner description")
            expect(edited).to_contain_text("Visit fixture page")
            strip.screenshot(path=str(OUT/("1440-cms-home-partners.png" if route=="/" else "1440-cms-member-partners.png")),animations="disabled")
            expect(edited.locator("img")).to_have_count(1)
            assert "noreferrer" in edited.get_attribute("rel")
            expect(strip.locator(".fx-partner-card").filter(has_text="LinkedIn")).to_have_count(0)
        passed("structured partner URL, description, CTA, image and visibility saved and rendered on public and member desktop")
        a.goto(BASE+"/admin/homepage")
        social_form=a.locator(".fx-admin-card").filter(has=a.get_by_role("heading",name=re.compile("Social & promotion cards")))
        group=social_form.get_by_role("group",name="Cards item 1",exact=True)
        for unsafe in ("javascript:alert(1)","data:text/html,unsafe","https://user:pass@phase1.test.invalid/","https://example.org/placeholder","not-a-url"):
            group.get_by_label("Href",exact=True).fill(unsafe)
            social_form.get_by_role("button",name="Save section",exact=True).click()
            expect(social_form.get_by_role("button",name="Save section",exact=True)).to_be_enabled()
            expect(social_form.get_by_role("alert")).to_contain_text("javascript:" if unsafe.startswith("javascript:") else "valid non-placeholder HTTPS")
            assert read_section("social_cards")==structured
        passed("unsafe destination server-action rejection without database changes")
        section_save(a,"Social & promotion cards",custom,visible=True)
        verify_card(g,"/",custom)
        verify_card(m,"/dashboard",custom)
        # Actual image and per-card visibility changes through the CMS.
        custom["cards"]=[c for c in custom["cards"] if c["key"]!="linkedin"]
        for c in custom["cards"]:
            if c["key"]=="dott_plus":c["image_url"]="/images/banner-prompt.png"
        section_save(a,"Social & promotion cards",custom,visible=True)
        strip=open_home(g,"/")
        expect(strip.locator(".fx-partner-card")).to_have_count(2)
        img=strip.locator(".fx-partner-feature img")
        img.scroll_into_view_if_needed()
        g.wait_for_function("el=>el.complete&&el.naturalWidth>0",arg=img.element_handle())
        assert "banner-prompt" in img.get_attribute("src")
        passed("CMS partner image and two-card rendering")
        custom["cards"][1]["image_url"]="/images/intentional-missing-artwork.png"
        section_save(a,"Social & promotion cards",custom,visible=True)
        strip=open_home(g,"/")
        recovered=strip.locator(".fx-partner-feature img")
        expect(recovered).to_have_attribute("src",re.compile("dott-plus"))
        g.wait_for_function("el=>el.complete&&el.naturalWidth>0",arg=recovered.element_handle())
        passed("missing CMS artwork falls back to existing Dott Plus image")
        section_save(a,"Social & promotion cards",custom,visible=False)
        expect(open_home(g,"/")).to_have_count(0)
        expect(open_home(m,"/dashboard")).to_have_count(0)
        passed("CMS partner section visibility reflected in guest and member")
        section_save(a,"Social & promotion cards",social,visible=social_visible)
        changed.remove("social")
        custom_daily=json.loads(json.dumps(daily))
        custom_daily["cards"][0]["title_line2"]="Fixture Banner Prompt"
        custom_daily["cards"][0]["cta_label"]="Browse fixture prompts"
        custom_daily["cards"][1]["visible"]=False
        changed.append("daily")
        section_save(a,"Daily free content tools",custom_daily,visible=True)
        g.goto(BASE+"/")
        expect(g.locator(".fx-reference-creators")).to_contain_text("Fixture Banner Prompt")
        m.goto(BASE+"/dashboard")
        expect(m.locator(".fx-member-creators")).to_contain_text("Fixture Banner Prompt")
        expect(m.locator(".fx-member-creators a[href='/dashboard/prompts']")).to_be_visible()
        expect(g.locator(".fx-reference-creators")).to_contain_text("Browse fixture prompts")
        expect(m.locator(".fx-member-creators")).to_contain_text("Browse fixture prompts")
        expect(g.locator(".fx-reference-creators a")).to_have_count(1)
        expect(m.locator(".fx-member-creators a")).to_have_count(1)
        section_save(a,"Daily free content tools",daily,visible=daily_visible)
        changed.remove("daily")
        passed("admin creator customization reaches public and member views")
        custom_updates=dict(updates,broker_title_plain="Fixture",broker_title_gold="Broker Updates",trading_title_plain="Fixture",trading_title_gold="Trading Updates",items_per_panel=1)
        changed.append("updates")
        section_save(a,"Today's updates panels",custom_updates,visible=True)
        g.goto(BASE+"/")
        pair=g.locator(".fx-reference-news-pair")
        expect(pair.get_by_role("heading",name="Fixture Broker Updates",exact=True)).to_be_visible()
        expect(pair.get_by_role("heading",name="Fixture Trading Updates",exact=True)).to_be_visible()
        for kind,href in (("broker","/broker-updates"),("trading","/trading-updates")):
            panel=pair.locator(f'[data-news-kind="{kind}"]')
            expect(panel.get_by_role("link",name="View all")).to_have_attribute("href",href)
            assert panel.locator(".fx-pro-news-row").count()<=1
        section_save(a,"Today's updates panels",custom_updates,visible=False)
        g.goto(BASE+"/")
        expect(pair).to_have_count(0)
        section_save(a,"Today's updates panels",updates,visible=updates_visible)
        changed.remove("updates")
        passed("paired desktop news CMS titles, item cap, destination and visibility")
        changed.append("theme")
        custom_theme=dict(theme,bright_gold="#FFE08A")
        section_save(a,"Theme colours",custom_theme,field="value")
        g.goto(BASE+"/")
        assert g.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--bright-gold').trim().toUpperCase()")=="#FFE08A"
        section_save(a,"Theme colours",theme,field="value")
        changed.remove("theme")
        passed("supported theme setting saved and rendered, then restored")
        m.goto(BASE+"/dashboard")
        terminal=m.locator(".fx-terminal:visible").first
        # Empty chart acceptance is independently exercised on the functional stack
        # before the shared historical fixture is seeded.
        assert sql("select count(*) from public.fx_reference_rates where period between '2000-01-01' and '2000-01-06'")=="42"
        expect(terminal.get_by_role("img",name="EURUSD daily reference chart")).to_be_visible()
        expect(terminal.locator(".fx-terminal-date")).to_contain_text("2000-01-06")
        passed("pre-seeded historical chart state")
        # The market tables belong to later production data phases. This fixture is
        # only a minimal local read contract, never a production migration or feed.
        assert sql("select count(*) from public.fx_reference_rates where period between date '2001-01-01' and date '2001-01-06'")=="0"
        sql("insert into public.fx_reference_rates(currency,period,units_per_eur) select c, date '2001-01-01'+d, base*(1+d::numeric/1000) from (values ('AUD',1.5),('CAD',1.4),('CHF',0.9),('GBP',0.8),('JPY',150.0),('NZD',1.6),('USD',1.1)) s(c,base) cross join generate_series(0,5) d; notify pgrst, 'reload schema';")
        fixture_created=True
        for attempt in range(20):
            try:
                key=os.environ["NEXT_PUBLIC_SUPABASE_ANON_KEY"]
                with urlopen(Request("http://localhost:54321/rest/v1/fx_reference_rates?select=currency&limit=1",headers={"apikey":key,"Authorization":"Bearer "+key}),timeout=3) as response:
                    if json.load(response):break
            except Exception:time.sleep(.5)
        else:raise AssertionError("isolated chart fixture REST schema not ready")
        m.goto(BASE+"/dashboard")
        terminal=m.locator(".fx-terminal:visible").first
        expect(terminal.get_by_role("img",name="EURUSD daily reference chart")).to_be_visible()
        terminal.get_by_role("button",name="5D",exact=True).click()
        expect(terminal.get_by_role("button",name="5D",exact=True)).to_have_attribute("aria-pressed","true")
        expect(terminal.locator(".fx-terminal-date")).to_contain_text("2001-01-02")
        terminal.get_by_role("button",name="Show chart values").click()
        expect(terminal.get_by_role("table").locator("tbody tr")).to_have_count(5)
        expect(terminal.get_by_role("table")).to_contain_text("2001-01-06")
        terminal.get_by_role("button",name="Hide chart values").click()
        expect(terminal.get_by_role("table")).to_have_count(0)
        terminal.get_by_role("textbox",name="Filter symbols").fill("GBP")
        expect(terminal.locator(".fx-terminal-quote")).to_have_count(2)
        terminal.locator(".fx-terminal-quote").filter(has_text="GBP/USD").click()
        expect(terminal.get_by_role("img",name="GBPUSD daily reference chart")).to_be_visible()
        terminal.get_by_role("button",name="Crypto",exact=True).click()
        expect(terminal.get_by_role("button",name="Load market quotes")).to_be_visible()
        terminal.get_by_role("button",name="Forex",exact=True).click()
        expect(terminal.get_by_role("img",name="GBPUSD daily reference chart")).to_be_visible()
        m.screenshot(path=str(OUT/"1440-chart-fixture.png"),animations="disabled")
        passed("populated chart, period, symbol filter, category and explicit third-party loading controls")
        for route,viewer in (("/economic-calendar",g),("/dashboard/calendar",m)):
            viewer.goto(BASE+route+"?range=all&currency=USD&impact=High&tz=Asia%2FKuala_Lumpur")
            expect(viewer.get_by_role("combobox",name="Time zone")).to_have_value("Asia/Kuala_Lumpur")
            table=viewer.locator(".fx-calendar-table")
            expect(table).to_contain_text("04 Dec 2026, 21:30")
            expect(table).to_contain_text("FOMC policy meeting")
            expect(table).not_to_contain_text("ECB monetary policy meeting")
            expect(table).to_contain_text("time not recorded")
        g.goto(BASE+"/currency-strength?period=5")
        expect(g.get_by_text("Historical snapshot",exact=False)).to_be_visible()
        expect(g.get_by_role("table").locator("tbody tr")).to_have_count(8)
        expect(g.get_by_role("navigation",name="Observation period").get_by_role("link",name="5D")).to_have_attribute("aria-current","page")
        g.goto(BASE+"/currency-strength?period=20")
        expect(g.get_by_text("Insufficient complete observations.",exact=False)).to_be_visible()
        passed("public/member calendar timezone and filters, complete historical FX basket and missing interval")
        # Synthetic acceptance data in disposable loopback PostgreSQL only; never public broker data.
        assert sql("select count(*) from brokers where slug like 'phase2-fixture-%'")=="0"
        sql("insert into brokers(slug,name,platforms,min_deposit,is_sample) select 'phase2-fixture-'||lpad(n::text,2,'0'),'Phase2 Fixture '||lpad(n::text,2,'0'),array[case when n=1 then 'Fixture MT5' else 'Fixture MT4' end],case when n=1 then 'USD 100' else null end,false from generate_series(1,25)n;")
        broker_fixture_created=True
        sql("insert into broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url,verified_at) select id,'Fixture regulator','Fixture legal entity','FIXTURE-'||right(slug,2),'Fixture jurisdiction','verified','https://www.fca.org.uk/consumers/how-check-firm-individual-authorised',now()-interval '1 day' from brokers where slug='phase2-fixture-01';")
        sql("insert into broker_regulations(broker_id,regulator,legal_entity,license_number,jurisdiction,status,verification_url,verified_at) select id,'Fixture regulator','Fixture legal entity','FIXTURE-INCOMPLETE','Fixture jurisdiction','verified','https://example.com/placeholder',null from brokers where slug='phase2-fixture-02';")
        for route,viewer in (("/brokers",g),("/dashboard/broker-directory",m)):
            viewer.goto(BASE+route+"?q=Phase2%20Fixture&sort=az")
            consent=viewer.get_by_role("button",name="Essential only",exact=True)
            try: consent.wait_for(state="visible",timeout=2500)
            except PlaywrightTimeout: pass
            if consent.is_visible():
                consent.click()
                expect(consent).not_to_be_visible(timeout=5000)
            expect(viewer.get_by_role("region",name="Privacy choices")).not_to_be_visible()
            rows=viewer.locator(".fx-directory-row")
            expect(rows).to_have_count(24)
            expect(rows.first).to_contain_text("Phase2 Fixture 01")
            expect(rows.first).to_contain_text("1 entity license record(s) checked")
            expect(rows.nth(1)).to_contain_text("License verification pending")
            expect(rows.first.locator(".fx-v3-broker-identity")).to_be_visible()
            expect(rows.first.locator(".fx-v3-broker-value").first).to_have_css("color","rgb(17, 38, 60)")
            expect(rows.first).to_have_css("background-color","rgb(255, 255, 255)")
            expect(rows.first.get_by_role("link",name="View profile")).to_be_visible()
            expect(rows.first.locator(".fx-v3-broker-status")).to_have_attribute("data-record-status","checked")
            expect(rows.nth(1).locator(".fx-v3-broker-status")).to_have_attribute("data-record-status","pending")
            assert abs(rows.nth(0).bounding_box()["y"]-rows.nth(2).bounding_box()["y"])<2, "Three compact cards per desktop row"
            rows.first.get_by_role("checkbox",name="Compare Phase2 Fixture 01").check()
            viewer.get_by_role("button",name="Compare selected").click()
            comparison=viewer.get_by_role("region",name="Broker comparison")
            expect(comparison).to_contain_text("FIXTURE-01")
            viewer.get_by_role("navigation",name="Broker directory pages").get_by_role("link",name="Next").click()
            expect(rows).to_have_count(1)
            expect(rows.first).to_contain_text("Phase2 Fixture 25")
            expect(comparison).to_contain_text("Phase2 Fixture 01")
            viewer.get_by_role("combobox",name="Platform",exact=True).select_option("Fixture MT5")
            viewer.get_by_role("button",name="Filter",exact=True).click()
            expect(rows).to_have_count(1)
            expect(rows.first).to_contain_text("Phase2 Fixture 01")
            expect(viewer.locator(".fx-directory-row").filter(has_text="Atlas FX")).to_have_count(0)
        for route,viewer in (("/brokers",g),("/dashboard/broker-directory",m)):
            viewer.goto(BASE+route+"?q=Phase2%20Fixture&jurisdiction=Fixture%20jurisdiction")
            expect(viewer.locator(".fx-directory-row")).to_have_count(1)
            expect(viewer.locator(".fx-directory-row").first).to_contain_text("Phase2 Fixture 01")
            viewer.goto(BASE+route+"?q=Phase2%20Fixture&sort=za")
            expect(viewer.locator(".fx-directory-row").first).to_contain_text("Phase2 Fixture 25")
            viewer.goto(BASE+route+"?q=nonexistent-phase2-fixture")
            expect(viewer.get_by_text("No matching brokers.",exact=False)).to_be_visible()
        g.goto(BASE+"/compare-brokers?compare=unknown&compare=atlas-fx&compare=phase2-fixture-01&compare=phase2-fixture-02&compare=phase2-fixture-03&compare=phase2-fixture-04")
        comp=g.get_by_role("region",name="Broker comparison")
        expect(comp.locator("thead th")).to_have_count(4)
        expect(comp).to_contain_text("FIXTURE-01")
        expect(comp).to_contain_text("Not independently checked")
        expect(comp).not_to_contain_text("Phase2 Fixture 04")
        expect(comp).not_to_contain_text("Atlas FX")
        assert g.goto(BASE+"/brokers/atlas-fx").status==404
        g.goto(BASE+"/broker-regulation?q=FIXTURE")
        expect(g.get_by_role("row").filter(has_text="FIXTURE-01")).to_contain_text("Recorded checked")
        expect(g.get_by_role("row").filter(has_text="FIXTURE-INCOMPLETE")).to_contain_text("Evidence incomplete")
        passed("Phase 2 populated directory pagination, filters, preserved comparison, three-valid cap and license evidence consistency")
        # Isolated offer fixtures exercise real public eligibility, not actual broker promotions.
        sql("insert into broker_promotions(broker_id,title,terms_url,source_url,starts_at,ends_at,is_verified,status,legal_entity,eligible_regions,public_listing_permitted,checked_at) select id,'Phase2 fixture valid offer','https://www.fca.org.uk/fixture-terms','https://www.fca.org.uk/fixture-offer',now()-interval '1 day',now()+interval '1 day',true,'active','Fixture offering entity','Fixture jurisdiction only',true,now()-interval '1 hour' from brokers where slug='phase2-fixture-01';")
        sql("insert into broker_promotions(broker_id,title,terms_url,source_url,starts_at,ends_at,is_verified,status,legal_entity,eligible_regions,public_listing_permitted,checked_at) select id,'Phase2 fixture '||label,'https://www.fca.org.uk/fixture-terms',source,now()-interval '2 days',now()+expiry,verified,'active','Fixture offering entity','Fixture jurisdiction only',allowed,now()-interval '1 hour' from brokers cross join (values ('expired','https://www.fca.org.uk/fixture-offer',interval '-1 day',true,true),('placeholder','https://example.com/offer',interval '1 day',true,true),('unverified','https://www.fca.org.uk/fixture-offer',interval '1 day',false,true),('restricted','https://www.fca.org.uk/fixture-offer',interval '1 day',true,false)) v(label,source,expiry,verified,allowed) where slug='phase2-fixture-01';")
        # Database and REST must apply the same evidence rules as the public page.
        sql("""insert into broker_promotions(broker_id,title,terms_url,source_url,starts_at,ends_at,is_verified,status,legal_entity,eligible_regions,public_listing_permitted,checked_at)
        select id,'Phase2 fixture '||v.label,v.terms,v.source,now()-interval '1 day',now()+interval '1 day',true,'active',v.entity,'Fixture jurisdiction only',true,now()-interval '1 hour'
        from brokers cross join (values
          ('invalid-terms','http://www.fca.org.uk/terms','https://www.fca.org.uk/offer','Fixture entity'),
          ('credentials','https://www.fca.org.uk/terms','https://user@www.fca.org.uk/offer','Fixture entity'),
          ('numeric-host','https://www.fca.org.uk/terms','https://127.0.0.1/offer','Fixture entity'),
          ('missing-source','https://www.fca.org.uk/terms',null,'Fixture entity'),
          ('incomplete','https://www.fca.org.uk/terms','https://www.fca.org.uk/offer',null)
        ) v(label,terms,source,entity) where slug='phase2-fixture-01';""")
        offer_endpoint="/rest/v1/broker_promotions?select=title&title=like.Phase2%20fixture*&order=title"
        for token in (None,local_token("desktop-member@test.local")[0]):
            status,rows=local_rest(offer_endpoint,token)
            assert status==200 and [r["title"] for r in rows]==["Phase2 fixture valid offer"], "Public offer REST eligibility mismatch"
        staff_token,_=local_token("desktop-admin@test.local")
        status,rows=local_rest(offer_endpoint,staff_token)
        assert status==200 and len(rows)==10,"Staff offer management access not preserved"
        sql("""begin;set local role anon;
        do $offer_scope$ begin
         if (select count(*) from broker_promotions where title like 'Phase2 fixture %')<>1 then raise exception 'Public offer evidence policy mismatch';end if;
         if not exists(select 1 from broker_promotions where title='Phase2 fixture valid offer') then raise exception 'Eligible public offer unavailable';end if;
        end; $offer_scope$;rollback;""")
        for route in ("/broker-promotions?q=Phase2%20fixture","/brokers/phase2-fixture-01"):
            g.goto(BASE+route)
            expect(g.get_by_text("Phase2 fixture valid offer",exact=True)).to_be_visible()
            expect(g.get_by_text("Fixture offering entity",exact=False)).to_be_visible()
            expect(g.get_by_text("Fixture jurisdiction only",exact=False)).to_be_visible()
            for label in ("expired","placeholder","unverified","restricted","invalid-terms","credentials","numeric-host","missing-source","incomplete"):
                expect(g.get_by_text("Phase2 fixture "+label,exact=True)).to_have_count(0)
        g.goto(BASE+"/brokers/phase2-fixture-02")
        expect(g.locator("#broker-regulation")).to_contain_text("Fixture legal entity")
        expect(g.locator("#broker-regulation")).to_contain_text("Evidence incomplete")
        expect(g.locator("#broker-regulation")).to_contain_text("Source unavailable")
        passed("public promotion and profile evidence acceptance, expiry and placeholder exclusion")
        # The regulator permission migration must leave its discovered feed disabled.
        assert sql("select count(*) from news_sources where feed_url='https://www.fca.org.uk/news/warnings/rss.xml' and not enabled and not collection_permitted and not auto_publish")=="1"
        assert sql("select count(*) from claim_due_sources(1,120,(select id from news_sources where feed_url='https://www.fca.org.uk/news/warnings/rss.xml' limit 1))")=="0"
        # Public projection of published/dated/official notices only; no external fetch.
        assert sql("select count(*) from news_articles where slug like 'phase2-warning-fixture-%'")=="0"
        try:
            sql("insert into news_articles(news_type,slug,title,category_id,original_url,original_published_at,status,published_at,is_sample) select 'broker','phase2-warning-fixture-'||v.label,'Phase2 isolated warning '||v.label,c.id,v.url,now()-interval '1 day',v.status,case when v.status='published' then now()-interval '1 hour' else null end,false from news_categories c cross join (values ('reviewed','https://www.fca.org.uk/news/warnings/fixture-only','published'),('pending','https://www.fca.org.uk/news/warnings/fixture-pending','pending_review'),('external','https://example.com/warning','published')) v(label,url,status) where c.slug='scam-alerts';")
            g.goto(BASE+"/broker-warnings")
            notices=g.get_by_role("region",name="Reviewed regulator notices")
            expect(notices.get_by_text("Phase2 isolated warning reviewed",exact=True)).to_be_visible()
            expect(notices.get_by_text("Phase2 isolated warning pending",exact=True)).to_have_count(0)
            expect(notices.get_by_text("Phase2 isolated warning external",exact=True)).to_have_count(0)
            expect(notices.get_by_role("link",name="Official notice").filter(has_text="Official notice").first).to_have_attribute("href","https://www.fca.org.uk/news/warnings/fixture-only")
            passed("disabled unpermitted regulator source and reviewed notice projection")
        finally:
            sql("delete from news_articles where slug like 'phase2-warning-fixture-%';")
        broker_id=sql("select id from brokers where slug='phase2-fixture-01'")
        sample_id=sql("select id from brokers where slug='atlas-fx'")
        follow_url=BASE+"/api/brokers/follow"
        review_url=BASE+"/api/brokers/reviews"
        headers={"Origin":BASE}
        assert g.request.post(follow_url,data={"broker_id":broker_id},headers=headers).status==401
        assert m.request.post(follow_url,data={"broker_id":sample_id},headers=headers).status==404
        assert m.request.post(follow_url,data={"broker_id":broker_id},headers={"Origin":"https://cross-site.invalid"}).status==403
        for notify in (True,False):
            assert m.request.post(follow_url,data={"broker_id":broker_id,"notify":notify},headers=headers).status==200
            state=m.request.get(follow_url+"?broker_id="+broker_id).json()
            assert state=={"following":True,"notify":notify}
        assert sql("select count(*) from favourite_brokers where broker_id='"+broker_id+"'")=="1"
        assert m.request.delete(follow_url,data={"broker_id":broker_id},headers=headers).status==200
        assert m.request.get(follow_url+"?broker_id="+broker_id).json()["following"] is False
        passed("broker follow eligibility, CSRF, idempotent follow, notifications and unfollow")
        old_review_flag=sql("select enabled::text from feature_flags where key='user_reviews'")
        review={"broker_id":broker_id,"rating":4,"title":"Phase2 fixture moderated review","body":"A synthetic isolated test review, never intended for public publication."}
        try:
            sql("update feature_flags set enabled=false where key='user_reviews'")
            assert m.request.post(review_url,data=review,headers=headers).status==403
            sql("update feature_flags set enabled=true where key='user_reviews'")
            assert g.request.post(review_url,data=review,headers=headers).status==401
            assert m.request.post(review_url,data={**review,"broker_id":sample_id},headers=headers).status==404
            assert m.request.post(review_url,data=review,headers=headers).status==201
            assert m.request.post(review_url,data=review,headers=headers).status==409
            review_id=sql("select id from broker_reviews where broker_id='"+broker_id+"' and title='Phase2 fixture moderated review' and status='pending'")
            assert review_id
            g.goto(BASE+"/brokers/phase2-fixture-01")
            expect(g.get_by_text(review["title"],exact=True)).to_have_count(0)
            a.goto(BASE+"/admin/r/reviews/"+review_id)
            a.locator("#f-status").select_option("approved")
            a.get_by_role("button",name="Save",exact=True).click()
            expect(a.get_by_role("status").filter(has_text=re.compile(r"^Saved\.$"))).to_be_visible(timeout=15000)
            assert sql("select status from broker_reviews where id='"+review_id+"'")=="approved"
            g.goto(BASE+"/brokers/phase2-fixture-01")
            expect(g.locator("p").filter(has_text=review["title"])).to_be_visible()
            passed("review flag, sample rejection, duplicate rejection, private pending and actual admin approval")
            # Direct PostgREST boundary: real isolated GoTrue tokens, never service-role.
            member_token,member_id=local_token("desktop-member@test.local")
            other_token,other_id=local_token("desktop-admin@test.local")
            target=sql("select id from brokers where slug='phase2-fixture-03'")
            follow="/rest/v1/favourite_brokers"
            reviews="/rest/v1/broker_reviews"
            filt="?broker_id=eq."+target
            own={"broker_id":target,"user_id":member_id,"notify":True}
            other={"broker_id":target,"user_id":other_id,"notify":False}
            assert local_rest(follow,None,"POST",own)[0] in (401,403)
            assert local_rest(follow,member_token,"POST",other)[0]==403
            assert local_rest(follow,member_token,"POST",{**own,"broker_id":sample_id})[0]==403
            assert local_rest(follow,other_token,"POST",other)[0]==201
            # Independently check the exact owner and role before the REST assertion.
            # Keep the cross-account read assertion strict; do not expose tokens or rows.
            assert member_id!=other_id,"Disposable member and administrator identities unexpectedly match"
            assert sql("select count(*) from favourite_brokers where broker_id='"+target+"' and user_id='"+member_id+"'")=="0","Unexpected member-owned follow fixture before cross-account check"
            assert sql("select count(*) from favourite_brokers where broker_id='"+target+"' and user_id='"+other_id+"'")=="1","Administrator follow fixture missing"
            status,detail=local_rest(follow+filt,member_token,diagnostic=True)
            assert status==200 and detail==[], "Cross-account follow read: HTTP "+str(status)+", "+("rows="+str(len(detail)) if isinstance(detail,list) else "code="+str(detail)[:12])
            assert local_rest(follow+filt+"&user_id=eq."+other_id,member_token,"PATCH",{"notify":True})==(200,[])
            assert local_rest(follow+filt+"&user_id=eq."+other_id,member_token,"DELETE")==(200,[])
            assert local_rest(follow,member_token,"POST",own)[0]==201
            status,rows=local_rest(follow+filt,member_token)
            assert status==200 and len(rows)==1 and rows[0]["user_id"]==member_id
            assert sql("select notify::text from favourite_brokers where broker_id='"+target+"' and user_id='"+other_id+"'")=="false"
            direct={**review,"broker_id":target,"user_id":member_id,"review_type":"user","status":"pending","title":"Phase2 direct review fixture"}
            assert local_rest(reviews,None,"POST",direct)[0] in (401,403)
            invalid_cases=(("foreign owner",{**direct,"user_id":other_id}),("self approval",{**direct,"status":"approved"}),("editorial impersonation",{**direct,"review_type":"editorial"}),("sample broker",{**direct,"broker_id":sample_id}),("fractional rating",{**direct,"rating":2.5}),("missing rating",{**direct,"rating":None}),("rating outside bounds",{**direct,"rating":6}),("short title",{**direct,"title":"x"}),("short body",{**direct,"body":"x"}))
            for case,invalid in invalid_cases:
                count_before=sql("select count(*) from broker_reviews")
                status,detail=local_rest(reviews,member_token,"POST",invalid,diagnostic=True)
                count_after=sql("select count(*) from broker_reviews")
                code=detail if isinstance(detail,str) else "none"
                assert status==403 and count_before==count_after, f"Direct review rejection {case}: HTTP {status}, database code {code}, unchanged={count_before==count_after}"
            assert m.request.post(review_url,data={**review,"broker_id":target,"rating":2.5},headers=headers).status==400
            assert sql("select count(*) from broker_reviews where broker_id='"+target+"' and user_id='"+member_id+"'")=="0"
            sql("update feature_flags set enabled=false where key='user_reviews'")
            assert local_rest(reviews,member_token,"POST",direct)[0]==403
            sql("update feature_flags set enabled=true where key='user_reviews'")
            status,rows=local_rest(reviews,member_token,"POST",direct)
            assert status==201 and len(rows)==1
            direct_id=rows[0]["id"]
            assert local_rest(reviews,member_token,"POST",direct)[0]==409
            assert local_rest(reviews+"?id=eq."+direct_id,None)==(200,[])
            assert local_rest(reviews+"?id=eq."+direct_id,member_token,"PATCH",{"status":"approved"})[0] in (200,403)
            assert sql("select status from broker_reviews where id='"+direct_id+"'")=="pending"
            status,rows=local_rest(reviews,other_token,"POST",{**direct,"user_id":other_id,"title":"Phase2 staff pending fixture"})
            assert status==201
            assert local_rest(reviews+"?id=eq."+rows[0]["id"],member_token)==(200,[])
            sql("update brokers set status='archived' where id='"+target+"'")
            assert local_rest(follow+filt+"&user_id=eq."+member_id,member_token,"PATCH",{"notify":False})[0]==403
            assert local_rest(follow+filt+"&user_id=eq."+member_id,member_token,"DELETE")[0]==200
            assert sql("select count(*) from favourite_brokers where broker_id='"+target+"' and user_id='"+member_id+"'")=="0"
            sql("update brokers set status='active' where id='"+target+"'")
            sql("update profiles set status='suspended' where id='"+member_id+"'")
            try:
                assert local_rest(follow,member_token,"POST",own)[0]==403
                assert local_rest(reviews,member_token,"POST",{**direct,"broker_id":sql("select id from brokers where slug='phase2-fixture-04'")})[0]==403
            finally:
                sql("update profiles set status='active' where id='"+member_id+"'")
            passed("direct REST RLS ownership, pending visibility, moderation refusal, duplicate, feature flag, retired and suspended eligibility")
            # Verify the member-facing management page, not only its REST boundary.
            ui_broker=sql("select id from brokers where slug='phase2-fixture-04'")
            assert m.request.post(follow_url,data={"broker_id":ui_broker,"notify":True},headers=headers).status==200
            m.goto(BASE+"/dashboard/brokers")
            row=m.locator("li").filter(has_text="Phase2 Fixture 04")
            expect(row.get_by_role("button",name="Turn off notifications")).to_be_visible()
            row.get_by_role("button",name="Turn off notifications").click()
            expect(row.get_by_role("button",name="Turn on notifications")).to_be_visible(timeout=15000)
            assert sql("select notify::text from favourite_brokers where broker_id='"+ui_broker+"' and user_id='"+member_id+"'")=="false"
            expect(m.locator('a[href="/brokers/atlas-fx"]')).to_have_count(0)
            sql("update brokers set status='archived' where id='"+ui_broker+"'")
            m.goto(BASE+"/dashboard/brokers")
            retired=m.locator("li").filter(has_text="Unavailable broker")
            expect(retired).to_have_count(1)
            expect(retired.get_by_role("button",name="Turn on notifications")).to_have_count(0)
            retired.get_by_role("button",name="Following",exact=True).click()
            expect(retired).to_have_count(0,timeout=15000)
            assert sql("select count(*) from favourite_brokers where broker_id='"+ui_broker+"' and user_id='"+member_id+"'")=="0"
            passed("member dashboard notification preference and retired broker removal through UI")
        finally:
            sql("update feature_flags set enabled="+("true" if old_review_flag=="true" else "false")+" where key='user_reviews'")

        assert not errors, "; ".join(errors)
        passed("component acceptance without browser runtime errors")
    finally:
        if broker_fixture_created:
            sql("delete from brokers where slug like 'phase2-fixture-%';")
        if fixture_created:
            sql("delete from public.fx_reference_rates where period between date '2001-01-01' and date '2001-01-06';")
        if "social" in changed:section_save(a,"Social & promotion cards",social,visible=social_visible)
        if "daily" in changed:section_save(a,"Daily free content tools",daily,visible=daily_visible)
        if "updates" in changed:section_save(a,"Today\u0027s updates panels",updates,visible=updates_visible)
        if "theme" in changed:section_save(a,"Theme colours",theme,field="value")
        browser.close()
print("PASS: isolated desktop component and CMS acceptance")
