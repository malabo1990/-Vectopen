# =============================================================================
# RUTA: res://script_gdscript/shapes/mask_mode.gd
# MODO DE LA MÁSCARA DE RECORTE (0.2.6). Un objeto con hijos los recorta con:
#   · "fill"   → su RELLENO (el área; el trazo no recorta, se ve encima)
#   · "stroke" → su TRAZO (la línea con su grosor; la máscara no se ve)
#   · "both"   → relleno Y trazo (lo de siempre)
#   · ""       → no es máscara
# La meta "mask_by" guarda "fill" o "stroke"; sin meta = "both" (archivos
# antiguos). Un trazo de PINCEL solo admite "stroke".
# =============================================================================
extends RefCounted

const MODES := ["fill", "stroke", "both"]

static func is_brush(n: Node) -> bool:
	return n is Line2D

static func mode_of(n: Node) -> String:
	if not is_instance_valid(n) or not ("clip_children" in n) or int(n.clip_children) == 0:
		return ""
	var m := String(n.get_meta("mask_by", ""))
	if is_brush(n):
		return "stroke"
	return m if m in ["fill", "stroke"] else "both"

static func has_stroke(n: Node) -> bool:
	if is_brush(n):
		return (n as Line2D).width > 0.0
	return "stroke_width" in n and float(n.get("stroke_width")) > 0.0

## Modos posibles para `n` (los demás salen desactivados en el selector).
static func allowed(n: Node) -> Array:
	if not is_instance_valid(n) or not ("clip_children" in n):
		return []
	if is_brush(n):
		return ["stroke"]
	if not (n is VectorShape or n is Path2D):
		return []
	return MODES.duplicate() if has_stroke(n) else ["fill"]

## Tipo al activar con un clic: el último usado en este objeto, o
## «relleno y trazo» (lo de siempre); el pincel, «trazo».
static func default_mode(n: Node) -> String:
	var ok := allowed(n)
	var last := String(n.get_meta("mask_last", "both"))
	if last in ok:
		return last
	return "both" if "both" in ok else (ok[0] if not ok.is_empty() else "")

## Pone el modo (sin deshacer: quien llama lo registra).
static func apply(n: Node, mode: String) -> void:
	if not is_instance_valid(n) or not ("clip_children" in n):
		return
	if mode != "":
		n.set_meta("mask_last", mode)
	var clip := CanvasItem.CLIP_CHILDREN_DISABLED
	if mode != "":
		var fill_vis: bool = "fill_color" in n and (n.get("fill_color") as Color).a > 0.0
		clip = CanvasItem.CLIP_CHILDREN_ONLY if (mode == "stroke" or is_brush(n) or not fill_vis) else CanvasItem.CLIP_CHILDREN_AND_DRAW
	if mode in ["fill", "stroke"] and not is_brush(n):
		n.set_meta("mask_by", mode)
	elif n.has_meta("mask_by"):
		n.remove_meta("mask_by")
	if is_brush(n) and mode != "":
		n.set_meta("mask_by", "stroke")
	n.clip_children = clip
	if mode != "":
		n.set_meta("clip_mask", true)
	elif n.has_meta("clip_mask"):
		n.remove_meta("clip_mask")
	if n is CanvasItem:
		(n as CanvasItem).queue_redraw()
	if is_brush(n):
		var r = load("res://script_gdscript/shapes/brush_stroke_render.gd").of(n)
		if r:
			r._hide_native()
			r.queue_redraw()
	if n.get_parent():
		load("res://script_gdscript/shapes/mask_stroke.gd").refresh_under(n.get_parent())
