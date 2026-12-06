"""Rozkopíruje ikonu a úvodnú obrazovku do Androidu a iOS.

  RENDER_ASSETS=1 RENDER_ASSETS_DIR=build/brand flutter test test/brand_assets_test.dart
  python3 tool/icons.py build/brand
"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

src = Path(sys.argv[1] if len(sys.argv) > 1 else "build/brand")
app = Path(__file__).resolve().parent.parent
res = app / "android/app/src/main/res"
ios = app / "ios/Runner/Assets.xcassets"


def load(name):
    return cv2.imread(str(src / f"{name}.png"), cv2.IMREAD_UNCHANGED)


def put(img, size, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), cv2.resize(img, (size, size), interpolation=cv2.INTER_AREA))


icon, fg, splash = load("icon"), load("foreground"), load("splash")
dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for d, k in dens.items():
    # Okrúhla maska launchera oreže rohy; obsah je v strede.
    put(icon, round(48 * k), res / f"mipmap-{d}/ic_launcher.png")
    put(fg, round(108 * k), res / f"drawable-{d}/ic_launcher_foreground.png")
    put(splash, round(160 * k), res / f"drawable-{d}/splash_fish.png")

ios_icon = icon[:, :, :3]  # App Store nechce priehľadnosť
icons = ios / "AppIcon.appiconset"
for im in json.loads((icons / "Contents.json").read_text())["images"]:
    px = round(float(im["size"].split("x")[0]) * int(im["scale"][0]))
    put(ios_icon, px, icons / im["filename"])
launch = ios / "LaunchImage.imageset"
for f in launch.glob("LaunchImage*.png"):
    scale = 3 if "@3x" in f.name else 2 if "@2x" in f.name else 1
    put(splash, 160 * scale, f)
print("hotovo")
