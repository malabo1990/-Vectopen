# =============================================================================
# RUTA: res://script_gdscript/system/vector_export.gd
# EXPORTACIÓN VECTORIAL (SVG, PDF, EPS) desde UNA sola geometría.
#
# collect() recorre el artboard (también dentro de los grupos) y convierte
# cada objeto en primitivas en coordenadas del artboard, con su
# transformación completa (posición, rotación, escala de grupos):
#   · path  — contornos M/L/C/Z (Bézier reales para trazados, elipses y
#             esquinas redondeadas), relleno, degradado, trazo, opacidad.
#   · text  — texto (líneas, tamaño, color, familia).
#   · image — imágenes (Sprite2D) con su transformación.
# Después to_svg / to_pdf / to_eps escriben el formato.
#
# Lo que solo existe al rasterizar (shaders, filtros, casi todos los efectos,
# 3D, malla de degradado) no se puede expresar en vectorial: export_raster.gd
# lo dibuja aparte y `raster` lo mete aquí como imagen, en su sitio y su orden.
# Sin `raster`, collect() lo apunta en `warnings`.
# =============================================================================
extends RefCounted

const TextRuns = preload("res://script_gdscript/text/text_runs.gd")
const K := 0.5522847498   # Bézier de un cuarto de círculo
const SKIP := ["ArtboardTitle", "TitleEdit", "Contorno_Stroke", "Render_Visual", "DisplayLabel", "VectorRichText", "TextFxBack", "TextFxFront", "TextFxTop"]

# ── recogida ─────────────────────────────────────────────────────────────────
## {size, bg (Color o null), items: [...], warnings: PackedStringArray}
## `only`: exportar solo esos objetos (selección); vacío = todo el artboard.
static func collect(ab: Node2D, transparent: bool = false, only: Array = [], raster: Dictionary = {}) -> Dictionary:
	# una página DORMIDA (lejos de la vista) no tiene nodos: despertarla
	if ab.has_method("wake_now"):
		ab.wake_now()
	var size: Vector2 = ab.artboard_size if "artboard_size" in ab else Vector2(800, 600)
	var bg: Variant = null
	if not transparent:
		var fc: Color = ab.get("fill_color") if "fill_color" in ab else Color.WHITE
		if fc.a > 0.0:
			bg = fc
	var out := {"size": size, "bg": bg, "items": [], "warnings": PackedStringArray(), "_raster": raster}
	var inv := ab.get_global_transform().affine_inverse()
	# Luces 2D de la página: sombras detrás de cada figura (en _walk) y la
	# luz por encima de todo (al final), como en el lienzo.
	var lights := _page_lights(ab)
	if not lights.is_empty():
		out["_lights"] = lights
		out["_linv"] = inv
		out["_lfill"] = _VectorLight.ambient_fill(ab)
	for ch in (only if not only.is_empty() else ab.get_children()):
		if is_instance_valid(ch):
			_walk(ch, inv, _inherited_opacity(ch, ab), out)
	if not lights.is_empty():
		_light_overlays(lights, inv, size, out)
		out.erase("_lights")
		out.erase("_linv")
		out.erase("_lfill")
	out.erase("_raster")
	return out

# ── luces 2D al exportar (SVG / PDF / EPS) ───────────────────────────────────
const _VectorLight = preload("res://script_gdscript/shapes/vector_light.gd")
const LIGHT_SHADOW_COPIES := 10
const LIGHT_RINGS := 16

static func _page_lights(ab: Node) -> Array:
	var out: Array = []
	if not ab.is_inside_tree():
		return out
	for l in ab.get_tree().get_nodes_in_group(_VectorLight.GROUP):
		if is_instance_valid(l) and (l as Node2D).is_visible_in_tree() and l.has_method("_page") and l._page() == ab:
			out.append(l)
	return out

## Contornos con todos sus puntos pasados por `xf` (afín: vale para Bézier).
static func _xf_subs(subs: Array, xf: Transform2D) -> Array:
	var out: Array = []
	for sub in subs:
		var ops: Array = []
		for o in sub["ops"]:
			var no: Array = [o[0]]
			for k in range(1, o.size()):
				no.append(xf * (o[k] as Vector2))
			ops.append(no)
		out.append({"ops": ops, "closed": sub.get("closed", true)})
	return out

## Sombras de `n` (ya exportado en items[n0..]): copias de su silueta a lo
## largo del desplazamiento (o agrandadas desde la luz puntual) que se
## desvanecen, DETRÁS de la figura — como light_shadow_node en el lienzo.
static func _light_shadows(n: Node, n0: int, out: Dictionary) -> void:
	if not _VectorLight.casts(n) or not bool(n.get_meta(_VectorLight.CAST_META, true)):
		return
	var items: Array = out["items"]
	if n0 >= items.size():
		return
	var subs: Array = []
	var evenodd := false
	for i in range(n0, items.size()):
		var it: Dictionary = items[i]
		if it.get("t", "") == "path":
			subs.append_array(it["subs"])
			evenodd = evenodd or bool(it.get("evenodd", false))
	if subs.is_empty():
		return
	var inv: Transform2D = out["_linv"]
	var bb := _subs_bounds(subs)
	var gp: Vector2 = inv.affine_inverse() * bb.get_center()
	var shadow_items: Array = []
	for l in out["_lights"]:
		var sh: Dictionary = _VectorLight.shadow_for(l, gp, float(out["_lfill"]))
		if sh.is_empty():
			continue
		var col: Color = sh["color"]
		var fade := float(l.get("lamp_shadow_fade"))
		var soft := float(l.get("lamp_shadow_soft"))
		var nc := LIGHT_SHADOW_COPIES
		var a_base := 1.0 - pow(1.0 - clampf(col.a, 0.0, 0.99), 1.0 / nc)
		var off_page: Vector2 = inv.basis_xform(sh["offset"])
		var src_page: Vector2 = inv * (sh["src"] as Vector2) if sh.has("src") else Vector2.ZERO
		for k in range(1, nc + 1):
			var t := float(k) / nc
			var xf: Transform2D
			if sh.has("src"):
				var sc := 1.0 + (float(sh["grow"]) - 1.0) * t
				xf = Transform2D(0.0, Vector2(sc, sc), 0.0, src_page * (1.0 - sc))
			else:
				xf = Transform2D(0.0, Vector2.ONE, 0.0, off_page * t)
			var it := _item(_xf_subs(subs, xf), Color(col.r, col.g, col.b, a_base * (1.0 - fade * t * 0.9)), null, 0.0, 1.0, 0, evenodd)
			if soft > 0.01:
				it["lblur"] = soft * 10.0 * t
			shadow_items.append(it)
	for k in shadow_items.size():
		items.insert(n0 + k, shadow_items[k])

## Disco como polígono (para recortarlo con el cono del foco).
static func _disc_poly(c: Vector2, r: float, seg: int = 48) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in seg:
		var a := TAU * i / seg
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out

