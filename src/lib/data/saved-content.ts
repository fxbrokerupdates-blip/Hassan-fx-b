import "server-only";
import type {SupabaseClient} from "@supabase/supabase-js";

type SavedRef={content_type:string;content_id:string};
type Display={title:string;href:string};
const kinds=["article","broker","banner_prompt","video_script","ai_generation"] as const;
/** Resolve current accessible content, never reuse stale user-supplied or synthetic titles.
 * Saved rows remain removable even when their underlying content is unavailable. */
export async function savedContentDisplay(db:SupabaseClient,rows:SavedRef[],owner:string,allowed:{prompts:boolean;scripts:boolean;ai:boolean}){
 const displays=new Map<string,Display>();
 await Promise.all(kinds.map(async kind=>{
  if((kind==="banner_prompt"&&!allowed.prompts)||(kind==="video_script"&&!allowed.scripts)||(kind==="ai_generation"&&!allowed.ai))return;
  const ids=[...new Set(rows.filter(r=>r.content_type===kind).map(r=>r.content_id))];
  if(!ids.length)return;
  const table={article:"news_articles",broker:"brokers",banner_prompt:"banner_prompts",video_script:"video_scripts",ai_generation:"ai_generations"}[kind];
  // Chunk the URL query to avoid a long URL when resolving the saved collection.
  for(let offset=0;offset<ids.length;offset+=40){
   let q=db.from(table).select(kind==="broker"?"id,name,slug":kind==="article"?"id,title,slug":"id,title").in("id",ids.slice(offset,offset+40));
   if(kind==="broker")q=q.eq("status","active").eq("is_sample",false);
   else if(kind==="ai_generation")q=q.eq("user_id",owner);
   else q=q.eq("status","published").eq("is_sample",false).lte("published_at",new Date().toISOString());
   const {data,error}=await q;if(error)continue;
   for(const row of (data??[]) as unknown as {id:string;slug?:string;name?:string;title?:string}[]){
    const title=row.title??row.name;if(!title)continue;
    const href=kind==="article"&&row.slug?"/news/"+row.slug:kind==="broker"&&row.slug?"/brokers/"+row.slug:kind==="banner_prompt"?"/dashboard/prompts#prompt-"+row.id:kind==="video_script"?"/dashboard/scripts#script-"+row.id:kind==="ai_generation"?"/dashboard/history?id="+row.id:null;
    if(href)displays.set(kind+":"+row.id,{title,href});
   }
  }
 }));
 return (row:SavedRef)=>displays.get(row.content_type+":"+row.content_id);
}
