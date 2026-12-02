"use client";
import {useState,useTransition} from "react";
import {suggestNewsClassificationAction} from "@/app/admin/news-classification-action";
import type {AiNewsSuggestion} from "@/lib/news/ai-classification";
export function NewsClassification({id}:{id:string}){
 const [pending,start]=useTransition(),[suggestion,setSuggestion]=useState<AiNewsSuggestion|null>(null),[error,setError]=useState("");
 return <div className="mt-3 space-y-2"><button type="button" disabled={pending} className="btn-outline h-9 w-full px-2 text-xs" onClick={()=>start(async()=>{setError("");setSuggestion(null);try{const result=await suggestNewsClassificationAction(id);setError(result.error??"");setSuggestion(result.suggestion??null);}catch{setError("Classification unavailable or not authorized.");}})}>{pending?"Classifying…":"Suggest AI classification"}</button>
 <p className="text-xs text-muted">Advisory only. Requires enabled, permission-reviewed source processing and an approved free AI profile. No article is changed or published.</p>
 {error&&<p role="alert" className="text-xs text-amber-300">{error}</p>}
 {suggestion&&<div role="status" className="space-y-1 text-xs"><dl className="space-y-1"><div><dt className="inline font-semibold">Market: </dt><dd className="inline">{suggestion.market??"Uncertain"}</dd></div><div><dt className="inline font-semibold">Editorial impact: </dt><dd className="inline">{suggestion.market_impact??"Uncertain"}</dd></div><div><dt className="inline font-semibold">Priority: </dt><dd className="inline">{suggestion.priority}</dd></div></dl><p>{suggestion.reason}</p><p>Review and set the fields in the existing article form manually.</p></div>}</div>;
}
