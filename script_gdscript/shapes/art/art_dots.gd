# =============================================================================
# RUTA: res://script_gdscript/shapes/art/art_dots.gd
# ARTE PROCEDURAL · Semitonos y puntos. `gen(id, p, size)` → capas (ver
# art_engine.gd). Funciones puras.
# =============================================================================
extends RefCounted

const L = preload("res://script_gdscript/shapes/art/art_lib.gd")
const INK_ANGLES := [0.0, 30.0, 60.0, 45.0]

static func gen(id: String, p: Dictionary, size: Vector2) -> Array:
	match id:
		"ht_linear": return _lines(p, size)
		"ht_concentric": return _rings(p, size)
		"ht_spiral": return _spiral(p, size)
		"ht_random": return _scatter(p, size, false)
		"stippling": return _scatter(p, size, true)
		"voronoi_dots": return _voronoi_dots(p, size)
		"dot_matrix": return _matrix(p, size)
		"organic_dots": return _organic(p, size)
	return _grid(id, p, size)

## Punto de la forma elegida. `fill` 0…1 (1 = los vecinos se tocan).
static func mark(shape: String, c: Vector2, r: float, rot: float) -> PackedVector2Array:
	match shape:
		"square": return L.ngon(c, r * 1.2533, 4, rot + PI / 4.0)
		"diamond": return L.ngon(c, r * 1.2533, 4, rot)
		"triangle": return L.ngon(c, r * 1.4, 3, rot - PI / 2.0)
		"hexagon": return L.ngon(c, r * 1.1, 6, rot + PI / 6.0)
		"cross":
			var pts := PackedVector2Array()
			for q in [Vector2(-.33, -1), Vector2(.33, -1), Vector2(.33, -.33), Vector2(1, -.33), Vector2(1, .33), Vector2(.33, .33), Vector2(.33, 1), Vector2(-.33, 1), Vector2(-.33, .33), Vector2(-1, .33), Vector2(-1, -.33), Vector2(-.33, -.33)]:
				pts.append(c + (q * r * 1.1).rotated(rot))
			return L.poly(pts)
	return L.dot(c, r)

