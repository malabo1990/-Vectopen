#!/usr/bin/env python3
"""Vídeo promocional de Vectopen 0.2.5-beta con MOTION GRAPHICS.

Compone cada fotograma (Pillow + NumPy) y lo envía a ffmpeg:
  · fondo oscuro de marca con brillos que se desplazan,
  · la grabación de la app (test/e2e/promo_025_e2e.gd) dentro de una ventana
    flotante con esquinas redondeadas, sombra y un leve acercamiento,
  · capítulos numerados con títulos que entran palabra a palabra,
  · intro, cifras animadas (barras y contadores), comparativa, «se buscan
    desarrolladores» y cierre con la descarga.

  python3 tools/promo/make_promo_025.py <carpeta_fotogramas> [en|es] [carpeta_salida]
      [--formats 16x9,9x16] [--music pista.mp3] [--preview segundos]

La carpeta de fotogramas tiene f00000000.png… (Movie Maker de Godot) y
marks.txt («MARK escena fotograma»). Necesita ffmpeg con libx264.
"""
import math
import os
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONTS = os.path.join(ROOT, "assets", "fonts")
LOGO_SVG = os.path.join(ROOT, "icon", "logo", "logo_vectopen.svg")
_LOGO_HI = None
FPS = 30

# Paleta de marca
BG0 = (13, 11, 31)
BG1 = (29, 20, 80)
BG2 = (52, 26, 94)
VIOLET = (122, 108, 255)
VIOLET_D = (90, 75, 218)
CORAL = (255, 107, 107)
AMBER = (255, 181, 71)
TEAL = (32, 197, 181)
WHITE = (255, 255, 255)
MUTED = (182, 178, 214)
DIM = (120, 115, 160)

URL = "malabo1990.github.io/vectopen-web"
VERSION = "0.3.0"

# Zona de la grabación (1920×1080) a la que se acerca la «cámara» en cada
# capítulo; None = la app entera.
FOCUS = {
    "mannequin": (960, 520, 1480),
    "shapes3d": (960, 520, 1520),
    "width_tool": (960, 520, 1520),
    "blend": (960, 520, 1520),
    "vertical_text": (960, 520, 1520),
    "modos": None,
}

V_FOCUS = {
    "mannequin": (960, 520, 1180),
    "shapes3d": (960, 520, 1320),
    "width_tool": (960, 520, 1320),
    "blend": (960, 520, 1320),
    "vertical_text": (960, 520, 1320),
    "modos": (960, 540, 1920),
}

SCENES = [
    ("mannequin", 1.15),
    ("shapes3d", 1.15),
    ("width_tool", 1.1),
    ("blend", 1.15),
    ("vertical_text", 1.0),
    ("modos", 1.0),
]

