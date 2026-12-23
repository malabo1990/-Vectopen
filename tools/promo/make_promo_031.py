#!/usr/bin/env python3
"""Vídeo de Vectopen 0.3.1: estilo EDITORIAL (distinto de los anteriores).

Papel claro y tinta negra con un único acento coral; tipografía grande que
entra con máscara línea a línea (Inter + Playfair Display cursiva); la
grabación real de la app (test/e2e/promo_031_e2e.gd) en un marco limpio con
zoom de cámara suave hacia la acción; cortinas de tinta entre capítulos;
barra de progreso y contador de capítulo.

  python3 tools/promo/make_promo_031.py <carpeta_fotogramas> [en|es] [salida.mp4]
      [--stills 2,9.5,...]   (fotogramas sueltos en PNG para revisar)

La carpeta tiene f00000000.png… (Movie Maker de Godot) y marks.txt.
"""
import math
import os
import re
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FONTS = os.path.join(ROOT, "assets", "fonts")
USER_FONTS = os.path.expanduser("~/.local/share/fonts/Fuentes_Diseno_Office")
LOGO_SVG = os.path.join(ROOT, "icon", "logo", "logo_vectopen.svg")
FPS = 30
W, H = 1920, 1080

PAPER = (243, 240, 232)
PAPER2 = (234, 230, 220)
INK = (18, 18, 18)
GREY = (110, 106, 98)
LINE = (208, 203, 192)
CORAL = (255, 90, 54)
WHITE = (255, 255, 255)

VERSION = "0.3.1"
URL = "malabo1990.github.io/vectopen-web"

