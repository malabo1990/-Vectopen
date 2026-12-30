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
const _EnvWarp = preload("res://script_gdscript/shapes/envelope_warp.gd")
const _TopoDef = preload("res://script_gdscript/shapes/topology_deform.gd")
const PathOffset = preload("res://script_gdscript/shapes/paths/path_offset.gd")

## tipo (nombre guardado) → valores por defecto
const KINDS := {
	"Offset Path": {"distance": 10.0, "join": 1, "miter": 4.0, "side": 0, "cap": 0},
	"Round Corners": {"radius": 20.0},
	"Mirror": {"axis": 0, "gap": 10.0, "keep": true},
	"Radial Repeat": {"copies": 6, "radius": 60.0, "angle": 0.0, "rotate": true},
	"Grid Repeat": {"cols": 3, "rows": 2, "gap_x": 10.0, "gap_y": 10.0},
	"Transform": {"copies": 3, "move_x": 30.0, "move_y": 0.0, "rotate": 0.0, "scale": 100.0},
	"Roughen": {"size": 6.0, "detail": 10.0, "seed": 1, "smooth": false},
	"Zig Zag": {"size": 8.0, "ridges": 4, "smooth": false},
	"Pucker Bloat": {"amount": 40.0},
	"Twist": {"angle": 90.0},
	"Arc": {"bend": 40.0, "vertical": false},
	"Wave": {"amplitude": 10.0, "length": 60.0, "vertical": false},
	"Bulge": {"amount": 40.0},
	"Bend Along": {"angle": 120.0},
	"Perspective": {"horizontal": 40.0, "vertical": 0.0},
	"Sketch": {"strokes": 3, "jitter": 2.0, "detail": 12.0},
	"Hatch": {"spacing": 6.0, "angle": 45.0, "thickness": 1.5},
}

## Orden en el menú «+ Añadir efecto» (grupo «Forma»)
const ORDER := ["Offset Path", "Round Corners", "Mirror", "Radial Repeat", "Grid Repeat",
	"Transform", "Roughen", "Zig Zag", "Pucker Bloat", "Twist", "Arc", "Wave",
	"Bulge", "Bend Along", "Perspective", "Sketch", "Hatch"]

## Filas de la tarjeta (mismo formato que fx_code_card.SPECS)
const SPECS := {
	"Offset Path": [["distance", "Distance", -500, 500, 0.5, "px"],
		["join", "Join", "option", ["Miter", "Round", "Bevel"]], ["miter", "Miter limit", 1, 20, 0.5, ""],
		["side", "Side", "option", ["Both sides", "Left", "Right"]], ["cap", "Ends", "option", ["Round ends", "Flat ends", "Square ends"]]],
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
	"Bulge": [["amount", "Amount", -100, 200, 1, "%"]],
	"Bend Along": [["angle", "Angle", -360, 360, 1, "°"]],
	"Perspective": [["horizontal", "Horizontal", -95, 95, 1, "%"], ["vertical", "Vertical", -95, 95, 1, "%"]],
	"Sketch": [["strokes", "Strokes", 1, 12, 1, ""], ["jitter", "Jitter", 0, 100, 0.5, "px"], ["detail", "Detail", 1, 100, 1, "/100 px"]],
	"Hatch": [["spacing", "Spacing", 1, 500, 0.5, "px"], ["angle", "Angle", -180, 180, 1, "°"], ["thickness", "Thickness", 0.1, 100, 0.1, "px"]],
}

## Efectos que solo tienen sentido en contornos CERRADOS (rellenan el interior).
const CLOSED_ONLY := ["Hatch"]

## Parámetros que solo cuentan en líneas abiertas.
const OPEN_ONLY_KEYS := {"Offset Path": ["side", "cap"]}

## ¿Es un trazo ABIERTO? (pincel o trazado sin cerrar)
static func is_open_stroke(n: Node) -> bool:
	if n is Line2D:
		return true
	return n is Path2D and "closed" in n and not bool(n.get("closed"))

## Él, o alguno de los de dentro si es un grupo.
static func has_open_strokes(n: Node) -> bool:
	return is_open_stroke(n) or is_group(n) and n.get_children().any(has_open_strokes)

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
	_copies = cur.size() < 2 or _nonzero   # un solo contorno: lo que salga encima son copias
	var ref0 := _ref
	var refs: Array = _ref_chain(fx_list, _ref) if _ref.has_area() else []
	for i in fx_list.size():
		if cur.is_empty():
			break
		if not refs.is_empty():
			_ref = refs[i]
		cur = _apply_one(cur, closed, fx_list[i])
	_ref = ref0
	return cur

