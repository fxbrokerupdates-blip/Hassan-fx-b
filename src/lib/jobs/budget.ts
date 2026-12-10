/** Keep source collection within one scheduled invocation and lease budget.
 * This is a conservative request budget, not a guarantee of server execution time. */
export function sourceBatchLimit(configured:number,timeoutMs:number):number{
 const cap=Number.isFinite(configured)?Math.max(1,Math.min(50,Math.floor(configured))):1;
 const timeout=Number.isFinite(timeoutMs)?Math.max(2000,Math.min(30000,timeoutMs)):10000;
 return Math.min(cap,Math.max(1,Math.floor(120000/(timeout+5000))));
}
