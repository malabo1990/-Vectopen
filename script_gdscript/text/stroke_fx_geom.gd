# =============================================================================
# RUTA: res://script_gdscript/text/stroke_fx_geom.gd
# Geometría de un trazo de PINCEL (Line2D) para los efectos del panel
# "Efectos" (TextFx). Expone la misma interfaz que WorldTextLabel usa con
# TextFx (_get_triangle_polys / _get_stroke_polys …): así sombra, brillo,
# contorno, superposiciones, desenfoque y extrusión funcionan igual en un
# trazo que en un texto. Antes los efectos de un trazo se guardaban en su
# meta "effects" pero no se dibujaba nada.
#
# La silueta es la línea engordada (Geometry2D.offset_polyline) con sus
# uniones y extremos; se recalcula solo si cambian puntos, grosor o estilo.
# =============================================================================
extends RefCounted

const TextFx = preload("res://script_gdscript/text/text_fx.gd")
const _BrushR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

var line: Line2D = null
## TextFx escala los polígonos por font_size / _outline_fs: en un trazo, 1.
@warning_ignore("unused_private_class_variable")
var _outline_fs := 1

var _key := ""
var _tris: Array = []      # [{poly, run}] polígonos simples (huecos unidos)
var _strokes: Array = []   # [{contours, run}] contornos reales (exterior + huecos)
var _bounds := Rect2()

func _init(l: Line2D) -> void:
	line = l

# ── interfaz que usa TextFx ──────────────────────────────────────────────────
func _get_triangle_polys() -> Array:
	_update()
	return _tris

func _get_stroke_polys() -> Array:
	_update()
	return _strokes

func _effective_runs() -> Array:
	_update()
	return _runs

# TEXTO EN TRAZADO: relleno y contorno por separado, con los colores de cada
# letra, igual que un texto normal. Antes iban juntos en una sola silueta y los
# efectos tapaban el contorno de unas letras sí y de otras no.
var _runs: Array = []     # [{color, stroke_width, stroke_color}]
var base_font_size := 1

func has_stroke() -> bool:
	_update()
	return _runs.any(func(r) -> bool: return float(r["stroke_width"]) > 0.0)

func stroke_width() -> float:
	_update()
	var w := 0.0
	for r in _runs:
		w = maxf(w, float(r["stroke_width"]))
	return w

func stroke_color() -> Color:
	_update()
	for r in _runs:
		if float(r["stroke_width"]) > 0.0:
			return r["stroke_color"]
	return Color(0, 0, 0, 0)

static func _reach(p: PackedVector2Array) -> float:
	var m := 0.0
	for q in p:
		m = maxf(m, q.distance_squared_to(p[0]))
	return sqrt(m)

func _update_letters() -> void:
	var OB = load("res://script_gdscript/shapes/object_brush.gd")
	var bo: Dictionary = line.get_meta("brush_obj", {})
	var src: Array = OB.from_data(bo.get("src", []))
	if src.is_empty():
		return
	var pcs: Array = src[0]
	var ax: Array = _BrushR.centerline(line)
	var laid: Array = OB.outlines(ax[0], ax[1], src, bo.get("params", {}))
	# medio grosor del contorno de cada letra, en unidades del texto
	var fr := {}
	var er := {}
	for pc in pcs:
		var d: Dictionary = er if int(pc.get("e", 0)) == 1 else fr
		var r: Rect2 = OB._obj_rect([pc])
		var g := int(pc.get("g", -1))
		d[g] = (d[g] as Rect2).merge(r) if d.has(g) else r
	var ec := {}
	for pc in pcs:
		if int(pc.get("e", 0)) == 1:
			ec[int(pc.get("g", -1))] = pc["col"]
	var ids := {}
	var eps := maxf(line.width * 0.0005, 0.001)
	var first := true
	for o in laid:
		for v in o["pts"]:
			_bounds = Rect2(v, Vector2.ZERO) if first else _bounds.expand(v)
			first = false
		if int(o.get("e", 0)) == 1 or (o["pts"] as PackedVector2Array).size() < 3:
			continue
		var pc: Dictionary = pcs[int(o.get("i", 0))] if int(o.get("i", 0)) < pcs.size() else {}
		var g := int(pc.get("g", -1))
		var hw := 0.0
		if er.has(g) and fr.has(g):
			var a: Rect2 = fr[g]
			var b: Rect2 = er[g]
			hw = minf(minf(a.position.x - b.position.x, a.position.y - b.position.y), minf(b.end.x - a.end.x, b.end.y - a.end.y))
			hw = maxf(hw, 0.0) * _reach(o["pts"]) / maxf(_reach(pc["pts"]), 0.0001)
		var run := {"color": o["col"], "stroke_width": snappedf(hw * 2.0, 0.01), "stroke_color": ec.get(g, Color(0, 0, 0, 0))}
		var id := hash(run)
		if not ids.has(id):
			ids[id] = _runs.size()
			_runs.append(run)
		if Geometry2D.triangulate_polygon(o["pts"]).is_empty():
			for c in Geometry2D.decompose_polygon_in_convex(o["pts"]):
				_tris.append({"poly": c, "run": ids[id]})
		else:
			_tris.append({"poly": o["pts"], "run": ids[id]})
		_strokes.append({"contours": Geometry2D.offset_polygon(o["pts"], eps), "run": ids[id]})

