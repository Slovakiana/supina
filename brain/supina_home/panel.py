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
page = st.sidebar.radio("Stránka", ["🧠 Mozog naživo", "Prehľad", "Návrhy", "🔍 Porovnať", "Ryby",
                                    "Úlovky", "Učenie", "Denník"])
st.sidebar.caption(f"Priečinok: {H.root}")
st.sidebar.caption(f"Fotky dávaj do: {H.inbox}")

if page == "🧠 Mozog naživo":
    import altair as alt
    import pandas as pd
    import streamlit.components.v1 as components
    from supina_home import viz

    STATIC = Path(__file__).with_name("static")
    st.caption("Všetko na tejto stránke sú skutočné dáta mozgu: každý bod je úlovok v pamäti, "
               "každá čiara porovnanie, ktoré mozog naozaj urobil. Animácia beží stále, dáta sa "
               "dočítavajú každé 2 sekundy. Prejdi myšou na bod a uvidíš rybu.")

    from supina_home import present

    @st.fragment(run_every=2)
    def feed():
        present.build(H, STATIC)

    feed()
    st.link_button("📺 Prezentačný režim na celú obrazovku", "/app/static/zive.html", type="primary")
    components.html(viz.brain_html(660), height=670)

    st.divider()
    v1, v2 = st.columns(2)
    with v1:
        st.subheader("👁 Čo mozog vidí")
        ok = H.catches("ok")
        if ok:
            ids = [c["id"] for c in ok][::-1]
            last = H.get("last_seen")
            pick = st.selectbox("Úlovok", ids, index=ids.index(last) if last in ids else 0,
                                format_func=lambda i: f"#{i} {Path(H.catch(i)['source']).name}")
            img = viz.vision_image(H, pick)
            if img is not None:
                st.image(img)
            c = H.catch(pick)
            st.caption(f"Biely rámik = zóna šupín, ktorú porovnáva. Farebné obdĺžniky = 8 dlaždíc, "
                       f"z ktorých neurónová sieť robí odtlačok (8 × 256 čísel). Žlté bodky = "
                       f"{c['points']} bodov šupín pre geometrické porovnanie.")
        else:
            st.info("V pamäti ešte nie je žiadny úlovok.")
    with v2:
        st.subheader("🔗 Prečo si myslí, že je to tá istá ryba")
        with H.db() as cdb:
            top = [dict(r) for r in cdb.execute(
                "SELECT a,b,geo,verdict FROM pairs WHERE (geo>=21 OR verdict='same') "
                "AND COALESCE(verdict,'')!='different' ORDER BY verdict='same' DESC, geo DESC LIMIT 20")]
        if top:
            choice = st.selectbox("Pár", range(len(top)),
                                  format_func=lambda k: f"#{top[k]['a']} ↔ #{top[k]['b']} · {top[k]['geo']} bodov"
                                  + (" · potvrdené" if top[k]["verdict"] == "same" else ""))
            r = top[choice]
            img, n = viz.match_image(H, r["a"], r["b"], 760)
            if img is not None:
                st.image(img)
            st.caption(f"Zelené čiary spájajú {n} šupín, ktoré po geometrickom overení sedia na seba. "
                       "Na verejných kaproch (Zenodo) mali cudzie ryby najviac 11 takých bodov, tá istá ryba typicky okolo 59.")
        else:
            st.info("Zatiaľ žiadna silná zhoda.")

    h1, h2 = st.columns(2)
    with h1:
        st.subheader("⚖️ Sila dôkazov")
        hist = viz.geo_histogram(H)
        if hist:
            df = pd.DataFrame(hist)
            bars = alt.Chart(df).mark_bar(opacity=0.85).encode(
                x=alt.X("body:Q", bin=alt.Bin(step=2), title="zhodné body šupín v páre"),
                y=alt.Y("count():Q", title="počet párov", scale=alt.Scale(type="symlog")),
                color=alt.Color("pár:N", scale=alt.Scale(
                    domain=["nepotvrdené", "potvrdené: tá istá", "potvrdené: iná"],
                    range=["#5a7bb5", "#5fe68a", "#ff6b6b"]), legend=alt.Legend(orient="top", title=None)))
            thr = pd.DataFrame({"x": [21, 25], "t": ["možno ≥21", "silná ≥25"], "a": ["right", "left"]})
            rules = alt.Chart(thr).mark_rule(color="#ffc94d", strokeDash=[4, 4]).encode(x="x:Q")
            labels = alt.layer(*[alt.Chart(thr[thr.a == a]).mark_text(
                align=a, dx=-5 if a == "right" else 5, y=8, color="#ffc94d").encode(x="x:Q", text="t:N")
                for a in ("right", "left")])
            st.altair_chart((bars + rules + labels).properties(height=280), use_container_width=True)
            st.caption("Každý porovnaný pár úlovkov. Cudzie ryby sú vľavo, tá istá ryba vyskočí ďaleko "
                       "doprava. Žlté čiary sú prahy, od ktorých mozog navrhuje pár.")
        else:
            st.info("Zatiaľ žiadne porovnania.")
    with h2:
        st.subheader("📈 Krivka učenia")
        curve = H.get("learn_curve", [])
        if curve:
            st.line_chart(pd.DataFrame(curve).set_index("step")["loss"], height=280, color="#c77dff")
            st.caption("Strata posledného učenia. Klesá = sieť sa zlepšuje v rozlišovaní rýb.")
        else:
            st.info("Sieť sa zatiaľ neučila.")

    st.subheader("🧬 Generácie siete")
    gens = H.model_list()
    if gens:
        rows = []
        for m in reversed(gens):
            t = m["report"].get("test") or m["report"].get("zenodo_new") or {}
            rows.append({"vznik": m["created"][:16].replace("T", " "),
                         "druh": "základ" if m["kind"] == "zaklad" else "učenie",
                         "stav": {"active": "🟢 aktívny", "candidate": "🟡 kandidát",
                                  "retired": "⚪ vyradený", "rejected": "🔴 zamietnutý"}.get(m["status"], m["status"]),
                         "test (Zenodo)": f"{t['top1']}/{t['queries']}" if t else "–",
                         "odporúčanie": ("nasadiť" if m["report"].get("recommend") else "nie")
                         if "recommend" in m["report"] else "–",
                         "SHA": m["sha"][:12]})
        st.dataframe(pd.DataFrame(rows), hide_index=True, use_container_width=True)

    st.subheader("🗺 Mapa neurónových odtlačkov")
    pts = viz.fingerprint_map(H)
    if pts:
        df = pd.DataFrame(pts)
        st.altair_chart(alt.Chart(df).mark_circle(size=140, opacity=0.9).encode(
            x=alt.X("x:Q", axis=None, scale=alt.Scale(zero=False, padding=20)),
            y=alt.Y("y:Q", axis=None, scale=alt.Scale(zero=False, padding=20)),
            color=alt.Color("ryba:N", legend=alt.Legend(orient="right")),
            tooltip=list(df.columns)).properties(height=400).interactive(), use_container_width=True)
        st.caption("Každý bod je jeden úlovok tak, ako ho vidí neurónová sieť (zmenšené z 2048 čísel do 2D). "
                   "Úlovky tej istej ryby by sa mali s učením približovať k sebe.")
    else:
        st.info("Mapa sa ukáže, keď budú aspoň 3 úlovky a aktívna sieť.")

