"""Exercise actual multipart API and real AI image processing against local fixture."""
import json,time,urllib.request
from pathlib import Path
import httpx
def main():
    root=Path("melops-crops")
    data=json.loads(Path("fixture-selection.json").read_text())
    url="http://127.0.0.1:8080";headers={"Authorization":"Bearer fixture-token"}
    report={"scope":"licensed headless Melops crops, real segmentation and geometry, simulated backend; not full bank photos or real RLS","cases":[]}
    with httpx.Client(timeout=180) as client:
        for name in ("reference","recapture","other"):
            r=data[name];start=time.monotonic()
            response=client.post(url+"/v2/identify",headers=headers,data={"water_id":"00000000-0000-4000-8000-000000000020","species":"melops","side":"left"},files={"photo":("fish.jpg",(root/r["file"]).read_bytes(),"image/jpeg")})
            report["cases"].append({"case":name,"image_id":r["image_id"],"http_status":response.status_code,"elapsed_ms":round((time.monotonic()-start)*1000),"response":response.json()})
            Path("image-integration.json").write_text(json.dumps(report,indent=2))
        ref=report["cases"][0]
        assert ref["http_status"]==200,ref
        assert ref["response"]["gallery_complete"],ref
        assert ref["response"]["candidates"][0]["fish_id"]=="fish-a",ref
        assert not ref["response"]["automatic_identity_write"],ref
        for row in report["cases"]:
            assert row["http_status"]==200,row
            assert row["response"]["gallery_complete"],row
            assert not row["response"]["automatic_identity_write"],row
            expected="fish-b" if row["case"]=="other" else "fish-a"
            assert row["response"]["candidates"][0]["fish_id"]==expected,row
    print(json.dumps(report,indent=2))
if __name__=="__main__":main()
