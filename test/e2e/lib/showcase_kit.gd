# =============================================================================
# ESCAPARATE: trabajos reales montados dentro de Vectopen (revista, packaging,
# título 3D, UI móvil). Compartido por las capturas de la web
# (web_showcase_shots.gd) y el vídeo 0.3.1 (promo_031_e2e.gd).
#   var S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
# Coordenadas locales del artboard activo.
# =============================================================================
extends RefCounted

const SVG_DIR := "res://tools/showcase/"

var K
var api
var ic

func _init(kit) -> void:
	K = kit
	api = kit.api
	ic = kit.ic

func svg(name: String, at: Vector2, label: String) -> Node2D:
	var txt := FileAccess.get_file_as_string(SVG_DIR + name + ".svg")
	var g: Node2D = api.import_svg(txt, at, label)
	await K.frames(4)
	return g

func text(pos: Vector2, s: String, size: int, col: Color, family: String = "", weight: int = 0, spacing: float = 0.0) -> Node2D:
	var t: Node2D = api.add_text(pos, s, size, col)
	if family != "":
		ic._write(t, "font_family", family)
	if weight > 0:
		ic._write(t, "font_weight", weight)
	if spacing != 0.0:
		ic._write(t, "letter_spacing", spacing)
	t.name = s.substr(0, 24)
	await K.frames(2)
	return t

# ── trabajos ────────────────────────────────────────────────────────────────
const INK := Color("#1b1a17")
const PAPER := Color("#f5f1e8")
const BODY := "The first map of the valley was drawn by hand, from a ridge that no longer has a name. Its lines were not roads but heights: every curve a promise that the ground would rise, slowly, and then fall away again.\n\nWe walked it in late September, when the grass had turned the colour of bread and the mornings smelled of cold stone. The route climbs from the river through three villages, crosses an old customs path and ends at a lake that freezes before anyone notices.\n\nWhat surprised us was the silence. Not an empty silence, but the kind that has weight and texture, like the paper of an old atlas. Contour lines are a way of listening to that silence: they record nothing but distance from the sea, and yet you can read storms in them, and centuries of water, and the patience of the rock."

func spread_left(ab: Node2D) -> void:
	api.set_active_artboard(ab)
	await svg("topo", Vector2.ZERO, "Topographic map")
	var sand := Color("#f6e7c8")
	await text(Vector2(56, 56), "46°32′ N   ·   8°07′ E", 16, sand, "Inter", 500, 3.0)
	await text(Vector2(560, 268), "Lake Ritom", 18, sand, "Merriweather", 700)
	await text(Vector2(352, 650), "Alpe Piora", 15, sand, "Merriweather", 400)
	await text(Vector2(112, 1018), "Start · 1,040 m", 15, sand, "Merriweather", 400)
	await text(Vector2(56, 1050), "1 : 25 000", 14, Color("#8fb3ad"), "Inter", 600, 2.0)

func spread_right(ab: Node2D) -> Node2D:
	api.set_active_artboard(ab)
	var bg = api.add_rect(ab.artboard_size / 2.0, ab.artboard_size, 0.0, "Paper")
	api.set_props(bg, {"stroke_width": 0.0})
	bg.fill_color = PAPER
	var rust := Color("#c2532f")
	await text(Vector2(72, 72), "FIELD NOTES  —  ISSUE 07", 14, rust, "Inter", 700, 4.0)
	var head := await text(Vector2(68, 118), "The quiet\ngeometry\nof mountains", 74, INK, "Merriweather", 700, -1.0)
	await text(Vector2(72, 430), "Three villages, one customs path and a lake that freezes\nbefore anyone notices. A walk read through contour lines.", 19, Color("#5b564c"), "Merriweather", 400)
	await text(Vector2(72, 512), "Words & map by Elena Varga", 14, INK, "Inter", 600, 1.0)
	var rule = api.add_line(Vector2(72, 548), Vector2(728, 548), 1.5, INK)
	var tb: Node2D = api.add_text_box(Rect2(72, 576, 656, 420), BODY, 15, Color("#2c2a25"), 2, 32.0, "Body")
	ic._write(tb, "font_family", "Merriweather")
	ic._write(tb, "line_spacing", 1.45)
	await text(Vector2(72, 1040), "34", 14, INK, "Inter", 700)
	await text(Vector2(560, 1040), "Northbound Quarterly", 13, Color("#7a7468"), "Merriweather", 400)
	await K.frames(4)
	return head

func circle_curve(c: Vector2, r: float) -> Curve2D:
	var cv := Curve2D.new()
	var k := 0.5523 * r
	# empieza arriba a la izquierda para que el texto quede arriba
	cv.add_point(c + Vector2(-r, 0), Vector2(0, k), Vector2(0, -k))
	cv.add_point(c + Vector2(0, -r), Vector2(-k, 0), Vector2(k, 0))
	cv.add_point(c + Vector2(r, 0), Vector2(0, -k), Vector2(0, k))
	return cv

