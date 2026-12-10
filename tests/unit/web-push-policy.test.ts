import {describe,it,expect} from "vitest";
import {validPushEndpoint} from "../../src/lib/push/policy";
describe("Web Push endpoint restrictions",()=>{
 it("permits known exact HTTPS provider destinations",()=>{
 for(const u of ["https://fcm.googleapis.com/fcm/send/fixture_A","https://updates.push.services.mozilla.com/wpush/v2/fixture-B","https://web.push.apple.com/fixture_C"])expect(validPushEndpoint(u)).toBe(true);
 });
 it("rejects private, arbitrary, spoofed and credential-bearing destinations",()=>{
 for(const u of ["http://fcm.googleapis.com/fcm/send/x","https://127.0.0.1/","https://fcm.googleapis.com.evil.com/fcm/send/x","https://fcm.googleapis.com@evil.com/fcm/send/x","https://fcm.googleapis.com:443/fcm/send/x","https://fcm.googleapis.com/fcm/send/x?target=evil","https://fcm.googleapis.com/fcm/send/../x","https://fcm.googleapis.com/fcm/send/x#fragment","https://evil.com/push"])expect(validPushEndpoint(u)).toBe(false);
 });
});
