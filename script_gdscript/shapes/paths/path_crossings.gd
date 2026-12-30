# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_crossings.gd
# MOTOR DE CRUCES DE TRAZADOS: dónde se cortan dos curvas Bézier (o una
# consigo misma), con los parámetros exactos para partirlas sin deformarlas.
# Lo comparten el Recorte inteligente, la Unión inteligente al dibujar y las
# curvas paralelas.
#
# Una HEBRA es un trazado preparado para medir, en coordenadas del documento:
#   nodes  [[punto, tirador de entrada, tirador de salida]…] (relativos)
#   closed · n (tramos) · pts (aplanada) · pos (sitio de cada punto) · box
# El SITIO `s` en una hebra es tramo + t: 2.25 = un cuarto del tercer tramo.
#
# Cómo: las curvas se aplanan con error FLAT, una rejilla empareja las cuerdas
# cercanas y cada cruce se afina con Newton sobre las cúbicas. Un roce (dos
# curvas que se tocan sin pasar al otro lado) no cuenta como cruce.
# =============================================================================
extends RefCounted

const FLAT := 0.02          # error al aplanar; dos cruces más juntos que esto son un roce
const MAX_CUTS := 96        # cuerdas por tramo
const SAME := 0.02          # dos sitios a menos de esto (en s) y del mismo punto son uno
const NEAR := 0.05          # distancia (documento) para dar dos puntos por iguales
const GRID_FROM := 24       # cuerdas: por debajo, sin rejilla

# ── hebras ───────────────────────────────────────────────────────────────────
static func strand(nodes: Array, closed: bool, flat: float = FLAT) -> Dictionary:
	var nd: Array = nodes
	# cerrado con el primer nodo repetido al final (así lo guarda la Pluma)
	if closed and nd.size() > 2 and (nd[0][0] as Vector2).distance_to(nd[nd.size() - 1][0]) < 0.001:
		nd = nd.duplicate(true)
		var last: Array = nd.pop_back()
		if (last[1] as Vector2) != Vector2.ZERO:
			nd[0][1] = last[1]
	var n := nd.size() if closed else nd.size() - 1
	var pts := PackedVector2Array()
	var pos := PackedFloat64Array()
	if nd.size() < 2:
		return {"nodes": nd, "closed": closed, "n": 0, "pts": pts, "pos": pos, "box": Rect2()}
	pts.append(nd[0][0])
	pos.append(0.0)
	var k := 0.75 / flat
	for i in n:
		var a: Array = nd[i]
		var b: Array = nd[(i + 1) % nd.size()]
		var p0: Vector2 = a[0]
		var p3: Vector2 = b[0]
		if a[2] != Vector2.ZERO or b[1] != Vector2.ZERO:
			var p1: Vector2 = p0 + a[2]
			var p2: Vector2 = p3 + b[1]
			var bend := maxf((p2 - p1 * 2.0 + p0).length(), (p1 - p2 * 2.0 + p3).length())
			var cuts := clampi(ceili(sqrt(k * bend)), 1, MAX_CUTS)
			for j in range(1, cuts):
				var t := float(j) / cuts
				pts.append(p0.bezier_interpolate(p1, p2, p3, t))
				pos.append(i + t)
		pts.append(p3)
		pos.append(i + 1.0)
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	return {"nodes": nd, "closed": closed, "n": n, "pts": pts, "pos": pos, "box": Rect2(lo, hi - lo)}

## Hebra de una polilínea (trazos de pincel).
static func strand_of_points(points: PackedVector2Array, closed: bool) -> Dictionary:
	var nodes: Array = []
	for p in points:
		nodes.append([p, Vector2.ZERO, Vector2.ZERO])
	return strand(nodes, closed)

static func nodes_of(c: Curve2D, xf: Transform2D = Transform2D.IDENTITY) -> Array:
	var out: Array = []
	for i in c.point_count:
		out.append([xf * c.get_point_position(i), xf.basis_xform(c.get_point_in(i)), xf.basis_xform(c.get_point_out(i))])
	return out