## La luz por encima de todo: círculos concéntricos (caída suave) para la
## puntual y el foco (recortados al cono), capa de página para la direccional
## y la ambiente. Sumar = «trama» (aclara), Restar = «multiplicar» (oscurece).
static func _light_overlays(lights: Array, inv: Transform2D, size: Vector2, out: Dictionary) -> void:
	var items: Array = out["items"]
	for l in lights:
		var t := String(l.get("lamp_type"))
		var mode := String(l.get("lamp_mode"))
		var lc: Color = l.get("lamp_color")
		var amt := clampf(float(l.get("lamp_energy")) * 0.55, 0.0, 0.95)
		if amt <= 0.01:
			continue
		var blend := "screen" if mode == "add" else ("multiply" if mode == "sub" else "")
		var col := lc
		if mode == "sub":
			col = Color(1.0 - lc.r * amt, 1.0 - lc.g * amt, 1.0 - lc.b * amt)
		var page_rect := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
		# GOBO: su patrón (la misma textura que el lienzo) como imagen teñida
		# con el color de la luz, girada con su dirección, con la fusión de la luz
		if t == "gobo":
			var tex: Texture2D = _VectorLight._gobo_tex(float(l.get("lamp_falloff")), String(l.get("lamp_pattern")), String(l.get("lamp_gobo_path")))
			var gimg := tex.get_image() if tex else null
			if gimg:
				gimg = gimg.duplicate()
				gimg.convert(Image.FORMAT_RGBA8)
				var tint := Color(col.r, col.g, col.b, 1.0)
				for gy in gimg.get_height():
					for gx in gimg.get_width():
						var a := gimg.get_pixel(gx, gy).a
						gimg.set_pixel(gx, gy, Color(tint.r, tint.g, tint.b, a * (0.9 if mode == "sub" else amt)))
				var r: float = float(l.get("lamp_radius")) * absf(inv.get_scale().x) * maxf((l as Node2D).global_transform.get_scale().x, 0.0001)
				var gc: Vector2 = inv * (l as Node2D).global_position
				var ang: float = deg_to_rad(float(l.get("lamp_angle"))) + inv.get_rotation()
				var k := r * 2.0 / float(gimg.get_width())
				var gxf := Transform2D(ang, Vector2(k, k), 0.0, gc) * Transform2D(0.0, -Vector2(gimg.get_size()) / 2.0)
				var git := {"t": "image", "xf": gxf, "size": Vector2(gimg.get_size()), "image": gimg, "opacity": 1.0, "light": true}
				if blend != "":
					git["blend"] = blend
				items.append(git)
				continue
		var shapes: Array = []      # [polígono, alfa]
		if t == "directional" or t == "ambient":
			var a := amt * (0.5 if t == "directional" else 0.35)
			shapes.append([page_rect, 1.0 if mode == "sub" else a])
		else:
			var c: Vector2 = inv * (l as Node2D).global_position
			var r: float = float(l.get("lamp_radius")) * absf(inv.get_scale().x) * maxf((l as Node2D).global_transform.get_scale().x, 0.0001)
			var wedge := PackedVector2Array()
			if t == "spot":
				var ang: float = deg_to_rad(float(l.get("lamp_angle"))) + inv.get_rotation()
				var half: float = deg_to_rad(float(l.get("lamp_cone"))) * 0.5
				wedge.append(c)
				for i in 17:
					var a2 := ang - half + 2.0 * half * i / 16.0
					wedge.append(c + Vector2(cos(a2), sin(a2)) * r * 1.05)
			var hard := clampf(float(l.get("lamp_falloff")), 0.0, 1.0)
			var ring_a := 1.0 - pow(1.0 - (amt if mode != "sub" else 0.9), 1.0 / LIGHT_RINGS)
			var seg := PackedVector2Array()
			if t == "line":
				var half_len: float = float(l.get("lamp_length")) * 0.5 * absf(inv.get_scale().x) * maxf((l as Node2D).global_transform.get_scale().x, 0.0001)
				var ld := Vector2.from_angle(deg_to_rad(float(l.get("lamp_angle"))) + inv.get_rotation())
				seg = PackedVector2Array([c - ld * half_len, c + ld * half_len])
			for i in range(LIGHT_RINGS, 0, -1):
				var rr := r * pow(float(i) / LIGHT_RINGS, 1.0 - hard * 0.85)
				if not seg.is_empty():
					for cap in Geometry2D.offset_polyline(seg, rr, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
						shapes.append([cap, ring_a])
					continue
				var disc := _disc_poly(c, rr)
				if wedge.is_empty():
					shapes.append([disc, ring_a])
				else:
					for piece in Geometry2D.intersect_polygons(disc, wedge):
						shapes.append([piece, ring_a])
		for sp in shapes:
			var poly: PackedVector2Array = sp[0]
			if poly.size() < 3:
				continue
			var it := _item([_poly_sub(poly)], Color(col.r, col.g, col.b, float(sp[1])), null, 0.0, 1.0, 0, false)
			if blend != "":
				it["blend"] = blend
			it["light"] = true
			items.append(it)

static func _inherited_opacity(n: Node, ab: Node) -> float:
	var op := 1.0
	var p := n.get_parent()
	while p and p != ab:
		if p is CanvasItem:
			op *= (p as CanvasItem).modulate.a
		p = p.get_parent()
	return op

static func _walk(n: Node, inv: Transform2D, opacity: float, out: Dictionary) -> void:
	if not (n is CanvasItem) or String(n.name) in SKIP or n is SubViewport:
		return
	var ci := n as CanvasItem
	if not ci.visible or n.has_meta("export_slice"):   # los sectores no se exportan
		return
	# Un trazo de pincel oculta su línea nativa (self_modulate 0) porque lo
	# dibuja su StrokeRender: no cuenta para la opacidad (antes, por eso,
	# ningún trazo de pincel salía en SVG / PDF / EPS).
	var is_brush: bool = n is Line2D and n.get_node_or_null("StrokeRender") != null
	var op := opacity * ci.modulate.a * (1.0 if is_brush else ci.self_modulate.a)
	if op <= 0.001:
		return
	if not (n is Node2D):
		return
	# los pasos de una Fusión son internos (no salen en Capas) pero se ven
	if n.has_meta(&"_vectopen_internal") and not n.has_meta(&"_blend_step"):
		return
	var baked: Dictionary = (out.get("_raster", {}) as Dictionary).get(n.get_instance_id(), {})
	if not baked.is_empty():
		var b0: int = (out["items"] as Array).size()
		if baked.get("image") is Image:
			var r: Rect2 = baked["rect"]
			var bit := {"t": "image", "xf": Transform2D(0.0, r.position), "size": r.size, "image": baked["image"],
				"opacity": 1.0 if baked["mode"] == "flat" else opacity, "baked": true}
			if baked.has("clip"):
				bit["clip"] = baked["clip"]
			out["items"].append(bit)
		if baked["mode"] != "under":
			if baked["mode"] == "full":
				_tag_blend(n, b0, out)
			return
	var xf: Transform2D = inv * (n as Node2D).get_global_transform()
	if n is BulkTile:   # lote: cada figura con un nodo temporal fuera del árbol
		var Ser = load("res://scripts/canvas/canvas_serializer.gd")
		for d in (n as BulkTile).items():
			var e: Node2D = Ser._element_from(d)
			if e == null:
				continue
			Ser._apply_transform(e, d)
			if e is VectorShape:
				_shape(e, xf * e.transform, op, out)
			elif e is Path2D:
				_path2d(e, xf * e.transform, op, out)
			e.free()
		return
	if n.has_method("step_node"):   # muchos pasos de una Fusión en un objeto
		for i in n.step_count():
			var sn: Node2D = n.step_node(i)
			if sn == null:
				continue
			var sop: float = op * sn.modulate.a
			if sop > 0.001:
				if sn is VectorShape:
					_shape(sn, xf, sop, out)
				else:
					_path2d(sn, xf, sop, out)
			sn.free()
		return
	if baked.is_empty():
		_note_raster_only(n, out)
	var n0: int = (out["items"] as Array).size()
	if n is VectorShape:
		_shape(n, xf, op, out)
	elif n is Path2D:
		_path2d(n, xf, op, out)
	elif n is Sprite2D:
		_sprite(n, xf, op, out)
	elif n is Line2D and is_brush:
		_brush_fill(n as Line2D, xf, op, out)
		_brush(n as Line2D, xf, op, out)
	elif n is Line2D:
		var l := n as Line2D
		_brush_fill(l, xf, op, out)
		if l.points.size() >= 2:
			out["items"].append(_item(_lines(xf, [l.points], false), null, l.default_color, l.width * _scale_of(xf), op, 1, false))
	elif n is Polygon2D:
		var pg := n as Polygon2D
		if pg.polygon.size() >= 3:
			out["items"].append(_item(_lines(xf, [pg.polygon], true), pg.color, null, 0.0, op, 0, false))
	elif n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		_text(n, xf, op, out)
	else:
		for ch in n.get_children():   # grupo
			_walk(ch, inv, op, out)
		_tag_blend(n, n0, out)
		return
	_attached_text(n, xf, op, out)
	if out.has("_lights"):
		_light_shadows(n, n0, out)
	_child_layers(n, n0, inv, op, out)
	_tag_blend(n, n0, out)

## Texto dentro de una forma o sobre su contorno: sus letras como curvas
## (2026-12-23: antes no salía en SVG / PDF / EPS).
static func _attached_text(n: Node, xf: Transform2D, op: float, out: Dictionary) -> void:
	for nm in ["_TextInShapeRender", "_TextOnPathRender"]:
		var r = n.get_node_or_null(nm)
		if r == null or r._font == null:
			continue
		var up := Transform2D(0.0, Vector2(0.0, -r._font.get_ascent(r._fs)))   # la línea base en el origen
		var subs: Array = []
		var it := {"font": r._font, "size": r._fs, "line_height": 1.0}
		if nm == "_TextInShapeRender":
			for ln in r._lines:
				it["text"] = String(ln["text"])
				it["xf"] = xf * Transform2D(0.0, Vector2(float(ln["x"]), float(ln["y"]))) * up
				subs.append_array(text_outline_subs(it))
		else:
			for g in r._glyphs:
				it["text"] = String(g["ch"])
				it["xf"] = xf * Transform2D(float(g["angle"]), g["pos"]) * Transform2D(0.0, Vector2(-float(g["width"]) * 0.5, 0.0)) * up
				subs.append_array(text_outline_subs(it))
		if not subs.is_empty():
			var item := _item(subs, r._col, null, 0.0, op, 0, false)
			item["nonzero_glyphs"] = true
			out["items"].append(item)

## Modo de fusión del panel Capas: los elementos de `n` (y de sus hijos que
## no tengan uno propio) lo llevan al SVG (mix-blend-mode) y al PDF (/BM).
const BLEND_CSS := {"multiply": "multiply", "screen": "screen", "overlay": "overlay",
	"lighten": "lighten", "darken": "darken", "difference": "difference"}
const BLEND_PDF := {"multiply": "Multiply", "screen": "Screen", "overlay": "Overlay",
	"lighten": "Lighten", "darken": "Darken", "difference": "Difference"}

static func _tag_blend(n: Node, n0: int, out: Dictionary) -> void:
	var bm := String(n.get_meta("blend_mode", "normal"))
	if not BLEND_CSS.has(bm):
		return
	var items: Array = out["items"]
	for i in range(n0, items.size()):
		if not (items[i] as Dictionary).has("blend"):
			items[i]["blend"] = bm

## Trazo de pincel con su forma REAL: contorno con presión y remates
## (relleno del color del trazo); pincel de figuras y texto en trazado, cada
## figura / letra con su color.
## Relleno propio del trazo de pincel (brush_fill.gd), DETRÁS del trazo.
static func _brush_fill(l: Line2D, xf: Transform2D, op: float, out: Dictionary) -> void:
	var BF = load("res://script_gdscript/shapes/brush_fill.gd")
	if not BF.has_fill(l):
		return
	var polys: Array = BF.fill_polys(l.points)
	if not polys.is_empty():
		out["items"].append(_item(_lines(xf, polys, true), BF.color_of(l), null, 0.0, op, 0, false))

static func _brush(l: Line2D, xf: Transform2D, op: float, out: Dictionary) -> void:
	if l.points.size() < 1:
		return
	var R = load("res://script_gdscript/shapes/brush_stroke_render.gd")
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	if l.has_meta(&"_vol_tint"):   # volumen 3D: todos sus pasos
		for s in load("res://script_gdscript/shapes/object_brush.gd").vol_pieces(l):
			for p in s["pcs"]:
				out["items"].append(_item(_lines(xf * (s["xf"] as Transform2D), [p["pts"]], true), p["col"], null, 0.0, op * float(s["op"]), 0, false))
		return
	var ax: Array = R.centerline(l)
	if String(l.get_meta("brush_style", "")) == "object":
		var OB = load("res://script_gdscript/shapes/object_brush.gd")
		var bo: Dictionary = l.get_meta("brush_obj", {})
		var src: Array = OB.from_data(bo.get("src", []))
		if src.is_empty():
			src = OB.preset("star")
		var tint: Color = l.default_color
		for pc in OB.placed(l, src, bo.get("params", {})):
			var col: Color = pc["col"] * tint
			var oit := _item(_lines(xf, [pc["pts"]], true), col, null, 0.0, op, 0, false)
			if l.has_meta("brush_ref"):
				if pc.get("e", 0) == 0:
					_add_pattern(oit, l, xf)
				oit["edge"] = int(pc.get("e", 0))
			out["items"].append(oit)
		return
	var caps := {Line2D.LINE_CAP_ROUND: 1, Line2D.LINE_CAP_BOX: 2}
	var rings: Array = []
	if R.has_fx(l):
		# efectos de forma: el contorno de CADA eje resultante (copias…)
		for a in R.fx_axes(l):
			var axa: Array = R.centerline(l, a)
			rings.append_array(SG.outline(axa[0], axa[1], caps.get(l.begin_cap_mode, 0), caps.get(l.end_cap_mode, 0)))
	else:
		rings = SG.outline(ax[0], ax[1], caps.get(l.begin_cap_mode, 0), caps.get(l.end_cap_mode, 0))
	if rings.is_empty():
		return
	# Simplificar sin cambiar la forma (desviación < 1 % del grosor): el
	# contorno interno tiene miles de puntos y el archivo pesaba / costaba
	# abrirlo (un garabato a lápiz: 12 000 puntos).
	var tol := maxf(l.width * 0.01, 0.02)
	var simple: Array = []
	for r in rings:
		simple.append(_simplify_ring(r, tol))
	out["items"].append(_item(_lines(xf, simple, true), l.default_color, null, 0.0, op, 0, false))

## Douglas-Peucker iterativo sobre un anillo cerrado.
static func _simplify_ring(r: PackedVector2Array, tol: float) -> PackedVector2Array:
	var n := r.size()
	if n <= 8:
		return r
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	# punto más lejano del primero: segunda ancla (anillo cerrado)
	var far := 0
	var best := -1.0
	for i in n:
		var d := r[i].distance_squared_to(r[0])
		if d > best:
			best = d
			far = i
	keep[far] = 1
	var stack: Array = [[0, far], [far, n - 1]]
	var t2 := tol * tol
	while not stack.is_empty():
		var seg: Array = stack.pop_back()
		var a: int = seg[0]
		var b: int = seg[1]
		if b - a < 2:
			continue
		var pa := r[a]
		var pb := r[b]
		var idx := -1
		var dmax := t2
		for i in range(a + 1, b):
			var q := Geometry2D.get_closest_point_to_segment(r[i], pa, pb)
			var d := r[i].distance_squared_to(q)
			if d > dmax:
				dmax = d
				idx = i
		if idx >= 0:
			keep[idx] = 1
			stack.append([a, idx])
			stack.append([idx, b])
	var out := PackedVector2Array()
	for i in n:
		if keep[i] == 1:
			out.append(r[i])
	return out

## VAL-14: capas metidas dentro de una figura (p. ej. una foto dentro de un
## círculo). Si la figura es máscara (`clip_children`), su contorno recorta a
## esas capas; en «solo recorte» la figura no se dibuja.
## Intersección de dos recortes (listas de contornos {"ops", "closed"}).
static func _intersect_subs(a: Array, b: Array) -> Array:
	var out: Array = []
	for sa in a:
		var pa := _sub_poly(sa)
		for sb in b:
			var pb := _sub_poly(sb)
			if pa.size() < 3 or pb.size() < 3:
				continue
			for r in Geometry2D.intersect_polygons(pa, pb):
				out.append(_poly_sub(r))
	if out.is_empty():   # no se cruzan: nada visible
		out.append(_poly_sub(PackedVector2Array([Vector2.ZERO, Vector2(0.001, 0), Vector2(0, 0.001)])))
	return out

## Contorno → polígono (curvas en 12 tramos).
static func _sub_poly(sub: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var last := Vector2.ZERO
	for o in sub["ops"]:
		match o[0]:
			"M", "L":
				last = o[1]
				out.append(last)
			"C":
				var p0 := last
				for i in range(1, 13):
					var t := i / 12.0
					var u := 1.0 - t
					out.append(p0 * u * u * u + o[1] * 3.0 * u * u * t + o[2] * 3.0 * u * t * t + o[3] * t * t * t)
				last = o[3]
	return out

static func _poly_sub(p: PackedVector2Array) -> Dictionary:
	var ops: Array = [["M", p[0]]]
	for i in range(1, p.size()):
		ops.append(["L", p[i]])
	return {"ops": ops, "closed": true}

static func _child_layers(n: Node, n0: int, inv: Transform2D, op: float, out: Dictionary) -> void:
	if n.has_method("get_source_shapes"):   # booleano vivo: sus hijos son operandos
		return
	var items: Array = out["items"]
	var n1 := items.size()
	for ch in n.get_children():
		_walk(ch, inv, op, out)
	var mode: int = n.get("clip_children") if "clip_children" in n else 0
	if mode == CanvasItem.CLIP_CHILDREN_DISABLED or items.size() == n1:
		return
	# texto en trazado: recorta el relleno de sus letras, su contorno o los dos
	var pt_by: String = load("res://script_gdscript/shapes/mask_mode.gd").mode_of(n) if n.has_meta("brush_ref") else ""
	var subs: Array = []
	for i in range(n0, n1):
		# texto con trazo: trazo y letras son el MISMO contorno; los dos juntos en
		# «par-impar» se anulaban y el contenido desaparecía (2026-12-23)
		if n.has_meta("shape_type") and items[i]["t"] == "path" and items[i]["fill"] == null:
			continue
		if items[i]["t"] == "path" and (pt_by in ["", "both"] or (int(items[i].get("edge", 0)) == 1) == (pt_by == "stroke")):
			subs.append_array(items[i]["subs"])
	if subs.is_empty():
		return
	var clip := {"subs": subs, "evenodd": range(n0, n1).any(func(i: int) -> bool: return items[i]["t"] == "path" and items[i]["evenodd"])}
	# el TRAZO de una figura o de un texto normal también recorta (mask_mode.gd)
	var by: String = String(n.get_meta("mask_by", ""))
	var texto := n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text")
	if pt_by == "" and by in ["stroke", "both"] and (texto or n is VectorShape or n is Path2D):
		var band := _mask_band(n, items, n0, n1, inv)
		if not band.is_empty():
			clip = {"subs": band if by == "stroke" else _same_way(subs, band) + band, "evenodd": false}
			subs = clip["subs"]
	# VAL-43: máscaras ANIDADAS → el recorte es la INTERSECCIÓN de la interior
	# con esta (antes mandaba solo la interior). Una intersección por recorte
	# interior distinto, para que los elementos sigan agrupados igual.
	var combined := {}
	for i in range(n1, items.size()):
		var inner = items[i].get("clip")
		if inner == null:
			items[i]["clip"] = clip
		else:
			var key: int = inner.get_instance_id() if inner is Object else hash(inner)
			if not combined.has(key):
				combined[key] = {"subs": _intersect_subs(inner["subs"], subs)}
			items[i]["clip"] = combined[key]
	# «solo recorte»: la máscara no se dibuja… salvo un TEXTO, que en el lienzo
	# sigue viéndose (recorta con sus letras y su texto queda dentro)
	var is_text := texto
	if load("res://script_gdscript/shapes/mask_fill.gd").wants(n):
		# «trazos» en un texto: sus letras, encima del contenido
		for i in range(n0, n1):
			if items[i]["t"] == "path" and items[i]["fill"] != null and int(items[i].get("edge", 0)) == 0:
				items.append((items[i] as Dictionary).duplicate())
	if mode == CanvasItem.CLIP_CHILDREN_ONLY and not is_text:
		for i in range(n1 - 1, n0 - 1, -1):
			items.remove_at(i)
	elif not is_text and pt_by == "" and MaskStrokeX.wants(n) and not MaskStrokeX.fill_behind(n):
		# el borde de la máscara va ENCIMA de lo recortado (mask_stroke.gd)
		for i in range(n0, n1):
			var it: Dictionary = items[i]
			if it["t"] != "path" or (it["stroke"] == null and not it.has("is_stroke")):
				continue
			var top := it.duplicate()
			if not it.has("is_stroke"):
				top.merge({"fill": null, "grad": null, "pattern": null, "shadow": null, "behind": false}, true)
			items.append(top)

## Zona que ocupa el trazo de una máscara (figura, trazado o texto), en la página.
static func _mask_band(n: Node, items: Array, n0: int, n1: int, inv: Transform2D) -> Array:
	var xf: Transform2D = inv * (n as Node2D).get_global_transform()
	if n is VectorShape or n is Path2D:
		if float(n.get("stroke_width")) <= 0.0:
			return []
		for i in range(n1 - 1, n0 - 1, -1):
			var it: Dictionary = items[i]
			if it["t"] != "path":
				continue
			if it.has("is_stroke") and it["fill"] != null:
				return it["subs"]   # ya es el contorno del trazo (discontinuo, ancho variable…)
			if it["stroke"] != null:
				return _stroke_outline(n, it["subs"], xf, not (n is Path2D) or bool(n.get("closed")))
		return []
	var dl = n.get_node_or_null("DisplayLabel")
	if dl == null or not dl.has_method("has_stroke") or not dl.has_stroke():
		return []
	var out: Array = []
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl._outline_fs)))
	var m: Transform2D = xf * (dl as CanvasItem).get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	var w: float = dl.stroke_width() * float(dl._outline_fs) / float(maxi(1, int(dl.base_font_size)))
	for st in dl._cached_strokes:
		for c in st["contours"]:
			var ring := PackedVector2Array(c)
			if ring.size() < 3:
				continue
			if not ring[0].is_equal_approx(ring[-1]):
				ring.append(ring[0])
			var g := StrokeGeomX.build(ring, true, 0, w, 0, 0, PackedVector2Array(), 2.0, 2.0)
			out.append_array(_lines(m, _mesh_outline(g["points"], g["indices"], w * 0.004), true))
	return out

## `subs` girados en el mismo sentido que `like`: juntos, sin huecos («nonzero»).
static func _same_way(subs: Array, like: Array) -> Array:
	var big := func(list: Array) -> float:
		var best := 0.0
		for s in list:
			var p := _sub_poly(s)
			var a := 0.0
			for i in p.size():
				a += p[i].cross(p[(i + 1) % p.size()])
			if absf(a) > absf(best):
				best = a
		return best
	if (big.call(subs) >= 0.0) == (big.call(like) >= 0.0):
		return subs
	return subs.map(func(s) -> Dictionary:
		var p := _sub_poly(s)
		p.reverse()
		return _poly_sub(p))

static func _note_raster_only(n: Node, out: Dictionary) -> void:
	var w: PackedStringArray = out["warnings"]
	if n.has_meta("custom_shader") and n.get_meta("custom_shader") is Dictionary and not (n.get_meta("custom_shader") as Dictionary).is_empty():
		_warn(w, "shaders")
	if n.has_meta("filters") and n.get_meta("filters") is Array and not (n.get_meta("filters") as Array).is_empty():
		_warn(w, "filtros")
	for fx in effects_of(n):
		if String(fx.get("type", "")) != "Drop Shadow" and not PathFxX.is_shape_fx(String(fx.get("type", ""))):
			_warn(w, "efectos")

static func _warn(w: PackedStringArray, what: String) -> void:
	if not (what in w):
		w.append(what)

static func _scale_of(xf: Transform2D) -> float:
	return sqrt(absf(xf.determinant()))

## Primitiva de contorno. `subs`: [{ops: [...], closed}]
static func _item(subs: Array, fill: Variant, stroke: Variant, width: float, op: float, cap: int, evenodd: bool) -> Dictionary:
	return {"t": "path", "subs": subs, "fill": fill, "stroke": stroke, "width": width,
		"opacity": op, "cap": cap, "evenodd": evenodd, "grad": null, "sgrad": null, "shadow": null,
		"join": 1, "miter": 4.0}

## PATRÓN de relleno (patterns.gd): el SVG del motivo (o su imagen) y su
## transformación en el espacio de la página. En SVG se escribe como
## <pattern>; los formatos sin patrones (PDF, EPS) usan su color medio.
static func _add_pattern(it: Dictionary, n: Node, xf: Transform2D) -> void:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	# degradado de malla: por ahora, su color medio en los formatos vectoriales
	var MFx = load("res://script_gdscript/shapes/mesh_fill.gd")
	if MFx.has(n) and it.get("fill") != null:
		it["fill"] = MFx.average_color(MFx.of(n))
	if P.has_stroke(n) and it.get("stroke") != null:
		var sp := _pattern_dict(P, P.fill_of(n, "stroke"), xf)
		if not sp.is_empty():
			it["spattern"] = sp
			it["stroke"] = P.average_color(String(P.fill_of(n, "stroke")["id"]))
	if not P.has_fill(n):
		return
	var pat := _pattern_dict(P, P.fill_of(n), xf)
	if pat.is_empty():
		return
	it["pattern"] = pat
	it["fill"] = P.average_color(String(P.fill_of(n)["id"]))

