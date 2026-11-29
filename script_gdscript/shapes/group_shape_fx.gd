# =============================================================================
# RUTA: res://script_gdscript/shapes/group_shape_fx.gd
# EFECTOS DE FORMA DE UN GRUPO: nodo interno que vigila el grupo (sus efectos,
# su caja y la posición de lo que contiene) y, si algo cambia, hace que todo
# su contenido se vuelva a dibujar con la forma nueva. La geometría la
# calcula cada objeto (path_fx.gd · group_chain / apply_chain).
# =============================================================================
extends Node

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const NAME := "GroupShapeFx"

var group: Node2D
var _key := 0

## Pone / quita el vigilante según los efectos de forma del grupo y repinta.
static func sync(g: Node) -> void:
	if not is_instance_valid(g) or not PathFx.is_group(g):
		return
	var node = g.get_node_or_null(NAME)
	if PathFx.group_fx(g).is_empty():
		if node:
			g.remove_child(node)
			node.queue_free()
		redraw_all(g)
		return
	if node == null:
		node = load("res://script_gdscript/shapes/group_shape_fx.gd").new()
		node.name = NAME
		node.set_meta(&"_vectopen_internal", true)
		g.add_child(node)
	node.group = g
	node._key = 0
	redraw_all(g)

## Repinta todo lo que contiene `g` (figuras, trazados, pinceles y textos).
static func redraw_all(g: Node) -> void:
	for c in g.get_children():
		if not (c is Node2D) or c.has_meta(&"_vectopen_internal"):
			continue
		_redraw_one(c)
		if PathFx.is_group(c) or (c.get_child_count() > 0 and not c.has_meta("shape_type") and not c.has_method("get_evaluated_geometry") \
				and not (c is Line2D) and not (c is Sprite2D)):
			redraw_all(c)

static func _redraw_one(c: Node) -> void:
	if c is CanvasItem:
		(c as CanvasItem).queue_redraw()
	if c is Line2D:
		var r := c.get_node_or_null("StrokeRender")
		if r:
			r.queue_redraw()
		if c.has_node("TextFx"):
			load("res://script_gdscript/text/text_fx.gd").sync(c)
	elif c.has_meta("shape_type") and String(c.get_meta("shape_type")).begins_with("text"):
		load("res://script_gdscript/text/text_shape_fx.gd").sync(c)
	elif c is Sprite2D:
		load("res://script_gdscript/shapes/image_shape_fx.gd").sync(c)

func _ready() -> void:
	if group == null:
		group = get_parent() as Node2D

var _xfs: Dictionary = {}   # objeto → su transform la última vez

func _process(_dt: float) -> void:
	if not is_instance_valid(group):
		return
	var k := _signature()
	var moved: Array = []
	_collect_moved(group, moved)
	if k != _key:
		# cambian los efectos o la caja del grupo: todo cambia de forma
		_key = k
		redraw_all(group)
	else:
		# solo se movieron algunos: se repintan esos (antes, mover un objeto
		# repintaba el grupo entero cada fotograma)
		for c in moved:
			_redraw_one(c)
			if PathFx.is_group(c):
				redraw_all(c)

## Efectos + caja del grupo (lo que cambia la forma de TODO el contenido).
func _signature() -> int:
	return hash([PathFx.group_fx(group).hash(), PathFx.group_ref(group)])

func _collect_moved(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal"):
			var xf := (c as Node2D).transform
			if not _xfs.has(c) or not (_xfs[c] as Transform2D).is_equal_approx(xf):
				if _xfs.has(c):
					out.append(c)
				_xfs[c] = xf
			if PathFx.is_group(c):
				_collect_moved(c, out)
