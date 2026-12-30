# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_offset.gd
# DESPLAZAR CONTORNOS y CURVAS PARALELAS.
# Cada lado se mueve `d` por su normal y las esquinas se cierran con la unión
# elegida; sale un contorno «en bruto» que en los rincones se pisa a sí mismo.
# Lo que se pisa gira al revés: Clipper (Geometry2D) lo descarta y queda el
# contorno bueno, también cuando una zona estrecha desaparece.
# Las uniones se hacen aquí porque las de Godot tienen el pico fijo en 2 y no
# hay bisel de verdad.
#   JOIN  0 pico (con límite, como SVG) · 1 redonda · 2 bisel
#   CAP   0 redondo · 1 recto · 2 cuadrado
#   SIDE  0 los dos lados (contorno cerrado) · 1 izquierda · 2 derecha
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Simplify = preload("res://script_gdscript/shapes/paths/path_simplify.gd")
const PolySet = preload("res://script_gdscript/shapes/poly_set.gd")

const ERR := 0.02          # error de los arcos
const MANY := 200          # piezas que se funden entre sí, como mucho
const SMOOTH := 0.21       # giro (rad, 12°) que es curva aplanada y no esquina

# ── uniones ──────────────────────────────────────────────────────────────────
## Vértice `b` entre las direcciones `u` y `v`: puntos del lado `d` (d > 0, a la
## derecha del avance; con la y hacia abajo, fuera de un contorno antihorario).
static func _corner(out: PackedVector2Array, b: Vector2, u: Vector2, v: Vector2, d: float, join: int, miter: float, room: float, real: bool) -> void:
	var n1 := Vector2(u.y, -u.x)
	var n2 := Vector2(v.y, -v.x)
	var turn := u.angle_to(v)
	var c := n1.dot(n2)
	if absf(turn) < 0.0005:
		out.append(b + n2 * d)
		return
	if turn * d < 0.0:   # rincón: los lados se cortan
		if absf(d) * tan(absf(turn) * 0.5) < room:
			out.append(b + (n1 + n2) / (1.0 + c) * d)
		else:            # no cabe: se pisa y se limpia después
			out.append(b + n1 * d)
			out.append(b)
			out.append(b + n2 * d)
		return
	if join == 1 or (not real and absf(turn) < SMOOTH):
		var step := 2.0 * acos(clampf(1.0 - ERR / maxf(absf(d), ERR), 0.0, 1.0))
		var k := clampi(ceili(absf(turn) / maxf(step, 0.01)), 1, 180)
		for i in k + 1:
			out.append(b + n1.rotated(turn * i / k) * d)
	elif join == 0 and c > -0.9999 and sqrt(2.0 / (1.0 + c)) <= miter:
		out.append(b + (n1 + n2) / (1.0 + c) * d)
	else:
		out.append(b + n1 * d)
		out.append(b + n2 * d)

