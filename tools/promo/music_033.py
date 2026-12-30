#!/usr/bin/env python3
"""Música original del vídeo 0.3.3 (120 s, sintetizada aquí, sin muestras de
terceros). 120 pulsos por minuto: 1 pulso = 0,5 s, 1 compás = 2 s.
  music_033.py salida.wav"""
import sys
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io import wavfile
SR = 48000; B = .5; DUR = 120.0; N = int(SR * DUR); TAIL = SR * 5
rng = np.random.default_rng(33)
mix = {k: np.zeros((N + TAIL, 2)) for k in ("drums", "perc", "bass", "pad", "keys", "pluck", "lead", "fx")}
def add(bus, t, x, g=1.0, pan=0.0):
    i = int(round(t * SR))
    if i < 0 or i >= N + TAIL: return
    x = x[: N + TAIL - i]
    if x.ndim == 1: x = np.stack([x * np.sqrt((1 - pan) / 2), x * np.sqrt((1 + pan) / 2)], 1) * 1.414
    mix[bus][i:i + len(x)] += x * g
def T(d): return np.arange(int(SR * d)) / SR
def filt(x, f, kind, n=2): return sosfilt(butter(n, f, kind, fs=SR, output="sos"), x, axis=0)
def hz(m): return 440.0 * 2 ** ((m - 69) / 12)
def ease(t, d, a=.005, r=.05): return np.minimum(t / a, 1) * np.minimum(np.maximum(d - t, 0) / r, 1)
# ── instrumentos ────────────────────────────────────────────────────────────
def kick(p=1.0):
    t = T(.38); f = 45 + 150 * np.exp(-t * 42) + 30 * np.exp(-t * 9)
    return np.tanh(1.9 * p * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 8.2)) + .22 * filt(rng.normal(size=len(t)), 3000, "high") * np.exp(-t * 380)
def clap():
    t = T(.32); e = sum(np.where(t > d, np.exp(-(t - d) * 110), 0) for d in (0, .010, .021)) + .6 * np.where(t > .028, np.exp(-(t - .028) * 17), 0)
    return np.stack([filt(rng.normal(size=len(t)) * e, [1000, 7200], "band") for _ in range(2)], 1) * .62
def snap():
    t = T(.12); return filt(rng.normal(size=len(t)) * np.exp(-t * 60), [1800, 5200], "band") * .9
def hat(d=.04):
    t = T(d * 3.2); return filt(rng.normal(size=len(t)) * np.exp(-t / d * 2.3), 8200, "high") * .45
def shaker():
    t = T(.11); return filt(rng.normal(size=len(t)) * np.sin(np.pi * t / .11) ** 2, [5200, 11000], "band") * .35
def tom(m, k=7):
    t = T(.5); f = hz(m) * (1 + .5 * np.exp(-t * 26)); return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * k) + .08 * rng.normal(size=len(t)) * np.exp(-t * 90)
def conga(m):
    t = T(.22); f = hz(m) * (1 + .22 * np.exp(-t * 60)); return (np.sin(2 * np.pi * np.cumsum(f) / SR) + .3 * np.sin(2 * np.pi * np.cumsum(f * 2.13) / SR) * np.exp(-t * 30)) * np.exp(-t * 17)
def pluck(m, d=.5, br=1.0):
    t = T(d); x = np.zeros(len(t))
    for h in range(1, 10): x += np.sin(2 * np.pi * hz(m) * h * t) / h ** 1.2 * np.exp(-t * (5.5 + 3.2 * h / br))
    return x * ease(t, d, .002)
def mallet(m, d=1.0):      # marimba suave
    t = T(d); f = hz(m)
    return (np.sin(2 * np.pi * f * t) * np.exp(-t * 5) + .35 * np.sin(2 * np.pi * f * 3.93 * t) * np.exp(-t * 16) + .12 * np.sin(2 * np.pi * f * 9.2 * t) * np.exp(-t * 40)) * ease(t, d, .002)
def bell(m, d=1.8):
    t = T(d); f = hz(m); md = 1.6 * np.exp(-t * 4); return np.sin(2 * np.pi * f * t + md * np.sin(2 * np.pi * f * 3.5 * t)) * np.exp(-t * 2.8) * ease(t, d, .002)
