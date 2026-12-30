# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_smooth.gd
# SUAVIZAR UN TRAZADO: quita el temblor y deja una curva limpia con pocos
# nodos. (Simplificar respeta la forma, también los temblores; esto la alisa.)
#   1. La línea se reparte en puntos a la misma distancia. El temblor la hace
#      más larga de lo que es (y el filtro se quedaría corto): se alisa un poco
#      y se vuelve a repartir hasta que deja de menguar.
#   2. Se buscan las ESQUINAS de verdad: un giro que es igual de grande mirado
#      de cerca y de lejos (el de una curva mengua al acercarse; el del
#      temblor se anula al promediar). Son fijas, como los extremos.
#   3. Entre dos fijos, filtro gaussiano aplicado dos veces (2G − G²): borra
#      las ondas cortas sin encoger las curvas grandes.
#   4. Se ajustan curvas Bézier a lo que queda (path_simplify.gd).
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const S = preload("res://script_gdscript/shapes/paths/path_simplify.gd")
const Fit = preload("res://script_gdscript/shapes/curve_fit.gd")

## Modos del panel: suavizado en tanto por ciento.
const MODES := {"little": 25.0, "medium": 50.0, "much": 80.0}
const REACH := 0.07        # al 100 %, parte del tamaño que abarca el filtro
const MAX_POINTS := 1600   # puntos con los que se trabaja
const LOOK := 0.09         # parte del tamaño con que se mira si hay esquina
const CORNER := 50.0       # grados

## Curva suavizada. amount: 1-100. opts: corner (grados), keep_corners.
## {"curve", "before", "after", "error"}: si ya era lisa, la misma curva.
static func smooth(c: Curve2D, closed: bool, amount: float, opts: Dictionary = {}) -> Dictionary:
	var same := {"curve": c, "before": c.point_count if c else 0, "after": c.point_count if c else 0, "error": 0.0}
	if c == null or c.point_count < 3 or amount <= 0.0:
		return same
	return _work(X.strand(X.nodes_of(c), closed, 0.05), amount, opts, same)

## Lo mismo para una línea de puntos (trazo de pincel). "curve" es null si no
## hay nada que suavizar.
static func smooth_points(points: PackedVector2Array, closed: bool, amount: float, opts: Dictionary = {}) -> Dictionary:
	var pts := Fit._dedupe(points, 0.001)
	if closed and pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) < 0.001:
		pts.remove_at(pts.size() - 1)
	var same := {"curve": null, "before": points.size(), "after": points.size(), "error": 0.0}
	if pts.size() < 3 or amount <= 0.0:
		return same
	return _work(X.strand_of_points(pts, closed), amount, opts, same)

