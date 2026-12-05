import {isPublicOfferEvidence} from "@/lib/data/broker-promotion-rules";
import Link from "next/link";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
export const dynamic="force-dynamic";
import { z } from "zod";
import { requireUser } from "@/lib/auth";
import { createSupabaseServer } from "@/lib/supabase/server";
import { rateLimit } from "@/lib/security/rate-limit";
const profileSchema=z.object({display_name:z.string().trim().min(2).max(100),region:z.string().trim().min(2).max(100),bio:z.string().trim().max(1000),consent:z.literal("yes")});
const evidenceSchema=z.object({source_url:z.string().trim().url().max(500).refine(v=>{try{const u=new URL(v);return u.protocol==="https:"&&!u.username&&!u.password;}catch{return false;}}),evidence_note:z.string().trim().min(20).max(1000)});
async function submitEvidence(form:FormData){"use server";
 const viewer=await requireUser("/dashboard/ib");
 if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at)redirect("/dashboard/ib?result=verify");
 const parsed=evidenceSchema.safeParse(Object.fromEntries(form));if(!parsed.success)redirect("/dashboard/ib?result=invalid");
 const db=await createSupabaseServer();
 const {data,error}=await db.from("ib_verification_evidence").upsert({...parsed.data,user_id:viewer.id,publish_review_status:form.get("publish_review_status")==="yes",public_review_confirmed:false,status:"pending",submitted_at:new Date().toISOString(),reviewed_at:null,reviewed_by:null,review_note:null},{onConflict:"user_id"}).select("user_id").single();
 if(!error&&data){revalidatePath("/dashboard/ib");revalidatePath("/admin/ib");}
 redirect("/dashboard/ib?result="+(error||!data?"failed":"evidence"));
}
const requestSchema=z.object({program_id:z.string().uuid(),message:z.string().trim().min(10).max(1500)});
async function saveProfile(form:FormData){"use server";
 const viewer=await requireUser("/dashboard/ib");
 if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at) redirect("/dashboard/ib?result=verify");
 const parsed=profileSchema.safeParse(Object.fromEntries(form));if(!parsed.success)redirect("/dashboard/ib?result=invalid");
 const {consent,...profile}=parsed.data; if(consent!=="yes")redirect("/dashboard/ib?result=invalid");
 const db=await createSupabaseServer();
 const {data,error}=await db.from("ib_directory_profiles").upsert({...profile,user_id:viewer.id,status:"pending",updated_at:new Date().toISOString()},{onConflict:"user_id"}).select("user_id").single();
 redirect("/dashboard/ib?result="+(error||!data?"failed":"profile"));
}
async function submitRequest(form:FormData){"use server";
 const viewer=await requireUser("/dashboard/ib");
 if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at)redirect("/dashboard/ib?result=verify");
 const parsed=requestSchema.safeParse(Object.fromEntries(form));if(!parsed.success)redirect("/dashboard/ib?result=invalid");
 if(!await rateLimit(`ib-enquiry:${viewer.id}`,60,5))redirect("/dashboard/ib?result=rate");
 const db=await createSupabaseServer();
 const {data:program,error:lookup}=await db.from("ib_programs").select("id").eq("id",parsed.data.program_id).eq("active",true).maybeSingle();if(lookup||!program)redirect("/dashboard/ib?result=failed");
 const {data,error}=await db.from("ib_partnership_requests").insert({...parsed.data,user_id:viewer.id,status:"pending"}).select("id").single();
 redirect("/dashboard/ib?result="+(error||!data?"failed":"request"));
}
async function consentForward(form:FormData){"use server";
 const viewer=await requireUser("/dashboard/ib");
 if(!viewer.profile?.email_verified_at||form.get("consent")!=="yes")redirect("/dashboard/ib?result=invalid");
 const parsed=z.object({request_id:z.string().uuid(),contact_id:z.string().uuid(),recipient:z.string().email().max(254),source_url:z.string().url().max(2048),email:z.string().email().max(254),message:z.string().min(10).max(1500)}).safeParse(Object.fromEntries(form));
 if(!parsed.success)redirect("/dashboard/ib?result=invalid");
 const v=parsed.data;const db=await createSupabaseServer();
 const {data,error}=await db.rpc("consent_ib_forward",{p_request:v.request_id,p_contact:v.contact_id,p_recipient:v.recipient,p_source:v.source_url,p_email:v.email,p_message:v.message});
 redirect("/dashboard/ib?result="+(!error&&data===true?"forward_consent":"failed"));
}
async function cancelForward(form:FormData){"use server";
 await requireUser("/dashboard/ib");
 const id=z.string().uuid().safeParse(form.get("request_id"));if(!id.success)redirect("/dashboard/ib?result=invalid");
 const db=await createSupabaseServer();const {data,error}=await db.rpc("cancel_ib_forward",{p_request:id.data});
 redirect("/dashboard/ib?result="+(!error&&data===true?"forward_cancelled":"forward_late"));
}
async function removeProfile(){"use server";
 const viewer=await requireUser("/dashboard/ib");
 const db=await createSupabaseServer();const {data,error}=await db.from("ib_directory_profiles").delete().eq("user_id",viewer.id).select("user_id").maybeSingle();
 redirect("/dashboard/ib?result="+(error||!data?"failed":"removed"));
}
const messages:Record<string,string>={forward_consent:"Forwarding consent recorded. Staff approval and actual sending are still pending.",forward_cancelled:"Forwarding cancelled before dispatch.",forward_late:"Cannot cancel: dispatch may already have started, or the request is no longer pending.",evidence:"Private evidence submitted for review.",profile:"Profile sent for editorial review.",request:"Private request submitted to FX Broker Updates staff. Nothing has been sent to the broker.",rate:"Too many enquiry attempts. Please try again shortly.",removed:"Directory profile removed.",verify:"An active, email-verified account is required.",invalid:"Please check the submitted fields.",failed:"Could not save. A duplicate request or a moderation restriction may apply."};
export default async function MemberIB({searchParams}:{searchParams:Promise<{result?:string}>}){
 const viewer=await requireUser("/dashboard/ib"); const db=await createSupabaseServer();
 const [profile,programs,requests,evidence,contacts,deliveries]=await Promise.all([db.from("ib_directory_profiles").select("display_name,region,bio,status").eq("user_id",viewer.id).maybeSingle(),db.from("ib_programs").select("id,title,official_url").eq("active",true).order("title"),db.from("ib_partnership_requests").select("id,program_id,message,status,created_at").eq("user_id",viewer.id).order("created_at",{ascending:false}),db.from("ib_verification_evidence").select("source_url,evidence_note,status,review_note,publish_review_status,public_review_confirmed").eq("user_id",viewer.id).maybeSingle(),db.from("ib_forward_contacts").select("id,program_id,recipient,source_url").eq("enabled",true),db.from("ib_forward_deliveries").select("id,request_id,status,attempts,finished_at")]);
 const result=(await searchParams).result;const p=profile.data;const titles=new Map((programs.data??[]).map(p=>[p.id,p.title]));
 const deliveryMap=new Map((deliveries.data??[]).map(d=>[d.request_id,d]));
 const officialLinks=new Map((programs.data??[]).filter(p=>isPublicOfferEvidence(p.official_url)).map(p=>[p.id,p.official_url] as const));
 return <div className="space-y-5 fx-member-ib"><h1 className="section-title">My IB Center</h1><Link href="/ib-programs" className="text-gold-400">Explore partnership programs</Link>{result&&messages[result]&&<p role="status" className="card-plain p-3">{messages[result]}</p>}
 {[profile,programs,requests].some(r=>r.error)&&<p role="alert" className="text-amber-300">Some IB records could not be loaded. Please retry.</p>}
 <section aria-label="IB directory profile" className="card-plain p-4 space-y-3"><h2 className="font-semibold">IB directory profile</h2><p className="text-sm text-muted">Public display name, region and bio will become visible after staff approval. Do not include private contact details. You can remove your listing at any time.</p>{p&&<p className="text-sm">Status: {p.status}</p>}
 {(!p||p.status==="pending")&&<form action={saveProfile} className="space-y-3"><label className="block">Display name<input name="display_name" className="input" minLength={2} maxLength={100} required defaultValue={p?.display_name}/></label><label className="block">Region<input name="region" className="input" minLength={2} maxLength={100} required defaultValue={p?.region}/></label><label className="block">Bio<textarea name="bio" className="input" maxLength={1000} defaultValue={p?.bio??""}/></label><label className="flex gap-2 text-sm"><input type="checkbox" name="consent" value="yes" required/>I consent to publication of these fields if approved.</label><button className="btn-gold px-4">Submit for review</button></form>}{p&&<form action={removeProfile}><button className="btn-outline px-3">Remove my listing</button></form>}</section>
 <section aria-label="Private verification evidence" className="card-plain p-4 space-y-3"><h2 className="font-semibold">Private verification evidence</h2><p className="text-sm text-muted">Submit an official public reference and explain what it establishes. Staff review is separate from directory listing approval. Do not submit passwords, identity document numbers or financial information. These fields are never public.</p>{evidence.error?<p role="status">Evidence review is not available yet.</p>:!p?<p>Create a directory profile first.</p>:<>{evidence.data&&<><p aria-live="polite">Evidence status: {evidence.data.status}</p>{evidence.data.review_note&&<p className="text-sm break-words">{evidence.data.review_note}</p>}</>}{evidence.data?.status!=="verified"&&<form action={submitEvidence} className="space-y-3"><label className="block">Official source URL<input type="url" name="source_url" className="input" required maxLength={500} defaultValue={evidence.data?.source_url}/></label><label className="block">Evidence explanation<textarea name="evidence_note" className="input" required minLength={20} maxLength={1000} defaultValue={evidence.data?.evidence_note}/></label><label className="flex gap-2 text-sm"><input type="checkbox" name="publish_review_status" value="yes" defaultChecked={evidence.data?.publish_review_status===true}/>If approved, I consent to publishing only the fact that staff reviewed my official evidence, not the evidence itself.</label><button className="btn-gold px-4">Submit private evidence</button></form>}</>}</section>
 <section aria-label="Partnership enquiry" className="card-plain p-4 space-y-3"><h2 className="font-semibold">Partnership enquiry</h2><p className="text-sm text-muted">This is an enquiry to our staff, not an application submitted to a broker. Do not include credentials or financial details.</p><form action={submitRequest} className="space-y-3"><div><label htmlFor="ib-program" className="block">Program</label><select id="ib-program" name="program_id" className="input" required><option value="">Select program</option>{(programs.data??[]).map(p=><option key={p.id} value={p.id}>{p.title}</option>)}</select></div><label className="block">Message<textarea name="message" className="input" minLength={10} maxLength={1500} required/></label><button className="btn-gold px-4">Submit private enquiry</button></form></section>
 <section className="card-plain p-4"><h2 className="font-semibold mb-3">My enquiries</h2>{(requests.data??[]).map(r=><div key={r.id} className="border-b border-white/10 py-2 text-sm">{titles.get(r.program_id)??"Program"} · {r.status} · {r.created_at.slice(0,10)}<p className="mt-1 text-xs text-muted break-all">Internal reference: {r.id}</p><p className="text-xs text-muted">Internal moderation status only. Broker delivery not confirmed unless a provider acceptance is recorded below.</p>
 {deliveryMap.has(r.id)?<div className="space-y-2"><p>Forwarding status: {deliveryMap.get(r.id)?.status==="sent"?"Accepted by email provider (broker response not confirmed)":deliveryMap.get(r.id)?.status}</p>{["pending","approved"].includes(deliveryMap.get(r.id)?.status??"")&&deliveryMap.get(r.id)?.attempts===0&&<form action={cancelForward}><input type="hidden" name="request_id" value={r.id}/><button className="btn-outline px-3">Cancel forwarding</button></form>}</div>:!deliveries.error&&!contacts.error&&r.status!=="closed"&&viewer.profile?.email_verified_at&&viewer.email&&(contacts.data??[]).filter(c=>c.program_id===r.program_id).map(c=><form key={c.id} action={consentForward} className="space-y-2 mt-2 rounded border border-white/10 p-3">
 <input type="hidden" name="request_id" value={r.id}/><input type="hidden" name="contact_id" value={c.id}/><input type="hidden" name="recipient" value={c.recipient}/><input type="hidden" name="source_url" value={c.source_url}/><input type="hidden" name="email" value={viewer.email}/><input type="hidden" name="message" value={r.message}/>
 <p>Optional forwarding to: <strong className="break-all">{c.recipient}</strong></p><a href={c.source_url} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 break-all">Official contact source</a><p>Only your verified reply email ({viewer.email}) and this enquiry will be shared:</p><p className="whitespace-pre-wrap break-words">{r.message}</p><label className="flex gap-2"><input type="checkbox" name="consent" value="yes" required/>I explicitly consent to forwarding these exact fields to this recipient after staff review.</label><button className="btn-outline px-3">Consent to forwarding</button>
 </form>)}
 {(!deliveryMap.has(r.id)&&(contacts.error||deliveries.error||!(contacts.data??[]).some(c=>c.program_id===r.program_id)))&&<p className="text-xs text-muted">No approved forwarding destination is available.</p>}{officialLinks.has(r.program_id)?<a href={officialLinks.get(r.program_id)} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer" className="text-gold-400">Open official program details</a>:<p className="text-xs text-muted">Official program link unavailable.</p>}</div>)}{!requests.data?.length&&<p className="text-sm text-muted">No enquiries yet.</p>}</section></div>;
}
