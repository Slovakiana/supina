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


def brain_data(home: Home) -> dict:
    """Uzly (úlovky) a spoje (porovnania) pre živú animáciu mozgu."""
    catches = home.catches("ok")
    with home.db() as c:
        pairs = [dict(r) for r in c.execute(
            "SELECT a,b,geo,verdict,level FROM pairs WHERE level!='nic' OR verdict IS NOT NULL "
            "OR geo>=12 ORDER BY geo DESC LIMIT 600")]
        n_pairs = c.execute("SELECT COUNT(*) FROM pairs").fetchone()[0]
    act = home.get("activity") or {"stage": "idle", "text": "Odpočívam a čakám na nové fotky."}
    # Synapsie: pre každý úlovok 2 najpodobnejšie podľa neurónovej siete (skutočné).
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
    return {
        "nodes": [{"id": c["id"], "fish": c["fish"], "side": c["side"]} for c in catches],
        "edges": [{"a": p["a"], "b": p["b"], "geo": p["geo"] or 0, "v": p["verdict"],
                   "level": p["level"]} for p in pairs],
        "synapses": syn,
        "activity": act,
        "last_seen": home.get("last_seen"),
        "stats": {"catches": len(catches), "pairs": n_pairs,
                  "fish": len({c["fish"] for c in catches if c["fish"]}),
                  "models": len(models),
                  "active": (home.active_model() or {}).get("sha", "")[:8]},
        "curve": home.get("learn_curve", []),
    }


def brain_html(data: dict, height: int = 560) -> str:
    return BRAIN_HTML.replace("__DATA__", json.dumps(data, ensure_ascii=False)).replace("__H__", str(height))


