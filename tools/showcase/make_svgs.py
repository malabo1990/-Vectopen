#!/usr/bin/env python3
"""Ilustraciones vectoriales de la web (escaparate 0.3.1).

Genera SVG detallados (curvas de nivel, ilustración botánica) que
test/e2e/web_showcase_shots.gd importa en Vectopen; la maquetación, la
tipografía, el texto en trazado, la malla y el texto 3D se hacen allí.
Determinista.  Uso:  python3 tools/showcase/make_svgs.py
"""
import math
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parent


def smooth(p, closed=False):
    """Catmull-Rom → Bézier cúbicas que pasan por los puntos."""
    n = len(p)
    d = f"M{p[0][0]:.1f},{p[0][1]:.1f}"
    for i in (range(n) if closed else range(n - 1)):
        p0 = p[(i - 1) % n] if (closed or i > 0) else p[i]
        p1, p2 = p[i], p[(i + 1) % n]
        p3 = p[(i + 2) % n] if (closed or i + 2 < n) else p2
        c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        d += f" C{c1[0]:.1f},{c1[1]:.1f} {c2[0]:.1f},{c2[1]:.1f} {p2[0]:.1f},{p2[1]:.1f}"
    return d + (" Z" if closed else "")


def lerp_hex(a, b, t):
    a = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(a, b))


def ramp(stops, t):
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            return lerp_hex(c0, c1, (t - t0) / (t1 - t0))
    return stops[-1][1]


# ── curvas de nivel (marching squares) ──────────────────────────────────────
def contours(field, level, sx, sy):
    h, w = field.shape
    edge_pt = {}

    def ep(key):
        if key not in edge_pt:
            (r0, c0), (r1, c1) = key
            a, b = field[r0, c0], field[r1, c1]
            t = (level - a) / (b - a) if b != a else .5
            edge_pt[key] = ((c0 + (c1 - c0) * t) * sx, (r0 + (r1 - r0) * t) * sy)
        return edge_pt[key]

    links = {}

    def link(k1, k2):
        links.setdefault(k1, []).append(k2)
        links.setdefault(k2, []).append(k1)

    table = {1: [("L", "B")], 2: [("B", "R")], 3: [("L", "R")], 4: [("T", "R")], 5: [("L", "T"), ("B", "R")],
             6: [("T", "B")], 7: [("L", "T")], 8: [("L", "T")], 9: [("T", "B")], 10: [("T", "R"), ("L", "B")],
             11: [("T", "R")], 12: [("L", "R")], 13: [("B", "R")], 14: [("L", "B")]}
    for r in range(h - 1):
        for c in range(w - 1):
            tl, tr, br, bl = (r, c), (r, c + 1), (r + 1, c + 1), (r + 1, c)
            idx = int(field[tl] > level) * 8 + int(field[tr] > level) * 4 + int(field[br] > level) * 2 + int(field[bl] > level)
            if idx in (0, 15):
                continue
            E = {"T": (tl, tr), "R": (tr, br), "B": (bl, br), "L": (tl, bl)}
            for a, b in table[idx]:
                link(E[a], E[b])
    lines, seen = [], set()
    starts = [k for k, v in links.items() if len(v) == 1] + list(links)
    for s in starts:
        if s in seen:
            continue
        chain, cur, prev = [s], s, None
        seen.add(s)
        closed = False
        while True:
            nxt = [k for k in links[cur] if k != prev and k not in seen]
            if not nxt:
                closed = len(chain) > 2 and chain[0] in links[cur]
                break
            prev, cur = cur, nxt[0]
            seen.add(cur)
            chain.append(cur)
        pts = [ep(k) for k in chain]
        if len(pts) >= 6:
            lines.append((pts, closed))
    return lines


