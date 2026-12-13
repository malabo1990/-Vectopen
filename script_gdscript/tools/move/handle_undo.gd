## Ctrl+Z para los tiradores del lienzo que guardan su estado en metadatos o
## propiedades del nodo: envolvente, deformación por malla, cotas CAD y texto
## en trazado. Al empezar a arrastrar se toma una foto ([method snapshot]); al
## soltar, [method commit] crea UN paso de deshacer con el antes y el después
## (nada si no cambió).
##
## Revisión 2026-12-11: estos cuatro tiradores (Gemini, 0.4.0) cambiaban el
## documento sin pasar por HistoryManager: Ctrl+Z no los deshacía.
extends RefCounted

## Propiedades de figura que el solucionador CAD puede cambiar.
const SHAPE_PROPS: Array[String] = [
	"position", "rotation", "scale", "vertices", "size", "radius", "radius_x", "radius_y",
	"corner_radius", "corner_round", "sides", "points_count", "inner_radius_ratio", "stroke_width",
]

static func _copy(v: Variant) -> Variant:
	# Curvas (Curve2D) y otros recursos se cambian EN EL SITIO: hay que copiarlos
	# o el «antes» y el «después» serían el mismo objeto.
	if v is Resource:
		return (v as Resource).duplicate(true)
	if v is Array:
		var out: Array = []
		for e in (v as Array):
			out.append(_copy(e))
		return out
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is PackedVector2Array:
		return (v as PackedVector2Array).duplicate()
	return v

## Foto de [param nodes]: los metadatos [param metas] y, si [param with_props],
## las propiedades de [constant SHAPE_PROPS] que tenga cada nodo; más
## [param extra_props] (por ejemplo visible, artboard_size, material).
static func snapshot(nodes: Array, metas: Array, with_props: bool = false, extra_props: Array = []) -> Array:
	var out: Array = []
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var node := n as Node
		var meta := {}
		for m in metas:
			meta[m] = _copy(node.get_meta(m)) if node.has_meta(m) else null
		var prop := {}
		var names: Array = (SHAPE_PROPS as Array) + extra_props if with_props else extra_props
		for p in names:
			if p in node:
				prop[p] = _copy(node.get(p))
		out.append({"node": node, "meta": meta, "prop": prop})
	return out

static func restore(snap: Array, refresh: Callable = Callable()) -> void:
	for e in snap:
		var n = e["node"]
		if not is_instance_valid(n):
			continue
		var node := n as Node
		var meta: Dictionary = e["meta"]
		for m in meta:
			if meta[m] == null:
				if node.has_meta(m):
					node.remove_meta(m)
			else:
				node.set_meta(m, _copy(meta[m]))
		var prop: Dictionary = e["prop"]
		for p in prop:
			node.set(p, _copy(prop[p]))
		if node is CanvasItem:
			(node as CanvasItem).queue_redraw()
	if refresh.is_valid():
		refresh.call()

static func _signature(snap: Array) -> String:
	var parts: Array = []
	for e in snap:
		var props := {}
		for k in (e["prop"] as Dictionary):
			props[k] = _plain(e["prop"][k])
		parts.append([e["meta"], props])
	return var_to_str(parts)

## Valor comparable: una curva se compara por sus puntos, no por su id.
static func _plain(v: Variant) -> Variant:
	if v is Curve2D:
		var c := v as Curve2D
		var pts: Array = []
		for i in c.point_count:
			pts.append([c.get_point_position(i), c.get_point_in(i), c.get_point_out(i)])
		return pts
	if v is Array:
		var out: Array = []
		for e in (v as Array):
			out.append(_plain(e))
		return out
	return v

## Registra el paso [param action_name] si algo cambió entre las dos fotos.
## [param refresh] se llama tras deshacer y rehacer (resincronizar el texto,
## el panel CAD...). Devuelve true si se registró.
static func commit(action_name: String, before: Array, after: Array, refresh: Callable = Callable()) -> bool:
	if before.is_empty() or _signature(before) == _signature(after):
		return false
	var t := Engine.get_main_loop() as SceneTree
	var hm := t.root.get_node_or_null("HistoryManager") if t else null
	if hm == null or not hm.has_method("register_action"):
		return false
	hm.register_action(action_name)
	hm.add_do(func() -> void: restore(after, refresh))
	hm.add_undo(func() -> void: restore(before, refresh))
	hm.commit()
	return true
