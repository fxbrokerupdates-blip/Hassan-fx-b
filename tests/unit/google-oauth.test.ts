import {describe,it,expect} from "vitest";
import {googleOAuthOrigin,eligibleGoogleLogin} from "@/lib/security/google-oauth";
describe("Google OAuth readiness and existing account eligibility",()=>{
 const valid={enabled:"1",isolated:true,appEnv:"development",siteUrl:"http://localhost:3000"};
 it("does not initiate OAuth by default or with an unapproved database",()=>{expect(googleOAuthOrigin({...valid,enabled:undefined})).toBeNull();expect(googleOAuthOrigin({...valid,isolated:false})).toBeNull();});
 it("requires exact local or HTTPS origin",()=>{expect(googleOAuthOrigin(valid)).toBe(valid.siteUrl);for(const siteUrl of ["http://evil.example","https://example.org/path","https://u:p@example.org","javascript:alert(1)"])expect(googleOAuthOrigin({...valid,siteUrl})).toBeNull();});
 it("never uses production site URL from preview",()=>{const p={...valid,appEnv:"preview",siteUrl:"https://forexbrokerupdates.com",deploymentHost:"fx-preview.vercel.app"};expect(googleOAuthOrigin(p)).toBeNull();expect(googleOAuthOrigin({...p,previewReady:"1"})).toBe("https://fx-preview.vercel.app");expect(googleOAuthOrigin({...p,previewReady:"1",deploymentHost:"evil.example"})).toBeNull();});
 it("requires confirmed identity, active profile and both existing consents",()=>{const accepted={verified:true,active:true,googleIdentity:true,terms:true,privacy:true};expect(eligibleGoogleLogin(accepted)).toBe(true);for(const k of Object.keys(accepted))expect(eligibleGoogleLogin({...accepted,[k]:false})).toBe(false);});
});
