#!/usr/bin/env python3
"""Montaje del vídeo 0.3.3 (120 s, 1080p60): cada título lo dibuja la propia
función nueva; obra a pantalla completa, cámara que sigue la acción y poco texto.

  python3 tools/promo/make_promo_033.py en|es salida.mp4 [--stills 1,5.5,…]

Usa ~/.cache/vectopen_promo033/<escena>/ (tools/promo/rec_033.sh), music.wav
(tools/promo/music_033.py) y las ayudas de make_promo_032.py.
Tiempos en segundos; 1 pulso = 0,5 s, 1 compás = 2 s."""
import bisect, functools, math, os, subprocess, sys
from multiprocessing import get_context
from PIL import Image, ImageDraw, ImageEnhance
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_promo_032 as M
from make_promo_032 import W, H, FPS, CREAM, INK, CORAL, io, out5, clamp, path, words, font, reveal, cam

M.SRC = SRC = os.path.expanduser("~/.cache/vectopen_promo033")
DUR = 120.0
Pool = get_context("fork").Pool
TXT = {
 "en": {"open": ["It all starts", "with a line."], "live": "Live repeat", "one": "Edit one. They all change.", "mirror": "Kaleidoscope mirror", "along": "Along any path",
        "brand": "One motif, a whole brand", "drag": "Drag a number, the art responds", "pal": "New colors in one click", "gens": "29 generators", "noai": "All vector. No AI.", "half": "From photo to halftone",
        "nodes": "{} nodes", "offset": "Offset it, wave after wave", "trim": "Sweep across to trim", "logo": "And there is your logo", "click": "Click to fill", "sweep": "Or just drag", "follow": "The color follows the line",
        "blend": "500 steps, one single object", "live500": "Move it, live", "person": "A 3D person, any pose", "trace": "From 3D to vector drawing", "chair": "Your patterns on a photo", "langs": "10 languages, no restart",
        "made": ["All of this,", "drawn in Vectopen."], "free": "Free. Open source. Yours.", "plat": "Windows   macOS   Linux   Android preview"},
 "es": {"open": ["Todo empieza", "con una línea."], "live": "Repetición en vivo", "one": "Edita uno. Cambian todos.", "mirror": "Espejo caleidoscopio", "along": "Por cualquier trazado",
        "brand": "Un motivo, toda una marca", "drag": "Arrastra un número y el dibujo responde", "pal": "Otros colores con un clic", "gens": "29 generadores", "noai": "Todo vectorial. Sin IA.", "half": "De foto a semitono",
        "nodes": "{} nodos", "offset": "Desplaza el contorno, onda tras onda", "trim": "Pasa por encima y se recorta", "logo": "Y ahí está tu logotipo", "click": "Un clic y se rellena", "sweep": "O arrastra", "follow": "El color sigue a la línea",
        "blend": "500 pasos, un solo objeto", "live500": "Muévelo, en vivo", "person": "Una persona 3D, en cualquier pose", "trace": "De 3D a dibujo vectorial", "chair": "Tus patrones sobre una foto", "langs": "10 idiomas, sin reiniciar",
        "made": ["Todo esto,", "dibujado en Vectopen."], "free": "Libre. Código abierto. Tuyo.", "plat": "Windows   macOS   Linux   Android (previa)"}}
URL = "malabo1990.github.io/vectopen-web"
LG = "en"
L = TXT["en"]
def tx(s): return f"{s}_{LG}"

@functools.lru_cache(None)
def marks(sc):
    """{marca: primer fotograma} y [nodos por fotograma]."""
    d, nodes = {}, {}
    for l in open(f"{SRC}/{sc}/marks.txt"):
        p = l.split()
        if p[0] == "MARK":
            if p[2].startswith("nodos="): nodes[int(p[1])] = int(p[2][6:])
            else: d.setdefault(p[1], int(p[2]))
    return d, nodes
def nodes_at(sc, i):
    n = marks(sc)[1]; ks = sorted(n); return n[ks[max(0, bisect.bisect_right(ks, i) - 1)]]
