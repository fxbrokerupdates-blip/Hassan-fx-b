"""Collect official-header logo *candidates* for the frozen 92-broker queue.

No database writes, no publication, no automatic permission or approval.
Run each shard independently with a clean unauthenticated browser.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
QUEUE = ROOT / "research/broker-production-remaining-queue-2026-12-09.json"
PNG = b"\x89PNG\r\n\x1a\n"
SELECTOR = ('header img, header svg, nav img, nav svg, '
            'a[href="/"] img, a[href="/"] svg, '
            '[class*="logo"] img, [class*="logo"] svg, '
            'img[alt*="logo" i], img[src*="logo" i]')

def host(url):
    parsed = urlsplit(url)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError("HTTPS publisher URL required")
    return parsed.hostname.lower().removeprefix("www.")

def load_queue():
    rows = json.loads(QUEUE.read_text())["logoQueue"]
    assert len(rows) == 92
    assert len({r["slug"] for r in rows}) == 92
    for row in rows:
        assert re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", row["slug"])
        host(row["website_url"])
    return rows

def inspect(page, row, output):
    result = {"slug": row["slug"], "source": row["website_url"],
              "state": "unavailable", "approval": "pending_manual_review",
              "candidates": []}
    try:
        response = page.goto(row["website_url"], wait_until="domcontentloaded", timeout=18000)
        result["final_url"] = page.url
        result["http_status"] = response.status if response else None
        if not response or response.status >= 400 or host(page.url) != host(row["website_url"]):
            result["state"] = "blocked_or_redirected"
            return result
        page.wait_for_timeout(600)
        nodes = page.locator(SELECTOR)
        seen = set()
        for i in range(min(nodes.count(), 80)):
            if len(result["candidates"]) >= 3:
                break
            try:
                node = nodes.nth(i)
                if not node.is_visible():
                    continue
                meta = node.evaluate("""el => ({
                    tag: el.tagName, src: el.currentSrc || el.getAttribute('src'),
                    alt: el.getAttribute('alt'), cls: el.getAttribute('class'),
                    label: el.getAttribute('aria-label'),
                    parent_label: el.parentElement?.getAttribute('aria-label'),
                    rect: {w: el.getBoundingClientRect().width, h: el.getBoundingClientRect().height}
                })""")
                w, h = meta["rect"]["w"], meta["rect"]["h"]
                label = json.dumps(meta).lower()
                if not (45 <= w <= 450 and 12 <= h <= 180):
                    continue
                if "logo" not in label:
                    continue
                if re.search(r"cookie|consent|sponsor|partner|payment|regulator", label):
                    continue
                if host(page.url) != host(row["website_url"]):
                    break
                data = node.screenshot(timeout=2500, animations="disabled")
                if not data.startswith(PNG) or len(data) > 100000:
                    continue
                digest = hashlib.sha256(data).hexdigest()
                if digest in seen:
                    continue
                seen.add(digest)
                name = f"{row['slug']}-{len(seen)}.png"
                (output / name).write_bytes(data)
                result["candidates"].append({"file": name, "sha256": digest,
                                               "bytes": len(data), "element": meta})
            except Exception:
                continue
        result["state"] = "candidate_pending_review" if result["candidates"] else "no_candidate"
    except Exception as exc:
        result["error_type"] = type(exc).__name__
    return result

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--shard", type=int, default=0)
    parser.add_argument("--shards", type=int, default=10)
    parser.add_argument("--output", type=Path, default=Path("logo-review"))
    parser.add_argument("--validate-queue", action="store_true")
    args = parser.parse_args()
    rows = load_queue()
    if args.validate_queue:
        print(json.dumps({"targets": len(rows), "approval": "none"}))
        return
    if not 1 <= args.shards <= 92 or not 0 <= args.shard < args.shards:
        parser.error("invalid shard")
    from playwright.sync_api import sync_playwright
    args.output.mkdir(parents=True, exist_ok=True)
    results = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch()
        for row in rows[args.shard::args.shards]:
            context = browser.new_context(viewport={"width": 1440, "height": 900},
                                          accept_downloads=False, service_workers="block")
            try:
                record = inspect(context.new_page(), row, args.output)
                results.append(record)
                print(row["slug"], record["state"], len(record["candidates"]), flush=True)
            finally:
                context.close()
        browser.close()
    (args.output / "manifest.json").write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps({"targets": len(results), "candidates": sum(len(r["candidates"]) for r in results),
                      "approved": 0, "published": 0}))

if __name__ == "__main__":
    main()
