# =============================================================================
# RUTA: res://script_gdscript/canvas/blend_follow.gd
# Mientras se arrastra una figura de una FUSIÓN (Mover, nodos, tiradores), sus
# pasos la siguen. Antes se quedaban quietos hasta soltar. Solo trabaja con el
# botón pulsado y algo elegido; si rehacerlos cuesta, se salta fotogramas, y si
# cuesta demasiado (textos, modelos 3D) espera a que se suelte, como siempre.
# =============================================================================
extends Node

const B = preload("res://script_gdscript/shapes/blend.gd")
const TOO_SLOW := 40000   # µs

var _next := 0
var _skip := {}           # fusiones que en este arrastre van a esperar
var _touched: Array = []

func _init() -> void:
	name = "BlendFollow"

func _process(_d: float) -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if not _touched.is_empty():   # un arrastre cancelado no pasa por el historial
			for g in _touched:
				if is_instance_valid(g) and g.is_inside_tree():
					B._sync_one(g)
			_touched = []
		_skip = {}
		return
	if Time.get_ticks_usec() < _next or get_tree().get_node_count_in_group(B.GROUP) == 0:
		return
	var sm := get_node_or_null("/root/SelectionManager")
	var t := Time.get_ticks_usec()
	var seen := {}
	for n in (sm.get_selected() if sm else []):
		var g: Node2D = B.blend_of(n) if is_instance_valid(n) else null
		if g == null or g == n or seen.has(g) or _skip.has(g):
			continue
		seen[g] = true
		var u := Time.get_ticks_usec()
		if B._sync_one(g) and not _touched.has(g):
			_touched.append(g)
		if Time.get_ticks_usec() - u > TOO_SLOW:
			_skip[g] = true
	var cost := Time.get_ticks_usec() - t
	_next = t + cost + (cost * 2 if cost > 5000 else 0)