func get_theme_font_size(_n: StringName) -> int:
	return 1

## Los polígonos ya están en el espacio local del Line2D (= el de las capas).
func get_transform() -> Transform2D:
	return Transform2D.IDENTITY

func get_theme_color(_n: StringName) -> Color:
	if not _runs.is_empty():
		return _runs[0]["color"]
	if is_instance_valid(line):
		if line.gradient is Gradient and line.gradient.get_point_count() > 0:
			return line.gradient.get_color(0)
		return line.default_color
	return Color.BLACK

func bounds() -> Rect2:
	_update()
	return _bounds

# ── silueta ──────────────────────────────────────────────────────────────────
func _update() -> void:
	if not is_instance_valid(line):
		_tris = []
		_strokes = []
		return
	var w := _avg_width()
	var key := "%d|%s|%d|%d|%d|%s|%d" % [hash(line.points), w, line.joint_mode, line.begin_cap_mode,
		line.end_cap_mode, line.closed, _BrushR.shape_fx_key(line)]
	if line.has_meta("brush_ref"):
		key += "|%d" % hash(line.get_meta("brush_obj", {}))
	if key == _key:
		return
	_key = key
	# Arrays NUEVOS: TextFx detecta el cambio de geometría por identidad.
	_tris = []
	_strokes = []
	_bounds = Rect2()
	_runs = []
	var pts := line.points
	if pts.size() < 2 or w <= 0.0:
		return
	if line.has_meta("brush_ref"):
		_update_letters()
		return
	var join := Geometry2D.JOIN_ROUND
	if line.joint_mode == Line2D.LINE_JOINT_SHARP:
		join = Geometry2D.JOIN_MITER
	elif line.joint_mode == Line2D.LINE_JOINT_BEVEL:
		join = Geometry2D.JOIN_SQUARE
	var end := Geometry2D.END_JOINED if line.closed else _end_type(line.begin_cap_mode)
	var polys: Array = []
	if not _BrushR.has_fx(line):
		polys = Geometry2D.offset_polyline(pts, w * 0.5, join, end)
	else:
		# efectos de forma: la silueta de TODOS los ejes resultantes, unida
		var outs: Array = []
		var holes0: Array = []
		for ax in _BrushR.fx_axes(line):
			for q in Geometry2D.offset_polyline(ax, w * 0.5, join, end):
				if Geometry2D.is_polygon_clockwise(q):
					holes0.append(q)
				else:
					outs.append(q)
		polys = _PathFx._union(outs) + holes0
	if polys.is_empty():
		return

	# Exteriores y huecos por anidamiento (profundidad par = exterior).
	var outers: Array = []
	var holes: Array = []
	for i in polys.size():
		var p: PackedVector2Array = polys[i]
		var depth := 0
		for j in polys.size():
			if i != j and Geometry2D.is_point_in_polygon(p[0], polys[j]):
				depth += 1
		if depth % 2 == 0:
			outers.append(p)
		else:
			holes.append(p)
	_strokes.append({"contours": polys, "run": 0})

	for o in outers:
		var poly: PackedVector2Array = o
		for h in holes:
			if Geometry2D.is_point_in_polygon((h as PackedVector2Array)[0], o):
				poly = TextFx._bridge(poly, h)
		if not Geometry2D.triangulate_polygon(poly).is_empty():
			_tris.append({"poly": poly, "run": 0})
		else:
			for c in Geometry2D.decompose_polygon_in_convex(poly):
				_tris.append({"poly": c, "run": 0})

	var first := true
	for p in polys:
		for v in p:
			if first:
				_bounds = Rect2(v, Vector2.ZERO)
				first = false
			else:
				_bounds = _bounds.expand(v)

## Grosor medio (el pincel con presión usa width_curve).
func _avg_width() -> float:
	var w := line.width
	if line.width_curve:
		var acc := 0.0
		for i in 9:
			acc += line.width_curve.sample(i / 8.0)
		w *= acc / 9.0
	return w

static func _end_type(cap: int) -> int:
	match cap:
		Line2D.LINE_CAP_ROUND:
			return Geometry2D.END_ROUND
		Line2D.LINE_CAP_BOX:
			return Geometry2D.END_SQUARE
	return Geometry2D.END_BUTT
