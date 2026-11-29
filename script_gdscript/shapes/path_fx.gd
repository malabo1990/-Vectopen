# =============================================================================
# RUTA: res://script_gdscript/shapes/path_fx.gd
# EFECTOS DE FORMA (efectos de trazado en vivo, como los LPE de Inkscape, los
# «Efectos» del panel Apariencia de Illustrator o los efectos interactivos de
# CorelDRAW). Viven en la MISMA lista `effects` que los de apariencia, en el
# panel Efectos, pero cambian la FORMA, no cómo se pinta:
#
#   contorno base  →  efectos de forma (en orden)  →  relleno / borde / sombra…
#
# No destructivos: el contorno original no cambia; se guardan en el documento,
# se reordenan y se apagan, y «Expandir» los convierte en trazado normal.
# El resultado vale para dibujar, la caja de selección, el clic y exportar.
# Cada efecto: anillos (PackedVector2Array) → anillos, en coordenadas locales.
# =============================================================================
extends RefCounted

const _CornerRound = preload("res://script_gdscript/shapes/corner_round.gd")
const _StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const _FlatFill = preload("res://script_gdscript/shapes/flat_fill.gd")

## tipo (nombre guardado) → valores por defecto
const KINDS := {
	"Offset Path": {"distance": 10.0, "join": 1, "miter": 4.0},
	"Round Corners": {"radius": 12.0},
	"Mirror": {"axis": 0, "gap": 10.0, "keep": true},
	"Radial Repeat": {"copies": 6, "radius": 60.0, "angle": 0.0, "rotate": true},
	"Grid Repeat": {"cols": 3, "rows": 2, "gap_x": 10.0, "gap_y": 10.0},
	"Transform": {"copies": 3, "move_x": 30.0, "move_y": 0.0, "rotate": 0.0, "scale": 100.0},
	"Roughen": {"size": 6.0, "detail": 10.0, "seed": 1, "smooth": false},
	"Zig Zag": {"size": 8.0, "ridges": 4, "smooth": false},
	"Pucker Bloat": {"amount": 40.0},
	"Twist": {"angle": 45.0},
	"Arc": {"bend": 40.0, "vertical": false},
	"Wave": {"amplitude": 10.0, "length": 60.0, "vertical": false},
}

## Orden en el menú «+ Añadir efecto» (grupo «Forma»)
const ORDER := ["Offset Path", "Round Corners", "Mirror", "Radial Repeat", "Grid Repeat",
	"Transform", "Roughen", "Zig Zag", "Pucker Bloat", "Twist", "Arc", "Wave"]

## Filas de la tarjeta (mismo formato que fx_code_card.SPECS)
const SPECS := {
	"Offset Path": [["distance", "Distance", -500, 500, 0.5, "px"],
		["join", "Join", "option", ["Miter", "Round", "Bevel"]], ["miter", "Miter limit", 1, 20, 0.5, ""]],
	"Round Corners": [["radius", "Radius", 0, 1000, 0.5, "px"]],
	"Mirror": [["axis", "Axis", "option", ["Vertical", "Horizontal", "Both"]],
		["gap", "Gap", -1000, 1000, 1, "px"], ["keep", "Keep original", "bool"]],
	"Radial Repeat": [["copies", "Copies", 2, 72, 1, ""], ["radius", "Radius", 0, 5000, 1, "px"],
		["angle", "Start angle", -360, 360, 1, "°"], ["rotate", "Rotate copies", "bool"]],
	"Grid Repeat": [["cols", "Columns", 1, 50, 1, ""], ["rows", "Rows", 1, 50, 1, ""],
		["gap_x", "Horizontal gap", -1000, 5000, 1, "px"], ["gap_y", "Vertical gap", -1000, 5000, 1, "px"]],
	"Transform": [["copies", "Copies", 0, 100, 1, ""], ["move_x", "Move X", -5000, 5000, 1, "px"],
		["move_y", "Move Y", -5000, 5000, 1, "px"], ["rotate", "Rotate", -360, 360, 1, "°"],
		["scale", "Scale", 1, 400, 1, "%"]],
	"Roughen": [["size", "Size", 0, 200, 0.5, "px"], ["detail", "Detail", 0, 100, 1, "/100 px"],
		["seed", "Seed", 0, 9999, 1, ""], ["smooth", "Smooth", "bool"]],
	"Zig Zag": [["size", "Size", 0, 200, 0.5, "px"], ["ridges", "Ridges per segment", 0, 100, 1, ""],
		["smooth", "Smooth", "bool"]],
	"Pucker Bloat": [["amount", "Amount", -200, 200, 1, "%"]],
	"Twist": [["angle", "Angle", -3600, 3600, 1, "°"]],
	"Arc": [["bend", "Bend", -100, 100, 1, "%"], ["vertical", "Vertical", "bool"]],
	"Wave": [["amplitude", "Amplitude", -500, 500, 0.5, "px"], ["length", "Wavelength", 2, 5000, 1, "px"],
		["vertical", "Vertical", "bool"]],
}