## Caja de referencia ANTES de cada efecto: la caja también pasa por cada
## efecto (Cuadrícula → Arco dobla la cuadrícula entera). Es la misma para
## todo el contenido de un grupo: se calcula una vez y se guarda.
static var _ref_cache: Dictionary = {}

static func _ref_chain(fx_list: Array, ref: Rect2) -> Array:
	var ck := hash([fx_list.hash(), ref])
	if _ref_cache.has(ck):
		return _ref_cache[ck]
	var out: Array = []
	var cur := ref
	for fx in fx_list:
		out.append(cur)
		var box := PackedVector2Array([cur.position, Vector2(cur.end.x, cur.position.y),
			cur.end, Vector2(cur.position.x, cur.end.y)])
		_ref = cur
		var moved := _bounds(_apply_one([box], true, fx))
		cur = moved if moved.has_area() else cur
	if _ref_cache.size() > 256:
		_ref_cache.clear()
	_ref_cache[ck] = out
	return out

static func _num(fx: Dictionary, k: String, t: String) -> float:
	return float(fx.get(k, (KINDS.get(t, {}) as Dictionary).get(k, 0.0)))

static func _apply_one(rings: Array, closed: bool, fx: Dictionary) -> Array:
	var t := String(fx.get("type", ""))
	var c := _ref_bounds(rings).get_center()
	match t:
		"Offset Path":
			return _offset(rings, closed, fx)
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
			var b := _ref_bounds(rings)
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
		"Bulge":
			return _bulge(rings, closed, _num(fx, "amount", t) / 100.0)
		"Bend Along":
			return _bend_along(rings, closed, deg_to_rad(_num(fx, "angle", t)))
		"Perspective":
			return _perspective(rings, closed, _num(fx, "horizontal", t) / 100.0, _num(fx, "vertical", t) / 100.0)
		"Sketch":
			var out5: Array = []
			var nst := clampi(int(_num(fx, "strokes", t)), 1, 12)
			var jit := _num(fx, "jitter", t)
			var det := _num(fx, "detail", t)
			for i in nst:
				out5.append_array(_roughen(rings, closed, jit, det, 7919 * (i + 1), true))
			return out5
		"Hatch":
			return _hatch(rings, closed, maxf(_num(fx, "spacing", t), 0.5), deg_to_rad(_num(fx, "angle", t)), maxf(_num(fx, "thickness", t), 0.05))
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

## Caja de REFERENCIA (grupos y textos): los efectos que dependen del tamaño o
## del centro (Arco, Onda, Torcer, repeticiones…) usan la caja del objeto
## ENTERO, no la de cada pieza; así un grupo se dobla como un todo.
static var _ref := Rect2()

static func _ref_bounds(rings: Array) -> Rect2:
	return _ref if _ref.has_area() else _bounds(rings)

## Como apply(), con la caja de referencia `ref`.
static func apply_ref(rings: Array, closed: bool, fx_list: Array, ref: Rect2) -> Array:
	var prev := _ref
	_ref = ref
	var out := apply(rings, closed, fx_list)
	_ref = prev
	return out

static func _center(rings: Array) -> Vector2:
	return _bounds(rings).get_center()

## Subdivide para que ningún tramo pase de `max_len` (las deformaciones
## curvan los lados rectos).
## Mover PUNTOS sueltos (malla de una imagen): sin subdividir.
static var _no_densify := false

## Los puntos `pts` (en el espacio de `node`) tras los efectos de los grupos que
## lo contienen, para los efectos que solo mueven puntos o hacen copias.
## Devuelve una lista de copias (cada una, los mismos puntos en el mismo
## orden) o [] si algún efecto no es de ese tipo.
const POINT_FX := ["Arc", "Wave", "Twist", "Transform", "Grid Repeat", "Radial Repeat", "Mirror", "Roughen",
	"Bulge", "Bend Along", "Perspective", "Sketch"]

## ¿Los grupos de `node` tienen efectos y TODOS son de mover puntos / copiar?
static func chain_points_only(node: Node) -> bool:
	var chain := group_chain(node)
	if chain.is_empty():
		return false
	for e in chain:
		for f in e[1]:
			if not (String(f.get("type", "")) in POINT_FX):
				return false
	return true

static func map_points_chain(node: Node2D, pts: PackedVector2Array) -> Array:
	var chain := group_chain(node)
	for e in chain:
		for f in e[1]:
			if not (String(f.get("type", "")) in POINT_FX):
				return []
	_no_densify = true
	var out: Array = apply_chain(node, [pts], false, chain)
	_no_densify = false
	return out

static func _densify(ring: PackedVector2Array, closed: bool, max_len: float) -> PackedVector2Array:
	if _no_densify:
		return ring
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

