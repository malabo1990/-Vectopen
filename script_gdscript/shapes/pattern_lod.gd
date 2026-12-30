# =============================================================================
# RUTA: res://script_gdscript/shapes/pattern_lod.gd
# Nitidez de los PATRONES al hacer zoom: al pararse en otra banda (potencias
# de 2), repinta los objetos con patrón para que pidan su textura a la nueva
# resolución. Por turnos, unos milisegundos por fotograma y primero los que se
# ven: 300 objetos de golpe paraban la ventana medio segundo.
# =============================================================================
extends Node

const P = preload("res://script_gdscript/shapes/patterns.gd")
const BUDGET_US := 4000
const STILL_FRAMES := 3

var _band := 0
var _zoom := 0.0
var _still := 0
var _queue: Array = []

func _process(_d: float) -> void:
	if P._users.is_empty():
		return
	var z := get_tree().root.get_canvas_transform().get_scale().x
	_still = _still + 1 if is_equal_approx(z, _zoom) else 0
	_zoom = z
	P.zooming = _still < STILL_FRAMES
	if P.zooming:
		return
	var band := int(floor(log(maxf(z, 1e-4)) / log(2.0)))
	if band != _band:
		_band = band
		_queue = P._users.keys()
		var view := get_tree().root.get_visible_rect()
		var seen := func(k: int) -> bool:
			var n = (P._users[k] as WeakRef).get_ref()
			return n is Node2D and (n as Node2D).is_inside_tree() and view.has_point((n as Node2D).get_global_transform_with_canvas().origin)
		var near := {}
		for k in _queue:
			near[k] = seen.call(k)
		_queue.sort_custom(func(a: int, b: int) -> bool: return not near[a] and near[b])   # se sacan por el final
	var t := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t < BUDGET_US:
		var k: int = _queue.pop_back()
		var n = (P._users[k] as WeakRef).get_ref() if P._users.has(k) else null
		if n == null or not is_instance_valid(n):
			P.forget(k)
		elif (n as CanvasItem).is_visible_in_tree():
			P.warm(n as CanvasItem)
			P.redraw_user(n as CanvasItem)