## {tile, xf, opacity, svg|png} del patrón `f` (relleno o trazo) o {}.
static func _pattern_dict(P, f: Dictionary, xf: Transform2D) -> Dictionary:
	var id := String(f["id"])
	var def: Dictionary = P.get_def(id)
	var tsz: Vector2 = P.tile_size(def)
	var pat := {"tile": tsz, "xf": xf * P.tile_xform(f), "opacity": float(f.get("opacity", 1.0))}
	if P.is_raster(def):
		var tex: Texture2D = P.texture(id, 4.0)
		var img := tex.get_image() if tex else null
		if img == null:
			return {}
		img = img.duplicate()
		img.clear_mipmaps()
		pat["png"] = Marshalls.raw_to_base64(img.save_png_to_buffer())
	else:
		pat["svg"] = P.tile_svg(def)
	return pat

const _JOIN_NAMES := ["miter", "round", "bevel"]

## Unión del trazo (UX-08): 0 inglete, 1 redonda, 2 bisel (= códigos de PDF/PS).
static func _add_join(it: Dictionary, n: Node) -> void:
	if "stroke_join" in n:
		it["join"] = clampi(int(n.get("stroke_join")), 0, 2)
		it["miter"] = clampf(float(n.get("stroke_miter_limit")), 1.0, 50.0) if "stroke_miter_limit" in n else 4.0

## Atributos SVG de la unión.
static func _svg_join(it: Dictionary) -> String:
	var j := clampi(int(it.get("join", 1)), 0, 2)
	var out := ' stroke-linejoin="%s"' % _JOIN_NAMES[j]
	if j == 0:
		out += ' stroke-miterlimit="%s"' % _n(float(it.get("miter", 4.0)))
	return out

## Relleno degradado de una figura o un trazado: lineal y circular van como
## degradado; los demás devuelven una imagen recortada ({} si no hace falta).
static func _add_fill_grad(it: Dictionary, s: Node, subs: Array, xf: Transform2D, op: float) -> Dictionary:
	var img_item := {}
	if s.has_gradient_fill() and it.get("pattern") == null:
		var bb := _local_bounds(subs, xf)
		var unit := xf * Transform2D(Vector2(bb.size.x, 0.0), Vector2(0.0, bb.size.y), bb.position)
		if s.fill_gradient_type in [0, 1]:
			var k := Vector2.ONE   # círculo: redondo aunque la caja sea alargada
			if s.fill_gradient_type == 1 and bb.size.x > 0.001 and bb.size.y > 0.001:
				k = bb.size / maxf(bb.size.x, bb.size.y)
			it["grad"] = {"type": s.fill_gradient_type, "angle": s.fill_gradient_angle, "stops": _stops(s.fill_gradient),
				"m": unit * Transform2D(Vector2(1.0 / k.x, 0.0), Vector2(0.0, 1.0 / k.y), Vector2.ZERO),
				"p0": s.get_gradient_p0_norm() * k, "p1": s.get_gradient_p1_norm() * k}
			it["fill"] = s.fill_gradient.get_color(0)
		else:
			# cónico, rombo…: ningún formato lo tiene → imagen recortada por la figura
			var gi := _grad_image(s)
			it["fill"] = s.fill_gradient.sample(0.5)
			if gi:
				img_item = {"t": "image", "xf": xf * Transform2D(0.0, bb.position), "size": bb.size, "image": gi,
					"opacity": op, "clip": {"subs": subs, "evenodd": it["evenodd"]}}
				it["fill"] = null
	return img_item

static func _shape(s: VectorShape, xf: Transform2D, op: float, out: Dictionary) -> void:
	var subs: Array = []
	var ring: Array = []   # línea del borde interior / exterior ([] = la de la figura)
	var grow := 0.0        # cuánto crece la caja para el borde alineado
	if s.stroke_width > 0.0 and s.stroke_align in [1, 2]:
		grow = s.stroke_width * (-1.0 if s.stroke_align == 1 else 1.0)
	var open_arc := false
	if s.has_method("has_shape_fx") and s.has_shape_fx():
		# efectos de forma: se exporta la forma resultante
		subs = _lines(xf, PathFxX.effective_geometry(s), true)
	elif s is VectorRectangle:
		# Esquinas inversas / chaflán / muesca: el contorno tal cual se dibuja.
		var plain: bool = int(s.get("corner_style")) == 0 and not s.corner_styles_mixed()
		subs = [_rect(xf, s.size, s.get_shape_corner_radii())] if plain else _lines(xf, [s.get_effect_points()], true)
		if grow != 0.0:
			var gs: Vector2 = (s.size + Vector2(grow, grow)).max(Vector2.ZERO)
			ring = [_rect(xf, gs, s.get_shape_corner_radii())] if plain \
				else _lines(xf, [s._generate_rounded_rect_vertices(Rect2(-gs / 2.0, gs))], true)
	elif s is VectorCircle and String(s.shape_mode) == "whole":
		subs = [_ellipse(xf, s.size / 2.0)]
		if grow != 0.0:
			ring = [_ellipse(xf, (s.size + Vector2(grow, grow)).max(Vector2.ZERO) / 2.0)]
	elif s is VectorCircle and String(s.shape_mode) == "arc":
		subs = _lines(xf, [s._cached_vertices()], false)   # línea abierta, sin relleno
		open_arc = true
	else:
		var polys: Array = s.get_evaluated_geometry()
		subs = _lines(xf, polys, true)
		if grow != 0.0 and s.has_method("_generate_vertices_for_size") and not (s is VectorCircle and s.is_full_ring()):
			ring = _lines(xf, [s._generate_vertices_for_size((s.size + Vector2(grow, grow)).max(Vector2.ZERO))], true)
	if subs.is_empty():
		return
	var fill: Variant = null
	if s.fill_color.a > 0.0 and not open_arc:
		fill = s.fill_color
	var stroke: Variant = null
	if s.stroke_width > 0.0 and (s.stroke_color.a > 0.0 or s.has_gradient_stroke()):
		stroke = s.stroke_color
	var it := _item(subs, fill, stroke, s.stroke_width * _scale_of(xf), op, 0, false)
	_add_pattern(it, s, xf)
	var img_item: Dictionary = _add_fill_grad(it, s, subs, xf, op) if not open_arc else {}
	_add_stroke_grad(it, s, xf)
	_add_dash(it, s, _scale_of(xf))
	_add_join(it, s)
	# TODAS las sombras proyectadas (antes solo quedaba la última)
	if (out.get("_raster", {}) as Dictionary).get(s.get_instance_id(), {}).is_empty():
		var shadows := _shadows_of(s, xf)
		if not shadows.is_empty():
			it["shadow"] = shadows
	var parts: Array = [it]
	if s is VectorRectangle and s.has_side_strokes():
		# un grosor por lado: banda entre dos contornos
		it["stroke"] = null
		var band := _item(_lines(xf, s.side_stroke_rings(Rect2(-s.size / 2.0, s.size)), true), s.stroke_color, null, 0.0, op, 0, true)
		band["is_stroke"] = true
		parts.append(band)
	else:
		parts = _split_stroke(it, s, xf, ring, not open_arc)
	if not img_item.is_empty():
		if parts.size() > 1 and parts[0].has("is_stroke"):
			parts.insert(1, img_item)   # trazo detrás del relleno
		else:
			parts.push_front(img_item)
	out["items"].append_array(parts)

## Sombras proyectadas activas del objeto.
static func _shadows_of(n: Node, xf := Transform2D.IDENTITY) -> Array:
	return _xf_shadows(effects_of(n).filter(func(fx) -> bool: return String(fx.get("type", "")) == "Drop Shadow"), xf)

## La sombra gira y crece con el objeto: su desplazamiento, en la página.
static func _xf_shadows(list: Array, xf: Transform2D) -> Array:
	if xf.x.is_equal_approx(Vector2.RIGHT) and xf.y.is_equal_approx(Vector2.DOWN):
		return list
	return list.map(func(fx: Dictionary) -> Dictionary:
		var d := fx.duplicate()
		var o := xf.basis_xform(Vector2(float(fx.get("offset_x", 4.0)), float(fx.get("offset_y", 4.0))))
		d.merge({"offset_x": o.x, "offset_y": o.y, "blur": float(fx.get("blur", 6.0)) * _scale_of(xf)}, true)
		return d)

## Efectos activos (figuras: propiedad; textos, imágenes y grupos: meta).
static func effects_of(n: Node) -> Array:
	var list: Variant = n.get("effects") if "effects" in n else n.get_meta("effects", [])
	if not (list is Array):
		return []
	return (list as Array).filter(func(fx) -> bool: return fx is Dictionary and bool(fx.get("enabled", true)))

## Caja de `subs` en coordenadas del objeto (sin su giro ni su escala).
static func _local_bounds(subs: Array, xf: Transform2D) -> Rect2:
	var bb := _subs_bounds(subs) if absf(xf.determinant()) < 1e-9 else _subs_bounds(_xf_subs(subs, xf.affine_inverse()))
	bb.size = bb.size.max(Vector2(0.001, 0.001))
	return bb

## Paradas [posición, color] que cualquier formato interpola igual que el
## lienzo: los degradados a saltos o suavizados se expresan con más paradas.
static func _stops(g: Gradient) -> Array:
	var out: Array = []
	var n := g.get_point_count()
	if g.interpolation_mode == Gradient.GRADIENT_INTERPOLATE_CONSTANT:
		for i in n:
			if i > 0:
				out.append([g.get_offset(i), g.get_color(i - 1)])
			out.append([g.get_offset(i), g.get_color(i)])
		return out
	if g.interpolation_mode == Gradient.GRADIENT_INTERPOLATE_CUBIC or g.interpolation_color_space != Gradient.GRADIENT_COLOR_SPACE_SRGB:
		for i in 33:
			out.append([i / 32.0, g.sample(i / 32.0)])
		return out
	for i in n:
		out.append([g.get_offset(i), g.get_color(i)])
	return out

static func _grad_image(s: Node) -> Image:
	var tex: Texture2D = s._ensure_grad_tex()
	if tex is GradientTexture2D:
		tex = tex.duplicate()
		tex.width = 1024
		tex.height = 1024
	return tex.get_image() if tex else null

## Borde alineado, de grosor variable o con un estilo que los formatos no
## conocen (doble, ondulado, vías…): va en su propia figura. `ring`: línea por
## la que corre el borde ([] = el contorno). Devuelve los elementos en orden.
static func _split_stroke(it: Dictionary, n: Node, xf: Transform2D, ring: Array, closed: bool) -> Array:
	if it["stroke"] == null:
		return [it]
	var special := _stroke_is_special(n)
	# patrón o degradado en el trazo: PDF lo rellena con el contorno del trazo
	# (varios visores no saben trazar con un degradado: esquinas cortadas)
	var patterned: bool = it.has("spattern") or it.get("sgrad") != null
	if ring.is_empty() and not special and not patterned:
		return [it]
	var line: Array = ring if not ring.is_empty() else it["subs"]
	var outline: Array = _stroke_outline(n, line, xf, closed) if special or patterned else []
	if ring.is_empty() and not special:
		it["stroke_outline"] = outline   # PDF: recorta el patrón con el trazo
		return [it]
	var st := it.duplicate()
	st.merge({"subs": line, "fill": null, "grad": null, "pattern": null, "shadow": null, "behind": false}, true)
	st["is_stroke"] = true
	if special:
		if outline.is_empty():
			return [it]
		st.merge({"subs": outline, "fill": it["stroke"], "stroke": null, "grad": it["sgrad"], "sgrad": null,
			"pattern": it.get("spattern"), "evenodd": false, "width": 0.0}, true)
		st.erase("spattern")
		st.erase("dash")
	elif patterned:
		st["stroke_outline"] = outline
	it["stroke"] = null
	it["sgrad"] = null
	it.erase("spattern")
	if it["fill"] == null and it["shadow"] == null and it["grad"] == null:
		return [st]
	return [st, it] if bool(it.get("behind", false)) else [it, st]

static func _stroke_is_special(n: Node) -> bool:
	if not ("stroke_style" in n):
		return false
	if int(n.get("stroke_style")) >= 3:
		return true
	if "stroke_profile" in n and not StrokeProfileX.is_uniform(n.get("stroke_profile")):
		return true
	if "stroke_bias" in n and not StrokeProfileX.is_symmetric(n.get("stroke_bias")):
		return true
	return n is VectorPath and not bool(n.closed) and int(n.stroke_cap_start) != int(n.stroke_cap_end)

## Contorno del trazo TAL COMO se dibuja en el lienzo (StrokeGeom), en la página.
static func _stroke_outline(n: Node, line: Array, xf: Transform2D, closed: bool) -> Array:
	if absf(xf.determinant()) < 1e-9:
		return []
	var out: Array = []
	var inv := xf.affine_inverse()
	for sub in _xf_subs(line, inv):
		var pts := _flatten(sub["ops"])
		if pts.size() < 2:
			continue
		var style := int(n.get("stroke_style"))
		var prof: PackedVector2Array = n.get("stroke_profile")
		var c0 := 0
		var c1 := 0
		if n is VectorPath:
			var sp: Array = n._style_and_profile()
			style = int(sp[0])
			prof = sp[1]
			c0 = int(n.stroke_cap_start)
			c1 = int(n.stroke_cap_end)
		elif closed:
			pts.append(pts[0])
		var m := StrokeGeomX.build(pts, closed, style, float(n.get("stroke_width")), c0, c1, prof,
			maxf(float(n.get("stroke_dash_len")), 2.0), maxf(float(n.get("stroke_dash_gap")), 2.0),
			int(n.get("stroke_join")), float(n.get("stroke_miter_limit")), float(n.get("stroke_dash_offset")),
			n.get("stroke_dash_pattern"), n.get("stroke_bias"))
		out.append_array(_lines(xf, _mesh_outline(m["points"], m["indices"], float(n.get("stroke_width")) * 0.004), true))
	return out

## Malla de triángulos → sus contornos exteriores (relleno «nonzero»): fuera
## las aristas que comparten dos triángulos; las que quedan se encadenan.
static func _mesh_outline(pts: PackedVector2Array, idx: PackedInt32Array, tol: float) -> Array:
	var ids := {}
	var pos := PackedVector2Array()
	var vid := PackedInt32Array()
	for p in pts:
		var key := Vector2i((p * 512.0).round())
		if not ids.has(key):
			ids[key] = pos.size()
			pos.append(p)
		vid.append(ids[key])
	var edges := {}   # Vector2i(a, b) → veces
	for t in range(0, idx.size() - 2, 3):
		var a := vid[idx[t]]
		var b := vid[idx[t + 1]]
		var c := vid[idx[t + 2]]
		var area := (pos[b] - pos[a]).cross(pos[c] - pos[a])
		if a == b or b == c or a == c or absf(area) < 1e-7:
			continue
		if area < 0.0:
			var x := b
			b = c
			c = x
		for e: Vector2i in [Vector2i(a, b), Vector2i(b, c), Vector2i(c, a)]:
			var rev := Vector2i(e.y, e.x)
			if edges.has(rev):
				if edges[rev] == 1:
					edges.erase(rev)
				else:
					edges[rev] -= 1
			else:
				edges[e] = int(edges.get(e, 0)) + 1
	var next := {}
	for e: Vector2i in edges:
		for k in int(edges[e]):
			(next.get_or_add(e.x, []) as Array).append(e.y)
	var out: Array = []
	for start in next:
		while not (next[start] as Array).is_empty():
			var ring := PackedVector2Array()
			var cur: int = start
			while next.has(cur) and not (next[cur] as Array).is_empty():
				ring.append(pos[cur])
				cur = (next[cur] as Array).pop_back()
				if cur == start:
					break
			if ring.size() >= 3:
				out.append(_simplify_ring(ring, maxf(tol, 0.002)))
	return out

