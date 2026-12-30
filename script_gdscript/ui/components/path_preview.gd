# =============================================================================
# RUTA: res://script_gdscript/ui/components/path_preview.gd
# VISTA PREVIA sobre el lienzo de «Simplificar» y «Desplazar»: el resultado en
# rojo con sus nodos y, al simplificar, los nodos de ahora en gris. Solo pinta:
# no toca el documento ni sale en lo exportado.
# =============================================================================
extends Node2D

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")

const RED := Color(0.92, 0.2, 0.25, 0.95)
const OLD := Color(0.35, 0.35, 0.38, 0.9)
const MAX_NODES := 3000   # más nodos no se distinguen y cuestan

var _lines: Array = []                 # contornos del resultado (global)
var _new := PackedVector2Array()       # sus nodos
var _old := PackedVector2Array()       # los nodos de ahora
var _z := 0.0

static func on(canvas: Node) -> Node2D:
	var p = canvas.get_node_or_null("PathPreview")
	if p == null:
		p = load("res://script_gdscript/ui/components/path_preview.gd").new()
		p.name = "PathPreview"
		p.z_index = 4095
		p.z_as_relative = false
		p.visibility_layer = 2   # solo editor
		canvas.add_child(p)
	return p

## `shapes` = [[Curve2D global, ¿cerrada?]…]; `old` = nodos de ahora (global).
func show_shapes(shapes: Array, old: PackedVector2Array = PackedVector2Array()) -> void:
	_lines = []
	_new = PackedVector2Array()
	_old = old
	for s in shapes:
		var nodes := X.nodes_of(s[0])
		var pts: PackedVector2Array = X.strand(nodes, s[1], 0.05)["pts"]
		if s[1] and pts.size() > 1:
			pts.append(pts[0])
		_lines.append(pts)
		for nd in nodes:
			_new.append(nd[0])
	visible = true
	queue_redraw()

func clear() -> void:
	_lines = []
	_new = PackedVector2Array()
	_old = PackedVector2Array()
	visible = false
	queue_redraw()

func _zoom() -> float:
	return maxf(get_viewport().get_canvas_transform().get_scale().x, 0.0001)

func _process(_d: float) -> void:
	if visible and not is_equal_approx(_z, _zoom()):
		queue_redraw()

func _draw() -> void:
	_z = _zoom()
	var px := 1.0 / _z
	var inv := get_global_transform().affine_inverse()
	if _old.size() <= MAX_NODES:
		for p in inv * _old:
			draw_rect(Rect2(p - Vector2.ONE * 2.5 * px, Vector2.ONE * 5.0 * px), Color(1, 1, 1, 0.85))
			draw_rect(Rect2(p - Vector2.ONE * 2.5 * px, Vector2.ONE * 5.0 * px), OLD, false, px)
	for l in _lines:
		if l.size() >= 2:
			var q: PackedVector2Array = inv * (l as PackedVector2Array)
			draw_polyline(q, Color(1, 1, 1, 0.85), 3.4 * px, true)
			draw_polyline(q, RED, 1.6 * px, true)
	if _new.size() <= MAX_NODES:
		for p in inv * _new:
			draw_rect(Rect2(p - Vector2.ONE * 4.0 * px, Vector2.ONE * 8.0 * px), Color.WHITE)
			draw_rect(Rect2(p - Vector2.ONE * 4.0 * px, Vector2.ONE * 8.0 * px), RED, false, 1.6 * px)