elif page == "Prehľad":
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
               "(Zenodo: tá istá ryba typicky ~59, cudzie najviac 11). Sieť = podobnosť neurónových odtlačkov.")
    from supina_home.think import DEEP_MAYBE, GEO_MAYBE
    allrows = proposals(H, 1000)

    def source(r):
        g, d = (r["geo"] or 0) >= GEO_MAYBE, (r.get("deep") or 0) >= DEEP_MAYBE
        return "oboje" if g and d else "prvé" if g else "druhé" if d else "sieť"
    cnt = {k: sum(source(r) == k for r in allrows) for k in ("prvé", "druhé", "oboje", "sieť")}
    pick = st.radio("Zobraziť návrhy", ["všetky", "prvé oči", "druhé oči", "oboje oči"], horizontal=True,
                    help=f"prvé oči {cnt['prvé']} · druhé oči {cnt['druhé']} · oboje {cnt['oboje']} · sieť {cnt['sieť']}")
    want = {"prvé oči": {"prvé"}, "druhé oči": {"druhé"}, "oboje oči": {"oboje"}}.get(pick)
    rows = [r for r in allrows if want is None or source(r) in want][:20]
    st.caption(f"Otvorených návrhov: {len(allrows)} (prvé oči {cnt['prvé']}, druhé oči {cnt['druhé']}, "
               f"oboje {cnt['oboje']}, len sieť {cnt['sieť']}). Zobrazených najviac 20 naraz.")
    if not rows:
        st.info("Žiadne otvorené návrhy. Pridaj fotky do inboxu alebo spusti rozmýšľanie.")
    for r in rows:
        a, b = H.catch(r["a"]), H.catch(r["b"])
        with st.container(border=True):
            lab = "🟢 silný" if r["level"] == "silna" else "🟡 možný"
            sim = "–" if r["sim"] is None else f"{r['sim']:.3f}"
            dp = "" if r.get("deep") is None else f" · druhé oči **{r['deep']}**"
            st.write(f"{lab} návrh · body šupín **{r['geo']}**{dp} · sieť {sim}")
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
            if st.toggle("Ukáž zhodné šupiny", key=f"m{r['a']}-{r['b']}"):
                from supina_home import viz
                img, n = viz.match_image(H, r["a"], r["b"], 900)
                if img is not None:
                    st.image(img, caption=f"{n} šupín sedí na seba")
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

