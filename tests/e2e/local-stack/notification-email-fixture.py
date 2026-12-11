"""Disposable loopback HTTP-to-SMTP adapter, actual local SMTP receipt, no external delivery."""
import os,json,threading,socketserver,smtplib,re
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from email.message import EmailMessage
if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("NEXT_PUBLIC_SUPABASE_URL")!="http://localhost:54321" or os.environ.get("FX_NOTIFICATION_EMAIL_FIXTURE")!="1":raise SystemExit("isolated stack only")
root=Path(os.environ["FX_NOTIFICATION_EMAIL_CAPTURE"]);assert root.is_absolute() and root.stat().st_uid==os.getuid() and not root.stat().st_mode&0o077
os.umask(0o077)
class Capture(socketserver.StreamRequestHandler):
 def reply(self,s):self.wfile.write((s+"\r\n").encode());self.wfile.flush()
 def handle(self):
  self.request.settimeout(10);self.reply("220 localhost fixture");recipient=False
  for _ in range(30):
   line=self.rfile.readline(2049).decode("ascii",errors="replace").strip()
   if line.upper().startswith(("EHLO","HELO","MAIL FROM:<FIXTURE-SENDER@TEST.LOCAL>")):self.reply("250 OK")
   elif line.upper()=="RCPT TO:<DESKTOP-MEMBER@TEST.LOCAL>":recipient=True;self.reply("250 OK")
   elif line.upper()=="DATA" and recipient:
    self.reply("354 End with dot");data=bytearray()
    while True:
     part=self.rfile.readline(65537)
     if not part:return
     if part==b".\r\n":break
     data.extend(part[1:] if part.startswith(b"..") else part)
     if len(data)>65536:return
    (root/"received.eml").write_bytes(data);self.reply("250 Accepted")
   elif line.upper()=="QUIT":self.reply("221 Bye");return
   else:self.reply("550 Fixture only")
class SMTP(socketserver.ThreadingTCPServer):
 allow_reuse_address=True;daemon_threads=True
attempts={};sent=set();lock=threading.Lock()
class Adapter(BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def respond(self,code):self.send_response(code);self.end_headers();self.wfile.write(b"{}")
 def do_POST(self):
  if self.path!="/emails" or self.headers.get("Authorization")!="Bearer isolated-notification-fixture":return self.respond(403)
  k=self.headers.get("Idempotency-Key","")
  if not re.fullmatch(r"(?:notification|ib-forward)/[a-f0-9-]{36}",k):return self.respond(400)
  try:
   length=int(self.headers.get("Content-Length","0"))
   if not 0<length<8192:return self.respond(400)
   d=json.loads(self.rfile.read(length))
   if d["to"]!=["desktop-member@test.local"] or d["from"]!="fixture-sender@test.local":return self.respond(400)
   with lock:
    if k in sent:return self.respond(200)
    attempts[k]=attempts.get(k,0)+1
    if attempts[k]==1:return self.respond(503)
    m=EmailMessage();m["From"]=d["from"];m["To"]=d["to"][0];m["Subject"]=d["subject"];m.set_content(d["html"],subtype="html")
    with smtplib.SMTP("127.0.0.1",25255,timeout=10) as smtp:smtp.send_message(m)
    sent.add(k);(root/"receipt-count").write_text(str(len(sent)))
   return self.respond(200)
  except Exception as exc:
   print("SMTP fixture failure:",type(exc).__name__,flush=True)
   return self.respond(500)
with SMTP(("127.0.0.1",25255),Capture) as smtp:
 threading.Thread(target=smtp.serve_forever,daemon=True).start()
 ThreadingHTTPServer(("127.0.0.1",25254),Adapter).serve_forever()