static func is_shape_fx(t: String) -> bool:
	return KINDS.has(t)

static func defaults(t: String) -> Dictionary:
	return (KINDS.get(t, {}) as Dictionary).duplicate(true)

## Los efectos de forma ACTIVOS de una lista `effects`, en orden.
static func active(list: Array) -> Array:
	var out: Array = []
	for fx in list:
		if fx is Dictionary and bool(fx.get("enabled", true)) and KINDS.has(String(fx.get("type", ""))):
			out.append(fx)
	return out

static func has_any(list) -> bool:
	if not (list is Array):
		return false
	for fx in list:
		if fx is Dictionary and bool(fx.get("enabled", true)) and KINDS.has(String(fx.get("type", ""))):
			return true
	return false

## Aplica `fx_list` (efectos de forma activos) a los anillos.
static func apply(rings: Array, closed: bool, fx_list: Array) -> Array:
	var cur: Array = []
	for r in rings:
		if r is PackedVector2Array and r.size() >= 2:
			cur.append(r)
	for fx in fx_list:
		if cur.is_empty():
			break
		cur = _apply_one(cur, closed, fx)
	return cur

static func _num(fx: Dictionary, k: String, t: String) -> float:
	return float(fx.get(k, (KINDS.get(t, {}) as Dictionary).get(k, 0.0)))

