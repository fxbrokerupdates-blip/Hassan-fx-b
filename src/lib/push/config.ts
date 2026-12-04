import "server-only";
import {createECDH,ECDH} from "node:crypto";
export function validPushKeys(publicKey:string,auth:string){
 try{
  if(!/^[A-Za-z0-9_-]{87}$/.test(publicKey)||!/^[A-Za-z0-9_-]{22}$/.test(auth))return false;
  const key=Buffer.from(publicKey,"base64url"),secret=Buffer.from(auth,"base64url");
  if(key.length!==65||key[0]!==4||secret.length!==16||key.toString("base64url")!==publicKey||secret.toString("base64url")!==auth)return false;
  ECDH.convertKey(key,"prime256v1",undefined,undefined,"uncompressed");return true;
 }catch{return false;}
}
export function pushConfig(){
 const publicKey=process.env.FX_VAPID_PUBLIC_KEY??"",privateKey=process.env.FX_VAPID_PRIVATE_KEY??"",subject=process.env.FX_VAPID_SUBJECT??"";
 if(!(/^mailto:[^\s@]+@[^\s@]+\.[^\s@]+$/.test(subject)||/^https:\/\/[a-z0-9.-]+\.[a-z]{2,63}\/?$/i.test(subject))||!/^[A-Za-z0-9_-]{87}$/.test(publicKey)||!/^[A-Za-z0-9_-]{43}$/.test(privateKey))return null;
 try{const ecdh=createECDH("prime256v1");ecdh.setPrivateKey(Buffer.from(privateKey,"base64url"));if(ecdh.getPublicKey().toString("base64url")!==publicKey)return null;return {publicKey,privateKey,subject};}catch{return null;}
}
