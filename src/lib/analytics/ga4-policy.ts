/** GA4 receives only fixed public route labels. Never raw paths, search terms,
 * article slugs, user identifiers, titles, referrers, tokens or account data. */
export const GA4_PUBLIC_PATHS=["/","/brokers","/compare-brokers","/broker-regulation","/broker-warnings","/broker-promotions","/broker-updates","/trading-updates","/news","/economic-calendar","/market-quotes","/market-intelligence","/currency-strength","/market-sentiment","/central-banks","/macroeconomic-data","/free-tools","/trading-calculators","/ib-programs","/ib-directory","/community","/search","/about","/contact","/legal","/advertise","/newsletter","/privacy","/terms","/disclaimer","/free-tools/banner-prompts","/free-tools/video-scripts"] as const;
export function ga4Path(path:string):string|null{
 if((GA4_PUBLIC_PATHS as readonly string[]).includes(path))return path;
 if(/^\/news\/[a-z0-9-]{1,160}$/.test(path))return "/news";
 if(/^\/brokers\/[a-z0-9-]{1,160}$/.test(path))return "/brokers";
 if(/^\/category\/[a-z0-9-]{1,160}$/.test(path))return "/news";
 return null;
}
export function validGa4Id(value:string|undefined):value is string{return typeof value==="string"&&/^G-[A-Z0-9]{4,20}$/.test(value);}
export function ga4Payload(origin:string,path:string,clientId:string,sessionId:number,debug:boolean){
 if(!(GA4_PUBLIC_PATHS as readonly string[]).includes(path)||!/^\d{1,10}\.\d{1,10}$/.test(clientId)||!Number.isSafeInteger(sessionId)||sessionId<1||sessionId>4294967295)return null;
 return {client_id:clientId,consent:{ad_user_data:"DENIED",ad_personalization:"DENIED"},events:[{name:"page_view",params:{page_location:origin+path,session_id:sessionId,engagement_time_msec:1,...(debug?{debug_mode:1}:{})}}]};
}
export function ga4Mode(input:{vercel?:string;app?:string;origin:string;id?:string;secret?:string;ready?:string;previewReady?:string;previewHost?:string;testId?:string;testSecret?:string;isolated:boolean;fixture?:boolean}){
 if(input.fixture&&input.origin==="http://localhost:3100"&&!input.vercel)return {mode:"fixture" as const,origin:input.origin};
 if(input.vercel==="production"&&input.app==="production"&&input.origin==="https://forexbrokerupdates.com"&&input.ready==="1"&&validGa4Id(input.id)&&input.secret)return {mode:"production" as const,origin:input.origin,id:input.id,secret:input.secret};
 if(input.vercel==="preview"&&input.app==="preview"&&input.isolated&&input.previewReady==="1"&&/^[a-z0-9][a-z0-9-]*\.vercel\.app$/.test(input.previewHost??"")&&validGa4Id(input.id)&&validGa4Id(input.testId)&&input.testId!==input.id&&input.testSecret)return {mode:"debug" as const,origin:"https://"+input.previewHost,id:input.testId,secret:input.testSecret};
 return null;
}