def num(n): return f"{n:,}".replace(",", "," if LG == "en" else ".")
def cap(fr, k, t, a, b, dark=False, text=None, top=False):
    """Rótulo en pastilla, abajo a la izquierda (o arriba, si abajo tapa algo)."""
    s, t, dur = text or L[k], t - a, b - a; k = out5(t / .45) * (1 - io((t - dur + .22) / .22))
    if k <= .01: return
    f = font("SemiBold", 42); w = int(f.getlength(s)) + 76; y0 = 76 if top else H - 164
    g = Image.new("RGBA", (w * 2, 176)); ImageDraw.Draw(g).rounded_rectangle((0, 0, w * 2 - 1, 175), 88, fill=(*(CREAM if dark else INK), 255)); g = g.resize((w, 88), Image.LANCZOS)
    ImageDraw.Draw(g).text((38, 44), s, font=f, fill=INK if dark else CREAM, anchor="lm"); g.putalpha(g.getchannel("A").point(lambda v: int(v * k)))
    fr.paste(g, (88, int(y0 + (1 - k) * (-40 if top else 40))), g)
def clip(sc, i, keys, t, cur=False): return M.clip(sc, i, keys, t, cur)

# ── escenas (t: segundos dentro de la escena) ───────────────────────────────
def s_open(t):
    fr = clip("open", 6 + t * 62, [(0, 1290, 260, 620), (.9, 1240, 300, 760), (4.4, 960, 540, 1900), (5.5, 960, 540, 1880)], t)
    if t < 3.6:
        for i, s in enumerate(L["open"]): words(fr, s, 120, 700 + i * 128, 124, CREAM, t - .45 - i * .5, t_out=t - 2.9 - i * .08)
    return fr
def s_title(t):
    fr = clip("title", t * 60, [(0, 945, 570, 1240), (3.2, 945, 560, 1080)], t)
    words(fr, "Vectopen", 960, 118, 96, CREAM, t - .25, "Bold", center=True); return fr
def s_repeat(t): return clip(tx("t_repeat"), t * 60, [(0, 960, 540, 1080), (.35, 960, 540, 1080), (1.25, 960, 540, 1880), (3.4, 960, 540, 1840)], t)
def s_petal(t):
    fr = clip("petal", t * 59.5, [(0, 960, 300, 1080), (.7, 960, 280, 980), (2.2, 980, 520, 1840), (3.1, 960, 540, 1600), (6.2, 960, 540, 1380)], t, t < 3.0)
    cap(fr, "live", t, .35, 2.5); cap(fr, "one", t, 2.8, 5.8); return fr
def s_kaleido(t):
    fr = clip("kaleido", t * 60, [(0, 960, 540, 1900), (4.2, 960, 540, 1240)], t); cap(fr, "mirror", t, .4, 3.8, True); return fr
def s_along(t):
    fr = clip("along", 36 + min(t, 2.6) * 17 + max(0, t - 2.6) * 52, [(0, 960, 540, 1880), (4.4, 960, 540, 1780)], t); cap(fr, "along", t, .4, 3.8); return fr
def s_generate(t): return clip(tx("t_generate"), t * 60, [(0, 960, 540, 1420 if LG == "es" else 1700), (3.2, 960, 540, 1240 if LG == "es" else 1580)], t)
# Sobre dibujos muy finos la cámara no barre: cambia de encuadre con un corte
# (un barrido haría parpadear cada punto varias veces por segundo).
def cuts(t, shots, fn, tr="up", d=.35, at=(1700, 300)):
    """shots: [(inicio, …)…]; fn(q, *resto) pinta el encuadre q segundos después."""
    i = max(k for k, x in enumerate(shots) if t >= x[0]); fr = fn(t - shots[i][0], *shots[i][1:])
    if i and t - shots[i][0] < d: fr = reveal(fn(t - shots[i - 1][0], *shots[i - 1][1:]), fr, (t - shots[i][0] + 1 / FPS) / d, tr[i % len(tr)] if isinstance(tr, (list, tuple)) else tr, at)
    return fr
def s_label(t):
    fr = cuts(t, [(0, 420, 390, 850, -30), (2.5, 960, 540, 1880, 20)], lambda q, cx, cy, w, dw: clip(tx("label"), t * 61, [(0, cx, cy, w), (3, cx, cy, w + dw)], q), "circle", .6, (960, 500))
    cap(fr, "brand", t, .35, 2.4); return fr
def s_flow(t):
    sc = tx("flow"); view = lambda q, cx, cy, w, dw: clip(sc, t * 57, [(0, cx, cy, w), (4, cx, cy, w + dw)], q, True)
    fr = cuts(t, [(0, 1390, 400, 1090, -40), (5.0, 1035, 545, 1770, -30)], view, "circle", .5)
    k = marks(sc)[0].get("paleta", 250) / 57; cap(fr, "drag", t, .5, k - .1, True); cap(fr, "pal", t, k + .3, 6.8); return fr