def epiano(ms, d):         # piano eléctrico en FM
    t = T(d + .3); out = np.zeros((len(t), 2))
    for j, m in enumerate(ms):
        f = hz(m); md = (1.1 * np.exp(-t * 3.2) + .12); x = np.sin(2 * np.pi * f * t + md * np.sin(2 * np.pi * f * t)) * np.exp(-t * 1.3) + .10 * np.sin(2 * np.pi * f * 14 * t) * np.exp(-t * 24)
        p = -.45 + .9 * j / max(1, len(ms) - 1); out += np.stack([x * np.sqrt((1 - p) / 2), x * np.sqrt((1 + p) / 2)], 1)
    return out * (ease(t, d + .3, .004, .3) * (1 + .12 * np.sin(2 * np.pi * 4.2 * t)))[:, None] / len(ms) * 1.5
def bass(m, d, dirt=1.4):
    t = T(d); f = hz(m); s = sum(np.sin(2 * np.pi * f * h * t) / h for h in (1, 2, 3, 4, 5, 6)); return np.tanh(filt(s, 480, "low") * dirt) * ease(t, d, .004, .02)
def sub(m, d):
    t = T(d); return np.sin(2 * np.pi * hz(m) * t) * ease(t, d, .03, .12)
def saws(ms, d, cut0, cut1, a=.25, r=.6):   # colchón de sierras con filtro que se mueve
    t = T(d + r); out = np.zeros((len(t), 2))
    for m in ms:
        for det, p in ((-.10, -.8), (-.04, .5), (.03, -.4), (.09, .8)):
            x = 2 * ((hz(m + det) * t + rng.random()) % 1) - 1; out += np.stack([x * np.sqrt((1 - p) / 2), x * np.sqrt((1 + p) / 2)], 1)
    lo, hi = filt(out, cut0, "low"), filt(out, cut1, "low"); k = np.clip(t / d, 0, 1)[:, None]
    return filt(lo * (1 - k) + hi * k, 150, "high") * ease(t, d + r, a, r)[:, None] / len(ms) * .34
def stab(ms, d=.16): return saws(ms, d, 5200, 1800, .003, .14) * 1.3
def riser(d):
    t = T(d); k = (t / d) ** 2.2; x = np.stack([rng.normal(size=len(t)) for _ in range(2)], 1)
    return filt(x, 2600, "high") * (k * .4)[:, None] + (np.sin(2 * np.pi * np.cumsum(180 + 1100 * (t / d) ** 2) / SR) * k * .08)[:, None]
def boom():
    t = T(2.6); return np.sin(2 * np.pi * np.cumsum(36 + 64 * np.exp(-t * 8)) / SR) * np.exp(-t * 1.9) + filt(rng.normal(size=len(t)), 1500, "low") * np.exp(-t * 5) * .4
def whoosh(d=.6, rev=False):
    t = T(d); e = (t / d) ** 2.5 if rev else np.sin(np.pi * t / d) ** 3; x = filt(rng.normal(size=len(t)), [450, 6000], "band") * e * .5
    p = np.linspace(-.8, .8, len(t)); return np.stack([x * np.sqrt((1 - p) / 2), x * np.sqrt((1 + p) / 2)], 1) * 1.4
def crash():
    t = T(2.4); return np.stack([filt(rng.normal(size=len(t)), 5200, "high") for _ in range(2)], 1) * (np.exp(-t * 2.2) * .4)[:, None]
# ── armonía: tres progresiones de cuatro compases ───────────────────────────
A = [(45, [57, 60, 64, 67, 71]), (41, [57, 60, 64, 65, 72]), (48, [55, 60, 64, 67, 71]), (43, [55, 59, 62, 66, 69])]
C = [(50, [57, 60, 62, 65, 69]), (43, [55, 59, 62, 64, 71]), (48, [55, 59, 60, 64, 67]), (45, [55, 57, 60, 64, 71])]
D = [(41, [57, 60, 65, 69, 72]), (43, [55, 59, 62, 67, 74]), (45, [57, 60, 64, 69, 76]), (40, [55, 59, 62, 64, 71])]
SEC = [(0, 8, "intro", A), (8, 30, "A", A), (30, 48, "B", C), (48, 52, "air", C), (52, 61, "calm", D), (61, 66, "build", D), (66, 78, "A2", A), (78, 86, "B2", C), (86, 94, "tribal", A), (94, 104, "C", D), (104, 112, "full", D), (112, 120, "end", A)]
def sec(t):
    for a, b, k, p in SEC:
        if a <= t < b: return a, b, k, p
    return SEC[-1]
