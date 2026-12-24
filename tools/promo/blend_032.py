"""Proyecto editable del vídeo 0.3.2 en el editor de vídeo de Blender 5.
Dos escenas (Español / English) con las mismas piezas: vídeo, transiciones,
títulos, rótulos y música sueltos.
  blender -b --app-template Video_Editing --python tools/promo/blend_032.py -- <carpeta>
<carpeta> tiene media/ (make_promo_032.py clips), fonts/ y recibe el .blend."""
import importlib.util, math, os, sys
import bpy
D = os.path.abspath(sys.argv[sys.argv.index("--") + 1]); F = 60; HERE = os.path.dirname(os.path.abspath(__file__))
import ast
src = open(f"{HERE}/make_promo_032.py", encoding="utf-8").read()
TXT = next(ast.literal_eval(n.value) for n in ast.parse(src).body if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "TXT")
INK, CREAM, CORAL, YEL, VIO, GREEN = (11, 10, 16), (251, 246, 234), (255, 90, 54), (255, 211, 107), (90, 75, 255), (31, 92, 80)
rgb = lambda c: tuple(x / 255 for x in c)
fr = lambda t: int(round(t * F)) + 1
CH = {1: "Video A", 2: "Video B", 3: "Transitions", 4: "Titles 1", 5: "Titles 2", 6: "Captions", 7: "Logo", 8: "Music", 9: "Titles 3"}
FONTS = {k: bpy.data.fonts.load(f"{D}/fonts/Inter-{k}.ttf") for k in ("Black", "SemiBold", "Medium")}
for f in FONTS.values(): f.use_fake_user = True

def key(o, prop, pairs):
    for f, v in pairs:
        setattr(o, prop, v); o.keyframe_insert(prop, frame=f)

