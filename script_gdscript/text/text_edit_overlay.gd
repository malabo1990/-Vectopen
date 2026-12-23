## Marca de selección y cursor de escritura ENCIMA de todo.
## El editor nativo los pinta debajo de las letras: con un borde grueso, un
## degradado u otro efecto quedaban tapados u ocultos y parecía que no se
## podían seleccionar letras (2026-12-22). Vive en el lienzo,
## fuera del documento: no se guarda, no se exporta ni se copia en la Fusión.
extends Node2D

const NODE_NAME := "TextEditOverlay"
const BLINK := 0.5

var _shape: Node2D = null
var _wait := 0
var _vrt: Control = null
var _state: Array = []
var _t := 0.0
var _rects: Array = []
var _caret := Rect2()

static func begin(shape: Node2D) -> void:
	if not is_instance_valid(shape) or not shape.is_inside_tree():
		return
	var host: Node = shape.get_parent()
	while host != null and not host.is_in_group(&"_vectopen_canvas"):
		host = host.get_parent()
	if host == null:
		return
	var o := host.get_node_or_null(NODE_NAME)
	if o == null:
		o = new()
		o.name = NODE_NAME
		host.add_child(o)
	o._start(shape)

func _init() -> void:
	z_index = 100
	light_mask = 0
	visibility_layer = 2   # solo editor: la vista previa no lo dibuja
	set_process(false)

func _start(shape: Node2D) -> void:
	_shape = shape
	_state = []
	_wait = 10
	set_process(true)

func _stop() -> void:
	_shape = null
	_vrt = null
	_rects = []
	_caret = Rect2()
	set_process(false)
	queue_redraw()

func _process(delta: float) -> void:
	if not is_instance_valid(_shape) or not _shape.is_inside_tree():
		_stop()
		return
	_vrt = _shape.get_node_or_null("VectorRichText") as Control
	if _vrt == null or not _vrt.has_method("get_range_rects") or not _vrt.is_editing():
		# el editor nativo arranca justo después del aviso
		_wait -= 1
		if _wait <= 0:
			_stop()
		return
	_wait = 0
	var tf: Transform2D = _vrt.get_global_transform()
	var r: Vector2i = _vrt.get_selection_range()
	var c: int = _vrt.get_caret_index()
	var was_on := _t < BLINK
	_t = fmod(_t + delta, BLINK * 2.0)
	# tamaño y contenido del texto: cambian los rectángulos sin mover el cursor
	var st := [tf, r, c, _vrt.get_content_size(), _vrt.get_char_count(), get_viewport_transform().get_scale().x]
	if st != _state:
		_state = st
		_t = 0.0
		global_transform = tf
		_rects = _vrt.get_range_rects(mini(r.x, r.y), maxi(r.x, r.y)) if r.x != r.y else []
		_caret = _caret_rect(c)
		queue_redraw()
	elif was_on != (_t < BLINK):
		queue_redraw()

## Sin tamaño (texto vacío o línea en blanco) no se dibuja: ahí no hay letras
## que tapen el cursor del editor.
func _caret_rect(i: int) -> Rect2:
	var txt: String = _vrt.get_text()
	if _vrt.is_vertical() or _vrt.get_text_direction() == 2:
		return Rect2()
	if i > 0 and i <= txt.length() and txt[i - 1] != "\n":
		var a: Array = _vrt.get_range_rects(i - 1, i)
		if not a.is_empty():
			var q: Rect2 = a[-1]
			return Rect2(q.end.x, q.position.y, 0.0, q.size.y)
	if i < txt.length() and txt[i] != "\n":
		var b: Array = _vrt.get_range_rects(i, i + 1)
		if not b.is_empty():
			return Rect2(b[0].position, Vector2(0.0, b[0].size.y))
	return Rect2()

func _draw() -> void:
	if not is_instance_valid(_vrt):
		return
	var px := 1.0 / maxf(0.001, (get_viewport_transform() * global_transform).get_scale().x)
	# Filo claro + filo oscuro: se distingue sobre cualquier color.
	for r in _rects:
		draw_rect(r, Color(0.0, 0.478, 1.0, 0.5))
		draw_rect((r as Rect2).grow(px), Color(1, 1, 1, 0.95), false, 2.0 * px)
		draw_rect((r as Rect2).grow(2.5 * px), Color(0, 0.2, 0.5, 0.95), false, px)
	if _caret.size.y > 0.0 and _t < BLINK:
		var y := _caret.position.y
		draw_rect(Rect2(_caret.position.x - 2.5 * px, y - px, 5.0 * px, _caret.size.y + 2.0 * px), Color.WHITE)
		draw_rect(Rect2(_caret.position.x - 1.25 * px, y, 2.5 * px, _caret.size.y), Color(0.0, 0.35, 0.9))
