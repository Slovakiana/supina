"""Mozog Šupiny doma – príkazy.

  python -m supina_home zaklad            naučí základ na verejných kaproch
  python -m supina_home nahraj-model F    nahrá hotové váhy (záloha základu)
  python -m supina_home prijmi            spracuje nové fotky z inboxu
  python -m supina_home rozmyslaj         porovná všetky úlovky, navrhne páry
  python -m supina_home navrhy            vypíše návrhy „možno tá istá ryba“
  python -m supina_home potvrd A B same   rozhodnutie (same | different | unsure)
  python -m supina_home uc-sa             natrénuje kandidáta z úlovkov
  python -m supina_home schval SHA        nasadí kandidáta (len človek)
  python -m supina_home zamietni SHA
  python -m supina_home stav
  python -m supina_home prehlad-navrhov   odkiaľ sú návrhy a čo si o nich rozhodol (len čísla)
  python -m supina_home modely            všetky modely, ich skúšky a ktorý je nasadený
  python -m supina_home beh               beží stále: prijíma, rozmýšľa, v noci sa učí
  python -m supina_home panel             ovládací panel v prehliadači (len tento PC)

Dátový priečinok: --home alebo premenná SUPINA_HOME (predvolene ~/SupinaMozog).
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

os.environ.setdefault("BRAIN_DEVICE", "cuda")  # OWLv2 a SAM 2 na grafickej karte, ak je


def _home(args):
    from .store import Home
    return Home(args.home)


def _active(home):
    from . import neural
    act = home.active_model()
    if not act:
        return None, None
    return neural.load(home.models / act["file"]), act["sha"]


def cmd_zaklad(args):
    from . import base
    home = _home(args)
    if args.zip:
        base.prepare(home, Path(args.zip))
    base.train(home, epochs=args.epochs)


def cmd_nahraj(args):
    """Nahrá hotové váhy (napr. zálohu základu) ako model; aktívny, ak žiadny nie je."""
    import shutil
    from . import neural
    from .base import register
    home = _home(args)
    src = Path(args.subor)
    neural.load(src, "cpu")  # overí, že je to naša sieť
    dst = home.models / src.name
    if src.resolve() != dst.resolve():
        shutil.copy2(src, dst)
    sha = neural.file_sha(dst)
    register(home, dst, sha, "zaklad", None, {"imported_from": src.name},
             activate=home.active_model() is None)
    print(f"Model {sha[:12]} nahraný.")


def cmd_prijmi(args):
    from .ingest import ingest_inbox
    home = _home(args)
    model, sha = _active(home)
    res = ingest_inbox(home, model, sha)
    ok = sum(r["status"] == "ok" for r in res)
    for r in res:
        if r["status"] == "rejected":
            print(f"  ✗ {Path(r['file']).name}: {r['reason']}")
    print(f"Prijatých {ok}, odmietnutých {sum(r['status'] == 'rejected' for r in res)}, "
          f"duplicitných {sum(r['status'] == 'duplicate' for r in res)}.")
    return ok


def cmd_rozmyslaj(args):
    from .think import think
    r = think(_home(args), progress=lambda k, n: print(f"  {k}/{n} párov"))
    print(f"Úlovkov {r['catches']}, porovnaných párov {r['pairs']} "
          f"(nových {r['new_geometry']}), {r['seconds']} s.")
    print(f"Návrhy: silné {r['strong_open']}, možné {r['maybe_open']}. "
          f"Potvrdené ryby (skupiny): {r['fish_groups']}.")


def cmd_navrhy(args):
    from .think import proposals
    home = _home(args)
    rows = proposals(home, args.limit)
    if not rows:
        print("Žiadne otvorené návrhy.")
    for r in rows:
        a, b = home.catch(r["a"]), home.catch(r["b"])
        sim = "–" if r["sim"] is None else f"{r['sim']:.3f}"
        dp = "  –" if r.get("deep") is None else f"{r['deep']:>3}"
        print(f"  {r['a']:>5} ↔ {r['b']:<5} {r['level']:6} body {r['geo']:>3}  druhé oči {dp}  sieť {sim}   "
              f"{Path(a['source']).name} | {Path(b['source']).name}")


def cmd_potvrd(args):
    from .think import decide
    decide(_home(args), args.a, args.b, args.verdict)
    print("Uložené.")


def cmd_ucsa(args):
    from .learn import learn
    learn(_home(args), steps=args.steps)


def cmd_schval(args):
    from .learn import activate
    home = _home(args)
    sha = _resolve(home, args.sha)
    activate(home, sha)


def cmd_zamietni(args):
    from .learn import reject
    home = _home(args)
    reject(home, _resolve(home, args.sha))
    print("Zamietnuté.")


def _resolve(home, prefix: str) -> str:
    hits = [m["sha"] for m in home.model_list() if m["sha"].startswith(prefix)]
    if len(hits) != 1:
        sys.exit(f"Model '{prefix}' nenájdený alebo nejednoznačný.")
    return hits[0]


def cmd_stav(args):
    from .think import proposal_stats
    home = _home(args)
    act = home.active_model()
    with home.db() as c:
        ok = c.execute("SELECT COUNT(*) FROM catches WHERE status='ok'").fetchone()[0]
        bad = c.execute("SELECT COUNT(*) FROM catches WHERE status='rejected'").fetchone()[0]
        fish = c.execute("SELECT COUNT(DISTINCT fish) FROM catches WHERE fish IS NOT NULL").fetchone()[0]
    import torch
    print(f"Priečinok: {home.root}")
    print(f"Grafická karta: {torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'nie (CPU)'}")
    print(f"Aktívny model: {act['sha'][:12] + ' (' + act['kind'] + ')' if act else 'žiadny – spusti zaklad'}")
    print(f"Úlovky: {ok} prijatých, {bad} odmietnutých; ryby s viacerými úlovkami: {fish}")
    s = proposal_stats(home)
    print(f"Návrhy: silné {s['strong_open']}, možné {s['maybe_open']}; "
          f"potvrdené páry {s['confirmed_same']}, zamietnuté {s['confirmed_different']}")
    for m in home.model_list():
        if m["status"] == "candidate":
            r = m["report"]
            print(f"Kandidát {m['sha'][:12]}: {'odporúčam nasadiť' if r.get('recommend') else 'neodporúčam'}"
                  f" ({r.get('why', '')})")


def cmd_modely(args):
    """Prehľad všetkých modelov: čo sa naučili, ako dopadli skúšky, ktorý je nasadený."""
    home = _home(args)
    names = {"active": "NASADENÝ", "candidate": "kandidát", "retired": "bol nasadený",
             "rejected": "zamietnutý"}
    best = None
    for m in sorted(home.model_list(), key=lambda m: m["created"]):
        r = m["report"]
        print(f"{m['created'][:16]}  {m['sha'][:12]}  {m['kind']:7} {names.get(m['status'], m['status'])}")
        if m["kind"] == "zaklad":
            continue
        zn, zo = r.get("zenodo_new"), r.get("zenodo_old")
        if zn and zo:
            print(f"    verejné kapre: {zn['top1']}/{zn['queries']} správne (predtým {zo['top1']}/{zo['queries']})")
        fn, fo = r.get("field_new", {}), r.get("field_old", {})
        if "holdout" in fn and "holdout" in fo:
            print(f"    potvrdené ryby: {fn['holdout']['top1']}/{fn['holdout']['queries']} "
                  f"(predtým {fo['holdout']['top1']}), priemerné poradie {fn['holdout']['mean_rank']} "
                  f"(predtým {fo['holdout']['mean_rank']})")
        else:
            print("    potvrdené ryby: málo potvrdených rýb na skúšku")
        if "robust" in fn and "robust" in fo:
            print(f"    odolnosť: {fn['robust']['top1']}/{fn['robust']['queries']} (predtým {fo['robust']['top1']})")
        print(f"    úlovkov {r.get('catches')}, krokov {r.get('steps')}, strata {r.get('loss_last')}, "
              f"{r.get('device')}")
        print(f"    verdikt: {'odporúčam nasadiť' if r.get('recommend') else 'neodporúčam'} – {r.get('why', '')}")
        if r.get("recommend") and m["status"] in ("candidate", "active"):
            best = m
    act = home.active_model()
    print()
    if act is None:
        print("Nasadený nie je žiadny model.")
    elif act["kind"] == "zaklad" and best is None:
        print("Nasadený je základ a žiadny kandidát nebol lepší – to je správne.")
    elif act["kind"] == "zaklad":
        print(f"Kandidát {best['sha'][:12]} je odporúčaný, ale nasadený je stále základ.")
    elif json.loads(act["report"] or "{}").get("recommend"):
        print("Nasadený model mal pri skúške odporúčanie – v poriadku.")
    else:
        print("Pozor: nasadený model pri skúške NEBOL odporúčaný. Zváž návrat na predošlý (python -m supina_home schval SHA).")


def cmd_prehlad_navrhov(args):
    """Odkiaľ sú návrhy a ako dopadli tvoje rozhodnutia – podklad na nastavenie prahov."""
    from .think import DEEP_MAYBE, DEEP_STRONG, GEO_MAYBE
    home = _home(args)
    with home.db() as c:
        rows = [dict(r) for r in c.execute("SELECT a,b,geo,deep,sim,level,verdict FROM pairs")]
        n_ok = c.execute("SELECT COUNT(*) FROM catches WHERE status='ok'").fetchone()[0]
    print(f"Úlovky: {n_ok}, páry: {len(rows)}, verzia druhých očí: {home.get('deep_version')}")

    def src(r):
        g, d = (r["geo"] or 0) >= GEO_MAYBE, (r["deep"] or 0) >= DEEP_MAYBE
        return "oboje oči" if g and d else "prvé oči" if g else "druhé oči" if d else "sieť"
    opened = [r for r in rows if r["verdict"] is None and r["level"] in ("silna", "mozna")]
    print(f"\nOtvorené návrhy: {len(opened)}")
    for k in ("prvé oči", "druhé oči", "oboje oči", "sieť"):
        print(f"  {k:10} {sum(src(r) == k for r in opened)}")
    for v, name in (("same", "TÁ ISTÁ"), ("different", "INÁ"), ("unsure", "NEVIEM")):
        dec = [r for r in rows if r["verdict"] == v]
        if not dec:
            continue
        print(f"\nRozhodnuté {name}: {len(dec)}")
        print("   prvé oči (body):  " + " ".join(str(r["geo"] or 0) for r in sorted(dec, key=lambda r: -(r["geo"] or 0))[:40]))
        print("   druhé oči (body): " + " ".join(str(r["deep"] if r["deep"] is not None else "–")
                                          for r in sorted(dec, key=lambda r: -(r["deep"] or 0))[:40]))
    same = [r["deep"] for r in rows if r["verdict"] == "same" and r["deep"] is not None]
    diff = [r["deep"] for r in rows if r["verdict"] == "different" and r["deep"] is not None]
    if diff:
        t = max(diff) + 1
        print(f"\nNajvyšší dôkaz druhých očí pri INEJ rybe: {max(diff)}. "
              f"Pri prahu {t} by ostalo {sum(x >= t for x in same)} z {len(same)} potvrdených rovnakých.")
    print(f"Terajšie prahy druhých očí: možno {DEEP_MAYBE}, silná {DEEP_STRONG}.")


def cmd_beh(args):
    """Stále beží: každú minútu inbox; po nových úlovkoch rozmýšľa; v noci sa učí."""
    from .ingest import ingest_inbox
    from .learn import decisions_count, learn
    from .think import think
    home = _home(args)
    print(f"Mozog beží nad {home.root}. Fotky daj do {home.inbox}. Ukončenie: Ctrl+C.")
    home.log("START", device=os.environ.get("BRAIN_DEVICE"))
    while True:
        try:
            model, sha = _active(home)
            res = ingest_inbox(home, model, sha)
            if any(r["status"] == "ok" for r in res) or args.hned:
                r = think(home)
                print(f"[{datetime.now():%H:%M}] úlovkov {r['catches']}, návrhy silné "
                      f"{r['strong_open']} / možné {r['maybe_open']}")
                args.hned = False
            hour = datetime.now().hour
            last = home.get("last_learn", {"catches": 0, "decisions": 0})
            n_ok = len(home.catches("ok"))
            ready = (n_ok - last.get("catches", 0) >= args.nove
                     or decisions_count(home) - last.get("decisions", 0) >= 5)
            if model is not None and ready and n_ok >= 8 and (args.noc_od <= hour < args.noc_do):
                print(f"[{datetime.now():%H:%M}] učím sa…")
                learn(home)
        except KeyboardInterrupt:
            raise
        except Exception as e:  # noqa: BLE001 – mozog nesmie spadnúť kvôli jednej chybe
            home.log("CHYBA", error=str(e)[:500])
            print(f"Chyba: {e}")
        time.sleep(args.interval)


def cmd_panel(args):
    app = Path(__file__).with_name("panel.py")
    env = dict(os.environ)
    if args.home:
        env["SUPINA_HOME"] = str(Path(args.home).resolve())
    subprocess.run([sys.executable, "-m", "streamlit", "run", str(app),
                    "--server.address", "127.0.0.1", "--server.port", str(args.port),
                    "--server.headless", "true", "--browser.gatherUsageStats", "false",
                    "--server.enableStaticServing", "true"],
                   env=env, cwd=str(Path(__file__).resolve().parents[1]), check=False)


def cmd_prezentacia(args):
    """Prezentácia na celú obrazovku (televízor, projektor) bez panelu."""
    from .present import serve
    serve(_home(args), port=args.port, address=args.adresa)


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):  # Windows konzola a diakritika
        try:
            stream.reconfigure(errors="replace")
        except (AttributeError, ValueError):
            pass
    p = argparse.ArgumentParser(prog="supina_home", description="Mozog Šupiny doma")
    p.add_argument("--home", help="dátový priečinok (predvolene ~/SupinaMozog)")
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("zaklad"); s.add_argument("--zip"); s.add_argument("--epochs", type=int, default=30)
    s.set_defaults(f=cmd_zaklad)
    s = sub.add_parser("nahraj-model"); s.add_argument("subor"); s.set_defaults(f=cmd_nahraj)
    sub.add_parser("prijmi").set_defaults(f=cmd_prijmi)
    sub.add_parser("rozmyslaj").set_defaults(f=cmd_rozmyslaj)
    s = sub.add_parser("navrhy"); s.add_argument("--limit", type=int, default=30); s.set_defaults(f=cmd_navrhy)
    s = sub.add_parser("potvrd"); s.add_argument("a", type=int); s.add_argument("b", type=int)
    s.add_argument("verdict", choices=["same", "different", "unsure"]); s.set_defaults(f=cmd_potvrd)
    s = sub.add_parser("uc-sa"); s.add_argument("--steps", type=int); s.set_defaults(f=cmd_ucsa)
    s = sub.add_parser("schval"); s.add_argument("sha"); s.set_defaults(f=cmd_schval)
    s = sub.add_parser("zamietni"); s.add_argument("sha"); s.set_defaults(f=cmd_zamietni)
    sub.add_parser("stav").set_defaults(f=cmd_stav)
    sub.add_parser("modely").set_defaults(f=cmd_modely)
    sub.add_parser("prehlad-navrhov").set_defaults(f=cmd_prehlad_navrhov)
    s = sub.add_parser("beh")
    s.add_argument("--interval", type=int, default=60)
    s.add_argument("--nove", type=int, default=20, help="učiť sa po toľkých nových úlovkoch")
    s.add_argument("--noc-od", dest="noc_od", type=int, default=1)
    s.add_argument("--noc-do", dest="noc_do", type=int, default=6)
    s.add_argument("--hned", action="store_true", help="hneď po štarte rozmýšľať")
    s.set_defaults(f=cmd_beh)
    s = sub.add_parser("prezentacia"); s.add_argument("--port", type=int, default=8502)
    s.add_argument("--adresa", default="127.0.0.1",
                   help="0.0.0.0 = aj pre iné zariadenia v domácej sieti (napr. televízor)")
    s.set_defaults(f=cmd_prezentacia)
    s = sub.add_parser("panel"); s.add_argument("--port", type=int, default=8501); s.set_defaults(f=cmd_panel)
    args = p.parse_args(argv)
    args.f(args)


if __name__ == "__main__":
    main()
