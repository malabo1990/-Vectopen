#!/usr/bin/env python3
"""Música original del vídeo 0.3.2 (sintetizada aquí, sin muestras de terceros).
120 pulsos por minuto: 1 pulso = 0,5 s, 1 compás = 2 s.  music_032.py salida.wav"""
import sys
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io import wavfile
SR = 48000; B = 0.5; DUR = 48.0; N = int(SR * DUR)
rng = np.random.default_rng(32)
mix = {k: np.zeros((N + SR * 4, 2)) for k in ("drums", "bass", "pad", "pluck", "fx")}
def add(bus, t, x, g=1.0, pan=0.0):
    i = int(round(t * SR))
    if i < 0: return
    x = x[: N + SR * 4 - i]
    mix[bus][i:i + len(x), 0] += x * g * np.sqrt((1 - pan) / 2) * 1.414
    mix[bus][i:i + len(x), 1] += x * g * np.sqrt((1 + pan) / 2) * 1.414
def T(d): return np.arange(int(SR * d)) / SR
def filt(x, f, kind): return sosfilt(butter(2, f, kind, fs=SR, output="sos"), x)
def hz(m): return 440.0 * 2 ** ((m - 69) / 12)
def kick():
    t = T(.34); f = 46 + 130 * np.exp(-t * 38)
    return np.tanh(1.7 * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)) + .25 * rng.normal(size=len(t)) * np.exp(-t * 500)
def clap():
    t = T(.28); e = sum(np.where(t > d, np.exp(-(t - d) * 95), 0) for d in (0, .011, .023)) + .7 * np.where(t > .03, np.exp(-(t - .03) * 20), 0)
    return filt(rng.normal(size=len(t)) * e, [900, 6500], "band") * .7
def hat(d=.05):
    t = T(d * 3); return filt(rng.normal(size=len(t)) * np.exp(-t / d * 2.2), 7500, "high") * .5
def tom(m):
    t = T(.5); f = hz(m) * (1 + .5 * np.exp(-t * 25)); return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7)
def pluck(m, d=.5, br=1.0):
    t = T(d); x = np.zeros(len(t))
    for h in range(1, 9): x += np.sin(2 * np.pi * hz(m) * h * t) / h ** 1.25 * np.exp(-t * (6 + 3.4 * h / br))
    return x * np.minimum(t / .002, 1)
def bass(m, d):
    t = T(d); s = sum(np.sin(2 * np.pi * hz(m) * h * t) / h for h in (1, 2, 3, 4, 5))
    return np.tanh(filt(s, 420, "low") * 1.3) * np.minimum(t / .004, 1) * np.minimum((d - t) / .02, 1)
def pad(ms, d):
    t = T(d + .6); out = np.zeros(len(t))
    for m in ms:
        for det in (-.07, 0, .06): 
            ph = rng.random() ; out += 2 * ((hz(m + det) * t + ph) % 1) - 1
    return filt(filt(out, 1500, "low"), 160, "high") * np.minimum(t / .25, 1) * np.minimum((d + .6 - t) / .6, 1) / len(ms) * .4
def riser(d):
    t = T(d); x = rng.normal(size=len(t)); k = (t / d) ** 2.4
    return filt(x, 2500, "high") * k * .5 + np.sin(2 * np.pi * np.cumsum(200 + 900 * (t / d) ** 2) / SR) * k * .10
def boom():
    t = T(2.2); return np.sin(2 * np.pi * np.cumsum(38 + 60 * np.exp(-t * 9)) / SR) * np.exp(-t * 2.3) + filt(rng.normal(size=len(t)), 1800, "low") * np.exp(-t * 6) * .5
def whoosh(d=.5):
    t = T(d); return filt(rng.normal(size=len(t)), [500, 5000], "band") * np.sin(np.pi * t / d) ** 3 * .5
CH = [(45, [57, 64, 67, 71]), (41, [57, 60, 64, 69]), (48, [55, 60, 64, 71]), (43, [55, 59, 62, 69])]
ARP = [0, 2, 1, 3, 2, 1, 3, 2]
# 0-2 s: tres golpes, uno por palabra
for i, t in enumerate((0, .5, 1.0)):
    add("drums", t, tom(33 + i * 2), .9); add("drums", t, clap(), .35); add("pluck", t, pluck(69 + i * 3, 1), .30)
