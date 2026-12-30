# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_simplify.gd
# SIMPLIFICAR UN TRAZADO: menos nodos con la misma forma, sin pasarse nunca de
# la tolerancia.
#   1. Se buscan las ESQUINAS (giro real, no el temblor de un trazo a mano) y
#      los tramos rectos: son fijos.
#   2. Entre dos fijos, dos caminos y se queda el de menos nodos:
#      · quitar nodos de uno en uno, el que menos se nota primero (los que
#        quedan no se mueven);
#      · volver a ajustar la curva entera (curve_fit.gd, Schneider).
#   3. Se mide la separación con el original; si se pasa, se aprieta el ajuste.
# `points_to_curve` hace lo mismo con un contorno de puntos (lo usa el
# desplazamiento para dar pocos nodos).
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Fit = preload("res://script_gdscript/shapes/curve_fit.gd")

## Modos del panel: tolerancia (documento) para un trazado de 500 px y ángulo
## desde el que un giro es una esquina.
const MODES := {
	"light": {"tol": 0.25, "corner": 20.0},
	"balanced": {"tol": 1.4, "corner": 35.0},
	"strong": {"tol": 3.5, "corner": 55.0},
}
const GREEDY_MAX := 260     # nodos entre dos fijos: con más, solo el ajuste
const SAMPLES_MAX := 1500   # puntos por tramo entre fijos

## Tolerancia de un modo para un trazado de `size` px (los pequeños, menos).
static func tolerance_for(mode: String, size: float) -> float:
	return snappedf(float(MODES[mode]["tol"]) * clampf(size / 500.0, 0.05, 3.0), 0.01)

## Curva simplificada. opts: corner (grados), keep_corners.
## {"curve", "before", "after", "error"}: si no se gana nada, la misma curva.
static func simplify(c: Curve2D, closed: bool, tol: float, opts: Dictionary = {}) -> Dictionary:
	if c == null or c.point_count < 3:
		return {"curve": c, "before": c.point_count if c else 0, "after": c.point_count if c else 0, "error": 0.0}
	var st := X.strand(X.nodes_of(c), closed, clampf(tol * 0.1, 0.005, 0.05))
	var nd: Array = st["nodes"]
	var fixed := corners(st, tol, float(opts.get("corner", 35.0)) if opts.get("keep_corners", true) else 170.0)
	var parts: Array = []
	if fixed.is_empty():   # cerrado y liso: un solo lazo
		parts.append(_loop(st, tol))
	else:
		var m := fixed.size()
		for k in (m if closed else m - 1):
			var a: int = fixed[k]
			var b: int = fixed[(k + 1) % m]
			if closed and b <= a:
				b += nd.size()
			parts.append(_run(st, a, b, tol))
	var out: Array = []
	for p in parts:
		if out.is_empty():
			out.append_array(p)
		else:
			out[out.size() - 1][2] = p[0][2]
			out.append_array(p.slice(1))
	if closed and out.size() > 1:
		var last: Array = out.pop_back()
		out[0][1] = last[1]
	if out.size() >= nd.size() or out.size() < 2:
		return {"curve": c, "before": nd.size(), "after": nd.size(), "error": 0.0}
	return {"curve": X.curve_of(out), "before": nd.size(), "after": out.size(), "error": deviation(st, X.strand(out, closed))}

## Versión rápida, solo con el ajuste: para miles de trazados de una vez (una
## foto vectorizada). Sin medir la separación ni proteger rectas.
static func quick(c: Curve2D, closed: bool, tol: float) -> Curve2D:
	if c == null or c.point_count < 3:
		return c
	# Muestreo UNIFORME y fino (≤ tolerancia): el adaptativo deja pocos puntos
	# en los arcos y el ajuste los unía con rectas (curvas aplanadas).
	var dense := c.duplicate() as Curve2D
	if closed and not dense.get_point_position(0).is_equal_approx(dense.get_point_position(dense.point_count - 1)):
		dense.add_point(dense.get_point_position(0), dense.get_point_in(0), Vector2.ZERO)
	dense.bake_interval = clampf(tol, 0.5, 2.0)
	var pts := dense.get_baked_points()
	if pts.size() < 4:
		return c
	var out := Fit.fit_closed(pts, maxf(0.05, tol)) if closed else Fit.fit(pts, maxf(0.05, tol))
	if out == null or out.point_count < 2 or out.point_count >= c.point_count:
		return c
	var last := out.point_count - 1
	if closed and last > 1 and out.get_point_position(0).distance_to(out.get_point_position(last)) < 0.01:
		out.set_point_in(0, out.get_point_in(last))   # el cierre lo pone el trazado
		out.remove_point(last)
	return out

