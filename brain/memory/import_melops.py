"""Read selected ZIP members using bounded HTTP ranges, never download entire archive."""
import io,json,re,urllib.request,zipfile,hashlib
from pathlib import Path,PurePosixPath
from PIL import Image,ImageOps
URL="https://zenodo.org/records/17404087/files/Melops_headless.zip?download=1"
class RemoteZip(io.RawIOBase):
    def __init__(self,url,budget=512*1024*1024):
        self.url=url;self.budget=budget;self.used=0;self.pos=0
        with urllib.request.urlopen(urllib.request.Request(url,headers={"Range":"bytes=0-0","Accept-Encoding":"identity"}),timeout=30) as f:
            if f.status!=206:raise RuntimeError("Server does not support byte ranges")
            m=re.fullmatch(r"bytes 0-0/(\d+)",f.headers.get("Content-Range",""))
            if not m:raise RuntimeError("Invalid archive length")
            self.size=int(m[1])
    def seekable(self):return True
    def readable(self):return True
    def tell(self):return self.pos
    def seek(self,offset,whence=0):
        self.pos=(0 if whence==0 else self.pos if whence==1 else self.size)+offset
        if self.pos<0:raise ValueError("Negative seek")
        return self.pos
    def read(self,n=-1):
        n=min(self.size-self.pos,n if n>=0 else self.size-self.pos)
        if n<=0:return b""
        if n>32*1024*1024 or self.used+n>self.budget:raise RuntimeError("Range budget exceeded")
        start=self.pos;end=start+n-1
        req=urllib.request.Request(self.url,headers={"Range":f"bytes={start}-{end}","Accept-Encoding":"identity","User-Agent":"SupinaResearch/1.0"})
        with urllib.request.urlopen(req,timeout=45) as f:
            if f.status!=206 or f.headers.get("Content-Range")!=f"bytes {start}-{end}/{self.size}":raise RuntimeError("Invalid range response")
            data=f.read(n+1)
        if len(data)!=n:raise RuntimeError("Incomplete range")
        self.used+=n;self.pos+=n;return data
def main():
    import argparse
    p=argparse.ArgumentParser();p.add_argument("--selection",default="brain/lab/results/melops-selection.json");p.add_argument("--output",default="melops-crops");p.add_argument("--report",default="brain/lab/results/melops-import.json");args=p.parse_args()
    selection=json.loads(Path(args.selection).read_text())
    out=Path(args.output);out.mkdir(exist_ok=True)
    records=[];seen=set()
    remote=RemoteZip(URL)
    with zipfile.ZipFile(remote) as z:
        lookup={}
        for i in z.infolist():
            if i.is_dir() or i.file_size>16*1024*1024:continue
            stem=PurePosixPath(i.filename).stem
            if stem in lookup:lookup[stem]=None
            else:lookup[stem]=i
        # exact image identifier only, no guessed labels
        for row in selection["records"]:
            i=lookup.get(row["image_id"])
            if i is None:continue
            raw=z.read(i);sha=hashlib.sha256(raw).hexdigest()
            if sha in seen:continue
            with Image.open(io.BytesIO(raw)) as im:
                if im.width*im.height>24_000_000:continue
                im=ImageOps.exif_transpose(im).convert("RGB");im.thumbnail((640,640))
                im.save(out/(sha+".jpg"),quality=92)
            seen.add(sha);records.append({**row,"file":sha+".jpg","sha256":sha,"original_sha256":sha,"crop_sha256":hashlib.sha256((out/(sha+".jpg")).read_bytes()).hexdigest()})
    (out/"manifest.json").write_text(json.dumps(records))
    report={"downloaded":len(records),"bytes_transferred":remote.used,"selected":len(selection["records"]),"source":URL,"license":"CC BY 4.0","status":"auxiliary_species_only"}
    Path(args.report).write_text(json.dumps(report))
    print(report)
    if not records:raise RuntimeError("No exact image identifiers found")
if __name__=="__main__":main()
