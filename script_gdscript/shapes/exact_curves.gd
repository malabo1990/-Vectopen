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
	if shape is VectorPolygon:
		return _polygon(shape)
	if shape is VectorStar:
		return _star(shape)
	return {}

static func _circle(s: VectorCircle) -> Dictionary:
	var h: Vector2 = s.size / 2.0
	if h.x <= 0.0 or h.y <= 0.0:
		return {}
	if s.has_parametric_deform() or s.corner_round > 0.1:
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

## Polígono (regular o libre, con o sin esquinas redondeadas):
## · esquina viva = 1 nodo exacto;
## · esquina redondeada = 2 nodos exactos (arco circular cúbico sin deformar).
static func _polygon(s: VectorPolygon) -> Dictionary:
	var raw := PackedVector2Array()
	if s.is_regular:
		var total := maxi(3, s.sides)
		var off := deg_to_rad(s.poly_angle) - PI / 2.0
		for i in total:
			var a := i * (TAU / float(total)) + off
			raw.append(Vector2(cos(a) * s.radius * s.poly_aspect, sin(a) * s.radius))
	else:
		raw = s.base_vertices if not s.base_vertices.is_empty() else s.vertices
	if raw.size() < 3:
		return {}
	var radii := PackedFloat32Array()
	radii.resize(raw.size())
	radii.fill(maxf(0.0, s.corner_radius))
	return {"curve": _rounded_poly_curve(raw, radii), "closed": s.closed}

## Estrella (puntas, valles, bulge, torsión y alternancia con mínimo de nodos exactos).
static func _star(s: VectorStar) -> Dictionary:
	var half: Vector2 = s.size / 2.0
	if half.x <= 0.0 or half.y <= 0.0:
		return {}
	var cv: Curve2D = s.build_exact_curve()
	if cv.point_count < 3:
		return {}
	return {"curve": cv, "closed": true}

## Convierte un polígono cerrado con radios por vértice en una Curve2D exacta
## (1 nodo por esquina viva, 2 nodos con tiradores exactos por esquina redonda).
static func _rounded_poly_curve(raw: PackedVector2Array, radii: PackedFloat32Array) -> Curve2D:
	var n := raw.size()
	var nodes: Array = []
	for i in n:
		var prev := raw[(i - 1 + n) % n]
		var curr := raw[i]
		var next := raw[(i + 1) % n]
		var r := radii[i] if i < radii.size() else 0.0
		var e1 := prev - curr
		var e2 := next - curr
		var l1 := e1.length()
		var l2 := e2.length()
		if r <= 0.05 or l1 < 0.001 or l2 < 0.001:
			nodes.append([curr, Vector2.ZERO, Vector2.ZERO])
			continue
		var u1 := e1 / l1
		var u2 := e2 / l2
		var dot_v := clampf(u1.dot(u2), -0.9999, 0.9999)
		var angle := acos(dot_v)
		if angle < 0.05 or angle > PI - 0.05:
			nodes.append([curr, Vector2.ZERO, Vector2.ZERO])
			continue
		var half_a := angle * 0.5
		var tan_half := tan(half_a)
		var max_d := minf(l1, l2) * 0.45
		var d := minf(r / tan_half, max_d)
		var eff_r := d * tan_half
		var p_in := curr + u1 * d
		var p_out := curr + u2 * d
		var sweep := PI - angle
		var k := (4.0 / 3.0) * tan(sweep * 0.25) * eff_r
		nodes.append([p_in, Vector2.ZERO, -u1 * k])
		nodes.append([p_out, -u2 * k, Vector2.ZERO])
	# Fusionar nodos coincidentes si dos arcos adyacentes se tocan
	var clean: Array = []
	for nd in nodes:
		if not clean.is_empty() and (clean[-1][0] as Vector2).distance_to(nd[0]) < 0.05:
			clean[-1][2] = nd[2]
			continue
		clean.append(nd)
	if clean.size() > 1 and (clean[0][0] as Vector2).distance_to(clean[-1][0]) < 0.05:
		clean[0][1] = clean[-1][1]
		clean.pop_back()
	return _curve(clean)