## Semitono en rejilla (clásico, radial, ondas, hexagonal, 3D): una capa por
## tinta, cada una con su ángulo. Con 4 tintas y una foto, separación CMYK.
static func _grid(id: String, p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var inks := clampi(int(p.get("inks", 1)), 1, 4)
	var hexa := id == "ht_hex"
	var k_size := float(p.get("size", 100.0)) / 100.0
	var img := L.image_of(p) if String(p.get("tone", "")) == "image" else null
	var c := size * 0.5
	var reach := c.length() + cell
	var n := ceili(reach / cell)
	var out: Array = []
	for ink in inks:
		var q := p.duplicate()
		if inks > 1 and img == null:
			q["dir"] = float(p.get("dir", 0.0)) + ink * 360.0 / inks
			q["seed"] = int(p.get("seed", 1)) + ink * 31
		var tone := L.tone(q, size)
		var rot := deg_to_rad(float(p.get("angle", 45.0)) + (INK_ANGLES[ink] if inks > 1 else 0.0))
		var ux := Vector2.from_angle(rot) * cell
		var uy := ux.orthogonal() * (-0.8660254 if hexa else -1.0)
		var ny := ceili(n / 0.8660254) if hexa else n
		var parts: Array = []
		var shape := "hexagon" if hexa and String(p.get("shape", "circle")) == "circle" else String(p.get("shape", "circle"))
		for y in range(-ny, ny + 1):
			for x in range(-n, n + 1):
				var at := c + ux * (x + (0.5 if hexa and y & 1 else 0.0)) + uy * y
				if at.x < -cell * 0.5 or at.y < -cell * 0.5 or at.x > size.x + cell * 0.5 or at.y > size.y + cell * 0.5:
					continue
				var t: float = _cmyk(img, at, size, ink) if img and inks == 4 else tone.call(at)
				# el área crece con el tono; a 1 los puntos se funden
				var r := cell * 0.7071 * sqrt(t) * k_size
				if r > cell * 0.035:
					parts.append(mark(shape, at, r, rot))
		out.append({"ink": ink, "parts": parts, "multiply": inks > 1})
	return out

static func _cmyk(img: Image, at: Vector2, size: Vector2, ink: int) -> float:
	if at.x < 0.0 or at.y < 0.0 or at.x >= size.x or at.y >= size.y:
		return 0.0
	var px := img.get_pixel(int(at.x / size.x * img.get_width()), int(at.y / size.y * img.get_height()))
	var k := 1.0 - maxf(px.r, maxf(px.g, px.b))
	if ink == 3:
		return k * px.a
	return (1.0 - px[ink] - k) / maxf(1.0 - k, 0.001) * px.a

## Líneas cuyo grosor sigue el tono.
static func _lines(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var tone := L.tone(p, size)
	var c := size * 0.5
	var ux := Vector2.from_angle(deg_to_rad(float(p.get("angle", 0.0))))
	var uy := ux.orthogonal()
	var reach := c.length()
	var step := cell * 0.75
	var amp := float(p.get("amp", 0.0)) / 100.0 * cell * 2.0
	var freq := float(p.get("freq", 3.0))
	var k_size := float(p.get("size", 100.0)) / 100.0
	var parts: Array = []
	var n := ceili(reach / cell)
	for i in range(-n, n + 1):
		var up := PackedVector2Array()
		var down := PackedVector2Array()
		var x := -reach
		while x <= reach + step:
			var at := c + ux * x + uy * (i * cell + sin(x / reach * PI * freq) * amp)
			var on := at.x > -cell and at.y > -cell and at.x < size.x + cell and at.y < size.y + cell
			var h: float = tone.call(at) * cell * 0.5 * k_size if on else 0.0
			if h > cell * 0.02:
				up.append(at + uy * h)
				down.append(at - uy * h)
			if (h <= cell * 0.02 or x + step > reach + step) and up.size() > 0:
				if up.size() > 1:
					down.reverse()
					parts.append(_band(up, down))
				up = PackedVector2Array()
				down = PackedVector2Array()
			x += step
	return [{"ink": 0, "parts": parts}]

## Cinta: dos bordes suaves con los extremos rectos.
static func _band(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out := L.smooth(a, false)
	out.append_array(L.smooth(b, false))
	return out

static func _rings(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var tone := L.tone(p, size)
	var c := size * 0.5
	var k_size := float(p.get("size", 100.0)) / 100.0
	var twist := deg_to_rad(float(p.get("angle", 0.0)))
	var parts: Array = []
	for i in ceili(c.length() / cell) + 1:
		var n := 1 if i == 0 else roundi(TAU * i)
		for k in n:
			var at := c + Vector2.from_angle(TAU * k / n + twist * i) * i * cell
			if at.x < -cell or at.y < -cell or at.x > size.x + cell or at.y > size.y + cell:
				continue
			var r: float = cell * 0.62 * sqrt(tone.call(at)) * k_size
			if r > cell * 0.035:
				parts.append(mark(String(p.get("shape", "circle")), at, r, (at - c).angle()))
	return [{"ink": 0, "parts": parts}]

## Espiral de girasol: cada punto, al ángulo áureo del anterior.
static func _spiral(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var tone := L.tone(p, size)
	var c := size * 0.5
	var k_size := float(p.get("size", 100.0)) / 100.0
	var ga := deg_to_rad(137.50776405 + float(p.get("angle", 0.0)) * 0.01)
	var parts: Array = []
	var n := int(pow(c.length() / (cell * 0.5642), 2.0))
	for i in n:
		var at := c + Vector2.from_angle(ga * i) * cell * 0.5642 * sqrt(i + 0.5)
		if at.x < -cell or at.y < -cell or at.x > size.x + cell or at.y > size.y + cell:
			continue
		var r: float = cell * 0.6 * sqrt(tone.call(at)) * k_size
		if r > cell * 0.035:
			parts.append(mark(String(p.get("shape", "circle")), at, r, ga * i))
	return [{"ink": 0, "parts": parts}]

## Estocástico (tamaño según el tono) o punteado a mano (puntos iguales, más
## juntos donde hay más tono).
static func _scatter(p: Dictionary, size: Vector2, stipple: bool) -> Array:
	var cell := float(p["cell"])
	var tone := L.tone(p, size)
	var r := L.rng(int(p.get("seed", 1)))
	var k_size := float(p.get("size", 100.0)) / 100.0
	var parts: Array = []
	if stipple:
		# puntos muy juntos con un orden al azar: cada zona se queda con la
		# parte de ellos que pide su tono, y siguen bien repartidos
		var pts := L.spread(Rect2(Vector2.ZERO, size), cell * 0.62, r, 8)
		for q in pts:
			if r.randf() < pow(tone.call(q), 1.35):
				parts.append(L.dot(q, cell * 0.19 * k_size * r.randf_range(0.8, 1.15)))
	else:
		for q in L.spread(Rect2(Vector2.ZERO, size), cell * 0.9, r, 10):
			var s: float = cell * 0.52 * sqrt(tone.call(q)) * k_size
			if s > cell * 0.04:
				parts.append(mark(String(p.get("shape", "circle")), q, s, r.randf() * TAU))
	return [{"ink": 0, "parts": parts}]

## Círculos metidos cada uno en su celda: se tocan sin pisarse.
static func _voronoi_dots(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var r := L.rng(int(p.get("seed", 1)))
	var pts := L.spread(Rect2(Vector2.ZERO, size).grow(cell * 2.0), cell * lerpf(1.0, 0.62, float(p.get("rand", 60.0)) / 100.0), r, 6)
	var tone := L.tone(p, size)
	var cells := L.voronoi(pts)
	var k_size := float(p.get("size", 100.0)) / 100.0
	var layers := _by_color(p)
	for i in pts.size():
		var ring: PackedVector2Array = cells[i]
		if ring.is_empty() or not Rect2(Vector2.ZERO, size).grow(cell).has_point(pts[i]):
			continue
		var mid := Vector2.ZERO
		for q in ring:
			mid += q
		mid /= ring.size()
		var rad := INF
		for k in ring.size():
			var a := ring[k]
			rad = minf(rad, mid.distance_to(Geometry2D.get_closest_point_to_segment(mid, a, ring[(k + 1) % ring.size()])))
		rad *= 0.96 * k_size
		var t: float = tone.call(mid)
		if rad > cell * 0.05:
			layers[clampi(int(t * 0.999 * layers.size()), 0, layers.size() - 1)]["parts"].append(L.dot(mid, rad))
	return layers

## Matriz de puntos: tamaños a saltos (como un panel de luces).
static func _matrix(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var tone := L.tone(p, size)
	var steps := maxi(int(p.get("levels", 4)), 2)
	var k_size := float(p.get("size", 100.0)) / 100.0
	var layers := _by_color(p)
	var nx := maxi(floori(size.x / cell), 1)
	var ny := maxi(floori(size.y / cell), 1)
	var o := (size - Vector2(nx - 1, ny - 1) * cell) * 0.5
	for y in ny:
		for x in nx:
			var at := o + Vector2(x, y) * cell
			var t := roundf(tone.call(at) * (steps - 1)) / (steps - 1)
			var rad := cell * lerpf(0.1, 0.44, t) * k_size
			layers[clampi(int(t * 0.999 * layers.size()), 0, layers.size() - 1)]["parts"].append(mark(String(p.get("shape", "circle")), at, rad, 0.0))
	return layers

## Campo de puntos que se deja llevar por el ruido.
static func _organic(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var n := L.noise(int(p.get("seed", 1)), float(p.get("freq", 2.0)) / maxf(size.x, size.y))
	var push := float(p.get("amp", 60.0)) / 100.0 * cell * 6.0
	var k_size := float(p.get("size", 100.0)) / 100.0
	var layers := _by_color(p)
	for q in L.jittered(size, cell, 0.0, L.rng(1), ceili(push / cell) + 1):
		var a := n.get_noise_2dv(q)
		var b := n.get_noise_2d(q.x + 731.0, q.y - 219.0)
		var at := q + Vector2(a, b) * push
		if at.x < -cell or at.y < -cell or at.x > size.x + cell or at.y > size.y + cell:
			continue
		var t := clampf(n.get_noise_2d(q.x - 377.0, q.y + 855.0) * 0.8 + 0.5, 0.0, 1.0)
		var rad := cell * lerpf(0.08, 0.5, t * t) * k_size
		layers[clampi(int(t * 0.999 * layers.size()), 0, layers.size() - 1)]["parts"].append(L.dot(at, rad))
	return layers

## Una capa vacía por color de la paleta.
static func _by_color(p: Dictionary) -> Array:
	var out: Array = []
	for i in maxi((p.get("colors", []) as Array).size(), 1):
		out.append({"ink": i, "parts": []})
	return out
