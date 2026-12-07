"""Streamlit terminal: status polling, not a live stream of private stdout."""
from datetime import datetime
from zoneinfo import ZoneInfo
import os
import streamlit as st
from console_events import collect,ConsoleError

def read_token():
    try:return str(st.secrets.get("GITHUB_READ_TOKEN",os.environ.get("GITHUB_READ_TOKEN",""))).strip()
    except (FileNotFoundError,st.errors.StreamlitSecretNotFoundError):return os.environ.get("GITHUB_READ_TOKEN","").strip()

@st.cache_data(ttl=30,show_spinner=False)
def authenticated_snapshot(_token):return collect(_token)

@st.cache_data(ttl=360,show_spinner=False)
def anonymous_snapshot():return collect()

def clock(value):
    if not value:return "--:--:--"
    try:return datetime.fromisoformat(value.replace("Z","+00:00")).astimezone(ZoneInfo("Europe/Bratislava")).strftime("%d.%m. %H:%M:%S")
    except (ValueError,TypeError):return "--:--:--"

def render():
    st.markdown("""<style>
    .stApp{background:#0b1014;color:#d6e5dc}
    [data-testid="stHeader"]{background:transparent}
    [data-testid="stCodeBlock"]{border:1px solid #263a31;border-radius:8px}
    .block-container{max-width:1000px;padding-top:2rem}
    h1,h2,h3{font-family:monospace!important;color:#79e3ab!important}
    </style>""",unsafe_allow_html=True)
    st.title("ŠUPINA BRAIN // CONSOLE")
    token=read_token()
    interval=30 if token else 360
    st.caption(f"GitHub Actions · {interval} s interval obnovy · čas Europe/Bratislava")
    @st.fragment(run_every=interval)
    def live():
        stale=False
        try:
            snapshot=authenticated_snapshot(token) if token else anonymous_snapshot()
            st.session_state["brain_console_snapshot"]=snapshot
        except ConsoleError as exc:
            st.warning(str(exc))
            snapshot=st.session_state.get("brain_console_snapshot")
            stale=True
        if not snapshot:
            st.code("[OFFLINE] Žiadne overené údaje. Činnosť mozgu nie je známa.",language="text")
            return
        st.caption(("POSLEDNÉ ZNÁME ÚDAJE · " if stale else "OVERENÉ O ") + clock(snapshot["observed_at"]))
        lines=[]
        if stale:lines.append("[STALE] Aktuálny stav nie je overený.")
        if snapshot["active"]:
            for run in snapshot["active"]:
                lines.append(f"[{run['status'].upper()}] {run['label']} #{run['id']}")
                for step in snapshot["details"].get(run["id"],[]):lines.append("    > "+step)
        else:lines.append("[IDLE] V zobrazených neurónových výpočtoch nie je aktívny beh.")
        for error in snapshot["errors"]:lines.append("[SOURCE] "+error)
        lines.append("")
        for e in snapshot["events"]:
            lines.append(f"{clock(e['time'])} | {e['label']:<11} | {e['level']:<10} | {e['message']}")
        st.code("\n".join(lines),language="text",wrap_lines=True)
        for run in snapshot["active"] or snapshot["runs"][:1]:
            st.markdown(f"[Detail skutočných logov · {run['label']} #{run['id']}](https://github.com/Slovakiana/supina/actions/runs/{run['id']})")
    live()
    st.caption("Stavy a časy sú z GitHub Actions. Epochy, loss a priebežný stdout sú dostupné v detailoch konkrétneho výpočtu. Konzola nie je dôkazom nasadenia modelu ani jeho vnútorných myšlienok.")
    if not token:st.caption("Bez čítacieho tokenu je obnova pomalšia kvôli limitu verejného GitHub API.")
