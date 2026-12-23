# =============================================================================
# DEGRADADO DEL RELLENO DE UN TEXTO en el lienzo (tecla G): la misma API que
# VectorShape y brush_stroke_render.gd (fill_gradient, puntos 0..1 en la caja
# de selección…), para que la caja de selección dibuje su línea y sus puntos.
# La verdad está en la meta `text_fill_grad`; esto solo la lee y la escribe.
# =============================================================================
extends RefCounted

const META := "text_fill_grad"
const KINDS := ["linear", "radial", "conic", "diamond", "box", "spiral", "reflected"]
const NONE := Vector2(-1, -1)

var shape: Node2D
var _internal_point_update := false
var _ref = null          # meta ya leída (por identidad)
var _g: Gradient = null
var _type := 0
var _angle := 0.0
var _p0 := NONE
var _p1 := NONE

func _init(s: Node2D = null) -> void:
	shape = s

static func is_text(n) -> bool:
	return n is Node2D and String(n.get_meta("shape_type", "")).begins_with("text_") and n.has_node("DisplayLabel")

static func type_of(kind: String) -> int:
	match kind:
		"angular", "sweep": return 2
		"square": return 4
		"reflexionado", "mirror": return 6
	return maxi(0, KINDS.find(kind))

## Caja del texto: la MISMA que usa la caja de selección.
static func box_of(s: Node2D) -> Rect2:
	if load("res://script_gdscript/text/text_shape_fx.gd").has_shape(s):
		var tf = s.get_node_or_null("TextFx")
		var geo = tf._geom() if tf else null
		if geo and geo.has_method("bounds") and (geo.bounds() as Rect2).has_area():
			return geo.bounds()
	return load("res://script_gdscript/text/text_box.gd").local_rect(s)

func _pull() -> void:
	if not is_instance_valid(shape):
		return
	var m = shape.get_meta(META) if shape.has_meta(META) else null
	if is_same(m, _ref):
		return
	_ref = m
	_g = null
	_p0 = NONE
	_p1 = NONE
	if not (m is Dictionary):
		return
	_type = type_of(String(m.get("type", "linear")))
	_angle = float(m.get("angle", 0.0))
	_p0 = m.get("p0", NONE)
	_p1 = m.get("p1", NONE)
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for st in m.get("stops", []):
		offs.append(float(st[0]))
		cols.append(st[1])
	if offs.size() >= 2:
		_g = Gradient.new()
		_g.offsets = offs
		_g.colors = cols
	if _p0 == NONE or _p1 == NONE:
		_ends_from_angle()

## Degradado guardado solo con su ángulo (antes de tener puntos): los extremos
## que reproducen lo que se ve (cubría la caja de las LETRAS).
func _ends_from_angle() -> void:
	var dir := Vector2.from_angle(_angle)
	var half := dir * (absf(dir.x) + absf(dir.y)) * 0.5
	var a := Vector2(0.5, 0.5) - half
	var b := Vector2(0.5, 0.5) + half
	var box := box_of(shape)
	var tf = shape.get_node_or_null("TextFx")
	var dl = tf._geom() if tf else null
	if dl != null and box.has_area():
		var r: Rect2 = tf._glyph_xform(dl) * (tf._bbox(dl._get_triangle_polys()) as Rect2)
		if r.has_area():
			a = (r.position + a * r.size - box.position) / box.size
			b = (r.position + b * r.size - box.position) / box.size
	_p0 = a
	_p1 = b

## Escribe el estado en el texto y lo repinta (barato: solo uniformes).
func queue_redraw() -> void:
	if not is_instance_valid(shape) or _g == null or _g.get_point_count() < 2:
		return
	var stops: Array = []
	for i in _g.get_point_count():
		stops.append([_g.get_offset(i), _g.get_color(i)])
	var ic := shape.get_tree().root.get_node_or_null("InspectorCore") if shape.is_inside_tree() else null
	if ic == null:
		return
	ic._write_text_fill_grad(shape, {"type": KINDS[_type], "angle": _angle, "p0": _p0, "p1": _p1, "stops": stops})
	_ref = shape.get_meta(META) if shape.has_meta(META) else null

var fill_gradient: Gradient:
	get:
		_pull()
		return _g

var fill_gradient_type: int:
	get:
		_pull()
		return _type

var fill_gradient_angle: float:
	get:
		_pull()
		return _angle
	set(v):
		_pull()
		_angle = v
		if not _internal_point_update:
			var c := (_p0 + _p1) * 0.5
			var d := Vector2.from_angle(v) * _p0.distance_to(_p1) * 0.5
			_p0 = c - d
			_p1 = c + d

var fill_gradient_p0: Vector2:
	get:
		_pull()
		return _p0
	set(v):
		_pull()
		_p0 = v

var fill_gradient_p1: Vector2:
	get:
		_pull()
		return _p1
	set(v):
		_pull()
		_p1 = v

func has_gradient_fill() -> bool:
	_pull()
	return _g != null and _g.get_point_count() >= 2

func get_gradient_p0_norm() -> Vector2:
	return fill_gradient_p0

func get_gradient_p1_norm() -> Vector2:
	return fill_gradient_p1

func set_gradient_points(p0_norm: Vector2, p1_norm: Vector2) -> void:
	_pull()
	_p0 = p0_norm
	_p1 = p1_norm
	if _p0.distance_squared_to(_p1) > 0.0001:
		_angle = (_p1 - _p0).angle()

func set_gradient_endpoint_0(v: Vector2) -> void:
	set_gradient_points(v, fill_gradient_p1)

func set_gradient_endpoint_1(v: Vector2) -> void:
	set_gradient_points(fill_gradient_p0, v)

## Degradado inicial al pulsar G: del color del texto a blanco (o casi negro),
## de izquierda a derecha, igual que las figuras. Por ColorCore: se deshace.
func ensure_default_gradient() -> void:
	if has_gradient_fill() or not is_instance_valid(shape) or not shape.is_inside_tree():
		return
	var base: Color = shape.get_meta("text_color", Color.BLACK)
	base.a = 1.0
	var g := Gradient.new()
	g.set_color(0, base)
	g.set_color(1, Color.WHITE if base.get_luminance() < 0.6 and base.get_luminance() > 0.05 else Color(0.2, 0.5, 0.9) if base.get_luminance() <= 0.05 else Color(0.1, 0.1, 0.1))
	var cc := shape.get_tree().root.get_node_or_null("ColorCore")
	if cc:
		cc.set_paint(cc.make_linear(g, 0.0, Vector2(0.0, 0.5), Vector2(1.0, 0.5)), "fill")
