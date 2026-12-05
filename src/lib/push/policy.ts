/** Only known browser push service destinations. No arbitrary URLs, redirects, ports or credentials. */
export function validPushEndpoint(value:string){
 if(value.length>2048||!/^https:\/\/(?:fcm\.googleapis\.com\/fcm\/send\/|updates\.push\.services\.mozilla\.com\/wpush\/v[12]\/|web\.push\.apple\.com\/)[A-Za-z0-9._~%/+=:-]+$/.test(value))return false;
 try {const u=new URL(value);return u.href===value&&!u.username&&!u.password&&!u.port&&!u.search&&!u.hash;}catch{return false;}
}
