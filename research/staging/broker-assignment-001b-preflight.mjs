// Offline validation and SQL rendering only. No DB connection, no execution.
function validate(p,rows){
 const need=(b,m)=>{if(!b)throw Error(m)};
 need(p.assignment==="001-B"&&p.scope_slugs.length===30&&new Set(p.scope_slugs).size===30,"invalid scope");
 need(Array.isArray(rows)&&new Set(rows.map(x=>x.slug)).size===rows.length,"duplicate snapshot rows");
 need(p.logo_references.length===9&&new Set(p.logo_references.map(x=>x.slug)).size===9,"duplicate or missing correction");
 need(p.promotions.every(x=>x.publishable===false)&&p.publication_ready_promotions.length===0,"promotion gate");
 const out=[];
 for(const x of p.logo_references){
  need(p.scope_slugs.includes(x.slug)&&x.expected_old===null,"out of scope or non-null baseline");
  need(/^images\/brokers\/[a-z0-9-]+\.(png|webp|jpg)$/.test(x.desired),"unsafe asset path");
  const a=p.assets.find(a=>a.slug===x.slug&&a.path===x.desired&&a.sha===x.asset_sha);
  need(a&&a.blob_match&&a.byte_length_match&&a.container_length_pass&&a.width>0&&a.height>0,"asset integrity failure");
  const r=rows.find(r=>r.slug===x.slug);need(r&&r.status==="active","missing or archived broker");
  if(x.approved_for_application!==true){out.push({slug:x.slug,result:"held",desired:x.desired});continue}
  need(a.publication_accepted===true&&typeof x.approval_reference==="string"&&x.approval_reference.trim().length>0,"rights approval missing");
  need(typeof r.updated_at==="string"&&r.updated_at.length>0,"fresh row timestamp required");
  if(r.logo_url===x.desired){out.push({slug:x.slug,result:"already_applied",desired:x.desired});continue}
  need(r.logo_url===x.expected_old,"conflicting current logo");
  out.push({slug:x.slug,result:"ready",expected_old:x.expected_old,desired:x.desired,expected_updated_at:r.updated_at});
 }
 return out;
}

function renderApply(plan){const lit=s=>"'"+s.replaceAll("'","''")+"'";const ready=plan.filter(x=>x.result==="ready");if(!ready.length)return "-- NO WRITES: no accepted corrections.\n";let sql="BEGIN;\n";for(const x of ready){sql+="DO $$ BEGIN\n  UPDATE public.brokers SET logo_url = "+lit(x.desired)+" WHERE slug = "+lit(x.slug)+" AND status = 'active' AND logo_url IS NULL AND updated_at = "+lit(x.expected_updated_at)+"::timestamptz;\n  IF NOT FOUND THEN RAISE EXCEPTION 'broker changed; abort'; END IF;\nEND $$;\n"}sql+="SELECT slug, logo_url, updated_at FROM public.brokers WHERE slug IN ("+ready.map(x=>lit(x.slug)).join(", ")+") ORDER BY slug;\n-- Capture and retain returned timestamps as rollback receipt before commit.\nCOMMIT;\n";return sql}

function renderRollback(plan,receipt){const lit=s=>"'"+s.replaceAll("'","''")+"'";const ready=plan.filter(x=>x.result==="ready");if(!ready.length)return "-- NO WRITES: nothing applied.\n";if(receipt.length!==ready.length||new Set(receipt.map(x=>x.slug)).size!==ready.length)throw Error("invalid receipt");let sql="BEGIN;\n";for(const x of ready){const r=receipt.find(r=>r.slug===x.slug);if(!r||r.logo_url!==x.desired||typeof r.updated_at!=="string"||!r.updated_at)throw Error("receipt mismatch");sql+="DO $$ BEGIN\n  UPDATE public.brokers SET logo_url = NULL WHERE slug = "+lit(x.slug)+" AND status = 'active' AND logo_url = "+lit(x.desired)+" AND updated_at = "+lit(r.updated_at)+"::timestamptz;\n  IF NOT FOUND THEN RAISE EXCEPTION 'broker changed; abort rollback'; END IF;\nEND $$;\n"}return sql+"COMMIT;\n"}
export {validate, renderApply, renderRollback};