## Nodos que no se tocan: extremos, esquinas y límites de los tramos rectos.
static func corners(st: Dictionary, tol: float, angle: float) -> PackedInt32Array:
	var nd: Array = st["nodes"]
	var m := nd.size()
	var out := PackedInt32Array()
	var lim := deg_to_rad(angle)
	var span := maxf(tol * 3.0, 0.5)
	for i in m:
		if not st["closed"] and (i == 0 or i == m - 1):
			out.append(i)
			continue
		var before := X.dir_at(st, i - 0.0001 if i > 0 else st["n"] - 0.0001)
		var after := X.dir_at(st, float(i))
		var turn := absf(before.angle_to(after))
		if turn < deg_to_rad(4.0):
			continue
		# un giro que se deshace enseguida es temblor: se mira algo más lejos
		var p: Vector2 = nd[i][0]
		var side := minf(X.length(st, i - 1.0 if i > 0 else st["n"] - 1.0, float(i) if i > 0 else float(st["n"])), X.length(st, i, i + 1.0))
		var reach := maxf(span, minf(side, span * 4.0))
		var a := X.walk(st, i, -reach)
		var b := X.walk(st, i, reach)
		if a == Vector2.INF:
			a = nd[0][0]
		if b == Vector2.INF:
			b = nd[m - 1][0]
		var wide := absf((p - a).angle_to(b - p))
		if side >= span and turn >= lim or wide >= maxf(lim, deg_to_rad(28.0)) and turn >= lim * 0.5:
			out.append(i)
	# de varias seguidas en menos de `span` (una esquina muestreada), la peor
	var clean := PackedInt32Array()
	for i in out:
		if not clean.is_empty():
			var prev := clean[clean.size() - 1]
			var ends: bool = not st["closed"] and (prev == 0 or i == m - 1)
			if not ends and X.length(st, prev, i) < span and i - prev <= 4:
				if _turn(st, i) > _turn(st, prev):
					clean[clean.size() - 1] = i
				continue
		clean.append(i)
	return clean

static func _turn(st: Dictionary, i: int) -> float:
	return absf(X.dir_at(st, i - 0.0001 if i > 0 else st["n"] - 0.0001).angle_to(X.dir_at(st, float(i))))

## Puntos repartidos por igual de `a` a `b` (índices de nodo) para ajustar.
static func _samples(st: Dictionary, a: int, b: int, tol: float) -> PackedVector2Array:
	var n: int = st["n"]
	var total := 0.0
	var lens := PackedFloat32Array()
	for i in range(a, b):
		var l := X.length(st, i % n, i % n + 1.0)
		lens.append(l)
		total += l
	var step := maxf(clampf(tol, 0.25, 2.0), total / SAMPLES_MAX)
	var out := PackedVector2Array([st["nodes"][a % (st["nodes"] as Array).size()][0]])
	for i in range(a, b):
		var c := X.ctrl(st, i % n)
		var k := clampi(ceili(lens[i - a] / step), 1, 64)
		for j in range(1, k + 1):
			out.append(c[3] if j == k else c[0].bezier_interpolate(c[1], c[2], c[3], float(j) / k))
	return out

## De un nodo fijo a otro.
static func _run(st: Dictionary, a: int, b: int, tol: float) -> Array:
	var nd: Array = st["nodes"]
	var m := nd.size()
	var keep: Array = []
	for i in range(a, b + 1):
		keep.append((nd[i % m] as Array).duplicate())
	keep[0][1] = Vector2.ZERO
	keep[keep.size() - 1][2] = Vector2.ZERO
	if keep.size() == 2:
		return keep
	# ¿es una recta con nodos de sobra?
	var p0: Vector2 = keep[0][0]
	var p1: Vector2 = keep[keep.size() - 1][0]
	var pts := _samples(st, a, b, tol)
	if p0.distance_to(p1) > tol and _straight(pts, p0, p1, tol * 0.5):
		return [[p0, Vector2.ZERO, Vector2.ZERO], [p1, Vector2.ZERO, Vector2.ZERO]]
	var best := keep
	if keep.size() <= GREEDY_MAX:
		best = _thin(keep, tol)
	if best.size() > 3:
		var err := tol
		for _try in 3:
			var f := _tidy(X.nodes_of(Fit.fit(pts, err)), pts, tol)
			if f.size() < 2 or f.size() >= best.size():
				break
			if _gap(pts, f) <= tol * 1.15:
				best = f
				break
			err *= 0.6
	best[0][0] = p0
	best[best.size() - 1][0] = p1
	return best