static func _path2d(p: Path2D, xf: Transform2D, op: float, out: Dictionary) -> void:
	if p.curve == null or p.curve.point_count < 2:
		return
	var closed: bool = bool(p.get("closed")) if "closed" in p else false
	var subs: Array = [_curve(xf, p.curve, closed)]
	var shape_fx: bool = p.has_method("has_shape_fx") and p.has_shape_fx()
	if shape_fx:
		# efectos de forma: la forma resultante (Desplazar cierra los abiertos)
		closed = closed or PathFxX._offset_closes(p)
		subs = _lines(xf, PathFxX.effective_geometry(p), closed)
	# VAL-20: con puntas de flecha, el cuerpo sale recortado bajo la punta
	# (como en el lienzo) y las puntas se añaden después como figuras.
	var ptr_s: int = int(p.get("stroke_pointer_start")) if "stroke_pointer_start" in p else 0
	var ptr_e: int = int(p.get("stroke_pointer_end")) if "stroke_pointer_end" in p else 0
	var has_ptr := not shape_fx and not closed and (ptr_s > 0 or ptr_e > 0) and p.has_method("_trim_for_pointers")
	var line_pts := PackedVector2Array()
	if has_ptr:
		line_pts = StrokeGeomX.curve_points(p.curve)
		subs = _lines(xf, [p._trim_for_pointers(line_pts)], false)
	var evenodd: bool = shape_fx and closed and subs.size() > 1 and PathFxX.even_odd(p)
	if "subpaths" in p and not shape_fx:
		for c in p.get("subpaths"):
			if c is Curve2D and c.point_count >= 2:
				subs.append(_curve(xf, c, closed))   # abierto: más líneas
				evenodd = closed and int(p.get("fill_rule")) == 0
	var fc: Color = p.get("fill_color") if "fill_color" in p else Color(0, 0, 0, 0)
	var sc: Color = p.get("stroke_color") if "stroke_color" in p else Color.BLACK
	var sw: float = float(p.get("stroke_width")) if "stroke_width" in p else 2.0
	var cap: int = int(p.get("stroke_cap_end")) if "stroke_cap_end" in p else 0
	var fill: Variant = null
	if closed and fc.a > 0.0:
		fill = fc
	var stroke: Variant = null
	if sw > 0.0 and (sc.a > 0.0 or (p.has_method("has_gradient_stroke") and p.has_gradient_stroke())):
		stroke = sc
	var pit := _item(subs, fill, stroke, sw * _scale_of(xf), op, cap, evenodd)
	var img_item := {}
	if closed:
		_add_pattern(pit, p, xf)
		if p.has_method("has_gradient_fill"):
			img_item = _add_fill_grad(pit, p, subs, xf, op)
	_add_stroke_grad(pit, p, xf)
	_add_dash(pit, p, _scale_of(xf))
	_add_join(pit, p)
	if (out.get("_raster", {}) as Dictionary).get(p.get_instance_id(), {}).is_empty():
		var shadows := _shadows_of(p, xf)
		if not shadows.is_empty() and not has_ptr:
			pit["shadow"] = shadows
	var parts := _split_stroke(pit, p, xf, [], closed)
	if not img_item.is_empty():
		parts.insert(1 if parts.size() > 1 and parts[0].has("is_stroke") else 0, img_item)
	out["items"].append_array(parts)
	if has_ptr and stroke != null and line_pts.size() >= 2:
		var sz: float = p._pointer_size()
		var col: Color = p._render_width_color()[1] if p.has_method("_render_width_color") else sc
		var k := _scale_of(xf)
		for end in [[ptr_s, true], [ptr_e, false]]:
			if int(end[0]) <= 0:
				continue
			var at: Vector2 = line_pts[0] if end[1] else line_pts[line_pts.size() - 1]
			for m in StrokeMarkersX.outline(at, p._end_dir(line_pts, end[1], sz), int(end[0]), sz, p._pointer_line_width(end[1])):
				if m["fill"]:
					out["items"].append(_item(_lines(xf, [m["pts"]], true), col, null, 0.0, op, 0, false))
				else:
					out["items"].append(_item(_lines(xf, [m["pts"]], m["closed"]), null, col, float(m["w"]) * k, op, 1, false))

## Trazo discontinuo (1) o punteado (2) → "dash": [trazo, hueco] ya escalados.
## El punteado se exporta como trazos de largo 0 con remate redondo.
const StrokeGeomX = preload("res://script_gdscript/shapes/stroke_geom.gd")
const PathFxX = preload("res://script_gdscript/shapes/path_fx.gd")
const StrokeProfileX = preload("res://script_gdscript/shapes/stroke_profile.gd")
const MaskStrokeX = preload("res://script_gdscript/shapes/mask_stroke.gd")
const StrokeMarkersX = preload("res://script_gdscript/shapes/stroke_markers.gd")
## Puntos (PDF/EPS, 72 por pulgada) por px del documento (96 por pulgada).
const PT_PER_PX := 0.75
const PageFieldsX = preload("res://script_gdscript/text/page_fields.gd")

## Guiones como texto: «a b c d».
static func _dash_list(it: Dictionary, sep: String = " ") -> String:
	var parts: Array[String] = []
	for v in it["dash"]:
		parts.append(_n(float(v)))
	return sep.join(parts)

static func _add_dash(it: Dictionary, n: Node, k: float) -> void:
	if "stroke_behind_fill" in n and bool(n.get("stroke_behind_fill")):
		it["behind"] = true
	if it["stroke"] == null or not ("stroke_style" in n):
		return
	var style := int(n.get("stroke_style"))
	var w := float(n.get("stroke_width"))
	if style == 1:
		it["dash"] = [maxf(float(n.get("stroke_dash_len")), 2.0) * k, maxf(float(n.get("stroke_dash_gap")), 2.0) * k]
		# UX-18: patrón personalizado y desfase.
		var pat = n.get("stroke_dash_pattern") if "stroke_dash_pattern" in n else null
		if pat is PackedFloat32Array and (pat as PackedFloat32Array).size() >= 2:
			var arr: Array = []
			for v in StrokeGeomX.custom_pattern(pat, 12.0, 8.0):
				arr.append(float(v) * k)
			it["dash"] = arr
		if "stroke_dash_offset" in n:
			it["dash_offset"] = float(n.get("stroke_dash_offset")) * k
	elif style == 2:
		it["dash"] = [0.0, maxf(float(n.get("stroke_dash_gap")) + w, w * 2.5) * k]
		it["cap"] = 1

## Degradado del trazo sobre la caja del propio trazo (como stroke_paint.gd),
## en coordenadas del objeto: `m` lo lleva a la página.
static func _add_stroke_grad(it: Dictionary, n: Node, xf: Transform2D) -> void:
	if it["stroke"] == null or not n.has_method("has_gradient_stroke") or not n.has_gradient_stroke():
		return
	var g: Gradient = n.stroke_gradient
	var bb := _local_bounds(it["subs"], xf).grow(float(n.get("stroke_width")) * 0.5)
	var ctr := bb.get_center()
	var a := ctr
	var b := ctr + Vector2(maxf(bb.size.length() * 0.5, 0.001), 0.0)
	if int(n.stroke_gradient_type) != 1:
		var dir := Vector2.from_angle(float(n.stroke_gradient_angle))
		var hi := 0.001
		for k in [bb.position, Vector2(bb.position.x, bb.end.y)]:
			hi = maxf(hi, absf((k - ctr).dot(dir)))
		a = ctr - dir * hi
		b = ctr + dir * hi
	it["sgrad"] = {"type": int(n.stroke_gradient_type), "angle": float(n.stroke_gradient_angle), "stops": _stops(g), "m": xf, "p0": a, "p1": b}
	it["stroke"] = g.get_color(0)

static func _sprite(sp: Sprite2D, xf: Transform2D, op: float, out: Dictionary) -> void:
	if sp.texture == null:
		return
	var img := sp.texture.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	var size := Vector2(img.get_size())
	var origin := sp.offset - (size / 2.0 if sp.centered else Vector2.ZERO)
	out["items"].append({"t": "image", "xf": xf * Transform2D(0.0, origin), "size": size, "image": img, "opacity": op})

static func _text(n: Node, xf: Transform2D, op: float, out: Dictionary) -> void:
	# efectos de forma: las letras DEFORMADAS como figuras (con sus huecos)
	var TSF = load("res://script_gdscript/text/text_shape_fx.gd")
	if TSF.has_shape(n):
		var tf = n.get_node_or_null("TextFx")
		var geo = tf._geom() if tf else null
		if geo and geo.has_method("glyph_shapes"):
			var runs: Array = geo._effective_runs()
			var base: Color = n.get_meta("text_color") if n.has_meta("text_color") and n.get_meta("text_color") is Color else Color.BLACK
			for gl in geo.glyph_shapes():
				var c := base
				var ri: int = gl["run"]
				if ri >= 0 and ri < runs.size() and runs[ri] is Dictionary and runs[ri].has("color"):
					c = runs[ri]["color"]
				var polys: Array = (gl["outers"] as Array) + (gl["holes"] as Array)
				if not polys.is_empty():
					out["items"].append(_item(_lines(xf, polys, true), c, null, 0.0, op, 0, true))
			return
	# Texto con PATRÓN o que es MÁSCARA: las letras como contornos (el patrón
	# las rellena y la máscara recorta con ellas). Antes salía el texto negro
	# y el contenido de la máscara entero, sin recortar (2026-12-21).
	if _text_as_outlines(n, xf, op, out):
		return
	# ESCRITURA VERTICAL: las letras tal como las coloca el motor nativo
	# (columnas de derecha a izquierda), ya en curvas
	if String(n.get_meta("text_orientation", "horizontal")) == "vertical" and _vertical_text(n, xf, op, out):
		return
	var txt := String(n.get_meta("text", ""))
	var dl := n.get_node_or_null("DisplayLabel") as Label
	if txt == "" and dl:
		txt = dl.text
	txt = PageFieldsX.resolve(txt, n)   # VAL-01: {pág} / {total} → números
	if txt.strip_edges() == "":
		return
	var col: Color = n.get_meta("text_color") if n.has_meta("text_color") else Color.BLACK
	# la fuente REAL del texto (FontCore la resuelve en la etiqueta): para
	# convertir el texto a curvas con su forma exacta
	var font: Font = dl.get_theme_font(&"font") if dl else null
	var it := {"t": "text", "xf": xf, "text": txt, "size": float(n.get_meta("font_size", 24)), "font": font,
		"color": col, "family": String(n.get_meta("font_family", "sans-serif")),
		"bold": int(n.get_meta("font_weight", 400)) >= 600, "italic": bool(n.get_meta("font_italic", false)),
		"line_height": 1.2 + float(n.get_meta("line_spacing", 0)) / 100.0, "opacity": op}
	_native_layout(it, n, txt)
	if (out.get("_raster", {}) as Dictionary).get(n.get_instance_id(), {}).is_empty():
		var shadows := _shadows_of(n)
		if not shadows.is_empty():
			it["shadow"] = shadows
	out["items"].append(it)

## El texto tal como lo coloca el motor nativo: líneas ya ajustadas al marco
## (con sangrías, alineación, columnas y marcas de lista) para el SVG, y los
## contornos de cada letra para PDF / EPS / «a curvas». Sin esto un párrafo de
## 300 px salía en una sola línea de 800 (2026-12-22).
static func _native_layout(it: Dictionary, n: Node, txt: String) -> void:
	var vrt = n.get_node_or_null("VectorRichText")
	if vrt == null or not vrt.has_method("get_line_data") or String(vrt.get_text()) != txt:
		return
	var local: Transform2D = (vrt as CanvasItem).get_transform()
	var dl = n.get_node_or_null("DisplayLabel")
	var base_w := int(n.get_meta("font_weight", 400))
	var runs: Array = n.get_meta("runs", [])
	if TextRuns.runs_len(runs) != txt.length():
		runs = [{"length": txt.length()}]
	var fill_align := String(n.get_meta("text_align", "left")) == "fill"
	var lines: Array = []
	for ld: Dictionary in vrt.get_line_data():
		var a := int(ld["start"])
		var b := int(ld["end"])
		var p: Vector2 = local * Vector2(ld["x"], ld["y"])
		var line := {"x": p.x, "y": p.y, "w": float(ld["w"]), "ascent": float(ld["ascent"]), "descent": float(ld["descent"]), "start": a}
		var chunks: Array = []
		if ld.has("marker"):
			chunks = _line_chunks(runs, a, a + 1, txt, base_w)
			if chunks.is_empty():
				continue
			# de derecha a izquierda: marcas de dirección, para que «1.» se lea «.1»
			var rtl := "\u200f" if vrt.get_list_margins().y > 0.0 else ""
			chunks[0]["text"] = rtl + String(ld["marker"]) + rtl
			line["marker"] = true
			if ld.has("leader"):
				line["leader"] = true   # relleno de un tabulador
		elif ld.has("segs"):
			# con tabuladores: cada trozo es una línea con su propio sitio
			for sg: Array in ld["segs"]:
				var ch := _line_chunks(runs, sg[0], sg[1], txt, base_w)
				if ch.is_empty() or txt.substr(sg[0], sg[1] - sg[0]).strip_edges() == "":
					continue
				var part := line.duplicate()
				part["x"] = (local * Vector2(sg[2], ld["y"])).x
				part["w"] = float(sg[3])
				part["start"] = int(sg[0])
				part["seg"] = int(sg[0]) > a
				part["chunks"] = ch
				part["text"] = "".join(ch.map(func(c: Dictionary) -> String: return c["text"]))
				lines.append(part)
			continue
		else:
			var raw := txt.substr(a, b - a)
			b -= raw.length() - raw.rstrip(" \n\t").length()
			chunks = _line_chunks(runs, a, b, txt, base_w)
			if chunks.is_empty():
				continue
			if ld.has("cap"):
				line["cap"] = true
				for c: Dictionary in chunks:
					c["size"] = float(ld["cap"])
			elif fill_align and int(ld["end"]) < txt.length() and not raw.ends_with("\n") and txt[int(ld["end"])] != "\n":
				line["justify"] = true
		line["chunks"] = chunks
		line["text"] = "".join(chunks.map(func(c: Dictionary) -> String: return c["text"]))
		lines.append(line)
	it["lines"] = lines
	it["glyphs"] = vrt.get_glyph_outlines()
	it["local"] = local
	var kinds := {}
	for g: Dictionary in it["glyphs"]:
		kinds[[g["stroke_color"], float(g["stroke_width"])] if float(g["stroke_width"]) > 0.001 and (g["stroke_color"] as Color).a > 0.001 else null] = true
	if kinds.size() > 1:
		it["mixed_stroke"] = true   # trazo distinto por tramos: en SVG, curvas
	elif kinds.size() == 1 and kinds.keys()[0] != null:
		it["text_stroke"] = [kinds.keys()[0][0], float(kinds.keys()[0][1]) * _scale_of(local)]
	if dl and dl.has_method("letter_spacing_world"):
		it["spacing"] = dl.letter_spacing_world()

## Trozos [a, b) del texto con su estilo: {text, color, bold, italic, size}
## (color y tamaño, solo si el tramo tiene los suyos).
static func _line_chunks(runs: Array, a: int, b: int, txt: String, base_w: int) -> Array:
	var out: Array = []
	var pos := 0
	for r: Dictionary in runs:
		var i := maxi(a, pos)
		pos += int(r.get("length", 0))
		var j := mini(b, pos)
		if i < j:
			out.append({"text": txt.substr(i, j - i), "color": r.get("color"), "italic": r.get("italic"),
				"bold": TextRuns.run_weight(r, base_w) >= 600, "size": float(r.get("size", 0.0))})
	return out

## Líneas de un elemento de texto: las del motor o, sin ellas, una por salto.
static func _item_lines(it: Dictionary) -> Array:
	if it.has("lines"):
		return it["lines"]
	var out: Array = []
	var size := float(it["size"])
	var i := 0
	for l in String(it["text"]).split("\n"):
		out.append({"x": 0.0, "y": size * 0.8 + i * size * float(it["line_height"]), "w": l.length() * size * 0.6,
			"ascent": size * 0.8, "descent": size * 0.4, "text": l})
		i += 1
	return out

static func _text_as_outlines(n: Node, xf: Transform2D, op: float, out: Dictionary) -> bool:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var masked := "clip_children" in n and int(n.get("clip_children")) != 0
	if not masked and not P.has_fill(n):
		return false
	var dl = n.get_node_or_null("DisplayLabel")
	if dl == null or not dl.has_method("_get_triangle_polys"):
		return false
	dl._get_triangle_polys()   # hornea los contornos si hace falta
	var polys: Array = []
	for st in dl._cached_strokes:
		polys.append_array(st["contours"])
	if polys.is_empty():
		return false
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl._outline_fs)))
	var m: Transform2D = xf * (dl as CanvasItem).get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	var col: Color = n.get_meta("text_color") if n.has_meta("text_color") and n.get_meta("text_color") is Color else Color.BLACK
	# trazo del texto: detrás del relleno, como en el lienzo
	if dl.has_method("has_stroke") and dl.has_stroke():
		var sw: float = dl.stroke_width() * float(dl._outline_fs) / float(maxi(1, int(dl.base_font_size)))
		out["items"].append(_item(_lines(m, polys, true), null, dl.stroke_color(), sw * _scale_of(m), op, 0, true))
	var it := _item(_lines(m, polys, true), col, null, 0.0, op, 0, true)
	_add_pattern(it, n, xf)
	out["items"].append(it)
	return true

