import {describe,it,expect} from "vitest";
import {tradingViewFrameUrl} from "../../src/lib/data/tradingview-frame";
describe("TradingView isolation",()=>{
 it("allows only the exact external widget document",()=>{
  const u="https://www.tradingview-widget.com/embed-widget/advanced-chart/?locale=en#%7B%7D";
  expect(tradingViewFrameUrl(u)).toBe(u);
 });
 it("rejects arbitrary, credential-bearing, same-origin or spoofed frames",()=>{
  for(const u of [null,123,"javascript:alert(1)","/widgets/advanced-chart.html","https://forexbrokerupdates.com/widgets/advanced-chart.html","http://www.tradingview-widget.com/embed-widget/advanced-chart/","https://www.tradingview-widget.com.evil.com/embed-widget/advanced-chart/","https://user:pass@www.tradingview-widget.com/embed-widget/advanced-chart/","https://www.tradingview-widget.com:444/embed-widget/advanced-chart/","https://www.tradingview-widget.com/other/"])expect(tradingViewFrameUrl(u)).toBeNull();
 });
});
