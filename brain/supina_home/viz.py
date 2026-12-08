"""Obrázky a dáta pre panel „Mozog naživo“. Všetko zo skutočných dát mozgu."""

from __future__ import annotations

import json

import cv2
import numpy as np

from supina_brain.features import WORK_WIDTH, Features, _flank_box

from . import neural
from .store import Home, unpack, vec_from

GREEN = (90, 230, 120)
GOLD = (60, 200, 255)


def _prints(home: Home, cid: int) -> list[Features]:
    with home.db() as c:
        rows = c.execute("SELECT variant,data FROM prints WHERE catch=? ORDER BY variant", (cid,)).fetchall()
    out = []
    for r in rows:
        d = unpack(r["data"])
        out.append(Features(d["xy"], d["des"]))
    return out


def _crop(home: Home, catch: dict) -> np.ndarray | None:
    return cv2.imread(str(home.crops / catch["crop"])) if catch and catch.get("crop") else None


def _to_crop(xy: np.ndarray, shape, mirrored: bool) -> np.ndarray:
    """Body z pripraveného boku (šírka 800) → pixely uloženého výrezu."""
    h, w = shape[:2]
    y0, y1, x0, x1 = _flank_box(h, w)
    s = (x1 - x0) / WORK_WIDTH
    pts = np.stack([x0 + xy[:, 0] * s, y0 + xy[:, 1] * s], 1)
    if mirrored:
        pts[:, 0] = w - 1 - pts[:, 0]
    return pts


def match_points(pa: list[Features], pb: list[Features], ratio: float = 0.8):
    """Zhodné body, ktoré prežijú geometrické overenie (to isté ako skóre)."""
    flann = cv2.FlannBasedMatcher(dict(algorithm=1, trees=4), dict(checks=48))
    best = (0, None, None, 0, 0)
    for va, a in enumerate(pa):
        for vb, b in enumerate(pb):
            if len(a) < 8 or len(b) < 8:
                continue
            good = [m for m, n in (p for p in flann.knnMatch(a.des, b.des, k=2) if len(p) == 2)
                    if m.distance < ratio * n.distance]
            if len(good) < 8:
                continue
            src = a.xy[[m.queryIdx for m in good]]
            dst = b.xy[[m.trainIdx for m in good]]
            _, mask = cv2.estimateAffinePartial2D(src, dst, method=cv2.RANSAC,
                                                  ransacReprojThreshold=6.0, maxIters=4000,
                                                  confidence=0.999, refineIters=10)
            if mask is None:
                continue
            k = mask.ravel().astype(bool)
            if k.sum() > best[0]:
                best = (int(k.sum()), src[k], dst[k], va, vb)
    return best


def match_image(home: Home, a: int, b: int, width: int = 900) -> tuple[np.ndarray | None, int]:
    """Dva výrezy nad sebou a čiary medzi šupinami, ktoré sedia na seba."""
    ca, cb = home.catch(a), home.catch(b)
    ia, ib = _crop(home, ca), _crop(home, cb)
    if ia is None or ib is None:
        return None, 0
    n, src, dst, va, vb = match_points(_prints(home, a), _prints(home, b))

    def fit(img):
        s = width / img.shape[1]
        return cv2.resize(img, (width, round(img.shape[0] * s))), s

    ra, sa = fit(ia)
    rb, sb = fit(ib)
    gap = 24
    canvas = np.zeros((ra.shape[0] + rb.shape[0] + gap, width, 3), np.uint8)
    canvas[:ra.shape[0]] = ra
    canvas[ra.shape[0] + gap:] = rb
    if n:
        pa = _to_crop(src, ia.shape, va == 1) * sa
        pb = _to_crop(dst, ib.shape, vb == 1) * sb
        pb[:, 1] += ra.shape[0] + gap
        overlay = canvas.copy()
        for (x1, y1), (x2, y2) in zip(pa, pb):
            cv2.line(overlay, (int(x1), int(y1)), (int(x2), int(y2)), GREEN, 1, cv2.LINE_AA)
        canvas = cv2.addWeighted(overlay, 0.65, canvas, 0.35, 0)
        for x, y in np.vstack([pa, pb]):
            cv2.circle(canvas, (int(x), int(y)), 4, GOLD, -1, cv2.LINE_AA)
    return cv2.cvtColor(canvas, cv2.COLOR_BGR2RGB), n


