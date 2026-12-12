"""Bounded approved-feed transport fallback. No permission bypass or new registration."""
import collections, concurrent.futures, datetime, json, re, time
import news_bulk_discovery as base
import news_rights_runner as bridge

bridge.BRIDGE="https://uunqgrxixpbahftmdigc.supabase.co/functions/v1/fx-news-host-collector"
bridge.AUD="fx-news-host-collector-development"

def collect(j):
    out=dict(p_source=j["source_id"],p_lease=j["lease"],p_status="transport_failed",p_http=None,p_xml=None,p_fetch_completed_at=None)
    try:
        u=j["endpoint"];p=base.url_parts(u)
        code,_,robots=base.fetch("https://"+p.hostname+"/robots.txt")
        if code==429 or code>=500:return out
        if code!=404 and (code!=200 or not base.robots_rules(robots.decode("utf-8",errors="replace"),u)):
            out.update(p_status="robots_restricted");return out
        code,meta,body=base.fetch(u)
        out["p_http"]=code
        if code!=200:out.update(p_status="http_failed");return out
        if not re.search("xml|rss|atom",meta.get("content-type",""),re.I):
            out.update(p_status="invalid_feed_content_type");return out
        if re.search(br"<!\s*(DOCTYPE|ENTITY)",body,re.I):
            out.update(p_status="invalid_feed_content_type");return out
        xml=body.decode("utf-8",errors="strict")
        out.update(p_status="ok",p_xml=xml,p_fetch_completed_at=datetime.datetime.now(datetime.timezone.utc).isoformat())
    except Exception:pass
    return out

def main():
    started=time.monotonic();jobs=bridge.call("claim")
    if not isinstance(jobs,list) or len(jobs)>10:raise RuntimeError("invalid collection claim")
    if not jobs:print("HOST_COLLECT no eligible work",flush=True);return
    status=collections.Counter();valid=inserted=headlines=0
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for f in concurrent.futures.as_completed([pool.submit(collect,j) for j in jobs]):
            # No article XML, credentials or publisher body in public logs.
            result=bridge.call("finish",f.result());status[result["status"]]+=1
            valid+=int(result.get("valid",0));inserted+=int(result.get("inserted",0));headlines+=int(result.get("live_headlines_added",0))
    print("HOST_COLLECT",json.dumps(dict(claimed=len(jobs),states=dict(status),valid=valid,inserted=inserted,headlines=headlines,seconds=round(time.monotonic()-started,1))),flush=True)
if __name__=="__main__":main()