elif page == "🔍 Porovnať":
    from supina_home import deep, viz
    from supina_home.think import (DEEP_MAYBE, DEEP_STRONG, GEO_MAYBE, GEO_STRONG, _deep_prints,
                                   _prints, decide, deep_geometry, geometry)
    st.write("Vyber dva úlovky a mozog ti ukáže všetky svoje dôkazy, či ide o tú istú rybu. "
             "Nič sa tým nezapíše – rozhodneš až ty tlačidlom dole.")
    ok = H.catches("ok")
    ids = [c["id"] for c in ok][::-1]
    if len(ids) < 2:
        st.info("Na porovnanie treba aspoň dva úlovky.")
        st.stop()

    def name(i):
        c = H.catch(i)
        return f"#{i} · {Path(c['source']).name}"

    x1, x2 = st.columns(2)
    a = x1.selectbox("Úlovok A", ids, index=1, format_func=name)
    b = x2.selectbox("Úlovok B", ids, index=0, format_func=name)
    for col, i in ((x1, a), (x2, b)):
        img = crop_rgb(H.catch(i), 600)
        if img is not None:
            col.image(img, caption=side_sk(H.catch(i)))
    if a == b:
        st.warning("Vyber dva rôzne úlovky.")
        st.stop()
    lo, hi = min(a, b), max(a, b)
    with st.spinner("Porovnávam…"):
        pr = _prints(H)
        geo = geometry(pr[lo], pr[hi]) if lo in pr and hi in pr else 0
        dp = None
        if deep.ready():
            from supina_home.ingest import deep_catch
            have = _deep_prints(H)
            for i in (lo, hi):
                if i not in have:
                    deep_catch(H, i)
            have = _deep_prints(H)
            dp = deep_geometry(have[lo], have[hi])
        with H.db() as c:
            pair = c.execute("SELECT * FROM pairs WHERE a=? AND b=?", (lo, hi)).fetchone()
    sim = pair["sim"] if pair else None

    def verdict(v, maybe, strong):
        if v is None:
            return "–"
        return "🟢 silná zhoda" if v >= strong else "🟡 možná zhoda" if v >= maybe else "⚪ bez zhody"

    m1, m2, m3 = st.columns(3)
    m1.metric("Prvé oči (SIFT): zhodné šupiny", geo, help=f"možno od {GEO_MAYBE}, silná od {GEO_STRONG}")
    m1.caption(verdict(geo, GEO_MAYBE, GEO_STRONG))
    if dp is None:
        m2.metric("Druhé oči: zhodné body", "–")
        m2.caption("Druhé oči nie sú nainštalované (spusti znova instaluj.ps1).")
    else:
        m2.metric("Druhé oči (ALIKED + LightGlue): zhodné body", dp,
                  help=f"možno od {DEEP_MAYBE}, silná od {DEEP_STRONG}")
        m2.caption(verdict(dp, DEEP_MAYBE, DEEP_STRONG))
    m3.metric("Naša sieť: podobnosť", "–" if sim is None else f"{sim:.3f}")
    m3.caption("hrubý filter, rozhodujú body šupín")
    t1, t2 = st.tabs(["Zhodné šupiny – prvé oči", "Zhodné body – druhé oči"])
    with t1:
        img, n = viz.match_image(H, lo, hi, 1000)
        if img is not None:
            st.image(img, caption=f"{n} bodov sedí na seba (zelené čiary)")
    with t2:
        if dp is None:
            st.info("Druhé oči nie sú nainštalované.")
        else:
            img, n = viz.deep_match_image(H, lo, hi, 1000)
            if img is not None:
                st.image(img, caption=f"{n} bodov sedí na seba po našom overení")
    if pair and pair["verdict"]:
        st.info(f"Tvoje doterajšie rozhodnutie: **{ {'same': 'tá istá', 'different': 'iná', 'unsure': 'neviem'}[pair['verdict']] }**")
    k1, k2, k3, _ = st.columns([1, 1, 1, 3])
    if k1.button("✅ Tá istá ryba"):
        decide(H, lo, hi, "same"); st.success("Zapísané.")
    if k2.button("❌ Iná ryba"):
        decide(H, lo, hi, "different"); st.success("Zapísané.")
    if k3.button("🤔 Neviem"):
        decide(H, lo, hi, "unsure"); st.success("Zapísané.")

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
