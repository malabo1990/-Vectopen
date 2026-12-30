# =============================================================================
# RUTA: res://script_gdscript/canvas/smart_fill_follow.gd
# Mientras se arrastra una línea (Mover, nodos…), sus zonas del Relleno
# inteligente la siguen. Solo trabaja con el botón pulsado y algo elegido, y si
# rehacerlas cuesta, se salta fotogramas para que el arrastre no se frene.
# =============================================================================
extends Node

const S = preload("res://script_gdscript/shapes/fill/smart_fill.gd")

var _next := 0

func _init() -> void:
	name = "SmartFillFollow"

func _process(_d: float) -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Time.get_ticks_usec() < _next \
			or get_tree().get_node_count_in_group(S.GROUP) == 0:
		return
	var sm := get_node_or_null("/root/SelectionManager")
	var sel: Array = sm.get_selected() if sm else []
	if sel.is_empty():
		return
	var t := Time.get_ticks_usec()
	S.follow(sel)
	var cost := Time.get_ticks_usec() - t
	_next = t + cost + (cost * 2 if cost > 4000 else 0)
