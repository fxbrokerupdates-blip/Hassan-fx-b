/** Restrict the official loader's generated URL to the exact cross-origin widget. */
export function tradingViewFrameUrl(value:unknown):string|null{
 if(typeof value!=="string"||value.length>16000)return null;
 try{
  const u=new URL(value);
  if(u.origin!=="https://www.tradingview-widget.com"||u.username||u.password||u.pathname!=="/embed-widget/advanced-chart/")return null;
  return u.href;
 }catch{return null;}
}