## Contorno de una letra del motor nativo → subtrazados de curvas.
static func _glyph_curves(o: Dictionary, m: Transform2D) -> Array:
	var subs: Array = []
	for sd in o["subs"]:
		var A: PackedVector2Array = sd["anchors"]
		var I: PackedVector2Array = sd["ins"]
		var O: PackedVector2Array = sd["outs"]
		if A.size() < 2:
			continue
		var ops: Array = [["M", m * A[0]]]
		for k in A.size():
			var k2 := (k + 1) % A.size()
			ops.append(["C", m * (A[k] + O[k]), m * (A[k2] + I[k2]), m * A[k2]])
		subs.append({"ops": ops, "closed": true})
	return subs

static func _vertical_text(n: Node, xf: Transform2D, op: float, out: Dictionary) -> bool:
	var vrt = n.get_node_or_null("VectorRichText")
	if vrt == null or not vrt.has_method("get_glyph_outlines") or not vrt.has_method("is_vertical") or not vrt.is_vertical():
		return false
	var local: Transform2D = (vrt as CanvasItem).get_transform() if vrt is CanvasItem else Transform2D.IDENTITY
	var m := xf * local
	var any := false
	for o in vrt.get_glyph_outlines():
		var subs := _glyph_curves(o, m)
		if subs.is_empty():
			continue
		var it := _item(subs, o["fill"], null, 0.0, op, 0, false)
		it["nonzero_glyphs"] = true
		out["items"].append(it)
		any = true
	return any

# ── geometría → ops (en coordenadas del artboard) ────────────────────────────
static func _lines(xf: Transform2D, polys: Array, closed: bool) -> Array:
	var subs: Array = []
	for poly in polys:
		if poly.size() < 2:
			continue
		var last: Vector2 = xf * poly[0]
		var ops: Array = [["M", last]]
		for i in range(1, poly.size()):
			var q: Vector2 = xf * poly[i]
			if q.distance_squared_to(last) < 1e-8:
				continue   # sin puntos repetidos (al abrirlo se volvían miles)
			ops.append(["L", q])
			last = q
		if closed and ops.size() > 2 and (ops[-1][1] as Vector2).distance_squared_to(ops[0][1]) < 1e-8:
			ops.pop_back()   # el cierre ya lo pone «closed»
		subs.append({"ops": ops, "closed": closed})
	return subs

static func _curve(xf: Transform2D, c: Curve2D, closed: bool) -> Dictionary:
	var n := c.point_count
	var ops: Array = [["M", xf * c.get_point_position(0)]]
	var segs := n if closed else n - 1
	for k in segs:
		var i := k
		var j := (k + 1) % n
		var a := c.get_point_position(i)
		var b := c.get_point_position(j)
		var c1 := a + c.get_point_out(i)
		var c2 := b + c.get_point_in(j)
		if c.get_point_out(i).is_zero_approx() and c.get_point_in(j).is_zero_approx():
			ops.append(["L", xf * b])
		else:
			ops.append(["C", xf * c1, xf * c2, xf * b])
	return {"ops": ops, "closed": closed}

static func _ellipse(xf: Transform2D, r: Vector2) -> Dictionary:
	var kx := r.x * K
	var ky := r.y * K
	var ops: Array = [["M", xf * Vector2(r.x, 0)],
		["C", xf * Vector2(r.x, ky), xf * Vector2(kx, r.y), xf * Vector2(0, r.y)],
		["C", xf * Vector2(-kx, r.y), xf * Vector2(-r.x, ky), xf * Vector2(-r.x, 0)],
		["C", xf * Vector2(-r.x, -ky), xf * Vector2(-kx, -r.y), xf * Vector2(0, -r.y)],
		["C", xf * Vector2(kx, -r.y), xf * Vector2(r.x, -ky), xf * Vector2(r.x, 0)]]
	return {"ops": ops, "closed": true}

## Rectángulo centrado con radios (tl, tr, br, bl) — arcos Bézier.
static func _rect(xf: Transform2D, size: Vector2, radii: Vector4) -> Dictionary:
	var h := size / 2.0
	var lim := minf(h.x, h.y)
	var tl := clampf(radii.x, 0.0, lim)
	@warning_ignore("shadowed_variable_base_class")
	var tr := clampf(radii.y, 0.0, lim)
	var br := clampf(radii.z, 0.0, lim)
	var bl := clampf(radii.w, 0.0, lim)
	var ops: Array = [["M", xf * Vector2(-h.x + tl, -h.y)], ["L", xf * Vector2(h.x - tr, -h.y)]]
	if tr > 0.0:
		ops.append(["C", xf * Vector2(h.x - tr + tr * K, -h.y), xf * Vector2(h.x, -h.y + tr - tr * K), xf * Vector2(h.x, -h.y + tr)])
	ops.append(["L", xf * Vector2(h.x, h.y - br)])
	if br > 0.0:
		ops.append(["C", xf * Vector2(h.x, h.y - br + br * K), xf * Vector2(h.x - br + br * K, h.y), xf * Vector2(h.x - br, h.y)])
	ops.append(["L", xf * Vector2(-h.x + bl, h.y)])
	if bl > 0.0:
		ops.append(["C", xf * Vector2(-h.x + bl - bl * K, h.y), xf * Vector2(-h.x, h.y - bl + bl * K), xf * Vector2(-h.x, h.y - bl)])
	ops.append(["L", xf * Vector2(-h.x, -h.y + tl)])
	if tl > 0.0:
		ops.append(["C", xf * Vector2(-h.x, -h.y + tl - tl * K), xf * Vector2(-h.x + tl - tl * K, -h.y), xf * Vector2(-h.x + tl, -h.y)])
	return {"ops": ops, "closed": true}

## Rectángulo que ocupa lo recogido (contornos + medio trazo, textos aprox.,
## imágenes). Rect2() si no hay nada.
static func bounds(data: Dictionary) -> Rect2:
	var r := Rect2()
	var any := false
	for it in data["items"]:
		var pts := PackedVector2Array()
		var grow := 0.0
		match it["t"]:
			"path":
				for sub in it["subs"]:
					for o in sub["ops"]:
						for k in range(1, o.size()):
							pts.append(o[k])
				grow = float(it["width"]) / 2.0 if it["stroke"] != null else 0.0
			"text":
				var xf: Transform2D = it["xf"]
				for l: Dictionary in _item_lines(it):
					var a := Vector2(l["x"], l["y"] - l["ascent"])
					var b := Vector2(l["x"] + l["w"], l["y"] + l["descent"])
					pts.append_array([xf * a, xf * Vector2(b.x, a.y), xf * b, xf * Vector2(a.x, b.y)])
			"image":
				var xf2: Transform2D = it["xf"]
				var sz: Vector2 = it["size"]
				pts.append_array([xf2 * Vector2.ZERO, xf2 * Vector2(sz.x, 0), xf2 * sz, xf2 * Vector2(0, sz.y)])
		for p in pts:
			if not any:
				r = Rect2(p, Vector2.ZERO)
				any = true
			else:
				r = r.expand(p)
		if any and grow > 0.0:
			r = r.grow(grow)
		if any and not pts.is_empty() and it.get("shadow") is Array:
			var own := Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				own = own.expand(p)
			for fx: Dictionary in (_xf_shadows(it["shadow"], it["xf"]) if it["t"] == "text" else it["shadow"]):   # sitio para la sombra
				var off := Vector2(float(fx.get("offset_x", 4.0)), float(fx.get("offset_y", 4.0)))
				r = r.merge(Rect2(own.position + off, own.size).grow(grow + float(fx.get("blur", 6.0)) * 1.5))
	return r

## Mueve todo `delta` y fija el tamaño del lienzo (exportar un elemento
## recortado a su caja).
static func offset(data: Dictionary, delta: Vector2, size: Vector2) -> Dictionary:
	var d := data.duplicate(true)
	d["size"] = size
	var t := Transform2D(0.0, delta)
	var moved_clips: Array = []
	for it in d["items"]:
		match it["t"]:
			"path":
				for sub in it["subs"]:
					for o in sub["ops"]:
						for k in range(1, o.size()):
							o[k] = o[k] + delta
				for sub in it.get("stroke_outline", []):
					for o in sub["ops"]:
						o[1] = o[1] + delta
				for k in ["grad", "sgrad"]:
					if it.get(k) is Dictionary and it[k].has("m"):
						it[k]["m"] = t * it[k]["m"]
				for k in ["pattern", "spattern"]:
					if it.get(k) is Dictionary:
						it[k]["xf"] = t * it[k]["xf"]
			"text", "image":
				it["xf"] = t * it["xf"]
		if it.get("clip") is Dictionary and not moved_clips.any(func(c) -> bool: return is_same(c, it["clip"])):
			moved_clips.append(it["clip"])
			for sub in it["clip"]["subs"]:
				for o in sub["ops"]:
					for k in range(1, o.size()):
						o[k] = o[k] + delta
	return d

## VAL-19: documento con el sangrado de la página alrededor (para imprenta):
## crece `bleed` px por cada lado y guarda la línea de corte en `trim`. El
## fondo de la página cubre también el sangrado.
static func with_bleed(data: Dictionary, bleed: float) -> Dictionary:
	if bleed <= 0.0:
		return data
	var size: Vector2 = data["size"]
	var d := offset(data, Vector2(bleed, bleed), size + Vector2(bleed, bleed) * 2.0)
	d["trim"] = Rect2(Vector2(bleed, bleed), size)
	return d

# ═════════════════════════ Texto → curvas (contornos) ═══════════════════════
## Cambia cada texto por sus CONTORNOS con la fuente real (modelado con
## TextServer: kerning y ligaduras como en pantalla). Así PDF/EPS/SVG se ven
## con tu fuente en cualquier programa, sin incrustarla. El texto deja de ser
## editable como texto en el archivo exportado (como «Convertir a curvas»).
static func texts_to_curves(data: Dictionary) -> Dictionary:
	var d := data.duplicate()
	var items: Array = []
	for it in data["items"]:
		if it["t"] == "text" and it.has("glyphs"):
			for p in _glyph_items(it):
				for k in ["blend", "clip", "shadow"]:
					if it.has(k):
						p[k] = _xf_shadows(it[k], it["xf"]) if k == "shadow" else it[k]
				items.append(p)
			continue
		if it["t"] == "text" and it.get("font") is Font:
			var subs := text_outline_subs(it)
			if not subs.is_empty():
				var p := _item(subs, it["color"], null, 0.0, float(it["opacity"]), 0, false)
				p["nonzero_glyphs"] = true
				for k in ["blend", "clip", "shadow"]:
					if it.has(k):
						p[k] = _xf_shadows(it[k], it["xf"]) if k == "shadow" else it[k]
				items.append(p)
				continue
		items.append(it)
	d["items"] = items
	return d

## Líneas en orden de lectura, cada marca de lista justo antes de la suya.
static func _reading_order(lines: Array) -> Array:
	var out := lines.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["start"] < b["start"] or (a["start"] == b["start"] and a.has("marker") and not b.has("marker")))
	return out

## Letras del motor nativo como figuras: una por color (y una por trazo,
## debajo del relleno, como en el lienzo).
static func _glyph_items(it: Dictionary) -> Array:
	var m: Transform2D = it["xf"] * it["local"]
	var strokes := {}
	var fills := {}
	for g: Dictionary in it["glyphs"]:
		var subs := _glyph_curves(g, m)
		if subs.is_empty():
			continue
		var sc: Color = g["stroke_color"]
		if float(g["stroke_width"]) > 0.001 and sc.a > 0.001:
			strokes.get_or_add([sc, float(g["stroke_width"])], []).append_array(subs)
		fills.get_or_add(g["fill"], []).append_array(subs)
	var out: Array = []
	for k: Array in strokes:
		out.append(_item(strokes[k], null, k[0], k[1] * _scale_of(m), float(it["opacity"]), 0, false))
	for c: Color in fills:
		var p := _item(fills[c], c, null, 0.0, float(it["opacity"]), 0, false)
		p["nonzero_glyphs"] = true
		out.append(p)
	return out

## Contornos del texto `it` en coordenadas del artboard.
static func text_outline_subs(it: Dictionary) -> Array:
	var font: Font = it["font"]
	var size := int(round(float(it["size"])))
	var xf: Transform2D = it["xf"]
	var ts := TextServerManager.get_primary_interface()
	var lh := float(it["size"]) * float(it["line_height"])
	var asc := font.get_ascent(size)
	var subs: Array = []
	var lines: PackedStringArray = String(it["text"]).split("\n")
	for li in lines.size():
		var sid := ts.create_shaped_text()
		ts.shaped_text_add_string(sid, lines[li], font.get_rids(), size)
		var pen := Vector2(0.0, asc + li * lh)
		for g in ts.shaped_text_get_glyphs(sid):
			var off: Vector2 = g.get("offset", Vector2.ZERO)
			var rid: RID = g.get("font_rid", RID())
			var idx := int(g.get("index", 0))
			if rid.is_valid() and idx > 0:
				_glyph_subs(ts, rid, int(g.get("font_size", size)), idx, pen + off, xf, subs)
			pen.x += float(g.get("advance", 0.0)) * int(g.get("repeat", 1))
		ts.free_rid(sid)
	return subs

## Contornos de un glifo TrueType/CFF: puntos (x, y, etiqueta) donde la
## etiqueta 1 = sobre la curva, 0 = control cuadrático, 2 = control cúbico.
static func _glyph_subs(ts: TextServer, rid: RID, fs: int, glyph: int, origin: Vector2, xf: Transform2D, out: Array) -> void:
	var data: Dictionary = ts.font_get_glyph_contours(rid, fs, glyph)
	var pts: PackedVector3Array = data.get("points", PackedVector3Array())
	var ends: PackedInt32Array = data.get("contours", PackedInt32Array())
	var start := 0
	for e in ends:
		var arc := pts.slice(start, int(e) + 1)
		start = int(e) + 1
		var ops := _contour_ops(arc, origin, xf)
		if ops.size() >= 2:
			out.append({"ops": ops, "closed": true})

static func _contour_ops(arc: PackedVector3Array, o: Vector2, xf: Transform2D) -> Array:
	var n := arc.size()
	if n < 2:
		return []
	# puntos con etiqueta; se insertan los "sobre la curva" implícitos entre
	# dos controles cuadráticos seguidos
	var P: Array = []
	for j in n:
		var a := arc[j]
		var b := arc[(j + 1) % n]
		var ta := int(a.z) & 3
		var tb := int(b.z) & 3
		P.append([Vector2(a.x, a.y), ta])
		if ta == 0 and tb == 0:
			P.append([(Vector2(a.x, a.y) + Vector2(b.x, b.y)) * 0.5, 1])
	var first := -1
	for j in P.size():
		if P[j][1] == 1:
			first = j
			break
	if first < 0:
		return []
	var m := P.size()
	var ops: Array = [["M", xf * (P[first][0] + o)]]
	var cur: Vector2 = P[first][0]
	var k := 1
	while k <= m:
		var q: Array = P[(first + k) % m]
		if q[1] == 1:
			ops.append(["L", xf * (q[0] + o)])
			cur = q[0]
			k += 1
		elif q[1] == 0:
			var e: Vector2 = P[(first + k + 1) % m][0]
			var c: Vector2 = q[0]
			ops.append(["C", xf * (cur + (c - cur) * 2.0 / 3.0 + o), xf * (e + (c - e) * 2.0 / 3.0 + o), xf * (e + o)])
			cur = e
			k += 2
		else:
			var c1: Vector2 = q[0]
			var c2: Vector2 = P[(first + k + 1) % m][0]
			var e2: Vector2 = P[(first + k + 2) % m][0]
			ops.append(["C", xf * (c1 + o), xf * (c2 + o), xf * (e2 + o)])
			cur = e2
			k += 3
	return ops