## Sin puntos repetidos ni el cierre duplicado.
static func _tidy(ring: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in ring:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > 1e-6:
			out.append(p)
	while closed and out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 1e-6:
		out.remove_at(out.size() - 1)
	return out

## ¿Es una esquina de verdad? (los dos lados son rectas largas para ese giro)
static func _real(l0: float, l1: float, turn: float) -> bool:
	return minf(l0, l1) * absf(turn) / 8.0 > ERR * 5.0

static func _side(p: PackedVector2Array, closed: bool, d: float, join: int, miter: float) -> PackedVector2Array:
	var n := p.size()
	var out := PackedVector2Array()
	for i in n:
		if not closed and (i == 0 or i == n - 1):
			var w := (p[1] - p[0]).normalized() if i == 0 else (p[n - 1] - p[n - 2]).normalized()
			out.append(p[i] + Vector2(w.y, -w.x) * d)
			continue
		var a := p[i] - p[(i - 1 + n) % n]
		var c := p[(i + 1) % n] - p[i]
		var la := a.length()
		var lc := c.length()
		_corner(out, p[i], a / la, c / lc, d, join, miter, minf(la, lc) * 0.5, _real(la, lc, a.angle_to(c)))
	return out

## Contorno en bruto → contornos buenos (los huecos, en sentido horario).
static func _clean(raw: PackedVector2Array) -> Array:
	var n := raw.size()
	if n < 3:
		return []
	var lo := raw[0]
	var hi := raw[0]
	var far := 0
	for i in n:
		lo = lo.min(raw[i])
		hi = hi.max(raw[i])
		if raw[i].x > raw[far].x:
			far = i
	# un cuadrado grande aparte, unido por un puente sin grosor: así el conjunto
	# siempre gira en el buen sentido aunque casi todo lo demás se haya pisado
	var m := (hi - lo).length() + 10.0
	var o := Vector2(hi.x + m * 0.5, raw[far].y)
	var q := PackedVector2Array()
	for i in n + 1:
		q.append(raw[(far + i) % n])
	q.append_array(PackedVector2Array([o, o + Vector2(m * 2.0, 0), o + Vector2(m * 2.0, m * 2.0), o + Vector2(0, m * 2.0), o]))
	var out: Array = []
	for r in Geometry2D.offset_polygon(q, -0.0005, Geometry2D.JOIN_MITER):
		if (r as PackedVector2Array).size() < 3 or r[0].x > hi.x + m * 0.25:
			continue
		var t := _tidy(r, true)
		if t.size() >= 3 and absf(PolySet.area(t)) > maxf(absf(_perimeter(t)) * 0.004, 0.0005):
			out.append(t)
	return out

static func _perimeter(p: PackedVector2Array) -> float:
	var l := 0.0
	for i in p.size():
		l += p[i].distance_to(p[(i + 1) % p.size()])
	return l

# ── contornos cerrados ───────────────────────────────────────────────────────
## Una figura (contornos con la regla par-impar): `d` > 0 la hace crecer, < 0 la
## encoge; los huecos van al revés. [] si no queda nada.
## Con `solid_only`, ningún contorno es hueco de otro (copias que se solapan).
static func region(rings: Array, d: float, join: int = 1, miter: float = 4.0, solid_only: bool = false) -> Array:
	if is_zero_approx(d):
		return rings
	var solid: Array = []
	var holes: Array = []
	var tidy: Array = []
	for r in rings:
		var t := _tidy(r, true)
		if t.size() >= 3:
			tidy.append(t)
	var depth := PackedInt32Array()
	if solid_only or tidy.size() < 2:
		depth.resize(tidy.size())
	else:
		depth = depths(tidy)
	for i in tidy.size():
		var r: PackedVector2Array = tidy[i]
		if Geometry2D.is_polygon_clockwise(r):
			r = r.duplicate()
			r.reverse()
		var hole := depth[i] % 2 == 1
		var got := _clean(_side(r, true, -d if hole else d, join, miter)) if not _gone(r, -d if hole else d) else []
		if hole:
			holes.append_array(got)
		else:
			solid.append_array(got)
	if solid.is_empty():
		return []
	if holes.is_empty() and (solid.size() == 1 or tidy.size() == 1):
		return solid
	if solid.size() > MANY:   # cientos de piezas: unirlas todas costaría segundos
		return solid + holes
	var pieces: Array = PolySet.union(PolySet.from_rings(solid))
	for h in holes:
		if not Geometry2D.is_polygon_clockwise(h):
			pieces = PolySet.subtract_poly(pieces, h)
	return PolySet.rings(pieces)

## Cuántos contornos rodean ENTERO a cada uno (impar = hueco).
static func depths(rings: Array) -> PackedInt32Array:
	var n := rings.size()
	var out := PackedInt32Array()
	out.resize(n)
	var boxes: Array = rings.map(func(r: PackedVector2Array) -> Rect2: return _box(r))
	for i in n:
		var r: PackedVector2Array = rings[i]
		var m := r.size()
		if m < 3:
			continue
		for j in n:
			if i == j or rings[j].size() < 3 or not (boxes[j] as Rect2).grow(0.01).encloses(boxes[i]):
				continue
			var inside := true
			for k in 5:
				@warning_ignore("integer_division")
				if not Geometry2D.is_point_in_polygon(r[m * k / 5], rings[j]):
					inside = false
					break
			if inside:
				out[i] += 1
	return out

## Contornos par-impar → [[contorno, hueco…]…]
static func nest(rings: Array) -> Array:
	if rings.size() < 2:
		return rings.map(func(r: PackedVector2Array) -> Array: return [r])
	var depth := depths(rings)
	var out: Array = []
	for i in rings.size():
		if depth[i] % 2 == 1:
			continue
		var g: Array = [rings[i]]
		if depth.has(depth[i] + 1):
			for j in rings.size():
				if depth[j] == depth[i] + 1 and Geometry2D.is_point_in_polygon(rings[j][0], rings[i]):
					g.append(rings[j])
		out.append(g)
	return out

static func _box(r: PackedVector2Array) -> Rect2:
	if r.is_empty():
		return Rect2()
	var lo := r[0]
	var hi := r[0]
	for p in r:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo)

