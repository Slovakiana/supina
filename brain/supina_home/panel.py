"""Ovládací panel mozgu (Streamlit). Beží len na tomto počítači (127.0.0.1).

Spustenie: python -m supina_home panel
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
os.environ.setdefault("BRAIN_DEVICE", "cuda")

import cv2  # noqa: E402
import streamlit as st  # noqa: E402

from supina_home.store import Home  # noqa: E402

st.set_page_config(page_title="Mozog Šupiny", page_icon="🐟", layout="wide")


@st.cache_resource
def home() -> Home:
    return Home(os.environ.get("SUPINA_HOME"))


H = home()


def crop_rgb(c: dict, width: int = 700):
    if not c or not c.get("crop"):
        return None
    img = cv2.imread(str(H.crops / c["crop"]))
    if img is None:
        return None
    s = width / img.shape[1]
    img = cv2.resize(img, (width, max(1, round(img.shape[0] * s))))
    return cv2.cvtColor(img, cv2.COLOR_BGR2RGB)


def side_sk(c):
    s = {"left": "ľavý bok", "right": "pravý bok"}.get(c.get("side"), "?")
    return s + (" (smer neistý)" if c.get("uncertain") else "")


st.title("🐟 Mozog Šupiny")
page = st.sidebar.radio("Stránka", ["Prehľad", "Návrhy", "Ryby", "Úlovky", "Učenie", "Denník"])
st.sidebar.caption(f"Priečinok: {H.root}")
st.sidebar.caption(f"Fotky dávaj do: {H.inbox}")

if page == "Prehľad":
    from supina_home.think import conflicts, proposal_stats
    ok = H.catches("ok")
    bad = H.catches("rejected")
    s = proposal_stats(H)
    act = H.active_model()
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Prijaté úlovky", len(ok))
    c2.metric("Odmietnuté fotky", len(bad))
    c3.metric("Ryby chytené viackrát", len({c["fish"] for c in ok if c["fish"]}))
    c4.metric("Otvorené návrhy", s["strong_open"] + s["maybe_open"])
    st.write(f"**Aktívna sieť:** {act['sha'][:12] + ' (' + act['kind'] + ')' if act else 'žiadna – spusti základ'}")
    last = H.get("last_think")
    st.write(f"**Posledné rozmýšľanie:** {last['at'] if last else 'ešte nie'}")
    bad_pairs = conflicts(H)
    if bad_pairs:
        st.warning(f"Rozpor v potvrdeniach: {bad_pairs} sú označené ako rôzne ryby, "
                   "ale cez iné potvrdenia vychádzajú ako tá istá. Skontroluj ich.")
    b1, b2 = st.columns(2)
    if b1.button("Spracovať inbox teraz"):
        from supina_home.__main__ import _active
        from supina_home.ingest import ingest_inbox
        with st.spinner("Spracúvam fotky…"):
            m, sha = _active(H)
            res = ingest_inbox(H, m, sha)
        st.success(f"Prijatých {sum(r['status'] == 'ok' for r in res)}, "
                   f"odmietnutých {sum(r['status'] == 'rejected' for r in res)}.")
    if b2.button("Rozmýšľať teraz (porovnať všetky úlovky)"):
        from supina_home.think import think
        with st.spinner("Porovnávam…"):
            r = think(H)
        st.success(f"Porovnaných {r['pairs']} párov za {r['seconds']} s. "
                   f"Návrhy: silné {r['strong_open']}, možné {r['maybe_open']}.")

elif page == "Návrhy":
    from supina_home.think import compatible, decide, proposals
    st.write("Mozog si myslí, že tieto úlovky môžu byť tá istá ryba. "
             "**Rozhoduješ ty** – z tvojich rozhodnutí sa mozog učí.")
    st.caption("Body = počet bodov šupín, ktoré po geometrickom overení sedia na seba "
               "(tá istá ryba býva 25+, cudzie do ~22). Sieť = podobnosť neurónových odtlačkov.")
    rows = proposals(H, 20)
    if not rows:
        st.info("Žiadne otvorené návrhy. Pridaj fotky do inboxu alebo spusti rozmýšľanie.")
    for r in rows:
        a, b = H.catch(r["a"]), H.catch(r["b"])
        with st.container(border=True):
            lab = "🟢 silný" if r["level"] == "silna" else "🟡 možný"
            sim = "–" if r["sim"] is None else f"{r['sim']:.3f}"
            st.write(f"{lab} návrh · body šupín **{r['geo']}** · sieť {sim}")
            if not compatible(a, b):
                st.caption("⚠️ Detektor určil rôzne boky. Ak sú body vysoké, je to asi "
                           "zrkadlená fotka alebo pomýlený smer hlavy – posúď sám.")
            col1, col2 = st.columns(2)
            for col, c in ((col1, a), (col2, b)):
                img = crop_rgb(c)
                if img is not None:
                    col.image(img)
                col.caption(f"#{c['id']} · {Path(c['source']).name} · {side_sk(c)}"
                            + (f" · {c['taken']}" if c.get("taken") else ""))
            k1, k2, k3, _ = st.columns([1, 1, 1, 3])
            if k1.button("✅ Tá istá ryba", key=f"s{r['a']}-{r['b']}"):
                decide(H, r["a"], r["b"], "same"); st.rerun()
            if k2.button("❌ Iná ryba", key=f"d{r['a']}-{r['b']}"):
                decide(H, r["a"], r["b"], "different"); st.rerun()
            if k3.button("🤔 Neviem", key=f"u{r['a']}-{r['b']}"):
                decide(H, r["a"], r["b"], "unsure"); st.rerun()

elif page == "Ryby":
    ok = H.catches("ok")
    groups: dict[int, list[dict]] = {}
    for c in ok:
        if c["fish"]:
            groups.setdefault(c["fish"], []).append(c)
    st.write(f"Ryby, ktoré sú potvrdené aspoň z dvoch úlovkov: **{len(groups)}**")
    for fid, cs in sorted(groups.items()):
        with st.expander(f"Ryba #{fid} · {len(cs)} úlovky"):
            cols = st.columns(min(4, len(cs)))
            for k, c in enumerate(cs):
                img = crop_rgb(c, 400)
                if img is not None:
                    cols[k % len(cols)].image(img, caption=f"#{c['id']} {Path(c['source']).name}")

elif page == "Úlovky":
    from supina_home.think import decide
    ok = H.catches("ok")
    bad = H.catches("rejected")
    st.write(f"Prijaté: {len(ok)} · odmietnuté: {len(bad)}")
    if bad:
        with st.expander("Odmietnuté fotky a prečo"):
            for c in bad:
                st.write(f"✗ {Path(c['source']).name}: {c['reason']}")
    st.subheader("Ručné spojenie dvoch úlovkov")
    st.caption("Ak vieš, že dva úlovky sú tá istá ryba (napr. podľa jazvy alebo značky), spoj ich.")
    ids = [c["id"] for c in ok]
    x1, x2, x3 = st.columns([1, 1, 1])
    a = x1.selectbox("Úlovok A", ids, format_func=lambda i: f"#{i} {Path(H.catch(i)['source']).name}")
    b = x2.selectbox("Úlovok B", ids, format_func=lambda i: f"#{i} {Path(H.catch(i)['source']).name}")
    if x3.button("Je to tá istá ryba") and a != b:
        decide(H, a, b, "same"); st.success("Spojené.")
    cols = st.columns(4)
    for k, c in enumerate(ok):
        img = crop_rgb(c, 360)
        if img is not None:
            cols[k % 4].image(img, caption=f"#{c['id']} · {side_sk(c)} · {c['points']} bodov")

elif page == "Učenie":
    from supina_home.learn import activate, reject
    st.write("Nový model sa **nikdy nenasadí sám**. Mozog ho natrénuje, porovná so starým "
             "a odporučí; nasadíš ho ty.")
    if st.button("Učiť sa teraz z úlovkov"):
        from supina_home.learn import learn
        log = st.empty()
        lines: list[str] = []
        with st.spinner("Učím sa…"):
            try:
                learn(H, progress=lambda t: (lines.append(t), log.code("\n".join(lines[-12:]))))
            except RuntimeError as e:
                st.error(str(e))
    for m in H.model_list():
        r = m["report"]
        icon = {"active": "🟢 aktívny", "candidate": "🟡 kandidát",
                "retired": "⚪ starší", "rejected": "🔴 zamietnutý"}.get(m["status"], m["status"])
        with st.expander(f"{icon} · {m['kind']} · {m['sha'][:12]} · {m['created']}",
                         expanded=m["status"] in ("candidate", "active")):
            if m["kind"] == "zaklad":
                t = r.get("test", {})
                st.write(f"Verejné kapre, ktoré sieť nevidela: **{t.get('top1')}/{t.get('queries')}** správne.")
            else:
                st.write(f"Odporúčanie: **{'nasadiť' if r.get('recommend') else 'nenasadzovať'}** – {r.get('why')}")
                st.json({k: r.get(k) for k in ("catches", "confirmed_fish", "holdout_fish",
                                                "field_old", "field_new", "zenodo_old", "zenodo_new")})
            if m["status"] == "candidate":
                y1, y2 = st.columns(2)
                if y1.button("Nasadiť tento model", key=f"a{m['sha']}"):
                    with st.spinner("Nasadzujem a prepočítavam úlovky…"):
                        activate(H, m["sha"], progress=lambda t: None)
                    st.rerun()
                if y2.button("Zamietnuť", key=f"r{m['sha']}"):
                    reject(H, m["sha"]); st.rerun()

elif page == "Denník":
    st.button("Obnoviť")
    for e in H.journal(300):
        st.text(f"{e['ts']}  {e['kind']:<14} {json.dumps(e['detail'], ensure_ascii=False)[:220]}")