TEXT = {
    "en": {
        "kicker": "VECTOPEN 0.3.1  —  WHAT'S NEW",
        "intro": ["Design that", "comes to your", "cursor."],
        "chapters": [
            ("TYPE", ["Thin to Black.", "One drag."], "Hold Shift and drag a side handle of the text box: the weight goes from Thin to Black, live."),
            ("RIGHT-CLICK", ["The settings", "come to you."], "Right-click anything: only the settings of what is under the cursor, right next to it."),
            ("3D TYPE", ["60 steps.", "Still smooth."], "Blend › 3D extrudes any title. 100 steps now run at 60 fps."),
            ("FILTERS", ["32 new", "filters."], "Oil paint, kaleidoscope, thermal, cartoon, twirl, old photo… sorted by family."),
            ("RULER", ["A ruler that", "stays quiet."], "The new minimal ruler shows only what matters: the cursor and the edges of your selection."),
            ("TABLET", ["Your pen,", "your feel."], "Pressure curve, pen buttons, eraser and a live test area. Wacom, Huion, XP-Pen, no vendor app."),
            ("REAL WORK", ["Made for", "real projects."], "Editorial spreads, mobile UI, packaging."),
            ("DARK THEME", ["Light or dark.", "Your call."], "Every panel, every tool."),
        ],
        "segs": {
            "type": "Type the title",
            "weight": "Shift + side handle  ·  weight 100 → 900",
            "q_fill": "Middle  ›  fill, size, opacity",
            "q_edge": "Edge  ›  only the stroke",
            "q_corner": "One corner  ›  only its radius",
            "q_star": "A star  ›  its points",
            "q_text": "Text  ›  typography",
            "q_page": "The page  ›  tools",
            "f_menu": "Filters  ›  new families",
            "f_oil_paint": "Oil paint",
            "f_kaleidoscope": "Kaleidoscope",
            "f_thermal": "Thermal",
            "f_cartoon": "Cartoon",
            "f_twirl": "Twirl",
            "f_old_photo": "Old photo",
            "ruler": "Move it  ›  the ruler follows",
            "settings": "Settings  ›  Rulers: Minimal, Modern, Classic",
            "tablet": "Settings  ›  Graphics tablet",
        },
        "out_title": "Vectopen 0.3.1",
        "out_tag": "Free. Open source. Yours.",
        "out_platforms": "Windows  ·  macOS  ·  Linux  ·  Android",
        "out_ask": "Tell me what you think  —  Telegram  ·  Reddit",
    },
    "es": {
        "kicker": "VECTOPEN 0.3.1  —  NOVEDADES",
        "intro": ["El diseño que", "viene a tu", "cursor."],
        "chapters": [
            ("TEXTO", ["De Thin a Black.", "Un arrastre."], "Mantén Mayús y arrastra un tirador lateral de la caja de texto: el peso pasa de Thin a Black, en vivo."),
            ("CLIC DERECHO", ["Los ajustes", "vienen a ti."], "Clic derecho en lo que sea: solo los ajustes de lo que hay bajo el cursor, junto a él."),
            ("TEXTO 3D", ["60 pasos.", "Sigue fluido."], "Fusión › 3D extruye cualquier título. 100 pasos van ya a 60 fps."),
            ("FILTROS", ["32 filtros", "nuevos."], "Óleo, caleidoscopio, térmico, cómic, remolino, foto antigua… ordenados por familias."),
            ("REGLA", ["Una regla", "que no molesta."], "La nueva regla minimalista solo muestra lo importante: el cursor y los bordes de lo seleccionado."),
            ("TABLETA", ["Tu lápiz,", "tu tacto."], "Curva de presión, botones del lápiz, goma y zona de prueba. Wacom, Huion, XP-Pen, sin el programa del fabricante."),
            ("TRABAJO REAL", ["Hecho para", "proyectos reales."], "Revistas, UI para móviles, packaging."),
            ("TEMA OSCURO", ["Claro u oscuro.", "Tú eliges."], "Cada panel, cada herramienta."),
        ],
        "segs": {
            "type": "Escribe el título",
            "weight": "Mayús + tirador lateral  ·  peso 100 → 900",
            "q_fill": "Centro  ›  relleno, tamaño, opacidad",
            "q_edge": "Borde  ›  solo el trazo",
            "q_corner": "Una esquina  ›  solo su radio",
            "q_star": "Una estrella  ›  sus puntas",
            "q_text": "Texto  ›  tipografía",
            "q_page": "La página  ›  herramientas",
            "f_menu": "Filtros  ›  familias nuevas",
            "f_oil_paint": "Óleo",
            "f_kaleidoscope": "Caleidoscopio",
            "f_thermal": "Térmico",
            "f_cartoon": "Cómic",
            "f_twirl": "Remolino",
            "f_old_photo": "Foto antigua",
            "ruler": "Muévelo  ›  la regla lo sigue",
            "settings": "Ajustes  ›  Regla: Minimalista, Moderna, Clásica",
            "tablet": "Ajustes  ›  Tableta gráfica",
        },
        "out_title": "Vectopen 0.3.1",
        "out_tag": "Libre. Código abierto. Tuyo.",
        "out_platforms": "Windows  ·  macOS  ·  Linux  ·  Android",
        "out_ask": "Cuéntame qué te parece  —  Telegram  ·  Reddit",
    },
}

# (marca inicio, marca fin, duración s, foco inicial (cx, cy, ancho), foco final,
#  pantalla completa, tramos [(marca, clave de rótulo, foco | None = FOCUS del guion)])
CHAPTERS = [
    ("text", "text_fin", 9.0, (960, 520, 1920), (640, 300, 1150), False,
     [("text", "type", None), ("shift_on", "weight", (700, 250, 1000))]),
    ("quick", "quick_fin", 19.0, (960, 520, 1920), (900, 520, 1300), False,
     [("q_fill", "q_fill", None), ("q_edge", "q_edge", None), ("q_corner", "q_corner", None),
      ("q_star", "q_star", None), ("q_text", "q_text", None), ("q_page", "q_page", None)]),
    ("type3d", "type3d_fin", 4.8, (960, 520, 1700), (930, 500, 1450), False, []),
    ("filters", "filters_fin", 9.0, (1500, 560, 1100), (950, 530, 1450), False,
     [("filters", "f_menu", (1450, 520, 1150)), ("f_oil_paint", "f_oil_paint", (950, 530, 1450)),
      ("f_kaleidoscope", "f_kaleidoscope", None), ("f_thermal", "f_thermal", None), ("f_cartoon", "f_cartoon", None),
      ("f_twirl", "f_twirl", None), ("f_old_photo", "f_old_photo", None)]),
    ("ruler", "settings_fin", 8.0, (960, 520, 1920), (1000, 300, 1300), False,
     [("ruler", "ruler", (1000, 300, 1300)), ("settings", "settings", (1120, 600, 1300))]),
    ("tablet", "tablet_fin", 9.0, (1120, 600, 1300), (1120, 700, 1150), False, [("tablet", "tablet", None)]),
    ("work", "work_fin", 7.4, (960, 540, 1920), (960, 540, 1760), True, []),
    ("dark", "dark_fin", 4.4, (960, 540, 1760), (960, 540, 1920), True, []),
]
INTRO = 3.8
OUTRO = 5.6
WIPE = 0.34


