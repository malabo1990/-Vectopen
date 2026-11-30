# =============================================================================
# RUTA: res://script_gdscript/shapes/pattern_lod.gd
# Nitidez de los PATRONES al hacer zoom: cuando el zoom cambia de banda
# (potencias de 2), repinta los objetos con patrón visibles para que pidan
# su textura a la nueva resolución (patterns.gd la rasteriza y la guarda).
# =============================================================================
extends Node

const P = preload("res://script_gdscript/shapes/patterns.gd")

var _band := 0

func _process(_d: float) -> void:
	if P._users.is_empty():
		return
	var z := get_tree().root.get_canvas_transform().get_scale().x
	var band := int(floor(log(maxf(z, 1e-4)) / log(2.0)))
	if band == _band:
		return
	_band = band
	for k in P._users.keys():
		var n = (P._users[k] as WeakRef).get_ref()
		if n == null or not is_instance_valid(n):
			P._users.erase(k)
		elif (n as CanvasItem).is_visible_in_tree():
			(n as CanvasItem).queue_redraw()
