# =============================================================================
# RUTA: res://script_gdscript/text/text_shape_fx.gd
# EFECTOS DE FORMA EN TEXTOS: los contornos de las letras (los del overlay
# vectorial, WorldTextLabel) pasan por los efectos de forma del texto y de los
# grupos que lo contienen, en el espacio del texto y con la caja del texto
# ENTERO (Arco dobla la frase, Onda la ondula, Repetición copia el texto…).
#
# Expone la misma interfaz que el label para TextFx (_get_triangle_polys,
# _get_stroke_polys, _effective_runs…): TextFx pinta las letras deformadas
# (con el color de cada tramo) en lugar del texto original, y la sombra, el
# contorno o la extrusión siguen la forma nueva sin cambiar nada más.
# Los huecos de las letras (o, a, e…) se conservan: exteriores y huecos pasan
# por el efecto por separado («Desplazar» engorda la letra: el hueco encoge).
# =============================================================================
extends RefCounted

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const TextFx = preload("res://script_gdscript/text/text_fx.gd")
const _BrushR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")

var shape: Node2D
var _key := 0
var _tris: Array = []      # [{poly, run}] (huecos unidos)
var _strokes: Array = []   # [{contours, run}]
var _bounds := Rect2()
var _src_ref = null
## TextFx escala por font_size / _outline_fs: aquí todo está ya en el espacio
## del texto.
@warning_ignore("unused_private_class_variable")
var _outline_fs := 1

func _init(s: Node2D) -> void:
	shape = s

## Repinta un texto tras cambiar sus efectos de forma (o los de su grupo).
static func sync(s: Node2D) -> void:
	TextFx.sync(s)

## ¿El texto tiene efectos de forma (propios o de un grupo)?
static func has_shape(s: Node) -> bool:
	if not is_instance_valid(s) or s is Line2D:
		return false
	if not (s.has_meta("shape_type") and String(s.get_meta("shape_type")).begins_with("text")):
		return false
	var raw = s.get_meta("effects") if s.has_meta("effects") else null
	if raw is Array and PathFx.has_any(raw):
		return true
	return not PathFx.group_chain(s).is_empty()

## Caja GLOBAL del texto deformado (o Rect2() si no tiene efectos de forma).
static func global_rect(s: Node2D) -> Rect2:
	if not has_shape(s):
		return Rect2()
	var tf = s.get_node_or_null(TextFx.NAME)
	if tf == null or not tf.has_method("_geom"):
		return Rect2()
	var g = tf._geom()
	if g == null or not g.has_method("bounds"):
		return Rect2()
	var lr: Rect2 = g.bounds()
	if not lr.has_area():
		return Rect2()
	var xf := s.get_global_transform()
	var r := Rect2(xf * lr.position, Vector2.ZERO)
	for v in [xf * Vector2(lr.end.x, lr.position.y), xf * lr.end, xf * Vector2(lr.position.x, lr.end.y)]:
		r = r.expand(v)
	return r

# ── interfaz que usa TextFx ──────────────────────────────────────────────────
func _label():
	return shape.get_node_or_null("DisplayLabel") if is_instance_valid(shape) else null

func _get_triangle_polys() -> Array:
	_update()
	return _tris

func _get_stroke_polys() -> Array:
	_update()
	return _strokes

func _effective_runs() -> Array:
	var dl = _label()
	return dl._effective_runs() if dl and dl.has_method("_effective_runs") else []

func get_theme_font_size(_n: StringName) -> int:
	return 1

func get_transform() -> Transform2D:
	return Transform2D.IDENTITY

func get_theme_color(n: StringName) -> Color:
	var dl = _label()
	return dl.get_theme_color(n) if dl and dl.has_method("get_theme_color") else Color.BLACK

func bounds() -> Rect2:
	_update()
	return _bounds

## Glifos deformados por separado: [{outers, holes, run}] en el espacio del texto
## (lo usa «Expandir»).
func glyph_shapes() -> Array:
	_update()
	return _glyphs

var _glyphs: Array = []