static func curve_of(nodes: Array, xf: Transform2D = Transform2D.IDENTITY) -> Curve2D:
	var c := Curve2D.new()
	for nd in nodes:
		c.add_point(xf * (nd[0] as Vector2), xf.basis_xform(nd[1]), xf.basis_xform(nd[2]))
	return c

static func is_line(st: Dictionary, i: int) -> bool:
	var nd: Array = st["nodes"]
	return nd[i][2] == Vector2.ZERO and nd[(i + 1) % nd.size()][1] == Vector2.ZERO

## Los cuatro puntos de control del tramo `i` (una recta, repartidos: t uniforme).
static func ctrl(st: Dictionary, i: int) -> PackedVector2Array:
	var nd: Array = st["nodes"]
	var a: Array = nd[i]
	var b: Array = nd[(i + 1) % nd.size()]
	var p0: Vector2 = a[0]
	var p3: Vector2 = b[0]
	if a[2] == Vector2.ZERO and b[1] == Vector2.ZERO:
		return PackedVector2Array([p0, p0.lerp(p3, 1.0 / 3.0), p0.lerp(p3, 2.0 / 3.0), p3])
	return PackedVector2Array([p0, p0 + a[2], p3 + b[1], p3])

## Sitio → [tramo, t] (en un cerrado, da la vuelta).
static func split_pos(st: Dictionary, s: float) -> Array:
	var n: int = st["n"]
	if st["closed"]:
		s = fposmod(s, float(n))
	var i := clampi(floori(s), 0, n - 1)
	return [i, clampf(s - i, 0.0, 1.0)]

static func at(st: Dictionary, s: float) -> Vector2:
	var it := split_pos(st, s)
	var c := ctrl(st, it[0])
	return c[0].bezier_interpolate(c[1], c[2], c[3], it[1])

## Dirección en `s` (sale de los tiradores; si son nulos, de la cuerda).
static func dir_at(st: Dictionary, s: float) -> Vector2:
	var it := split_pos(st, s)
	return dir_of(ctrl(st, it[0]), it[1])

static func dir_of(c: PackedVector2Array, t: float) -> Vector2:
	var d := c[0].bezier_derivative(c[1], c[2], c[3], t)
	if d.length_squared() < 1e-10:
		var e := 0.001 if t < 0.5 else -0.001
		d = (c[0].bezier_interpolate(c[1], c[2], c[3], t + e) - c[0].bezier_interpolate(c[1], c[2], c[3], t)) * signf(e)
	return d.normalized() if d.length_squared() > 1e-20 else (c[3] - c[0]).normalized()

## Largo entre dos sitios (toda la hebra si no se dan). En un cerrado, s1 puede
## pasar del final: da la vuelta.
static func length(st: Dictionary, s0: float = 0.0, s1: float = -1.0) -> float:
	var n: float = st["n"]
	if s1 < 0.0:
		s1 = n
	if s1 > n and st["closed"]:
		return length(st, s0, n) + length(st, 0.0, s1 - n) if s0 < n else length(st, s0 - n, s1 - n)
	var pts: PackedVector2Array = st["pts"]
	var pos: PackedFloat64Array = st["pos"]
	var i := maxi(pos.bsearch(s0, false) - 1, 0)
	var acc := 0.0
	var prev := at(st, s0) if s0 > 0.0 else pts[0]
	i += 1
	while i < pts.size() and pos[i] < s1:
		if pos[i] > s0:
			acc += prev.distance_to(pts[i])
			prev = pts[i]
		i += 1
	return acc + prev.distance_to(at(st, s1) if s1 < n else pts[pts.size() - 1])

# ── partir (De Casteljau: la forma no cambia) ────────────────────────────────
## Trozo [ta, tb] de una cúbica.
static func sub_cubic(c: PackedVector2Array, ta: float, tb: float) -> PackedVector2Array:
	var r := c
	if tb < 1.0:
		var a := r[0].lerp(r[1], tb)
		var b := r[1].lerp(r[2], tb)
		var d := r[2].lerp(r[3], tb)
		var ab := a.lerp(b, tb)
		r = PackedVector2Array([r[0], a, ab, ab.lerp(b.lerp(d, tb), tb)])
	if ta > 0.0:
		var t := ta / tb
		var a2 := r[0].lerp(r[1], t)
		var b2 := r[1].lerp(r[2], t)
		var d2 := r[2].lerp(r[3], t)
		var bd := b2.lerp(d2, t)
		r = PackedVector2Array([a2.lerp(b2, t).lerp(bd, t), bd, d2, r[3]])
	return r