static func _offset(rings: Array, closed: bool, fx: Dictionary) -> Array:
	var t := "Offset Path"
	var d := _num(fx, "distance", t)
	if is_zero_approx(d):
		return rings
	var join := clampi(int(_num(fx, "join", t)), 0, 2)
	var miter := _num(fx, "miter", t)
	if closed:
		var got := PathOffset.region(rings, d, join, miter, _copies)
		_copies = false
		return got
	var side := int(_num(fx, "side", t))
	var out: Array = []
	for ring in rings:
		out.append_array(PathOffset.ribbon(ring, d, join, miter, int(_num(fx, "cap", t))) if side == 0
			else PathOffset.parallel(ring, d * (1.0 if side == 2 else -1.0), join, miter))
	if side == 0 and rings.size() > 1 and out.size() <= PathOffset.MANY:
		var ps := PathOffset.PolySet
		out = ps.rings(ps.union(ps.from_rings(out)))
	return out

## Mientras se aplica: ¿los contornos son copias (y no huecos unos de otros)?
static var _copies := false
static var _nonzero := false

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
	var b := _ref_bounds(rings)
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
			if not _no_densify:
				m.reverse()   # el espejo invierte el sentido: se mantiene el original
			out.append(m)
	return out

## Generador pseudoaleatorio estable (misma semilla → misma forma siempre).
## Generador de ruido NATIVO (FastNoiseLite, C++) para Aspereza: ruido de
## valor sin fractal, una celda = `cell` unidades. Unas 10× más rápido que el
## ruido en GDScript (6000 puntos de un texto: 10 ms → ~1 ms).
static var _fnl: FastNoiseLite = null

static func _noise_gen(seed_v: int, cell: float) -> FastNoiseLite:
	if _fnl == null:
		_fnl = FastNoiseLite.new()
		_fnl.noise_type = FastNoiseLite.TYPE_VALUE
		_fnl.fractal_type = FastNoiseLite.FRACTAL_NONE
	_fnl.seed = seed_v
	_fnl.frequency = 1.0 / maxf(cell, 0.01)
	return _fnl

## Ruido CONTINUO por posición (valor en una rejilla de `cell`, interpolado):
## puntos cercanos se mueven casi igual (un contorno denso, como el de una
## letra, no se llena de picos que se cruzan) y la aspereza sale a la escala
## del «Detalle». El mismo punto da siempre lo mismo.
static func _noise(seed_v: int, p: Vector2, axis: int, cell: float) -> float:
	var g := p / maxf(cell, 0.01)
	var ix := floori(g.x)
	var iy := floori(g.y)
	var fx := g.x - ix
	var fy := g.y - iy
	var a := _lat(seed_v, ix, iy, axis)
	var b := _lat(seed_v, ix + 1, iy, axis)
	var c := _lat(seed_v, ix, iy + 1, axis)
	var d := _lat(seed_v, ix + 1, iy + 1, axis)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)

static func _lat(seed_v: int, x: int, y: int, axis: int) -> float:
	var h := hash(Vector3i(x, y, seed_v * 2 + axis))
	return float(absi(h) % 20001) / 10000.0 - 1.0

static func _rnd(seed_v: int, i: int) -> float:
	var h := hash(Vector2i(seed_v, i))
	return float(h % 20001) / 10000.0 - 1.0

static func _roughen(rings: Array, closed: bool, size: float, detail: float, seed_v: int, smooth: bool) -> Array:
	if size <= 0.0:
		return rings
	var step := 100.0 / maxf(detail, 0.5)
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, step)
		var res := PackedVector2Array()
		var fnl := _noise_gen(seed_v, step)
		for i in d.size():
			# según la POSICIÓN del punto (no su número): el mismo punto se mueve
			# siempre igual → las costuras de los polígonos de las letras no se
			# abren y se puede deformar sin uniones ni recortes (antes, un texto
			# con Aspereza tardaba hasta 2 s por cambio)
			var q: Vector2 = d[i]
			res.append(q + Vector2(fnl.get_noise_2d(q.x, q.y), fnl.get_noise_2d(q.x + 7919.3, q.y - 4513.7)) * size)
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
	if _ref.has_area():
		for q in [_ref.position, _ref.end, Vector2(_ref.end.x, _ref.position.y), Vector2(_ref.position.x, _ref.end.y)]:
			rmax = maxf(rmax, (q - c).length())
	else:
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
	var b := _ref_bounds(rings)
	var out: Array = []
	var span := b.size.y if vertical else b.size.x
	# curvatura según la LONGITUD que se dobla (como Arco de Illustrator): un
	# texto ancho y bajo se arquea de verdad (antes dependía de la altura)
	var amp := bend * (b.size.y if vertical else b.size.x) * 0.3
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
	var b := _ref_bounds(rings)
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

