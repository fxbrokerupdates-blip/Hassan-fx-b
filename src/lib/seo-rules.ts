/** Normalize a public relative or absolute HTTP(S) URL without accepting credentials,
 * control characters, protocol-relative URLs, or other schemes. */
export function publicSeoUrl(value:string|null|undefined,site:string):string|undefined {
 if(!value||/[\u0000-\u0020\\]/.test(value))return undefined;
 if(!value.startsWith("/")&&!/^https?:\/\//i.test(value))return undefined;
 if(value.startsWith("//"))return undefined;
 try{const u=new URL(value,site);return /^https?:$/.test(u.protocol)&&!u.username&&!u.password?u.href:undefined;}catch{return undefined;}
}
export function isSelfCanonical(value:string|null|undefined,expected:string,site:string):boolean {
 if(!value)return true;
 return publicSeoUrl(value,site)===publicSeoUrl(expected,site);
}
export function xmlEscape(value:string):string{return value.replace(/[<>&'"]/g,c=>({"<":"&lt;",">":"&gt;","&":"&amp;","'":"&apos;",'"':"&quot;"}[c]!));}
export function allowIndexing(appEnv:string,vercelEnv?:string):boolean{return appEnv==="production"&&(!vercelEnv||vercelEnv==="production");}