## Nodos del trozo [s0, s1] de la hebra. En un cerrado, s1 <= s0 da la vuelta.
static func piece(st: Dictionary, s0: float, s1: float) -> Array:
	var n: int = st["n"]
	if st["closed"] and s1 <= s0 + 1e-9:
		s1 += n
	var out: Array = []
	var i0 := floori(s0)
	var i1 := floori(s1)
	var t1 := s1 - i1
	if t1 < 1e-7:
		i1 -= 1
		t1 = 1.0
	for i in range(i0, i1 + 1):
		var ta := s0 - i0 if i == i0 else 0.0
		var tb := t1 if i == i1 else 1.0
		if tb - ta < 1e-7:
			continue
		var k := i % n
		var c := ctrl(st, k)
		var line := is_line(st, k)
		if ta > 0.0 or tb < 1.0:
			c = sub_cubic(c, ta, tb)
		if out.is_empty():
			out.append([c[0], Vector2.ZERO, Vector2.ZERO])
		if not line:
			out[out.size() - 1][2] = c[1] - c[0]
		out.append([c[3], Vector2.ZERO if line else c[2] - c[3], Vector2.ZERO])
	return out

# ── cruces ───────────────────────────────────────────────────────────────────
## Cruces de `a` con `b` (o de `a` consigo misma si son la misma hebra), por
## orden en `a`: [{s, u, p, kind}…] con s en `a` y u en `b`.
## kind: "cross" pasa al otro lado · "end" acaba justo ahí · "touch" solo roza
## (sin `kinds`, no se mira: más rápido con miles de cruces).
static func find(a: Dictionary, b: Dictionary, kinds: bool = true) -> Array:
	var own := is_same(a, b)
	if int(a["n"]) < 1 or int(b["n"]) < 1:
		return []
	if not own and not (a["box"] as Rect2).grow(NEAR).intersects((b["box"] as Rect2).grow(NEAR)):
		return []
	var hits: Array = []
	var seen := {}
	for pr in _pairs(a, b, own):
		var h := _refine(a, b, pr)
		if h.is_empty():
			continue
		if own and _apart(a, h["s"], h["u"]) < SAME:
			continue
		if own and h["s"] > h["u"]:
			var s: float = h["s"]
			h["s"] = h["u"]
			h["u"] = s
		if not _known(seen, h, a, b):
			hits.append(h)
	for h in hits:
		h["kind"] = _kind(a, b, h, hits) if kinds else "cross"
	if own:   # cada cruce propio corta en dos sitios
		for h in hits.duplicate():
			hits.append({"s": h["u"], "u": h["s"], "p": h["p"], "kind": h["kind"]})
	hits.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["s"] < y["s"])
	return hits

## Distancia entre dos sitios de una hebra (en un cerrado, por el lado corto).
static func _apart(st: Dictionary, s0: float, s1: float) -> float:
	var d := absf(s0 - s1)
	return minf(d, st["n"] - d) if st["closed"] else d

