import {directRegisterNote} from "@/lib/data/regulator-current-observation";
import {recordedDisposition,type LicenseEvidence} from "@/lib/data/broker-license-rules";
export function DirectRegisterNote({slug,record}:{slug:string;record:LicenseEvidence}){
 const note=directRegisterNote(slug,record);
 const disposition=recordedDisposition(record);
 if(!note&&!disposition)return null;
 return <div className="mt-2 max-w-sm whitespace-normal text-xs text-muted">{note&&<><p>Direct register observation · {note.date}</p><p>{note.summary}</p><a href={note.source} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 underline">{note.label}</a></>}{disposition&&<section data-regulatory-disposition className="mt-2 border-t border-white/10 pt-2"><p className="font-semibold text-amber-300">{disposition.label}</p><p>{disposition.summary}</p><p>Observed {disposition.observed}{disposition.effective&&" · Effective "+disposition.effective}</p><p>{disposition.quality}</p><a href={disposition.source} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 underline">Disposition source</a></section>}</div>;
}
