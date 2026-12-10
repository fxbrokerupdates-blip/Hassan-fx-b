import {describe,it,expect} from "vitest";
import {collectedReviewError,reviewSourceUrl} from "../../src/lib/news/editorial-review";
const before={source_id:"source",status:"pending_review"};
const next={status:"published",original_url:"https://www.federalreserve.gov/newsevents.htm",original_published_at:"2026-01-01T00:00:00Z",summary:"Original editorial summary"};
const now=Date.parse("2026-12-07T00:00:00Z");
describe("collected editorial review",()=>{
 it("requires explicit review and collection permission",()=>{
  expect(collectedReviewError(before,next,false,true,now)).toBeTruthy();
  expect(collectedReviewError(before,next,true,false,now)).toBeTruthy();
  expect(collectedReviewError(before,next,true,true,now)).toBeNull();
 });
 it("blocks unsafe URLs, invalid dates and empty content",()=>{
  for(const url of ["javascript:alert(1)","http://example.com","https://a:b@example.com"])expect(reviewSourceUrl(url)).toBeNull();
  for(const date of ["bad","2099-01-01"])expect(collectedReviewError(before,{...next,original_published_at:date},true,true,now)).toBeTruthy();
  expect(collectedReviewError(before,{...next,summary:""},true,true,now)).toBeTruthy();
 });
 it("protects scheduled articles and rejection reasons without blocking draft edits",()=>{
  expect(collectedReviewError(before,{...next,status:"scheduled"},false,true,now)).toBeTruthy();
  expect(collectedReviewError(before,{status:"rejected"},false,true,now)).toBeTruthy();
  expect(collectedReviewError(before,{status:"rejected",needs_review_reason:"Duplicate"},false,true,now)).toBeNull();
  expect(collectedReviewError(before,{status:"draft"},false,false,now)).toBeNull();
  expect(collectedReviewError({},next,false,false,now)).toBeNull();
 });
});
