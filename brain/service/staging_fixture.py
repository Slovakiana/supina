"""Isolated HTTP fixture for staging integration. Never contacts live Supabase."""
import json,os,collections
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
root=Path(os.environ.get("FIXTURE_ROOT","melops-crops")).resolve()
rows=json.loads((root/"manifest.json").read_text())
groups=collections.defaultdict(list)
for r in rows:
    if r["side"]=="left":groups[r["identity"]].append(r)
seq=next(sorted(v,key=lambda r:r["date"]) for v in groups.values() if len(v)>=2 and len({r["date"] for r in v})>=2)
other=next(v[0] for k,v in groups.items() if k!=seq[0]["identity"])
files={"ref.jpg":seq[0]["file"],"other.jpg":other["file"]}
gallery=[{"id":"00000000-0000-4000-8000-000000000001","fish_id":"fish-a","photo_path":"ref.jpg","side":"left"},{"id":"00000000-0000-4000-8000-000000000002","fish_id":"fish-b","photo_path":"other.jpg","side":"left"}]
class Handler(BaseHTTPRequestHandler):
    def send(self,status,data,mime="application/json"):
        self.send_response(status);self.send_header("Content-Type",mime);self.send_header("Content-Length",str(len(data)));self.end_headers();self.wfile.write(data)
    def do_GET(self):
        from urllib.parse import urlparse,parse_qs
        u=urlparse(self.path);token=self.headers.get("Authorization")
        if token!="Bearer fixture-token":return self.send(401,b"{}")
        if u.path=="/auth/v1/user":return self.send(200,b'{"id":"00000000-0000-4000-8000-000000000010"}')
        if u.path=="/rest/v1/catches":
            query=parse_qs(u.query)
            result=gallery
            if "id" in query:result=[r for r in gallery if query["id"]==["eq."+r["id"]]]
            return self.send(200,json.dumps(result).encode())
        name=u.path.rsplit("/",1)[-1]
        if u.path.startswith("/storage/v1/object/authenticated/catch-photos/") and name in files:
            p=(root/files[name]).resolve()
            if p.is_relative_to(root):return self.send(200,p.read_bytes(),"image/jpeg")
        self.send(404,b"{}")
if __name__=="__main__":
    Path("fixture-selection.json").write_text(json.dumps({"reference":seq[0],"recapture":seq[1],"other":other},indent=2))
    ThreadingHTTPServer(("0.0.0.0",8091),Handler).serve_forever()