TEXT = {
    "en": {
        "intro_kicker": "WHAT'S NEW",
        "intro_tag": "No more beta · 3D · Width Tool · Calmer UI",
        "hook_h": "3D for graphic design",
        "hook_time": "Time",
        "hook_mem": "Memory",
        "mannequin": ("Pose a 3D mannequin on the canvas", "Two-bone IK · X / Y / Z joint rings · Orbit like Blender"),
        "shapes3d": ("3D shapes, patterns & silhouette shadows", "8 basic shapes · Triplanar patterns · Drop shadow follows the model"),
        "width_tool": ("Variable stroke width (Shift+W)", "Sculpt strokes directly on paths, shapes & brush lines"),
        "blend": ("Rebuilt Blend with OKLab color", "Smooth corner pairing · Vibrant transitions · Live editing"),
        "vertical_text": ("Vertical CJK text & spell checker", "Top-to-bottom columns · Hunspell per language · SVG & PDF"),
        "modos": ("Three calmer interfaces, one document", "Modern (Figma-style) · Pro (Affinity-style) · Smart"),
        "cmp_h": "0.2.5-beta → 0.3.0",
        "cmp": ["On-canvas 3D mannequin with two-bone IK", "8 basic 3D shapes, patterns & silhouette FX",
                "Width tool (Shift+W) for variable strokes", "Rebuilt OKLab Blend (even 3D mannequins)",
                "Vertical Japanese / Chinese / Korean text", "Spell checker with Hunspell dictionaries",
                "13× faster 3D · 0 light-theme contrast bugs"],
        "help_h": "Built in the open",
        "help_mac": ("macOS developer", "Test on real Macs · signing & notarization"),
        "help_ios": ("iOS / iPadOS developer", "Export for iPad & iPhone · Apple Pencil"),
        "help_sp": "Sponsor on GitHub",
        "end_cta": "Download it free",
        "end_platforms": "Windows · macOS · Linux · Android",
        "end_foot": "Free & open source · MIT",
    },
    "es": {
        "intro_kicker": "NOVEDADES",
        "intro_tag": "Sin etiqueta beta · 3D · Ancho de trazo · Interfaz más limpia",
        "hook_h": "3D para diseño gráfico",
        "hook_time": "Tiempo",
        "hook_mem": "Memoria",
        "mannequin": ("Posa un maniquí 3D en el lienzo", "IK de dos huesos · Anillos X / Y / Z · Órbita como Blender"),
        "shapes3d": ("Figuras 3D, patrones y sombras por silueta", "8 formas básicas · Patrones triplanares · Sombra fiel al modelo"),
        "width_tool": ("Ancho variable del trazo (Mayús+W)", "Esculpe grosores al vuelo en trazados, figuras y pinceles"),
        "blend": ("Fusión reconstruida en OKLab", "Emparejado limpio · Colores vibrantes · Edición en vivo"),
        "vertical_text": ("Texto vertical CJK y corrector ortográfico", "Columnas de arriba abajo · Diccionarios Hunspell · SVG y PDF"),
        "modos": ("Tres interfaces más limpias, un documento", "Modern (estilo Figma) · Pro (estilo Affinity) · Smart"),
        "cmp_h": "0.2.5-beta → 0.3.0",
        "cmp": ["Maniquí 3D posable en el lienzo con IK", "8 figuras 3D, patrones y efectos por silueta",
                "Herramienta Ancho de trazo (Mayús+W)", "Fusión reconstruida en OKLab (incluso 3D)",
                "Texto vertical japonés, chino y coreano", "Corrector ortográfico con Hunspell",
                "3D hasta 13× más rápido · 0 fallos en tema claro"],
        "help_h": "Hecho en comunidad",
        "help_mac": ("Desarrollador de macOS", "Probar en Mac reales · firma y notarización"),
        "help_ios": ("Desarrollador de iOS / iPadOS", "Exportar para iPad y iPhone · Apple Pencil"),
        "help_sp": "Apóyanos en GitHub Sponsors",
        "end_cta": "Descárgalo gratis",
        "end_platforms": "Windows · macOS · Linux · Android",
        "end_foot": "Libre y gratuito · MIT",
    },
}


# ── utilidades ───────────────────────────────────────────────────────────────
def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, f"Inter-{name}.ttf"), size)


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_out(t):
    t = clamp(t)
    return 1 - (1 - t) ** 3


def ease_in_out(t):
    t = clamp(t)
    return 4 * t * t * t if t < 0.5 else 1 - (-2 * t + 2) ** 3 / 2


def ease_back(t):
    t = clamp(t)
    c1, c3 = 1.70158, 2.70158
    return 1 + c3 * (t - 1) ** 3 + c1 * (t - 1) ** 2


def text_img(s, f, color=WHITE, tracking=0):
    """Texto como RGBA recortado (con interletrado opcional)."""
    if tracking == 0:
        # alto fijo por fuente (ascendente + descendente): todas las palabras
        # de una línea comparten la línea base aunque se dibujen por separado
        asc, desc = f.getmetrics()
        bbox = f.getbbox(s)
        w = bbox[2] - bbox[0] + 4
        im = Image.new("RGBA", (w, asc + desc), (0, 0, 0, 0))
        ImageDraw.Draw(im).text((-bbox[0] + 2, 0), s, font=f, fill=color + (255,))
        return im
    parts = [text_img(ch, f, color) if ch != " " else Image.new("RGBA", (int(f.size * 0.3), 1)) for ch in s]
    h = max(p.height for p in parts)
    w = sum(p.width for p in parts) + tracking * (len(parts) - 1)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    x = 0
    for p in parts:
        im.paste(p, (x, h - p.height), p)
        x += p.width + tracking
    return im


def put(frame, im, x, y, alpha=1.0, scale=1.0, anchor="lt"):
    """Pega `im` en `frame` (RGBA) con opacidad y escala; anchor lt/ct/cc/rt."""
    if alpha <= 0.003:
        return
    if scale != 1.0:
        w = max(1, int(im.width * scale))
        h = max(1, int(im.height * scale))
        im = im.resize((w, h), Image.BILINEAR)
    if alpha < 0.997:
        a = im.getchannel("A").point(lambda v: int(v * alpha))
        im = im.copy()
        im.putalpha(a)
    if anchor[0] == "c":
        x -= im.width / 2
    elif anchor[0] == "r":
        x -= im.width
    if anchor[1] == "c":
        y -= im.height / 2
    elif anchor[1] == "b":
        y -= im.height
    frame.alpha_composite(im, (int(round(x)), int(round(y))))