# ══════════════════ Escena de Godot PORTABLE (sin scripts) ═══════════════════
## Convierte lo recogido en nodos NATIVOS de Godot: Polygon2D (relleno, con
## agujeros resueltos), Line2D (trazo), Label (texto), Sprite2D (imagen
## incluida). Se abre y se ve en CUALQUIER proyecto de Godot, sin Vectopen.
static func to_godot_scene(data: Dictionary, root_name: String) -> Node2D:
	var root := Node2D.new()
	root.name = root_name.validate_node_name() if root_name != "" else "Vectopen"
	if data["bg"] != null:
		var bg := Polygon2D.new()
		bg.name = "Fondo"
		var sz: Vector2 = data["size"]
		bg.polygon = PackedVector2Array([Vector2.ZERO, Vector2(sz.x, 0), sz, Vector2(0, sz.y)])
		bg.color = data["bg"]
		root.add_child(bg)
	var idx := 0
	for it in data["items"]:
		idx += 1
		match it["t"]:
			"path":
				var g := Node2D.new()
				g.name = "Forma%d" % idx
				if float(it["opacity"]) < 0.999:
					g.modulate.a = float(it["opacity"])
				var rings: Array = []
				for sub in it["subs"]:
					rings.append([_flatten(sub["ops"]), sub["closed"]])
				if it["fill"] != null:
					var closed_rings: Array = []
					for r in rings:
						if (r[0] as PackedVector2Array).size() >= 3:
							closed_rings.append(r[0])
					var polys: Array = StrokeGeom.evenodd_fill(closed_rings) if closed_rings.size() > 1 else closed_rings
					for poly in polys:
						var pg := Polygon2D.new()
						pg.name = "Relleno"
						pg.polygon = poly
						pg.color = it["fill"]
						pg.antialiased = true
						g.add_child(pg, true)
				if it["stroke"] != null:
					for r in rings:
						var ln := Line2D.new()
						ln.name = "Trazo"
						ln.points = r[0]
						ln.closed = r[1]
						ln.width = float(it["width"])
						ln.default_color = it["stroke"]
						ln.joint_mode = Line2D.LINE_JOINT_ROUND
						var cap: int = [Line2D.LINE_CAP_NONE, Line2D.LINE_CAP_ROUND, Line2D.LINE_CAP_BOX][clampi(int(it["cap"]), 0, 2)]
						ln.begin_cap_mode = cap as Line2D.LineCapMode
						ln.end_cap_mode = cap as Line2D.LineCapMode
						ln.antialiased = true
						g.add_child(ln, true)
				if g.get_child_count() > 0:
					root.add_child(g)
				else:
					g.free()
			"text":
				var holder := Node2D.new()
				holder.name = "Texto%d" % idx
				holder.transform = it["xf"]
				holder.modulate.a = float(it["opacity"])
				var l := Label.new()
				l.text = it["text"]
				if it.has("lines"):
					var rows := PackedStringArray()
					var mark := ""
					for row: Dictionary in _reading_order(it["lines"]):
						if row.has("leader"):
							continue
						if row.get("seg", false) and not rows.is_empty():
							rows[-1] += "\t" + String(row["text"])
						elif row.has("marker") or row.has("cap"):
							mark = String(row["text"]) + (" " if row.has("marker") else "")
						else:
							rows.append(mark + String(row["text"]))
							mark = ""
					l.text = "\n".join(rows)
				l.add_theme_font_size_override("font_size", int(round(float(it["size"]))))
				l.add_theme_color_override("font_color", it["color"])
				l.add_theme_constant_override("line_spacing", int(float(it["size"]) * (float(it["line_height"]) - 1.2)))
				holder.add_child(l)
				root.add_child(holder)
			"image":
				var sp := Sprite2D.new()
				sp.name = "Imagen%d" % idx
				sp.centered = false
				sp.texture = ImageTexture.create_from_image(it["image"])
				sp.transform = it["xf"]
				sp.modulate.a = float(it["opacity"])
				root.add_child(sp)
	_own(root, root)
	return root