## Encogerla más de medio ancho no deja nada (y es el caso lento de limpiar).
static func _gone(r: PackedVector2Array, d: float) -> bool:
	if d >= 0.0:
		return false
	var b := _box(r)
	return -d * 2.0 >= minf(b.size.x, b.size.y)

# ── líneas abiertas ──────────────────────────────────────────────────────────
## Contorno alrededor de una línea: los dos lados y los remates.
static func ribbon(line: PackedVector2Array, d: float, join: int = 1, miter: float = 4.0, cap: int = 0) -> Array:
	var p := _tidy(line, false)
	d = absf(d)
	if p.size() < 2 or d <= 0.0:
		return []
	var back := p.duplicate()
	back.reverse()
	var raw := _side(p, false, d, join, miter)
	_cap(raw, p[p.size() - 1], (p[p.size() - 1] - p[p.size() - 2]).normalized(), d, cap)
	raw.append_array(_side(back, false, d, join, miter))
	_cap(raw, p[0], (p[0] - p[1]).normalized(), d, cap)
	return _clean(raw)

static func _cap(out: PackedVector2Array, e: Vector2, dir: Vector2, d: float, cap: int) -> void:
	var nrm := Vector2(dir.y, -dir.x)
	if cap == 0:
		var step := 2.0 * acos(clampf(1.0 - ERR / maxf(d, ERR), 0.0, 1.0))
		var k := clampi(ceili(PI / maxf(step, 0.01)), 4, 180)
		for i in range(1, k):
			out.append(e + nrm.rotated(PI * i / k) * d)
	elif cap == 2:
		out.append(e + nrm * d + dir * d)
		out.append(e - nrm * d + dir * d)

## Línea paralela a un lado (d > 0, a la derecha del avance). Puede salir en
## varios trozos: donde la curva es más cerrada que `d` no hay paralela.
static func parallel(line: PackedVector2Array, d: float, join: int = 1, miter: float = 4.0) -> Array:
	var p := _tidy(line, false)
	if p.size() < 2 or is_zero_approx(d):
		return [line]
	var raw := _tidy(_side(p, false, d, join, miter), false)
	if raw.size() < 2:
		return []
	var st := X.strand_of_points(raw, false)
	var src := X.strand_of_points(p, false)
	var cuts := PackedFloat64Array([0.0])
	for h in X.find(st, st, false):
		cuts.append(h["s"])
	cuts.append(st["n"])
	var need := absf(d) - maxf(0.03, absf(d) * 0.004)
	var out: Array = []
	for i in cuts.size() - 1:
		var a := cuts[i]
		var b := cuts[i + 1]
		if b - a < 1e-6:
			continue
		var ok := true
		for f in ([0.5] if cuts.size() > 60 else [0.2, 0.5, 0.8]):
			if X.closest(src, X.at(st, lerpf(a, b, f)))["d"] < need:
				ok = false
				break
		if not ok:
			continue
		var run := PackedVector2Array()
		for nd in X.piece(st, a, b):
			run.append(nd[0])
		if not out.is_empty() and (out[out.size() - 1][out[out.size() - 1].size() - 1] as Vector2).distance_to(run[0]) < X.NEAR:
			out[out.size() - 1].append_array(run.slice(1))
		else:
			out.append(run)
	return out.filter(func(r: PackedVector2Array) -> bool: return r.size() >= 2)

## Ajuste: 0,04 px; en trazados grandes, algo más (nunca se ve).
static func _fine(r: PackedVector2Array) -> float:
	var b := _box(r)
	return clampf(maxf(b.size.x, b.size.y) * 0.00015, 0.04, 0.12)

# ── curvas ───────────────────────────────────────────────────────────────────
## Aplanar para esto: más fino que para dibujar, o el ajuste sigue los lados.
const FLAT := 0.004

## Desplaza un trazado y devuelve curvas con pocos nodos (`rings`, aplanados
## con FLAT):
## {"closed": bool, "curves": [Curve2D…]} (en un cerrado, contorno y huecos).
static func curves(rings: Array, closed: bool, d: float, opts: Dictionary = {}) -> Dictionary:
	var join := int(opts.get("join", 1))
	var miter := float(opts.get("miter", 4.0))
	var side := int(opts.get("side", 0))
	var got: Array = []
	var shut := closed or side == 0
	if closed:
		got = region(rings, d, join, miter)
	else:
		for r in rings:
			got.append_array(ribbon(r, d, join, miter, int(opts.get("cap", 0))) if side == 0
				else parallel(r, d * (1.0 if side == 2 else -1.0), join, miter))
	return {"closed": shut, "curves": got.map(func(r: PackedVector2Array) -> Curve2D: return Simplify.points_to_curve(r, shut, _fine(r)))}
