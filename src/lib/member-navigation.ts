/** Resolve one active destination per member navigation. */
export function activeMemberHref(pathname: string, search: URLSearchParams, items: readonly {href:string}[]): string | undefined {
  let best: {href:string;score:number} | undefined;
  for (const {href} of items) {
    const [path,query] = href.split("?");
    if (pathname !== path && (path === "/dashboard" || !pathname.startsWith(path + "/"))) continue;
    const required = [...new URLSearchParams(query).entries()];
    const matches = required.every(([key,value]) => (search.get(key) ?? "all") === value);
    const aggregateNews = path === "/dashboard/news" && required.length === 1 && required[0][0] === "type" && required[0][1] === "all";
    if (!matches && !aggregateNews) continue;
    const score = path.length * 100 + (pathname === path ? 50 : 0) + (matches ? 10 + required.length : 0);
    if (!best || score > best.score) best = {href,score};
  }
  return best?.href;
}
