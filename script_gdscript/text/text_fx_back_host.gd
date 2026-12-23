# =============================================================================
# RUTA: res://script_gdscript/text/text_fx_back_host.gd
# SOMBRA / 3D / CONTORNO DE UN TEXTO QUE ES MÁSCARA.
# Un texto máscara recorta a TODOS sus hijos a sus letras: la capa trasera de
# efectos (TextFxBack: sombra paralela, extrusión, contorno) quedaba recortada
# y no se veía (2026-12-22). Mientras el texto sea máscara, esa capa vive en
# este nodo interno hermano, justo ANTES del texto (y de su trazo), con la
# misma transformación: se dibuja detrás, como siempre, pero sin recortar.
#   · No se guarda, no sale en Capas ni en la exportación (_vectopen_internal).
#   · Si el texto deja de ser máscara, se borra o cambia de padre, devuelve la
#     capa al texto y se quita.
# =============================================================================
extends Node2D

const PREFIX := "_TextFxBackHost_"

var text: Node2D = null

static func host_name(t: Node) -> String:
	return PREFIX + str(t.get_instance_id())

## Sitio: justo antes del texto y de su trazo de máscara (_MaskStroke_).
func _slot() -> int:
	var i := text.get_index()
	var st := text.get_parent().get_node_or_null("_MaskStroke_" + str(text.get_instance_id()))
	if st and st.get_index() < i:
		i = st.get_index()
	return i - 1 if get_index() < i else i

func alive() -> bool:
	return is_instance_valid(text) and text.is_inside_tree() and text.get_parent() == get_parent() \
		and int(text.clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED

func _process(_d: float) -> void:
	if not alive():
		release()
		return
	sync()

func sync() -> void:
	if not transform.is_equal_approx(text.transform):
		transform = text.transform
	visible = text.visible
	z_index = text.z_index
	z_as_relative = text.z_as_relative
	visibility_layer = text.visibility_layer
	light_mask = text.light_mask
	modulate = text.modulate
	var want := _slot()
	if get_index() != want:
		get_parent().move_child(self, want)

## Devuelve la capa trasera al texto (si sigue existiendo) y se quita.
func release() -> void:
	var back := get_node_or_null("TextFxBack")
	if back:
		remove_child(back)
		if is_instance_valid(text) and not text.is_queued_for_deletion():
			text.add_child(back)
			text.move_child(back, 0)
		else:
			back.free()
	if get_parent():
		get_parent().remove_child(self)
	queue_free()