## ABOMBAR: el centro se hincha (+) o se encoge (−); los bordes de la caja
## de referencia apenas se mueven.
static func _bulge(rings: Array, closed: bool, amount: float) -> Array:
	if is_zero_approx(amount):
		return rings
	var b := _ref_bounds(rings)
	var c := b.get_center()
	var rmax := maxf(b.size.length() * 0.5, 0.001)
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, maxf(rmax / 16.0, 1.0))
		var res := PackedVector2Array()
		res.resize(d.size())
		for i in d.size():
			var v: Vector2 = d[i] - c
			var q := minf(v.length() / rmax, 1.0)
			res[i] = c + v * (1.0 + amount * (1.0 - q * q))
		out.append(res)
	return out

## DOBLAR: la forma se curva a lo largo de un arco de `angle` radianes (su
## eje horizontal pasa a ser un arco; arriba/abajo se separan como en un aro).
static func _bend_along(rings: Array, closed: bool, angle: float) -> Array:
	if absf(angle) < 0.001:
		return rings
	var b := _ref_bounds(rings)
	var length := maxf(b.size.x, 0.001)
	var big_r := length / angle
	var cx := b.get_center().x
	var cy := b.get_center().y
	var center := Vector2(cx, cy + big_r)
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, maxf(length / 48.0, 1.0))
		var res := PackedVector2Array()
		res.resize(d.size())
		for i in d.size():
			var p: Vector2 = d[i]
			var th := (p.x - cx) / big_r
			var rr := big_r - (p.y - cy)
			res[i] = center + Vector2(sin(th), -cos(th)) * rr
		out.append(res)
	return out

## PERSPECTIVA: un lado se estrecha como si se alejara (horizontal > 0:
## arriba más estrecho; < 0: abajo. vertical > 0: derecha más baja; < 0:
## izquierda). Proyección real (homografía) del rectángulo de referencia.
static func _perspective(rings: Array, closed: bool, horiz: float, vert: float) -> Array:
	if is_zero_approx(horiz) and is_zero_approx(vert):
		return rings
	var b := _ref_bounds(rings)
	var w := b.size.x
	var h := b.size.y
	var tl := b.position
	var tr_ := Vector2(b.end.x, b.position.y)
	var br := b.end
	var bl := Vector2(b.position.x, b.end.y)
	var hx := clampf(horiz, -0.95, 0.95)
	var vy := clampf(vert, -0.95, 0.95)
	if hx > 0.0:
		tl.x += w * hx * 0.5
		tr_.x -= w * hx * 0.5
	elif hx < 0.0:
		bl.x -= w * hx * 0.5
		br.x += w * hx * 0.5
	if vy > 0.0:
		tr_.y += h * vy * 0.5
		br.y -= h * vy * 0.5
	elif vy < 0.0:
		tl.y -= h * vy * 0.5
		bl.y += h * vy * 0.5
	var m := _homography(tl, tr_, br, bl)
	var out: Array = []
	for ring in rings:
		var d := _densify(ring, closed, maxf(maxf(w, h) / 32.0, 1.0))
		var res := PackedVector2Array()
		res.resize(d.size())
		for i in d.size():
			var u := (d[i].x - b.position.x) / maxf(w, 0.001)
			var v := (d[i].y - b.position.y) / maxf(h, 0.001)
			var den := m[6] * u + m[7] * v + 1.0
			res[i] = Vector2((m[0] * u + m[1] * v + m[2]) / den, (m[3] * u + m[4] * v + m[5]) / den)
		out.append(res)
	return out

## Homografía del cuadrado unidad a un cuadrilátero (p0 (0,0), p1 (1,0),
## p2 (1,1), p3 (0,1)): [a, b, c, d, e, f, g, h].
static func _homography(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2) -> PackedFloat32Array:
	var dx1 := p1.x - p2.x
	var dx2 := p3.x - p2.x
	var dy1 := p1.y - p2.y
	var dy2 := p3.y - p2.y
	var sx := p0.x - p1.x + p2.x - p3.x
	var sy := p0.y - p1.y + p2.y - p3.y
	var g := 0.0
	var hh := 0.0
	var den := dx1 * dy2 - dx2 * dy1
	if absf(den) > 1e-9 and (absf(sx) > 1e-9 or absf(sy) > 1e-9):
		g = (sx * dy2 - dx2 * sy) / den
		hh = (dx1 * sy - sx * dy1) / den
	return PackedFloat32Array([p1.x - p0.x + g * p1.x, p3.x - p0.x + hh * p3.x, p0.x,
		p1.y - p0.y + g * p1.y, p3.y - p0.y + hh * p3.y, p0.y, g, hh])