func mesh_rect(rect: Rect2, cols: int, rows: int, colors: Array, warp: float, name: String) -> Node2D:
	var r = api.add_rect(rect.get_center(), rect.size, 0.0, name)
	api.set_props(r, {"stroke_width": 0.0})
	r.fill_color = colors[0]
	await K.frames(2)
	var MF = load("res://script_gdscript/shapes/mesh_fill.gd")
	var bb := Rect2(-rect.size / 2.0, rect.size)
	var d: Dictionary = MF.make(bb, colors[0], cols, rows, "soft")
	var pts: PackedVector2Array = d["pts"]
	var cs := PackedColorArray()
	for j in rows:
		for i in cols:
			var idx := j * cols + i
			if i > 0 and i < cols - 1 and j > 0 and j < rows - 1:
				pts[idx] += Vector2(sin(idx * 1.7), cos(idx * 2.3)) * warp
			cs.append(colors[(i * 3 + j * 5 + (i * j)) % colors.size()])
	d["pts"] = pts
	d["colors"] = cs
	MF.set_mesh(r, d)
	return r

func packaging(ab: Node2D) -> Node2D:
	api.set_active_artboard(ab)
	await mesh_rect(Rect2(Vector2.ZERO, ab.artboard_size), 4, 4,
		[Color("#e9dcc4"), Color("#c9d3b0"), Color("#f3e6cf"), Color("#a9bc8c"), Color("#e2c9a6"), Color("#d8e0c2")], 90.0, "Mesh backdrop")
	var label = api.add_rect(Vector2(600, 400), Vector2(520, 660), 26.0, "Label")
	api.set_props(label, {"stroke_width": 0.0})
	label.fill_color = Color("#fbf8f1")
	var inner = api.add_rect(Vector2(600, 400), Vector2(484, 624), 16.0, "Label frame")
	inner.fill_color = Color(0, 0, 0, 0)
	api.set_props(inner, {"stroke_width": 1.5})
	inner.stroke_color = Color("#3f5330")
	var badge = api.add_ellipse(Vector2(600, 300), Vector2(300, 300), "Badge")
	badge.fill_color = Color("#eef0e2")
	api.set_props(badge, {"stroke_width": 3.0})
	badge.stroke_color = Color("#3f5330")
	await svg("olive", Vector2(497, 176), "Olive branch")
	var og: Node2D = api.find("Olive branch")
	if og:
		og.scale = Vector2(0.4, 0.4)
	var ring: Node2D = api.add_curve(circle_curve(Vector2(600, 300), 122.0), false, "Badge ring")
	api.set_props(ring, {"stroke_width": 0.0})
	await K.text_on_path("COLD PRESSED  ·  HARVEST 2026", 19, Color("#3f5330"), ring)
	await text(Vector2(470, 488), "OLEA", 64, Color("#2f3d24"), "Merriweather", 700, 12.0)
	await text(Vector2(458, 572), "EXTRA VIRGIN OLIVE OIL", 15, Color("#6f8a4c"), "Inter", 700, 4.0)
	await text(Vector2(526, 650), "500 ml  ·  Kalamata", 14, Color("#5b564c"), "Merriweather", 400)
	return badge

func type3d(ab: Node2D) -> Node2D:
	api.set_active_artboard(ab)
	await mesh_rect(Rect2(Vector2.ZERO, ab.artboard_size), 4, 3,
		[Color("#1b1240"), Color("#3b1d6e"), Color("#0f2a5c"), Color("#6a2a7a"), Color("#12123a")], 70.0, "Night mesh")
	var t := await text(Vector2(120, 170), "OPEN", 230, Color("#ffd36b"), "Anton", 0, 6.0)
	ic._write(t, "stroke_color", Color("#2a1d4f"))
	ic._write(t, "stroke_width", 5.0)
	await K.frames(6)
	var B = load("res://script_gdscript/shapes/blend.gd")
	var g = B.make_transform(t, {"steps": 60, "offset_x": 34.0, "offset_y": 46.0, "end_color": "#6a3cff"})
	await text(Vector2(128, 540), "TYPE FESTIVAL  ·  BERLIN  ·  2027", 22, Color("#d9d2ff"), "Inter", 600, 5.0)
	return g

func rrect(c: Vector2, sz: Vector2, r: float, col: Color, name: String) -> Node2D:
	var n = api.add_rect(c, sz, r, name)
	api.set_props(n, {"stroke_width": 0.0})
	n.fill_color = col
	return n

func smooth_curve(pts: Array) -> Curve2D:
	var cv := Curve2D.new()
	for i in pts.size():
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p2: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var tan: Vector2 = (p2 - p0) / 6.0
		cv.add_point(pts[i], -tan if i > 0 else Vector2.ZERO, tan if i < pts.size() - 1 else Vector2.ZERO)
	return cv

