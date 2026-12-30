# =============================================================================
# RUTA: res://script_gdscript/shapes/art/art_lib.gd
# Piezas comunes de los generadores de ARTE PROCEDURAL (art_engine.gd): nodos
# Bézier, tono, ruido, reparto de puntos, isolíneas y recorte.
#
# Una PARTE es la lista de nodos de una curva tal como la guarda Curve2D:
# [entrada, salida, posición] por nodo (entrada y salida relativas). Todo son
# funciones puras: el motor las llama desde un hilo.
# =============================================================================
extends RefCounted

const KAPPA := 0.5522847498

# ── partes ──────────────────────────────────────────────────────────────────
static func dot(c: Vector2, r: float) -> PackedVector2Array:
	var k := r * KAPPA
	return PackedVector2Array([Vector2(0, -k), Vector2(0, k), Vector2(c.x + r, c.y), Vector2(k, 0), Vector2(-k, 0), Vector2(c.x, c.y + r),
		Vector2(0, k), Vector2(0, -k), Vector2(c.x - r, c.y), Vector2(-k, 0), Vector2(k, 0), Vector2(c.x, c.y - r)])

## Tramos rectos.
static func poly(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size() * 3)
	for i in pts.size():
		out[i * 3 + 2] = pts[i]
	return out