def s_wall(t):
    view = lambda q, cx, cy, w: clip("wall", t * 60, [(0, cx, cy, w), (4, cx, cy, w * .985)], q)
    fr = cuts(t, [(0, 480, 280, 960), (1.5, 1440, 280, 960), (3.0, 480, 800, 960), (4.5, 1440, 800, 960), (6.0, 960, 540, 1910)], view, ["up", "left", "up", "left", "circle"], .4)
    cap(fr, "gens", t, .4, 4.2, top=True); cap(fr, "noai", t, 5.0, 7.8, top=True); return fr
HALF = [(1.0, 2), (1.75, 70), (2.25, 130), (2.75, 279)]   # el punto se afina a golpes, no de continuo
def s_bust(t):
    keys = [(0, 960, 520, 1400), (4.2, 960, 510, 1360)]; fr = cam(M.load(f"{SRC}/bust/foto.png"), *path(keys, t))[0]
    def half(i):
        b = clip("bust", i, keys, t); cx, _, w = path(keys, t); x = [int((q - cx) * W / w + W / 2) for q in (1480, 1625)]
        z = [int((q - cx) * W / w + W / 2) for q in (290, 400)]; blue = b.getpixel((W - 4, 4)); b.paste(blue, (x[0], 0, x[1], H)); b.paste(blue, (max(z[0], 0), 0, z[1], H)); return b   # sin puntos sueltos en el borde de la foto
    for k, (a, i) in enumerate(HALF):
        if t < a or k + 1 < len(HALF) and t > HALF[k + 1][0] + .3: continue
        q = (t - a) / (.7 if k == 0 else .22); b = half(i); fr = (reveal(fr, b, q, "left") if k == 0 else Image.blend(fr, b, io(q))) if q < 1 else b
    cap(fr, "half", t, .3, 3.8, True); return fr
def s_smooth(t):
    i = t * 62; fr = clip(tx("t_smooth"), i, [(0, 960, 540, 1500), (.5, 960, 540, 1480), (3.4, 960, 540, 1380)], t)
    cap(fr, "", t, .2, 2.8, text=L["nodes"].format(num(nodes_at(tx("t_smooth"), i)))); return fr
def s_line(t):
    i = t * 60; fr = clip("line", i, [(0, 1000, 540, 1700), (2.3, 990, 540, 1760), (4.2, 960, 540, 1900), (6.2, 960, 540, 1840)], t)
    cap(fr, "", t, .1, 2.4, True, L["nodes"].format(num(nodes_at("line", min(i, 149))))); cap(fr, "offset", t, 2.8, 5.8, top=True); return fr
def s_trim(t):
    fr = clip("trim", t * 59, [(0, 960, 540, 1500), (2.8, 960, 540, 1620), (5.2, 960, 540, 1360)], t, t < 3.4); cap(fr, "trim", t, .3, 2.5, True); cap(fr, "logo", t, 3.1, 4.8, True); return fr
def s_tfill(t): return clip(tx("t_fill"), t * 64, [(0, 960, 540, 1500), (3.7, 960, 540, 1440)], t, t < 2.75)
def s_fill(t):
    m = marks("fill")[0]; r = 62.5; fr = clip("fill", t * r, [(0, 1120, 520, 1500), (5.0, 960, 540, 1900), (8.7, 960, 540, 1880)], t, t * r < m["todo"])
    a, b = m["arrastre"] / r, m["sigue"] / r
    cap(fr, "click", t, .15, a); cap(fr, "sweep", t, a + .3, b - .5); cap(fr, "follow", t, b, 8.3); return fr
def s_blend(t):
    fr = clip(tx("t_blend"), t * 60, [(0, 930, 570, 1500), (4.2, 960, 540, 1860)], t); cap(fr, "blend", t, .5, 3.8, True); return fr
def s_ribbon(t):
    fr = clip("ribbon", t * 62, [(0, 1420, 520, 1160), (1.6, 960, 540, 1900), (4.2, 960, 540, 1820)], t, True); cap(fr, "live500", t, .5, 3.8); return fr
def s_person(t):
    fr = clip(tx("person"), t * 60, [(0, 960, 540, 1800), (3.2, 960, 545, 1560)], t); cap(fr, "person", t, .4, 2.8, True); return fr
def s_trace(t):
    fr = clip("trace", t * 58, [(0, 860, 550, 1640), (1.6, 960, 545, 1900), (5.2, 960, 545, 1780)], t); cap(fr, "trace", t, .4, 4.8, True); return fr