static func _apply_one(rings: Array, closed: bool, fx: Dictionary) -> Array:
	var t := String(fx.get("type", ""))
	var c := _center(rings)
	match t:
		"Offset Path":
			return _offset(rings, closed, _num(fx, "distance", t), int(_num(fx, "join", t)), _num(fx, "miter", t))
		"Round Corners":
			var r := _num(fx, "radius", t)
			if r <= 0.0:
				return rings
			var out: Array = []
			for ring in rings:
				out.append(_CornerRound.round(ring, PackedFloat32Array([r]), 0.5) if closed and ring.size() >= 3 else _round_open(ring, r))
			return out
		"Mirror":
			return _mirror(rings, int(_num(fx, "axis", t)), _num(fx, "gap", t), bool(fx.get("keep", true)))
		"Radial Repeat":
			var n := maxi(2, int(_num(fx, "copies", t)))
			var rad := _num(fx, "radius", t)
			var a0 := deg_to_rad(_num(fx, "angle", t))
			var rot := bool(fx.get("rotate", true))
			var out2: Array = []
			# las copias giran alrededor de un centro a `radius` a la izquierda
			var pivot := c - Vector2(rad, 0)
			for i in n:
				var ang := a0 + TAU * float(i) / float(n)
				var xf: Transform2D
				if rot:
					xf = Transform2D(ang, pivot) * Transform2D(0.0, -pivot)
				else:
					var p := pivot + (c - pivot).rotated(ang)
					xf = Transform2D(0.0, p - c)
				for ring in rings:
					out2.append(xf * (ring as PackedVector2Array))
			return out2
		"Grid Repeat":
			var b := _bounds(rings)
			var cols := maxi(1, int(_num(fx, "cols", t)))
			var rows := maxi(1, int(_num(fx, "rows", t)))
			var sx := b.size.x + _num(fx, "gap_x", t)
			var sy := b.size.y + _num(fx, "gap_y", t)
			var out3: Array = []
			for j in rows:
				for i in cols:
					var off := Vector2(i * sx, j * sy)
					for ring in rings:
						out3.append(Transform2D(0.0, off) * (ring as PackedVector2Array))
			return out3
		"Transform":
			var copies := clampi(int(_num(fx, "copies", t)), 0, 500)
			var mv := Vector2(_num(fx, "move_x", t), _num(fx, "move_y", t))
			var rot2 := deg_to_rad(_num(fx, "rotate", t))
			var sc := maxf(_num(fx, "scale", t), 1.0) / 100.0
			var out4: Array = rings.duplicate()
			var step := Transform2D(0.0, c + mv) * Transform2D(rot2, Vector2(sc, sc), 0.0, Vector2.ZERO) * Transform2D(0.0, -c)
			var acc := Transform2D.IDENTITY
			for i in copies:
				acc = step * acc
				for ring in rings:
					out4.append(acc * (ring as PackedVector2Array))
			return out4
		"Roughen":
			return _roughen(rings, closed, _num(fx, "size", t), _num(fx, "detail", t), int(_num(fx, "seed", t)), bool(fx.get("smooth", false)))
		"Zig Zag":
			return _zigzag(rings, closed, _num(fx, "size", t), int(_num(fx, "ridges", t)), bool(fx.get("smooth", false)))
		"Pucker Bloat":
			return _pucker(rings, closed, _num(fx, "amount", t) / 100.0, c)
		"Twist":
			return _twist(rings, closed, deg_to_rad(_num(fx, "angle", t)), c)
		"Arc":
			return _arc(rings, closed, _num(fx, "bend", t) / 100.0, bool(fx.get("vertical", false)))
		"Wave":
			return _wave(rings, closed, _num(fx, "amplitude", t), maxf(_num(fx, "length", t), 2.0), bool(fx.get("vertical", false)))
	return rings

# ── ayudas ───────────────────────────────────────────────────────────────────
static func _bounds(rings: Array) -> Rect2:
	var r := Rect2()
	var first := true
	for ring in rings:
		for p in ring:
			if first:
				r = Rect2(p, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p)
	return r

static func _center(rings: Array) -> Vector2:
	return _bounds(rings).get_center()

