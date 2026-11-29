# =============================================================================
# RUTA: res://script_gdscript/shapes/image_shape_fx.gd
# IMAGEN dentro de un GRUPO con efectos de forma: la imagen se dibuja como una
# malla con su textura (24 × 24 celdas) y cada vértice pasa por los efectos
# del grupo (Arco, Onda, Torcer, Aspereza, Transformar, repeticiones,
# Espejo), así se dobla / copia junto con el resto del grupo. La imagen
# original se oculta (self_modulate) mientras dure.
# Los efectos que cambian el contorno (Desplazar, Zigzag…) no tienen sentido
# en una foto: con ellos la imagen se deja como está.
# =============================================================================
extends Node2D

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const NAME := "ImageShapeFx"
const CELLS := 24

var sprite: Sprite2D
var _key := 0
var _copies: Array = []   # [PackedVector2Array] puntos de la malla por copia
var _uvs := PackedVector2Array()
var _idx := PackedInt32Array()
var _bounds := Rect2()

## Pone / quita la malla deformada según los efectos de los grupos.
static func sync(sp: Node) -> void:
	if not (sp is Sprite2D) or (sp as Sprite2D).texture == null:
		return
	var node = sp.get_node_or_null(NAME)
	var active := PathFx.chain_points_only(sp)
	if not active:
		if node:
			node._restore()
			sp.remove_child(node)
			node.queue_free()
		return
	if node == null:
		node = load("res://script_gdscript/shapes/image_shape_fx.gd").new()
		node.name = NAME
		node.set_meta(&"_vectopen_internal", true)
		node.sprite = sp
		sp.add_child(node)
	node.sprite = sp
	node._key = 0
	node.queue_redraw()

## Caja LOCAL de la imagen deformada (Rect2() si no hay malla).
static func local_bounds_of(sp: Node) -> Rect2:
	var node = sp.get_node_or_null(NAME) if is_instance_valid(sp) else null
	if node == null:
		return Rect2()
	node._rebuild_if_needed()
	return node._bounds

func _ready() -> void:
	if sprite == null:
		sprite = get_parent() as Sprite2D
	if sprite:
		if not sprite.has_meta("_isfx_prev_alpha"):
			sprite.set_meta("_isfx_prev_alpha", sprite.self_modulate.a)
		sprite.self_modulate.a = 0.0

func _restore() -> void:
	if is_instance_valid(sprite) and sprite.has_meta("_isfx_prev_alpha"):
		sprite.self_modulate.a = float(sprite.get_meta("_isfx_prev_alpha"))
		sprite.remove_meta("_isfx_prev_alpha")

func _exit_tree() -> void:
	_restore()

func _signature() -> int:
	var chain := PathFx.group_chain(sprite)
	return hash([PathFx.chain_key(sprite, chain), sprite.get_rect(), sprite.texture.get_rid()])

func _rebuild_if_needed() -> void:
	if not is_instance_valid(sprite) or sprite.texture == null:
		return
	var k := _signature()
	if k == _key:
		return
	_key = k
	var r := sprite.get_rect()
	var pts := PackedVector2Array()
	_uvs = PackedVector2Array()
	for j in CELLS + 1:
		for i in CELLS + 1:
			var f := Vector2(float(i) / CELLS, float(j) / CELLS)
			pts.append(r.position + r.size * f)
			_uvs.append(f)
	if _idx.is_empty():
		for j in CELLS:
			for i in CELLS:
				var a := j * (CELLS + 1) + i
				_idx.append_array([a, a + 1, a + CELLS + 2, a, a + CELLS + 2, a + CELLS + 1])
	_copies = PathFx.map_points_chain(sprite, pts)
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for c in _copies:
		for p in c:
			mn = mn.min(p)
			mx = mx.max(p)
	_bounds = Rect2(mn, mx - mn) if mn.x <= mx.x else Rect2()

func _process(_dt: float) -> void:
	if not is_instance_valid(sprite):
		return
	if _signature() != _key:
		queue_redraw()

func _draw() -> void:
	_rebuild_if_needed()
	if _copies.is_empty() or not is_instance_valid(sprite):
		return
	var tex := sprite.texture
	# (la modulación de la imagen ya la heredan sus hijos; su self_modulate
	# está a 0 de alfa: se usa el que tenía)
	var sm := sprite.self_modulate
	var col := Color(sm.r, sm.g, sm.b, float(sprite.get_meta("_isfx_prev_alpha", 1.0)))
	var cols := PackedColorArray([col])
	for c in _copies:
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _idx, c, cols, _uvs, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