## TRAMADO: el interior se rellena con líneas paralelas (como un grabado):
## franjas de `thickness` cada `spacing`, a `angle`, recortadas a la forma.
## Solo en contornos cerrados.
static func _hatch(rings: Array, closed: bool, spacing: float, angle: float, thickness: float) -> Array:
	if not closed:
		return rings
	var b := _ref_bounds(rings)
	var c := b.get_center()
	var half := b.size.length() * 0.5 + spacing
	var dir := Vector2.from_angle(angle)
	var nor := dir.orthogonal()
	var n := int(ceil(half * 2.0 / spacing))
	if n > 4000:
		spacing = half * 2.0 / 4000.0
		n = 4000
	var out: Array = []
	for ring in rings:
		var r: PackedVector2Array = ring
		if r.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(r):
			r = r.duplicate()
			r.reverse()
		var rb := _bounds([r])
		for k in n + 1:
			var off := -half + k * spacing
			var a := c + nor * off - dir * half
			var e := c + nor * off + dir * half
			var t2 := nor * thickness * 0.5
			var strip := PackedVector2Array([a - t2, e - t2, e + t2, a + t2])
			if not _bounds([strip]).intersects(rb):
				continue
			for piece in Geometry2D.intersect_polygons(r, strip):
				if not Geometry2D.is_polygon_clockwise(piece):
					out.append(piece)
	return out

# ── integración con las figuras ──────────────────────────────────────────────
## Anillos finales de `node` a partir de su contorno base (caché por firma).
## `slot`: caché aparte para el dibujo ("d") y para caja / clic / exportar
## ("g"), que parten de contornos distintos (precisos frente a horneados).
static func rings_of(node: Node, base: Array, closed: bool, slot: String = "d") -> Array:
	var fxs := active(node.get("effects") if "effects" in node else [])
	var chain := group_chain(node)
	var has_env := _EnvWarp.is_enveloped(node)
	var has_topo := _TopoDef.is_deformed(node)
	if fxs.is_empty() and chain.is_empty() and not has_env and not has_topo:
		return base
	var warp_sig := 0
	if has_env:
		warp_sig = hash([warp_sig, var_to_str(node.get_meta(_EnvWarp.META))])
	if has_topo:
		warp_sig = hash([warp_sig, var_to_str(node.get_meta(_TopoDef.META))])
	var key := hash([fxs.hash(), base, closed, chain_key(node, chain), warp_sig])
	var mk := "_pfx_key_" + slot
	if node.has_meta(mk) and int(node.get_meta(mk)) == key:
		return node.get_meta("_pfx_rings_" + slot)
	# el otro hueco (dibujo / caja) con el MISMO contorno base: se comparte
	var other := "g" if slot == "d" else "d"
	if node.has_meta("_pfx_key_" + other) and int(node.get_meta("_pfx_key_" + other)) == key:
		var shared = node.get_meta("_pfx_rings_" + other)
		node.set_meta(mk, key)
		node.set_meta("_pfx_rings_" + slot, shared)
		return shared
	_nonzero = "fill_rule" in node and int(node.get("fill_rule")) == 1
	var rings := apply(base, closed, fxs) if not fxs.is_empty() else base
	if not chain.is_empty():
		rings = apply_chain(node, rings, closed or _own_offset(fxs), chain)
	_nonzero = false
	if has_env:
		var eb := _bounds(rings)
		var env_grid: Dictionary = node.get_meta(_EnvWarp.META)
		var max_seg := clampf(maxf(eb.size.x, eb.size.y) / 28.0, 4.0, 14.0)
		var out_env: Array = []
		for r in rings:
			var dense: PackedVector2Array = r if _no_densify else _densify(r as PackedVector2Array, closed, max_seg)
			out_env.append(_EnvWarp.deform_points(dense, eb, env_grid))
		rings = out_env
	if has_topo:
		var td: Dictionary = node.get_meta(_TopoDef.META)
		var tb := _bounds(rings)
		var max_seg_t := clampf(maxf(tb.size.x, tb.size.y) / 28.0, 4.0, 14.0)
		var out_topo: Array = []
		for r in rings:
			var dense_t: PackedVector2Array = r if _no_densify else _densify(r as PackedVector2Array, closed, max_seg_t)
			out_topo.append(_TopoDef.deform_polyline(td, dense_t))
		rings = out_topo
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
	var rings := effective_geometry(node)
	# caja en caché junto a la forma (el recuadro la pide en cada cambio)
	var k = node.get_meta("_pfx_key_g") if node.has_meta("_pfx_key_g") else null
	if k != null and node.has_meta("_pfx_lb_k") and int(node.get_meta("_pfx_lb_k")) == int(k):
		return node.get_meta("_pfx_lb")
	var b := _bounds(rings)
	if k != null:
		node.set_meta("_pfx_lb_k", int(k))
		node.set_meta("_pfx_lb", b)
	return b

