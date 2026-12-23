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
	return n is Line2D and not is_path_text(n)

## Texto en trazado: recorta con sus letras, como un texto.
static func is_path_text(n: Node) -> bool:
	return n is Line2D and n.has_meta("brush_ref")

static func mode_of(n: Node) -> String:
	if not is_instance_valid(n) or not ("clip_children" in n) or int(n.clip_children) == 0:
		return ""
	var m := String(n.get_meta("mask_by", ""))
	if is_brush(n):
		return "stroke"
	if is_path_text(n):
		return m if m in MODES and has_stroke(n) else "fill"
	# TEXTO: sin tipo guardado = «relleno» (el contenido en las letras y el
	# trazo alrededor, detrás, como se ve el texto). «both» se guarda.
	if is_text(n):
		return m if m in MODES else "fill"
	return m if m in ["fill", "stroke"] else "both"

## Texto (sus letras recortan; el trazo lo da su etiqueta).
static func is_text(n: Node) -> bool:
	return n is Node2D and String(n.get_meta("shape_type", "")).begins_with("text") and n.get_node_or_null("DisplayLabel") != null

static func has_stroke(n: Node) -> bool:
	if is_brush(n):
		return (n as Line2D).width > 0.0
	if is_path_text(n):
		return load("res://script_gdscript/shapes/object_brush.gd").has_edge(n)
	if is_text(n):
		var dl = n.get_node("DisplayLabel")
		return dl.has_method("has_stroke") and dl.has_stroke()
	return "stroke_width" in n and float(n.get("stroke_width")) > 0.0

## Modos posibles para `n` (los demás salen desactivados en el selector).
static func allowed(n: Node) -> Array:
	if not is_instance_valid(n) or not ("clip_children" in n):
		return []
	if is_brush(n):
		return ["stroke"]
	if not (n is VectorShape or n is Path2D or is_text(n) or is_path_text(n)):
		return []
	return MODES.duplicate() if has_stroke(n) else ["fill"]

## Tipo al activar con un clic: el último usado en este objeto, o
## «relleno y trazo» (lo de siempre); el pincel, «trazo».
static func default_mode(n: Node) -> String:
	var ok := allowed(n)
	var last := String(n.get_meta("mask_last", "fill" if is_text(n) or is_path_text(n) else "both"))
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
		clip = CanvasItem.CLIP_CHILDREN_ONLY if not is_path_text(n) and (mode == "stroke" or not fill_vis or is_text(n)) else CanvasItem.CLIP_CHILDREN_AND_DRAW
	if (is_text(n) or is_path_text(n)) and mode in MODES:
		n.set_meta("mask_by", mode)
	elif mode in ["fill", "stroke"] and not is_brush(n):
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
	if is_text(n):
		var dl = n.get_node("DisplayLabel")
		if dl.has_method("sync_text_mask"):
			dl.sync_text_mask()
	if n is Line2D:
		var r = load("res://script_gdscript/shapes/brush_stroke_render.gd").of(n)
		if r:
			r._hide_native()
			r.queue_redraw()
	if n.get_parent():
		load("res://script_gdscript/shapes/mask_stroke.gd").refresh_under(n.get_parent())
