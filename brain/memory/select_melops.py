"""Select PIT-confirmed recapture pairs from Melops metadata, no image download.
Source: Sørdalen et al., Zenodo 17404087, CC BY 4.0.
"""
import csv,io,json,re,urllib.request,collections,random
from pathlib import Path
from datetime import datetime
URL="https://zenodo.org/records/17404087/files/Melops_metadata.txt?download=1"
def select(raw,limit=100,offset=0):
    text=raw.decode("utf-8-sig")
    dialect=csv.Sniffer().sniff(text[:16384],delimiters="\t,;")
    reader=csv.DictReader(io.StringIO(text),dialect=dialect)
    required={"ID","filename_year","date","side","tagged","suspected_tagloss","blurry"}
    if not required.issubset(reader.fieldnames or []):raise ValueError("Unexpected metadata schema: "+str(reader.fieldnames))
    groups=collections.defaultdict(dict)
    for row in reader:
        fid=row["ID"].strip();side=row["side"].strip().lower()
        if not re.fullmatch(r"[0-9]{5,6}",fid) or side not in ("left","right"):continue
        if row["tagged"].strip()!="1" or row["suspected_tagloss"].strip()!="0" or row["blurry"].strip()!="0":continue
        if not row["date"] or not row["filename_year"]:continue
        try:
            date=datetime.strptime(row["date"].strip(),"%d.%m.%Y").date().isoformat()
        except ValueError:
            continue
        groups[fid,side].setdefault(date,row["filename_year"])
    ids=sorted({fid for (fid,side),dates in groups.items() if len(dates)>=2})
    random.Random(42).shuffle(ids)
    selected=ids[offset:offset+limit];records=[]
    for j,fid in enumerate(selected):
        split="train" if j<int(.6*len(selected)) else "validation" if j<int(.8*len(selected)) else "test"
        for side in ("left","right"):
            dates=groups.get((fid,side),{})
            if len(dates)<2:continue
            for date,name in sorted(dates.items())[:4]:
                records.append(dict(identity="melops:"+fid,side=side,date=date,image_id=name,split=split))
    return dict(schema=1,source=URL,license="CC BY 4.0",eligible_identities=len(ids),selected_identities=len(selected),observations=len(records),records=records,status="metadata_only")
def main():
    req=urllib.request.Request(URL,headers={"User-Agent":"SupinaResearch/1.0"})
    with urllib.request.urlopen(req,timeout=60) as f:raw=f.read(8*1024*1024+1)
    if len(raw)>8*1024*1024:raise ValueError("Metadata limit exceeded")
    import argparse
    p=argparse.ArgumentParser();p.add_argument("--offset",type=int,default=0);p.add_argument("--limit",type=int,default=100);p.add_argument("--output",default="brain/lab/results/melops-selection.json");args=p.parse_args()
    if not 0<=args.offset<=1800 or not 1<=args.limit<=100:raise ValueError("Selection outside bounded limits")
    report=select(raw,args.limit,args.offset)
    if not report["observations"]:raise ValueError("No eligible observations; check source schema")
    Path(args.output).write_text(json.dumps(report,indent=2))
    print({k:v for k,v in report.items() if k!="records"})
if __name__=="__main__":main()
