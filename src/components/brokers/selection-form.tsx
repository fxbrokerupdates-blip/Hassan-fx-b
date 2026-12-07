"use client";
import {createContext,useContext,useState,type ReactNode} from "react";
const SelectionCount=createContext(0);
export function BrokerCompareSubmit({className}:{className:string}){
 const count=useContext(SelectionCount);
 return <button type="submit" className={className} data-compare-submit>Compare selected ({count})</button>;
}
export function BrokerSelectionForm({children,selectedCount,className}:{children:ReactNode;selectedCount:number;className:string}){
 const [count,setCount]=useState(selectedCount);
 return <SelectionCount.Provider value={count}><form action="/brokers" className={className} onChange={e=>{const target=e.target;if(!(target instanceof HTMLInputElement)||target.name!=="compare")return;const checked=e.currentTarget.querySelectorAll('input[name="compare"]:checked,input[name="compare"][type="hidden"]').length;if(checked>3){target.checked=false;setCount(3);}else setCount(checked);}} onSubmit={e=>{const checked=e.currentTarget.querySelectorAll('input[name="compare"]:checked,input[name="compare"][type="hidden"]').length;if(checked>3)e.preventDefault();}}>
 {children}<span className="sr-only" aria-live="polite">{count} of 3 brokers selected</span>
 </form></SelectionCount.Provider>;
}