def deep_match_image(home: Home, a: int, b: int, width: int = 900) -> tuple[np.ndarray | None, int]:
    """To isté ako match_image, ale body a čiary druhých očí (ALIKED + LightGlue + naše overenie)."""
    from . import deep
    from .think import _deep_prints
    dp = _deep_prints(home)
    ca, cb = home.catch(a), home.catch(b)
    ia, ib = _crop(home, ca), _crop(home, cb)
    if ia is None or ib is None or a not in dp or b not in dp:
        return None, 0
    n, src, dst, va, vb = deep.best_match(dp[a], dp[b])

    def back(pts, shape, flipped):
        p = pts.astype(np.float32) * (shape[1] / deep.WIDTH)
        if flipped:
            p[:, 0] = shape[1] - 1 - p[:, 0]
        return p

    def fit(img):
        s = width / img.shape[1]
        return cv2.resize(img, (width, round(img.shape[0] * s))), s

    ra, sa = fit(ia)
    rb, sb = fit(ib)
    gap = 24
    canvas = np.zeros((ra.shape[0] + rb.shape[0] + gap, width, 3), np.uint8)
    canvas[:ra.shape[0]] = ra
    canvas[ra.shape[0] + gap:] = rb
    if n:
        pa = back(src, ia.shape, va == 1) * sa
        pb = back(dst, ib.shape, vb == 1) * sb
        pb[:, 1] += ra.shape[0] + gap
        overlay = canvas.copy()
        for (x1, y1), (x2, y2) in zip(pa, pb):
            cv2.line(overlay, (int(x1), int(y1)), (int(x2), int(y2)), (255, 200, 60), 1, cv2.LINE_AA)
        canvas = cv2.addWeighted(overlay, 0.65, canvas, 0.35, 0)
        for x, y in np.vstack([pa, pb]):
            cv2.circle(canvas, (int(x), int(y)), 3, GOLD, -1, cv2.LINE_AA)
    return cv2.cvtColor(canvas, cv2.COLOR_BGR2RGB), n


def vision_image(home: Home, cid: int, width: int = 900) -> np.ndarray | None:
    """Čo mozog vidí: výrez ryby, zóna šupín, 8 dlaždíc siete a body odtlačku."""
    c = home.catch(cid)
    img = _crop(home, c)
    if img is None:
        return None
    h, w = img.shape[:2]
    y0, y1, x0, x1 = _flank_box(h, w)
    out = (img * 0.55).astype(np.uint8)
    out[y0:y1, x0:x1] = img[y0:y1, x0:x1]
    cv2.rectangle(out, (x0, y0), (x1, y1), (255, 255, 255), 2, cv2.LINE_AA)
    fw, fh = x1 - x0, y1 - y0
    sx = fw / neural.FLANK_W
    fh_t = max(neural.TILE_H, round(fh * neural.FLANK_W / fw))
    sy = fh / fh_t
    xs = np.linspace(0, neural.FLANK_W - neural.TILE_W, neural.COLS).round()
    ys = np.linspace(0, fh_t - neural.TILE_H, neural.ROWS).round()
    hues = [(255, 140, 60), (60, 200, 255), (200, 90, 255), (90, 230, 120)]
    k = 0
    for ty in ys:
        for tx in xs:
            p1 = (int(x0 + tx * sx), int(y0 + ty * sy))
            p2 = (int(x0 + (tx + neural.TILE_W) * sx), int(y0 + (ty + neural.TILE_H) * sy))
            cv2.rectangle(out, p1, p2, hues[k % 4], 2, cv2.LINE_AA)
            k += 1
    pr = _prints(home, cid)
    if pr:
        for x, y in _to_crop(pr[0].xy, img.shape, False):
            cv2.circle(out, (int(x), int(y)), 2, GOLD, -1, cv2.LINE_AA)
    s = width / w
    out = cv2.resize(out, (width, round(h * s)))
    return cv2.cvtColor(out, cv2.COLOR_BGR2RGB)


def fingerprint_map(home: Home) -> list[dict]:
    """Neurónové odtlačky zmenšené na 2D (PCA): blízko = sieť ich vidí podobne."""
    act = home.active_model()
    if not act:
        return []
    with home.db() as c:
        rows = c.execute("SELECT e.catch, e.vec, c.fish, c.source FROM embeddings e "
                         "JOIN catches c ON c.id=e.catch WHERE e.model=? AND e.variant=0",
                         (act["sha"],)).fetchall()
    if len(rows) < 3:
        return []
    x = np.stack([vec_from(r["vec"]).reshape(-1) for r in rows])
    x = x - x.mean(0)
    _, _, vt = np.linalg.svd(x, full_matrices=False)
    p = x @ vt[:2].T
    return [{"x": float(a), "y": float(b), "úlovok": int(r["catch"]),
             "ryba": f"ryba {r['fish']}" if r["fish"] else "zatiaľ sama"}
            for (a, b), r in zip(p, rows)]




# ---------------------------------------------------------------------------
# Živý mozog: dáta sa zapisujú do statického súboru, ktorý si animácia sama
# dočítava každé 2 s. Animácia sa tak nikdy nereštartuje.
# ---------------------------------------------------------------------------
STAGES = {"idle", "prijem", "rozmyslanie", "ucenie"}


