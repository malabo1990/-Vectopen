#!/usr/bin/env python3
"""Montaje del vídeo 0.3.2 (48 s, 1080p60): obra a pantalla completa, cámara
que sigue la acción, cortes al pulso de la música y muy poco texto.

  python3 tools/promo/make_promo_032.py en|es salida.mp4 [--stills 1,5.5,...]

Usa ~/.cache/vectopen_promo032/<escena>/ (tools/promo/rec_032.sh) y music.wav
(tools/promo/music_032.py). Tiempos en segundos; 1 pulso = 0,5 s."""
import bisect, functools, math, os, subprocess, sys
from multiprocessing import get_context
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

Pool = get_context("fork").Pool   # los procesos heredan el idioma elegido
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.expanduser("~/.cache/vectopen_promo032")
W, H, FPS, DUR = 1920, 1080, 60, 48.0
INK, CREAM, CORAL, YEL = (11, 10, 16), (251, 246, 234), (255, 90, 54), (255, 211, 107)
VIO, SKY, GREEN = (90, 75, 255), (223, 228, 255), (31, 92, 80)
TXT = {
 "en": {"c1": ["Right-click."], "c2": ["Every detail."], "c3": ["Drag.", "It adapts."], "c4": ["500 clones."],
        "bend": "Text on any path", "tracks": "Still editable text", "drag": "Slide it along the curve", "ext": "Then blend it into 3D",
        "card": "Only the tools you need", "logo": "", "cap": "Drop caps", "tab": "Tab stops", "dots": "Dotted leaders",
        "gap": "Drag the gap", "size": "Resize. It reflows.", "clones": "3D blends, all of them",
        "free": "Free. Open source. Yours.", "plat": "Windows   macOS   Linux   Android preview"},
 "es": {"c1": ["Clic derecho."], "c2": ["Cada detalle."], "c3": ["Arrastra.", "Se adapta."], "c4": ["500 clones."],
        "bend": "Texto en cualquier trazado", "tracks": "Sigue siendo texto editable", "drag": "Deslízalo por la curva", "ext": "Y conviértelo en 3D",
        "card": "Solo lo que necesitas", "logo": "", "cap": "Letra capital", "tab": "Tabuladores", "dots": "Puntos de relleno",
        "gap": "Arrastra la separación", "size": "Cambia el tamaño. Se recoloca.", "clones": "Todos con fusión 3D",
        "free": "Libre. Código abierto. Tuyo.", "plat": "Windows   macOS   Linux   Android (previa)"}}
URL = "malabo1990.github.io/vectopen-web"
L = TXT["en"]
CLEAN = False   # sin rótulos: piezas sueltas para el proyecto de Blender

clamp = lambda x, a=0.0, b=1.0: max(a, min(b, x))
out5 = lambda t: 1 - (1 - clamp(t)) ** 5
def io(t):
    t = clamp(t)
    return 8 * t ** 4 if t < .5 else 1 - (-2 * t + 2) ** 4 / 2
def font(k, s):
    return _font(k, int(round(s)))
@functools.lru_cache(None)
def _font(k, s): return ImageFont.truetype(f"{ROOT}/assets/fonts/Inter-{k}.ttf", s)

@functools.lru_cache(6)
def load(path): return Image.open(path).convert("RGB")
@functools.lru_cache(None)
def count(sc): return len([f for f in os.listdir(f"{SRC}/{sc}") if f.startswith("f0")])
@functools.lru_cache(None)
def cursor_log(sc):
    d = {}
    for l in open(f"{SRC}/{sc}/marks.txt"):
        p = l.split()
        if p[0] == "CUR": d[int(p[1])] = (float(p[2]), float(p[3]), int(p[4]))
    return d

def cam(img, cx, cy, w, rot=0.0):
    """Recorte (en px de interfaz 1920×1080) → fotograma."""
    s = img.width / 1920; w = min(w, 1920); h = w * H / W
    cx = clamp(cx, w / 2, 1920 - w / 2); cy = clamp(cy, h / 2, 1080 - h / 2)
    b = ((cx - w / 2) * s, (cy - h / 2) * s, (cx + w / 2) * s, (cy + h / 2) * s)
    return img.resize((W, H), Image.LANCZOS if w * s < 2600 else Image.BICUBIC, box=b, reducing_gap=2.0), (cx, cy, w)

def path(keys, t):
    """keys: [(t, cx, cy, w)…] con entrada y salida suaves entre cada par."""
    if t <= keys[0][0]: return keys[0][1:]
    for a, b in zip(keys, keys[1:]):
        if t <= b[0]:
            k = io((t - a[0]) / (b[0] - a[0])); wa, wb = a[3], b[3]
            return (a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, wa * (wb / wa) ** k)
    return keys[-1][1:]