static func _work(st: Dictionary, amount: float, opts: Dictionary, same: Dictionary) -> Dictionary:
	var closed: bool = st["closed"]
	var line: PackedVector2Array = (st["pts"] as PackedVector2Array).duplicate()
	if closed and not line[0].is_equal_approx(line[line.size() - 1]):
		line.append(line[0])
	var box := Rect2(line[0], Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	var size := maxf(box.size.x, box.size.y)
	if size < 0.001:
		return same
	var sigma := size * REACH * pow(clampf(amount, 0.0, 100.0) / 100.0, 1.2)
	# con muchos nodos, el filtro abarca como poco los de al lado
	var gap := _gap_of(st)
	sigma = maxf(sigma, minf(gap * (1.3 + amount * 0.012), size * REACH))
	var noise := [0.0]   # temblor quitado (px)
	var q := _settle(_even(line, sigma / 8.0), closed, sigma, noise)
	var n := q.size() - 1 if closed else q.size()   # cerrada: sin repetir el primero
	if n < 8:
		return same
	var h := _length(q) / (q.size() - 1)
	var keep: bool = opts.get("keep_corners", true)
	var fixed := PackedInt32Array()
	if keep:
		fixed = _corners(q, n, closed, sigma, h, deg_to_rad(float(opts.get("corner", CORNER))), st, maxf(size * 0.025, gap * 2.5), size * LOOK, noise[0])
	elif not closed:
		fixed = PackedInt32Array([0, n - 1])
	var runs := _filter(q, n, closed, fixed, sigma / h, noise)
	# cuanto más temblor había, menos sentido tiene ajustar al pelo
	var tol := clampf(maxf(sigma * 0.06, noise[0] * 0.7), size * 0.0004, size * 0.006)
	var out := _fit(runs, closed, fixed.is_empty(), tol)
	for _try in 3:   # un poco más de margen, si a cambio sobran bastantes nodos
		var wide := _fit(runs, closed, fixed.is_empty(), tol * 1.6)
		if wide.size() < 2 or wide.size() > out.size() * 0.78:
			break
		out = wide
		tol *= 1.6
	if out.size() < 2:
		return same
	var err := S.deviation(st, X.strand(out, closed))
	if err < tol * 1.2 and out.size() >= int(same["before"]) * 0.8:   # ya era lisa
		return same
	return {"curve": X.curve_of(out), "before": same["before"], "after": out.size(), "error": err}

static func _lens(st: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(st["n"]):
		out.append(X.length(st, i, i + 1.0))
	return out

## Distancia típica entre nodos, si son muchos (dibujo a mano o calcado).
static func _gap_of(st: Dictionary) -> float:
	if int(st["n"]) < 40:
		return 0.0
	var l := _lens(st)
	l.sort()
	@warning_ignore("integer_division")
	return l[l.size() / 2]

## Reparte y alisa un poco hasta que la línea deja de menguar.
static func _settle(q: PackedVector2Array, closed: bool, sigma: float, noise: Array) -> PackedVector2Array:
	for _k in 10:
		var l := _length(q)
		var sig := clampf(sigma * 0.25 * (q.size() - 1) / l, 1.5, 5.0)
		var g: PackedVector2Array
		if closed:
			g = _gauss(q.slice(0, q.size() - 1), sig, true)
			g.append(g[0])
		else:
			g = _gauss(q, sig, false)
		if _length(g) > l * 0.97:
			break
		noise[0] += _spread(q, g)
		q = _even(g, sigma / 8.0)
	return q

## Lo que se han movido los puntos (media cuadrática).
static func _spread(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var t := 0.0
	for i in b.size():
		t += a[i].distance_squared_to(b[i])
	return sqrt(t / maxf(b.size(), 1.0))

static func _length(pts: PackedVector2Array) -> float:
	var l := 0.0
	for i in range(1, pts.size()):
		l += pts[i].distance_to(pts[i - 1])
	return l

## Puntos a la misma distancia (≤ `step`, y no más de MAX_POINTS).
static func _even(line: PackedVector2Array, step: float) -> PackedVector2Array:
	var total := _length(line)
	var k := clampi(ceili(total / maxf(step, 1e-6)), 8, MAX_POINTS)
	var out := PackedVector2Array([line[0]])
	var gap := total / k
	var want := gap
	var run := 0.0
	for i in range(1, line.size()):
		var l := line[i].distance_to(line[i - 1])
		while l > 0.0 and run + l >= want and out.size() < k:
			out.append(line[i - 1].lerp(line[i], (want - run) / l))
			want += gap
		run += l
	out.append(line[line.size() - 1])
	return out

# ── esquinas ─────────────────────────────────────────────────────────────────
static func _corners(q: PackedVector2Array, n: int, closed: bool, sigma: float, h: float, lim: float,
		st: Dictionary, arm: float, look: float, shake: float) -> PackedInt32Array:
	# se mira a una distancia mayor que el temblor, o todo parecen esquinas
	var k := clampi(roundi(maxf(look, 12.0 * shake) / h), 6, maxi(6, floori(n / 5.0)))
	k += k % 2
	var sharp := lim * 0.8          # un nodo en pico
	lim = maxf(lim, deg_to_rad(65.0))   # a pulso, solo las claras
	# sumas acumuladas: el centro de cualquier tramo sale de una resta
	var pad := 2 * k if closed else 0
	var sum := PackedVector2Array([Vector2.ZERO])
	var org := q[0]
	for i in n + 2 * pad:
		sum.append(sum[i] + q[posmod(i - pad, n)] - org)
	var turn := PackedFloat32Array()
	turn.resize(n)
	for i in n:
		if not closed and mini(i, n - 1 - i) * 2 < k:
			continue
		var far := k if closed else mini(k, mini(i, n - 1 - i))
		far -= far % 2
		var a := absf(_turn(sum, i + pad, far))
		if a < lim:
			continue
		var near := maxi(2, floori(far / 4.0) * 2)
		if near != far and absf(_turn(sum, i + pad, near)) < a * 0.82:
			continue
		# en una curva cerrada, mirando más lejos se ve girar todavía más
		var wide := k + 2 * floori(k / 4.0)
		if closed or mini(i, n - 1 - i) >= wide:
			if absf(_turn(sum, i + pad, wide)) > a * 1.2:
				continue
		turn[i] = a
	var mark := {}
	@warning_ignore("integer_division")
	var side := k / 2
	for i in n:
		if turn[i] <= 0.0:
			continue
		var top := true
		for j in range(i - side, i + side + 1):
			var jj := posmod(j, n) if closed else j
			if jj < 0 or jj >= n or j == i:
				continue
			if turn[jj] > turn[i] or turn[jj] == turn[i] and j < i:
				top = false
				break
		if top:
			mark[i] = _tip(sum, i + pad, k if closed else mini(k, mini(i, n - 1 - i)), q[i], org, sigma)
	# Los nodos en pico de verdad (con sus dos lados largos, o sin otro pico al
	# lado): la esquina va en su sitio exacto, también en una estrella con los
	# brazos más cortos que el filtro.
	var nd: Array = st["nodes"]
	arm = maxf(arm, sigma * 0.5)
	var lens := _lens(st)
	var m := lens.size()
	for i in nd.size():
		if not closed and (i == 0 or i == nd.size() - 1) or _sharp(st, i) < sharp:
			continue
		var long := minf(lens[posmod(i - 1, m)], lens[i % m]) >= arm
		if not long and maxf(_sharp(st, posmod(i - 1, nd.size())), _sharp(st, (i + 1) % nd.size())) > deg_to_rad(20.0):
			continue
		var idx := 0
		for j in n:
			if q[j].distance_squared_to(nd[i][0]) < q[idx].distance_squared_to(nd[i][0]):
				idx = j
		var known := -1
		for j in mark:
			var d := absi(j - idx)
			if (mini(d, n - d) if closed else d) <= side:
				known = j
		if known >= 0:
			mark[known] = nd[i][0]
		elif long:
			mark[idx] = nd[i][0]
	var out := PackedInt32Array()
	for i in mark:
		out.append(i)
		q[i] = mark[i]
	out.sort()
	if not closed:
		if out.is_empty() or out[0] != 0:
			out.insert(0, 0)
		if out[out.size() - 1] != n - 1:
			out.append(n - 1)
	return out

## Giro en `i` entre los `k` puntos de antes y los de después: cada lado, la
## dirección que va del centro de su mitad cercana al de la lejana.
static func _turn(sum: PackedVector2Array, i: int, k: int) -> float:
	@warning_ignore("integer_division")
	var m := k / 2
	if m < 1:
		return 0.0
	var near_b := (sum[i + 1 + m] - sum[i + 1]) / m
	var far_b := (sum[i + 1 + 2 * m] - sum[i + 1 + m]) / m
	var near_a := (sum[i] - sum[i - m]) / m
	var far_a := (sum[i - m] - sum[i - 2 * m]) / m
	return (near_a - far_a).angle_to(far_b - near_b)

## Punta de la esquina: donde se cruzan las rectas de sus dos lados (el filtro
## la había redondeado).
static func _tip(sum: PackedVector2Array, i: int, k: int, at: Vector2, org: Vector2, sigma: float) -> Vector2:
	@warning_ignore("integer_division")
	var m := k / 2
	if m < 1:
		return at
	var near_b := (sum[i + 1 + m] - sum[i + 1]) / m
	var far_b := (sum[i + 1 + 2 * m] - sum[i + 1 + m]) / m
	var near_a := (sum[i] - sum[i - m]) / m
	var far_a := (sum[i - m] - sum[i - 2 * m]) / m
	var hit: Variant = Geometry2D.line_intersects_line(far_a, near_a - far_a, far_b, near_b - far_b)
	if hit == null or (hit + org as Vector2).distance_to(at) > sigma * 0.8:
		return at
	return hit + org

static func _sharp(st: Dictionary, i: int) -> float:
	if not st["closed"] and (i == 0 or i >= int(st["n"])):
		return PI
	return S._turn(st, i)

# ── filtro y ajuste ──────────────────────────────────────────────────────────
## Los tramos entre puntos fijos, ya alisados (uno solo si no hay ninguno).
static func _filter(q: PackedVector2Array, n: int, closed: bool, fixed: PackedInt32Array, sig: float, noise: Array) -> Array:
	if fixed.is_empty():   # cerrada y lisa: una sola vuelta
		var ring := _twice(q.slice(0, n), sig, true)
		noise[0] += _spread(q, ring)
		ring.append(ring[0])
		return [ring]
	var out: Array = []
	var m := fixed.size()
	var moved := 0.0
	for k in (m if closed else m - 1):
		var a := fixed[k]
		var b := fixed[(k + 1) % m]
		if closed and b <= a:
			b += n
		var run := PackedVector2Array()
		for i in range(a, b + 1):
			run.append(q[i % n])
		var p := _twice(run, minf(sig, run.size() / 5.0), false)
		moved += pow(_spread(run, p), 2.0) * run.size()
		out.append(p)
	noise[0] += sqrt(moved / n)
	return out

static func _fit(runs: Array, closed: bool, loop: bool, tol: float) -> Array:
	if loop:
		var f := S._tidy(X.nodes_of(Fit.fit_closed(runs[0], tol)), runs[0], tol)
		if f.size() > 2:
			f[0][1] = f[f.size() - 1][1]
			f.pop_back()
		for i in f.size():
			_level(f[i])
		return f
	var out: Array = []
	for p in runs:
		var part := _run(p, tol)
		if out.is_empty():
			out = part
		else:
			out[out.size() - 1][2] = part[0][2]
			out.append_array(part.slice(1))
	if closed and out.size() > 1:
		var last: Array = out.pop_back()
		out[0][1] = last[1]
	return out

## De un punto fijo a otro.
static func _run(p: PackedVector2Array, tol: float) -> Array:
	var a := p[0]
	var b := p[p.size() - 1]
	if p.size() < 4 or a.distance_to(b) > tol and S._straight(p, a, b, tol * 1.7):
		return [[a, Vector2.ZERO, Vector2.ZERO], [b, Vector2.ZERO, Vector2.ZERO]]
	var f := S._tidy(X.nodes_of(Fit.fit(p, tol)), p, tol)
	for i in range(1, f.size() - 1):
		_level(f[i])
	return f

## Los dos tiradores de un nodo, en línea: sin codo.
static func _level(nd: Array) -> void:
	var a: Vector2 = nd[1]
	var b: Vector2 = nd[2]
	if a == Vector2.ZERO or b == Vector2.ZERO:
		return
	var d := (b - a).normalized()
	if d != Vector2.ZERO and b.dot(d) > 0.0 and a.dot(d) < 0.0:
		nd[1] = -d * a.length()
		nd[2] = d * b.length()

## 2G − G²: el doble de lo filtrado menos lo filtrado dos veces.
static func _twice(p: PackedVector2Array, sig: float, closed: bool) -> PackedVector2Array:
	if sig < 0.4:
		return p
	var g := _gauss(p, sig, closed)
	var gg := _gauss(g, sig, closed)
	for i in g.size():
		g[i] = g[i] * 2.0 - gg[i]
	if not closed:
		g[0] = p[0]
		g[g.size() - 1] = p[p.size() - 1]
	return g

## Gaussiana de `sig` puntos. Abierta: más allá de cada extremo, la línea sigue
## girada media vuelta, y así el extremo no se mueve.
static func _gauss(p: PackedVector2Array, sig: float, closed: bool) -> PackedVector2Array:
	var n := p.size()
	var r := maxi(1, ceili(sig * 2.6))
	var w := PackedFloat32Array()
	var total := 0.0
	for k in r + 1:
		var v := exp(-0.5 * k * k / (sig * sig))
		w.append(v)
		total += v if k == 0 else 2.0 * v
	var ext := PackedVector2Array()
	ext.resize(n + 2 * r)
	for i in ext.size():
		var j := i - r
		if closed:
			ext[i] = p[posmod(j, n)]
		elif j < 0:
			ext[i] = p[0] * 2.0 - p[mini(-j, n - 1)]
		elif j >= n:
			ext[i] = p[n - 1] * 2.0 - p[maxi(2 * (n - 1) - j, 0)]
		else:
			ext[i] = p[j]
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		var c := i + r
		var acc := ext[c] * w[0]
		for k in range(1, r + 1):
			acc += (ext[c - k] + ext[c + k]) * w[k]
		out[i] = acc / total
	return out
