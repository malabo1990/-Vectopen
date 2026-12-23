# =============================================================================
# RUTA: res://script_gdscript/text/text_on_path.gd
# TEXTO EN TRAZADO UNIVERSAL (como Inkscape «Poner en trayecto» e Illustrator
# «Type on a Path»).
#
# Funciona sobre CUALQUIER trazado o figura (VectorPath abierto/cerrado,
# VectorCircle, VectorStar, VectorPolygon, VectorRectangle, Line2D) — no solo
# Line2D con pincel. Coloca cada carácter a lo largo de la longitud de arco
# real de la curva con rotación tangencial exacta, desplazamiento inicial,
# inversión de lado (flip), desplazamiento de línea base y actualización viva.
# =============================================================================
extends RefCounted

const META := "text_on_path"
const RENDER_NAME := "_TextOnPathRender"
const DEFAULTS := {
	"text": "",
	"font_size": 22,
	"color": "#111827",
	"start_offset": 0.0,       # 0.0..1.0 fracción del trazado donde empieza el texto
	"tracking": 0.0,           # espacio extra entre letras (px)
	"baseline_shift": 0.0,     # desplazamiento perpendicular a la curva (px)
	"flip": false,             # coloca el texto en el lado opuesto de la curva
	"align": "left",           # "left" | "center" | "right"
	"font_path": "",
}