def chord(t): a, b, k, p = sec(t); return p[int((t - a) // 2) % 4]
ARP = [0, 2, 4, 1, 3, 2, 4, 3]
GROOVE = {"A": 1, "B": 1, "A2": 1, "B2": 1, "tribal": 1, "C": 1, "full": 1}
KICK = []
LEAD = {"B": [(0, 76, 1), (1.5, 74, .5), (2, 72, 1), (3, 69, 1), (4, 71, 1.5), (6, 74, 1), (7, 71, 1), (8, 72, 1), (9.5, 74, .5), (10, 76, 1), (11, 79, 1), (12, 76, 2), (14.5, 74, .5), (15, 72, 1)],
        "B2": [(0, 81, .5), (.75, 81, .5), (1.5, 79, .5), (2, 76, 1), (3, 74, 1), (4, 79, .5), (4.75, 79, .5), (5.5, 76, .5), (6, 74, 1), (7, 71, 1), (8, 76, .5), (8.75, 76, .5), (9.5, 74, .5), (10, 72, 1), (11, 74, 1), (12, 76, 2), (14, 79, 1), (15, 81, 1)],
        "full": [(0, 81, 1), (1, 84, .5), (1.5, 81, .5), (2, 79, 1), (3, 77, 1), (4, 79, 1), (5, 83, .5), (5.5, 79, .5), (6, 78, 1), (7, 74, 1), (8, 81, 1), (9, 84, .5), (9.5, 88, .5), (10, 84, 1), (11, 81, 1), (12, 83, 2), (14, 86, 1), (15, 88, 1)]}
for bar in range(60):
    t0 = bar * 2.0; a, b, k, prog = sec(t0); root, ch = chord(t0); last = t0 + 2 >= b   # último compás de la sección
    g = GROOVE.get(k, 0)
    # colchón
    lv = {"intro": .30, "air": .34, "calm": .36, "build": .34, "end": 0}.get(k, .26)
    if lv: add("pad", t0, saws(ch, 2.0, 700 if k in ("intro", "calm") else 1300, {"build": 4200, "full": 3600, "intro": 1500}.get(k, 1500)), lv)
    if k in ("calm", "air"): add("bass", t0, sub(root - 12, 2.0), .26)
    # piano eléctrico: a contratiempo en los grupos, tendido en las calmas
    if k in ("A", "A2", "C", "full"):
        for q in (.75, 1.5): add("keys", t0 + q, epiano(ch, .42), .34)
    elif k in ("calm", "intro", "air"): add("keys", t0, epiano([m + 12 for m in ch[:4]], 1.9), .32)
    if k in ("B", "B2", "full"):
        for q in ((0, .375, .75, 1.25) if bar % 2 else (0, .375, 1.0, 1.375)): add("keys", t0 + q, stab(ch[:4]), .30)
    for e in range(16):
        t = t0 + e * .125; r2, c2 = chord(t); _, _, k, _ = sec(t); g = GROOVE.get(k, 0)
        # arpegio
        if k != "end" and not (k == "intro" and t < 2):
            amp = {"intro": .07 + .012 * t, "calm": .11, "build": .10 + .03 * (t - 61), "air": .12, "tribal": .07}.get(k, .13); fn = mallet if k in ("A", "tribal", "calm") else pluck
            if not (k == "calm" and e % 2): add("pluck", t, fn(c2[ARP[(e + bar) % 8]] + 12 + (12 if e % 5 == 4 else 0), .55), amp + .04 * (e % 4 == 0), .65 * np.sin(e * 1.7 + bar))
        if not g: continue
        if e % 4 == 0 and not (last and e == 12 and k != "full"): KICK.append(t); add("drums", t, kick(), .92)
        if e in (4, 12): add("drums", t, clap(), .55 if k != "tribal" else .3)
        if e % 4 == 2: add("drums", t, hat(.10), .34, .25)
        add("perc", t, shaker(), .30 + .2 * (e % 2), -.35)
        if e % 2 == 0 and k in ("B", "B2", "C", "full"): add("drums", t, hat(.03), .16, -.3)
        if k in ("tribal", "C", "full", "B2"):
            m = {0: 57, 3: 62, 6: 57, 7: 64, 10: 62, 11: 57, 14: 65}.get(e)
            if m: add("perc", t, conga(m - (5 if bar % 2 else 0)), .5 if k == "tribal" else .26, .5 * np.sin(e))
        if k == "tribal" and e in (0, 5, 8, 13): add("perc", t, tom(38 + (e % 3) * 3), .42, -.3 + .1 * (e % 5))
        # bajo
        pat = {"A": (2, 3, 6, 10, 11, 14), "A2": (2, 3, 6, 10, 11, 14), "B": (0, 3, 6, 8, 11, 14), "B2": (0, 3, 6, 8, 11, 14), "tribal": (0, 6, 8, 14), "C": (2, 6, 7, 10, 14, 15), "full": (2, 3, 6, 7, 10, 11, 14, 15)}[k]
        if e in pat: add("bass", t, bass(r2 - 12 + (12 if e in (7, 11, 15) else 0), .17 if e % 4 else .22), .44)
    # remate al final de cada sección con ritmo
    if last and g and k != "full":
        for j, q in enumerate((1.5, 1.625, 1.75, 1.875)): add("drums", t0 + q, tom(50 - j * 4), .5, -.4 + .27 * j)
for a, b, k, _ in SEC:
    if k in LEAD:
        n = int((b - a) // 8) + 1
        for rep in range(n):
            for q, m, d in LEAD[k]:
                t = a + rep * 8 + q * B
                if t < b - .2:
                    add("lead", t, bell(m, 1.4), .17, .15); add("lead", t, pluck(m, .5, 2.4), .13, -.15); add("lead", t + .375, bell(m, .9), .05, -.6)
# ── golpes, subidas y barridos pegados a la imagen ──────────────────────────
for i, m in enumerate((57, 64, 69, 71, 76)): add("lead", .5 + i * .5, bell(m + 12, 2.4), .16, -.5 + .25 * i)
add("fx", 3.0, riser(2.0), .8); add("fx", 5.0, boom(), .8); add("fx", 5.0, crash(), .45); add("drums", 5.0, tom(33), .8)
for i, m in enumerate((69, 72, 76)): add("lead", 5.0 + i * .5, bell(m + 12, 1.8), .22, (-.4, .4, 0)[i])   # 0 · 3 · 3
add("fx", 7.0, riser(1.0), .7)
for t in (8, 30, 66, 78, 86, 94, 104): add("fx", t, boom(), .5); add("fx", t, crash(), .42)
for t in (52,): add("fx", t, boom(), .55); add("fx", t, crash(), .3)
for t in (29, 65, 77, 85, 93, 103): add("fx", t, riser(1.0), .55)
add("fx", 62.0, riser(4.0), .8)
for t in (10.8, 16.8, 20.8, 24.8, 27.35, 32.8, 37.85, 39.8, 41.3, 42.8, 44.3, 45.85, 47.8, 54.8, 60.8, 69.3, 81.8, 88.8, 99.8): add("fx", t, whoosh(), .42)
# acciones de la imagen, afinadas con el acorde de cada momento
def ding(t, k, g=.16, pan=0.0): c = chord(min(t, 111.9))[1]; add("lead", t, mallet(c[k % 5] + 12 * (1 + k // 5), .8), g * 1.6, pan)
for k in range(11): ding(11.75 + k * .125, k, .10 + .005 * k, -.5 + .1 * k)               # copias del pétalo
for k, t in enumerate((13.75, 14.5, 15.25)): ding(t, 5 + k * 2, .16)                        # se edita el original
for k, t in enumerate((49.0, 49.75, 50.25, 50.75)): ding(t, 4 + 2 * k, .20, -.3 + .2 * k)   # el semitono se afina
for k in range(8): ding(61.5 + k * .22, 9 - k, .12, -.4 + .1 * k); add("perc", 61.5 + k * .22, snap(), .30)   # recortes
for k, t in enumerate((69.82, 70.28, 70.75)): ding(t, 3 + 2 * k, .24)                       # tres clics
for k in range(25): ding(71.0 + k * .125, [0, 2, 4, 5, 7, 9, 7, 5][k % 8] + (k // 8), .09, .7 * np.sin(k))   # arrastre
for k in range(5): ding(95.0 + k, 5 + k, .20); add("perc", 95.0 + k, tom(45 + 2 * k, 11), .5)  # telas
for k in range(10): add("lead", 100 + k * .4, pluck(81 + [0, 3, 7, 10, 12][k % 5], .3), .10, -.5 + .1 * k)  # idiomas
for q in np.arange(64, 66, .125): add("drums", q, snap(), .10 + .28 * (q - 64) / 2)
# cierre
add("fx", 111.0, riser(1.0), .6); add("fx", 112.0, boom(), .9); add("fx", 112.0, crash(), .6); add("drums", 112.0, kick(), 1.0)
add("pad", 112, saws([45, 57, 60, 64, 71], 6.2, 2600, 500, .02, 1.6), .5); add("keys", 112, epiano([57, 64, 67, 71, 76], 5.5), .55); add("bass", 112, sub(33, 5.0), .3)
for i, m in enumerate((69, 72, 76, 79, 83, 84, 88, 91)): add("lead", 112 + i * .25, bell(m, 3.0), .17, .7 * np.sin(i * 2.1))
for i, m in enumerate((88, 83, 76)): add("lead", 115 + i * .5, bell(m, 3.0), .12, (-.5, .5, 0)[i])
# ── mezcla ──────────────────────────────────────────────────────────────────
for k, v in {"drums": .66, "bass": .60, "perc": 1.3, "keys": 2.3, "pluck": 1.9, "pad": 2.1, "lead": 1.7, "fx": .85}.items(): mix[k] *= v
g = np.ones(N + TAIL); d = T(.34); duck = 1 - .70 * np.exp(-d * 10) * np.minimum(1, (0.34 - d) / .05)
for t in KICK: i = int(t * SR); g[i:i + len(d)] = np.minimum(g[i:i + len(d)], duck)
for k, amt in (("bass", 1), ("pad", 1), ("keys", .6), ("pluck", .5)): mix[k] *= (1 - amt * (1 - g))[:, None]
ir_t = T(2.4); ir = np.stack([filt(filt(rng.normal(size=len(ir_t)), 6000, "low"), 250, "high") * np.exp(-ir_t * 3.0) for _ in range(2)], 1); ir[: int(.018 * SR)] = 0; ir /= np.sqrt((ir ** 2).sum(0))
send = mix["pluck"] * .5 + mix["pad"] * .22 + mix["fx"] * .22 + mix["drums"] * .04 + mix["perc"] * .12 + mix["lead"] * .9 + mix["keys"] * .35
wet = np.stack([fftconvolve(send[:, c], ir[:, c])[: N + TAIL] for c in (0, 1)], 1)
mix["bass"] = mix["bass"].mean(1, keepdims=True).repeat(2, 1)
out = (sum(mix.values()) + wet * .55)[:N]; out = filt(out, 28, "high")
if "--niveles" in sys.argv:
    for k, v in mix.items(): print(k.ljust(6), [round(20 * np.log10(float(np.sqrt((v[a * SR:b * SR] ** 2).mean())) + 1e-6)) for a, b, _, _ in SEC])
out = out / np.percentile(np.abs(out), 99.9) * .92; out = np.where(np.abs(out) > .6, np.sign(out) * (.6 + .32 * np.tanh((np.abs(out) - .6) / .32)), out)
f = int(SR * 1.6); out[-f:] *= np.linspace(1, 0, f)[:, None] ** 1.5
wavfile.write(sys.argv[1], SR, (out * 32767).astype(np.int16))
print("pico", np.abs(out).max().round(3), "rms por 4 s", [round(float(np.sqrt((out[i:i + 4 * SR] ** 2).mean())), 2) for i in range(0, N, 4 * SR)])