## ¿`lp` (local) cae dentro de la forma efectiva (o cerca de su borde)?
static func hit(node: Node, lp: Vector2, tol: float) -> bool:
	var geo := effective_geometry(node)
	for group in _groups(node, geo):
		if group[0].size() >= 3 and Geometry2D.is_point_in_polygon(lp, group[0]) \
				and not group.slice(1).any(func(h: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(lp, h)):
			return true
	for ring in geo:
		var n: int = ring.size()
		for i in n - 1:
			if Geometry2D.get_closest_point_to_segment(lp, ring[i], ring[i + 1]).distance_to(lp) <= tol:
				return true
	return false

## ¿Los contornos de dentro son HUECOS? En los trazados compuestos par-impar y
## tras «Desplazar» (que ya devuelve la figura limpia, con sus huecos).
static func even_odd(node: Node) -> bool:
	if "subpaths" in node and not (node.get("subpaths") as Array).is_empty() and int(node.get("fill_rule")) == 0:
		return true
	if _has_offset(active(node.get("effects") if "effects" in node else [])):
		return true
	return group_chain(node).any(func(e: Array) -> bool: return _has_offset(e[1]))

## Contornos → [[contorno, hueco…]…], guardado mientras sean los mismos.
static func _groups(node: Node, rings: Array) -> Array:
	if rings.size() < 2 or rings.size() > 400 or not even_odd(node):
		return rings.map(func(r: PackedVector2Array) -> Array: return [r])
	var had = node.get_meta("_pfx_nest") if node.has_meta("_pfx_nest") else null
	if had is Array and is_same(had[0], rings):
		return had[1]
	var out := PathOffset.nest(rings)
	node.set_meta("_pfx_nest", [rings, out, []])
	return out

## Polígonos simples que rellenan la figura, sin tapar los huecos.
static func _fill_polys(node: Node, rings: Array) -> Array:
	var groups := _groups(node, rings)
	if not groups.any(func(g: Array) -> bool: return g.size() > 1):
		return rings
	var kept: Array = node.get_meta("_pfx_nest")
	if kept[2].is_empty():
		for g in groups:
			kept[2].append_array(_StrokeGeom.evenodd_fill(g) if g.size() > 1 else g)
	return kept[2]

## Dibuja `node` con sus efectos de forma: relleno, borde y efectos de
## apariencia sobre la forma resultante. false si no tiene efectos de forma.
static func draw_node(node: CanvasItem, base: Array, closed: bool) -> bool:
	if not node_has(node):
		return false
	var rings := rings_of(node, base, closed)
	if rings.is_empty():
		return true
	# un efecto de trazado abierto (Desplazar) da figuras cerradas
	var out_closed := closed or _offset_closes(node)
	var main: PackedVector2Array = rings[0]
	if node.has_method("draw_effects_shadows_rings") and main.size() >= 3:
		node.draw_effects_shadows_rings(rings)   # sombra en TODAS las piezas
	elif node.has_method("draw_effects_shadows") and main.size() >= 3:
		node.draw_effects_shadows(main)
	var fill_col: Color = node.get("fill_color") if "fill_color" in node else Color.TRANSPARENT
	if node.has_method("_area_color"):
		fill_col = node._area_color()
	var sw: float = float(node.get("stroke_width")) if "stroke_width" in node else 0.0
	# TRAMADO: las franjas son relleno; el borde va alrededor del contorno de
	# la forma (antes cada franja llevaba su borde y salía casi negro)
	var stroke_rings := rings
	var hfx := active(node.get("effects") if "effects" in node else [])
	if not hfx.is_empty() and String(hfx[hfx.size() - 1].get("type", "")) == "Hatch":
		var pre_fx := hfx.slice(0, hfx.size() - 1)
		var pk := hash([pre_fx.hash(), base, closed])
		if node.has_meta("_pfx_pre_k") and int(node.get_meta("_pfx_pre_k")) == pk:
			stroke_rings = node.get_meta("_pfx_pre")
		else:
			stroke_rings = apply(base, closed, pre_fx) if not pre_fx.is_empty() else base
			node.set_meta("_pfx_pre_k", pk)
			node.set_meta("_pfx_pre", stroke_rings)
	for r in _fill_polys(node, rings) if out_closed else []:
		if r.size() >= 3:
			if node.has_method("draw_fill") and node.has_method("has_gradient_fill"):
				node.draw_fill(r)
			elif node.has_method("has_gradient_fill") and node.has_gradient_fill():   # trazado Bézier
				for poly in _FlatFill.triangulable_polys(r):
					node.draw_colored_polygon(poly, Color.WHITE, node._gradient_uvs(poly), node._ensure_grad_tex())
			elif fill_col.a > 0.0:
				for poly in _FlatFill.triangulable_polys(r):
					_FlatFill.draw(node, poly, fill_col)
	if sw > 0.0 and out_closed and _solid_stroke(node):
		# Borde liso: mallas en caché mientras la forma sea LA MISMA (misma
		# lista de anillos de rings_of, comprobación por identidad: gratis).
		# Repintar sin cambiar la forma (zoom, mover, el grupo) no las rehace.
		var sp: Array = node._get_rendered_stroke_params()
		var cache = node.get_meta("_pfx_sc") if node.has_meta("_pfx_sc") else null
		var meshes: Array
		if cache is Array and is_same(cache[0], stroke_rings) and is_equal_approx(float(cache[1]), float(sp[0])) \
				and int(cache[2]) == int(node.get("stroke_join")):
			meshes = cache[3]
		else:
			meshes = []
			for r in stroke_rings:
				var ring: PackedVector2Array = r
				if ring.size() < 2:
					continue
				if not ring[0].is_equal_approx(ring[ring.size() - 1]):
					ring = ring.duplicate()
					ring.append(ring[0])
				meshes.append(_StrokeGeom.build(ring, true, 0, float(sp[0]), 0, 0, PackedVector2Array(), 1.0, 1.0,
					int(node.get("stroke_join")), float(node.get("stroke_miter_limit"))))
			node.set_meta("_pfx_sc", [stroke_rings, float(sp[0]), int(node.get("stroke_join")), meshes])
		var cols := PackedColorArray([sp[1]])
		for m in meshes:
			if not (m["indices"] as PackedInt32Array).is_empty():
				RenderingServer.canvas_item_add_triangle_array(node.get_canvas_item(), m["indices"], m["points"], cols)
	elif sw > 0.0:
		for r in stroke_rings:
			if node.has_method("draw_stroke_ring") and out_closed:
				node.draw_stroke_ring(r)
			elif node.has_method("_draw_stroke_mesh"):
				node._draw_stroke_mesh(r, out_closed)
			else:
				_stroke(node, r, out_closed, sw)
	if node.has_method("draw_effects_overlays") and main.size() >= 3:
		node.draw_effects_overlays(main)
	return true

## ¿Borde liso de color único? (el caso que se puede cachear en draw_node)
static func _solid_stroke(node: Node) -> bool:
	if not (node is VectorShape) or not node.has_method("_get_rendered_stroke_params"):
		return false
	if int(node.get("stroke_style")) != 0 or bool(node.get("stroke_behind_fill")):
		return false
	return not (node.has_method("has_gradient_stroke") and node.has_gradient_stroke())

static func _offset_closes(node: Node) -> bool:
	if _own_offset(active(node.get("effects") if "effects" in node else [])):
		return true
	for e in group_chain(node):
		if _own_offset(e[1]):
			return true
	return false

## ¿Convierte una línea abierta en figura cerrada? (a los dos lados, sí; una
## paralela a un lado sigue siendo una línea)
static func _own_offset(fxs: Array) -> bool:
	return fxs.any(func(fx) -> bool: return String(fx.get("type", "")) == "Offset Path" and int(fx.get("side", 0)) == 0)

static func _has_offset(fxs: Array) -> bool:
	return fxs.any(func(fx) -> bool: return String(fx.get("type", "")) == "Offset Path")

# ── GRUPOS ───────────────────────────────────────────────────────────────────
# Un grupo con efectos de forma (meta "effects" del grupo) los aplica a TODO
# lo que contiene, en el espacio del grupo y con la caja del grupo entero:
# Arco / Onda / Torcer doblan el grupo como un todo, las repeticiones copian
# el grupo completo (como un efecto aplicado a un grupo en Illustrator).

static func is_group(n: Node) -> bool:
	return n is Node2D and String(n.get_meta("shape_type", "")) == "group"

## Efectos de forma activos de un grupo.
static func group_fx(g: Node) -> Array:
	if not is_group(g) or not g.has_meta("effects"):
		return []
	var raw = g.get_meta("effects")
	var out := active(raw) if raw is Array else []
	# tramado de un grupo con textos: lo pinta el pase de filtros (group_look.gd)
	if out.any(func(e) -> bool: return String(e["type"]) == "Hatch") and load("res://script_gdscript/shapes/group_look.gd").raster_hatch(g):
		out = out.filter(func(e) -> bool: return String(e["type"]) != "Hatch")
	return out

## Grupos con efectos de forma por encima de `node`, del más cercano al más
## lejano: [[grupo, efectos], …].
static func group_chain(node: Node) -> Array:
	var out: Array = []
	if not is_instance_valid(node):
		return out
	var p := node.get_parent()
	while p is Node2D and not ("artboard_size" in p):
		var f := group_fx(p)
		if not f.is_empty():
			out.append([p, f])
		p = p.get_parent()
	return out

## ¿Tiene efectos de forma (propios o de un grupo que lo contiene)?
static func node_has(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	if _EnvWarp.is_enveloped(node) or _TopoDef.is_deformed(node):
		return true
	if "effects" in node and has_any(node.get("effects")):
		return true
	if node.has_meta("effects") and not ("effects" in node) and has_any(node.get_meta("effects")) and not is_group(node):
		return true
	return not group_chain(node).is_empty()

## Transformación del espacio local de `node` al de `g`.
static func to_group(node: Node2D, g: Node2D) -> Transform2D:
	var xf := Transform2D.IDENTITY
	var n: Node = node
	while n and n != g:
		if n is Node2D:
			xf = (n as Node2D).transform * xf
		n = n.get_parent()
	return xf

## Anillos (locales de `node`) tras los efectos de los grupos que lo contienen.
static func apply_chain(node: Node2D, rings: Array, closed: bool, chain: Array = []) -> Array:
	if chain.is_empty():
		chain = group_chain(node)
	var cur := rings
	for e in chain:
		var g: Node2D = e[0]
		var xf := to_group(node, g)
		var inv := xf.affine_inverse()
		var in_g: Array = []
		for r in cur:
			in_g.append(xf * (r as PackedVector2Array))
		var out := apply_ref(in_g, closed, e[1], group_ref(g))
		cur = []
		for r in out:
			cur.append(inv * (r as PackedVector2Array))
		closed = closed or _own_offset(e[1])
	return cur

static func chain_key(node: Node2D, chain: Array) -> int:
	if chain.is_empty():
		return 0
	var parts: Array = []
	for e in chain:
		parts.append([(e[1] as Array).hash(), to_group(node, e[0]), group_ref(e[0])])
	return hash(parts)

## Caja del contenido de un grupo (en su espacio), SIN sus efectos de forma
## (calculada como mucho una vez por fotograma).
static func group_ref(g: Node2D) -> Rect2:
	var fr := Engine.get_process_frames()
	if g.has_meta("_pfx_gref_f") and int(g.get_meta("_pfx_gref_f")) == fr:
		return g.get_meta("_pfx_gref")
	var r := _content_rect(g, g)
	g.set_meta("_pfx_gref_f", fr)
	g.set_meta("_pfx_gref", r)
	return r

static func _content_rect(g: Node2D, n: Node) -> Rect2:
	var out := Rect2()
	var first := true
	for c in n.get_children():
		if not (c is Node2D) or c.has_meta(&"_vectopen_internal") or not (c as Node2D).visible:
			continue
		var lr := Rect2()
		if is_group(c) or (c.get_child_count() > 0 and not c.has_method("get_evaluated_geometry") and not (c is Line2D) \
				and not (c is Sprite2D) and not c.has_meta("shape_type")):
			var sub := _content_rect(g, c)
			if sub.has_area():
				out = sub if first else out.merge(sub)
				first = false
			continue
		lr = base_local_rect(c)
		if not lr.has_area():
			continue
		var xf := to_group(c, g)
		var q := Rect2(xf * lr.position, Vector2.ZERO)
		for v in [xf * Vector2(lr.end.x, lr.position.y), xf * lr.end, xf * Vector2(lr.position.x, lr.end.y)]:
			q = q.expand(v)
		out = q if first else out.merge(q)
		first = false
	return out

## Caja local del contorno base de un objeto (sin efectos de grupo).
static func base_local_rect(c: Node) -> Rect2:
	if c is Sprite2D and (c as Sprite2D).texture:
		return (c as Sprite2D).get_rect()
	if c is Line2D:
		var pts: PackedVector2Array = (c as Line2D).points
		return _bounds([pts]).grow((c as Line2D).width * 0.5) if pts.size() > 0 else Rect2()
	if c.has_method("get_evaluated_geometry"):
		var own := active(c.get("effects") if "effects" in c else [])
		var base: Array = c.get_evaluated_geometry()
		return _bounds(apply(base, true, own) if not own.is_empty() else base)
	var dl := c.get_node_or_null("DisplayLabel")
	if dl and dl is Control:
		return Rect2((dl as Control).position, (dl as Control).size)
	return Rect2()

static func _stroke(node: CanvasItem, r: PackedVector2Array, closed: bool, w: float) -> void:
	var col: Color = node.get("stroke_color") if "stroke_color" in node else Color.BLACK
	var m := _StrokeGeom.build(r, closed, 0, w, 0, 0, PackedVector2Array(), 1.0, 1.0)
	if not (m["indices"] as PackedInt32Array).is_empty():
		RenderingServer.canvas_item_add_triangle_array(node.get_canvas_item(), m["indices"], m["points"], PackedColorArray([col]))