# ── utilidades ──────────────────────────────────────────────────────────────
_fc = {}


def F(kind, size):
    key = (kind, size)
    if key not in _fc:
        path = {
            "black": os.path.join(FONTS, "Inter-Black.ttf"),
            "xbold": os.path.join(FONTS, "Inter-ExtraBold.ttf"),
            "bold": os.path.join(FONTS, "Inter-Bold.ttf"),
            "semi": os.path.join(FONTS, "Inter-SemiBold.ttf"),
            "med": os.path.join(FONTS, "Inter-Medium.ttf"),
            "reg": os.path.join(FONTS, "Inter-Regular.ttf"),
            "serif_i": os.path.join(USER_FONTS, "PlayfairDisplay-700Italic.ttf"),
            "serif_ir": os.path.join(USER_FONTS, "PlayfairDisplay-400Italic.ttf"),
            "mono": "/usr/share/fonts/source-foundry-hack-fonts/Hack-Regular.ttf",
        }[kind]
        _fc[key] = ImageFont.truetype(path, size)
    return _fc[key]


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def expo_out(t):
    t = clamp(t)
    return 1.0 if t >= 1 else 1 - 2 ** (-10 * t)


def cubic_io(t):
    t = clamp(t)
    return 4 * t ** 3 if t < .5 else 1 - (-2 * t + 2) ** 3 / 2