## El ajuste parte la curva por donde más se separa y deja nodos muy juntos:
## se quitan los que sobran, midiendo siempre contra la forma de partida.
static func _tidy(f: Array, pts: PackedVector2Array, tol: float) -> Array:
	if f.size() < 3 or f.size() > GREEDY_MAX:
		return f
	var seg: Array = []
	var at := 0
	for i in range(1, f.size()):
		var to := pts.size() - 1
		if i < f.size() - 1:
			to = at + 1
			while to < pts.size() and pts[to].distance_squared_to(f[i][0]) > 1e-4:
				to += 1
			if to >= pts.size():
				return f
		var run := pts.slice(at, to + 1)
		if run.size() < 2:
			return f
		seg.append(_fewer(run, Fit._chord_params(run, 0, run.size() - 1)))
		at = to
	return _thin(f, tol, seg)

static func _straight(pts: PackedVector2Array, a: Vector2, b: Vector2, tol: float) -> bool:
	for p in pts:
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) > tol:
			return false
	return true

## Lazo cerrado sin esquinas.
static func _loop(st: Dictionary, tol: float) -> Array:
	var nd: Array = st["nodes"]
	var m := nd.size()
	var pts := _samples(st, 0, m, tol)
	var best: Array = []
	var err := tol
	for _try in 3:
		var f := _tidy(X.nodes_of(Fit.fit_closed(pts, err)), pts, tol)
		if f.size() >= 3 and _gap(pts, f) <= tol * 1.15:
			best = f
			break
		err *= 0.6
	if m <= GREEDY_MAX:
		var ring: Array = nd.duplicate(true)
		ring.append(ring[0].duplicate())
		var th := _thin(ring, tol)
		if best.is_empty() or th.size() <= best.size():
			best = th
	if best.is_empty():
		best = nd.duplicate(true)
		best.append(best[0].duplicate())
	return best

## Quita nodos interiores de uno en uno mientras una sola curva siga pasando
## por donde pasaban las dos (el que menos error deja, primero).
static func _thin(nodes: Array, tol: float, samples: Array = []) -> Array:
	var nd: Array = nodes.duplicate(true)
	# de cada tramo se guardan las muestras ORIGINALES que representa, con su t
	var seg: Array = samples
	var u9 := PackedFloat32Array()
	for k in 9:
		u9.append(k / 8.0)
	for i in (nd.size() - 1 if seg.is_empty() else 0):
		var s := PackedVector2Array()
		for u in u9:
			s.append(_pt(nd[i], nd[i + 1], u))
		seg.append([s, u9])
	var cost: Array = []
	for i in range(1, nd.size() - 1):
		cost.append(_try_drop(nd, seg, i, tol))
	while not cost.is_empty():
		var bi := -1
		var be := tol
		for i in cost.size():
			if cost[i][0] < be:
				be = cost[i][0]
				bi = i
		if bi < 0:
			break
		var i := bi + 1
		var c: Array = cost[bi][1]
		nd[i - 1][2] = c[1] - c[0]
		nd[i + 1][1] = c[2] - c[3]
		seg[i - 1] = _fewer(cost[bi][2], cost[bi][3])
		seg.remove_at(i)
		nd.remove_at(i)
		cost.remove_at(bi)
		if bi > 0:
			cost[bi - 1] = _try_drop(nd, seg, bi, tol)
		if bi < cost.size():
			cost[bi] = _try_drop(nd, seg, bi + 1, tol)
	return nd