static func is_path_text(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

static func params(n: Node) -> Dictionary:
	var p := DEFAULTS.duplicate(true)
	if is_instance_valid(n) and n.has_meta(META):
		var raw = n.get_meta(META)
		if raw is Dictionary:
			p.merge(raw, true)
	return p

## Extrae la polilínea muestreada del trazado o figura en coordenadas locales,
## respetando deformaciones paramétricas (PathFx, Envolvente, Topología, ondas, etc.).
static func path_points(n: Node2D) -> PackedVector2Array:
	if not is_instance_valid(n):
		return PackedVector2Array()
	var is_closed_shape := true
	if n is VectorPath:
		is_closed_shape = (n as VectorPath).closed
	elif n is Line2D:
		is_closed_shape = false
	elif n is VectorCircle and String((n as VectorCircle).shape_mode) == "arc":
		is_closed_shape = false

	# 1. Si tiene efectos de forma / deformación paramétrica (PathFx, Envolvente, Topología),
	# usar la geometría ya deformada para que el texto siga el contorno real.
	var pfx = load("res://script_gdscript/shapes/path_fx.gd")
	if pfx != null and not (n is Line2D) and pfx.node_has(n):
		var geo: Array = pfx.effective_geometry(n)
		var best_pts := PackedVector2Array()
		var best_len := -1.0
		for g in geo:
			var gp: PackedVector2Array = g
			if gp.size() >= 2:
				var gl := _poly_len(gp)
				if gl > best_len:
					best_len = gl
					best_pts = gp.duplicate()
		if best_pts.size() >= 2:
			if is_closed_shape and best_pts[0].distance_to(best_pts[best_pts.size() - 1]) > 0.01:
				best_pts.append(best_pts[0])
			return best_pts

	var pts := PackedVector2Array()
	if n is VectorPath:
		var vp := n as VectorPath
		pts = VectorPath.closed_points(vp.curve) if vp.closed else vp.curve.get_baked_points()
		if vp.closed and pts.size() >= 2 and pts[0].distance_to(pts[pts.size() - 1]) > 0.01:
			pts.append(pts[0])
	elif n is Line2D:
		pts = (n as Line2D).points.duplicate()
	elif n.has_method("get_effect_points"):
		pts = (n.get_effect_points() as PackedVector2Array).duplicate()
		if is_closed_shape and pts.size() >= 2 and pts[0].distance_to(pts[pts.size() - 1]) > 0.01:
			pts.append(pts[0])
	elif "vertices" in n and n.get("vertices") is PackedVector2Array:
		pts = (n.get("vertices") as PackedVector2Array).duplicate()
		if pts.size() >= 2 and pts[0].distance_to(pts[pts.size() - 1]) > 0.01:
			pts.append(pts[0])

	if pts.size() >= 2:
		var env = load("res://script_gdscript/shapes/envelope_warp.gd")
		if env != null and env.is_enveloped(n):
			pts = env.deform_points(n, pts)
		var topo = load("res://script_gdscript/shapes/topology_deform.gd")
		if topo != null and topo.is_deformed(n):
			pts = topo.deform_points(n, pts)
	return pts

static func _poly_len(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(1, pts.size()):
		s += pts[i].distance_to(pts[i - 1])
	return s

static func _cum_lengths(pts: PackedVector2Array) -> PackedFloat32Array:
	var c := PackedFloat32Array()
	c.resize(pts.size())
	if pts.is_empty():
		return c
	c[0] = 0.0
	for i in range(1, pts.size()):
		c[i] = c[i - 1] + pts[i].distance_to(pts[i - 1])
	return c

## Muestra [posición, tangente] a distancia de arco `s` sobre `pts`.
static func sample_at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Array:
	var n := pts.size()
	if n < 2:
		return [Vector2.ZERO, Vector2.RIGHT]
	var total := cum[n - 1]
	var sc := clampf(s, 0.0, total)
	var j := clampi(cum.bsearch(sc) - 1, 0, n - 2)
	var seg := maxf(cum[j + 1] - cum[j], 0.000001)
	var f := clampf((sc - cum[j]) / seg, 0.0, 1.0)
	var tang := (pts[j + 1] - pts[j]).normalized()
	if tang == Vector2.ZERO:
		tang = Vector2.RIGHT
	return [pts[j].lerp(pts[j + 1], f), tang]

## Calcula la posición y ángulo de cada glifo: [{ch, pos, angle}]
static func layout_glyphs(pts: PackedVector2Array, opts: Dictionary, font: Font = null) -> Array:
	if pts.size() < 2:
		return []
	var txt := String(opts.get("text", ""))
	if txt.is_empty():
		return []
	var f: Font = font if font != null else ThemeDB.fallback_font
	var fs := maxi(6, int(opts.get("font_size", 22)))
	var tracking := float(opts.get("tracking", 0.0))
	var shift := float(opts.get("baseline_shift", 0.0))
	var flip := bool(opts.get("flip", false))
	var align := String(opts.get("align", "left"))
	var cum := _cum_lengths(pts)
	var total := cum[cum.size() - 1]
	if total < 1.0:
		return []

	var widths: Array[float] = []
	var text_w := 0.0
	for i in txt.length():
		var ch := txt.substr(i, 1)
		var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if f else float(fs) * 0.55
		widths.append(w)
		text_w += w + (tracking if i < txt.length() - 1 else 0.0)

	var s0 := clampf(float(opts.get("start_offset", 0.0)), 0.0, 1.0) * total
	if align == "center":
		s0 = clampf(s0 + (total - text_w) * 0.5, 0.0, maxf(0.0, total - 1.0))
	elif align == "right":
		s0 = clampf(total - text_w - s0, 0.0, maxf(0.0, total - 1.0))

	var out: Array = []
	var cursor := s0
	for i in txt.length():
		var ch := txt.substr(i, 1)
		var w := widths[i]
		var mid_s := cursor + w * 0.5
		var lap := pts[0].distance_to(pts[pts.size() - 1]) < 0.05 and align != "center" and align != "right"
		if mid_s > (s0 + total if lap else total):
			break
		var st := sample_at(pts, cum, fposmod(mid_s, total) if lap else mid_s)
		var pos: Vector2 = st[0]
		var tang: Vector2 = st[1]
		if flip:
			tang = -tang
		var norm := Vector2(-tang.y, tang.x)
		pos += norm * (-shift if flip else shift)
		out.append({
			"ch": ch,
			"pos": pos,
			"angle": tang.angle(),
			"width": w,
		})
		cursor += w + tracking
	return out

static func attach(path_node: Node2D, text: String, opts: Dictionary = {}) -> Node2D:
	if not is_instance_valid(path_node):
		return null
	var p := params(path_node)
	p["text"] = text
	p.merge(opts, true)
	path_node.set_meta(META, p)
	sync(path_node)
	return path_node

static func detach(path_node: Node2D) -> void:
	if not is_instance_valid(path_node):
		return
	if path_node.has_meta(META):
		path_node.remove_meta(META)
	var r := path_node.get_node_or_null(RENDER_NAME)
	if is_instance_valid(r):
		path_node.remove_child(r)
		r.queue_free()

static func sync(path_node: Node2D) -> void:
	if not is_instance_valid(path_node) or not path_node.has_meta(META):
		return
	var r := path_node.get_node_or_null(RENDER_NAME) as _PathTextNode
	if r == null:
		r = _PathTextNode.new()
		r.name = RENDER_NAME
		r.set_meta(&"_vectopen_internal", true)
		path_node.add_child(r)
	r.rebuild(path_node)

## Tipografía elegida (familia, grosor, cursiva) por FontCore; los documentos
## antiguos sin ella siguen con la de siempre.
static func font_for(p: Dictionary) -> Font:
	var fp := String(p.get("font_path", ""))
	if not fp.is_empty() and ResourceLoader.exists(fp):
		return load(fp) as Font
	var t := Engine.get_main_loop() as SceneTree
	var fc := t.root.get_node_or_null("FontCore") if t else null
	if fc and String(p.get("font_family", "")) != "":
		return fc.get_font(fc.make_spec(String(p["font_family"]), int(p.get("font_weight", 400)), bool(p.get("font_italic", false))))
	return ThemeDB.fallback_font

class _PathTextNode extends Node2D:
	var _glyphs: Array = []
	var _fs := 22
	var _col := Color(0.07, 0.09, 0.15, 1.0)
	var _font: Font = null
	var _geo_sig := []
	var _sync_queued := false

	func _ready() -> void:
		var host := get_parent() as CanvasItem
		if host != null and not host.draw.is_connected(_on_host_draw):
			host.draw.connect(_on_host_draw)

	func _sig(pts: PackedVector2Array) -> Array:
		var n := pts.size()
		if n == 0:
			return [0]
		return [n, pts[0], pts[n - 1], pts[n >> 1], pts[n >> 2], pts[(n * 3) >> 2]]

	func _on_host_draw() -> void:
		if _sync_queued:
			return
		var host := get_parent() as Node2D
		if not is_instance_valid(host) or not host.has_meta(TextOnPath.META):
			return
		var pts := TextOnPath.path_points(host)
		if _sig(pts) != _geo_sig:
			_sync_queued = true
			_deferred_rebuild.call_deferred()

	func _deferred_rebuild() -> void:
		_sync_queued = false
		var host := get_parent() as Node2D
		if is_instance_valid(host) and host.has_meta(TextOnPath.META):
			rebuild(host)

	func rebuild(host: Node2D) -> void:
		var p := TextOnPath.params(host)
		_fs = maxi(6, int(p.get("font_size", 22)))
		var cr = p.get("color", "#111827")
		_col = cr if cr is Color else Color.from_string(String(cr), Color(0.07, 0.09, 0.15, 1.0))
		_font = TextOnPath.font_for(p)
		var pts := TextOnPath.path_points(host)
		_geo_sig = _sig(pts)
		_glyphs = TextOnPath.layout_glyphs(pts, p, _font)
		queue_redraw()

	func _draw() -> void:
		if _glyphs.is_empty():
			return
		var f: Font = _font if _font != null else ThemeDB.fallback_font
		for g in _glyphs:
			var pos: Vector2 = g["pos"]
			var ang: float = g["angle"]
			var hw: float = float(g["width"]) * 0.5
			draw_set_transform(pos, ang, Vector2.ONE)
			draw_string(f, Vector2(-hw, 0.0), String(g["ch"]), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, _col)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

const TextOnPath = preload("res://script_gdscript/text/text_on_path.gd")