BRAIN_HTML = r"""
<div id="wrap" style="position:relative;width:100%;height:__H__px;background:#05080f;border-radius:14px;overflow:hidden;font-family:system-ui,Segoe UI,sans-serif">
<canvas id="c" style="width:100%;height:100%;display:block"></canvas>
<div id="hud" style="position:absolute;left:16px;top:12px;color:#cfe7ff;font-size:14px;line-height:1.5;text-shadow:0 0 6px #000"></div>
<div id="leg" style="position:absolute;right:14px;bottom:10px;color:#8aa4c0;font-size:12px;text-align:right;line-height:1.6"></div>
</div>
<script>
const D = __DATA__;
const cv = document.getElementById('c'), ctx = cv.getContext('2d');
let W = 0, H = 0;
function resize(){ const r = cv.getBoundingClientRect(); W = cv.width = r.width*devicePixelRatio; H = cv.height = r.height*devicePixelRatio; }
resize(); addEventListener('resize', resize);
const S = () => devicePixelRatio;

// Tvar mozgu: dve hemisféry; uzly (úlovky) v pamäti, rozložené zlatým uhlom.
function brainPath(cx, cy, rx, ry){
  ctx.beginPath();
  for (let t = 0; t <= Math.PI*2 + 0.01; t += 0.02){
    const wob = 1 + 0.045*Math.sin(t*9) + 0.03*Math.sin(t*17+1);
    const x = cx + rx*Math.cos(t)*wob, y = cy + ry*Math.sin(t)*wob*(Math.sin(t) > 0 ? 0.82 : 1);
    t === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
  }
  ctx.closePath();
}
const nodes = D.nodes.map((n, i) => {
  const k = i + 1, a = k * 2.39996, r = Math.sqrt(k / (D.nodes.length + 1));
  return {...n, u: 0.5 + 0.36*r*Math.cos(a), v: 0.56 + 0.29*r*Math.sin(a), ph: Math.random()*6.28};
});
const byId = Object.fromEntries(nodes.map(n => [n.id, n]));
const edges = D.edges.filter(e => byId[e.a] && byId[e.b]);
const syns = (D.synapses || []).filter(e => byId[e.a] && byId[e.b]);
const hue = f => f ? (f*137.5) % 360 : null;
const pulses = [];
function spawn(){
  for (const e of edges){
    const strong = e.v === 'same' || e.geo >= 25;
    if (Math.random() < (strong ? 0.04 : e.geo >= 21 ? 0.015 : 0.004)) pulses.push({e, t: 0, sp: 0.004 + Math.random()*0.01});
  }
  for (const e of syns){
    if (Math.random() < 0.003) pulses.push({e: {a: e.a, b: e.b, geo: 0, syn: true}, t: 0, sp: 0.006 + Math.random()*0.01});
  }
}
const sparks = Array.from({length: 70}, () => ({x: Math.random(), y: Math.random(), s: Math.random()*0.0006+0.0002}));
const A = D.activity || {};
const stageName = {idle: 'Odpočíva', prijem: 'Vidí – spracúva fotku', rozmyslanie: 'Rozmýšľa – porovnáva úlovky', ucenie: 'Učí sa – mení váhy siete'};
document.getElementById('hud').innerHTML =
  `<div style="font-size:20px;font-weight:700;color:#fff">🧠 ${stageName[A.stage] || A.stage}</div>
   <div>${A.text || ''}${A.total ? ` &nbsp;<b>${A.done}/${A.total}</b>` : ''}</div>
   <div style="color:#8aa4c0;margin-top:4px">úlovkov v pamäti <b style="color:#fff">${D.stats.catches}</b> · porovnaní <b style="color:#fff">${D.stats.pairs}</b> · rýb potvrdených viackrát <b style="color:#fff">${D.stats.fish}</b> · sieť ${D.stats.active || '–'}</div>`;
document.getElementById('leg').innerHTML =
  `<span style="color:#5a96ff">─</span> podobné podľa neurónovej siete &nbsp; <span style="color:#5fe68a">━</span> tá istá ryba (potvrdené / 25+ bodov) &nbsp; <span style="color:#ffc94d">━</span> možno (21+) &nbsp; <span style="color:#ff6b6b">┅</span> iná ryba<br>bod = jeden úlovok · farba = jedna ryba · svetielka = porovnania, ktoré mozog urobil`;

let tick = 0;
function frame(){
  tick++;
  const s = S(), cx = W*0.5, cy = H*0.57, rx = W*0.42, ry = H*0.37;
  ctx.fillStyle = '#05080f'; ctx.fillRect(0, 0, W, H);
  // jemné hviezdičky
  for (const p of sparks){ p.y -= p.s; if (p.y < 0) p.y = 1; ctx.fillStyle = 'rgba(120,170,255,0.25)'; ctx.fillRect(p.x*W, p.y*H, 1.5*s, 1.5*s); }
  // obrys mozgu, dýcha podľa aktivity
  const busy = A.stage && A.stage !== 'idle';
  const glow = 0.25 + 0.15*Math.sin(tick*0.03) + (busy ? 0.25 : 0);
  ctx.save(); brainPath(cx, cy, rx, ry);
  const g = ctx.createRadialGradient(cx, cy, 10, cx, cy, rx);
  const col = A.stage === 'ucenie' ? '200,90,255' : A.stage === 'rozmyslanie' ? '60,200,255' : A.stage === 'prijem' ? '255,170,60' : '70,110,200';
  g.addColorStop(0, `rgba(${col},${0.10 + glow*0.15})`); g.addColorStop(1, 'rgba(5,8,15,0)');
  ctx.fillStyle = g; ctx.fill();
  ctx.strokeStyle = `rgba(${col},${0.35 + glow*0.4})`; ctx.lineWidth = 2*s; ctx.shadowColor = `rgb(${col})`; ctx.shadowBlur = 18*s; ctx.stroke();
  ctx.restore();
  ctx.strokeStyle = 'rgba(120,150,210,0.18)'; ctx.lineWidth = 1.5*s;
  ctx.beginPath(); ctx.moveTo(cx, cy-ry*0.95); ctx.bezierCurveTo(cx-18*s, cy-ry*0.3, cx+18*s, cy+ry*0.2, cx, cy+ry*0.75); ctx.stroke();
  const P = n => [n.u*W, n.v*H];
  // synapsie: najpodobnejšie úlovky podľa neurónovej siete
  for (const e of syns){
    const [x1, y1] = P(byId[e.a]), [x2, y2] = P(byId[e.b]);
    ctx.strokeStyle = `rgba(90,150,255,${0.08 + 0.06*Math.sin(tick*0.02 + e.a)})`; ctx.lineWidth = 1*s;
    ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke();
  }
  // spoje
  for (const e of edges){
    const [x1, y1] = P(byId[e.a]), [x2, y2] = P(byId[e.b]);
    let c = 'rgba(110,140,190,0.10)', w = 1;
    if (e.v === 'different'){ c = 'rgba(255,107,107,0.45)'; ctx.setLineDash([4*s, 4*s]); }
    else if (e.v === 'same' || e.geo >= 25){ c = `rgba(95,230,138,${0.55 + 0.3*Math.sin(tick*0.05)})`; w = 2.5; }
    else if (e.geo >= 21){ c = 'rgba(255,201,77,0.45)'; w = 1.5; }
    ctx.strokeStyle = c; ctx.lineWidth = w*s;
    const mx = (x1+x2)/2 + (y2-y1)*0.15, my = (y1+y2)/2 - (x2-x1)*0.15;
    ctx.beginPath(); ctx.moveTo(x1, y1); ctx.quadraticCurveTo(mx, my, x2, y2); ctx.stroke(); ctx.setLineDash([]);
  }
  // svetielka (myšlienky) po spojoch
  spawn();
  for (let i = pulses.length-1; i >= 0; i--){
    const p = pulses[i]; p.t += p.sp; if (p.t >= 1){ pulses.splice(i, 1); continue; }
    const [x1, y1] = P(byId[p.e.a]), [x2, y2] = P(byId[p.e.b]);
    const bend = p.e.syn ? 0 : 0.15, mx = (x1+x2)/2 + (y2-y1)*bend, my = (y1+y2)/2 - (x2-x1)*bend, t = p.t;
    const x = (1-t)*(1-t)*x1 + 2*(1-t)*t*mx + t*t*x2, y = (1-t)*(1-t)*y1 + 2*(1-t)*t*my + t*t*y2;
    ctx.fillStyle = p.e.syn ? '#9cc3ff' : p.e.geo >= 25 || p.e.v === 'same' ? '#b6ffcb' : '#ffe39a';
    ctx.shadowColor = ctx.fillStyle; ctx.shadowBlur = 10*s; ctx.beginPath(); ctx.arc(x, y, 2.4*s, 0, 6.28); ctx.fill(); ctx.shadowBlur = 0;
  }
  // práve porovnávaný pár
  if (A.stage === 'rozmyslanie' && byId[A.a] && byId[A.b]){
    const [x1, y1] = P(byId[A.a]), [x2, y2] = P(byId[A.b]);
    ctx.strokeStyle = `rgba(60,200,255,${0.6 + 0.4*Math.sin(tick*0.3)})`; ctx.lineWidth = 3*s;
    ctx.shadowColor = '#3cc8ff'; ctx.shadowBlur = 20*s; ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); ctx.shadowBlur = 0;
  }
  // uzly
  for (const n of nodes){
    const [x, y] = P(n), h = hue(n.fish);
    const r = (n.fish ? 6 : 4.2) * s * (1 + 0.12*Math.sin(tick*0.04 + n.ph));
    ctx.fillStyle = h === null ? 'rgba(170,195,235,0.85)' : `hsl(${h},85%,62%)`;
    ctx.shadowColor = ctx.fillStyle; ctx.shadowBlur = (n.fish ? 16 : 8)*s;
    ctx.beginPath(); ctx.arc(x, y, r, 0, 6.28); ctx.fill(); ctx.shadowBlur = 0;
    if (n.id === D.last_seen){
      ctx.strokeStyle = `rgba(255,170,60,${0.5 + 0.5*Math.sin(tick*0.15)})`; ctx.lineWidth = 2*s;
      ctx.beginPath(); ctx.arc(x, y, r + 7*s + 3*s*Math.sin(tick*0.15), 0, 6.28); ctx.stroke();
    }
  }
  // oko: nová fotka letí do pamäte
  if (A.stage === 'prijem'){
    const ex = W*0.06, ey = H*0.55, t = (tick % 90)/90;
    ctx.fillStyle = '#ffaa3c'; ctx.shadowColor = '#ffaa3c'; ctx.shadowBlur = 20*s;
    ctx.beginPath(); ctx.arc(ex + (cx-ex)*t, ey + (cy-ey)*t, 5*s, 0, 6.28); ctx.fill(); ctx.shadowBlur = 0;
    ctx.font = `${13*s}px system-ui`; ctx.fillStyle = '#ffcf8a'; ctx.fillText('👁 nová fotka', ex - 20*s, ey + 24*s);
  }
  // učenie: vrstvy siete pod mozgom s tečúcim signálom
  if (A.stage === 'ucenie'){
    const layers = [6, 9, 9, 7, 4], lx0 = W*0.70, lw = W*0.24, ly = H*0.16;
    for (let L = 0; L < layers.length; L++){
      for (let j = 0; j < layers[L]; j++){
        const x = lx0 + lw*L/(layers.length-1), y = ly - 40*s + 80*s*j/(layers[L]-1);
        const on = Math.sin(tick*0.12 - L*0.9 + j) > 0.4;
        ctx.fillStyle = on ? '#d58bff' : 'rgba(150,100,220,0.35)';
        ctx.beginPath(); ctx.arc(x, y, 3*s, 0, 6.28); ctx.fill();
      }
    }
  }
  requestAnimationFrame(frame);
}
frame();
</script>
"""
