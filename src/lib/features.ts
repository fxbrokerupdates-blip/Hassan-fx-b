import "server-only";
import {cache} from "react";
import {getViewer} from "@/lib/auth";
import {createSupabaseServer} from "@/lib/supabase/server";
import {isSupabaseConfigured} from "@/lib/env";
import {DEFAULT_FLAGS} from "@/lib/defaults";
export type MemberFeature="banner_prompts"|"video_scripts"|"ai_studio"|"saved_content"|"notifications";
/** Global and per-member feature access. Guests retain public preview access.
 * A configured database read failure fails closed. */
export const memberFeatureEnabled=cache(async(key:MemberFeature):Promise<boolean>=>{
 if(!isSupabaseConfigured)return DEFAULT_FLAGS[key]===true;
 const [db,viewer]=await Promise.all([createSupabaseServer(),getViewer()]);
 const global=await db.from("feature_flags").select("enabled").eq("key",key).maybeSingle();
 if(global.error||!(global.data?.enabled??DEFAULT_FLAGS[key]))return false;
 if(!viewer)return true;
 if(viewer.profile?.status!=="active")return false;
 const {data,error}=await db.from("user_feature_access").select("enabled").eq("user_id",viewer.id).eq("feature_key",key).maybeSingle();
 return !error&&data?.enabled!==false;
});
