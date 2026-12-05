"""Bounded SMTP capture and signup template server, disposable CI only."""
import os
import re
import socketserver
import threading
import tempfile
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

if os.environ.get("FX_ISOLATED_STACK")!="1" or os.environ.get("FX_TEST_EMAIL_VERIFICATION")!="1":
    raise SystemExit("Disposable email verification stack required")
os.umask(0o077)
ROOT=Path(os.environ["FX_EMAIL_CAPTURE_DIR"])
if not ROOT.is_absolute() or ROOT.resolve()!=ROOT or ROOT.stat().st_uid!=os.geteuid() or ROOT.stat().st_mode&0o077:
    raise SystemExit("Private fixture capture directory required")
TO="email-verification-fixture@test.local"
SENDER="fixture-sender@test.local"
TEMPLATE=b'<html><body><a href="{{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&amp;type=email&amp;next=/dashboard">Confirm email</a></body></html>'
class Template(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_GET(self):
        if self.path=="/ready":data=b"ready"
        elif self.path=="/confirmation.html":data=TEMPLATE
        else:self.send_error(404);return
        self.send_response(200);self.send_header("Content-Type","text/html; charset=utf-8")
        self.send_header("Content-Length",str(len(data)));self.end_headers();self.wfile.write(data)

class Capture(socketserver.StreamRequestHandler):
    def reply(self,line):
        self.wfile.write(line+b"\r\n");self.wfile.flush()
    def handle(self):
        self.request.settimeout(15)
        sender=False;recipient=False
        self.reply(b"220 localhost fixture SMTP")
        for _ in range(30):
            raw=self.rfile.readline(2049)
            if not raw or len(raw)>2048:return
            line=raw.decode("ascii",errors="replace").strip()
            cmd=line.split(" ",1)[0].upper()
            if cmd in ("EHLO","HELO"):
                self.reply(b"250-localhost");self.reply(b"250 8BITMIME")
            elif cmd=="MAIL":
                sender=bool(re.fullmatch(r"MAIL FROM:<"+re.escape(SENDER)+r">( .*)?",line,re.I))
                recipient=False;self.reply(b"250 sender accepted" if sender else b"550 fixture sender only")
            elif cmd=="RCPT":
                recipient=sender and bool(re.fullmatch(r"RCPT TO:<"+re.escape(TO)+r">",line,re.I))
                self.reply(b"250 recipient accepted" if recipient else b"550 fixture recipient only")
            elif cmd=="DATA" and recipient:
                self.reply(b"354 end with dot")
                data=bytearray()
                while True:
                    part=self.rfile.readline(65537)
                    if not part:return
                    if part in (b".\r\n",b".\n"):break
                    if part.startswith(b".."):part=part[1:]
                    data.extend(part)
                    if len(data)>65536:return
                if len(list(ROOT.glob("*.eml")))>=5:self.reply(b"452 fixture inbox full");return
                fd,path=tempfile.mkstemp(prefix="capture-",suffix=".tmp",dir=ROOT)
                with os.fdopen(fd,"wb") as out:out.write(data)
                Path(path).rename(Path(path).with_suffix(".eml"))
                sender=recipient=False;self.reply(b"250 captured locally")
            elif cmd=="RSET":sender=recipient=False;self.reply(b"250 reset")
            elif cmd=="NOOP":self.reply(b"250 ok")
            elif cmd=="QUIT":self.reply(b"221 goodbye");return
            else:self.reply(b"503 unsupported fixture command")

class Server(socketserver.ThreadingTCPServer):
    daemon_threads=True
    def handle_error(self,request,address):pass # never print captured messages or token URLs

def main():
    http=ThreadingHTTPServer(("127.0.0.1",25253),Template)
    smtp=Server(("127.0.0.1",25252),Capture)
    threading.Thread(target=http.serve_forever,daemon=True).start()
    smtp.serve_forever()
if __name__=="__main__":main()