@functools.lru_cache(1)
def cursor_img():
    k = 4; pts = [(0, 0), (0, 41), (10, 32), (17, 48), (25, 44.5), (18, 29), (31, 28)]
    im = Image.new("RGBA", (52 * k, 68 * k)); d = ImageDraw.Draw(im); q = [((x + 6) * k, (y + 6) * k) for x, y in pts]
    sh = Image.new("RGBA", im.size); ImageDraw.Draw(sh).polygon([(x, y + 5 * k) for x, y in q], fill=(0, 0, 0, 120)); im = sh.filter(ImageFilter.GaussianBlur(3 * k)); d = ImageDraw.Draw(im)
    d.line(q + q[:2], fill=(255, 255, 255, 255), width=7 * k, joint="curve"); d.polygon(q, fill=(17, 17, 17, 255))
    return im.resize((52 * 3 // 2, 68 * 3 // 2), Image.LANCZOS)
def cursor(fr, sc, i, view):
    lg = cursor_log(sc)
    if i not in lg: return
    x, y, dn = lg[i]; cx, cy, w = view; k = W / w; px, py = (x - cx) * k + W / 2, (y - cy) * k + H / 2
    for j in range(24):   # onda del clic
        if lg.get(i - j, (0, 0, 0))[2] and not lg.get(i - j - 1, (0, 0, 1))[2]:
            r = 16 + 62 * out5(j / 24); a = int(210 * (1 - j / 24)); g = Image.new("RGBA", (340, 340))
            ImageDraw.Draw(g).ellipse((170 - 2 * r, 170 - 2 * r, 170 + 2 * r, 170 + 2 * r), outline=(*CORAL, a), width=10); g = g.resize((170, 170), Image.LANCZOS)
            fr.paste(g, (int(px - 85), int(py - 85)), g)
    c = cursor_img()
    if dn: c = c.resize((int(c.width * .9), int(c.height * .9)), Image.LANCZOS)
    fr.paste(c, (int(round(px - 9)), int(round(py - 9))), c)

def words(fr, s, x, y, size, col, t, kind="Black", track=-.03, stag=.022, center=False, t_out=None):
    """Letras que suben desde su línea, una tras otra."""
    f = font(kind, size); xs = []; cur = 0
    for i, ch in enumerate(s):
        xs.append(cur); cur = f.getlength(s[:i + 1]) + (i + 1) * track * size
    if center: x -= (cur - track * size) / 2
    asc, desc = f.getmetrics(); hh = asc + desc; lay = Image.new("L", (int(cur + size * .3), hh)); d = ImageDraw.Draw(lay)
    for i, ch in enumerate(s):
        k = out5((t - i * stag) / .55); dy = (1 - k) * hh * 1.05
        if t_out is not None: dy -= io((t_out - i * stag * .5) / .3) * hh * 1.05
        if abs(dy) < hh: d.text((xs[i] + size * .05, dy), ch, font=f, fill=255)
    fr.paste(Image.new("RGB", lay.size, col), (int(x - size * .05), int(y)), lay)

def caption(fr, s, t, dur, dark=False):
    """Rótulo pequeño abajo a la izquierda, sobre pastilla para que se lea siempre."""
    if not s or CLEAN: return
    f = font("SemiBold", 40); w = int(f.getlength(s)) + 72; k = out5(t / .45) * (1 - io((t - dur + .22) / .22))
    if k <= .01: return
    g = Image.new("RGBA", (w * 2, 168)); d = ImageDraw.Draw(g); d.rounded_rectangle((0, 0, w * 2 - 1, 167), 84, fill=(*(CREAM if dark else INK), 255)); g = g.resize((w, 84), Image.LANCZOS)
    ImageDraw.Draw(g).text((36, 42), s, font=f, fill=INK if dark else CREAM, anchor="lm"); g.putalpha(g.getchannel("A").point(lambda v: int(v * k)))
    fr.paste(g, (88, int(H - 164 + (1 - k) * 40)), g)

def reveal(a, b, t, mode, at=(960, 540)):
    """Paso de a → b. circle: círculo que crece; up/left: cortina."""
    k = io(t)
    if k >= 1: return b
    m = Image.new("L", (W // 2, H // 2)); d = ImageDraw.Draw(m)
    if mode == "circle":
        r = k * 1150 / 2 * 1.05; d.ellipse((at[0] / 2 - r, at[1] / 2 - r, at[0] / 2 + r, at[1] / 2 + r), fill=255)
    elif mode == "up": d.rectangle((0, H / 2 * (1 - k), W, H), fill=255)
    else: d.rectangle((W / 2 * (1 - k), 0, W, H), fill=255)
    return Image.composite(b, a, m.resize((W, H), Image.BICUBIC))

def clip(sc, i, keys, t, cur=True):
    i = int(clamp(i, 0, count(sc) - 1)); fr, v = cam(load(f"{SRC}/{sc}/f{i:05d}.jpg"), *path(keys, t))
    if cur: cursor(fr, sc, i, v)
    return fr
def still(name, keys, t): return cam(load(f"{SRC}/{name}.png"), *path(keys, t))[0]

# ── escenas: reciben el tiempo dentro de la escena ──────────────────────────
def s_words(t):
    base, _ = cam(load(f"{SRC}/bend/f00000.jpg"), *path([(0, 960, 520, 1660), (2.0, 960, 540, 1900)], t))
    fr = Image.new("RGB", (W, H), INK); v = path([(0, 960, 520, 1660), (2.0, 960, 540, 1900)], t); k = W / v[2]
    for n, (x0, x1) in enumerate(((180, 718), (718, 1140), (1140, 1790))):
        q = t - n * .5
        if q < 0: continue
        cy = clamp(v[1], v[2] * H / W / 2, 1080 - v[2] * H / W / 2); cx = clamp(v[0], v[2] / 2, 1920 - v[2] / 2); bx = [int((x - cx) * k + W / 2) for x in (x0, x1)]; by = [int((y - cy) * k + H / 2) for y in (400, 637)]
        bx = [int(clamp(b, 0, W)) for b in bx]; piece = base.crop((bx[0], by[0], bx[1], by[1])); dy = int((1 - out5(q / .4)) * (by[1] - by[0]))
        if dy < piece.height: fr.paste(piece.crop((0, 0, piece.width, piece.height - dy)), (bx[0], by[0] + dy))
    q = io((t - 1.35) / .5)   # la línea se dibuja
    if q > 0:
        cy = clamp(v[1], v[2] * H / W / 2, 1080 - v[2] * H / W / 2); y0, y1 = [int((y - cy) * k + H / 2) for y in (636, 650)]; a = int((120 - v[0]) * k + W / 2); b = int((1850 - v[0]) * k + W / 2); e = int(a + (b - a) * q)
        a = max(a, 0); e = min(e, W)
        if e > a: fr.paste(base.crop((a, y0, e, y1)), (a, y0))
    return fr
def s_bend(t):
    fr = clip("bend", 20 + t * 60, [(0, 960, 540, 1900), (2, 950, 530, 1850)], t, False); caption(fr, L["bend"], t - .35, 1.65, True); return fr
def s_tracks(t):
    fr = clip("tracks", t * 60 + 20, [(0, 900, 480, 1150), (2, 960, 540, 1880)], t, False); caption(fr, L["tracks"], t - .25, 1.75); return fr
def s_drag(t):
    fr = clip("vinyl", t * 60 + 3, [(0, 840, 395, 1080), (.95, 840, 400, 1010), (2.1, 960, 560, 1900), (4, 960, 540, 1800)], t); caption(fr, L["drag"], t - .3, 3.5, True); return fr
def s_ext(t):
    fr = clip("vinyl", 244 + t * 60, [(0, 960, 470, 1250), (2, 960, 540, 1880)], t, False); caption(fr, L["ext"], t - .1, 1.9, True); return fr
def s_logo(t):   # 4 s, 237 fotogramas
    fr = clip("logo", t * 59, [(0, 930, 480, 1750), (.5, 930, 480, 1750), (1.15, 1290, 520, 980), (2.85, 1300, 520, 940), (3.3, 830, 480, 1560), (4, 800, 480, 1400)], t); caption(fr, L["card"], t - 1.0, 1.9); return fr
def s_lockup(t):
    fr = Image.new("RGB", (W, H), (247, 241, 228)); src, _ = cam(load(f"{SRC}/logo/final.png"), 1150, 470, 1500 - 70 * out5(t / 1.0)); cut = 860   # la luna ya está; entra el nombre
    k = out5((t - .02) / .5); fr.paste(src); 
    if k < 1:
        g = Image.new("RGB", (W, H), (247, 241, 228)); m = Image.new("L", (W, H)); x = int(860 + (W - 860) * k); ImageDraw.Draw(m).rectangle((x, 0, W, H), fill=255); fr.paste(g, (0, 0), m)
    return fr
def s_cap(t):    # 2,5 s: 2, 3 y 4 líneas al pulso
    n = min(int(t / .5), 3); fr = still("menu/" + ("s0", "cap2", "cap3", "cap4")[n], [(0, 470, 500, 960), (1.6, 480, 510, 900), (2.5, 520, 520, 1000)], t); caption(fr, L["cap"], t - .45, 2.0); return fr
def s_tab(t):
    n = min(int(t / .5), 3); fr = still("menu/" + ("cap4", "tab_left", "tab_right", "tab_dots")[n], [(0, 1420, 625, 1220), (1.5, 1420, 625, 1180), (2.5, 960, 540, 1900)], t)
    caption(fr, L["dots"] if t >= 1.5 else L["tab"], t - (1.5 if t >= 1.5 else .1), 1.0 if t >= 1.5 else 1.4); return fr
def s_layout(t):   # 5 s, 298 fotogramas
    fr = clip("layout", t * 59.4, [(0, 1000, 560, 1500), (.6, 760, 520, 980), (1.55, 780, 530, 1000), (2.3, 960, 540, 1880), (5, 960, 540, 1880)], t)
    caption(fr, L["gap"] if t < 1.75 else L["size"], t - (.3 if t < 1.75 else 1.8), 1.4 if t < 1.75 else 3.0); return fr
def s_clones(t):
    i = t * 60; n = count("clones") - 1; i = n - abs(n - i % (2 * n)); fr = clip("clones", i, [(0, 960, 560, 420), (2.6, 960, 540, 1900), (3, 960, 540, 1900)], t, False); caption(fr, L["clones"], t - .5, 2.4, True); return fr
SHOTS = [("pack", (960, 470, 760), (960, 500, 820)), ("map", (1300, 540, 900), (1150, 540, 1000)), ("mobile", (945, 540, 1560), (945, 540, 1660)), ("pack", (960, 250, 520), (960, 270, 480)),
         ("mobile", (945, 330, 900), (945, 420, 960)), ("map", (960, 540, 1900), (900, 520, 1700)), ("type", (700, 620, 900), (760, 600, 1000)), ("type", (900, 560, 1900), (900, 560, 1750))]
def s_montage(t):
    n = min(int(t / .5), 7); q = t - n * .5; nm, a, b = SHOTS[n]; k = out5(q / .8); c = [x + (y - x) * k for x, y in zip(a, b)]; return cam(load(f"{SRC}/stills/{nm}.png"), *c)[0]
def s_app(t):
    keys = [(0, 960, 520, 560), (2.5, 960, 540, 1920), (5.6, 960, 535, 1700)]; fr = still("app/light", keys, t)
    return reveal(fr, still("app/dark", keys, t), (t - 2.9) / .8, "circle", (1480, 80)) if t > 2.9 else fr

def card(lines, bg, fg, size=250):
    def f(t):
        fr = Image.new("RGB", (W, H), bg); s = size
        while max(font("Black", s).getlength(x) - len(x) * .03 * s for x in lines) > 1640: s -= 6
        y = 540 - len(lines) * s * 1.02 / 2 - s * .1
        for i, x in enumerate(lines): words(fr, x, 960, y + i * s * 1.02, s, fg, t - i * .22, center=True)
        return fr
    return f
@functools.lru_cache(1)
def logo_mark():
    a = Image.open(f"{SRC}/logo.png").convert("RGBA"); m = Image.new("RGBA", a.size, (*CREAM, 0)); m.putalpha(a.getchannel("A")); return m.crop(m.getbbox())
def s_end(t):
    fr = Image.new("RGB", (W, H), INK); g = logo_mark(); k = out5(t / .7); h = int(230 * (.6 + .4 * k)); im = g.resize((int(g.width * h / g.height), h), Image.LANCZOS); im.putalpha(im.getchannel("A").point(lambda v: int(v * clamp(t / .25))))
    fr.paste(im, (960 - im.width // 2, 300 - h // 2), im)
    words(fr, "Vectopen 0.3.2", 960, 440, 170, CREAM, t - .25, center=True)
    words(fr, L["free"], 960, 672, 62, CORAL, t - .75, "SemiBold", -.01, .012, True)
    for s, y, d, z, c in ((L["plat"], 812, 1.25, 36, (178, 174, 190)), (URL, 884, 1.5, 40, CREAM)):
        a = out5((t - d) / .6); m = Image.new("L", (W, 80)); ImageDraw.Draw(m).text((960, 40), s, font=font("Medium", z), fill=int(255 * a), anchor="mm"); fr.paste(Image.new("RGB", m.size, c), (0, int(y - 40 + 18 * (1 - a))), m)
    f = clamp((t - 4.45) / .5); return Image.blend(fr, Image.new("RGB", (W, H)), f) if f > 0 else fr

def timeline():
    """(inicio, escena, transición de entrada, duración, centro)"""
    return [(0, s_words, None, 0, 0), (2, s_bend, None, 0, 0), (4, s_tracks, "up", .35, 0), (6, s_drag, "circle", .4, (960, 540)), (10, s_ext, None, 0, 0),
            (12, card(L["c1"], CORAL, INK), "left", .28, 0), (13, s_logo, "circle", .4, (960, 540)), (17, s_lockup, None, 0, 0),
            (18, card(L["c2"], GREEN, CREAM), "up", .28, 0), (19, s_cap, "circle", .4, (960, 540)), (21.5, s_tab, None, 0, 0),
            (24, card(L["c3"], VIO, CREAM), "left", .28, 0), (25, s_layout, "circle", .4, (960, 540)),
            (30, card(L["c4"], YEL, INK), "up", .28, 0), (31, s_clones, "circle", .3, (960, 540)), (34, s_montage, None, 0, 0), (38, s_app, None, 0, 0), (43, s_end, "circle", .45, (960, 540))]
TL = None
def frame(n):
    global TL
    TL = TL or timeline(); t = n / FPS; i = bisect.bisect_right([x[0] for x in TL], t + 1e-6) - 1; t0, fn, tr, d, at = TL[i]; fr = fn(t - t0)
    if tr and t - t0 < d: fr = reveal(TL[i - 1][1](t - TL[i - 1][0]), fr, (t - t0 + 1 / FPS) / d, tr, at)
    return fr
def raw(n): return frame(n).tobytes()

TAIL = .5   # cola de cada pieza, para las transiciones
def pieces():
    out = [("01_words", s_words, 2), ("02_bend", s_bend, 2), ("03_tracks", s_tracks, 2), ("04_vinyl_drag", s_drag, 4), ("05_vinyl_3d", s_ext, 2), ("07_logo", s_logo, 4), ("08_halfmoon", s_lockup, 1),
           ("10_dropcap", s_cap, 2.5), ("11_tabs", s_tab, 2.5), ("13_container", s_layout, 5), ("15_clones", s_clones, 3), ("17_app", s_app, 5)]
    def shot(n):   # la cola sigue el mismo movimiento
        nm, a, b = SHOTS[n]
        return lambda q: cam(load(f"{SRC}/stills/{nm}.png"), *[x + (y - x) * out5(q / .8) for x, y in zip(a, b)])[0]
    return out + [(f"16_{'abcdefgh'[n]}_{SHOTS[n][0]}", shot(n), .5) for n in range(8)]
def piece(job):
    k, folder = job; name, fn, d = pieces()[k]
    ff = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "fast", "-threads", "2", "-crf", "14", "-g", "15", "-bf", "0",
        "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-vf", "scale=out_color_matrix=bt709:out_range=tv", f"{folder}/{name}.mp4"], stdin=subprocess.PIPE)
    for n in range(int((d + TAIL) * FPS)): ff.stdin.write(fn(n / FPS).tobytes())
    ff.stdin.close(); return name, ff.wait()

def main():
    global L
    global CLEAN
    if sys.argv[1] == "clips":   # make_promo_032.py clips <carpeta>
        CLEAN = True
        with Pool(10) as p: print(p.map(piece, [(k, sys.argv[2]) for k in range(len(pieces()))], chunksize=1))
        return
    L = TXT[sys.argv[1]]; out = sys.argv[2]
    if "--stills" in sys.argv:
        ts = [float(x) for x in sys.argv[sys.argv.index("--stills") + 1].split(",")]
        with Pool(8) as p: ims = p.map(frame, [int(x * FPS) for x in ts])
        k = 4; sh = Image.new("RGB", (640 * k, 364 * math.ceil(len(ims) / k)), (255, 255, 255))
        for j, im in enumerate(ims): sh.paste(im.resize((636, 358)), (640 * (j % k), 364 * (j // k)))
        sh.save(out, quality=92); return
    ff = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-i", f"{SRC}/music.wav",
        "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-vf", "scale=out_color_matrix=bt709:out_range=tv",
        "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", "-shortest", out], stdin=subprocess.PIPE)
    with Pool(12) as p:
        for b in p.imap(raw, range(int(DUR * FPS)), chunksize=8): ff.stdin.write(b)
    ff.stdin.close(); sys.exit(ff.wait())
if __name__ == "__main__": main()
