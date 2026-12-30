# =============================================================================
# RUTA: res://script_gdscript/tools/smart_join.gd
# UNIÓN INTELIGENTE al soltar la pluma o el pincel: si está encendida, el trazo
# recién dibujado se engancha a los que cruza (path_joining.gd). Se calcula una
# vez, al terminar; es su propio paso de deshacer (Ctrl+Z deja el trazo suelto).
# =============================================================================
extends RefCounted

const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")

## Devuelve el trazo que queda: el mismo, o el resultado de unirlo.
static func after_draw(node: Node2D) -> Node2D:
	if not Settings.value("join_on") or not is_instance_valid(node) or not node.is_inside_tree():
		return node
	var pm := node.get_node_or_null("/root/PluginManager")
	if pm == null or pm.api == null:
		return node
	var zoom := maxf(node.get_viewport().get_canvas_transform().get_scale().x, 0.0001)
	return pm.api.join_path(node, [], {
		"reach": float(Settings.value("join_reach")) / zoom,
		"close": Settings.value("join_close"),
		"smooth": Settings.value("join_smooth"),
	})