def text_img(s, f, color, tracking=0):
    asc, desc = f.getmetrics()
    if tracking == 0:
        bb = f.getbbox(s)
        im = Image.new("RGBA", (bb[2] - bb[0] + 6, asc + desc), (0, 0, 0, 0))
        ImageDraw.Draw(im).text((-bb[0] + 3, 0), s, font=f, fill=color + (255,))
        return im
    widths = [f.getlength(ch) for ch in s]
    im = Image.new("RGBA", (int(sum(widths) + tracking * len(s)) + 6, asc + desc), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    x = 3
    for ch, w in zip(s, widths):
        d.text((x, 0), ch, font=f, fill=color + (255,))
        x += w + tracking
    return im


def with_alpha(im, a):
    if a >= .999:
        return im
    im = im.copy()
    im.putalpha(im.getchannel("A").point(lambda v: int(v * a)))
    return im


def paste(fr, im, x, y, a=1.0):
    if a <= .003:
        return
    fr.alpha_composite(with_alpha(im, a), (int(round(x)), int(round(y))))


def reveal(fr, im, x, y, t, rise=None):
    """Línea que sube desde detrás de una máscara (t: 0→1)."""
    if t <= 0:
        return
    rise = rise if rise is not None else im.height
    e = expo_out(t)
    dy = (1 - e) * rise
    # recorte: solo lo que queda dentro de la caja de la línea
    vis_h = im.height
    crop = im.crop((0, 0, im.width, int(max(0, vis_h - dy))))
    if crop.height <= 0:
        return
    fr.alpha_composite(crop, (int(x), int(y + dy)))


_logo = {}


def logo(height, color):
    key = (height, color)
    if key not in _logo:
        tmp = "/tmp/claude-1000/vectopen_logo_hi.png" if os.path.isdir("/tmp/claude-1000") else "/tmp/vectopen_logo_hi.png"
        if not os.path.exists(tmp):
            subprocess.run(["magick", "-background", "none", "-density", "1600", LOGO_SVG, "-resize", "x1400", tmp], check=True)
        lg = Image.open(tmp).convert("RGBA")
        lg = lg.crop(lg.getchannel("A").getbbox())
        lg = lg.resize((int(lg.width * height / lg.height), height), Image.LANCZOS)
        out = Image.new("RGBA", lg.size, color + (0,))
        out.putalpha(lg.getchannel("A"))
        _logo[key] = out
    return _logo[key]


def shadow_for(w, h, r, blur=34, op=70):
    pad = blur * 3
    im = Image.new("RGBA", (w + pad * 2, h + pad * 2), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle((pad, pad + blur // 2, pad + w, pad + h + blur // 2), r, fill=(30, 24, 10, op))
    return im.filter(ImageFilter.GaussianBlur(blur)), pad


def round_mask(w, h, r):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w - 1, h - 1), r, fill=255)
    return m


# ── grabación ───────────────────────────────────────────────────────────────
class Footage:
    def __init__(self, folder):
        self.folder = folder
        self.marks = {}
        self.focus = {}
        for line in open(os.path.join(folder, "marks.txt"), encoding="utf-8"):
            m = re.match(r"MARK (\S+) (\d+)", line)
            if m:
                self.marks[m.group(1)] = int(m.group(2))
            m = re.match(r"FOCUS (\S+) (-?\d+) (-?\d+) (-?\d+) (-?\d+)", line)
            if m:
                x0, y0, x1, y1 = (int(m.group(k)) for k in range(2, 6))
                w_ = max(x1 - x0 + 260, (y1 - y0 + 200) * W / H, 900)
                self.focus[m.group(1)] = ((x0 + x1) / 2, (y0 + y1) / 2, min(w_, 1920))
        self.last = max(int(n[1:9]) for n in os.listdir(folder) if n.startswith("f") and n.endswith(".png"))
        self._cache = {}

    def index(self, start, end, u):
        a, b = self.marks[start], self.marks[end]
        return min(self.last, int(round(a + (b - a) * clamp(u))))

    def frame_at(self, i):
        if i not in self._cache:
            if len(self._cache) > 6:
                self._cache.clear()
            self._cache[i] = Image.open(os.path.join(self.folder, f"f{i:08d}.png")).convert("RGB")
        return self._cache[i]


def view(src, focus, w_out, h_out):
    cx, cy, cw = focus
    ch = cw * h_out / w_out
    k = min(1.0, src.width / cw, src.height / ch)
    cw, ch = cw * k, ch * k
    cx = clamp(cx, cw / 2, src.width - cw / 2)
    cy = clamp(cy, ch / 2, src.height - ch / 2)
    box = (cx - cw / 2, cy - ch / 2, cx + cw / 2, cy + ch / 2)
    return src.resize((w_out, h_out), Image.LANCZOS, box=box)


def lerp_focus(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


# ── secciones ───────────────────────────────────────────────────────────────
def chrome(fr, L, idx, n, progress, dark=False):
    """Marca arriba, contador de capítulo y barra de progreso."""
    ink = WHITE if dark else INK
    paste(fr, logo(30, ink), 84, 54)
    paste(fr, text_img("VECTOPEN", F("bold", 17), ink, 4), 130, 58)
    if idx:
        c = text_img(f"{idx:02d} / {n:02d}", F("mono", 19), ink)
        paste(fr, c, W - 84 - c.width, 58)
    d = ImageDraw.Draw(fr)
    d.line((84, H - 54, W - 84, H - 54), fill=(LINE if not dark else (80, 80, 80)) + (255,), width=2)
    if progress > 0:
        d.line((84, H - 54, 84 + (W - 168) * clamp(progress), H - 54), fill=CORAL + (255,), width=2)


class Intro:
    dur = INTRO

    def __init__(self, L):
        self.L = L
        f = F("black", 150)
        self.lines = [text_img(s, f, INK) for s in L["intro"][:2]]
        self.last = text_img(L["intro"][2], F("serif_i", 170), CORAL)
        self.kick = text_img(L["kicker"], F("semi", 20), INK, 5)

    def draw(self, fr, t):
        x, y = 150, 300
        d = ImageDraw.Draw(fr)
        rl = expo_out(t / 0.9)
        d.line((x, y - 40, x + 120 * rl, y - 40), fill=CORAL + (255,), width=3)
        paste(fr, self.kick, x + 140, y - 52, clamp((t - 0.15) / 0.4))
        yy = y
        for i, im in enumerate(self.lines):
            reveal(fr, im, x - 6, yy, (t - 0.25 - i * 0.14) / 0.75)
            yy += 160
        reveal(fr, self.last, x - 4, yy - 26, (t - 0.25 - 2 * 0.14) / 0.75)
        # cursor dibujado que «llega» al punto final
        tc = expo_out((t - 1.25) / 0.9)
        if tc > 0:
            px = x + self.last.width + 30
            py = yy + 70
            sx, sy = px + 340 * (1 - tc), py + 160 * (1 - tc)
            cur = [(sx, sy), (sx, sy + 44), (sx + 12, sy + 33), (sx + 21, sy + 52), (sx + 29, sy + 48), (sx + 20, sy + 30), (sx + 35, sy + 30)]
            d.polygon(cur, fill=INK + (255,), outline=WHITE + (255,))
        chrome(fr, self.L, 0, 0, 0)


class Chapter:
    def __init__(self, L, foot, i, spec):
        self.L = L
        self.foot = foot
        self.i = i
        self.start, self.end, self.dur, self.f0, self.f1, self.full, segs = spec
        # tramos: (fotograma de inicio, rótulo, foco)
        self.segs = []
        for mk, key, foc in segs:
            if mk not in foot.marks:
                continue
            f = foc or foot.focus.get(mk) or self.f1
            self.segs.append((foot.marks[mk], L["segs"].get(key, ""), f))
        self.seg_img = {}
        label, title, desc = L["chapters"][i - 1]
        self.label = text_img(f"{i:02d}  —  {label}", F("semi", 20), CORAL, 4)
        size = 80 if not self.full else 64
        limit = 540 if not self.full else 680
        while max(F("xbold", size).getlength(s) for s in title) > limit:
            size -= 2
        self.tsize = size
        self.title = [text_img(s, F("xbold", size), INK) for s in title]
        self.desc = self._wrap(desc, F("reg", 27), 470 if not self.full else 640, GREY)
        self.win = (720, 214, 1116, 628) if not self.full else None

    @staticmethod
    def _wrap(s, f, width, color):
        words, lines, cur = s.split(), [], ""
        for w_ in words:
            test = (cur + " " + w_).strip()
            if f.getlength(test) > width and cur:
                lines.append(cur)
                cur = w_
            else:
                cur = test
        lines.append(cur)
        return [text_img(l_, f, color) for l_ in lines]

    def _seg(self, i):
        """Tramo actual: (índice, segundos desde su inicio en el vídeo)."""
        k = -1
        for j, (st, _, _) in enumerate(self.segs):
            if i >= st:
                k = j
        return k

    def _seg_time(self, k):
        a, b = self.foot.marks[self.start], self.foot.marks[self.end]
        return (self.segs[k][0] - a) / max(1, b - a) * self.dur

    def src(self, t):
        u = t / self.dur
        i = self.foot.index(self.start, self.end, u)
        focus = lerp_focus(self.f0, self.f1, cubic_io((t - 0.3) / 2.2))
        k = self._seg(i)
        if k >= 0:
            prev = focus if k == 0 else self.segs[k - 1][2]
            if k == 0:
                prev = lerp_focus(self.f0, self.f1, cubic_io((self._seg_time(0) - 0.3) / 2.2))
            focus = lerp_focus(prev, self.segs[k][2], cubic_io((t - self._seg_time(k)) / 0.9))
        return self.foot.frame_at(i), focus, k

    def _chip(self, fr, x, y, t):
        i = self.foot.index(self.start, self.end, t / self.dur)
        k = self._seg(i)
        if k < 0 or not self.segs[k][1]:
            return
        lab = self.segs[k][1]
        if lab not in self.seg_img:
            self.seg_img[lab] = text_img(lab, F("semi", 25), INK)
        im = self.seg_img[lab]
        e = expo_out((t - self._seg_time(k)) / 0.5)
        d = ImageDraw.Draw(fr)
        d.rectangle((x, y + 9 + (1 - e) * 10, x + 12, y + 21 + (1 - e) * 10), fill=CORAL + (int(255 * e),))
        paste(fr, im, x + 26, y + (1 - e) * 10, e)

    def draw(self, fr, t):
        img, focus, _k = self.src(t)
        if self.full:
            fr.paste(view(img, focus, W, H), (0, 0))
            # tarjeta de texto abajo a la izquierda
            e = expo_out((t - 0.2) / 0.7)
            cw = 760
            chh = 92 + len(self.title) * 76 + len(self.desc) * 38
            card = Image.new("RGBA", (cw, chh), PAPER + (255,))
            x0, y0 = 84, H - 110 - chh + (1 - e) * 40
            paste(fr, card, x0, y0, e)
            paste(fr, self.label, x0 + 40, y0 + 36, e)
            yy = y0 + 74
            for k, im in enumerate(self.title):
                reveal(fr, im, x0 + 36, yy, (t - 0.35 - k * 0.1) / 0.7)
                yy += 76
            for k, im in enumerate(self.desc):
                paste(fr, im, x0 + 40, yy + 4 + k * 38, clamp((t - 0.8) / 0.5))
            d = ImageDraw.Draw(fr)
            d.rectangle((84, H - 54 - 1, W - 84, H - 54 + 1), fill=(PAPER2 + (255,)))
            d.line((84, H - 54, 84 + (W - 168) * (t / self.dur), H - 54), fill=CORAL + (255,), width=3)
            c = text_img(f"{self.i:02d} / {len(CHAPTERS):02d}", F("mono", 19), WHITE)
            paste(fr, c, W - 84 - c.width, 58)
            return
        # columna de texto
        x = 120
        paste(fr, self.label, x, 300, clamp((t - 0.05) / 0.35))
        d = ImageDraw.Draw(fr)
        yy = 352
        for k, im in enumerate(self.title):
            reveal(fr, im, x - 4, yy, (t - 0.12 - k * 0.12) / 0.75)
            yy += int(self.tsize * 1.15)
        rl = expo_out((t - 0.5) / 0.8)
        d.line((x, yy + 26, x + 90 * rl, yy + 26), fill=INK + (255,), width=3)
        for k, im in enumerate(self.desc):
            paste(fr, im, x, yy + 56 + k * 40, clamp((t - 0.7 - k * 0.08) / 0.5))
        self._chip(fr, x, yy + 56 + len(self.desc) * 40 + 34, t)
        # ventana de la app
        wx, wy, ww, wh = self.win
        e = expo_out((t - 0.05) / 0.9)
        sc = 0.94 + 0.06 * e
        w2, h2 = int(ww * sc), int(wh * sc)
        x2 = wx + (ww - w2) / 2 + (1 - e) * 60
        y2 = wy + (wh - h2) / 2
        sh, pad = shadow_for(w2, h2, 18)
        paste(fr, sh, x2 - pad, y2 - pad, e)
        body = view(img, focus, w2, h2).convert("RGBA")
        body.putalpha(round_mask(w2, h2, 18))
        paste(fr, body, x2, y2, e)
        d.rounded_rectangle((x2, y2, x2 + w2, y2 + h2), 18, outline=(0, 0, 0, int(40 * e)), width=1)
        chrome(fr, self.L, self.i, len(CHAPTERS), t / self.dur)


class Outro:
    dur = OUTRO

    def __init__(self, L):
        self.L = L
        self.title = text_img(L["out_title"], F("black", 128), WHITE)
        self.tag = text_img(L["out_tag"], F("serif_i", 64), CORAL)
        self.plat = text_img(L["out_platforms"], F("med", 28), (200, 196, 188))
        self.url = text_img(URL, F("mono", 30), WHITE)
        self.ask = text_img(L["out_ask"], F("med", 26), (200, 196, 188))

    def draw(self, fr, t):
        fr.paste(INK + (255,), (0, 0, W, H))
        cx = W / 2
        lg = logo(120, WHITE)
        paste(fr, lg, cx - lg.width / 2, 200 - (1 - expo_out(t / 0.8)) * 30, clamp(t / 0.6))
        reveal(fr, self.title, cx - self.title.width / 2, 370, (t - 0.2) / 0.8)
        reveal(fr, self.tag, cx - self.tag.width / 2, 520, (t - 0.45) / 0.8)
        paste(fr, self.plat, cx - self.plat.width / 2, 650, clamp((t - 0.9) / 0.5))
        d = ImageDraw.Draw(fr)
        rl = expo_out((t - 1.1) / 0.8)
        d.line((cx - 260 * rl, 728, cx + 260 * rl, 728), fill=(70, 70, 70, 255), width=2)
        paste(fr, self.url, cx - self.url.width / 2, 760, clamp((t - 1.3) / 0.5))
        paste(fr, self.ask, cx - self.ask.width / 2, 830, clamp((t - 1.6) / 0.5))


def wipe(fr, t_in_cut):
    """Cortina de tinta: cubre de izquierda a derecha y destapa hacia la derecha."""
    if -WIPE < t_in_cut < 0:
        p = cubic_io((t_in_cut + WIPE) / WIPE)
        ImageDraw.Draw(fr).rectangle((0, 0, W * p, H), fill=INK + (255,))
    elif 0 <= t_in_cut < WIPE:
        p = cubic_io(t_in_cut / WIPE)
        ImageDraw.Draw(fr).rectangle((W * p, 0, W, H), fill=INK + (255,))


def build(folder, lang, out, stills=None):
    L = TEXT[lang]
    foot = Footage(folder)
    secs = [Intro(L)] + [Chapter(L, foot, i + 1, c) for i, c in enumerate(CHAPTERS)] + [Outro(L)]
    starts, t = [], 0.0
    for s in secs:
        starts.append(t)
        t += s.dur
    total = t
    cuts = starts[1:]
    times = [float(x) for x in stills.split(",")] if stills else None
    p = None
    if not times:
        p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                              "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-crf", "16",
                              "-preset", "slow", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out],
                             stdin=subprocess.PIPE)
    n = len(times) if times else int(total * FPS)
    for fi in range(n):
        tt = times[fi] if times else fi / FPS
        fr = Image.new("RGBA", (W, H), PAPER + (255,))
        k = max(i for i, st in enumerate(starts) if st <= tt + 1e-6)
        secs[k].draw(fr, tt - starts[k])
        for c in cuts:
            wipe(fr, tt - c)
        if times:
            fr.convert("RGB").save(out.replace(".mp4", f"_t{tt:05.1f}.png"))
            continue
        p.stdin.write(fr.convert("RGB").tobytes())
        if fi % 150 == 0:
            print(f"  {lang}: {fi}/{n}", flush=True)
    if p:
        p.stdin.close()
        p.wait()
    print(f"{out}  ({total:.1f} s)")


def main():
    args = sys.argv[1:]
    stills = None
    if "--stills" in args:
        i = args.index("--stills")
        stills = args[i + 1]
        del args[i:i + 2]
    folder = args[0]
    lang = args[1] if len(args) > 1 else "en"
    out = args[2] if len(args) > 2 else os.path.expanduser(f"~/Vídeos/Vectopen_0.3.1_{lang}.mp4")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    build(folder, lang, out, stills)


if __name__ == "__main__":
    main()