## Subdivide para que ningún tramo pase de `max_len` (las deformaciones
## curvan los lados rectos).
static func _densify(ring: PackedVector2Array, closed: bool, max_len: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := ring.size()
	if n < 2:
		return ring
	var segs := n if closed else n - 1
	for i in segs:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		out.append(a)
		var steps := int(ceil(a.distance_to(b) / maxf(max_len, 0.5)))
		for k in range(1, steps):
			out.append(a.lerp(b, float(k) / float(steps)))
	if not closed:
		out.append(ring[n - 1])
	return out

static func _offset(rings: Array, closed: bool, d: float, join: int, _miter: float) -> Array:
	if is_zero_approx(d):
		return rings
	var jt: int = [Geometry2D.JOIN_MITER, Geometry2D.JOIN_ROUND, Geometry2D.JOIN_SQUARE][clampi(join, 0, 2)]
	var out: Array = []
	for ring in rings:
		if closed and ring.size() >= 3:
			# Godot: polígonos en sentido horario se tratan como huecos → normalizar
			var src: PackedVector2Array = ring
			if Geometry2D.is_polygon_clockwise(src):
				src = src.duplicate()
				src.reverse()
			for p in Geometry2D.offset_polygon(src, d, jt):
				if not Geometry2D.is_polygon_clockwise(p):
					out.append(p)
		else:
			# abierto: el contorno del trazo a ±d (como «Desplazar trazado» de
			# Illustrator sobre una línea): una figura cerrada
			for p in Geometry2D.offset_polyline(ring, absf(d), jt, Geometry2D.END_ROUND):
				if not Geometry2D.is_polygon_clockwise(p):
					out.append(p)
	return _union(out)

## Une las piezas que se solapan (desplazar copias pegadas da una sola figura,
## como en Illustrator). Con muchas piezas se deja tal cual (coste).
static func _union(polys: Array) -> Array:
	if polys.size() < 2 or polys.size() > 200:
		return polys
	var res: Array = []
	for p in polys:
		var cur: PackedVector2Array = p
		var i := 0
		while i < res.size():
			var other: PackedVector2Array = res[i]
			if _bounds([cur]).grow(0.01).intersects(_bounds([other])) and not Geometry2D.intersect_polygons(cur, other).is_empty():
				var merged := Geometry2D.merge_polygons(cur, other)
				var outer: Array = merged.filter(func(m) -> bool: return not Geometry2D.is_polygon_clockwise(m))
				if outer.size() == 1:
					cur = outer[0]
					res.remove_at(i)
					i = 0
					continue
			i += 1
		res.append(cur)
	return res

static func _round_open(ring: PackedVector2Array, r: float) -> PackedVector2Array:
	if ring.size() < 3:
		return ring
	var rr := _CornerRound.round(ring, PackedFloat32Array([r]), 0.5)
	return rr

static func _mirror(rings: Array, axis: int, gap: float, keep: bool) -> Array:
	var b := _bounds(rings)
	var out: Array = rings.duplicate() if keep else []
	var flips: Array = []
	if axis == 0 or axis == 2:
		# espejo a la derecha: eje vertical en el borde derecho + gap/2
		var x0 := b.end.x + gap * 0.5
		flips.append(Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(2.0 * x0, 0)))
	if axis == 1 or axis == 2:
		var y0 := b.end.y + gap * 0.5
		flips.append(Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2(0, 2.0 * y0)))
	if axis == 2:
		flips.append(flips[0] * flips[1])
	for xf in flips:
		for ring in rings:
			var m: PackedVector2Array = (xf as Transform2D) * (ring as PackedVector2Array)
			m.reverse()   # el espejo invierte el sentido: se mantiene el original
			out.append(m)
	return out

## Generador pseudoaleatorio estable (misma semilla → misma forma siempre).
static func _rnd(seed_v: int, i: int) -> float:
	var h := hash(Vector2i(seed_v, i))
	return float(h % 20001) / 10000.0 - 1.0

static func _roughen(rings: Array, closed: bool, size: float, detail: float, seed_v: int, smooth: bool) -> Array:
	if size <= 0.0:
		return rings
	var step := 100.0 / maxf(detail, 0.5)
	var out: Array = []
	var k := 0
	for ring in rings:
		var d := _densify(ring, closed, step)
		var res := PackedVector2Array()
		for i in d.size():
			k += 1
			res.append(d[i] + Vector2(_rnd(seed_v, k * 2), _rnd(seed_v, k * 2 + 1)) * size)
		out.append(_smooth(res, closed) if smooth else res)
	return out

static func _zigzag(rings: Array, closed: bool, size: float, ridges: int, smooth: bool) -> Array:
	if size == 0.0:
		return rings
	var out: Array = []
	for ring in rings:
		var n: int = ring.size()
		var res := PackedVector2Array()
		var segs := n if closed else n - 1
		var sgn := 1.0
		for i in segs:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i + 1) % n]
			var dir := (b - a)
			var nor := dir.orthogonal().normalized()
			var parts := maxi(1, ridges + 1) * 2
			for k in parts:
				var p := a.lerp(b, float(k) / float(parts))
				if k % 2 == 1:
					p += nor * size * sgn
					sgn = -sgn
				res.append(p)
		if not closed:
			res.append(ring[n - 1])
		out.append(_smooth(res, closed) if smooth else res)
	return out

