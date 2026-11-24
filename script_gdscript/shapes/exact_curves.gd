# =============================================================================
# RUTA: res://script_gdscript/shapes/exact_curves.gd
# CURVAS EXACTAS al convertir figuras a Bézier (el mínimo de nodos, sin
# deformar): elipse = 4 nodos · arco de N° = 1 nodo por cada 90° (+1) ·
# sector / cuerda = arco + centro / cierre recto · rectángulo redondeado =
# 2 nodos por esquina redonda (1 si es viva). Antes se ajustaba el polígono
# de 128 vértices y salían 9–12 nodos.
# Arco de Δ ≤ 90°: tiradores de longitud 4/3·tan(Δ/4)·r (error < 0,03 %).
# =============================================================================
extends RefCounted

## Puntos y tiradores de un arco elíptico (centro c, semiejes h) de a0 a a0+span.
## Devuelve [[pos, in, out], ...] (in/out relativos).
static func arc_nodes(c: Vector2, h: Vector2, a0: float, span: float) -> Array:
	var n := maxi(1, int(ceil(absf(span) / (PI * 0.5) - 0.0001)))
	var d := span / n
	var k := 4.0 / 3.0 * tan(d / 4.0)
	var out: Array = []
	for i in n + 1:
		var a := a0 + d * i
		var pos := c + Vector2(cos(a) * h.x, sin(a) * h.y)
		var tan_v := Vector2(-sin(a) * h.x, cos(a) * h.y) * k
		out.append([pos, -tan_v if i > 0 else Vector2.ZERO, tan_v if i < n else Vector2.ZERO])
	return out

static func _curve(nodes: Array) -> Curve2D:
	var cv := Curve2D.new()
	for nd in nodes:
		cv.add_point(nd[0], nd[1], nd[2])
	return cv

## Curva exacta de la figura, o null si no se sabe hacer exacta.
## Devuelve {"curve": Curve2D, "closed": bool}.
static func for_shape(shape: Node) -> Dictionary:
	if shape is VectorCircle:
		return _circle(shape)
	if shape is VectorRectangle:
		return _rect(shape)
	return {}

static func _circle(s: VectorCircle) -> Dictionary:
	var h: Vector2 = s.size / 2.0
	if h.x <= 0.0 or h.y <= 0.0:
		return {}
	match s.shape_mode:
		"whole":
			var nodes := arc_nodes(Vector2.ZERO, h, 0.0, TAU)
			# cerrado: el último coincide con el primero → su tirador de
			# entrada pasa al primero
			var last: Array = nodes.pop_back()
			nodes[0][1] = last[1]
			return {"curve": _curve(nodes), "closed": true}
		"arc", "pie", "chord":
			var span: float = VectorCircle.arc_span(s.start_angle_deg, s.end_angle_deg)
			if span <= 0.0001:
				return {}
			var nodes := arc_nodes(Vector2.ZERO, h, deg_to_rad(s.start_angle_deg), span)
			if s.shape_mode == "arc":
				return {"curve": _curve(nodes), "closed": false}
			if s.shape_mode == "pie":
				nodes.insert(0, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
			return {"curve": _curve(nodes), "closed": true}
	return {}

static func _rect(s: VectorRectangle) -> Dictionary:
	var rect := Rect2(-s.size / 2.0, s.size)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return {}
	var max_r: float = minf(rect.size.x, rect.size.y) / 2.0
	var radii := [s._r_tl, s._r_tr, s._r_br, s._r_bl]
	var styles: PackedInt32Array = s.corner_styles if s.corner_styles.size() == 4 else PackedInt32Array([0, 0, 0, 0])
	var tips := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var starts := [PI, -PI / 2.0, 0.0, PI / 2.0]
	var dirs := [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	var nodes: Array = []
	for k in 4:
		var r: float = clampf(radii[k], 0.0, max_r)
		if r <= 0.0:
			nodes.append([tips[k], Vector2.ZERO, Vector2.ZERO])
			continue
		if styles[k] != 0:
			return {}     # esquinas especiales (inversa, chaflán…): ajuste genérico
		var center: Vector2 = tips[k] + dirs[k] * r
		nodes.append_array(arc_nodes(center, Vector2(r, r), starts[k], PI * 0.5))
	# quitar nodos repetidos (radio = mitad del lado: los arcos se tocan)
	var clean: Array = []
	for nd in nodes:
		if not clean.is_empty() and (clean[-1][0] as Vector2).distance_to(nd[0]) < 0.001:
			clean[-1][2] = nd[2]
			continue
		clean.append(nd)
	if clean.size() > 1 and (clean[0][0] as Vector2).distance_to(clean[-1][0]) < 0.001:
		clean[0][1] = clean[-1][1]
		clean.pop_back()
	return {"curve": _curve(clean), "closed": true}