static func _own(root: Node, n: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own(root, c)

## Contorno M/L/C → polilínea (Bézier subdivididas según su tamaño).
static func _flatten(ops: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cur := Vector2.ZERO
	for o in ops:
		match o[0]:
			"M", "L":
				cur = o[1]
				out.append(cur)
			"C":
				var p0 := cur
				var c1: Vector2 = o[1]
				var c2: Vector2 = o[2]
				var p3: Vector2 = o[3]
				var n := clampi(int((p0.distance_to(c1) + c1.distance_to(c2) + c2.distance_to(p3)) / 4.0), 4, 64)
				for i in range(1, n + 1):
					var t := float(i) / n
					var u := 1.0 - t
					out.append(p0 * u * u * u + c1 * 3.0 * u * u * t + c2 * 3.0 * u * t * t + p3 * t * t * t)
				cur = p3
	if out.size() > 2 and out[0].is_equal_approx(out[out.size() - 1]):
		out.remove_at(out.size() - 1)
	return out

const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")

# ═══════════════════════════ VOP: capa "render" ═════════════════════════════
## Primitivas en JSON neutro (para lectores de VOP que no conocen las figuras
## de Vectopen: addons de Blender/Godot, web…). Ver docs: VOP_FORMAT.
static func to_render_json(data: Dictionary) -> Dictionary:
	var items: Array = []
	for it in data["items"]:
		match it["t"]:
			"path":
				var subs: Array = []
				for sub in it["subs"]:
					var ops: Array = []
					for o in sub["ops"]:
						var e: Array = [o[0]]
						for k in range(1, o.size()):
							e.append_array([_r(o[k].x), _r(o[k].y)])
						ops.append(e)
					subs.append({"ops": ops, "closed": sub["closed"]})
				var d := {"type": "path", "subpaths": subs, "fill": _jc(it["fill"]), "stroke": _jc(it["stroke"]),
					"stroke_width": _r(it["width"]), "cap": ["butt", "round", "square"][clampi(int(it["cap"]), 0, 2)],
					"join": _JOIN_NAMES[clampi(int(it.get("join", 1)), 0, 2)], "miter_limit": _r(float(it.get("miter", 4.0))),
					"fill_rule": "evenodd" if it["evenodd"] else "nonzero", "opacity": _r(it["opacity"])}
				if it["grad"] != null:
					var stops: Array = []
					for st in it["grad"]["stops"]:
						stops.append([_r(st[0]), _jc(st[1])])
					d["gradient"] = {"kind": "linear" if int(it["grad"]["type"]) == 0 else "radial",
						"angle": _r(float(it["grad"]["angle"])), "stops": stops, "units": "bbox"}
				items.append(d)
			"text":
				items.append({"type": "text", "transform": _jx(it["xf"]), "text": it["text"], "size": _r(it["size"]),
					"color": _jc(it["color"]), "family": it["family"], "bold": it["bold"], "italic": it["italic"],
					"line_height": _r(it["line_height"]), "opacity": _r(it["opacity"]),
					"lines": _item_lines(it).map(func(l: Dictionary) -> Dictionary: return {"text": l["text"], "x": _r(l["x"]), "y": _r(l["y"])})})
			"image":
				items.append({"type": "image", "transform": _jx(it["xf"]), "width": _r(it["size"].x), "height": _r(it["size"].y),
					"png_base64": Marshalls.raw_to_base64((it["image"] as Image).save_png_to_buffer()), "opacity": _r(it["opacity"])})
	return {"units": "px", "origin": "top-left", "y_down": true,
		"background": _jc(data["bg"]), "items": items}

static func _r(v: float) -> float:
	return snappedf(v, 0.001)

static func _jc(c: Variant) -> Variant:
	if c == null:
		return null
	return "#" + (c as Color).to_html(true)

static func _jx(xf: Transform2D) -> Array:
	return [_r(xf.x.x), _r(xf.x.y), _r(xf.y.x), _r(xf.y.y), _r(xf.origin.x), _r(xf.origin.y)]

# ═══════════════════════════════════ SVG ═════════════════════════════════════
static func to_svg(data: Dictionary) -> String:
	var size: Vector2 = data["size"]
	var defs := PackedStringArray()
	var body := PackedStringArray()
	if data["bg"] != null:
		body.append('<rect width="%s" height="%s"%s data-vectopen="background"/>' % [_n(size.x), _n(size.y), _paint("fill", data["bg"])])
	var gid := 0
	var cur_clip: Variant = null
	var blur_ids := {}
	var items: Array = data["items"]
	if items.any(func(i) -> bool: return i.has("mixed_stroke")):
		var split: Array = []
		for i in items:
			split.append_array(texts_to_curves({"items": [i]})["items"] if i.has("mixed_stroke") else [i])
		items = split
	for it in items:
		var clip: Variant = it.get("clip")
		if not is_same(clip, cur_clip):
			if cur_clip != null:
				body.append("</g>")
			if clip != null:
				gid += 1
				defs.append('<clipPath id="c%d"><path d="%s"%s/></clipPath>' % [gid, _svg_d(clip["subs"]), ' clip-rule="evenodd"' if clip.get("evenodd", false) else ""])
				body.append('<g clip-path="url(#c%d)">' % gid)
			cur_clip = clip
		match it["t"]:
			"path":
				var extra := ""
				if it.get("pattern") != null:
					gid += 1
					defs.append(_svg_pattern("pt%d" % gid, it["pattern"]))
					extra += ' fill="url(#pt%d)"' % gid
					if float(it["pattern"].get("opacity", 1.0)) < 0.999:
						extra += ' fill-opacity="%s"' % _n(float(it["pattern"]["opacity"]))
				elif it["grad"] != null:
					gid += 1
					defs.append(_svg_gradient("g%d" % gid, it["grad"]))
					extra += ' fill="url(#g%d)"' % gid
				else:
					extra += _paint("fill", it["fill"])
				if it["stroke"] != null and it.get("sgrad") != null:
					gid += 1
					defs.append(_svg_gradient("g%d" % gid, it["sgrad"]))
					extra += ' stroke="url(#g%d)" stroke-width="%s"' % [gid, _n(it["width"])] + _svg_join(it)
					extra += [' stroke-linecap="butt"', ' stroke-linecap="round"', ' stroke-linecap="square"'][clampi(int(it["cap"]), 0, 2)]
				elif it["stroke"] != null and it.get("spattern") != null:
					gid += 1
					defs.append(_svg_pattern("pt%d" % gid, it["spattern"]))
					extra += ' stroke="url(#pt%d)" stroke-width="%s"' % [gid, _n(it["width"])] + _svg_join(it)
					extra += [' stroke-linecap="butt"', ' stroke-linecap="round"', ' stroke-linecap="square"'][clampi(int(it["cap"]), 0, 2)]
				elif it["stroke"] != null:
					extra += _paint("stroke", it["stroke"]) + ' stroke-width="%s"' % _n(it["width"]) + _svg_join(it)
					extra += [' stroke-linecap="butt"', ' stroke-linecap="round"', ' stroke-linecap="square"'][clampi(int(it["cap"]), 0, 2)]
				if it["stroke"] != null and it.get("dash") is Array:
					extra += ' stroke-dasharray="%s"' % _dash_list(it)
					if absf(float(it.get("dash_offset", 0.0))) > 0.0001:
						extra += ' stroke-dashoffset="%s"' % _n(float(it["dash_offset"]))
				if it["stroke"] != null and it.get("behind", false):
					extra += ' paint-order="stroke"' 
				if it["evenodd"]:
					extra += ' fill-rule="evenodd"'
				if it["opacity"] < 0.999:
					extra += ' opacity="%s"' % _n(it["opacity"])
				if it["shadow"] != null:
					gid += 1
					defs.append(_svg_shadow("s%d" % gid, it["shadow"]))
					extra += ' filter="url(#s%d)"' % gid
				elif float(it.get("lblur", 0.0)) > 0.05:
					var bk := _n(snappedf(float(it["lblur"]), 0.5))
					if not blur_ids.has(bk):
						gid += 1
						blur_ids[bk] = "lb%d" % gid
						defs.append('<filter id="%s" x="-50%%" y="-50%%" width="200%%" height="200%%"><feGaussianBlur stdDeviation="%s"/></filter>' % [blur_ids[bk], bk])
					extra += ' filter="url(#%s)"' % blur_ids[bk]
				body.append('<path d="%s"%s/>' % [_svg_d(it["subs"]), extra])
				_svg_blend(body, it)
			"text":
				if it.get("shadow") != null:
					gid += 1
					it = it.duplicate()
					it["shadow_id"] = "s%d" % gid
					defs.append(_svg_shadow("s%d" % gid, it["shadow"]))
				body.append(_svg_text(it))
				_svg_blend(body, it)
			"image":
				var xf: Transform2D = it["xf"]
				var b64 := Marshalls.raw_to_base64((it["image"] as Image).save_png_to_buffer())
				body.append('<image width="%s" height="%s" preserveAspectRatio="none" transform="%s"%s href="data:image/png;base64,%s"/>' % [
					_n(it["size"].x), _n(it["size"].y), _matrix(xf),
					(' opacity="%s"' % _n(it["opacity"])) if it["opacity"] < 0.999 else "", b64])
				_svg_blend(body, it)
	if cur_clip != null:
		body.append("</g>")
	var out := '<?xml version="1.0" encoding="UTF-8"?>\n'
	out += '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s">\n' % [_n(size.x), _n(size.y), _n(size.x), _n(size.y)]
	if not defs.is_empty():
		out += "<defs>\n" + "\n".join(defs) + "\n</defs>\n"
	out += "\n".join(body) + "\n</svg>\n"
	return out

static func _svg_blend(body: PackedStringArray, it: Dictionary) -> void:
	var bm := String(it.get("blend", ""))
	if BLEND_CSS.has(bm) and not body.is_empty():
		body[body.size() - 1] = '<g style="mix-blend-mode:%s">%s</g>' % [BLEND_CSS[bm], body[body.size() - 1]]

static func _n(v: float) -> String:
	var s := "%.3f" % v
	s = s.rstrip("0").rstrip(".")
	return "0" if s == "-0" or s == "" else s

static func _p(v: Vector2) -> String:
	return _n(v.x) + " " + _n(v.y)

static func _hex(c: Color) -> String:
	return "#" + c.to_html(false)

static func _paint(attr: String, c: Variant) -> String:
	if c == null:
		return ' %s="none"' % attr
	var col: Color = c
	var s := ' %s="%s"' % [attr, _hex(col)]
	if col.a < 0.999:
		s += ' %s-opacity="%s"' % [attr, _n(col.a)]
	return s

static func _matrix(xf: Transform2D) -> String:
	return "matrix(%s %s %s %s %s %s)" % [_n(xf.x.x), _n(xf.x.y), _n(xf.y.x), _n(xf.y.y), _n(xf.origin.x), _n(xf.origin.y)]

static func _svg_d(subs: Array) -> String:
	var parts := PackedStringArray()
	for sub in subs:
		for o in sub["ops"]:
			match o[0]:
				"M": parts.append("M" + _p(o[1]))
				"L": parts.append("L" + _p(o[1]))
				"C": parts.append("C" + _p(o[1]) + " " + _p(o[2]) + " " + _p(o[3]))
		if sub["closed"]:
			parts.append("Z")
	return " ".join(parts)

static func _subs_bounds(subs: Array) -> Rect2:
	var have := false
	var bb := Rect2()
	for sub in subs:
		for o in sub["ops"]:
			for k in range(1, o.size()):
				var pt: Vector2 = o[k]
				if not have:
					bb = Rect2(pt, Vector2.ZERO)
					have = true
				else:
					bb = bb.expand(pt)
	return bb

## <pattern> de un relleno de patrón: el SVG del motivo tal cual (vectorial)
## o su imagen, con la transformación del mosaico.
static func _svg_pattern(id: String, pat: Dictionary) -> String:
	var t: Vector2 = pat["tile"]
	var m: Transform2D = pat["xf"]
	var inner := ""
	if pat.has("svg"):
		var sv := String(pat["svg"])
		var a := sv.find(">", sv.find("<svg"))
		var b := sv.rfind("</svg>")
		inner = sv.substr(a + 1, b - a - 1) if a >= 0 and b > a else ""
	elif pat.has("png"):
		inner = '<image width="%s" height="%s" preserveAspectRatio="none" href="data:image/png;base64,%s"/>' % [_n(t.x), _n(t.y), pat["png"]]
	return '<pattern id="%s" patternUnits="userSpaceOnUse" width="%s" height="%s" patternTransform="matrix(%s %s %s %s %s %s)">%s</pattern>' % [
		id, _n(t.x), _n(t.y), _n(m.x.x), _n(m.x.y), _n(m.y.x), _n(m.y.y), _n(m.origin.x), _n(m.origin.y), inner]

## Degradado en coordenadas de la página (userSpaceOnUse): con la caja de la
## figura (objectBoundingBox) una figura girada salía con otro ángulo y una
## línea recta (caja de alto 0) no se pintaba.
static func _svg_gradient(id: String, g: Dictionary) -> String:
	var stops := ""
	for st in g["stops"]:
		var c: Color = st[1]
		stops += '<stop offset="%s" stop-color="%s"%s/>' % [_n(st[0]), _hex(c), (' stop-opacity="%s"' % _n(c.a)) if c.a < 0.999 else ""]
	var m: Transform2D = g["m"]
	var p0: Vector2 = g["p0"]
	var p1: Vector2 = g["p1"]
	var tf := ' gradientUnits="userSpaceOnUse" gradientTransform="matrix(%s)"' % _m6(m)
	if int(g["type"]) == 1:
		return '<radialGradient id="%s"%s cx="%s" cy="%s" r="%s">%s</radialGradient>' % [id, tf, _n6(p0.x), _n6(p0.y), _n6(maxf(p0.distance_to(p1), 0.0001)), stops]
	return '<linearGradient id="%s"%s x1="%s" y1="%s" x2="%s" y2="%s">%s</linearGradient>' % [id, tf, _n6(p0.x), _n6(p0.y), _n6(p1.x), _n6(p1.y), stops]

static func _n6(v: float) -> String:
	return String.num(v, 6)

static func _m6(m: Transform2D) -> String:
	return " ".join([_n6(m.x.x), _n6(m.x.y), _n6(m.y.x), _n6(m.y.y), _n6(m.origin.x), _n6(m.origin.y)])

## Filtro SVG de una o varias sombras proyectadas (`shadow`: efecto o lista).
static func _svg_shadow(id: String, shadow: Variant) -> String:
	var list: Array = shadow if shadow is Array else [shadow]
	var head := '<filter id="%s" x="-50%%" y="-50%%" width="200%%" height="200%%">' % id
	# SVG 1.1 (desenfoque + desplazamiento + color): feDropShadow es de SVG 2 y
	# algunos lectores (ImageMagick, editores antiguos) descartan la figura. VAL-15
	# Cada sombra por separado y todas debajo de la figura.
	var parts := ""
	var merge := ""
	for i in list.size():
		var fx: Dictionary = list[i]
		var col := _shadow_col(fx)
		parts += '<feGaussianBlur in="SourceAlpha" stdDeviation="%s" result="b%d"/>' % [_n(float(fx.get("blur", 6.0)) / 2.0), i]
		parts += '<feOffset in="b%d" dx="%s" dy="%s" result="o%d"/>' % [i, _n(float(fx.get("offset_x", 4.0))), _n(float(fx.get("offset_y", 4.0))), i]
		parts += '<feFlood flood-color="%s" flood-opacity="%s" result="c%d"/>' % [_hex(col), _n(col.a), i]
		parts += '<feComposite in="c%d" in2="o%d" operator="in" result="s%d"/>' % [i, i, i]
		merge += '<feMergeNode in="s%d"/>' % i
	return head + parts + '<feMerge>%s<feMergeNode in="SourceGraphic"/></feMerge></filter>' % merge

static func _shadow_col(fx: Dictionary) -> Color:
	var c: Variant = fx.get("color", Color(0, 0, 0, 0.4))
	return c if c is Color else Color(0, 0, 0, 0.4)

static func _svg_text(it: Dictionary) -> String:
	var size: float = it["size"]
	var spans := ""
	for l: Dictionary in _item_lines(it):
		var body := ""
		for c: Dictionary in l.get("chunks", [{"text": l["text"]}]):
			var st := ""
			if c.get("color") is Color and c["color"] != it["color"]:
				st += _paint("fill", c["color"])
			if c.has("bold") and c["bold"] != it["bold"]:
				st += ' font-weight="%s"' % ("bold" if c["bold"] else "normal")
			if c.get("italic") is bool and c["italic"] != it["italic"]:
				st += ' font-style="%s"' % ("italic" if c["italic"] else "normal")
			if float(c.get("size", 0.0)) > 0.0 and not is_equal_approx(float(c["size"]), size):
				st += ' font-size="%s"' % _n(c["size"])
			var t := String(c["text"]).xml_escape()
			body += t if st == "" else "<tspan%s>%s</tspan>" % [st, t]
		spans += '<tspan x="%s" y="%s"%s>%s</tspan>' % [_n(l["x"]), _n(l["y"]),
			' textLength="%s"' % _n(l["w"]) if l.has("justify") else "", body]
	var sp := float(it.get("spacing", 0.0))
	var extra := ""
	if it.has("text_stroke"):
		extra += _paint("stroke", it["text_stroke"][0]) + ' stroke-width="%s" paint-order="stroke" stroke-linejoin="round"' % _n(it["text_stroke"][1])
	if it.has("shadow_id"):
		extra += ' filter="url(#%s)"' % it["shadow_id"]
	return '<text transform="%s" font-family="%s" font-size="%s"%s%s%s%s%s%s>%s</text>' % [
		_matrix(it["xf"]), String(it["family"]).xml_escape(), _n(size),
		' font-weight="bold"' if it["bold"] else "", ' font-style="italic"' if it["italic"] else "",
		_paint("fill", it["color"]), (' opacity="%s"' % _n(it["opacity"])) if it["opacity"] < 0.999 else "",
		' letter-spacing="%s"' % _n(sp) if absf(sp) > 0.0001 else "", extra, spans]

# ═══════════════════════════════════ PDF ═════════════════════════════════════
## PDF 1.4 de una página del tamaño del artboard (1 px = 1 pt).
static func to_pdf(data_in: Dictionary) -> PackedByteArray:
	return to_pdf_pages([data_in])

## PDF de VARIAS páginas (una por elemento de `pages`, cada una con su tamaño):
## «Exportar todas las páginas a un PDF» (menús, revistas, presentaciones).
static func to_pdf_pages(pages: Array) -> PackedByteArray:
	var objs: Array = []   # PackedByteArray por objeto (1-based por índice+1)
	objs.append("<< /Type /Catalog /Pages 2 0 R >>".to_utf8_buffer())
	objs.append(PackedByteArray())   # árbol de páginas: al final
	var kids := PackedStringArray()
	for d in pages:
		kids.append("%d 0 R" % _pdf_add_page(d, objs))
	objs[1] = ("<< /Type /Pages /Kids [%s] /Count %d >>" % [" ".join(kids), kids.size()]).to_utf8_buffer()
	return _pdf_serialize(objs)

## Añade a `objs` una página (contenido, fuentes, transparencias, imágenes) y
## devuelve el número de objeto de la página.
static func _pdf_add_page(data_in: Dictionary, objs: Array) -> int:
	# Tu fuente no está entre las 14 de un lector PDF: el texto va como curvas.
	var data := texts_to_curves(data_in)
	var size: Vector2 = data["size"]
	# VAL-12: el documento está en px a 96 ppp; PDF mide en puntos (72 por
	# pulgada). Antes 1 px = 1 pt: un A4 salía de 280 mm. Escala 0,75.
	var content := PackedStringArray(["%s 0 0 -%s 0 %s cm" % [_n(PT_PER_PX), _n(PT_PER_PX), _n(size.y * PT_PER_PX)]])
	var gstates := {}      # "ca|CA" -> nombre
	var images: Array = []  # [Image, opacity]
	var pats := {}          # nombre -> nº de objeto (degradados)
	var page_xf := Transform2D(Vector2(PT_PER_PX, 0.0), Vector2(0.0, -PT_PER_PX), Vector2(0.0, size.y * PT_PER_PX))
	if data["bg"] != null:
		content.append(_pdf_col(data["bg"], false) + " 0 0 %s %s re f" % [_n(size.x), _n(size.y)])
	var cur_clip: Variant = null
	for it in data["items"]:
		var clip: Variant = it.get("clip")
		if not is_same(clip, cur_clip):
			if cur_clip != null:
				content.append("Q")
			if clip != null:
				content.append("q " + _pdf_path(clip["subs"], false) + (" W* n" if clip.get("evenodd", false) else " W n"))
			cur_clip = clip
		match it["t"]:
			"path":
				var fill: Variant = it["fill"]
				var stroke: Variant = it["stroke"]
				# PATRÓN: recorte con la forma + el mosaico con UNA imagen
				# reutilizada (Do repetido); luego el trazo encima.
				if it.get("pattern") != null and fill != null and _pdf_pattern(it, content, images, gstates):
					fill = null
				if it.has("stroke_outline") and stroke != null and it.get("spattern") != null:
					if fill != null:
						content.append("q %s/%s gs %s %s Q" % [_pdf_col(fill, false) + " ", _gs(gstates, fill.a * float(it["opacity"]), 1.0, String(it.get("blend", ""))),
							_pdf_path(it["subs"], false), "f*" if it["evenodd"] else "f"])
						fill = null
					if _pdf_pattern({"pattern": it["spattern"], "subs": it["stroke_outline"], "evenodd": false, "opacity": it["opacity"]}, content, images, gstates):
						stroke = null
				if fill == null and stroke == null:
					continue
				if (it["grad"] != null and fill != null) or (it["sgrad"] != null and stroke != null):
					var jobs: Array = []
					if fill != null:
						jobs.append([false, it["grad"], fill])
					if stroke != null:
						jobs.append([true, it["sgrad"], stroke])
					if it.get("behind", false):
						jobs.reverse()
					for j: Array in jobs:
						content.append(_pdf_grad_paint(it, j[0], j[1], j[2], objs, pats, gstates, page_xf, size))
					continue
				var ca: float = (fill.a if fill != null else 1.0) * float(it["opacity"])
				var CA: float = (stroke.a if stroke != null else 1.0) * float(it["opacity"])
				var s := "q "
				if ca < 0.999 or CA < 0.999 or it.has("blend"):
					s += "/%s gs " % _gs(gstates, ca, CA, String(it.get("blend", "")))
				if fill != null:
					s += _pdf_col(fill, false) + " "
				if stroke != null:
					s += _pdf_col(stroke, true) + _pdf_pen(it)
				s += _pdf_path(it["subs"], false)
				var star := "*" if it["evenodd"] else ""
				if fill != null and stroke != null and it.get("behind", false):
					# UX-18: trazo detrás del relleno → primero el trazo, luego el relleno.
					s += " S " + _pdf_path(it["subs"], false) + " f" + star
				else:
					s += (" B" + star) if (fill != null and stroke != null) else ((" f" + star) if fill != null else (" S" if stroke != null else " n"))
				content.append(s + " Q")
			"text":
				var xf: Transform2D = it["xf"]
				var size_t: float = it["size"]
				var lh: float = size_t * float(it["line_height"])
				var s2 := "q %s cm " % _pdf_matrix(xf)
				if float(it["opacity"]) * (it["color"] as Color).a < 0.999:
					s2 += "/%s gs " % _gs(gstates, float(it["opacity"]) * (it["color"] as Color).a, 1.0)
				s2 += _pdf_col(it["color"], false) + " BT /%s %s Tf" % [_pdf_font(it), _n(size_t)]
				var lines: PackedStringArray = String(it["text"]).split("\n")
				for i in lines.size():
					s2 += " 1 0 0 -1 0 %s Tm (%s) Tj" % [_n(size_t * 0.8 + i * lh), _pdf_str(lines[i])]
				content.append(s2 + " ET Q")
			"image":
				images.append([it["image"], float(it["opacity"])])
				var w: Vector2 = it["size"]
				var g := ("/%s gs " % _gs(gstates, it["opacity"], 1.0, String(it.get("blend", "")))) if (float(it["opacity"]) < 0.999 or it.has("blend")) else ""
				content.append("q %s cm %s%s 0 0 %s 0 %s cm /Im%d Do Q" % [_pdf_matrix(it["xf"]), g, _n(w.x), _n(-w.y), _n(w.y), images.size()])
	if cur_clip != null:
		content.append("Q")
	var stream := "\n".join(content).to_utf8_buffer()
	var page_i := objs.size()
	objs.append(PackedByteArray())   # página: se rellena al final
	objs.append(_pdf_stream("", stream, stream.size() > 4096))
	var content_ref := objs.size()
	var font_res := ""
	var fi := 0
	for f in ["Helvetica", "Helvetica-Bold", "Helvetica-Oblique", "Helvetica-BoldOblique"]:
		objs.append(("<< /Type /Font /Subtype /Type1 /BaseFont /%s /Encoding /WinAnsiEncoding >>" % f).to_utf8_buffer())
		fi += 1
		font_res += "/F%d %d 0 R " % [fi, objs.size()]
	var gs_res := ""
	for key in gstates:
		var parts: PackedStringArray = String(key).split("|")
		var bm_pdf := (" /BM /%s" % parts[2]) if parts.size() > 2 and parts[2] != "" else ""
		var smask := (" /SMask << /Type /Mask /S /Luminosity /G %s 0 R >>" % parts[3]) if parts.size() > 3 else ""
		objs.append(("<< /Type /ExtGState /ca %s /CA %s%s%s >>" % [parts[0], parts[1], bm_pdf, smask]).to_utf8_buffer())
		gs_res += "/%s %d 0 R " % [gstates[key], objs.size()]
	var img_res := ""
	for i in images.size():
		var img: Image = images[i][0]
		if img.is_compressed():
			img = img.duplicate()
			img.decompress()
		var smask := ""
		var alpha := _alpha_of(img)
		if alpha:
			objs.append(_pdf_stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceGray /BitsPerComponent 8 /Interpolate true" % [img.get_width(), img.get_height()], alpha.get_data(), true))
			smask = " /SMask %d 0 R" % objs.size()
		objs.append(_pdf_stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Interpolate true%s" % [img.get_width(), img.get_height(), smask], _rgb_of(img).get_data(), true))
		img_res += "/Im%d %d 0 R " % [i + 1, objs.size()]
	var pat_res := ""
	for k in pats:
		pat_res += "/%s %d 0 R " % [k, pats[k]]
	var boxes := ""
	if data.get("trim") is Rect2:   # VAL-19: línea de corte dentro del sangrado
		var trim: Rect2 = data["trim"]
		boxes = " /TrimBox [%s %s %s %s] /BleedBox [0 0 %s %s]" % [_n(trim.position.x * PT_PER_PX), _n((size.y - trim.end.y) * PT_PER_PX),
			_n(trim.end.x * PT_PER_PX), _n((size.y - trim.position.y) * PT_PER_PX), _n(size.x * PT_PER_PX), _n(size.y * PT_PER_PX)]
	objs[page_i] = ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %s %s]" % [_n(size.x * PT_PER_PX), _n(size.y * PT_PER_PX)] + boxes + " /Contents %d 0 R /Resources << /Font << %s>>%s%s >> >>" % [
		content_ref, font_res, (" /ExtGState << %s>>" % gs_res) if gs_res != "" else "", ((" /XObject << %s>>" % img_res) if img_res != "" else "") + ((" /Pattern << %s>>" % pat_res) if pat_res != "" else "")]).to_utf8_buffer()
	return page_i + 1

## Relleno de patrón en PDF: recorta con el contorno y dibuja las piezas del
## mosaico que lo cubren con la misma imagen (máx. 6000 piezas; si no, el
## color medio). Devuelve false si no se pudo.
static func _pdf_pattern(it: Dictionary, content: PackedStringArray, images: Array, gstates: Dictionary) -> bool:
	var pat: Dictionary = it["pattern"]
	var img: Image = null
	if pat.has("png"):
		img = Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(String(pat["png"]))) != OK:
			return false
	elif pat.has("svg"):
		var t0: Vector2 = pat["tile"]
		img = Image.new()
		if img.load_svg_from_string(String(pat["svg"]), clampf(512.0 / maxf(maxf(t0.x, t0.y), 1.0), 0.5, 8.0)) != OK:
			return false
	if img == null or img.is_empty():
		return false
	var t: Vector2 = pat["tile"]
	var m: Transform2D = pat["xf"]
	var inv := m.affine_inverse()
	var bb := _subs_bounds(it["subs"])
	var trect := Rect2(inv * bb.position, Vector2.ZERO)
	for q in [Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]:
		trect = trect.expand(inv * q)
	var i0 := floori(trect.position.x / t.x)
	var i1 := ceili(trect.end.x / t.x)
	var j0 := floori(trect.position.y / t.y)
	var j1 := ceili(trect.end.y / t.y)
	if (i1 - i0) * (j1 - j0) > 6000:
		return false
	var key := "pat:%d" % hash(pat.get("png", pat.get("svg", "")))
	var idx := -1
	for k in images.size():
		if images[k].size() > 2 and images[k][2] == key:
			idx = k + 1
	if idx < 0:
		images.append([img, 1.0, key])
		idx = images.size()
	var op := float(pat.get("opacity", 1.0)) * float(it["opacity"])
	var s := "q " + _pdf_path(it["subs"], false) + (" W* n " if it["evenodd"] else " W n ")
	if op < 0.999:
		s += "/%s gs " % _gs(gstates, op, 1.0)
	content.append(s)
	for j in range(j0, j1):
		for i in range(i0, i1):
			var tm := m * Transform2D(0.0, Vector2(i * t.x, j * t.y))
			content.append("q %s cm %s 0 0 %s 0 %s cm /Im%d Do Q" % [_pdf_matrix(tm), _n(t.x), _n(-t.y), _n(t.y), idx])
	content.append("Q")
	return true