# ── deformación ──────────────────────────────────────────────────────────────
func _update() -> void:
	var dl = _label()
	if dl == null or not dl.has_method("_get_stroke_polys"):
		return
	var src: Array = dl._get_stroke_polys()
	var raw = shape.get_meta("effects") if shape.has_meta("effects") else []
	var own: Array = PathFx.active(raw) if raw is Array else []
	var chain := PathFx.group_chain(shape)
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl.get("_outline_fs"))))
	var xf: Transform2D = dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	var key := hash([var_to_str(own), PathFx.chain_key(shape, chain), xf])
	if key == _key and is_same(src, _src_ref):
		return
	_key = key
	_src_ref = src
	# Arrays NUEVOS: TextFx detecta el cambio por identidad.
	_tris = []
	_strokes = []
	_glyphs = []
	_bounds = Rect2()
	# 1) contornos en el espacio del texto, exteriores / huecos por letra
	var glyphs: Array = []
	var all_rect := Rect2()
	var first := true
	for g in src:
		var cs: Array = []
		for c in g.get("contours", []):
			var ring: PackedVector2Array = xf * (c as PackedVector2Array)
			if ring.size() >= 3:
				cs.append(ring)
				for p in ring:
					if first:
						all_rect = Rect2(p, Vector2.ZERO)
						first = false
					else:
						all_rect = all_rect.expand(p)
		var outers: Array = []
		var holes: Array = []
		for i in cs.size():
			var depth := 0
			for j in cs.size():
				if i != j and Geometry2D.is_point_in_polygon((cs[i] as PackedVector2Array)[0], cs[j]):
					depth += 1
			if depth % 2 == 0:
				outers.append(cs[i])
			else:
				holes.append(cs[i])
		glyphs.append({"outers": outers, "holes": holes, "run": int(g.get("run", 0))})
	# efectos POR VÉRTICE (Zigzag, Fruncir, Redondear): sobre el contorno
	# simplificado; las curvas de las letras tienen muchos puntos juntos y
	# cada uno sería una esquina (salía ruido o nada).
	var vertex := false
	for f in own:
		vertex = vertex or String(f.get("type", "")) in _BrushR._VERTEX_FX
	for e in chain:
		for f in e[1]:
			vertex = vertex or String(f.get("type", "")) in _BrushR._VERTEX_FX
	if vertex:
		var eps := maxf(all_rect.size.y * 0.025, 0.5)
		for g in glyphs:
			g["outers"] = (g["outers"] as Array).map(func(r): return _simplify_closed(r, eps))
			g["holes"] = (g["holes"] as Array).map(func(r): return _simplify_closed(r, eps))
	# 2) efectos (propios con la caja del texto; luego los de los grupos)
	var own_h := _negate_offset(own)
	var chain_h: Array = []
	for e in chain:
		chain_h.append([e[0], _negate_offset(e[1])])
	var bfirst := true
	for g in glyphs:
		var outs: Array = g["outers"]
		var hs: Array = g["holes"]
		if not own.is_empty():
			outs = _apply_own(outs, own, all_rect, outs)
			hs = _apply_own(hs, own_h, all_rect, g["outers"]) if not hs.is_empty() else hs
		if not chain.is_empty():
			outs = PathFx.apply_chain(shape, outs, true, chain)
			hs = PathFx.apply_chain(shape, hs, true, chain_h) if not hs.is_empty() else hs
		outs = outs.filter(func(r) -> bool: return (r as PackedVector2Array).size() >= 3).map(func(r): return _orient(r, false))
		hs = hs.filter(func(r) -> bool: return (r as PackedVector2Array).size() >= 3).map(func(r): return _orient(r, true))
		var run: int = g["run"]
		_glyphs.append({"outers": outs, "holes": hs, "run": run})
		_strokes.append({"contours": outs + hs, "run": run})
		# relleno robusto: cada exterior sin cruces (unión consigo mismo) y
		# los huecos restados; par-impar para triangular
		var fill: Array = []
		for o in outs:
			fill.append_array(Geometry2D.merge_polygons(o, o))
		for h in hs:
			var hole_ccw := _orient(h, false)
			var nxt: Array = []
			for f in fill:
				if Geometry2D.is_polygon_clockwise(f):
					nxt.append(f)
				else:
					nxt.append_array(Geometry2D.clip_polygons(f, hole_ccw))
			fill = nxt
		for poly in _StrokeGeom.evenodd_fill(fill):
			if (poly as PackedVector2Array).size() >= 3:
				_tris.append({"poly": poly, "run": run})
		for o in outs:
			for p in o:
				if bfirst:
					_bounds = Rect2(p, Vector2.ZERO)
					bfirst = false
				else:
					_bounds = _bounds.expand(p)

## Efectos propios del texto: con la caja del texto entero, salvo «Fruncir y
## engordar», que va LETRA A LETRA (con el centro de toda la frase las letras
## de los extremos salían disparadas). `glyph_src`: contornos de la letra para
## su caja.
static func _apply_own(rings: Array, fxs: Array, text_rect: Rect2, glyph_src: Array) -> Array:
	var has_pucker := false
	for f in fxs:
		has_pucker = has_pucker or String(f.get("type", "")) == "Pucker Bloat"
	if not has_pucker:
		return PathFx.apply_ref(rings, true, fxs, text_rect)
	var cur := rings
	var ref := text_rect
	var gref := PathFx._bounds(glyph_src)
	for f in fxs:
		var pk := String(f.get("type", "")) == "Pucker Bloat"
		cur = PathFx.apply_ref(cur, true, [f], gref if pk else ref)
		# las cajas también pasan por el efecto
		var box := PackedVector2Array([ref.position, Vector2(ref.end.x, ref.position.y), ref.end, Vector2(ref.position.x, ref.end.y)])
		var nb := PathFx._bounds(PathFx.apply_ref([box], true, [f], ref))
		ref = nb if nb.has_area() else ref
		var gb := PathFx._bounds(cur)
		gref = gb if gb.has_area() else gref
	return cur

## Para los huecos, «Desplazar» va al revés (la letra engorda → el hueco encoge).
static func _negate_offset(fxs: Array) -> Array:
	var out: Array = []
	for f in fxs:
		if String(f.get("type", "")) == "Offset Path":
			var d: Dictionary = (f as Dictionary).duplicate()
			d["distance"] = -float(f.get("distance", PathFx.KINDS["Offset Path"]["distance"]))
			out.append(d)
		else:
			out.append(f)
	return out

static func _simplify_closed(r: PackedVector2Array, eps: float) -> PackedVector2Array:
	if r.size() < 8:
		return r
	var open := r.duplicate()
	open.append(r[0])
	var s := _BrushR.simplify(open, eps)
	if s.size() >= 2 and s[0].is_equal_approx(s[s.size() - 1]):
		s.remove_at(s.size() - 1)
	return s if s.size() >= 3 else r

static func _orient(r: PackedVector2Array, clockwise: bool) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(r) != clockwise:
		var q := r.duplicate()
		q.reverse()
		return q
	return r