def rrect(w, h, r, fill, outline=None, width=1):
    im = Image.new("RGBA", (int(w), int(h)), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle((0, 0, int(w) - 1, int(h) - 1), r, fill=fill, outline=outline, width=width)
    return im


def pill(s, f, bg, fg=WHITE, padx=34, pady=16):
    t = text_img(s, f, fg)
    p = rrect(t.width + padx * 2, t.height + pady * 2, (t.height + pady * 2) // 2, bg + (255,))
    p.alpha_composite(t, (padx, pady))
    return p


def shadow(w, h, r, blur=40, opacity=150, spread=0):
    pad = blur * 3
    im = Image.new("RGBA", (int(w) + pad * 2, int(h) + pad * 2), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle((pad - spread, pad - spread + blur // 2, pad + w + spread, pad + h + spread + blur // 2),
                                         r, fill=(0, 0, 0, opacity))
    return im.filter(ImageFilter.GaussianBlur(blur)), pad


def logo_white(height, bird_only=False):
    """Logo en blanco, rasterizado desde el SVG en alta resolución."""
    global _LOGO_HI
    if _LOGO_HI is None:
        tmp = "/tmp/vectopen_logo_hi.png"
        subprocess.run(["magick", "-background", "none", "-density", "1600", LOGO_SVG, "-resize", "x1400", tmp], check=True)
        _LOGO_HI = Image.open(tmp).convert("RGBA")
    lg = _LOGO_HI
    if bird_only:
        lg = lg.crop((0, 0, lg.width, int(lg.height * 165 / 229)))
        bb = lg.getchannel("A").getbbox()
        lg = lg.crop(bb)
    lg = lg.resize((int(lg.width * height / lg.height), height), Image.LANCZOS)
    a = lg.getchannel("A")
    out = Image.new("RGBA", lg.size, WHITE + (0,))
    out.putalpha(a)
    return out


def check_icon(size, color):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((0, 0, size - 1, size - 1), fill=color + (255,))
    s = size
    d.line([(s * 0.28, s * 0.52), (s * 0.44, s * 0.68), (s * 0.73, s * 0.36)], fill=(255, 255, 255, 255),
           width=max(2, int(s * 0.11)), joint="curve")
    return im


# ── fondo con brillos ────────────────────────────────────────────────────────
class Background:
    def __init__(self, W, H):
        self.W, self.H = W, H
        y, x = np.mgrid[0:H, 0:W].astype(np.float32)
        t = (x / W * 0.55 + y / H * 0.45)
        base = np.zeros((H, W, 3), np.float32)
        for c in range(3):
            base[..., c] = np.interp(t, [0, 0.55, 1], [BG0[c], BG1[c], BG2[c]])
        self.base = base
        g = max(W, H)
        self.glow_v = self._glow(int(g * 0.9), VIOLET_D, 0.55)
        self.glow_c = self._glow(int(g * 0.7), CORAL, 0.28)
        vig = 1.0 - 0.35 * (((x - W / 2) / (W / 2)) ** 2 + ((y - H / 2) / (H / 2)) ** 2) / 2
        self.vig = np.clip(vig, 0.6, 1.0)[..., None]

    @staticmethod
    def _glow(size, col, strength):
        yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
        d = np.sqrt((xx - size / 2) ** 2 + (yy - size / 2) ** 2) / (size / 2)
        a = np.clip(1 - d, 0, 1) ** 2.2 * strength
        return a[..., None] * np.array(col, np.float32)[None, None, :], a[..., None]

    def frame(self, t):
        img = self.base.copy()
        W, H = self.W, self.H
        for (glow, a), (cx, cy) in [(self.glow_v, (W * (0.22 + 0.05 * math.sin(t * 0.35)), H * (0.25 + 0.06 * math.cos(t * 0.27)))),
                                    (self.glow_c, (W * (0.82 + 0.04 * math.cos(t * 0.3)), H * (0.8 + 0.05 * math.sin(t * 0.22))))]:
            s = glow.shape[0]
            x0, y0 = int(cx - s / 2), int(cy - s / 2)
            xs0, ys0 = max(0, x0), max(0, y0)
            xs1, ys1 = min(W, x0 + s), min(H, y0 + s)
            if xs1 <= xs0 or ys1 <= ys0:
                continue
            gx0, gy0 = xs0 - x0, ys0 - y0
            gsub = glow[gy0:gy0 + ys1 - ys0, gx0:gx0 + xs1 - xs0]
            asub = a[gy0:gy0 + ys1 - ys0, gx0:gx0 + xs1 - xs0]
            region = img[ys0:ys1, xs0:xs1]
            img[ys0:ys1, xs0:xs1] = region * (1 - asub) + gsub + region * 0  # brillo aditivo suave
        img *= self.vig
        return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB").convert("RGBA")


# ── grabación de la app ──────────────────────────────────────────────────────
class Footage:
    def __init__(self, folder):
        self.folder = folder
        self.marks = {}
        for line in open(os.path.join(folder, "marks.txt"), encoding="utf-8"):
            m = re.match(r"MARK (\w+) (\d+)", line)
            if m:
                self.marks[m.group(1)] = int(m.group(2))
        self._cache = {}

    def frame(self, idx):
        p = os.path.join(self.folder, f"f{idx:08d}.png")
        if not os.path.exists(p):
            return None
        return Image.open(p).convert("RGB")

    def scene_frames(self, name, speed):
        a, b = self.marks[name], self.marks[name + "_fin"]
        n = int((b - a) / speed)
        return [int(a + i * speed) for i in range(n)]


# ── secciones (cada una dibuja sobre el fotograma con t local) ───────────────
class Section:
    dur = 3.0

    def draw(self, fr, t, fmt):
        pass


class Intro(Section):
    def __init__(self, L, W, H):
        self.dur = 3.4
        v = H > W
        self.logo = logo_white(int(H * (0.1 if v else 0.17)), bird_only=True)
        self.word = text_img("Vectopen", font("Black", int(H * (0.06 if v else 0.11))), WHITE)
        self.ver = pill(VERSION, font("Bold", int(H * (0.022 if v else 0.032))), CORAL, padx=26, pady=12)
        self.kick = text_img(L["intro_kicker"], font("Bold", int(H * (0.017 if v else 0.026))), MUTED, tracking=8)
        f = font("Medium", int(H * (0.024 if v else 0.036)))
        self.words = [text_img(w, f, WHITE) for w in L["intro_tag"].split(" ")]
        self.space = int(f.size * 0.32)

    def draw(self, fr, t, fmt):
        W, H = fr.size
        cx, cy = W / 2, H * 0.42
        e = ease_back(t / 0.9)
        put(fr, self.logo, cx, cy - self.word.height * 0.55, alpha=ease_out(t / 0.6), scale=0.82 + 0.18 * e, anchor="cb")
        put(fr, self.kick, cx, cy - self.word.height * 0.55 - self.logo.height - 30, alpha=ease_out((t - 0.5) / 0.5), anchor="cb")
        a = ease_out((t - 0.35) / 0.6)
        put(fr, self.word, cx, cy + 30 * (1 - a), alpha=a, anchor="ct")
        a2 = ease_out((t - 0.75) / 0.5)
        put(fr, self.ver, cx, cy + self.word.height + 40 + 20 * (1 - a2), alpha=a2, scale=0.9 + 0.1 * ease_back((t - 0.75) / 0.5), anchor="ct")
        # lema palabra a palabra
        total = sum(w.width for w in self.words) + self.space * (len(self.words) - 1)
        x = cx - total / 2
        y = cy + self.word.height + 40 + self.ver.height + 46
        for i, w in enumerate(self.words):
            ai = ease_out((t - 1.15 - i * 0.12) / 0.45)
            put(fr, w, x, y + 18 * (1 - ai), alpha=ai)
            x += w.width + self.space


class Hook(Section):
    """Cifras: barras y contadores 0.2.4 frente a 0.2.5."""

    def __init__(self, L, W, H):
        self.dur = 4.6
        v = H > W
        s = H if not v else W * 1.1
        hs = int(s * 0.062)
        fh = font("Black", hs)
        while fh.getlength(L["hook_h"]) > W * (0.84 if v else 0.76) and hs > 20:
            hs -= 2
            fh = font("Black", hs)
        self.h = text_img(L["hook_h"], fh, WHITE)
        self.lab_t = text_img(L["hook_time"], font("SemiBold", int(s * 0.03)), MUTED)
        self.lab_m = text_img(L["hook_mem"], font("SemiBold", int(s * 0.03)), MUTED)
        self.v4 = text_img("0.2.4", font("Bold", int(s * 0.028)), DIM)
        self.v5 = text_img("0.2.5", font("Bold", int(s * 0.028)), WHITE)
        self.fnum = font("Black", int(s * 0.05))
        self.s = s

    def bar_row(self, fr, x, y, w, label, t, vals, unit, dec):
        s = self.s
        put(fr, label, x, y, alpha=ease_out(t / 0.4))
        y += label.height + s * 0.02
        bh = int(s * 0.05)
        for k, (vlab, val, col, frac) in enumerate(vals):
            a = ease_out((t - 0.2 - k * 0.25) / 0.4)
            put(fr, vlab, x, y + bh / 2, alpha=a, anchor="lc")
            bx = x + s * 0.11
            grow = ease_in_out((t - 0.3 - k * 0.25) / 1.0)
            bw = max(2, int((w - s * 0.11 - s * 0.22) * frac * grow))
            put(fr, rrect(w - s * 0.11 - s * 0.22, bh, bh // 2, (255, 255, 255, 18)), bx, y, alpha=a)
            put(fr, rrect(bw, bh, bh // 2, col + (255,)), bx, y, alpha=a)
            num = val * grow
            txt = (f"{num:.{dec}f}".replace(".", ",") if self.lang == "es" else f"{num:.{dec}f}") + unit
            put(fr, text_img(txt, self.fnum, WHITE if k == 1 else MUTED), bx + bw + s * 0.025, y + bh / 2, alpha=a, anchor="lc")
            y += bh + s * 0.025
        return y

    def draw(self, fr, t, fmt):
        W, H = fr.size
        v = H > W
        x = W * (0.12 if not v else 0.08)
        w = W * (0.76 if not v else 0.84)
        y = H * (0.16 if not v else 0.24)
        a = ease_out(t / 0.5)
        put(fr, self.h, x, y + 24 * (1 - a), alpha=a)
        put(fr, rrect(int(self.s * 0.09), int(self.s * 0.008), 4, CORAL + (255,)), x, y + self.h.height + self.s * 0.02,
            alpha=a, scale=1.0)
        y += self.h.height + self.s * 0.07
        y = self.bar_row(fr, x, y, w, self.lab_t, t - 0.4,
                         [(self.v4, 71.0, CORAL, 1.0), (self.v5, 5.6, VIOLET, 5.6 / 71)], " s", 1)
        y += self.s * 0.04
        self.bar_row(fr, x, y, w, self.lab_m, t - 1.4,
                     [(self.v4, 20.7, CORAL, 1.0), (self.v5, 2.1, VIOLET, 2.1 / 20.7)], " GB", 1)


class Chapter(Section):
    def __init__(self, L, W, H, idx, name, frames, foot):
        self.frames = frames
        self.focus = FOCUS.get(name)
        self.dur = len(frames) / FPS
        self.foot = foot
        v = H > W
        title, sub = L[name]
        s = H if not v else W
        self.num = text_img(f"{idx:02d}", font("Black", int(s * (0.05 if not v else 0.075))), CORAL)
        ft = font("Black", int(s * (0.05 if not v else 0.07)))
        self.twords = [text_img(w, ft, WHITE) for w in title.split(" ")]
        self.tspace = int(ft.size * 0.28)
        self.sub = text_img(sub, font("Medium", int(s * (0.026 if not v else 0.038))), MUTED)
        if v:
            # el título puede no caber en una línea: partir en dos
            self.lines = self._wrap(self.twords, W * 0.84)
            self.brand = logo_white(int(W * 0.05), bird_only=True)
            self.url = text_img(URL, font("SemiBold", int(W * 0.03)), MUTED)
        else:
            self.lines = [self.twords]
        # ventana
        self.v = v
        self.win_w = int(W * (0.74 if not v else 0.84))
        if v:
            vcx, vcy, vw = V_FOCUS.get(name, (960, 540, 1920))
            vh = min(1080.0, vw * 5 / 4)
            self.vbox = (min(max(0, vcx - vw / 2), 1920 - vw), min(max(0, vcy - vh / 2), 1080 - vh), vw, vh)
            self.win_h = int(self.win_w * vh / vw)
        else:
            self.win_h = int(self.win_w * 9 / 16)
        self.radius = int(self.win_w * 0.014)
        self.shadow, self.spad = shadow(self.win_w, self.win_h, self.radius, blur=int(self.win_w * 0.03), opacity=170)
        self.mask = Image.new("L", (self.win_w, self.win_h), 0)
        ImageDraw.Draw(self.mask).rounded_rectangle((0, 0, self.win_w - 1, self.win_h - 1), self.radius, fill=255)
        self.border = rrect(self.win_w, self.win_h, self.radius, (0, 0, 0, 0), outline=(255, 255, 255, 46), width=2)

    def _wrap(self, words, maxw):
        lines, cur, w = [], [], 0
        for wd in words:
            add = wd.width + (self.tspace if cur else 0)
            if cur and w + add > maxw:
                lines.append(cur)
                cur, w = [wd], wd.width
            else:
                cur.append(wd)
                w += add
        if cur:
            lines.append(cur)
        return lines

    def draw(self, fr, t, fmt):
        W, H = fr.size
        v = H > W
        D = self.dur
        out = clamp((t - (D - 0.35)) / 0.35)  # salida
        # ── texto ──
        x0 = W * 0.13 if not v else W * 0.08
        y0 = H * 0.055 if not v else H * 0.1
        a_num = ease_out(t / 0.4) * (1 - out)
        put(fr, self.num, x0 - 40 * (1 - ease_out(t / 0.4)), y0, alpha=a_num)
        tx = x0 + self.num.width + (W * 0.018 if not v else 0)
        ty = y0
        if v:
            tx, ty = x0, y0 + self.num.height + H * 0.01
        k = 0
        for li, line in enumerate(self.lines):
            x = tx
            for wd in line:
                a = ease_out((t - 0.12 - k * 0.07) / 0.4) * (1 - out)
                put(fr, wd, x, ty + 22 * (1 - a), alpha=a)
                x += wd.width + self.tspace
                k += 1
            ty += line[0].height * 1.05
        bar_w = int((W * 0.06 if not v else W * 0.12) * ease_out((t - 0.3) / 0.6))
        if bar_w > 2:
            put(fr, rrect(bar_w, 6, 3, CORAL + (255,)), tx if not v else x0, ty + 8, alpha=1 - out)
        put(fr, self.sub, tx if not v else x0, ty + 30, alpha=ease_out((t - 0.45) / 0.5) * (1 - out))
        # ── ventana con la grabación ──
        i = min(len(self.frames) - 1, int(t * FPS))
        src = self.foot.frame(self.frames[i])
        if src is None:
            return
        if self.v:
            x0, y0, cw, ch = self.vbox
            # acercamiento: de una zona 15 % mayor a la zona de interés
            z = ease_in_out((t - 0.3) / 1.4)
            k = 1.15 - 0.15 * z
            ccx, ccy = x0 + cw / 2, y0 + ch / 2
            w2, h2 = min(1920, cw * k), min(1080, ch * k)
            bx = min(max(0, ccx - w2 / 2), 1920 - w2)
            by = min(max(0, ccy - h2 / 2), 1080 - h2)
            src = src.crop((int(bx), int(by), int(bx + w2), int(by + h2)))
        elif self.focus:
            fcx, fcy, fw = self.focus
            fh = fw * 9 / 16
            fx0 = min(max(0, fcx - fw / 2), 1920 - fw)
            fy0 = min(max(0, fcy - fh / 2), 1080 - fh)
            z = ease_in_out((t - 0.5) / 1.3)
            box = (fx0 * z, fy0 * z, 1920 + (fx0 + fw - 1920) * z, 1080 + (fy0 + fh - 1080) * z)
            src = src.crop(tuple(int(round(v)) for v in box))
        ent = ease_out(t / 0.55)
        push = 1.0 + 0.035 * ease_in_out(t / D)
        sc = (0.94 + 0.06 * ent) * push * (1 - 0.04 * out)
        ww, wh = int(self.win_w * sc), int(self.win_h * sc)
        cx = W / 2 + (W * 0.03 if not v else 0)
        cy = (H * 0.6 if not v else H * 0.635) + 40 * (1 - ent)
        alpha = ent * (1 - out)
        sh = self.shadow.resize((int(self.shadow.width * sc), int(self.shadow.height * sc)), Image.BILINEAR)
        put(fr, sh, cx, cy, alpha=alpha, anchor="cc")
        win = src.resize((ww, wh), Image.BILINEAR).convert("RGBA")
        win.putalpha(self.mask.resize((ww, wh), Image.BILINEAR))
        win.alpha_composite(self.border.resize((ww, wh), Image.BILINEAR))
        put(fr, win, cx, cy, alpha=alpha, anchor="cc")
        if v:
            yb = H - H * 0.045
            total = self.brand.width + 18 + self.url.width
            put(fr, self.brand, W / 2 - total / 2, yb, alpha=ent * (1 - out), anchor="lb")
            put(fr, self.url, W / 2 - total / 2 + self.brand.width + 18, yb - 2, alpha=ent * (1 - out), anchor="lb")


class Compare(Section):
    def __init__(self, L, W, H):
        self.dur = 5.2
        v = H > W
        s = H if not v else W * 1.15
        self.h = text_img(L["cmp_h"], font("Black", int(s * 0.075)), WHITE)
        f = font("SemiBold", int(s * 0.034))
        self.rows = [text_img(r, f, WHITE) for r in L["cmp"]]
        self.chk = check_icon(int(s * 0.04), VIOLET_D)
        self.s = s

    def draw(self, fr, t, fmt):
        W, H = fr.size
        v = H > W
        s = self.s
        x = W * (0.2 if not v else 0.08)
        y = H * (0.12 if not v else 0.2)
        a = ease_out(t / 0.5)
        put(fr, self.h, x, y + 20 * (1 - a), alpha=a)
        y += self.h.height + s * 0.05
        for i, r in enumerate(self.rows):
            ai = ease_out((t - 0.45 - i * 0.16) / 0.4)
            cb = ease_back((t - 0.45 - i * 0.16) / 0.45)
            put(fr, self.chk, x + self.chk.width / 2, y + self.chk.height / 2, alpha=ai, scale=max(0.01, cb), anchor="cc")
            put(fr, r, x + self.chk.width + s * 0.025 + 30 * (1 - ai), y + self.chk.height / 2, alpha=ai, anchor="lc")
            y += self.chk.height + s * 0.026


class Help(Section):
    def __init__(self, L, W, H):
        self.dur = 4.4
        v = H > W
        s = H if not v else W * 1.1
        self.h = text_img(L["help_h"], font("Black", int(s * 0.07)), WHITE)
        self.cards = []
        cw = int(W * (0.33 if not v else 0.84))
        ch = int(s * 0.2)
        for (title, sub), col, glyph in [(L["help_mac"], VIOLET_D, "macOS"), (L["help_ios"], CORAL, "iOS")]:
            c = rrect(cw, ch, int(s * 0.025), (255, 255, 255, 16), outline=(255, 255, 255, 40), width=2)
            tag = pill(glyph, font("Bold", int(s * 0.022)), col, padx=18, pady=8)
            c.alpha_composite(tag, (int(s * 0.03), int(s * 0.03)))
            c.alpha_composite(text_img(title, font("Bold", int(s * 0.036)), WHITE), (int(s * 0.03), int(s * 0.03) + tag.height + int(s * 0.015)))
            c.alpha_composite(text_img(sub, font("Medium", int(s * 0.024)), MUTED), (int(s * 0.03), int(s * 0.03) + tag.height + int(s * 0.07)))
            self.cards.append(c)
        self.sp = pill("♥  " + L["help_sp"], font("Bold", int(s * 0.03)), (236, 72, 153), padx=34, pady=16)
        self.s = s

    def draw(self, fr, t, fmt):
        W, H = fr.size
        v = H > W
        s = self.s
        a = ease_out(t / 0.5)
        put(fr, self.h, W / 2, H * (0.16 if not v else 0.2) + 20 * (1 - a), alpha=a, anchor="ct")
        if not v:
            gap = W * 0.03
            total = self.cards[0].width * 2 + gap
            x = W / 2 - total / 2
            y = H * 0.38
            for i, c in enumerate(self.cards):
                ai = ease_out((t - 0.35 - i * 0.2) / 0.5)
                put(fr, c, x, y + 40 * (1 - ai), alpha=ai)
                x += c.width + gap
            ys = y + self.cards[0].height + H * 0.08
        else:
            y = H * 0.33
            for i, c in enumerate(self.cards):
                ai = ease_out((t - 0.35 - i * 0.2) / 0.5)
                put(fr, c, W / 2, y + 40 * (1 - ai), alpha=ai, anchor="ct")
                y += c.height + H * 0.025
            ys = y + H * 0.04
        ap = ease_out((t - 1.1) / 0.5)
        put(fr, self.sp, W / 2, ys, alpha=ap, scale=0.9 + 0.1 * ease_back((t - 1.1) / 0.5), anchor="ct")


class End(Section):
    def __init__(self, L, W, H):
        self.dur = 4.6
        v = H > W
        s = H if not v else W * 1.1
        self.logo = logo_white(int(s * 0.17))
        self.cta = text_img(L["end_cta"], font("Black", int(s * 0.085)), WHITE)
        self.plat = text_img(L["end_platforms"], font("SemiBold", int(s * 0.032)), MUTED)
        self.url = pill(URL, font("Bold", int(s * 0.034)), VIOLET_D, padx=40, pady=20)
        self.foot = text_img(f"{L['end_foot']} · v{VERSION}", font("Medium", int(s * 0.022)), DIM)
        self.s = s

    def draw(self, fr, t, fmt):
        W, H = fr.size
        s = self.s
        y = H * (0.18 if W > H else 0.26)
        a = ease_out(t / 0.6)
        put(fr, self.logo, W / 2, y, alpha=a, scale=0.85 + 0.15 * ease_back(t / 0.8), anchor="ct")
        y += self.logo.height + s * 0.05
        a2 = ease_out((t - 0.3) / 0.5)
        put(fr, self.cta, W / 2, y + 26 * (1 - a2), alpha=a2, anchor="ct")
        y += self.cta.height + s * 0.025
        put(fr, self.plat, W / 2, y, alpha=ease_out((t - 0.55) / 0.5), anchor="ct")
        y += self.plat.height + s * 0.05
        put(fr, self.url, W / 2, y, alpha=ease_out((t - 0.8) / 0.5), scale=0.9 + 0.1 * ease_back((t - 0.8) / 0.5), anchor="ct")
        put(fr, self.foot, W / 2, H - s * 0.06, alpha=ease_out((t - 1.1) / 0.6), anchor="cb")


# ── montaje ──────────────────────────────────────────────────────────────────
def build(foot, lang, fmt, out_path, music=None, preview=None, stills=None):
    W, H = (1920, 1080) if fmt == "16x9" else (1080, 1920)
    L = TEXT[lang]
    secs = [Intro(L, W, H)]
    for i, (name, speed) in enumerate(SCENES):
        secs.append(Chapter(L, W, H, i + 1, name, foot.scene_frames(name, speed), foot))
    secs += [Compare(L, W, H), End(L, W, H)]
    XF = 0.5  # solape entre secciones (salida + entrada)
    starts, t = [], 0.0
    for s in secs:
        starts.append(t)
        t += s.dur - XF
    total = t + XF
    if preview:
        total = min(total, preview)
    bg = Background(W, H)
    if stills:
        print("secciones:", [(type(s).__name__, round(st, 2), round(s.dur, 2)) for s, st in zip(secs, starts)])
    cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
           "-r", str(FPS), "-i", "-"]
    if music:
        cmd += ["-i", music, "-shortest", "-c:a", "aac", "-b:a", "192k",
                "-af", f"afade=t=in:d=1,afade=t=out:st={total - 2:.2f}:d=2"]
    cmd += ["-c:v", "libx264", "-crf", "17", "-preset", "slow", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out_path]
    times = [float(x) for x in stills.split(",")] if stills else None
    p = None if times else subprocess.Popen(cmd, stdin=subprocess.PIPE)
    n = len(times) if times else int(total * FPS)
    for fi in range(n):
        tt = times[fi] if times else fi / FPS
        fr = bg.frame(tt)
        # transición limpia: la parte que sale se desvanece en la primera mitad
        # del solape y la que entra aparece en la segunda, con su animación de
        # entrada empezando entonces (nunca se mezclan dos títulos)
        layers = []
        H2 = XF / 2
        for s, st in zip(secs, starts):
            lt = tt - st
            first, last = s is secs[0], s is secs[-1]
            if not (-0.001 <= lt <= s.dur):
                continue
            a = 1.0
            draw_t = lt
            if not first:
                if lt < H2:
                    continue
                a = ease_in_out((lt - H2) / H2)
                draw_t = lt - H2
            if not last:
                end = s.dur - H2
                if lt > end:
                    continue
                a = min(a, ease_in_out((end - lt) / H2))
            layers.append((s, draw_t, a))
        for s, lt, a in layers:
            if a >= 0.999:
                s.draw(fr, lt, fmt)
            else:
                lay = Image.new("RGBA", fr.size, (0, 0, 0, 0))
                s.draw(lay, lt, fmt)
                lay.putalpha(lay.getchannel("A").point(lambda v: int(v * a)))
                fr.alpha_composite(lay)
        if times:
            fr.convert("RGB").save(out_path.replace(".mp4", f"_t{tt:05.1f}.png"))
            continue
        p.stdin.write(fr.convert("RGB").tobytes())
        if fi % 150 == 0:
            print(f"  {fmt} {lang}: {fi}/{n}", flush=True)
    if p:
        p.stdin.close()
        p.wait()
    print(f"{out_path}  ({total:.1f} s)")


def main():
    argv = sys.argv[1:]
    opts = {}
    for k in ["--formats", "--music", "--preview", "--stills"]:
        if k in argv:
            i = argv.index(k)
            opts[k] = argv[i + 1]
            del argv[i:i + 2]
    folder = os.path.abspath(argv[0])
    lang = argv[1] if len(argv) > 1 else "en"
    out_dir = os.path.abspath(argv[2] if len(argv) > 2 else folder)
    os.makedirs(out_dir, exist_ok=True)
    foot = Footage(folder)
    fmts = opts.get("--formats", "16x9,9x16").split(",")
    for fmt in fmts:
        out = os.path.join(out_dir, f"vectopen_030_{lang}_{fmt}.mp4")
        build(foot, lang, fmt, out, opts.get("--music"), float(opts["--preview"]) if "--preview" in opts else None,
              opts.get("--stills"))


if __name__ == "__main__":
    main()