def topo():
    W, H = 800, 1100
    gw, gh = 120, 165
    y, x = np.mgrid[0:gh, 0:gw].astype(float)
    x = x / (gw - 1) * W
    y = y / (gh - 1) * H
    f = np.zeros_like(x)
    for (cx, cy, s, a) in [(300, 380, 210, 1.0), (560, 300, 150, .75), (470, 700, 240, .9), (180, 820, 160, .55),
                           (650, 930, 130, .5), (120, 200, 120, .35), (700, 560, 110, .4)]:
        f += a * np.exp(-((x - cx) ** 2 + (y - cy) ** 2) / (2 * s * s))
    f += .06 * np.sin(x / 70 + y / 110) + .04 * np.cos(y / 50 - x / 160)
    lo, hi = f.min(), f.max()
    stops = [(0, "#1d4a55"), (.35, "#3f8f86"), (.7, "#d8b26e"), (1, "#f6e7c8")]
    paths = []
    n = 34
    for i in range(1, n):
        t = i / n
        col = ramp(stops, t)
        major = i % 5 == 0
        for pts, closed in contours(f, lo + (hi - lo) * t, W / (gw - 1), H / (gh - 1)):
            pts = pts[::3] + ([] if closed else [pts[-1]])
            if len(pts) < 3:
                continue
            paths.append(f'<path d="{smooth(pts, closed)}" fill="none" stroke="{col}" '
                         f'stroke-width="{2.2 if major else 1.0}" stroke-opacity="{.95 if major else .7}"/>')
    route = smooth([(90, 1010), (180, 900), (230, 760), (330, 640), (300, 520), (330, 400), (420, 330), (545, 300)])
    pins = "".join(f'<circle cx="{px}" cy="{py}" r="9" fill="#0e1a1f" stroke="#ff7a59" stroke-width="4"/>'
                   for px, py in [(90, 1010), (330, 640), (545, 300)])
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
<rect width="{W}" height="{H}" fill="#0e1a1f"/>
{"".join(paths)}
<path d="{route}" fill="none" stroke="#ff7a59" stroke-width="4" stroke-dasharray="14 10" stroke-linecap="round"/>
{pins}
</svg>'''


# ── rama de olivo (ilustración botánica) ────────────────────────────────────
def olive():
    W, H = 520, 640

    def cubic(p0, p1, p2, p3, t):
        u = 1 - t
        return tuple(u ** 3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t ** 3 * d for a, b, c, d in zip(p0, p1, p2, p3))

    S = ((90, 600), (170, 430), (300, 300), (450, 60))
    out = [f'<path d="M{S[0][0]},{S[0][1]} C{S[1][0]},{S[1][1]} {S[2][0]},{S[2][1]} {S[3][0]},{S[3][1]}" '
           f'fill="none" stroke="#5a4a2e" stroke-width="7" stroke-linecap="round"/>']
    greens = ["#6f8a4c", "#86a15e", "#5b7440", "#9bb57a"]
    for i in range(15):
        t = .06 + i * .062
        px, py = cubic(*S, t)
        qx, qy = cubic(*S, min(t + .01, 1))
        ang = math.degrees(math.atan2(qy - py, qx - px))
        side = 1 if i % 2 else -1
        a = ang + side * (38 + 10 * math.sin(i))
        L = 120 - i * 3.2
        Wd = L * .2
        leaf = (f"M0,0 C{L * .3:.1f},{-Wd:.1f} {L * .75:.1f},{-Wd * .9:.1f} {L:.1f},0 "
                f"C{L * .75:.1f},{Wd * .9:.1f} {L * .3:.1f},{Wd:.1f} 0,0 Z")
        out.append(f'<g transform="translate({px:.1f},{py:.1f}) rotate({a:.1f})">'
                   f'<path d="{leaf}" fill="{greens[i % 4]}" stroke="#3f5330" stroke-width="1.6"/>'
                   f'<path d="M4,0 C{L * .4:.1f},{-1.5 * side:.1f} {L * .7:.1f},{-side:.1f} {L * .94:.1f},0" '
                   f'fill="none" stroke="#e8edd8" stroke-opacity=".75" stroke-width="1.4"/></g>')
    for t, dx, dy in [(.3, 34, 10), (.52, -40, 6), (.7, 30, 20)]:
        px, py = cubic(*S, t)
        out.append(f'<path d="M{px:.1f},{py:.1f} C{px + dx * .3:.1f},{py + 10:.1f} {px + dx * .8:.1f},{py + dy:.1f} '
                   f'{px + dx:.1f},{py + dy + 6:.1f}" fill="none" stroke="#5a4a2e" stroke-width="2.5"/>')
        out.append(f'<ellipse cx="{px + dx:.1f}" cy="{py + dy + 26:.1f}" rx="16" ry="22" fill="url(#olv)" stroke="#2a2340" stroke-width="1.5"/>')
        out.append(f'<ellipse cx="{px + dx - 5:.1f}" cy="{py + dy + 18:.1f}" rx="4" ry="6" fill="#ffffff" fill-opacity=".45"/>')
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">
<defs><radialGradient id="olv" cx=".35" cy=".3" r=".8"><stop offset="0" stop-color="#7d6aa8"/><stop offset=".6" stop-color="#3d2f63"/><stop offset="1" stop-color="#211a38"/></radialGradient></defs>
{"".join(out)}
</svg>'''


if __name__ == "__main__":
    for name, fn in [("topo", topo), ("olive", olive)]:
        (OUT / f"{name}.svg").write_text(fn())
        print("ok", name, (OUT / f"{name}.svg").stat().st_size)
    for old in ("poster", "lighthouse", "brand", "app_ui"):
        (OUT / f"{old}.svg").unlink(missing_ok=True)