## ¿Ya estaba? Se guarda en casillas de lado SAME para no mirarlos todos.
static func _known(seen: Dictionary, h: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	var i := floori(h["s"] / SAME)
	var j := floori(h["u"] / SAME)
	var ni := floori(a["n"] / SAME)
	var nj := floori(b["n"] / SAME)
	for di in range(-1, 2):
		for dj in range(-1, 2):
			var k := Vector2i(posmod(i + di, ni) if a["closed"] else i + di, posmod(j + dj, nj) if b["closed"] else j + dj)
			for o in seen.get(k, []):
				if _apart(a, o["s"], h["s"]) < SAME and _apart(b, o["u"], h["u"]) < SAME \
						and (o["p"] as Vector2).distance_to(h["p"]) < NEAR:
					return true
	var key := Vector2i(posmod(i, ni) if a["closed"] else i, posmod(j, nj) if b["closed"] else j)
	if not seen.has(key):
		seen[key] = []
	seen[key].append(h)
	return false

## Pares de cuerdas que se cortan: [cuerda de a, fracción, cuerda de b, fracción].
static func _pairs(a: Dictionary, b: Dictionary, own: bool) -> Array:
	var pa: PackedVector2Array = a["pts"]
	var pb: PackedVector2Array = b["pts"]
	var na := pa.size() - 1
	var out: Array = []
	var bx: Rect2 = (a["box"] as Rect2).grow(NEAR)
	var use_grid := na >= GRID_FROM
	var grid: Dictionary = _grid(a) if use_grid else {}
	var cell: float = a.get("cell", 1.0)
	for j in pb.size() - 1:
		var r := pb[j]
		var d2 := pb[j + 1] - r
		var lo := r.min(pb[j + 1])
		var hi := r.max(pb[j + 1])
		if hi.x < bx.position.x or hi.y < bx.position.y or lo.x > bx.end.x or lo.y > bx.end.y:
			continue
		var cand: PackedInt32Array
		if use_grid:
			cand = _cells_near(grid, cell, a["box"], r, pb[j + 1])
		else:
			cand = PackedInt32Array(range(na))
		var last := -1
		if use_grid:
			cand.sort()
		for i in cand:
			if i == last:
				continue
			last = i
			if own and (i >= j - 1 or (a["closed"] and i == 0 and j == na - 1)):
				continue
			var p := pa[i]
			var d1 := pa[i + 1] - p
			var den := d1.cross(d2)
			if absf(den) <= 1e-9 * (d1.length() * d2.length() + 1e-9) or den == 0.0:
				continue
			var t := (r - p).cross(d2) / den
			var u := (r - p).cross(d1) / den
			if t >= -0.001 and t <= 1.001 and u >= -0.001 and u <= 1.001:
				out.append([i, clampf(t, 0.0, 1.0), j, clampf(u, 0.0, 1.0)])
	return out

static func _grid(st: Dictionary) -> Dictionary:
	if st.has("grid"):
		return st["grid"]
	var pts: PackedVector2Array = st["pts"]
	var box: Rect2 = st["box"]
	var side := maxf(maxf(box.size.x, box.size.y), 0.001)
	var cell := side / clampf(sqrt(float(pts.size())) * 1.5, 4.0, 96.0)
	var g := {}
	st["cell"] = cell
	for i in pts.size() - 1:
		for c in _cells(cell, box, pts[i], pts[i + 1]):
			if not g.has(c):
				g[c] = PackedInt32Array()
			g[c].append(i)
	st["grid"] = g
	return g

## Celdas que pisa la cuerda p–q (columna a columna, sin salirse de la caja).
static func _cells(cell: float, box: Rect2, p: Vector2, q: Vector2) -> Array:
	var out: Array = []
	var pad := 0.01
	var o := box.position
	var a := p if p.x <= q.x else q
	var b := q if p.x <= q.x else p
	var c0 := maxi(floori((a.x - pad - o.x) / cell), 0)
	var c1 := mini(floori((b.x + pad - o.x) / cell), floori((box.size.x + pad) / cell))
	var rows := floori((box.size.y + pad) / cell)
	var dx := b.x - a.x
	for c in range(c0, c1 + 1):
		var y0 := a.y
		var y1 := b.y
		if dx > 1e-6:
			y0 = lerpf(a.y, b.y, clampf((o.x + c * cell - a.x) / dx, 0.0, 1.0))
			y1 = lerpf(a.y, b.y, clampf((o.x + (c + 1) * cell - a.x) / dx, 0.0, 1.0))
		var r0 := maxi(floori((minf(y0, y1) - pad - o.y) / cell), 0)
		var r1 := mini(floori((maxf(y0, y1) + pad - o.y) / cell), rows)
		for r in range(r0, r1 + 1):
			out.append(c * 65536 + r)
	return out

static func _cells_near(grid: Dictionary, cell: float, box: Rect2, p: Vector2, q: Vector2) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in _cells(cell, box, p, q):
		if grid.has(c):
			out.append_array(grid[c])
	return out

## Afina un cruce de cuerdas sobre las cúbicas (Newton en dos variables, en
## doble precisión). {} si las curvas no llegan a tocarse ahí.
static func _refine(a: Dictionary, b: Dictionary, pr: Array) -> Dictionary:
	var pos_a: PackedFloat64Array = a["pos"]
	var pos_b: PackedFloat64Array = b["pos"]
	var sa := lerpf(pos_a[pr[0]], pos_a[pr[0] + 1], pr[1])
	var sb := lerpf(pos_b[pr[2]], pos_b[pr[2] + 1], pr[3])
	var ia := mini(floori(pos_a[pr[0]] + 1e-9), int(a["n"]) - 1)
	var ib := mini(floori(pos_b[pr[2]] + 1e-9), int(b["n"]) - 1)
	var t := sa - ia
	var u := sb - ib
	var ca := ctrl(a, ia)
	if is_line(a, ia) and is_line(b, ib):
		return {"s": sa, "u": sb, "p": ca[0].lerp(ca[3], t)}
	var cb := ctrl(b, ib)
	var ka := _poly(ca)
	var kb := _poly(cb)
	var bt := t
	var bu := u
	var best := INF
	for _i in 10:
		var fx: float = ((ka[0] * t + ka[1]) * t + ka[2]) * t - (((kb[0] * u + kb[1]) * u + kb[2]) * u) + (ka[3] - kb[3])
		var fy: float = ((ka[4] * t + ka[5]) * t + ka[6]) * t - (((kb[4] * u + kb[5]) * u + kb[6]) * u) + (ka[7] - kb[7])
		var e := fx * fx + fy * fy
		if e < best:
			best = e
			bt = t
			bu = u
		if e < 1e-12:
			break
		var ax: float = (3.0 * ka[0] * t + 2.0 * ka[1]) * t + ka[2]
		var ay: float = (3.0 * ka[4] * t + 2.0 * ka[5]) * t + ka[6]
		var bx: float = (3.0 * kb[0] * u + 2.0 * kb[1]) * u + kb[2]
		var by: float = (3.0 * kb[4] * u + 2.0 * kb[5]) * u + kb[6]
		var det := ax * -by + bx * ay
		if absf(det) < 1e-12:
			break
		t = clampf(t - (fx * -by + bx * fy) / det, 0.0, 1.0)
		u = clampf(u - (ax * fy - ay * fx) / det, 0.0, 1.0)
	if best > NEAR * NEAR:
		return {}
	return {"s": ia + bt, "u": ib + bu, "p": ca[0].bezier_interpolate(ca[1], ca[2], ca[3], bt)}

## Coeficientes de la cúbica (x y luego y): at³ + bt² + ct + d.
static func _poly(c: PackedVector2Array) -> PackedFloat64Array:
	var o := PackedFloat64Array()
	for k in 2:
		var p0: float = c[0][k]
		var p1: float = c[1][k]
		var p2: float = c[2][k]
		var p3: float = c[3][k]
		o.append_array([p3 - 3.0 * p2 + 3.0 * p1 - p0, 3.0 * (p2 - 2.0 * p1 + p0), 3.0 * (p1 - p0), p0])
	return o

## Punto a `dist` de `s` siguiendo la hebra (dist < 0: hacia atrás); INF si se acaba.
static func walk(st: Dictionary, s: float, dist: float) -> Vector2:
	var n: int = st["n"]
	var fwd := dist > 0.0
	var left := absf(dist)
	for _k in n + 1:
		if not st["closed"] and ((fwd and s >= n - 1e-9) or (not fwd and s <= 1e-9)):
			return Vector2.INF
		if st["closed"]:
			s = fposmod(s, float(n))
			if not fwd and s < 1e-9:
				s = n
		var i := floori(s) if fwd else ceili(s) - 1
		i = clampi(i, 0, n - 1)
		var t := s - i
		var c := ctrl(st, i)
		var goal := c[3] if fwd else c[0]
		var here := c[0].bezier_interpolate(c[1], c[2], c[3], t)
		if here.distance_to(goal) <= left:
			left -= here.distance_to(goal)
			s = i + (1.0 if fwd else 0.0)
			if left < 1e-9:
				return goal
			continue
		# dentro de este tramo: t a la distancia pedida, por bisección
		var lo := t
		var hi := 1.0 if fwd else 0.0
		for _b in 24:
			var m := (lo + hi) * 0.5
			if here.distance_to(c[0].bezier_interpolate(c[1], c[2], c[3], m)) < left:
				lo = m
			else:
				hi = m
		return c[0].bezier_interpolate(c[1], c[2], c[3], hi)
	return Vector2.INF

## ¿Pasa al otro lado, acaba ahí o solo roza? Se mira por dónde entra y sale
## cada una de un círculo pequeño alrededor del punto.
static func _kind(a: Dictionary, b: Dictionary, h: Dictionary, hits: Array) -> String:
	var p: Vector2 = h["p"]
	var side := maxf((a["box"] as Rect2).size.length(), (b["box"] as Rect2).size.length())
	var r := clampf(side * 0.004, 0.02, 1.0)
	if hits.size() > 400:
		r = 0.02
	for o in hits if hits.size() <= 400 else []:
		if not is_same(o, h):
			var d := (o["p"] as Vector2).distance_to(p)
			if d > 1e-4:
				r = minf(r, d * 0.4)
	var a1 := walk(a, h["s"], r)
	var a0 := walk(a, h["s"], -r)
	var b1 := walk(b, h["u"], r)
	var b0 := walk(b, h["u"], -r)
	if a1 == Vector2.INF or a0 == Vector2.INF or b1 == Vector2.INF or b0 == Vector2.INF:
		return "end"
	var base := (a1 - p).angle()
	var m := fposmod((a0 - p).angle() - base, TAU)
	var x1 := fposmod((b1 - p).angle() - base, TAU)
	var x0 := fposmod((b0 - p).angle() - base, TAU)
	for x in [x1, x0]:   # van juntas: no hay forma de decir que se cruzan
		if minf(absf(angle_difference(x, 0.0)), absf(angle_difference(x, m))) < 0.001:
			return "touch"
	return "cross" if (x1 < m) != (x0 < m) else "touch"

# ── punto más cercano ────────────────────────────────────────────────────────
## {s, p, d}: el punto de la hebra más cercano a `q`.
static func closest(st: Dictionary, q: Vector2) -> Dictionary:
	var pts: PackedVector2Array = st["pts"]
	var pos: PackedFloat64Array = st["pos"]
	var best := INF
	var bi := -1
	var bp := Vector2.ZERO
	for i in pts.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(q, pts[i], pts[i + 1])
		var d := c.distance_squared_to(q)
		if d < best:
			best = d
			bi = i
			bp = c
	if bi < 0:
		return {"s": 0.0, "p": Vector2.INF, "d": INF}
	var len_c := pts[bi].distance_to(pts[bi + 1])
	var f := pts[bi].distance_to(bp) / len_c if len_c > 1e-9 else 0.0
	var s := lerpf(pos[bi], pos[bi + 1], f)
	var i := mini(floori(pos[bi] + 1e-9), int(st["n"]) - 1)
	if is_line(st, i):
		return {"s": s, "p": bp, "d": sqrt(best)}
	var cb := ctrl(st, i)
	var w := pos[bi + 1] - pos[bi]
	var lo := maxf(s - i - w, 0.0)
	var hi := minf(s - i + w, 1.0)
	for _k in 26:
		var m1 := lerpf(lo, hi, 0.382)
		var m2 := lerpf(lo, hi, 0.618)
		if cb[0].bezier_interpolate(cb[1], cb[2], cb[3], m1).distance_squared_to(q) \
				< cb[0].bezier_interpolate(cb[1], cb[2], cb[3], m2).distance_squared_to(q):
			hi = m2
		else:
			lo = m1
	var t := (lo + hi) * 0.5
	var p := cb[0].bezier_interpolate(cb[1], cb[2], cb[3], t)
	return {"s": i + t, "p": p, "d": p.distance_to(q)}
