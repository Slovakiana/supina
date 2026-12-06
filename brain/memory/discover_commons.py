"""Bounded public-domain / CC BY Commons field-photo discovery.
Only metadata is published. Unknown identity is never a negative ReID label.
"""
import json,urllib.parse,urllib.request,re,html,time
from pathlib import Path
API="https://commons.wikimedia.org/w/api.php"
def api(params):
    url=API+"?"+urllib.parse.urlencode({"format":"json","formatversion":2,**params})
    req=urllib.request.Request(url,headers={"User-Agent":"SupinaResearch/1.0 (https://github.com/Slovakiana/supina)"})
    with urllib.request.urlopen(req,timeout=45) as response:
        return json.load(response)
def clean(s):
    return html.unescape(re.sub(r"<[^>]*>","",s or "")).strip()
def main():
    categories=["Cyprinus carpio (with angler)","Cyprinus carpio","Mirror carp","Common carp fishing"]
    queries=["carp fishing catch","mirror carp angler","common carp caught"]
    batches=[]
    records={}
    for cat in categories:
        batches.append((cat,{"generator":"categorymembers","gcmtitle":"Category:"+cat,"gcmtype":"file","gcmlimit":50}))
    for q in queries:
        batches.append((q,{"generator":"search","gsrsearch":q,"gsrnamespace":6,"gsrlimit":50}))
    for cat,params in batches:
        data=api({"action":"query",**params,"prop":"imageinfo","iiprop":"url|mime|size|sha1|extmetadata","iiurlwidth":1000})
        for p in data.get("query",{}).get("pages",[]):
            if not p.get("imageinfo"):continue
            i=p["imageinfo"][0];m=i.get("extmetadata",{})
            def val(k):return clean(m.get(k,{}).get("value",""))
            license=val("LicenseShortName")
            if license not in {"CC0","CC BY 4.0","CC BY 3.0","CC BY 2.0","Public domain"}:continue
            if i.get("mime") not in {"image/jpeg","image/png"}:continue
            if not val("Artist") or not val("LicenseUrl"):continue
            records[i["sha1"]]={"title":p["title"],"source":i["descriptionurl"],"image_url":i.get("thumburl",i["url"]),"original_url":i["url"],"original_bytes":i.get("size",0),"license":license,"license_url":val("LicenseUrl"),"author":val("Artist"),"sha1_original":i["sha1"],"category":cat,"identity":None,"purpose":"detection_review","status":"manual_fish_region_review_required"}
        time.sleep(2)
    out=Path("brain/lab/results/external-discovery.json")
    out.write_text(json.dumps({"schema":1,"count":len(records),"records":list(records.values())},ensure_ascii=False,indent=2))
    print("Eligible metadata:",len(records))
if __name__=="__main__":main()
