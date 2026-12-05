import { z } from "zod";
import { createSupabaseServer } from "@/lib/supabase/server";
import { getViewer } from "@/lib/auth";
import {memberFeatureEnabled} from "@/lib/features";
import {rateLimit} from "@/lib/security/rate-limit";
import { error, json, parseBody, sameOrigin } from "@/lib/security/http";

const Body = z.object({
  content_type: z.enum(["article", "banner_prompt", "video_script", "ai_generation", "broker"]),
  content_id: z.string().uuid(),
  title: z.string().max(300).optional(),
});

async function guard(req: Request) {
  if (!sameOrigin(req)) return { res: error("Forbidden", 403) };
  const viewer=await getViewer();
  if(!viewer)return {res:error("Please log in",401)};
  if(viewer.profile?.status!=="active"||!await memberFeatureEnabled("saved_content"))return {res:error("Saved content is unavailable for this account",403)};
  const userId=viewer.id;
  if(!await rateLimit(`saved:${userId}`,60,60))return {res:error("Too many saved-content requests",429)};
  const { data, error: err } = await parseBody(req, Body, 2_000);
  if (!data) return { res: error(err ?? "Invalid input") };
  return { userId, data };
}

/** Save an item. RLS guarantees users can only write their own rows. */
export async function POST(req: Request) {
  const g = await guard(req);
  if (g.res) return g.res;
  const supabase = await createSupabaseServer();
  const {content_type,content_id}=g.data!;
  const feature=content_type==="banner_prompt"?"banner_prompts":content_type==="video_script"?"video_scripts":content_type==="ai_generation"?"ai_studio":null;
  if(feature&&!await memberFeatureEnabled(feature))return error("Item unavailable",403);
  const table={article:"news_articles",banner_prompt:"banner_prompts",video_script:"video_scripts",ai_generation:"ai_generations",broker:"brokers"}[content_type];
  let eligible=supabase.from(table).select(content_type==="broker"?"id,name":"id,title").eq("id",content_id);
  if(content_type==="broker")eligible=eligible.eq("status","active").eq("is_sample",false);else if(content_type==="ai_generation")eligible=eligible.eq("user_id",g.userId!);else eligible=eligible.eq("status","published").eq("is_sample",false).lte("published_at",new Date().toISOString());
  const {data:source,error:sourceError}=await eligible.maybeSingle();if(sourceError)return error("Could not verify item",503);if(!source)return error("Item unavailable",404);const record=source as unknown as {title?:string;name?:string};
  const { error: dbErr } = await supabase.from("saved_content")
    .upsert({ user_id: g.userId, content_type: g.data!.content_type, content_id: g.data!.content_id, title: (record.title??record.name??"").slice(0,300)||null },
      { onConflict: "user_id,content_type,content_id", ignoreDuplicates: true });
  if (dbErr) return error("Could not save", 500);
  if (g.data!.content_type === "ai_generation") {
    await supabase.from("ai_generations").update({ is_saved: true }).eq("id", g.data!.content_id).eq("user_id", g.userId!);
  }
  return json({ ok: true, saved: true });
}

export async function DELETE(req: Request) {
  const g = await guard(req);
  if (g.res) return g.res;
  const supabase = await createSupabaseServer();
  const {error:dbErr}=await supabase.from("saved_content").delete().eq("user_id", g.userId!).eq("content_type", g.data!.content_type).eq("content_id", g.data!.content_id);if(dbErr)return error("Could not remove saved item",500);
  if (g.data!.content_type === "ai_generation") {
    await supabase.from("ai_generations").update({ is_saved: false }).eq("id", g.data!.content_id).eq("user_id", g.userId!);
  }
  return json({ ok: true, saved: false });
}