add("fx", 1.0, riser(1.0), .5)
KICK = []
full = lambda t: 2 <= t < 12 or 13 <= t < 18 or 19 <= t < 24 or 25 <= t < 30 or 31 <= t < 43
for b in range(4, 86):
    t = b * B
    if not full(t): continue
    KICK.append(t); add("drums", t, kick(), .95)
    if b % 2: add("drums", t, clap(), .5)
    for q in range(4):
        if q == 2: add("drums", t + q * B / 4, hat(.11), .34, .2)
        else: add("drums", t + q * B / 4, hat(.035), .20 if q else .12, -.25)
for bar in range(1, 22):
    root, ch = CH[bar % 4]; t0 = bar * 2.0
    if t0 < 43: add("pad", t0, pad(ch, 2.0), .50 if t0 >= 34 else .36)
    for e in range(16):
        t = t0 + e * .125
        if not full(t): continue
        if e % 2 == 1 or e in (6, 14): add("bass", t, bass(root - 12 + (12 if e in (7, 15) else 0), .115), .42)
        if t0 >= 6: add("pluck", t, pluck(ch[ARP[e % 8]] + 12 + (12 if e % 5 == 4 else 0), .4, 1.4 if t >= 31 else 1), .15 + .05 * (e % 4 == 0), .5 * np.sin(e * 1.7))
# tarjetas de título: silencio, un golpe seco y subida
for t in (12, 18, 24, 30):
    add("fx", t, boom(), .55); add("drums", t, clap(), .5); add("drums", t + .5, tom(40), .7); add("drums", t + .75, tom(36), .7); add("fx", t + .3, riser(.7), .35)
for t in (2, 10, 13, 34, 38): add("fx", t, boom(), .42)
for t in (3.75, 5.75, 9.7, 37.7, 40.8): add("fx", t, whoosh(), .45)
# 43 s: cierre
add("fx", 42, riser(1.0), .5); add("fx", 43, boom(), .8)
add("pad", 43, pad([45, 57, 64, 69, 71], 3.6), .75)
for i, m in enumerate((69, 76, 81, 83, 88)): add("pluck", 43 + i * .25, pluck(m, 1.6, 2), .28, (-.4, .4, -.2, .2, 0)[i])
# bombeo: el bombo abre hueco a bajo, colchón y arpegio
g = np.ones(N + SR * 4); d = T(.30); duck = 1 - .72 * np.exp(-d * 11) * np.minimum(1, (0.30 - d) / .05)
for t in KICK: i = int(t * SR); g[i:i + len(d)] = np.minimum(g[i:i + len(d)], duck)
for k in ("bass", "pad", "pluck"): mix[k] *= g[:, None]
ir_t = T(1.5); ir = np.stack([filt(rng.normal(size=len(ir_t)), 5200, "low") * np.exp(-ir_t * 4.2) for _ in range(2)], 1); ir /= np.sqrt((ir ** 2).sum(0))
send = mix["pluck"] * .55 + mix["pad"] * .25 + mix["fx"] * .25 + mix["drums"] * .05
wet = np.stack([fftconvolve(send[:, c], ir[:, c])[: N + SR * 4] for c in (0, 1)], 1)
out = sum(mix.values()) + wet * .5
out = out[:N]; out[:, 0] = filt(out[:, 0], 28, "high"); out[:, 1] = filt(out[:, 1], 28, "high")
out = np.tanh(out / np.percentile(np.abs(out), 99.7) * .95) * .84
f = int(SR * 1.2); out[-f:] *= np.linspace(1, 0, f)[:, None] ** 1.5
wavfile.write(sys.argv[1], SR, (out * 32767).astype(np.int16))
print("pico", np.abs(out).max().round(3), "rms por 2 s", [round(float(np.sqrt((out[i:i + 2 * SR] ** 2).mean())), 2) for i in range(0, N, 2 * SR)])
