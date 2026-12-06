"""Príkazový riadok mozgu.

  python -m supina_brain eval <dataset_root> [--roi ROI1] [--per-fish 2]
  python -m supina_brain enroll <brain.pkl> <fish_id> <foto.jpg> [--crop]
  python -m supina_brain identify <brain.pkl> <foto.jpg> [--crop]
  python -m supina_brain label <priečinok> [--out DIR] [--threshold 15] [--head auto|right|left]

--crop: fotka je už výrez šupín (nie rám ryby z appky).
"""

from __future__ import annotations

import argparse
from pathlib import Path

from . import features as F
from .brain import Brain


def main() -> None:
    ap = argparse.ArgumentParser(prog="supina_brain")
    sub = ap.add_subparsers(dest="cmd", required=True)
    e = sub.add_parser("eval")
    e.add_argument("root", type=Path)
    e.add_argument("--roi", default="ROI1")
    e.add_argument("--per-fish", type=int, default=2)
    e.add_argument("--procs", type=int, default=4)
    e.add_argument("--out", type=Path)
    en = sub.add_parser("enroll")
    en.add_argument("brain", type=Path)
    en.add_argument("fish_id")
    en.add_argument("photo")
    en.add_argument("--crop", action="store_true")
    i = sub.add_parser("identify")
    i.add_argument("brain", type=Path)
    i.add_argument("photo")
    i.add_argument("--crop", action="store_true")
    lb = sub.add_parser("label", help="navrhne skupiny rýb a kalibruje prah")
    lb.add_argument("folder", type=Path)
    lb.add_argument("--out", type=Path)
    lb.add_argument("--threshold", type=float, default=15)
    lb.add_argument("--head", choices=["auto", "right", "left"], default="auto",
                    help="kam smeruje hlava ryby na fotkách")
    a = ap.parse_args()

    if a.cmd == "eval":
        from .evaluate import evaluate
        report = evaluate(a.root, a.roi, a.per_fish, a.procs)
        print(report)
        if a.out:
            a.out.write_text(report + "\n", encoding="utf-8")
    elif a.cmd == "label":
        from .label import run
        run(a.folder, a.out, a.threshold, a.head)
    elif a.cmd == "enroll":
        b = Brain.load(a.brain) if a.brain.exists() else Brain()
        b.add(a.fish_id, F.from_path(a.photo, frame=not a.crop), a.photo)
        b.save(a.brain)
        print(f"{a.fish_id}: {sum(r.fish_id == a.fish_id for r in b.records)} fotiek")
    else:
        b = Brain.load(a.brain)
        d = b.identify(F.from_path(a.photo, frame=not a.crop))
        print("NOVÁ RYBA" if d.is_new else f"ZHODA: {d.best.fish_id}")
        for c in d.candidates:
            print(f"  {c.fish_id}: {c.score} bodov, istota {c.confidence:.0%}")


if __name__ == "__main__":
    main()