## Las muestras no crecen sin fin: pasado un tope, una de cada dos.
static func _fewer(pts: PackedVector2Array, u: PackedFloat32Array) -> Array:
	if pts.size() <= 96:
		return [pts, u]
	var p2 := PackedVector2Array()
	var u2 := PackedFloat32Array()
	for k in range(0, pts.size() - 1, 2):
		p2.append(pts[k])
		u2.append(u[k])
	p2.append(pts[pts.size() - 1])
	u2.append(1.0)
	return [p2, u2]

static func _pt(a: Array, b: Array, t: float) -> Vector2:
	return (a[0] as Vector2).bezier_interpolate(a[0] + a[2], b[0] + b[1], b[0], t)

## [error, cúbica, muestras, t de cada una] de quitar el nodo `i`.
static func _try_drop(nd: Array, seg: Array, i: int, tol: float) -> Array:
	var pts: PackedVector2Array = (seg[i - 1][0] as PackedVector2Array).duplicate()
	pts.append_array((seg[i][0] as PackedVector2Array).slice(1))
	var n := pts.size()
	var p0: Vector2 = nd[i - 1][0]
	var p3: Vector2 = nd[i + 1][0]
	var h0: Vector2 = nd[i - 1][2]
	var h3: Vector2 = nd[i + 1][1]
	var t1 := h0 if h0 != Vector2.ZERO else pts[1] - pts[0]
	var t2 := h3 if h3 != Vector2.ZERO else pts[n - 2] - pts[n - 1]
	if t1 == Vector2.ZERO or t2 == Vector2.ZERO:
		return [INF, []]
	# si el nodo salió de partir una curva, los tiradores dicen por dónde
	var li: float = (nd[i][1] as Vector2).length()
	var lo: float = (nd[i][2] as Vector2).length()
	var cut := li / (li + lo) if li > 0.0 and lo > 0.0 else 0.0
	if cut <= 0.0:
		var a := p0.distance_to(nd[i][0])
		cut = a / maxf(a + p3.distance_to(nd[i][0]), 1e-6)
	cut = clampf(cut, 0.02, 0.98)
	var u := PackedFloat32Array()
	for t in seg[i - 1][1]:
		u.append(t * cut)
	var right: PackedFloat32Array = seg[i][1]
	for k in range(1, right.size()):
		u.append(cut + (1.0 - cut) * right[k])
	var bez: Array = [p0, p0 + h0 / cut, p3 + h3 / (1.0 - cut), p3]
	var err: float = Fit._max_error(pts, 0, n - 1, bez, u)[0] if h0 != Vector2.ZERO and h3 != Vector2.ZERO else INF
	if err > tol * tol * 0.0025:
		var uu := u
		var last := INF
		for _k in 8:
			var b2: Array = Fit._generate(pts, 0, n - 1, uu, t1.normalized(), t2.normalized())
			var e2: float = Fit._max_error(pts, 0, n - 1, b2, uu)[0]
			if e2 < err:
				err = e2
				bez = b2
				u = uu
			if e2 > last * 0.98:
				break
			last = e2
			uu = Fit._reparam(pts, 0, n - 1, uu, b2)
	return [sqrt(err), bez, pts, u]

## Mayor distancia de los puntos `pts` a la curva `nodes`.
static func _gap(pts: PackedVector2Array, nodes: Array) -> float:
	return _far(pts, X.strand(nodes, false, 0.05)["pts"])

## Mayor distancia de `pts` a la polilínea `line` (las dos van seguidas: se
## busca cerca de donde se quedó la anterior).
static func _far(pts: PackedVector2Array, line: PackedVector2Array) -> float:
	var m := line.size() - 1
	if m < 1:
		return INF
	var at := 0
	var worst := 0.0
	for p in pts:
		var best := INF
		var bi := at
		var near := mini(at + 24, m)
		for i in range(maxi(at - 3, 0), near):
			var d := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_squared_to(p)
			if d < best:
				best = d
				bi = i
		if best > worst:   # puede que la ventana se haya quedado corta
			for i in m:
				var d2 := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_squared_to(p)
				if d2 < best:
					best = d2
					bi = i
		at = bi
		worst = maxf(worst, best)
	return sqrt(worst)

## Separación máxima entre dos trazados, mirada en los dos sentidos.
static func deviation(a: Dictionary, b: Dictionary) -> float:
	return maxf(_far(a["pts"], b["pts"]), _far(b["pts"], a["pts"]))

