"use client";
import { useState,useTransition } from "react";
import { setCollectionAction } from "@/app/dashboard/actions";

export function CollectionSelect({ savedId, value, collections }: { savedId: string; value: string; collections: { id: string; name: string }[] }) {
  const [pending, start] = useTransition();const [selected,setSelected]=useState(value);const [error,setError]=useState("");
  return (
    <div><select value={selected} disabled={pending || collections.length === 0} aria-label="Move to collection" className="input h-8 w-40 py-0 text-xs"
      onChange={(e) => { const v = e.target.value; start(async () => { setError("");try{const result=await setCollectionAction(savedId,v||null);if(result.error)setError(result.error);else setSelected(v);}catch{setError("Could not update collection.");} }); }}>
      <option value="">{collections.length ? "No collection" : "Create a collection"}</option>
      {collections.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
    </select>{error&&<p role="alert" className="text-xs text-red-300">{error}</p>}</div>
  );
}