def brain_data(home: Home) -> dict:
    catches = home.catches("ok")
    with home.db() as c:
        pairs = [dict(r) for r in c.execute(
            "SELECT a,b,geo,verdict,level FROM pairs WHERE level!='nic' OR verdict IS NOT NULL "
            "OR geo>=12 ORDER BY geo DESC LIMIT 800")]
        n_pairs = c.execute("SELECT COUNT(*) FROM pairs").fetchone()[0]
        rejected = c.execute("SELECT COUNT(*) FROM catches WHERE status='rejected'").fetchone()[0]
        decided = c.execute("SELECT COUNT(*) FROM pairs WHERE verdict IS NOT NULL").fetchone()[0]
        points = c.execute("SELECT COALESCE(SUM(points),0) FROM catches WHERE status='ok'").fetchone()[0]
    act = home.get("activity") or {"stage": "idle", "text": "Odpočívam a čakám na nové fotky."}
    syn = []
    am = home.active_model()
    if am:
        with home.db() as c:
            rows = c.execute("SELECT catch,vec FROM embeddings WHERE model=? AND variant=0 "
                             "ORDER BY catch", (am["sha"],)).fetchall()
        if len(rows) >= 3:
            ids = [r["catch"] for r in rows]
            m = neural.similarity_matrix([vec_from(r["vec"]) for r in rows])
            np.fill_diagonal(m, -9)
            for i, a in enumerate(ids):
                for j in np.argsort(-m[i])[:2]:
                    syn.append({"a": a, "b": ids[int(j)], "s": round(float(m[i, j]), 3)})
    models = home.model_list()
    gens = [{"sha": m["sha"][:8], "kind": m["kind"], "status": m["status"],
             "created": m["created"][:16].replace("T", " "),
             "test": (m["report"].get("test") or m["report"].get("zenodo_new") or {}).get("top1"),
             "queries": (m["report"].get("test") or m["report"].get("zenodo_new") or {}).get("queries"),
             "recommend": m["report"].get("recommend")}
            for m in reversed(models)]
    events = []
    for e in home.journal(40):
        d = e["detail"]
        events.append({"id": e["id"], "ts": e["ts"][11:19], "kind": e["kind"],
                       "catch": d.get("catch"), "a": d.get("a"), "b": d.get("b"),
                       "verdict": d.get("verdict"), "file": d.get("file"),
                       "pairs": d.get("pairs"), "strong": d.get("strong_open"),
                       "reason": (d.get("reason") or "")[:80]})
    try:
        import torch
        gpu = torch.cuda.get_device_name(0) if torch.cuda.is_available() else "procesor (CPU)"
    except Exception:  # noqa: BLE001
        gpu = "?"
    return {
        "nodes": [{"id": c["id"], "fish": c["fish"], "side": c["side"], "points": c["points"],
                   "file": c["source"].replace("\\", "/").rsplit("/", 1)[-1],
                   "taken": c["taken"], "thumb": f"thumbs/{c['id']}.jpg"} for c in catches],
        "edges": [{"a": p["a"], "b": p["b"], "geo": p["geo"] or 0, "v": p["verdict"],
                   "level": p["level"]} for p in pairs],
        "synapses": syn,
        "activity": act if act.get("stage") in STAGES else {**act, "stage": "idle"},
        "last_seen": home.get("last_seen"),
        "events": events,
        "generations": gens,
        "stats": {"catches": len(catches), "rejected": rejected, "pairs": n_pairs,
                  "decided": decided, "points": int(points),
                  "fish": len({c["fish"] for c in catches if c["fish"]}),
                  "models": len(models), "active": (am or {}).get("sha", "")[:8],
                  "params": 429_000, "gpu": gpu},
        "curve": home.get("learn_curve", []),
    }


def write_static(home: Home, folder) -> None:
    """Zapíše brain.json a náhľady úlovkov (len výrez ryby) pre animáciu."""
    from pathlib import Path
    folder = Path(folder)
    thumbs = folder / "thumbs"
    thumbs.mkdir(parents=True, exist_ok=True)
    data = brain_data(home)
    for n in data["nodes"]:
        t = thumbs / f"{n['id']}.jpg"
        if not t.exists():
            c = home.catch(n["id"])
            img = _crop(home, c)
            if img is not None:
                s = 220 / img.shape[1]
                cv2.imwrite(str(t), cv2.resize(img, (220, max(1, round(img.shape[0] * s)))),
                            [cv2.IMWRITE_JPEG_QUALITY, 80])
    tmp = folder / "brain.json.tmp"
    tmp.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    tmp.replace(folder / "brain.json")


def geo_histogram(home: Home) -> list[dict]:
    """Rozdelenie síl dôkazu (body šupín) cez všetky porovnané páry."""
    with home.db() as c:
        rows = c.execute("SELECT geo, verdict FROM pairs WHERE geo IS NOT NULL").fetchall()
    out = []
    for r in rows:
        kind = ("potvrdené: tá istá" if r["verdict"] == "same" else
                "potvrdené: iná" if r["verdict"] == "different" else "nepotvrdené")
        out.append({"body": min(int(r["geo"]), 80), "pár": kind})
    return out


PANEL_BASE = ("(() => { try { return new URL('/app/static/', window.parent.location.href).href }"
              " catch(e) { return '/app/static/' } })()")


def brain_html(height: int = 660, base: str = PANEL_BASE) -> str:
    """Animácia mozgu. base = JS výraz s adresou priečinka s brain.json."""
    return BRAIN_HTML.replace("__H__", str(height)).replace("__BASE__", base)


