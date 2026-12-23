#!/usr/bin/env python3
"""Compara casilla a casilla ref.png con fid.svg y fid.pdf (ver
test/e2e/export_fidelity_e2e.gd). Uso: export_fidelity.py CARPETA"""
import json, subprocess, sys, os
from PIL import Image, ImageChops
d = sys.argv[1]; c = json.load(open(f"{d}/cells.json")); W = int(c["cell"]) * 2
ref = Image.open(f"{d}/ref.png").convert("RGB")
subprocess.run(["pdftoppm", "-r", "192", "-png", "-singlefile", f"{d}/fid.pdf", f"{d}/pdf"], check=True)
subprocess.run(["inkscape", f"{d}/fid.svg", "-w", str(ref.width), "-b", "white", "-o", f"{d}/svg.png"], check=True, stderr=subprocess.DEVNULL)
subprocess.run(["gs", "-q", "-dNOPAUSE", "-dBATCH", "-dEPSCrop", "-dGraphicsAlphaBits=4", "-sDEVICE=png16m", "-r192", f"-sOutputFile={d}/eps.png", f"{d}/fid.eps"], check=True)
bad = 0
for f in ("svg", "pdf", "eps"):
    im = Image.open(f"{d}/{f}.png").convert("RGB").resize(ref.size)
    print("==", f)
    for i, n in enumerate(c["names"]):
        x, y = i % c["cols"] * W, i // c["cols"] * W
        b = (x, y, x + W, y + W); r = ref.crop(b)
        # menor difuminado: el suavizado de bordes no cuenta
        s = (60, 60)
        h = ImageChops.difference(r.resize(s, Image.BOX), im.crop(b).resize(s, Image.BOX)).convert("L").histogram()
        diff = sum(v for k, v in enumerate(h) if k > 24) / 36.0
        empty = all(lo > 245 for lo, _ in im.crop(b).getextrema())
        ink = not all(lo > 245 for lo, _ in r.getextrema())
        if diff > 2.0 or (empty and ink) or not ink:
            bad += 1
            print(f"  {n:28s} {diff:5.1f} %{'  VACÍO' if empty and ink else ''}{'  (ref vacía)' if not ink else ''}")
print("diferencias:", bad)