def s_chair(t):
    k = min(int(t) - 1, 4); i = t * 38 if k < 0 else 40 + k * 64 + 14 + (t - 1 - k) * 6   # una tela por segundo, casi quieta
    fr = clip("chair", i, [(0, 990, 540, 1800), (6.2, 990, 530, 1640)], t); cap(fr, "chair", t, .5, 5.8); return fr
def s_langs(t):
    fr = clip("langs", t * 60, [(0, 1440, 330, 960), (2.5, 1440, 340, 960), (3.5, 960, 540, 1920), (4.2, 960, 540, 1920)], t); cap(fr, "langs", t, .2, 3.8); return fr

# ── mosaico: todas las obras vivas a la vez ─────────────────────────────────
GRID = [["kaleido", 60, 190], ["wall", 60, 300], ["ribbon", 0, 270], ["label", 60, 300], ["fill", 330, 520], ["trace", 100, 300], ["along", 100, 238], ["chair", 60, 350], ["line", 230, 355]]
def tile(sc, i, w):
    im = Image.open(f"{SRC}/{sc}/f{i:05d}.jpg"); im.draft("RGB", (max(w, 480), max(w * 9 // 16, 270))); return im.convert("RGB").resize((w, round(w * 9 / 16)), Image.LANCZOS if w < 1400 else Image.BICUBIC)
def s_mosaic(t):
    # la rejilla en unidades de casilla; la cámara sale de la casilla del centro
    k = .5 - .5 * math.cos(math.pi * clamp(t / 3.8)); z = 1.02 * (3.0 / 1.02) ** k; gap = .035
    fr = Image.new("RGB", (W, H), INK); cw = W / z
    for n, (sc, a, b) in enumerate(GRID):
        cx, cy = n % 3 - 1, n // 3 - 1; w = int(round(cw * (1 - gap))); x = W / 2 + cx * cw - w / 2; y = H / 2 + cy * cw * 9 / 16 - w * 9 / 32
        if x > W or y > H or x + w < 0 or y + w * 9 / 16 < 0: continue
        name = tx(sc) if sc == "label" else sc; m = b - a; j = int(t * 50 + (0 if n == 4 else n * 17)); j = a + m - abs(m - j % (2 * m))
        fr.paste(tile(name, min(j, M.count(name) - 1), w), (int(round(x)), int(round(y))))
    d = io((t - 3.7) / .8)
    if d > 0:
        fr = ImageEnhance.Brightness(fr).enhance(1 - .74 * d)
        for i, s in enumerate(L["made"]): words(fr, s, 960, 372 + i * 158, 150, CREAM if i == 0 else CORAL, t - 3.9 - i * .35, center=True)
    return fr

@functools.lru_cache(1)
def mark_img():
    a = Image.open(os.path.expanduser("~/.cache/vectopen_promo032/logo.png")).convert("RGBA"); m = Image.new("RGBA", a.size, (*CREAM, 0)); m.putalpha(a.getchannel("A")); return m.crop(m.getbbox())
def s_end(t):
    fr = clip("end", t * 60, [(0, 960, 540, 1300), (8, 960, 540, 1880)], t); fr = ImageEnhance.Brightness(fr).enhance(.30)
    g = mark_img(); k = out5(t / .7); h = int(220 * (.6 + .4 * k)); im = g.resize((int(g.width * h / g.height), h), Image.LANCZOS); im.putalpha(im.getchannel("A").point(lambda v: int(v * clamp(t / .25))))
    fr.paste(im, (960 - im.width // 2, 285 - h // 2), im)
    words(fr, "Vectopen 0.3.3", 960, 425, 170, CREAM, t - .25, center=True)
    words(fr, L["free"], 960, 660, 66, CORAL, t - 1.0, "SemiBold", -.01, .012, True)
    for s, y, d, z, c in ((L["plat"], 806, 1.75, 38, (206, 202, 216)), (URL, 884, 2.1, 44, CREAM)):
        a = out5((t - d) / .6); m = Image.new("L", (W, 80)); ImageDraw.Draw(m).text((960, 40), s, font=font("Medium", z), fill=int(255 * a), anchor="mm"); fr.paste(Image.new("RGB", m.size, c), (0, int(y - 40 + 18 * (1 - a))), m)
    f = clamp((t - 7.3) / .65); return Image.blend(fr, Image.new("RGB", (W, H)), f) if f > 0 else fr

MID = (960, 540)
def timeline():
    """(inicio, escena, transición de entrada, duración, centro)"""
    return [(0, s_open, None, 0, 0), (5, s_title, "circle", .55, MID), (8, s_repeat, "up", .45, 0), (11, s_petal, "circle", .5, MID), (17, s_kaleido, "circle", .5, MID), (21, s_along, "left", .45, 0), (25, s_label, "circle", .5, (400, 480)),
            (30, s_generate, "up", .45, 0), (33, s_flow, "circle", .5, MID), (40, s_wall, "left", .45, 0), (48, s_bust, "up", .45, 0),
            (52, s_smooth, "circle", .6, MID), (55, s_line, "left", .45, 0), (61, s_trim, "circle", .5, MID), (66, s_tfill, "up", .45, 0), (69.5, s_fill, "circle", .5, (1290, 430)),
            (78, s_blend, "circle", .5, MID), (82, s_ribbon, "left", .45, 0), (86, s_person, "circle", .5, MID), (89, s_trace, "left", .45, 0), (94, s_chair, "up", .45, 0), (100, s_langs, "circle", .5, MID),
            (104, s_mosaic, "circle", .5, MID), (112, s_end, "circle", .6, MID)]
TL = None
def frame(n):
    global TL
    TL = TL or timeline(); t = n / FPS; i = bisect.bisect_right([x[0] for x in TL], t + 1e-6) - 1; t0, fn, tr, d, at = TL[i]; fr = fn(t - t0)
    if tr and t - t0 < d: fr = reveal(TL[i - 1][1](t - TL[i - 1][0]), fr, (t - t0 + 1 / FPS) / d, tr, at)
    return fr
def raw(n): return frame(n).tobytes()

def bust_photo():
    """Foto original en el mismo sitio que el semitono, con el fondo alargado."""
    out = f"{SRC}/bust/foto.png"
    if os.path.exists(out): return
    import re, numpy as np
    x, y, w, h = [float(v) for v in re.findall(r"-?\d+\.?\d*", next(l for l in open(f"{SRC}/bust/log.txt", errors="ignore") if l.startswith("FOTO")))]
    # la página empieza en (100, 100); 1 unidad = 2 px de 4K, con el 1,2 % de más
    q = 2 * 1.012; im = Image.open(f"{SRC}/src/busto.jpg").convert("RGB").resize((round(w * q), round(h * q)), Image.LANCZOS)
    x0 = round(1920 + (x - 100 - 960) * q); y0 = round(1080 + (y - 100 - 540) * q); fr = Image.new("RGB", (3840, 2160)); fr.paste(im, (x0, y0)); a = np.asarray(fr).astype(np.float32).copy(); x1 = x0 + im.width
    pad = np.ones(81) / 81; col = lambda s: np.stack([np.convolve(np.pad(a[:, s, c].mean(1), 40, "edge"), pad, "valid") for c in range(3)], 1)
    l, r = col(slice(max(x0, 0) + 4, x0 + 60)), col(slice(x1 - 60, x1 - 4)); a[:, :x0 + 1] = l[:, None]; a[:, x1 - 1:] = r[:, None]; Image.fromarray(a.clip(0, 255).astype("uint8")).save(out)

def main():
    global L, LG
    LG = sys.argv[1]; L = TXT[LG]; M.L = L; out = sys.argv[2]; bust_photo()
    if "--stills" in sys.argv:
        ts = [float(x) for x in sys.argv[sys.argv.index("--stills") + 1].split(",")]
        with Pool(8) as p: ims = p.map(frame, [int(x * FPS) for x in ts])
        k = 4; sh = Image.new("RGB", (640 * k, 364 * math.ceil(len(ims) / k)), (255, 255, 255))
        for j, im in enumerate(ims): sh.paste(im.resize((636, 358), Image.LANCZOS), (640 * (j % k), 364 * (j // k)))
        sh.save(out, quality=92); return
    ff = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-i", f"{SRC}/music.wav",
        "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-vf", "scale=out_color_matrix=bt709:out_range=tv",
        "-af", "volume=-3.6dB,alimiter=limit=0.80:level=false", "-ar", "48000", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", "-t", str(DUR), out], stdin=subprocess.PIPE)
    with Pool(12) as p:
        for b in p.imap(raw, range(int(DUR * FPS)), chunksize=8): ff.stdin.write(b)
    ff.stdin.close(); sys.exit(ff.wait())
if __name__ == "__main__": main()
