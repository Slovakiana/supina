"""Read-only public GitHub workflow telemetry. No raw job logs or private data."""
import json
from datetime import datetime
from urllib.request import Request, urlopen
from urllib.error import HTTPError

REPO="Slovakiana/supina"
BRANCH="brain-lab-v1"
BASE=f"https://api.github.com/repos/{REPO}"
WORKFLOWS={
    "supina-carp-neural.yml":"VISION",
    "supina-neural-memory-check.yml":"MEMORY",
    "supina-neural-reload.yml":"RELOAD",
    "supina-carp-open-set.yml":"OPEN SET",
    "supina-carp-continued.yml":"LEARNING",
    "supina-carp-persistent.yml":"PERSISTENCE",
    "supina-carp-admission.yml":"DATA",
    "supina-carp-candidate-verify.yml":"VALIDATION",
    "supina-cognitive-core.yml":"COGNITION",
    "supina-learned-cognition.yml":"EVIDENCE",
    "supina-continual-carp.yml":"CONTINUAL",
    "supina-cognitive-agent.yml":"AGENT",
    "supina-brain-console.yml":"CONSOLE",
    "supina-learning-supervisor.yml":"SUPERVISOR",
    "supina-brain-runtime.yml":"RUNTIME",
}
ACTIVE={"queued","in_progress","waiting","requested","pending"}

class ConsoleError(RuntimeError):pass

def api(path,token=""):
    headers={"Accept":"application/vnd.github+json","User-Agent":"Supina-Brain-Console","X-GitHub-Api-Version":"2022-11-28"}
    if token:headers["Authorization"]="Bearer "+token
    try:
        with urlopen(Request(BASE+path,headers=headers),timeout=10) as response:
            if response.geturl().split("/")[2]!="api.github.com":raise ConsoleError("Neočekávaný zdroj údajov")
            raw=response.read(2_000_001)
            if len(raw)>2_000_000:raise ConsoleError("Odpoveď prekročila limit")
            return json.loads(raw)
    except HTTPError as exc:
        if exc.code in (403,429):raise ConsoleError("GitHub obmedzil prístup alebo počet požiadaviek") from None
        if exc.code==401:raise ConsoleError("Čítací token nie je platný") from None
        raise ConsoleError(f"GitHub HTTP {exc.code}") from None
    except (OSError,ValueError) as exc:
        raise ConsoleError("Zdroj údajov je nedostupný alebo odpoveď je neplatná") from None

def collect(token="",request=api):
    payload=request("/actions/runs?branch=brain-lab-v1&per_page=50",token)
    runs=[]
    for run in payload["workflow_runs"]:
        label=WORKFLOWS.get(run.get("path","").split("@")[0].rsplit("/",1)[-1])
        if not label or run.get("head_branch")!=BRANCH:continue
        runs.append({"id":int(run["id"]),"label":label,"status":run["status"],"conclusion":run.get("conclusion"),"created_at":run.get("created_at"),"updated_at":run.get("updated_at"),"run_started_at":run.get("run_started_at")})
    active=[r for r in runs if r["status"] in ACTIVE]
    complete=[r for r in runs if r["status"]=="completed"]
    selected=active[:3]+complete[:1]
    events=[];details={};errors=[]
    def emit(run,ts,level,message):
        if ts:events.append(dict(time=ts,label=run["label"],level=level,message=message,run=run["id"]))
    for run in runs[:16]:
        emit(run,run["created_at"],"QUEUED","Výpočet vytvorený")
        if run["run_started_at"]:emit(run,run["run_started_at"],"START","Výpočet spustený")
        if run["status"]=="completed":emit(run,run["updated_at"],str(run["conclusion"] or "completed").upper(),"Výpočet ukončený (čas poslednej aktualizácie)")
    for run in selected:
        try:
            jobs=request(f"/actions/runs/{run['id']}/jobs?per_page=30",token)["jobs"]
        except ConsoleError as exc:
            errors.append(f"{run['label']}: {exc}");continue
        current=[]
        for job in jobs:
            for step in job.get("steps",[]):
                name=str(step.get("name",""))[:180]
                # Display actual step names only, never raw logs/arguments outside public workflow metadata.
                if step.get("status")=="in_progress":current.append(name)
                emit(run,step.get("started_at"),"START",name)
                if step.get("status")=="completed":emit(run,step.get("completed_at"),str(step.get("conclusion") or "completed").upper(),name)
        details[run["id"]]=current
    events.sort(key=lambda e:(e["time"],e["run"],e["level"],e["message"]))
    return dict(observed_at=datetime.now().astimezone().isoformat(),runs=runs,active=active,details=details,events=events[-120:],errors=errors)