def build(sc, L):
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = 1920, 1080, 100
    sc.render.fps = F; sc.render.fps_base = 1; sc.frame_start = 1; sc.frame_end = 48 * F; sc.frame_current = 1
    sc.view_settings.view_transform = "Standard"; sc.view_settings.look = "None"; sc.sync_mode = "FRAME_DROP"
    im = sc.render.image_settings; im.media_type = "VIDEO"; im.file_format = "FFMPEG"; ff = sc.render.ffmpeg
    ff.format = "MPEG4"; ff.codec = "H264"; ff.constant_rate_factor = "HIGH"; ff.audio_codec = "AAC"; ff.audio_bitrate = 256
    sc.render.filepath = f"//Vectopen_0.3.2_{sc.name}_edit.mp4"
    se = sc.sequence_editor_create(); S = se.strips
    for s in list(S): S.remove(s)
    for i, n in CH.items(): se.channels[i].name = n
    def text(name, s, ch, t0, t1, size, col, x=.5, y=.5, font="Black", ax="CENTER"):
        t = S.new_effect(name=name, type="TEXT", channel=ch, frame_start=fr(t0), length=fr(t1) - fr(t0))
        t.text = s; t.font = FONTS[font]; t.font_size = size; t.color = (*rgb(col), 1); t.location = (x, y); t.anchor_x = ax; t.anchor_y = "CENTER"; t.alignment_x = ax; t.wrap_width = 0; t.use_shadow = False
        t.blend_type = "ALPHA_OVER"; return t
    def rise(t, t0, dy=-120, d=.4):   # sube y aparece
        key(t.transform, "offset_y", [(fr(t0), dy), (fr(t0 + d), 0)]); key(t, "blend_alpha", [(fr(t0), 0), (fr(t0 + d * .6), 1)])
    # (inicio, fin, pieza o color, transición, duración)
    base = [(0, 2, "01_words", None, 0), (2, 4, "02_bend", None, 0), (4, 6, "03_tracks", "up", .35), (6, 10, "04_vinyl_drag", "iris", .4), (10, 12, "05_vinyl_3d", None, 0), (12, 13, CORAL, "left", .28),
            (13, 17, "07_logo", "iris", .4), (17, 18, "08_halfmoon", None, 0), (18, 19, GREEN, "up", .28), (19, 21.5, "10_dropcap", "iris", .4), (21.5, 24, "11_tabs", None, 0), (24, 25, VIO, "left", .28), (25, 30, "13_container", "iris", .4),
            (30, 31, YEL, "up", .28), (31, 34, "15_clones", "iris", .3)]
    base += [(34 + i * .5, 34.5 + i * .5, n, None, 0) for i, n in enumerate(("16_a_pack", "16_b_map", "16_c_mobile", "16_d_pack", "16_e_mobile", "16_f_map", "16_g_type", "16_h_type"))]
    base += [(38, 43, "17_app", None, 0), (43, 48, INK, "iris", .45)]
    prev = None
    for i, (a, b, what, tr, d) in enumerate(base):
        tail = base[i + 1][4] if i + 1 < len(base) else 0; ch = 1 + i % 2; end = fr(b + tail)
        if isinstance(what, str):
            m = S.new_movie(name=what, filepath=f"{D}/media/{what}.mp4", channel=ch, frame_start=fr(a)); m.right_handle = end
        else:
            m = S.new_effect(name="Fondo", type="COLOR", channel=ch, frame_start=fr(a), length=end - fr(a)); m.color = rgb(what)
        if tr:
            w = S.new_effect(name="Transición", type="WIPE", channel=3, frame_start=fr(a), length=fr(a + d) - fr(a), input1=prev, input2=m)
            w.transition_type = "IRIS" if tr == "iris" else "SINGLE"; w.direction = WIPE[tr][0]; w.angle = WIPE[tr][1]; w.blur_width = 0.0
        sc.timeline_markers.new(m.name if isinstance(what, str) else "Título", frame=fr(a)); prev = m
    for t0, k, col in ((12, "c1", INK), (18, "c2", CREAM), (24, "c3", CREAM), (30, "c4", INK)):
        for j, s in enumerate(L[k]):
            two = len(L[k]) == 2; t = text(s, s, 4 + j, t0 + .1 + j * .22, t0 + 1, 236 if len(s) > 11 else 250, col, y=(.62 - .24 * j) if two else .5); rise(t, t0 + .1 + j * .22)
    for k, a, b, dark in (("bend", 2.35, 4, 1), ("tracks", 4.4, 6, 0), ("drag", 6.45, 9.8, 1), ("ext", 10.1, 12, 1), ("card", 14, 15.9, 0), ("cap", 19.45, 21.45, 0), ("tab", 21.6, 23, 0), ("dots", 23, 24, 0), ("gap", 25.45, 26.7, 0), ("size", 26.8, 29.8, 0), ("clones", 31.5, 33.9, 1)):
        t = text("Rótulo: " + L[k], L[k], 6, a, b, 40, INK if dark else CREAM, 124 / 1920, 122 / 1080, "SemiBold", "LEFT")
        t.use_box = True; t.box_color = (*rgb(CREAM if dark else INK), 1); t.box_margin = .013; t.box_roundness = 1.0
        key(t, "blend_alpha", [(fr(a), 0), (fr(a + .25), 1), (fr(b - .2), 1), (fr(b) - 1, 0)])
    lg = S.new_image(name="Logo", filepath=f"{D}/media/logo.png", channel=7, frame_start=fr(43), fit_method="ORIGINAL"); lg.right_handle = fr(48); lg.blend_type = "ALPHA_OVER"; lg.transform.offset_y = 240; lg.transform.scale_x = lg.transform.scale_y = .5
    key(lg, "blend_alpha", [(fr(43), 0), (fr(43.4), 1)])
    for s, ch, a, size, y, col, f in (("Vectopen 0.3.2", 4, 43.25, 170, .51, CREAM, "Black"), (L["free"], 5, 43.75, 62, .345, CORAL, "SemiBold"), (L["plat"], 6, 44.25, 36, .245, (178, 174, 190), "Medium"), ("malabo1990.github.io/vectopen-web", 8, 44.5, 40, .175, CREAM, "Medium")):
        t = text(s, s, ch if ch != 8 else 9, a, 48, size, col, y=y, font=f); rise(t, a, -40)
    mu = S.new_sound(name="Music", filepath=f"{D}/media/music.wav", channel=8, frame_start=1); mu.show_waveform = True
    for s in S: s.select = False
    se.active_strip = None

WIPE = {"iris": ("OUT", 0.0), "up": ("IN", 0.0), "left": ("OUT", math.pi / 2)}
if os.environ.get("WIPE"): WIPE = eval(os.environ["WIPE"])
es = bpy.context.scene; es.name = "Español"; build(es, TXT["es"]); en = bpy.data.scenes.new("English"); build(en, TXT["en"])
for w in bpy.data.workspaces:
    if hasattr(w, "sequencer_scene"): w.sequencer_scene = es
for scr in bpy.data.screens:   # línea de tiempo entera a la vista al abrir
    for ar in scr.areas:
        for sp in ar.spaces:
            if sp.type == "FILE_BROWSER" and sp.params: sp.params.directory = (D + "/media").encode()
out = f"{D}/Vectopen_0.3.2.blend"; bpy.ops.wm.save_as_mainfile(filepath=out); bpy.ops.file.make_paths_relative(); bpy.ops.wm.save_mainfile()
print("TIRAS", len(es.sequence_editor.strips), len(en.sequence_editor.strips), [s.name for s in es.sequence_editor.strips if s.type == "MOVIE" and s.duration < 10])