static func _pdf_serialize(objs: Array) -> PackedByteArray:
	var pdf := "%PDF-1.4\n%âãÏÓ\n".to_utf8_buffer()
	var offsets := PackedInt64Array()
	for i in objs.size():
		offsets.append(pdf.size())
		pdf.append_array(("%d 0 obj\n" % (i + 1)).to_utf8_buffer())
		pdf.append_array(objs[i])
		pdf.append_array("\nendobj\n".to_utf8_buffer())
	var xref_at := pdf.size()
	var xref := "xref\n0 %d\n0000000000 65535 f \n" % (objs.size() + 1)
	for o in offsets:
		xref += "%010d 00000 n \n" % o
	xref += "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % [objs.size() + 1, xref_at]
	pdf.append_array(xref.to_utf8_buffer())
	return pdf

## Pluma: grosor, remate, unión y guiones.
static func _pdf_pen(it: Dictionary) -> String:
	var s := " %s w %d J %d j %s M " % [_n(it["width"]), clampi(int(it["cap"]), 0, 2),
		clampi(int(it.get("join", 1)), 0, 2), _n(float(it.get("miter", 4.0)))]
	if it.get("dash") is Array:
		s += "[%s] %s d " % [_dash_list(it), _n(float(it.get("dash_offset", 0.0)))]
	return s

## Pinta el relleno o el trazo con un degradado VECTORIAL (o su color si no
## lo lleva). Con paradas transparentes, el alfa va en una máscara suave.
static func _pdf_grad_paint(it: Dictionary, is_stroke: bool, g: Variant, flat: Color, objs: Array, pats: Dictionary,
		gstates: Dictionary, page_xf: Transform2D, size: Vector2) -> String:
	var op := float(it["opacity"])
	var bm := String(it.get("blend", ""))
	var s := "q "
	if g == null:
		s += "/%s gs %s " % [_gs(gstates, flat.a * op, flat.a * op, bm), _pdf_col(flat, is_stroke)]
	else:
		var soft := ""
		if (g["stops"] as Array).any(func(st) -> bool: return (st[1] as Color).a < 0.999):
			var form := "q %s cm /S0 sh Q" % _m6(g["m"])
			objs.append(_pdf_stream("/Type /XObject /Subtype /Form /BBox [0 0 %s %s] /Group << /S /Transparency /CS /DeviceGray >> /Resources << /Shading << /S0 %s >> >>" % [
				_n(size.x), _n(size.y), _shading(g, true)], form.to_utf8_buffer()))
			soft = str(objs.size())
		objs.append(("<< /Type /Pattern /PatternType 2 /Matrix [%s] /Shading %s >>" % [_m6(page_xf * (g["m"] as Transform2D)), _shading(g, false)]).to_utf8_buffer())
		var nm := "P%d" % (pats.size() + 1)
		pats[nm] = objs.size()
		if op < 0.999 or bm != "" or soft != "":
			s += "/%s gs " % _gs(gstates, op, op, bm, soft)
		s += ("/Pattern CS /%s SCN " if is_stroke else "/Pattern cs /%s scn ") % nm
	if is_stroke:
		if it.has("stroke_outline") and not (it["stroke_outline"] as Array).is_empty():
			return s.replace("/Pattern CS", "/Pattern cs").replace(" SCN ", " scn ").replace(" RG ", " rg ") + _pdf_path(it["stroke_outline"], false) + " f Q"
		s += _pdf_pen(it)
	return s + _pdf_path(it["subs"], false) + (" S" if is_stroke else (" f*" if it["evenodd"] else " f")) + " Q"

## Sombreado lineal o radial, igual en PDF y PostScript 3. `alpha`: solo la
## opacidad, en grises.
static func _shading(g: Dictionary, alpha: bool) -> String:
	var p0: Vector2 = g["p0"]
	var p1: Vector2 = g["p1"]
	var st: Array = (g["stops"] as Array).duplicate()
	if float(st[0][0]) > 0.0:
		st.push_front([0.0, st[0][1]])
	if float(st[-1][0]) < 1.0:
		st.append([1.0, st[-1][1]])
	var fns := PackedStringArray()
	var bnd := PackedStringArray()
	var enc := PackedStringArray()
	var last := 0.0
	for i in range(1, st.size()):
		var off := clampf(float(st[i][0]), 0.0, 1.0)
		if off - last < 0.00001:
			if i == st.size() - 1 and not fns.is_empty():
				bnd.remove_at(bnd.size() - 1)
			continue   # salto de color: el tramo de ancho cero no se escribe
		var a: Color = st[i - 1][1]
		var b: Color = st[i][1]
		fns.append("<< /FunctionType 2 /Domain [0 1] /C0 [%s] /C1 [%s] /N 1 >>" % (
			[_n(a.a), _n(b.a)] if alpha else ["%s %s %s" % [_n(a.r), _n(a.g), _n(a.b)], "%s %s %s" % [_n(b.r), _n(b.g), _n(b.b)]]))
		enc.append("0 1")
		if i < st.size() - 1:
			bnd.append(_n6(off))
		last = off
	var fn := fns[0] if fns.size() == 1 else "<< /FunctionType 3 /Domain [0 1] /Functions [%s] /Bounds [%s] /Encode [%s] >>" % [" ".join(fns), " ".join(bnd), " ".join(enc)]
	var radial := int(g["type"]) == 1
	var coords := "%s %s 0 %s %s %s" % [_n6(p0.x), _n6(p0.y), _n6(p0.x), _n6(p0.y), _n6(maxf(p0.distance_to(p1), 0.0001))] if radial \
		else "%s %s %s %s" % [_n6(p0.x), _n6(p0.y), _n6(p1.x), _n6(p1.y)]
	return "<< /ShadingType %d /ColorSpace /%s /Coords [%s] /Extend [true true] /Function %s >>" % [
		3 if radial else 2, "DeviceGray" if alpha else "DeviceRGB", coords, fn]

## Color de la imagen sin su alfa (3 bytes por píxel).
static func _rgb_of(img: Image) -> Image:
	var c := img.duplicate() as Image
	c.clear_mipmaps()
	c.convert(Image.FORMAT_RGB8)
	return c

## Alfa de la imagen en grises, o null si es opaca. Con las funciones nativas
## de Image: byte a byte en GDScript una foto de 12 Mpx congelaba la app.
static func _alpha_of(img: Image) -> Image:
	if img.detect_alpha() == Image.ALPHA_NONE:
		return null
	var white := img.duplicate() as Image
	white.clear_mipmaps()
	white.convert(Image.FORMAT_RGBA8)
	white.adjust_bcs(1.0, 0.0, 1.0)   # todo gris medio, mismo alfa
	white.adjust_bcs(2.1, 1.0, 1.0)   # todo blanco
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(Color.BLACK)
	out.blend_rect(white, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	out.convert(Image.FORMAT_L8)
	return out

static func _pdf_stream(dict: String, data: PackedByteArray, deflate := false) -> PackedByteArray:
	if deflate:
		data = data.compress(FileAccess.COMPRESSION_DEFLATE)
		dict += " /Filter /FlateDecode"
	var b := ("<< %s /Length %d >>\nstream\n" % [dict, data.size()]).replace("<<  /Length", "<< /Length").to_utf8_buffer()
	b.append_array(data)
	b.append_array("\nendstream".to_utf8_buffer())
	return b

static func _gs(gstates: Dictionary, ca: float, CA: float, bm: String = "", soft: String = "") -> String:
	var key := "%s|%s|%s" % [_n(clampf(ca, 0, 1)), _n(clampf(CA, 0, 1)), BLEND_PDF.get(bm, "")]
	if soft != "":
		key += "|" + soft
	if not gstates.has(key):
		gstates[key] = "GS%d" % (gstates.size() + 1)
	return gstates[key]

static func _pdf_col(c: Color, stroke: bool) -> String:
	return "%s %s %s %s" % [_n(c.r), _n(c.g), _n(c.b), "RG" if stroke else "rg"]

static func _pdf_matrix(xf: Transform2D) -> String:
	return "%s %s %s %s %s %s" % [_n(xf.x.x), _n(xf.x.y), _n(xf.y.x), _n(xf.y.y), _n(xf.origin.x), _n(xf.origin.y)]

static func _pdf_path(subs: Array, ps: bool) -> String:
	var parts := PackedStringArray()
	for sub in subs:
		for o in sub["ops"]:
			match o[0]:
				"M": parts.append(_p(o[1]) + (" moveto" if ps else " m"))
				"L": parts.append(_p(o[1]) + (" lineto" if ps else " l"))
				"C": parts.append(_p(o[1]) + " " + _p(o[2]) + " " + _p(o[3]) + (" curveto" if ps else " c"))
		if sub["closed"]:
			parts.append("closepath" if ps else "h")
	return " ".join(parts)

static func _pdf_font(it: Dictionary) -> String:
	return "F%d" % (1 + (1 if it["bold"] else 0) + (2 if it["italic"] else 0))

## Cadena PDF/PostScript en Latin-1 (WinAnsi); lo que no cabe → "?".
static func _pdf_str(s: String) -> String:
	var out := ""
	for ch in s:
		var u := ch.unicode_at(0)
		if ch == "(" or ch == ")" or ch == "\\":
			out += "\\" + ch
		elif u >= 32 and u < 127:
			out += ch
		elif u >= 160 and u <= 255:
			out += "\\%03o" % u
		else:
			out += "?"
	return out

# ═══════════════════════════════════ EPS ═════════════════════════════════════
## PostScript encapsulado (EPSF-3.0). Sin transparencia (no existe en PS):
## las imágenes con alfa se mezclan sobre blanco.
static func to_eps(data_in: Dictionary) -> String:
	var data := texts_to_curves(data_in)   # tu fuente, como curvas
	var size: Vector2 = data["size"]
	var o := PackedStringArray([
		"%!PS-Adobe-3.0 EPSF-3.0",
		"%%%%BoundingBox: 0 0 %d %d" % [ceili(size.x * PT_PER_PX), ceili(size.y * PT_PER_PX)],
		"%%%%HiResBoundingBox: 0 0 %s %s" % [_n(size.x * PT_PER_PX), _n(size.y * PT_PER_PX)],
		"%%Creator: Vectopen",
		"%%LanguageLevel: 3",
		"%%EndComments",
		# Helvetica con codificación Latin-1 (á, é, ñ…), no la estándar de PS.
		"/reencode { findfont dup length dict begin { 1 index /FID ne { def } { pop pop } ifelse } forall /Encoding ISOLatin1Encoding def currentdict end definefont pop } bind def",
		"/Helvetica-L1 /Helvetica reencode /Helvetica-Bold-L1 /Helvetica-Bold reencode",
		"/Helvetica-Oblique-L1 /Helvetica-Oblique reencode /Helvetica-BoldOblique-L1 /Helvetica-BoldOblique reencode",
		"gsave 0 %s translate %s -%s scale 1 setlinejoin" % [_n(size.y * PT_PER_PX), _n(PT_PER_PX), _n(PT_PER_PX)]])
	if data["bg"] != null:
		var bg: Color = data["bg"]
		o.append("%s %s %s setrgbcolor 0 0 %s %s rectfill" % [_n(bg.r), _n(bg.g), _n(bg.b), _n(size.x), _n(size.y)])
	var cur_clip: Variant = null
	for it in data["items"]:
		var clip: Variant = it.get("clip")
		if not is_same(clip, cur_clip):
			if cur_clip != null:
				o.append("grestore")
			if clip != null:
				o.append("gsave newpath %s %s newpath" % [_pdf_path(clip["subs"], true), "eoclip" if clip.get("evenodd", false) else "clip"])
			cur_clip = clip
		match it["t"]:
			"path":
				var path := "newpath " + _pdf_path(it["subs"], true)
				var fill_op := "eofill" if it["evenodd"] else "fill"
				var ops: Array = []
				if it["fill"] != null:
					var f: Color = it["fill"]
					ops.append("gsave %s %s newpath [%s] concat %s shfill grestore" % [path, "eoclip" if it["evenodd"] else "clip", _m6(it["grad"]["m"]), _shading(it["grad"], false)] if it["grad"] != null \
						else "gsave %s %s %s %s setrgbcolor %s grestore" % [path, _n(f.r), _n(f.g), _n(f.b), fill_op])
				if it["stroke"] != null:
					var s: Color = it["stroke"]
					var pen := "%s setlinewidth %d setlinecap %d setlinejoin %s setmiterlimit %s" % [_n(it["width"]), clampi(int(it["cap"]), 0, 2),
						clampi(int(it.get("join", 1)), 0, 2), _n(float(it.get("miter", 4.0))),
						("[%s] %s setdash" % [_dash_list(it), _n(float(it.get("dash_offset", 0.0)))]) if it.get("dash") is Array else ""]
					ops.append("gsave %s %s strokepath clip newpath [%s] concat %s shfill grestore" % [path, pen, _m6(it["sgrad"]["m"]), _shading(it["sgrad"], false)] if it["sgrad"] != null \
						else "gsave %s %s %s %s setrgbcolor %s stroke grestore" % [path, _n(s.r), _n(s.g), _n(s.b), pen])
				if it.get("behind", false):
					ops.reverse()
				o.append_array(ops)
			"text":
				var c: Color = it["color"]
				var size_t: float = it["size"]
				var lh: float = size_t * float(it["line_height"])
				var font: String = ["Helvetica", "Helvetica-Bold", "Helvetica-Oblique", "Helvetica-BoldOblique"][(1 if it["bold"] else 0) + (2 if it["italic"] else 0)] + "-L1"
				var lines: PackedStringArray = String(it["text"]).split("\n")
				for i in lines.size():
					o.append("gsave [%s] concat %s %s %s setrgbcolor /%s findfont %s scalefont setfont 0 %s translate 1 -1 scale 0 0 moveto (%s) show grestore" % [
						_pdf_matrix(it["xf"]), _n(c.r), _n(c.g), _n(c.b), font, _n(size_t), _n(size_t * 0.8 + i * lh), _pdf_str(lines[i])])
			"image":
				var src := (it["image"] as Image).duplicate() as Image
				if src.is_compressed():
					src.decompress()
				src.clear_mipmaps()
				src.convert(Image.FORMAT_RGBA8)
				var img := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
				img.fill(Color.WHITE)
				img.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ZERO)
				img.convert(Image.FORMAT_RGB8)
				var w := img.get_width()
				var h := img.get_height()
				var hex := img.get_data().compress(FileAccess.COMPRESSION_DEFLATE).hex_encode()
				var sz: Vector2 = it["size"]
				o.append("gsave [%s] concat %s %s scale /DeviceRGB setcolorspace << /ImageType 1 /Width %d /Height %d /BitsPerComponent 8 /Decode [0 1 0 1 0 1] /Interpolate true /ImageMatrix [%d 0 0 %d 0 0] /DataSource currentfile /ASCIIHexDecode filter /FlateDecode filter >> image" % [
					_pdf_matrix(it["xf"]), _n(sz.x), _n(sz.y), w, h, w, h])
				for p in range(0, hex.length(), 240):
					o.append(hex.substr(p, 240))
				o.append(">")
				o.append("grestore")
	if cur_clip != null:
		o.append("grestore")
	o.append("grestore")
	o.append("showpage")
	o.append("%%EOF")
	return "\n".join(o) + "\n"
