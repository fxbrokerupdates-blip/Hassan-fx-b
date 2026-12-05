import {directRegisterNote} from "@/lib/data/regulator-current-observation";
import type {LicenseEvidence} from "@/lib/data/broker-license-rules";
export function DirectRegisterNote({slug,record}:{slug:string;record:LicenseEvidence}){
 const note=directRegisterNote(slug,record);
 if(!note)return null;
 return <div className="mt-2 max-w-sm whitespace-normal text-xs text-muted"><p>Direct register observation · {note.date}</p><p>{note.summary}</p><a href={note.source} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 underline">{note.label}</a></div>;
}
