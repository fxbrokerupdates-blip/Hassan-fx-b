/** Stable keyset traversal of public sitemap rows. A short page is not EOF:
 * a lower server-side PostgREST row cap may have truncated that response.
 * Refuse partial output on a broken cursor, page error or unsupported size. */
export const SITEMAP_PAGE_SIZE=500;
export async function collectSitemapRows<T extends {slug:string}>(
 fetchPage:(after:string|null,limit:number)=>PromiseLike<{data:T[]|null;error:unknown}>,
 maxRows=50000,
 maxPages=300,
):Promise<T[]>{
 const all:T[]=[];const seen=new Set<string>();let after:string|null=null;
 for(let page=0;page<maxPages;page++){
  const result=await fetchPage(after,SITEMAP_PAGE_SIZE);
  if(result.error||!Array.isArray(result.data)||result.data.length>SITEMAP_PAGE_SIZE)throw Error("Public sitemap page unavailable");
  if(!result.data.length)return all;
  for(const row of result.data){
   if(typeof row.slug!=="string"||!row.slug||seen.has(row.slug))throw Error("Public sitemap cursor invalid");
   seen.add(row.slug);all.push(row);
   if(all.length>maxRows)throw Error("Public sitemap requires partitioning");
  }
  after=result.data[result.data.length-1].slug;
 }
 throw Error("Public sitemap pagination limit exceeded");
}