BRAIN_HTML = r"""
<style>
  #wrap{position:relative;width:100%;height:__H__px;background:radial-gradient(ellipse at 50% 55%,#0b1430 0%,#05080f 70%);border-radius:16px;overflow:hidden;font-family:'Segoe UI',system-ui,sans-serif;color:#dce8ff;user-select:none}
  #wrap:fullscreen{height:100vh;border-radius:0}
  canvas{position:absolute;inset:0;width:100%;height:100%}
  .hud{position:absolute;pointer-events:none;text-shadow:0 0 8px #000}
  #stage{left:20px;top:14px}
  #stage .t{font-size:24px;font-weight:800;letter-spacing:.3px}
  #stage .s{font-size:14px;color:#b9c9e6;margin-top:2px}
  #bar{width:280px;height:6px;background:#1a2440;border-radius:4px;margin-top:8px;overflow:hidden}
  #bar div{height:100%;width:0;background:linear-gradient(90deg,#3cc8ff,#c77dff);transition:width .8s}
  #vitals{right:18px;top:14px;display:grid;grid-template-columns:repeat(3,auto);gap:6px 16px;text-align:right}
  .v .n{font-size:22px;font-weight:800;color:#fff;font-variant-numeric:tabular-nums}
  .v .l{font-size:11px;color:#7f97bd;text-transform:uppercase;letter-spacing:.8px}
  #ticker{left:0;right:0;bottom:0;height:30px;background:linear-gradient(0deg,rgba(5,8,15,.95),rgba(5,8,15,0));overflow:hidden;white-space:nowrap;font-size:13px;color:#9fb6da}
  #ticker span{display:inline-block;padding:8px 0 0 100%;animation:tick 60s linear infinite}
  @keyframes tick{to{transform:translateX(-100%)}}
  #legend{left:20px;bottom:36px;font-size:12px;color:#8aa4c0;line-height:1.7}
  #gens{right:18px;top:122px;text-align:right;font-size:12px;color:#8aa4c0;line-height:1.9;max-width:260px}
  .chip{display:block!important;width:max-content;margin-left:auto!important}
  .chip{display:inline-block;padding:1px 8px;border-radius:10px;margin-left:4px;border:1px solid #2a3a60;background:#0d1730}
  .chip.active{border-color:#5fe68a;color:#5fe68a}
  .chip.candidate{border-color:#ffc94d;color:#ffc94d}
  #tip{position:absolute;display:none;pointer-events:none;background:rgba(8,14,30,.96);border:1px solid #2f4b85;border-radius:10px;padding:8px;font-size:12px;color:#cfe0ff;box-shadow:0 6px 30px #000a;max-width:240px}
  #tip img{width:220px;border-radius:6px;display:block;margin-bottom:6px;background:#000}
  #fs{position:absolute;right:14px;bottom:38px;pointer-events:auto;background:#0d1730;border:1px solid #2a3a60;color:#9fb6da;border-radius:8px;padding:4px 10px;font-size:12px;cursor:pointer}
  #toast{position:absolute;left:50%;top:18%;transform:translate(-50%,-50%) scale(.8);opacity:0;font-size:26px;font-weight:800;color:#fff;text-shadow:0 0 18px currentColor;transition:all .5s;pointer-events:none;white-space:nowrap}
</style>
<div id="wrap">
  <canvas id="c"></canvas>
  <div class="hud" id="stage"><div class="t" id="st-t">🧠 Prebúdzam sa…</div><div class="s" id="st-s"></div><div id="bar"><div></div></div></div>
  <div class="hud" id="vitals"></div>
  <div class="hud" id="legend">
    <span style="color:#5a96ff">─</span> podobné podľa neurónovej siete &nbsp;
    <span style="color:#5fe68a">━</span> tá istá ryba &nbsp;
    <span style="color:#ffc94d">━</span> možno &nbsp;
    <span style="color:#ff6b6b">┅</span> iná ryba<br>
    bod = úlovok v pamäti · farba = jedna ryba · svetielka = skutočné porovnania · prejdi myšou na bod
  </div>
  <div class="hud" id="gens"></div>
  <div class="hud" id="ticker"><span id="tick-s"></span></div>
  <button id="fs">⛶ celá obrazovka</button>
  <div id="tip"></div>
  <div id="toast"></div>
</div>
<script>
const BASE = __BASE__;
const cv = document.getElementById('c'), ctx = cv.getContext('2d');
const wrap = document.getElementById('wrap');
let W = 0, H = 0, DPR = 1;
function resize(){ const r = cv.getBoundingClientRect(); DPR = devicePixelRatio || 1; W = cv.width = r.width*DPR; H = cv.height = r.height*DPR; }
resize(); addEventListener('resize', resize);
document.getElementById('fs').onclick = () => document.fullscreenElement ? document.exitFullscreen() : wrap.requestFullscreen();

let D = null, nodes = [], byId = {}, edges = [], syns = [], lastEvent = 0, firstLoad = true;
const shown = {};           // zobrazené hodnoty (plynulé dobiehanie čísel)
const flying = [];          // fotky letiace do pamäte
const ripples = [], bursts = [], pulses = [];
const imgs = {};
const STAGE = {idle:['🌙 Odpočíva','Čakám na nové fotky v inboxe.','70,110,200'],
               prijem:['👁 Vidí','','255,170,60'],
               rozmyslanie:['💭 Rozmýšľa','','60,200,255'],
               ucenie:['⚡ Učí sa','','200,90,255']};
const hue = f => f ? (f*137.508) % 360 : null;
function place(i, n){ const k = i + 1, a = k*2.39996, r = Math.sqrt(k/(Math.max(n, 12) + 1));
  return [0.5 + 0.36*r*Math.cos(a), 0.56 + 0.30*r*Math.sin(a)]; }
function thumb(n){ if (!imgs[n.id]){ const im = new Image(); im.src = BASE + n.thumb + '?v=1'; imgs[n.id] = im; } return imgs[n.id]; }
function toast(text, color){ const t = document.getElementById('toast'); t.textContent = text; t.style.color = color;
  t.style.opacity = 1; t.style.transform = 'translate(-50%,-50%) scale(1)';
  clearTimeout(t._h); t._h = setTimeout(() => { t.style.opacity = 0; t.style.transform = 'translate(-50%,-50%) scale(.8)'; }, 2600); }

function ingest(data){
  const old = byId; D = data; byId = {};
  const n = data.nodes.length;
  nodes = data.nodes.map((nd, i) => {
    const [u, v] = place(i, n), prev = old[nd.id];
    const o = {...nd, u, v, ph: prev ? prev.ph : Math.random()*6.28, born: prev ? prev.born : (firstLoad ? -999 : performance.now())};
    byId[nd.id] = o; return o; });
  edges = data.edges.filter(e => byId[e.a] && byId[e.b]);
  syns = (data.synapses || []).filter(e => byId[e.a] && byId[e.b]);
  // udalosti od posledného načítania → efekty
  const evs = (data.events || []).filter(e => e.id > lastEvent).sort((a, b) => a.id - b.id);
  if (!firstLoad) for (const e of evs){
    if (e.kind === 'PRIJATY' && byId[e.catch]) flying.push({id: e.catch, t0: performance.now()});
    if (e.kind === 'ODMIETNUTY') toast('🚫 fotku som odmietol', '#ff8a8a');
    if (e.kind === 'ROZHODNUTIE' && e.verdict === 'same'){ bursts.push({a: e.a, b: e.b, t0: performance.now()}); toast('✨ nová potvrdená ryba', '#5fe68a'); }
    if (e.kind === 'ROZMYSLANIE') ripples.push({t0: performance.now(), c: '60,200,255'});
    if (e.kind === 'NASADENY'){ ripples.push({t0: performance.now(), c: '95,230,138'}); toast('🚀 nasadený nový model', '#5fe68a'); }
    if (e.kind === 'MODEL') toast('🧪 nový kandidát siete', '#ffc94d');
  }
  if (data.events && data.events.length) lastEvent = Math.max(lastEvent, ...data.events.map(e => e.id));
  firstLoad = false;
  // HUD
  const a = data.activity || {}, st = STAGE[a.stage] || STAGE.idle;
  document.getElementById('st-t').textContent = st[0];
  document.getElementById('st-s').textContent = a.stage === 'idle' ? st[1] : (a.text || '');
  document.querySelector('#bar div').style.width = a.total ? (100*a.done/a.total) + '%' : '0%';
  document.getElementById('bar').style.opacity = a.total ? 1 : 0;
  const s = data.stats;
  window._vitals = [['catches','neurónov (úlovkov)'],['pairs','synapsií (porovnaní)'],['points','bodov šupín'],
                    ['fish','rýb potvrdených'],['decided','tvojich rozhodnutí'],['models','generácií siete']].map(([k, l]) => [k, l, s[k]]);
  document.getElementById('gens').innerHTML = 'generácie siete' + (data.generations || []).slice(-4).map(g =>
     `<span class="chip ${g.status}" title="${g.created}">${g.kind === 'zaklad' ? 'základ' : 'učenie'} ${g.sha}${g.test != null ? ' · ' + g.test + '/' + g.queries : ''}</span>`).join('')
     + `${s.gpu}<br>${Math.round(s.params/1000)} tis. parametrov`;
  const names = {PRIJATY:'👁 videl úlovok', ODMIETNUTY:'🚫 odmietol fotku', ROZMYSLANIE:'💭 porovnal', ROZHODNUTIE:'🙋 rozhodol si',
                 MODEL:'🧪 nový model', NASADENY:'🚀 nasadil', ZAMIETNUTY_MODEL:'🗑 zamietol model', START:'▶ štart', CHYBA:'⚠ chyba', PREPOCET_GEOMETRIE:'🔁 prepočítal geometriu'};
  document.getElementById('tick-s').textContent = (data.events || []).slice(0, 16).map(e =>
     `${e.ts} ${names[e.kind] || e.kind}${e.file ? ' ' + e.file : e.catch ? ' #' + e.catch : ''}${e.pairs ? ' ' + e.pairs + ' párov' : ''}${e.a ? ' ' + e.a + '↔' + e.b + ' ' + ({same:'tá istá', different:'iná', unsure:'neviem'}[e.verdict] || '') : ''}`).join('     ·     ');
}
async function poll(){
  try { const r = await fetch(BASE + 'brain.json?t=' + Date.now(), {cache: 'no-store'}); if (r.ok) ingest(await r.json()); } catch(e) {}
  setTimeout(poll, 2000);
}
poll();

// myš: náhľad úlovku
let mouse = null;
cv.addEventListener('mousemove', e => { const r = cv.getBoundingClientRect(); mouse = [(e.clientX - r.left)*DPR, (e.clientY - r.top)*DPR, e.clientX - r.left, e.clientY - r.top]; });
cv.addEventListener('mouseleave', () => { mouse = null; document.getElementById('tip').style.display = 'none'; });

function brainPath(cx, cy, rx, ry, t0){
  ctx.beginPath();
  for (let t = 0; t <= Math.PI*2 + 0.01; t += 0.02){
    const wob = 1 + 0.045*Math.sin(t*9 + t0*0.0004) + 0.03*Math.sin(t*17 + 1);
    const x = cx + rx*Math.cos(t)*wob, y = cy + ry*Math.sin(t)*wob*(Math.sin(t) > 0 ? 0.84 : 1);
    t === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
  }
  ctx.closePath();
}
const stars = Array.from({length: 120}, () => ({x: Math.random(), y: Math.random(), z: Math.random()}));
const ctrl = (x1, y1, x2, y2, b) => [(x1+x2)/2 + (y2-y1)*b, (y1+y2)/2 - (x2-x1)*b];
const qp = (t, x1, y1, mx, my, x2, y2) => [(1-t)*(1-t)*x1 + 2*(1-t)*t*mx + t*t*x2, (1-t)*(1-t)*y1 + 2*(1-t)*t*my + t*t*y2];

function frame(now){
  const s = DPR, cx = W*0.5, cy = H*0.57, rx = W*0.40, ry = H*0.36;
  ctx.clearRect(0, 0, W, H);
  // hviezdy s paralaxou
  for (const p of stars){ p.y -= 0.00015*(0.4 + p.z); if (p.y < 0) p.y = 1;
    ctx.fillStyle = `rgba(140,180,255,${0.15 + 0.35*p.z})`; ctx.fillRect(p.x*W, p.y*H, (1 + p.z)*s, (1 + p.z)*s); }
  if (!D){ requestAnimationFrame(frame); return; }
  const a = D.activity || {}, col = (STAGE[a.stage] || STAGE.idle)[2], busy = a.stage && a.stage !== 'idle';
  const breath = 0.5 + 0.5*Math.sin(now*0.0018*(busy ? 2.2 : 1));
  // aura mozgu
  ctx.save(); brainPath(cx, cy, rx, ry, now);
  const g = ctx.createRadialGradient(cx, cy, 10, cx, cy, rx*1.05);
  g.addColorStop(0, `rgba(${col},${0.10 + 0.10*breath + (busy ? 0.12 : 0)})`); g.addColorStop(1, 'rgba(5,8,15,0)');
  ctx.fillStyle = g; ctx.fill();
  ctx.strokeStyle = `rgba(${col},${0.35 + 0.35*breath})`; ctx.lineWidth = 2.2*s; ctx.shadowColor = `rgb(${col})`; ctx.shadowBlur = (16 + 14*breath)*s; ctx.stroke();
  ctx.restore();
  // závity mozgu
  ctx.strokeStyle = `rgba(${col},0.10)`; ctx.lineWidth = 1.2*s;
  for (let k = 0; k < 7; k++){ ctx.beginPath();
    for (let t = 0; t <= 1; t += 0.02){ const x = cx - rx*0.85 + rx*1.7*t, y = cy - ry*0.75 + ry*1.5*k/6 + 10*s*Math.sin(t*14 + k*1.3 + now*0.0005);
      t === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y); } ctx.stroke(); }
  ctx.strokeStyle = 'rgba(140,170,230,0.20)'; ctx.lineWidth = 1.6*s;
  ctx.beginPath(); ctx.moveTo(cx, cy - ry*0.98); ctx.bezierCurveTo(cx - 20*s, cy - ry*0.3, cx + 20*s, cy + ry*0.2, cx, cy + ry*0.78); ctx.stroke();
  const P = n => [n.u*W, n.v*H];
  // vlny po rozmýšľaní / nasadení
  for (let i = ripples.length - 1; i >= 0; i--){ const r = ripples[i], t = (now - r.t0)/1800; if (t > 1){ ripples.splice(i, 1); continue; }
    ctx.strokeStyle = `rgba(${r.c},${0.6*(1 - t)})`; ctx.lineWidth = 3*s; ctx.beginPath(); ctx.ellipse(cx, cy, rx*t, ry*t, 0, 0, 6.28); ctx.stroke(); }
  // synapsie (neurónová sieť)
  for (const e of syns){ const [x1, y1] = P(byId[e.a]), [x2, y2] = P(byId[e.b]);
    ctx.strokeStyle = `rgba(90,150,255,${0.07 + 0.06*Math.sin(now*0.001 + e.a)})`; ctx.lineWidth = 1*s;
    ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); }
  // spoje z porovnaní
  for (const e of edges){ const [x1, y1] = P(byId[e.a]), [x2, y2] = P(byId[e.b]), [mx, my] = ctrl(x1, y1, x2, y2, 0.15);
    let c = 'rgba(110,140,190,0.09)', w = 1;
    if (e.v === 'different'){ c = 'rgba(255,107,107,0.5)'; ctx.setLineDash([5*s, 5*s]); }
    else if (e.v === 'same' || e.geo >= 25){ c = `rgba(95,230,138,${0.5 + 0.35*breath})`; w = e.v === 'same' ? 3.2 : 2.4; ctx.shadowColor = '#5fe68a'; ctx.shadowBlur = 10*s; }
    else if (e.geo >= 21){ c = 'rgba(255,201,77,0.5)'; w = 1.6; }
    ctx.strokeStyle = c; ctx.lineWidth = w*s; ctx.beginPath(); ctx.moveTo(x1, y1); ctx.quadraticCurveTo(mx, my, x2, y2); ctx.stroke();
    ctx.setLineDash([]); ctx.shadowBlur = 0; }
  // svetielka (myšlienky): pri rozmýšľaní hustejšie
  const rate = a.stage === 'rozmyslanie' ? 3 : 1;
  for (const e of edges){ const strong = e.v === 'same' || e.geo >= 25;
    if (Math.random() < rate*(strong ? 0.035 : e.geo >= 21 ? 0.012 : 0.003)) pulses.push({a: e.a, b: e.b, t: 0, sp: 0.004 + Math.random()*0.01, c: strong ? '#b6ffcb' : '#ffe39a', bend: 0.15}); }
  for (const e of syns) if (Math.random() < 0.0025*rate) pulses.push({a: e.a, b: e.b, t: 0, sp: 0.006 + Math.random()*0.012, c: '#9cc3ff', bend: 0});
  for (let i = pulses.length - 1; i >= 0; i--){ const p = pulses[i]; p.t += p.sp;
    if (p.t >= 1 || !byId[p.a] || !byId[p.b]){ pulses.splice(i, 1); continue; }
    const [x1, y1] = P(byId[p.a]), [x2, y2] = P(byId[p.b]), [mx, my] = ctrl(x1, y1, x2, y2, p.bend), [x, y] = qp(p.t, x1, y1, mx, my, x2, y2);
    ctx.fillStyle = p.c; ctx.shadowColor = p.c; ctx.shadowBlur = 12*s; ctx.beginPath(); ctx.arc(x, y, 2.5*s, 0, 6.28); ctx.fill(); ctx.shadowBlur = 0; }
  // práve porovnávaný pár
  if (a.stage === 'rozmyslanie' && byId[a.a] && byId[a.b]){ const [x1, y1] = P(byId[a.a]), [x2, y2] = P(byId[a.b]);
    ctx.strokeStyle = `rgba(60,200,255,${0.5 + 0.5*Math.sin(now*0.02)})`; ctx.lineWidth = 3.5*s; ctx.shadowColor = '#3cc8ff'; ctx.shadowBlur = 24*s;
    ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); ctx.shadowBlur = 0; }
  // uzly
  let hover = null;
  for (const n of nodes){ const [x, y] = P(n), h = hue(n.fish), age = (now - n.born)/1000;
    const grow = Math.min(1, Math.max(0, age/0.8));
    let r = (n.fish ? 6.5 : 4.5)*s*(1 + 0.12*Math.sin(now*0.002 + n.ph))*(n.born < 0 ? 1 : grow);
    if (mouse && Math.hypot(mouse[0] - x, mouse[1] - y) < 12*s){ hover = n; r *= 1.8; }
    ctx.fillStyle = h === null ? 'rgba(175,200,240,0.9)' : `hsl(${h},90%,62%)`;
    ctx.shadowColor = ctx.fillStyle; ctx.shadowBlur = (n.fish ? 18 : 9)*s;
    ctx.beginPath(); ctx.arc(x, y, Math.max(0, r), 0, 6.28); ctx.fill(); ctx.shadowBlur = 0;
    if (n.born > 0 && age < 2.5){ ctx.strokeStyle = `rgba(255,170,60,${1 - age/2.5})`; ctx.lineWidth = 2*s; ctx.beginPath(); ctx.arc(x, y, r + age*28*s, 0, 6.28); ctx.stroke(); }
    if (n.id === D.last_seen){ ctx.strokeStyle = `rgba(255,170,60,${0.4 + 0.4*Math.sin(now*0.006)})`; ctx.lineWidth = 1.6*s;
      ctx.beginPath(); ctx.arc(x, y, r + 8*s, 0, 6.28); ctx.stroke(); } }
  // potvrdená ryba: ohňostroj
  for (let i = bursts.length - 1; i >= 0; i--){ const b = bursts[i], t = (now - b.t0)/2200; if (t > 1 || !byId[b.a]){ bursts.splice(i, 1); continue; }
    for (const id of [b.a, b.b]){ const n = byId[id]; if (!n) continue; const [x, y] = P(n);
      for (let k = 0; k < 14; k++){ const ang = k/14*6.28, d = t*60*s;
        ctx.fillStyle = `rgba(95,230,138,${1 - t})`; ctx.beginPath(); ctx.arc(x + Math.cos(ang)*d, y + Math.sin(ang)*d, 2.5*s, 0, 6.28); ctx.fill(); } } }
  // oko a letiace fotky
  const ex = W*0.055, ey = H*0.60;
  if (a.stage === 'prijem' || flying.length){ ctx.font = `${30*s}px system-ui`; ctx.globalAlpha = 0.6 + 0.4*Math.sin(now*0.008); ctx.fillText('👁', ex - 15*s, ey + 10*s); ctx.globalAlpha = 1; }
  for (let i = flying.length - 1; i >= 0; i--){ const f = flying[i], n = byId[f.id], t = (now - f.t0)/1400;
    if (t > 1 || !n){ flying.splice(i, 1); continue; }
    const [tx, ty] = P(n), e = t*t*(3 - 2*t), x = ex + (tx - ex)*e, y = ey + (ty - ey)*e - Math.sin(t*3.14)*60*s;
    const im = thumb(n), w = (110 - 90*e)*s, hgt = im.naturalWidth ? w*im.naturalHeight/im.naturalWidth : w*0.4;
    ctx.globalAlpha = 1 - 0.6*e; if (im.complete && im.naturalWidth) ctx.drawImage(im, x - w/2, y - hgt/2, w, hgt); ctx.globalAlpha = 1; }
  // učenie: vrstvy siete a krivka straty
  if (a.stage === 'ucenie'){
    const layers = [8, 12, 12, 10, 6], lx0 = W*0.035, lw = W*0.17, ly = H*0.27;
    const pos = layers.map((m, L) => Array.from({length: m}, (_, j) => [lx0 + lw*L/(layers.length - 1), ly - 46*s + 92*s*j/(m - 1)]));
    ctx.lineWidth = 0.6*s;
    for (let L = 0; L < layers.length - 1; L++) for (const p of pos[L]) for (const q of pos[L + 1]){
      const on = Math.sin(now*0.006 - L*1.1 + p[1]*0.02 + q[1]*0.013) > 0.85;
      ctx.strokeStyle = on ? 'rgba(213,139,255,0.55)' : 'rgba(150,100,220,0.07)'; ctx.beginPath(); ctx.moveTo(p[0], p[1]); ctx.lineTo(q[0], q[1]); ctx.stroke(); }
    pos.forEach((col, L) => col.forEach(([x, y], j) => { const on = Math.sin(now*0.006 - L*1.1 + j) > 0.3;
      ctx.fillStyle = on ? '#e2a8ff' : 'rgba(150,100,220,0.4)'; ctx.beginPath(); ctx.arc(x, y, 3*s, 0, 6.28); ctx.fill(); }));
    const cvs = D.curve || []; if (cvs.length > 1){ const x0 = W*0.035, x1 = W*0.205, y0 = H*0.39, y1 = H*0.46;
      const mx = Math.max(...cvs.map(c => c.loss)), mn = Math.min(...cvs.map(c => c.loss));
      ctx.strokeStyle = '#d58bff'; ctx.lineWidth = 2*s; ctx.beginPath();
      cvs.forEach((c, i) => { const x = x0 + (x1 - x0)*i/(cvs.length - 1), y = y1 - (y1 - y0)*(c.loss - mn)/((mx - mn) || 1); i ? ctx.lineTo(x, y) : ctx.moveTo(x, y); }); ctx.stroke();
      ctx.fillStyle = '#cfa6ff'; ctx.font = `${12*s}px system-ui`; ctx.fillText(`strata ${cvs[cvs.length - 1].loss.toFixed(3)} (klesá = učí sa)`, x0, y1 + 16*s); } }
  // čísla (plynule dobiehajú)
  if (window._vitals){ document.getElementById('vitals').innerHTML = window._vitals.map(([k, l, v]) => {
      shown[k] = shown[k] == null ? v : shown[k] + (v - shown[k])*0.08; return `<div class="v"><div class="n">${Math.round(shown[k]).toLocaleString('sk')}</div><div class="l">${l}</div></div>`; }).join(''); }
  // náhľad pod myšou
  const tip = document.getElementById('tip');
  if (hover && mouse){ const im = thumb(hover);
    tip.innerHTML = `<img src="${im.src}"><b>úlovok #${hover.id}</b> · ${hover.file}<br>${hover.side === 'left' ? 'ľavý' : 'pravý'} bok · ${hover.points} bodov šupín`
      + (hover.fish ? `<br><span style="color:hsl(${hue(hover.fish)},90%,65%)">● ryba #${hover.fish}</span>` : '<br>zatiaľ bez páru') + (hover.taken ? `<br>${hover.taken}` : '');
    tip.style.display = 'block'; tip.style.left = Math.min(mouse[2] + 16, wrap.clientWidth - 250) + 'px'; tip.style.top = Math.max(10, mouse[3] - 120) + 'px'; }
  else tip.style.display = 'none';
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);
</script>
"""