static func ngon(c: Vector2, r: float, n: int, rot: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		pts.append(c + Vector2.from_angle(rot + TAU * i / n) * r)
	return poly(pts)

## Curva suave por los puntos: tiradores a un tercio del tramo, en la dirección
## de los vecinos (no se pasa de largo aunque los puntos no estén igualados).
static func smooth(pts: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var n := pts.size()
	if n < 3:
		return poly(pts)
	var out := PackedVector2Array()
	out.resize(n * 3)
	for i in n:
		var a := pts[i - 1] if i > 0 else (pts[n - 1] if closed else pts[0])
		var b := pts[i + 1] if i < n - 1 else (pts[0] if closed else pts[n - 1])
		var t := (b - a).normalized()
		out[i * 3] = -t * pts[i].distance_to(a) / 3.0
		out[i * 3 + 1] = t * pts[i].distance_to(b) / 3.0
		out[i * 3 + 2] = pts[i]
	return out

## Polígono con las esquinas redondeadas (`round` 0…1 de medio lado).
static func rounded(pts: PackedVector2Array, amount: float) -> PackedVector2Array:
	var n := pts.size()
	if amount <= 0.001 or n < 3:
		return poly(pts)
	var out := PackedVector2Array()
	for i in n:
		var p := pts[i]
		var a := pts[posmod(i - 1, n)]
		var b := pts[(i + 1) % n]
		var pa := p.lerp(a, 0.5 * amount)
		var pb := p.lerp(b, 0.5 * amount)
		out.append_array([Vector2.ZERO, (p - pa) * KAPPA * 1.1, pa, (p - pb) * KAPPA * 1.1, Vector2.ZERO, pb])
	return out

## Puntos de la curva (para recortar): cada tramo curvo en `steps`.
static func flat(part: PackedVector2Array, closed: bool, steps: int = 10) -> PackedVector2Array:
	@warning_ignore("integer_division")
	var n := part.size() / 3
	var out := PackedVector2Array()
	for i in (n if closed else n - 1):
		var j := (i + 1) % n
		var a := part[i * 3 + 2]
		var b := part[j * 3 + 2]
		out.append(a)
		if part[i * 3 + 1] != Vector2.ZERO or part[j * 3] != Vector2.ZERO:
			for k in range(1, steps):
				out.append(a.bezier_interpolate(a + part[i * 3 + 1], b + part[j * 3], b, float(k) / steps))
	if not closed:
		out.append(part[part.size() - 1])
	return out

static func bounds(part: PackedVector2Array) -> Rect2:
	var p := part[2]
	var r := Rect2(p, Vector2.ZERO)
	for i in range(2, part.size(), 3):
		r = r.expand(part[i]).expand(part[i] + part[i - 2]).expand(part[i] + part[i - 1])
	return r

## Todas en el mismo sentido de giro: así lo que se solapa se suma.
static func orient(part: PackedVector2Array) -> PackedVector2Array:
	@warning_ignore("integer_division")
	var n := part.size() / 3
	var s := 0.0
	for i in n:
		s += part[i * 3 + 2].cross(part[((i + 1) % n) * 3 + 2])
	if s >= 0.0:
		return part
	var out := PackedVector2Array()
	for i in range(n - 1, -1, -1):
		out.append_array([part[i * 3 + 1], part[i * 3], part[i * 3 + 2]])
	return out

# ── recorte al marco o a la forma ───────────────────────────────────────────
## Recorta las partes a `region` (polígono) — lo que está entero dentro se
## queda como está, con sus curvas.
static func clip_parts(parts: Array, closed: bool, region: PackedVector2Array, is_rect: bool, cells := {}) -> Array:
	var box := Rect2(region[0], Vector2.ZERO)
	for p in region:
		box = box.expand(p)
	var out: Array = []
	for part in parts:
		var b := bounds(part)
		if not box.intersects(b, true):
			continue
		if box.encloses(b) and is_rect:
			out.append(part)
			continue
		if not is_rect:
			var z := _zone(cells, b) if not cells.is_empty() else 0
			if z < 0:
				continue
			if z > 0 or (box.encloses(b) and _inside(part, region)):
				out.append(part)
				continue
		var line := flat(part, closed)
		var pieces: Array = Geometry2D.intersect_polygons(line, region) if closed else Geometry2D.intersect_polyline_with_polygon(line, region)
		for q in pieces:
			if (q as PackedVector2Array).size() >= (3 if closed else 2):
				out.append(poly(q))
	return out

## Casillas de una forma: 1 dentro, −1 fuera, 0 la toca su borde. Con ellas casi
## ninguna pieza se compara con el contorno punto a punto.
static func zones(region: PackedVector2Array) -> Dictionary:
	var box := Rect2(region[0], Vector2.ZERO)
	for p in region:
		box = box.expand(p)
	var n := 40
	var st := Vector2(maxf(box.size.x, 0.001), maxf(box.size.y, 0.001)) / n
	var g := PackedInt32Array()
	g.resize(n * n)
	g.fill(9)
	for i in region.size():
		var a := (region[i] - box.position) / st
		var b := (region[(i + 1) % region.size()] - box.position) / st
		var steps := ceili(a.distance_to(b) * 4.0) + 1
		for k in steps + 1:
			var q := a.lerp(b, float(k) / steps)
			for dy in [-0.3, 0.3]:
				for dx in [-0.3, 0.3]:
					g[clampi(int(q.y + dy), 0, n - 1) * n + clampi(int(q.x + dx), 0, n - 1)] = 0
	for y in n:
		for x in n:
			if g[y * n + x] == 9:
				g[y * n + x] = 1 if Geometry2D.is_point_in_polygon(box.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * st, region) else -1
	return {"at": box.position, "step": st, "n": n, "g": g}

static func _zone(z: Dictionary, b: Rect2) -> int:
	var n: int = z["n"]
	var a: Vector2 = (b.position - z["at"]) / z["step"]
	var e: Vector2 = (b.end - z["at"]) / z["step"]
	if a.x < 0.0 or a.y < 0.0 or e.x > n or e.y > n:
		return 0
	var g: PackedInt32Array = z["g"]
	var first := g[mini(int(a.y), n - 1) * n + mini(int(a.x), n - 1)]
	for y in range(int(a.y), mini(int(e.y) + 1, n)):
		for x in range(int(a.x), mini(int(e.x) + 1, n)):
			if g[y * n + x] != first:
				return 0
	return first

static func _inside(part: PackedVector2Array, region: PackedVector2Array) -> bool:
	@warning_ignore("integer_division")
	var n := part.size() / 3
	for i in n:
		if not Geometry2D.is_point_in_polygon(part[i * 3 + 2], region):
			return false
	# un tramo largo puede salir y volver a entrar
	if n < 12:
		var pts := flat(part, true, 4)
		for i in pts.size():
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			for k in region.size():
				if Geometry2D.segment_intersects_segment(a, b, region[k], region[(k + 1) % region.size()]) != null:
					return false
	return true

# ── tono (0 = nada, 1 = lleno) ──────────────────────────────────────────────
## Función de tono de los semitonos: degradado, centro, ruido, ondas o imagen.
static func tone(p: Dictionary, size: Vector2) -> Callable:
	var c := size * 0.5
	var dir := Vector2.from_angle(deg_to_rad(float(p.get("dir", 0.0))))
	var reach := absf(dir.x) * c.x + absf(dir.y) * c.y
	var k := pow(5.0, (float(p.get("contrast", 50.0)) - 50.0) / 50.0)
	var inv: bool = bool(p.get("invert", false))
	var freq := float(p.get("freq", 3.0))
	var fin := func(t: float) -> float:
		t = clampf((t - 0.5) * k + 0.5, 0.0, 1.0)
		return 1.0 - t if inv else t
	match String(p.get("tone", "linear")):
		"radial":
			var r := c.length() * 0.92
			return func(q: Vector2) -> float: return fin.call(1.0 - q.distance_to(c) / r)
		"noise":
			var n := noise(int(p.get("seed", 1)), freq / maxf(size.x, size.y))
			return func(q: Vector2) -> float: return fin.call(n.get_noise_2dv(q) * 0.95 + 0.5)
		"wave":
			return func(q: Vector2) -> float: return fin.call(0.5 + 0.5 * sin((q - c).dot(dir) / maxf(reach, 1.0) * PI * freq))
		"sphere":
			var rs := minf(c.x, c.y) * 0.94
			var light := Vector3(-0.5, -0.6, 0.62).normalized()
			return func(q: Vector2) -> float:
				var d := (q - c) / rs
				var z2 := 1.0 - d.length_squared()
				if z2 <= 0.0:
					return 0.0
				return fin.call(clampf(1.0 - Vector3(d.x, d.y, sqrt(z2)).dot(light) * 0.95, 0.06, 1.0))
		"image":
			var img := image_of(p)
			if img:
				var iw := img.get_width()
				var ih := img.get_height()
				return func(q: Vector2) -> float:
					if q.x < 0.0 or q.y < 0.0 or q.x >= size.x or q.y >= size.y:
						return 0.0
					var px := img.get_pixel(clampi(int(q.x / size.x * iw), 0, iw - 1), clampi(int(q.y / size.y * ih), 0, ih - 1))
					return fin.call((1.0 - px.get_luminance()) * px.a)
	return func(q: Vector2) -> float: return fin.call(0.5 + (q - c).dot(dir) / maxf(reach, 1.0) * 0.5)

## La foto de la que sale el tono va reducida dentro de los ajustes (PNG).
static func image_of(p: Dictionary) -> Image:
	var s := String(p.get("image", ""))
	if s == "":
		return null
	var img := Image.new()
	return img if img.load_png_from_buffer(Marshalls.base64_to_raw(s)) == OK else null

# ── ruido y puntos ──────────────────────────────────────────────────────────
static func noise(seed_n: int, frequency: float, octaves: int = 1) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_n
	n.frequency = frequency
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves
	return n

static func rng(seed_n: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(seed_n * 7919 + 13)
	return r

## Rejilla movida al azar (`jitter` 0…1), con `pad` casillas de más alrededor.
static func jittered(size: Vector2, cell: float, jitter: float, r: RandomNumberGenerator, pad: int = 0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var nx := ceili(size.x / cell)
	var ny := ceili(size.y / cell)
	var o := (size - Vector2(nx, ny) * cell) * 0.5
	for y in range(-pad, ny + pad):
		for x in range(-pad, nx + pad):
			out.append(o + (Vector2(x, y) + Vector2(0.5, 0.5) + Vector2(r.randf() - 0.5, r.randf() - 0.5) * jitter) * cell)
	return out

## Puntos separados al menos `dist` (reparto «azul»): se lanza cada casilla
## unas cuantas veces y se acepta lo que no pisa a sus vecinos.
static func spread(area: Rect2, dist: float, r: RandomNumberGenerator, tries: int = 14) -> PackedVector2Array:
	var g := dist / sqrt(2.0)
	var nx := ceili(area.size.x / g) + 1
	var ny := ceili(area.size.y / g) + 1
	var grid := PackedInt32Array()
	grid.resize(nx * ny)
	grid.fill(-1)
	var out := PackedVector2Array()
	var order: Array = range(nx * ny)
	for i in range(order.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	var d2 := dist * dist
	for turn in tries:
		for ci in order:
			if grid[ci] >= 0:
				continue
			var cx: int = ci % nx
			var cy: int = ci / nx
			var p := area.position + Vector2(cx + r.randf(), cy + r.randf()) * g
			if not area.has_point(p):
				continue
			var ok := true
			for y in range(maxi(cy - 2, 0), mini(cy + 3, ny)):
				for x in range(maxi(cx - 2, 0), mini(cx + 3, nx)):
					var k := grid[y * nx + x]
					if k >= 0 and out[k].distance_squared_to(p) < d2:
						ok = false
						break
				if not ok:
					break
			if ok:
				grid[ci] = out.size()
				out.append(p)
	return out

# ── celdas de Voronoi ───────────────────────────────────────────────────────
## Una celda por punto (vacía si no está cerrada): los centros de los
## triángulos de Delaunay que tocan el punto, por orden de ángulo.
static func voronoi(pts: PackedVector2Array) -> Array:
	var tri := Geometry2D.triangulate_delaunay(pts)
	var around: Array = []
	around.resize(pts.size())
	for i in around.size():
		around[i] = []
	for t in range(0, tri.size(), 3):
		var a := pts[tri[t]]
		var b := pts[tri[t + 1]]
		var c := pts[tri[t + 2]]
		var d := 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
		if absf(d) < 1e-6:
			continue
		var o := Vector2(a.length_squared() * (b.y - c.y) + b.length_squared() * (c.y - a.y) + c.length_squared() * (a.y - b.y),
			a.length_squared() * (c.x - b.x) + b.length_squared() * (a.x - c.x) + c.length_squared() * (b.x - a.x)) / d
		for k in 3:
			around[tri[t + k]].append(o)
	var out: Array = []
	for i in pts.size():
		var p := pts[i]
		var ring: Array = around[i]
		ring.sort_custom(func(u: Vector2, v: Vector2) -> bool: return (u - p).angle() < (v - p).angle())
		var clean := PackedVector2Array()
		for q in ring:
			if clean.is_empty() or clean[clean.size() - 1].distance_squared_to(q) > 0.01:
				clean.append(q)
		out.append(clean if clean.size() >= 3 else PackedVector2Array())
	return out

# ── isolíneas ───────────────────────────────────────────────────────────────
## Líneas de nivel de una rejilla de valores (cuadrados marchantes).
## [[puntos, cerrada]…] en unidades de `step` desde `origin`.
static func contours(v: PackedFloat32Array, nx: int, ny: int, level: float, step: Vector2, origin: Vector2) -> Array:
	var next := {}   # arista → arista (id = 2 · nodo + 0 horizontal / 1 vertical)
	var starts := {}
	for y in ny - 1:
		for x in nx - 1:
			var i := y * nx + x
			var a := v[i] >= level
			var b := v[i + 1] >= level
			var c := v[i + nx + 1] >= level
			var d := v[i + nx] >= level
			var m := int(a) | int(b) << 1 | int(c) << 2 | int(d) << 3
			if m == 0 or m == 15:
				continue
			var top := i * 2
			var right := (i + 1) * 2 + 1
			var bot := (i + nx) * 2
			var left := i * 2 + 1
			# con lo lleno siempre a la derecha del avance: los tramos encadenan
			var s: Array
			match m:
				1: s = [left, top]
				2: s = [top, right]
				3: s = [left, right]
				4: s = [right, bot]
				5: s = [left, top, right, bot] if (v[i] + v[i + 1] + v[i + nx] + v[i + nx + 1]) * 0.25 < level else [left, bot, right, top]
				6: s = [top, bot]
				7: s = [left, bot]
				8: s = [bot, left]
				9: s = [bot, top]
				10: s = [top, right, bot, left] if (v[i] + v[i + 1] + v[i + nx] + v[i + nx + 1]) * 0.25 < level else [top, left, bot, right]
				11: s = [bot, right]
				12: s = [right, left]
				13: s = [right, top]
				14: s = [top, left]
			for k in range(0, s.size(), 2):
				next[s[k]] = s[k + 1]
				starts[s[k + 1]] = true
	var at := func(e: int) -> Vector2:
		var n0 := e >> 1
		var n1 := n0 + (nx if e & 1 else 1)
		var t := clampf((level - v[n0]) / (v[n1] - v[n0]) if absf(v[n1] - v[n0]) > 1e-9 else 0.5, 0.0, 1.0)
		@warning_ignore("integer_division")
		var p := Vector2(n0 % nx, n0 / nx)
		return origin + (p + (Vector2(0, t) if e & 1 else Vector2(t, 0))) * step
	var out: Array = []
	# primero las abiertas (empiezan en un borde), luego las cerradas
	for pass_i in 2:
		for e0 in next.keys():
			if not next.has(e0) or (pass_i == 0 and starts.has(e0)):
				continue
			var pts := PackedVector2Array()
			var e: int = e0
			var closed := false
			while true:
				pts.append(at.call(e))
				if not next.has(e):
					break
				var nx_e: int = next[e]
				next.erase(e)
				e = nx_e
				if e == e0:
					closed = true
					break
			if pts.size() >= 2:
				out.append([pts, closed])
	return out

## Quita puntos (uno de cada `every`) y los muy juntos: menos nodos que editar.
static func thin(pts: PackedVector2Array, min_dist: float, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		if out.is_empty() or out[out.size() - 1].distance_to(pts[i]) >= min_dist or (not closed and i == pts.size() - 1):
			out.append(pts[i])
	if closed and out.size() > 3 and out[0].distance_to(out[out.size() - 1]) < min_dist * 0.5:
		out.remove_at(out.size() - 1)
	return out

## Valores 0…1 de un ruido en una rejilla (`pad` nodos bajos alrededor: así
## todas las manchas se cierran).
static func field(n: FastNoiseLite, nx: int, ny: int, step: Vector2, pad: int = 0, warp: float = 0.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(nx * ny)
	for y in ny:
		for x in nx:
			if pad > 0 and (x < pad or y < pad or x >= nx - pad or y >= ny - pad):
				out[y * nx + x] = -9.0
				continue
			var p := Vector2(x - pad, y - pad) * step
			if warp > 0.0:
				p += Vector2(n.get_noise_2d(p.x + 517.0, p.y), n.get_noise_2d(p.x, p.y - 391.0)) * warp
			out[y * nx + x] = clampf(n.get_noise_2dv(p) * 0.62 + 0.5, 0.0, 1.0)
	return out