## Suavizado de Chaikin (2 pasadas): esquinas redondeadas.
static func _smooth(ring: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var cur := ring
	for pass_i in 2:
		var n := cur.size()
		if n < 3:
			return cur
		var res := PackedVector2Array()
		var segs := n if closed else n - 1
		if not closed:
			res.append(cur[0])
		for i in segs:
			var a := cur[i]
			var b := cur[(i + 1) % n]
			res.append(a.lerp(b, 0.25))
			res.append(a.lerp(b, 0.75))
		if not closed:
			res.append(cur[n - 1])
		cur = res
	return cur

static func _pucker(rings: Array, closed: bool, amount: float, c: Vector2) -> Array:
	# como «Fruncir y engordar» de Illustrator: los vértices se mueven hacia
	# fuera (+) / dentro (−) y los puntos medios al revés
	if is_zero_approx(amount):
		return rings
	var out: Array = []
	for ring in rings:
		var n: int = ring.size()
		var res := PackedVector2Array()
		var segs := n if closed else n - 1
		for i in segs:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i + 1) % n]
			res.append(c + (a - c) * (1.0 + amount * 0.5))
			var m := a.lerp(b, 0.5)
			var mid := c + (m - c) * (1.0 - amount * 0.5)
			# curva cuadrática a → mid → b, muestreada
			for k in range(1, 8):
				var tt := float(k) / 8.0
				var a2 := c + (a - c) * (1.0 + amount * 0.5)
				var b2 := c + (b - c) * (1.0 + amount * 0.5)
				res.append(a2.lerp(mid, tt).lerp(mid.lerp(b2, tt), tt))
		if not closed:
			res.append(c + (ring[n - 1] - c) * (1.0 + amount * 0.5))
		out.append(res)
	return out

static func _twist(rings: Array, closed: bool, angle: float, c: Vector2) -> Array:
	if is_zero_approx(angle):
		return rings
	var rmax := 0.0
	for ring in rings:
		for p in ring:
			rmax = maxf(rmax, (p - c).length())
	if rmax <= 0.0:
		return rings
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, maxf(rmax / 24.0, 1.0))
		var res := PackedVector2Array()
		for p in d:
			var k := 1.0 - (p - c).length() / rmax    # más giro en el centro
			res.append(c + (p - c).rotated(angle * k))
		out.append(res)
	return out

static func _arc(rings: Array, closed: bool, bend: float, vertical: bool) -> Array:
	if is_zero_approx(bend):
		return rings
	var b := _bounds(rings)
	var out: Array = []
	var span := b.size.y if vertical else b.size.x
	var amp := bend * (b.size.x if vertical else b.size.y) * 0.5
	for ring in rings:
		var d := _densify(ring, closed, maxf(span / 32.0, 1.0))
		var res := PackedVector2Array()
		for p in d:
			if vertical:
				var u := (p.y - b.get_center().y) / maxf(b.size.y * 0.5, 0.001)
				res.append(Vector2(p.x - amp * (1.0 - u * u), p.y))
			else:
				var u2 := (p.x - b.get_center().x) / maxf(b.size.x * 0.5, 0.001)
				res.append(Vector2(p.x, p.y - amp * (1.0 - u2 * u2)))
		out.append(res)
	return out

static func _wave(rings: Array, closed: bool, amp: float, length: float, vertical: bool) -> Array:
	if is_zero_approx(amp):
		return rings
	var b := _bounds(rings)
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, maxf(length / 12.0, 1.0))
		var res := PackedVector2Array()
		for p in d:
			if vertical:
				res.append(Vector2(p.x + amp * sin(TAU * (p.y - b.position.y) / length), p.y))
			else:
				res.append(Vector2(p.x, p.y + amp * sin(TAU * (p.x - b.position.x) / length)))
		out.append(res)
	return out

