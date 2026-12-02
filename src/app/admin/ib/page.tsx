import { z } from "zod";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requirePermission, assertPermission, requireUser } from "@/lib/auth";
import { createSupabaseServer } from "@/lib/supabase/server";
import { audit } from "@/lib/admin/audit";
import Link from "next/link";
export const dynamic="force-dynamic";
const schema=z.object({id:z.string().uuid(),status:z.enum(["approved","rejected","reviewed","closed"]),kind:z.enum(["profile","request"])});
async function moderate(form:FormData){"use server";
 await assertPermission("brokers.manage");
 const parsed=schema.safeParse(Object.fromEntries(form));if(!parsed.success)redirect("/admin/ib?result=invalid");
 const {id,status,kind}=parsed.data;const db=await createSupabaseServer();
 if(kind==="profile"&&status!=="approved"&&status!=="rejected")redirect("/admin/ib?result=invalid");
 if(kind==="request"&&status!=="reviewed"&&status!=="closed")redirect("/admin/ib?result=invalid");
 const table=kind==="profile"?"ib_directory_profiles":"ib_partnership_requests";
 const key=kind==="profile"?"user_id":"id";
 const {data,error}=await db.from(table).update(kind==="profile"?{status,updated_at:new Date().toISOString()}:{status}).eq(key,id).select(key).maybeSingle();
 await audit("moderate",table,id,{status},error||!data?"failure":"success");
 redirect("/admin/ib?result="+(error||!data?"failed":"saved"));
}
const evidenceDecision=z.object({id:z.string().uuid(),status:z.enum(["verified","rejected","revoked"]),review_note:z.string().trim().min(20).max(1000)});
async function reviewEvidence(form:FormData){"use server";
 await assertPermission("brokers.manage");
 const viewer=await requireUser("/admin/ib");const parsed=evidenceDecision.safeParse(Object.fromEntries(form));if(!parsed.success||parsed.data.id===viewer.id)redirect("/admin/ib?result=invalid");
 const {id,status,review_note}=parsed.data;const db=await createSupabaseServer();
 const {data,error}=await db.from("ib_verification_evidence").update({status,review_note,public_review_confirmed:status==="verified"&&form.get("public_review_confirmed")==="yes",reviewed_by:viewer.id,reviewed_at:new Date().toISOString()}).eq("user_id",id).eq("status",status==="revoked"?"verified":"pending").select("user_id,status").maybeSingle();
 const committed=!error&&data?.status===status;
 await audit("moderate","ib_verification_evidence",id,{status},committed?"success":"failure");
 if(committed){revalidatePath("/admin/ib");revalidatePath("/dashboard/ib");}
 redirect("/admin/ib?result="+(committed?"evidence_"+status:"failed"));
}
function Decision({id,kind,options}:{id:string;kind:string;options:string[]}){return <form action={moderate} className="flex flex-wrap gap-2"><input type="hidden" name="id" value={id}/><input type="hidden" name="kind" value={kind}/><select name="status" className="input" aria-label="Moderation decision">{options.map(o=><option key={o} value={o}>{o}</option>)}</select><button className="btn-outline px-3">Save</button></form>}
export default async function AdminIB({searchParams}:{searchParams:Promise<{result?:string}>}){
 await requirePermission("brokers.manage");const db=await createSupabaseServer();const [profiles,requests,programs,evidence]=await Promise.all([db.from("ib_directory_profiles").select("user_id,display_name,region,bio,status").order("updated_at",{ascending:false}).limit(100),db.from("ib_partnership_requests").select("id,program_id,message,status,created_at").order("created_at",{ascending:false}).limit(100),db.from("ib_programs").select("id,title"),db.from("ib_verification_evidence").select("user_id,source_url,evidence_note,status,review_note,publish_review_status").order("submitted_at",{ascending:false}).limit(100)]);
 const titles=new Map((programs.data??[]).map(p=>[p.id,p.title]));const result=(await searchParams).result;
 return <div className="space-y-6"><h1 className="section-title">IB Moderation</h1><Link href="/ib-programs" className="text-gold-400">Public directory</Link>{result&&<p role="status">{result==="saved"?"Moderation saved.":result==="evidence_verified"?"Evidence verified.":result==="evidence_rejected"?"Evidence rejected.":result==="evidence_revoked"?"Evidence revoked.":"Unable to save moderation."}</p>}{(profiles.error||requests.error)&&<p role="alert">Some moderation records could not be loaded.</p>}<section className="space-y-3"><h2 className="font-semibold">Directory applications</h2>{(profiles.data??[]).map(p=><article key={p.user_id} className="card-plain p-4 space-y-2"><h3>{p.display_name} · {p.region} · {p.status}</h3><p className="whitespace-pre-wrap text-sm">{p.bio}</p><Decision id={p.user_id} kind="profile" options={["approved","rejected"]}/></article>)}{!profiles.data?.length&&<p className="text-muted">No profiles.</p>}</section><section className="space-y-3"><h2 className="font-semibold">Private verification review</h2><p className="text-sm text-muted">Review the exact official evidence independently. Do not confirm identity or authorization based only on applicant claims. Public evidence-review status requires applicant consent and an explicit staff confirmation of an independently checked official source. This is not an identity certificate, regulatory authorization or endorsement.</p>{evidence.error&&<p role="alert">Evidence review unavailable.</p>}{(evidence.data??[]).map(e=><article key={e.user_id} className="card-plain p-4 space-y-2"><h3>{profiles.data?.find(p=>p.user_id===e.user_id)?.display_name??"Applicant"} · {e.status}</h3><p className="break-all text-sm">{e.source_url}</p><p className="whitespace-pre-wrap break-words text-sm">{e.evidence_note}</p>{e.review_note&&<p className="text-sm">{e.review_note}</p>}{(e.status==="pending"||e.status==="verified")&&<form action={reviewEvidence} className="space-y-2"><input type="hidden" name="id" value={e.user_id}/><label className="block">Evidence decision<select name="status" className="input">{e.status==="verified"?<option value="revoked">Revoke verification</option>:<><option value="rejected">Reject evidence</option><option value="verified">Verify reviewed evidence</option></>}</select></label><label className="block">Private review rationale<textarea name="review_note" className="input" minLength={20} maxLength={1000} required/></label>{e.status==="pending"&&e.publish_review_status&&<label className="flex gap-2 text-sm"><input type="checkbox" name="public_review_confirmed" value="yes"/>I independently checked the exact official source and confirm that public evidence-review status is accurate.</label>}<button className="btn-outline px-3">Save evidence decision</button></form>}</article>)}</section><section className="space-y-3"><h2 className="font-semibold">Private partnership enquiries</h2>{(requests.data??[]).map(r=><article key={r.id} className="card-plain p-4 space-y-2"><h3>{titles.get(r.program_id)??"Program"} · {r.status}</h3><p className="text-xs text-muted">{r.created_at.slice(0,10)}</p><p className="text-xs text-muted break-all">Internal reference: {r.id}</p><p className="text-xs text-muted">Broker delivery not confirmed.</p><p className="whitespace-pre-wrap text-sm">{r.message}</p><Decision id={r.id} kind="request" options={["reviewed","closed"]}/></article>)}{!requests.data?.length&&<p className="text-muted">No enquiries.</p>}</section></div>;
}
