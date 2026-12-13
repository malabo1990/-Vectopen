# =============================================================================
# RUTA: res://script_gdscript/text/text_box.gd
# LA caja de un texto (título o párrafo) en sus coordenadas locales. Una sola
# definición para el cuadro de selección, el clic y el arrastre: antes cada uno
# medía distinto (el clic solo con width/height del meta) y había zonas del
# cuadro que se veían pero no se podían pinchar ni arrastrar.
# =============================================================================
extends RefCounted

static func is_text(n: Node) -> bool:
	return n is Node2D and String(n.get_meta("shape_type", "")) in ["text_paragraph", "text_title"]

## Caja de selección: en un TÍTULO, justa a las letras (ancho de la línea y
## alto de la línea, según la alineación), sin el margen interno del marco.
## En un párrafo, su marco (el ancho lo decide el usuario).
static func local_rect(node: Node2D) -> Rect2:
	var fr := frame_rect(node)
	if String(node.get_meta("shape_type", "")) != "text_title":
		return fr
	# Líneas REALES del texto nativo (su posición ya incluye la alineación)
	var vrt = node.get_node_or_null("VectorRichText")
	if vrt and vrt.has_method("get_line_rect") and vrt.has_method("get_line_count"):
		var lr := Rect2()
		for i in int(vrt.get_line_count()):
			var r: Rect2 = vrt.get_line_rect(i)
			if r.size.x <= 0.0 and r.size.y <= 0.0:
				continue
			lr = r if not lr.has_area() else lr.merge(r)
		if lr.has_area():
			var LF = load("res://script_gdscript/text/letter_fx.gd")
			lr.size.y += LF.wave_extent(node, String(node.get_meta("text", "")).length())
			return Rect2(lr.position + (vrt as Control).position, lr.size)
	var cs := content_size(node)
	if cs.x <= 0.0 or cs.y <= 0.0:
		return fr
	return Rect2(Vector2.ZERO, cs)

## Tamaño de lo escrito (sin margen). Vector2.ZERO si no se puede medir.
static func content_size(node: Node2D) -> Vector2:
	var cs := Vector2.ZERO
	var vrt = node.get_node_or_null("VectorRichText")
	if vrt and vrt.has_method("get_content_size"):
		cs = vrt.get_content_size()
	else:
		var dl = node.get_node_or_null("DisplayLabel")
		if dl and dl.has_method("get_world_minimum_size"):
			cs = dl.get_world_minimum_size(String(node.get_meta("text", "")))
	if cs.y > 0.0:
		var LF = load("res://script_gdscript/text/letter_fx.gd")
		cs.y += LF.wave_extent(node, String(node.get_meta("text", "")).length())
	return cs

## Marco interno del texto (meta width/height, con su margen).
static func frame_rect(node: Node2D) -> Rect2:
	var w: float = float(node.get_meta("width", 350.0))
	var h: float = float(node.get_meta("height", 65.0))
	var vrt = node.get_node_or_null("VectorRichText")
	if vrt and vrt.has_method("get_size"):
		var vs: Vector2 = vrt.get_size()
		if vs.x > 0.0 and vs.y > 0.0:
			w = maxf(w, vs.x)
			h = maxf(h, vs.y)
	var dl: Control = node.get_node_or_null("DisplayLabel")
	if dl and String(node.get_meta("shape_type", "")) == "text_title":
		var ms: Vector2 = dl.get_world_minimum_size() if dl.has_method("get_world_minimum_size") else dl.get_combined_minimum_size()
		w = maxf(w, ms.x)
		h = maxf(h, ms.y)
	return Rect2(Vector2.ZERO, Vector2(w, h))

## Caja en el mundo (envolvente alineada a ejes, con giro y escala).
static func global_rect(node: Node2D) -> Rect2:
	var r := local_rect(node)
	var xf := node.get_global_transform()
	var out := Rect2(xf * r.position, Vector2.ZERO)
	for q in [Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		out = out.expand(xf * q)
	return out

## ¿El punto global cae en la caja (girada) con `tol` de margen en el mundo?
static func has_point(node: Node2D, gpos: Vector2, tol: float) -> bool:
	var sc := maxf(absf(node.get_global_transform().get_scale().x), 0.0001)
	return local_rect(node).grow(tol / sc).has_point(node.to_local(gpos))