# ── integración con las figuras ──────────────────────────────────────────────
## Anillos finales de `node` a partir de su contorno base (caché por firma).
## `slot`: caché aparte para el dibujo ("d") y para caja / clic / exportar
## ("g"), que parten de contornos distintos (precisos frente a horneados).
static func rings_of(node: Node, base: Array, closed: bool, slot: String = "d") -> Array:
	var fxs := active(node.get("effects") if "effects" in node else [])
	if fxs.is_empty():
		return base
	var key := hash([var_to_str(fxs), base, closed])
	var mk := "_pfx_key_" + slot
	if node.has_meta(mk) and int(node.get_meta(mk)) == key:
		return node.get_meta("_pfx_rings_" + slot)
	var rings := apply(base, closed, fxs)
	node.set_meta(mk, key)
	node.set_meta("_pfx_rings_" + slot, rings)
	return rings

## Geometría EFECTIVA (con los efectos de forma) en coordenadas locales.
static func effective_geometry(node: Node) -> Array:
	var base: Array = []
	if node.has_method("get_evaluated_geometry"):
		base = node.get_evaluated_geometry()
	var closed := true
	if node is Path2D and "closed" in node:
		closed = bool(node.get("closed"))
	elif "closed" in node:
		closed = bool(node.get("closed"))
	return rings_of(node, base, closed, "g")

## Caja local de la geometría efectiva.
static func local_bounds(node: Node) -> Rect2:
	return _bounds(effective_geometry(node))

## ¿`lp` (local) cae dentro de la forma efectiva (o cerca de su borde)?
static func hit(node: Node, lp: Vector2, tol: float) -> bool:
	for ring in effective_geometry(node):
		if ring.size() >= 3 and Geometry2D.is_point_in_polygon(lp, ring):
			return true
		var n: int = ring.size()
		for i in n - 1:
			if Geometry2D.get_closest_point_to_segment(lp, ring[i], ring[i + 1]).distance_to(lp) <= tol:
				return true
	return false

## Dibuja `node` con sus efectos de forma: relleno, borde y efectos de
## apariencia sobre la forma resultante. false si no tiene efectos de forma.
static func draw_node(node: CanvasItem, base: Array, closed: bool) -> bool:
	if not has_any(node.get("effects")):
		return false
	var rings := rings_of(node, base, closed)
	if rings.is_empty():
		return true
	# un efecto de trazado abierto (Desplazar) da figuras cerradas
	var out_closed := closed or _offset_closes(node)
	var main: PackedVector2Array = rings[0]
	if node.has_method("draw_effects_shadows") and main.size() >= 3:
		node.draw_effects_shadows(main)
	var fill_col: Color = node.get("fill_color") if "fill_color" in node else Color.TRANSPARENT
	if node.has_method("_area_color"):
		fill_col = node._area_color()
	var sw: float = float(node.get("stroke_width")) if "stroke_width" in node else 0.0
	for r in rings:
		if out_closed and r.size() >= 3:
			if node.has_method("draw_fill") and node.has_method("has_gradient_fill"):
				node.draw_fill(r)
			elif fill_col.a > 0.0:
				for poly in _FlatFill.triangulable_polys(r):
					_FlatFill.draw(node, poly, fill_col)
	if sw > 0.0:
		for r in rings:
			if node.has_method("draw_stroke_ring") and out_closed:
				node.draw_stroke_ring(r)
			elif node.has_method("_draw_stroke_mesh"):
				node._draw_stroke_mesh(r, out_closed)
			else:
				_stroke(node, r, out_closed, sw)
	if node.has_method("draw_effects_overlays") and main.size() >= 3:
		node.draw_effects_overlays(main)
	return true

static func _offset_closes(node: Node) -> bool:
	for fx in active(node.get("effects")):
		if String(fx.get("type", "")) == "Offset Path":
			return true
	return false

static func _stroke(node: CanvasItem, r: PackedVector2Array, closed: bool, w: float) -> void:
	var col: Color = node.get("stroke_color") if "stroke_color" in node else Color.BLACK
	var m := _StrokeGeom.build(r, closed, 0, w, 0, 0, PackedVector2Array(), 1.0, 1.0)
	if not (m["indices"] as PackedInt32Array).is_empty():
		RenderingServer.canvas_item_add_triangle_array(node.get_canvas_item(), m["indices"], m["points"], PackedColorArray([col]))
