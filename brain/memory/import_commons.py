"""Download bounded Commons candidates for private review; no automatic identity labels."""
import json,io,hashlib,urllib.request,urllib.parse
from pathlib import Path
from PIL import Image,ImageOps
def main():
    source=json.loads(Path("brain/lab/results/external-discovery.json").read_text())
    out=Path("field-review");out.mkdir(exist_ok=True)
    records=[];seen=set();total=0
    for row in source["records"][:50]:
        if row["license"] not in {"CC0","CC BY 4.0","CC BY 3.0","CC BY 2.0","Public domain"}:continue
        url=row["image_url"];p=urllib.parse.urlparse(url)
        if p.scheme!="https" or p.hostname!="upload.wikimedia.org":continue
        try:
            req=urllib.request.Request(url,headers={"User-Agent":"SupinaResearch/1.0 (https://github.com/Slovakiana/supina)"})
            with urllib.request.urlopen(req,timeout=20) as f:
                if urllib.parse.urlparse(f.geturl()).hostname!="upload.wikimedia.org":continue
                raw=f.read(8*1024*1024+1)
            if len(raw)>8*1024*1024 or total+len(raw)>64*1024*1024:continue
            total+=len(raw);sha=hashlib.sha256(raw).hexdigest()
            if sha in seen:continue
            with Image.open(io.BytesIO(raw)) as im:
                if im.width*im.height>16_000_000:continue
                im=ImageOps.exif_transpose(im).convert("RGB");im.thumbnail((1200,1200))
                # Re-encode without EXIF; full photos remain review-only.
                im.save(out/(sha+".jpg"),quality=90)
            seen.add(sha)
            records.append({**row,"sha256":sha,"file":sha+".jpg","training_eligible":False})
        except Exception as e:print("Skipped candidate:",type(e).__name__)
    (out/"manifest.json").write_text(json.dumps(records,ensure_ascii=False,indent=2))
    Path("brain/lab/results/field-import.json").write_text(json.dumps({"downloaded":len(records),"bytes":total,"training_eligible":0,"status":"review_required"}))
    print("Downloaded review candidates:",len(records))
if __name__=="__main__":main()
