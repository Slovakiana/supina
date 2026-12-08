"""Prezentačný režim: celá obrazovka pre televízor alebo projektor.

Vľavo živý mozog, vpravo sa striedajú karty (posledný úlovok, spoznané
ryby so zhodnými šupinami, sila dôkazov, generácie siete). Všetko sú
skutočné dáta mozgu. Obrázky sú len výrezy rýb, nikdy celé fotky s ľuďmi.

Spustenie bez panelu: python -m supina_home prezentacia
V paneli: /app/static/zive.html
"""

from __future__ import annotations

import json
import threading
import time
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import cv2

from . import viz
from .store import Home

STATIC = Path(__file__).with_name("static")
GEO_STRONG = 25
GEO_MAYBE = 21


def _save_rgb(img, path: Path, quality: int = 85) -> bool:
    if img is None:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp.jpg")
    cv2.imwrite(str(tmp), cv2.cvtColor(img, cv2.COLOR_RGB2BGR), [cv2.IMWRITE_JPEG_QUALITY, quality])
    tmp.replace(path)
    return True


def _match_file(home: Home, folder: Path, a: int, b: int, deep: bool = False) -> str | None:
    rel = f"match/{a}-{b}{'-telo' if deep else ''}.jpg"
    if not (folder / rel).exists():
        try:
            img, _ = viz.deep_match_image(home, a, b, 900) if deep else viz.match_image(home, a, b, 900)
        except Exception:  # noqa: BLE001 – obrázok je len ozdoba prezentácie
            img = None
        if not _save_rgb(img, folder / rel):
            return None
    return rel


def _vision_file(home: Home, folder: Path, cid: int) -> str | None:
    rel = f"vision/{cid}.jpg"
    if not (folder / rel).exists() and not _save_rgb(viz.vision_image(home, cid, 900), folder / rel):
        return None
    return rel