func mobile(abs_: Array) -> Node2D:
	var green := Color("#1f5c50")
	var ink := Color("#13201d")
	var sub := Color("#6b7a76")
	var coral := Color("#ff7a59")
	var W := 390.0
	# 1 · Bienvenida: el mapa como imagen principal
	api.set_active_artboard(abs_[0])
	await rrect(Vector2(W / 2, 422), Vector2(W, 844), 0.0, Color("#0e1a1f"), "Screen bg")
	var mp := await svg("topo", Vector2(-205, -60), "Map art")
	mp.scale = Vector2(0.75, 0.75)
	var m1 = api.add_rect(Vector2(W / 2, 422), Vector2(W, 844), 0.0, "Screen clip")
	print("MASK1 ", api.make_mask(m1, [mp]))
	await rrect(Vector2(W / 2, 700), Vector2(W, 300), 0.0, Color("#0e1a1f"), "Fade")
	await text(Vector2(28, 70), "NORTHBOUND", 14, Color("#f6e7c8"), "Inter", 700, 4.0)
	await text(Vector2(28, 560), "Every trail\nhas a shape.", 38, Color("#fbf6ea"), "Merriweather", 700)
	await text(Vector2(28, 660), "Offline maps, elevation and routes\nfor the walks that matter.", 15, Color("#9fb7b1"), "Inter", 400)
	await rrect(Vector2(W / 2, 770), Vector2(334, 56), 28.0, coral, "Button")
	await text(Vector2(150, 757), "Get started", 17, Color("#1b0f0a"), "Inter", 700)
	# 2 · Detalle de ruta: estadísticas y perfil de altitud
	api.set_active_artboard(abs_[1])
	await rrect(Vector2(W / 2, 422), Vector2(W, 844), 0.0, Color("#f5f1e8"), "Screen bg")
	await text(Vector2(28, 70), "‹  Trails", 15, green, "Inter", 600)
	await text(Vector2(28, 112), "Lake Ritom loop", 30, ink, "Merriweather", 700)
	await text(Vector2(28, 156), "Ticino · Switzerland  ·  ★ 4.8", 14, sub, "Inter", 500)
	var stats := [["12.4", "km"], ["4h 10", "time"], ["+780", "m up"]]
	for i in 3:
		var cx := 28.0 + 56.0 + i * 117.0
		await rrect(Vector2(cx, 236), Vector2(105, 84), 18.0, Color.WHITE, "Stat card")
		await text(Vector2(cx - 40, 208), stats[i][0], 22, ink, "Inter", 800)
		await text(Vector2(cx - 40, 240), stats[i][1], 13, sub, "Inter", 500)
	await rrect(Vector2(W / 2, 430), Vector2(334, 240), 22.0, Color.WHITE, "Chart card")
	await text(Vector2(48, 330), "Elevation", 15, ink, "Inter", 700)
	var prof := []
	for i in 13:
		var x := 48.0 + i * 24.5
		prof.append(Vector2(x, 510.0 - 120.0 * pow(sin(i / 12.0 * PI * 0.92), 1.4) - 12.0 * sin(i * 1.9)))
	var area := PackedVector2Array(prof)
	area.append(Vector2(prof[-1].x, 524)); area.append(Vector2(48, 524))
	var fill: Node2D = api.add_shape(area, "Elevation fill")
	api.set_props(fill, {"stroke_width": 0.0})
	fill.fill_color = Color(0.12, 0.36, 0.31, 0.12)
	var line: Node2D = api.add_curve(smooth_curve(prof), false, "Elevation line")
	api.set_props(line, {"stroke_width": 3.5})
	line.stroke_color = green
	await rrect(Vector2(W / 2, 610), Vector2(334, 64), 18.0, Color("#e9e2d2"), "Weather")
	await text(Vector2(48, 597), "Sat · 14°  Clear in the morning", 14, ink, "Inter", 500)
	var start := await rrect(Vector2(W / 2, 770), Vector2(334, 56), 28.0, green, "Start button")
	await text(Vector2(140, 757), "Start route", 17, Color.WHITE, "Inter", 700)
	# 3 · Navegación: mapa + hoja inferior
	api.set_active_artboard(abs_[2])
	await rrect(Vector2(W / 2, 422), Vector2(W, 844), 0.0, Color("#0e1a1f"), "Screen bg")
	var mp2 := await svg("topo", Vector2(-160, -140), "Map art")
	mp2.scale = Vector2(0.9, 0.9)
	var m2 = api.add_rect(Vector2(W / 2, 422), Vector2(W, 844), 0.0, "Screen clip")
	print("MASK2 ", api.make_mask(m2, [mp2]))
	await rrect(Vector2(W / 2, 735), Vector2(W, 260), 28.0, Color("#fbf8f1"), "Bottom sheet")
	await rrect(Vector2(W / 2, 622), Vector2(40, 5), 3.0, Color("#cfc8b8"), "Grabber")
	await text(Vector2(28, 642), "Next: Alpe Piora", 22, ink, "Merriweather", 700)
	await text(Vector2(28, 678), "2.1 km  ·  38 min  ·  +210 m", 14, sub, "Inter", 500)
	await rrect(Vector2(W / 2, 770), Vector2(334, 8), 4.0, Color("#e9e2d2"), "Progress")
	await rrect(Vector2(28 + 120, 770), Vector2(240, 8), 4.0, coral, "Progress fill")
	await rrect(Vector2(W / 2, 64), Vector2(334, 52), 26.0, Color("#fbf8f1"), "Search")
	await text(Vector2(52, 52), "Search trails, peaks, huts", 15, sub, "Inter", 500)
	return start