# ── de puntos a curva ────────────────────────────────────────────────────────
## Curva de un contorno de puntos MUY FINO (sacado de curvas con error ≤ 0.02):
## las cuerdas largas son rectas de verdad; lo demás se ajusta.
static func points_to_curve(points: PackedVector2Array, closed: bool, tol: float = 0.05) -> Curve2D:
	var pts := Fit._dedupe(points, 0.002)
	if closed and pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) < 0.002:
		pts.remove_at(pts.size() - 1)
	var m := pts.size()
	var c := Curve2D.new()
	if m < 3:
		for p in pts:
			c.add_point(p)
		return c
	# una cuerda es recta si una curva con esos giros se separaría de ella
	var turn := PackedFloat32Array()
	turn.resize(m)
	for i in m:
		if not closed and (i == 0 or i == m - 1):
			turn[i] = PI
			continue
		turn[i] = absf((pts[i] - pts[(i - 1 + m) % m]).angle_to(pts[(i + 1) % m] - pts[i]))
	var segs := m if closed else m - 1
	var line := PackedByteArray()
	line.resize(segs)
	for i in segs:
		var l := pts[i].distance_to(pts[(i + 1) % m])
		var bend := minf(maxf(turn[i], turn[(i + 1) % m]), 1.2)
		line[i] = 1 if l * bend / 8.0 > maxf(tol, 0.05) or l > 4.0 and bend < 0.0008 else 0
	var fixed := PackedInt32Array()
	for i in m:
		var open_end: bool = not closed and (i == 0 or i == m - 1)
		var before := line[(i - 1 + segs) % segs] if closed or i > 0 else 0
		var after := line[i] if i < segs else 0
		if open_end or before != after or (before == 1 and after == 1 and turn[i] > 0.0005) or turn[i] > 0.35:
			fixed.append(i)
	if fixed.is_empty():
		var loop := _thin(X.nodes_of(Fit.fit_closed(pts, tol)), tol)
		if loop.size() > 2:
			loop[0][1] = loop[loop.size() - 1][1]
			loop.pop_back()
		return X.curve_of(loop)
	var out: Array = []
	var k := fixed.size()
	for f in (k if closed else k - 1):
		var a := fixed[f]
		var b := fixed[(f + 1) % k]
		if closed and b <= a:
			b += m
		var part: Array
		var run := PackedVector2Array()
		for i in range(a, b + 1):
			run.append(pts[i % m])
		if b - a == 1 or line[a % segs] == 1:
			part = [[run[0], Vector2.ZERO, Vector2.ZERO], [run[run.size() - 1], Vector2.ZERO, Vector2.ZERO]]
		else:
			part = _thin(X.nodes_of(_arc_fit(run, tol)), tol)
		if out.is_empty():
			out = part
		else:
			out[out.size() - 1][2] = part[0][2]
			out.append_array(part.slice(1))
	if closed and out.size() > 1:
		var last: Array = out.pop_back()
		out[0][1] = last[1]
	return X.curve_of(out)

## Ajuste de un tramo curvo con las tangentes de sus extremos bien medidas
## (son arcos finos: la primera cuerda va medio giro atrasada).
static func _arc_fit(run: PackedVector2Array, tol: float) -> Curve2D:
	var n := run.size()
	if n < 4:
		return Fit.fit(run, tol)
	var d0 := run[1] - run[0]
	var d1 := run[n - 1] - run[n - 2]
	var t1 := d0.rotated(-0.5 * d0.angle_to(run[2] - run[1])).normalized()
	var t2 := -(d1.rotated(0.5 * (run[n - 2] - run[n - 3]).angle_to(d1))).normalized()
	var segs: Array = []
	var rng: Array = []
	Fit._fit_cubic(run, 0, n - 1, t1, t2, tol, segs, rng)
	Fit._merge(run, segs, rng, tol)
	var nodes: Array = [[segs[0][0], Vector2.ZERO, segs[0][1] - segs[0][0]]]
	for i in segs.size():
		var s: Array = segs[i]
		nodes.append([s[3], s[2] - s[3], segs[i + 1][1] - segs[i + 1][0] if i + 1 < segs.size() else Vector2.ZERO])
	return X.curve_of(nodes)