def show_data(home: Home, folder: Path) -> dict:
    catches = {c["id"]: c for c in home.catches("ok")}
    with home.db() as c:
        pairs = [dict(r) for r in c.execute("SELECT a,b,geo,deep,sim,verdict,level FROM pairs")]
    for p in pairs:  # najsilnejší dôkaz z oboch očí
        p["best"] = max(p["geo"] or 0, p["deep"] or 0)
    name = lambda cid: catches[cid]["source"].replace("\\", "/").rsplit("/", 1)[-1]  # noqa: E731

    # Spoznané ryby: skupiny z potvrdení, dôkazom je najsilnejší pár v skupine.
    groups: dict[int, list[int]] = {}
    for cid, c in catches.items():
        if c["fish"]:
            groups.setdefault(c["fish"], []).append(cid)
    fish = []
    for f, ids in sorted(groups.items()):
        inside = [p for p in pairs if p["a"] in ids and p["b"] in ids]
        if not inside:
            continue
        best = max(inside, key=lambda p: p["best"])
        fish.append({"fish": f, "catches": sorted(ids), "geo": best["best"],
                     "img": _match_file(home, folder, best["a"], best["b"],
                                        (best["deep"] or 0) > (best["geo"] or 0)),
                     "files": [name(i) for i in sorted(ids)]})

    # Otvorené silné návrhy (čakajú na človeka).
    open_ = sorted((p for p in pairs if p["verdict"] is None and p["level"] in ("silna", "mozna")
                    and p["a"] in catches and p["b"] in catches
                    and not (catches[p["a"]]["fish"] and catches[p["a"]]["fish"] == catches[p["b"]]["fish"])),
                   key=lambda p: -p["best"])[:6]
    proposals = [{"a": p["a"], "b": p["b"], "geo": p["best"],
                  "img": _match_file(home, folder, p["a"], p["b"], (p["deep"] or 0) > (p["geo"] or 0))}
                 for p in open_]

    # Posledný úlovok a jeho najbližší v pamäti.
    latest = None
    lid = home.get("last_seen")
    if lid not in catches and catches:
        lid = max(catches)
    if lid in catches:
        c = catches[lid]
        near = sorted((p for p in pairs if lid in (p["a"], p["b"])), key=lambda p: -p["best"])[:4]
        latest = {"id": lid, "file": name(lid), "points": c["points"], "side": c["side"],
                  "taken": c["taken"], "added": c["added"], "fish": c["fish"],
                  "vision": _vision_file(home, folder, lid),
                  "near": [{"id": p["b"] if p["a"] == lid else p["a"], "geo": p["best"],
                            "sim": None if p["sim"] is None else round(p["sim"], 3),
                            "verdict": p["verdict"]} for p in near]}

    # Sila dôkazov: počty párov po 2 bodoch, osobitne podľa rozhodnutia človeka.
    hist = {"nepotvrdené": [0] * 31, "tá istá": [0] * 31, "iná": [0] * 31}
    for p in pairs:
        k = {"same": "tá istá", "different": "iná"}.get(p["verdict"], "nepotvrdené")
        hist[k][min(30, (p["geo"] or 0) // 2)] += 1
    others = [p["geo"] or 0 for p in pairs if p["verdict"] != "same"
              and not (p["a"] in catches and p["b"] in catches and catches[p["a"]]["fish"]
                       and catches[p["a"]]["fish"] == catches[p["b"]]["fish"])
              and (p["geo"] or 0) < GEO_MAYBE]
    return {"updated": time.time(), "fish": fish, "proposals": proposals, "latest": latest,
            "hist": hist, "pairs": len(pairs), "others_max": max(others, default=0),
            "same_geo": [f["geo"] for f in fish]}


def build(home: Home, folder: Path = STATIC) -> None:
    """Zapíše všetko, čo prezentácia a panel potrebujú (brain.json, show.json, zive.html)."""
    folder = Path(folder)
    viz.write_static(home, folder)
    data = show_data(home, folder)
    tmp = folder / "show.json.tmp"
    tmp.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    tmp.replace(folder / "show.json")
    page = live_page()
    target = folder / "zive.html"
    if not target.exists() or target.read_text(encoding="utf-8") != page:
        target.write_text(page, encoding="utf-8")


class _Quiet(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def serve(home: Home, port: int = 8502, address: str = "127.0.0.1", every: float = 2.0) -> None:
    """Samostatný server prezentácie: obnovuje dáta a podáva statický priečinok."""
    STATIC.mkdir(parents=True, exist_ok=True)
    build(home, STATIC)

    def loop():
        while True:
            try:
                build(home, STATIC)
            except Exception as e:  # noqa: BLE001  mozog môže práve zapisovať
                print(f"Prezentácia: {e}")
            time.sleep(every)

    threading.Thread(target=loop, daemon=True).start()
    httpd = ThreadingHTTPServer((address, port), partial(_Quiet, directory=str(STATIC)))
    print(f"Prezentácia beží: http://{address}:{port}/zive.html  (celá obrazovka: F11, koniec: Ctrl+C)")
    httpd.serve_forever()


def live_page() -> str:
    return LIVE_HTML.replace("__BRAIN__", viz.brain_html(600, "new URL('./', location.href).href"))


LIVE_HTML = r"""<!DOCTYPE html>
<html lang="sk"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Mozog Šupiny – naživo</title>
<style>
  html,body{margin:0;height:100%;background:#04070e;color:#dce8ff;font-family:'Segoe UI',system-ui,sans-serif;overflow:hidden}
  header{height:64px;display:flex;align-items:center;gap:18px;padding:0 26px;border-bottom:1px solid #12203d;background:linear-gradient(180deg,#081122,#04070e)}
  header .logo{font-size:24px;font-weight:800;letter-spacing:.4px}
  header .live{display:flex;align-items:center;gap:8px;font-weight:800;color:#ff5d6c;font-size:14px;letter-spacing:2px}
  header .live i{width:11px;height:11px;border-radius:50%;background:#ff3b4f;box-shadow:0 0 12px #ff3b4f;animation:blink 1.4s infinite}
  @keyframes blink{50%{opacity:.25}}
  header .sp{flex:1}
  header .clock{font-size:26px;font-weight:700;font-variant-numeric:tabular-nums;color:#fff}
  header .date{font-size:13px;color:#7f97bd;text-align:right}
  main{display:grid;grid-template-columns:minmax(0,1.75fr) minmax(380px,1fr);gap:18px;padding:16px 18px;height:calc(100vh - 64px - 32px);box-sizing:border-box}
  #brain #wrap{height:calc(100vh - 64px - 32px - 32px)!important}
  #brain #fs,#brain #gens{display:none}
  .card{position:relative;background:linear-gradient(180deg,#0b1428,#070c18);border:1px solid #17284d;border-radius:18px;padding:22px 24px;overflow:hidden;display:flex;flex-direction:column}
  .card h2{margin:0 0 4px;font-size:26px}
  .card .sub{color:#8fa7cc;font-size:15px;margin-bottom:14px;min-height:20px}
  .scene{position:absolute;inset:22px 24px 46px;display:flex;flex-direction:column;opacity:0;transform:translateY(14px);transition:opacity .8s,transform .8s}
  .scene.on{opacity:1;transform:none}
  .scene img.big{width:100%;border-radius:12px;background:#000;object-fit:contain;max-height:46vh;box-shadow:0 10px 40px #000a}
  .facts{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin:14px 0}
  .fact{background:#0d1a33;border:1px solid #1b2f57;border-radius:12px;padding:10px 12px}
  .fact b{display:block;font-size:22px;color:#fff}
  .fact span{font-size:11px;color:#7f97bd;text-transform:uppercase;letter-spacing:.8px}
  .near{display:flex;flex-direction:column;gap:8px}
  .nrow{display:grid;grid-template-columns:120px 1fr 64px;align-items:center;gap:10px;font-size:14px}
  .nrow img{width:120px;height:44px;object-fit:cover;border-radius:6px;background:#000}
  .bar{height:12px;background:#122142;border-radius:7px;overflow:hidden;position:relative}
  .bar div{height:100%;border-radius:7px;transition:width 1.2s}
  .bar .t1,.bar .t2{position:absolute;top:-3px;bottom:-3px;width:2px;background:#ffc94d}
  .big-num{font-size:64px;font-weight:900;line-height:1;color:#5fe68a;text-shadow:0 0 24px #5fe68a66}
  .badge{display:inline-block;padding:3px 12px;border-radius:20px;font-size:13px;font-weight:700;margin-right:6px}
  .ok{background:#123b25;color:#5fe68a;border:1px solid #2c7a4c}
  .wait{background:#3b3212;color:#ffc94d;border:1px solid #7a6a2c}
  .dots{position:absolute;left:24px;right:24px;bottom:18px;display:flex;gap:6px}
  .dots span{flex:1;height:4px;border-radius:3px;background:#17284d;overflow:hidden}
  .dots span i{display:block;height:100%;width:0;background:#5fe68a}
  .dots span.done i{width:100%}
  .note{font-size:13px;color:#7f97bd;margin-top:10px;line-height:1.5}
  footer{height:32px;display:flex;align-items:center;justify-content:center;font-size:12px;color:#4f6690;letter-spacing:.5px}
  .gen{display:flex;flex-direction:column;gap:8px;margin-top:6px}
  .grow{display:flex;justify-content:space-between;align-items:center;background:#0d1a33;border:1px solid #1b2f57;border-radius:10px;padding:8px 12px;font-size:14px}
  svg text{font-family:inherit}
</style></head>
<body>
<header>
  <div class="logo">🐟 Mozog Šupiny</div>
  <div class="live"><i></i>NAŽIVO</div>
  <div class="sp"></div>
  <div><div class="clock" id="clock">--:--</div><div class="date" id="date"></div></div>
</header>
<main>
  <div id="brain">__BRAIN__</div>
  <div class="card" id="card"><div class="dots" id="dots"></div></div>
</main>
<footer>Všetko na obrazovke sú skutočné dáta mozgu · rozpoznávanie kaprov podľa šupín · o identite vždy rozhoduje človek</footer>
<script>
(() => {
const DWELL = 11000;
const card = document.getElementById('card'), dotsEl = document.getElementById('dots');
const dayFmt = new Intl.DateTimeFormat('sk', {weekday:'long', day:'numeric', month:'long'});
function tick(){ const d = new Date(); document.getElementById('clock').textContent = d.toLocaleTimeString('sk', {hour:'2-digit', minute:'2-digit', second:'2-digit'});
  document.getElementById('date').textContent = dayFmt.format(d); }
tick(); setInterval(tick, 1000);

let S = null, scenes = [], idx = 0, shownAt = 0, lastLatest = null, lastFish = 0, el = null, B = null;
const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const v = p => p ? p + '?v=' + Math.floor((S && S.updated || 0) / 60) : '';
const side = s => s === 'left' ? 'ľavý' : s === 'right' ? 'pravý' : '?';
function bar(geo){ const w = Math.min(100, geo / 60 * 100), col = geo >= 25 ? '#5fe68a' : geo >= 21 ? '#ffc94d' : '#4b6fae';
  return `<div class="bar"><div style="width:${w}%;background:${col}"></div><span class="t1" style="left:${21/60*100}%"></span><span class="t2" style="left:${25/60*100}%"></span></div>`; }

function sceneLatest(){ const L = S.latest; if (!L) return null;
  const rows = L.near.map(n => `<div class="nrow"><img src="thumbs/${n.id}.jpg"><div>${bar(n.geo)}</div><div style="text-align:right"><b>${n.geo}</b> bodov</div></div>`).join('');
  return {key:'latest', html:`<h2>👁 Posledný úlovok #${L.id}</h2><div class="sub">${esc(L.file)} · ${side(L.side)} bok${L.taken ? ' · ' + esc(L.taken.replace('T',' ').slice(0,16)) : ''}</div>
    ${L.vision ? `<img class="big" src="${v(L.vision)}">` : ''}
    <div class="facts"><div class="fact"><b>${L.points}</b><span>bodov šupín</span></div><div class="fact"><b>8 × 256</b><span>neurónový odtlačok</span></div>
    <div class="fact"><b>${L.fish ? 'ryba č. ' + L.fish : 'nová'}</b><span>${L.fish ? 'spoznaná' : 'zatiaľ bez páru'}</span></div></div>
    <div class="sub" style="margin:0 0 6px">Najbližšie úlovky v pamäti (zhodné šupiny po geometrickom overení)</div><div class="near">${rows || '<div class="note">Zatiaľ nie je s čím porovnať.</div>'}</div>`}; }

function sceneFish(f){ return {key:'fish' + f.fish, html:`<h2>✅ Spoznaná ryba č. ${f.fish}</h2>
  <div class="sub"><span class="badge ok">potvrdil človek</span>úlovky ${f.catches.map(c => '#' + c).join(', ')}</div>
  ${f.img ? `<img class="big" src="${v(f.img)}">` : ''}
  <div style="display:flex;align-items:baseline;gap:14px;margin-top:16px"><div class="big-num">${f.geo}</div><div style="font-size:18px">šupín sedí na seba<br><span class="note">Zelené čiary = tie isté šupiny na oboch fotkách</span></div></div>`}; }

function sceneProposal(p){ return {key:'prop' + p.a + '-' + p.b, html:`<h2>🔎 Mozog si myslí, že je to tá istá ryba</h2>
  <div class="sub"><span class="badge wait">čaká na potvrdenie</span>úlovky #${p.a} a #${p.b}</div>
  ${p.img ? `<img class="big" src="${v(p.img)}">` : ''}
  <div style="display:flex;align-items:baseline;gap:14px;margin-top:16px"><div class="big-num" style="color:#ffc94d;text-shadow:0 0 24px #ffc94d66">${p.geo}</div><div style="font-size:18px">zhodných šupín<br><span class="note">Rozhodne človek – mozog len navrhuje.</span></div></div>`}; }

function sceneEvidence(){ const H = S.hist, W = 560, Hh = 250, n = 31, bw = W / n;
  const tot = H['nepotvrdené'].map((x, i) => x + H['tá istá'][i] + H['iná'][i]), mx = Math.max(1, ...tot), y = c => Hh - 26 - (Hh - 46) * Math.log1p(c) / Math.log1p(mx);
  let bars = '';
  for (let i = 0; i < n; i++){ let base = Hh - 26;
    for (const [k, col] of [['nepotvrdené','#4b6fae'],['iná','#ff6b6b'],['tá istá','#5fe68a']]){ const c = H[k][i]; if (!c) continue;
      const top = y(tot[i]) + (Hh - 26 - y(tot[i])) * 0; const h = (Hh - 26 - y(tot[i])) * c / tot[i];
      bars += `<rect x="${i*bw+1}" y="${base-h}" width="${bw-2}" height="${h}" fill="${col}" rx="2"/>`; base -= h; } }
  const lx = g => g / 2 * bw;
  const axis = [0,10,20,30,40,50,60].map(g => `<text x="${lx(g)}" y="${Hh-8}" fill="#7f97bd" font-size="12" text-anchor="${g === 0 ? 'start' : g === 60 ? 'end' : 'middle'}">${g === 60 ? '60+' : g}</text>`).join('');
  return {key:'evidence', html:`<h2>⚖️ Sila dôkazov</h2><div class="sub">${S.pairs.toLocaleString('sk')} porovnaných dvojíc úlovkov</div>
    <svg viewBox="0 0 ${W} ${Hh}" style="width:100%;margin-top:6px">${bars}
    <line x1="${lx(21)}" x2="${lx(21)}" y1="14" y2="${Hh-26}" stroke="#ffc94d" stroke-dasharray="4 4"/><line x1="${lx(25)}" x2="${lx(25)}" y1="14" y2="${Hh-26}" stroke="#ffc94d" stroke-dasharray="4 4"/>
    <text x="${lx(25)+5}" y="22" fill="#ffc94d" font-size="12">prah zhody 25</text>${axis}</svg>
    <div class="facts"><div class="fact"><b>${S.others_max}</b><span>najviac pri cudzích</span></div><div class="fact"><b>${S.same_geo.length ? Math.min(...S.same_geo) + '–' + Math.max(...S.same_geo) : '–'}</b><span>pri potvrdených</span></div><div class="fact"><b>${S.fish.length}</b><span>spoznaných rýb</span></div></div>
    <div class="note">Cudzie ryby sa zhodujú len v pár bodoch (modrá vľavo). Tá istá ryba vyskočí ďaleko za prah (zelená). <b>Mierka je logaritmická.</b></div>`}; }

function sceneNet(){ if (!B) return null; const g = (B.generations || []).slice(-5), c = B.curve || [], st = B.stats;
  let path = '', raw = ''; if (c.length > 1){ const L = c.map(p => p.loss), mx = Math.max(...L), mn = Math.min(...L), k = Math.max(1, Math.round(c.length / 12));
    const sm = L.map((_, i) => { const w = L.slice(Math.max(0, i - k), i + k + 1); return w.reduce((a, b) => a + b, 0) / w.length; });
    const pt = (y, i) => `${i ? 'L' : 'M'}${(i/(c.length-1)*540).toFixed(1)},${(10 + 110*(1-(y-mn)/((mx-mn)||1))).toFixed(1)}`;
    raw = L.map(pt).join(''); path = sm.map(pt).join(''); }
  return {key:'net', html:`<h2>🧬 Vlastná neurónová sieť</h2><div class="sub">${Math.round(st.params/1000)} tis. parametrov · ${esc(st.gpu)} · natrénovaná od nuly</div>
    ${path ? `<svg viewBox="0 0 540 130" style="width:100%"><path d="${raw}" fill="none" stroke="#c77dff" stroke-opacity=".25" stroke-width="1.5"/><path d="${path}" fill="none" stroke="#c77dff" stroke-width="4" stroke-linecap="round"/></svg><div class="note" style="margin:0 0 10px">Krivka posledného učenia (hrubá čiara = priemer) – klesá = sieť lepšie rozlišuje ryby</div>` : ''}
    <div class="gen">${g.map(x => `<div class="grow"><span>${x.kind === 'zaklad' ? '🧱 základ' : '📚 učenie'} <code>${x.sha}</code></span><span>${x.test != null ? x.test + '/' + x.queries + ' na testovacích kaproch' : ''}</span>
      <span class="badge ${x.status === 'active' ? 'ok' : 'wait'}">${x.status === 'active' ? 'aktívny' : x.status === 'candidate' ? 'kandidát' : x.status}</span></div>`).join('')}</div>
    <div class="note">Nový model je vždy len kandidát. Nasadí ho až človek, keď je preukázateľne lepší.</div>`}; }

function buildScenes(){ const out = [];
  const L = sceneLatest(); if (L) out.push(L);
  for (const f of S.fish) out.push(sceneFish(f));
  for (const p of S.proposals) out.push(sceneProposal(p));
  out.push(sceneEvidence());
  const N = sceneNet(); if (N) out.push(N);
  return out; }

function show(i){ idx = (i + scenes.length) % scenes.length; shownAt = performance.now();
  const s = scenes[idx]; const next = document.createElement('div'); next.className = 'scene'; next.innerHTML = s.html; next.dataset.key = s.key;
  card.insertBefore(next, dotsEl); requestAnimationFrame(() => requestAnimationFrame(() => next.classList.add('on')));
  if (el){ const old = el; old.classList.remove('on'); setTimeout(() => old.remove(), 900); } el = next;
  dotsEl.innerHTML = scenes.map((_, k) => `<span class="${k < idx ? 'done' : ''}"><i></i></span>`).join(''); }

function refreshCurrent(){ // obnoví obsah aktuálnej karty bez prechodu (napr. nové čísla)
  const s = scenes.find(x => el && x.key === el.dataset.key); if (s && el.innerHTML !== s.html) el.innerHTML = s.html; }

async function poll(){
  try {
    const [r1, r2] = await Promise.all([fetch('show.json?t=' + Date.now(), {cache:'no-store'}), fetch('brain.json?t=' + Date.now(), {cache:'no-store'})]);
    if (r1.ok && r2.ok){ S = await r1.json(); B = await r2.json(); const was = scenes.map(s => s.key).join(); scenes = buildScenes();
      if (!el) show(0);
      else {
        const newLatest = S.latest && lastLatest !== null && S.latest.id !== lastLatest, newFish = S.fish.length > lastFish && lastFish !== null && el;
        if (newLatest) show(0);
        else if (newFish && lastFish) show(scenes.findIndex(s => s.key === 'fish' + S.fish[S.fish.length-1].fish));
        else refreshCurrent();
      }
      lastLatest = S.latest ? S.latest.id : null; lastFish = S.fish.length; }
  } catch(e) {}
  setTimeout(poll, 3000); }
poll();

function frame(){ if (el && scenes.length){ const t = (performance.now() - shownAt) / DWELL; const d = dotsEl.children[idx];
    if (d) d.firstElementChild.style.width = Math.min(100, t * 100) + '%'; if (t >= 1) show(idx + 1); }
  requestAnimationFrame(frame); }
requestAnimationFrame(frame);
document.addEventListener('keydown', e => { if (e.key === 'ArrowRight') show(idx + 1); if (e.key === 'ArrowLeft') show(idx - 1);
  if (e.key === 'f') document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen(); });
})();
</script>
</body></html>
"""
