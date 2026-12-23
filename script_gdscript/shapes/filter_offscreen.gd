# =============================================================================
# RUTA: res://script_gdscript/shapes/filter_offscreen.gd
# IMAGEN APARTE para los filtros. Godot no pinta un grupo de render dentro de
# otro: una MÁSCARA con filtro no recortaba su contenido, y un objeto con filtro
# dentro de una máscara perdía el filtro o salía como un rectángulo.
#   · Los MISMOS elementos de dibujo (sin copias) pasan al lienzo de un
#     SubViewport del tamaño de lo que se ve, píxel a píxel como la pantalla.
#   · `pic` enseña esa imagen en su sitio y es lo que lee el filtro.
# Lo usa filter_fx.gd, una vez para la máscara y otra para el propio filtro.
# =============================================================================
extends RefCounted

const STEP := 64.0   # el tamaño crece a saltos: moverse o ampliar no lo rehace

var vp: SubViewport = null
var pic := RID()
var pos := Vector2.ZERO        # esquina de la imagen en la pantalla (px enteros)
var _mat: CanvasItemMaterial = null
var _p := Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
var _size := Vector2.ZERO

func _init(owner: Node, main: Viewport) -> void:
	vp = SubViewport.new()
	vp.name = "FilterOffscreen"
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.handle_input_locally = false
	vp.size = Vector2i(2, 2)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if main:
		vp.canvas_cull_mask = main.canvas_cull_mask
		vp.msaa_2d = main.msaa_2d
	# interno: al clonar el objeto no se clona (quedaba dibujándose sin dueño)
	owner.add_child(vp, false, Node.INTERNAL_MODE_BACK)
	pic = RenderingServer.canvas_item_create()
	_mat = CanvasItemMaterial.new()
	_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	RenderingServer.canvas_item_set_material(pic, _mat.get_rid())

func canvas() -> RID:
	return vp.world_2d.canvas

## `p`: del espacio del padre del objeto a la pantalla. `box`: caja en pantalla.
## true si cambió algo.
func place(p: Transform2D, box: Rect2, screen: Rect2) -> bool:
	var r := box.intersection(screen)
	# fuera de la pantalla no se dibuja nada
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if r.has_area() else SubViewport.UPDATE_DISABLED
	if not r.has_area():
		r = Rect2(box.position, Vector2(2, 2))
	var at := r.position.floor()
	var sz := ((r.end - at) / STEP).ceil() * STEP
	if p.is_equal_approx(_p) and at == pos and sz == _size:
		return false
	_p = p
	pos = at
	if sz != _size:
		_size = sz
		vp.size = Vector2i(sz)
	vp.canvas_transform = Transform2D(0.0, -at) * p
	RenderingServer.canvas_item_clear(pic)
	RenderingServer.canvas_item_set_transform(pic, p.affine_inverse() * Transform2D(0.0, at))
	RenderingServer.canvas_item_add_texture_rect(pic, Rect2(Vector2.ZERO, sz), vp.get_texture().get_rid())
	return true

## Antes hay que devolver a su sitio lo que se dibujaba en `canvas()`.
func free_all() -> void:
	if pic.is_valid():
		RenderingServer.free_rid(pic)
		pic = RID()
	if is_instance_valid(vp):
		vp.queue_free()
	vp = null
