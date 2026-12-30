# =============================================================================
# RUTA: res://script_gdscript/shapes/art/art_organic.gd
# ARTE PROCEDURAL · Sistemas orgánicos y líneas: Voronoi, ruido, reacción-
# difusión, fractales, curvas de nivel, campo de flujo, moaré e hilos.
# =============================================================================
extends RefCounted

const L = preload("res://script_gdscript/shapes/art/art_lib.gd")
const Dots = preload("res://script_gdscript/shapes/art/art_dots.gd")

static func gen(id: String, p: Dictionary, size: Vector2) -> Array:
	match id:
		"voronoi": return _voronoi(p, size)
		"perlin": return _perlin(p, size)
		"reaction": return _reaction(p, size)
		"fractal": return _fractal(p, size)
		"contours": return _contours(p, size)
		"flow_field": return _flow(p, size)
		"moire": return _moire(p, size)
		"string_art": return _strings(p, size)
	return []

static func _voronoi(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var r := L.rng(int(p["seed"]))
	var pts := L.jittered(size, cell, float(p.get("rand", 85.0)) / 100.0, r, 2)
	var cells := L.voronoi(pts)
	var gap := float(p.get("gap", 4.0))
	var soft := float(p.get("round", 40.0)) / 100.0
	var layers := Dots._by_color(p)
	var n := L.noise(int(p["seed"]) + 5, 2.0 / maxf(size.x, size.y))
	var frame := Rect2(Vector2.ZERO, size)
	for i in pts.size():
		var ring: PackedVector2Array = cells[i]
		if ring.is_empty() or not frame.grow(cell * 1.5).has_point(pts[i]):
			continue
		if gap > 0.01:
			var small: Array = Geometry2D.offset_polygon(ring, -gap * 0.5, Geometry2D.JOIN_MITER)
			if small.is_empty():
				continue
			ring = small[0]
		var ink := clampi(int(lerpf(clampf(n.get_noise_2dv(pts[i]) * 0.9 + 0.5, 0.0, 0.999), r.randf(), 0.45) * layers.size()), 0, layers.size() - 1)
		layers[ink]["parts"].append(L.rounded(ring, soft))
	return layers

## Manchas de ruido por alturas, cada una con su color.
static func _perlin(p: Dictionary, size: Vector2) -> Array:
	var cols := maxi((p.get("colors", []) as Array).size(), 1)
	var levels := maxi(int(p.get("levels", 7)), 2)
	var g := _field_of(p, size, 1)
	var out: Array = []
	for i in levels:
		var parts: Array = []
		var lv := 0.1 + 0.8 * float(i) / levels
		for c in L.contours(g[0], g[1], g[2], lv, g[3], -g[3]):
			var line := L.thin(c[0], g[3].x * 1.6, true)
			if line.size() >= 4:
				parts.append(L.smooth(line, true))
		if not parts.is_empty():
			out.append({"ink": i, "of": levels, "parts": parts, "ramp": cols < levels})
	return out

static func _contours(p: Dictionary, size: Vector2) -> Array:
	var levels := maxi(int(p.get("levels", 14)), 2)
	var g := _field_of(p, size, 0)
	var cols := maxi((p.get("colors", []) as Array).size(), 1)
	var open := Dots._by_color(p)
	var loops := Dots._by_color(p)
	for i in levels:
		for c in L.contours(g[0], g[1], g[2], 0.12 + 0.76 * (i + 0.5) / levels, g[3], Vector2.ZERO):
			var line := L.thin(c[0], g[3].x * 1.6, c[1])
			if line.size() >= 3:
				@warning_ignore("integer_division")
				(loops if c[1] else open)[i * cols / levels]["parts"].append(L.smooth(line, c[1]))
	for l in open:
		l["open"] = true
	return open + loops

## [valores, columnas, filas, paso] del ruido de los ajustes.
static func _field_of(p: Dictionary, size: Vector2, pad: int) -> Array:
	var step := maxf(maxf(size.x, size.y) / 110.0, sqrt(size.x * size.y) / 90.0)
	var nx := ceili(size.x / step) + 1
	var ny := ceili(size.y / step) + 1
	var st := Vector2(size.x / (nx - 1), size.y / (ny - 1))
	var n := L.noise(int(p["seed"]), float(p.get("freq", 2.5)) / maxf(size.x, size.y), 2)
	return [L.field(n, nx + pad * 2, ny + pad * 2, st, pad, float(p.get("amp", 0.0)) / 100.0 * maxf(size.x, size.y) * 0.35), nx + pad * 2, ny + pad * 2, st]

## Reacción-difusión: manchas y laberintos como los de las pieles. Se parte de
## ruido y se repite «realza lo cercano, frena lo lejano» hasta que cuaja.
static func _reaction(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	# 5 casillas por raya: bastan para curvas limpias
	var step := maxf(cell / 5.0, sqrt(size.x * size.y / 30000.0))
	var nx := maxi(ceili(size.x / step), 8)
	var ny := maxi(ceili(size.y / step), 8)
	var r := L.rng(int(p["seed"]))
	var v := PackedFloat32Array()
	v.resize(nx * ny)
	for i in v.size():
		v[i] = r.randf() - 0.5
	var bias := (float(p.get("contrast", 50.0)) - 50.0) / 50.0 * 0.42
	var wide := cell / step
	for turn in clampi(int(p.get("levels", 12)), 3, 24):
		var near := _blur(v, nx, ny, wide * 0.26)
		var far := _blur(v, nx, ny, wide * 0.52)
		for i in v.size():
			v[i] = clampf((near[i] - far[i]) * 9.0 + bias, -1.0, 1.0)
	v = _blur(v, nx, ny, 0.8)
	# marco bajo alrededor para que todo se cierre
	var fx := nx + 2
	var fy := ny + 2
	var f := PackedFloat32Array()
	f.resize(fx * fy)
	f.fill(-9.0)
	for y in ny:
		for x in nx:
			f[(y + 1) * fx + x + 1] = v[y * nx + x]
	var st := Vector2(size.x / (nx - 1), size.y / (ny - 1))
	var parts: Array = []
	for c in L.contours(f, fx, fy, 0.0, st, -st):
		var line := L.thin(c[0], step * 1.3, true)
		if line.size() >= 4:
			parts.append(L.smooth(line, true))
	return [{"ink": 0, "parts": parts}]

## Desenfoque de una rejilla: tres pasadas de media en cada eje.
static func _blur(v: PackedFloat32Array, nx: int, ny: int, sigma: float) -> PackedFloat32Array:
	var rad := maxi(roundi(sigma), 1)
	var a := v
	for turn in 2:
		a = _box(a, nx, ny, rad)
	return a

static func _box(v: PackedFloat32Array, nx: int, ny: int, rad: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(v.size())
	var k := 1.0 / (rad * 2 + 1)
	for y in ny:
		var row := y * nx
		var s := 0.0
		for x in range(-rad, rad + 1):
			s += v[row + clampi(x, 0, nx - 1)]
		for x in nx:
			tmp[row + x] = s * k
			s += v[row + mini(x + rad + 1, nx - 1)] - v[row + maxi(x - rad, 0)]
	var out := PackedFloat32Array()
	out.resize(v.size())
	for x in nx:
		var s := 0.0
		for y in range(-rad, rad + 1):
			s += tmp[clampi(y, 0, ny - 1) * nx + x]
		for y in ny:
			out[y * nx + x] = s * k
			s += tmp[mini(y + rad + 1, ny - 1) * nx + x] - tmp[maxi(y - rad, 0) * nx + x]
	return out

# ── fractales ───────────────────────────────────────────────────────────────
static func _fractal(p: Dictionary, size: Vector2) -> Array:
	var c := size * 0.5
	var rad := minf(c.x, c.y) * float(p.get("size", 100.0)) / 100.0 * 0.96
	var rot := deg_to_rad(float(p.get("angle", 0.0)))
	var depth := clampi(int(p.get("levels", 5)), 1, 9)
	var layers := Dots._by_color(p)
	var cols := layers.size()
	match String(p.get("kind", "tree")):
		"sierpinski":
			depth = mini(depth, 7)
			var tri := PackedVector2Array()
			for i in 3:
				tri.append(c + Vector2.from_angle(rot - PI / 2.0 + TAU * i / 3.0) * rad + Vector2(0, rad * 0.22 if rot == 0.0 else 0.0))
			var todo: Array = [[tri, 0, 0]]
			while not todo.is_empty():
				var e: Array = todo.pop_back()
				var t: PackedVector2Array = e[0]
				if e[1] >= depth:
					layers[e[2] % cols]["parts"].append(L.poly(t))
					continue
				var m := [(t[0] + t[1]) / 2.0, (t[1] + t[2]) / 2.0, (t[2] + t[0]) / 2.0]
				for k in 3:
					todo.append([[PackedVector2Array([t[0], m[0], m[2]]), PackedVector2Array([m[0], t[1], m[1]]), PackedVector2Array([m[2], m[1], t[2]])][k], e[1] + 1, k if e[1] == 0 else e[2]])
		"koch":
			depth = mini(depth, 5)
			for ring in cols:   # un copo dentro de otro
				var pts := PackedVector2Array()
				for i in 3:
					pts.append(c + Vector2.from_angle(rot + ring * PI / 6.0 - PI / 2.0 + TAU * i / 3.0) * rad * pow(0.72, ring))
				for d in depth:
					var q := PackedVector2Array()
					for i in pts.size():
						var a := pts[i]
						var b := pts[(i + 1) % pts.size()]
						var s := (b - a) / 3.0
						q.append_array([a, a + s, a + s + s.rotated(-PI / 3.0), a + s * 2.0])
					pts = q
				layers[ring]["parts"].append(L.poly(pts))
		"dragon":
			depth = clampi(depth * 2, 4, 14)
			var pts := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT])
			for d in depth:
				var end := pts[pts.size() - 1]
				for i in range(pts.size() - 2, -1, -1):
					pts.append(end + (pts[i] - end).rotated(PI / 2.0))
			var box := Rect2(pts[0], Vector2.ZERO)
			for q in pts:
				box = box.expand(q)
			var k := minf(size.x / box.size.x, size.y / box.size.y) * 0.9 * float(p.get("size", 100.0)) / 100.0
			var n := pts.size() - 1
			for i in cols:
				var line := PackedVector2Array()
				@warning_ignore("integer_division")
				for j in range(n * i / cols, n * (i + 1) / cols + 1):
					line.append(c + ((pts[j] - box.get_center()) * k).rotated(rot))
				# esquinas matadas: se lee el recorrido
				layers[i]["parts"].append(_chamfer(line))
				layers[i]["open"] = true
		"circles":   # círculos dentro de círculos
			return _nest(c, rad, rot, mini(depth, 5), cols)
		_:   # árbol de ramas que se bifurcan
			depth = mini(depth + 3, 11)
			var r := L.rng(int(p["seed"]))
			var open := float(p.get("amp", 45.0)) / 100.0 * 1.1
			var rand := float(p.get("rand", 30.0)) / 100.0
			var h := size.y * 0.205 * float(p.get("size", 100.0)) / 100.0
			var todo: Array = [[Vector2(c.x, size.y * 0.97), -PI / 2.0 + rot, h, 0]]
			while not todo.is_empty():
				var e: Array = todo.pop_back()
				var a: Vector2 = e[0]
				var ln: float = e[2]
				var bend := (r.randf() - 0.5) * rand * 0.6
				var b := a + Vector2.from_angle(e[1] + bend) * ln
				var w0 := maxf(ln * 0.105, 0.3)
				var w1 := w0 * 0.72
				var s := (b - a).orthogonal().normalized()
				var dir := Vector2.from_angle(e[1]) * ln * 0.35
				# rama afinada, con la punta redonda
				layers[mini(e[3] * cols / (depth + 1), cols - 1)]["parts"].append(PackedVector2Array([Vector2.ZERO, dir, a - s * w0, -dir, (b - a).normalized() * w1 * 1.1, b - s * w1,
					(b - a).normalized() * w1 * 1.1, -dir, b + s * w1, dir, Vector2.ZERO, a + s * w0]))
				if e[3] >= depth:
					continue
				for side in [-1.0, 1.0]:
					todo.append([b, e[1] + bend + side * open * (0.55 + (r.randf() - 0.5) * rand), ln * (0.76 + (r.randf() - 0.5) * rand * 0.35), e[3] + 1])
	return layers

## Anillos de círculos, una capa por nivel (los pequeños tapan a los grandes).
static func _nest(c: Vector2, rad: float, rot: float, depth: int, cols: int) -> Array:
	var out: Array = []
	var level: Array = [[c, rad, rot]]
	var s := sin(PI / 6.0) / (1.0 + sin(PI / 6.0))
	for d in depth + 1:
		var parts: Array = []
		var below: Array = []
		for e in level:
			parts.append(L.dot(e[0], e[1]))
			for k in 6:
				below.append([e[0] + Vector2.from_angle(e[2] + TAU * k / 6.0) * e[1] * (1.0 - s), e[1] * s * 0.94, e[2] + PI / 6.0])
			below.append([e[0], e[1] * (1.0 - 2.0 * s) * 0.94, e[2] + PI / 6.0])
		out.append({"ink": d % cols, "parts": parts})
		level = below
	return out

static func _chamfer(pts: PackedVector2Array) -> PackedVector2Array:
	var q := PackedVector2Array([pts[0]])
	for i in range(0, pts.size() - 1):
		q.append(pts[i].lerp(pts[i + 1], 0.5))
	q.append(pts[pts.size() - 1])
	return L.smooth(q, false)

# ── líneas ──────────────────────────────────────────────────────────────────
## Líneas de corriente separadas por igual que siguen un campo de ruido.
static func _flow(p: Dictionary, size: Vector2) -> Array:
	var gap := float(p["cell"])
	var step := gap * 0.55
	var layers := Dots._by_color(p)
	for l in layers:
		l["open"] = true
	var r := L.rng(int(p["seed"]))
	var n := L.noise(int(p["seed"]), float(p.get("freq", 1.6)) / maxf(size.x, size.y))
	var turn := float(p.get("amp", 60.0)) / 100.0 * TAU
	var base := deg_to_rad(float(p.get("angle", 0.0)))
	var longest := int(lerpf(6.0, 420.0, pow(float(p.get("amount", 60.0)) / 100.0, 2.0)))
	var nx := ceili(size.x / gap) + 2
	var ny := ceili(size.y / gap) + 2
	var grid: Array = []
	grid.resize(nx * ny)
	var frame := Rect2(Vector2.ZERO, size).grow(gap * 0.5)
	var free := func(q: Vector2, d: float) -> bool:
		var cx := int(q.x / gap + 0.5)
		var cy := int(q.y / gap + 0.5)
		for y in range(maxi(cy - 1, 0), mini(cy + 2, ny)):
			for x in range(maxi(cx - 1, 0), mini(cx + 2, nx)):
				var cell = grid[y * nx + x]
				if cell != null:
					for o in cell:
						if (o as Vector2).distance_squared_to(q) < d * d:
							return false
		return true
	var seeds := L.jittered(size, gap * 1.4, 1.0, r)
	var order: Array = range(seeds.size())
	for i in range(order.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	var tint := L.noise(int(p["seed"]) + 77, 1.3 / maxf(size.x, size.y))
	for i in order:
		var s0 := seeds[i]
		if not free.call(s0, gap):
			continue
		var line := PackedVector2Array([s0])
		for side: float in [1.0, -1.0]:
			var q := s0
			var part := PackedVector2Array()
			for k in longest:
				var a := base + n.get_noise_2dv(q) * turn
				var mid: Vector2 = q + Vector2.from_angle(a) * step * 0.5 * side
				q += Vector2.from_angle(base + n.get_noise_2dv(mid) * turn) * step * side
				if not frame.has_point(q) or not free.call(q, gap * 0.8):
					break
				part.append(q)
			if side > 0.0:
				line.append_array(part)
			else:
				part.reverse()
				part.append_array(line)
				line = part
		if line.size() < 5:
			continue
		for q in line:
			var id := clampi(int(q.y / gap + 0.5), 0, ny - 1) * nx + clampi(int(q.x / gap + 0.5), 0, nx - 1)
			if grid[id] == null:
				grid[id] = []
			grid[id].append(q)
		var ink := clampi(int(clampf(tint.get_noise_2dv(s0) * 0.9 + 0.5, 0.0, 0.999) * layers.size()), 0, layers.size() - 1)
		layers[ink]["parts"].append(L.smooth(L.thin(line, step * 2.6, false), false))
	return layers

## Moaré: dos tramas iguales, una movida: el dibujo sale de la diferencia.
static func _moire(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var c := size * 0.5
	var reach := c.length() * 1.3
	var kind := String(p.get("kind", "lines"))
	var shift := float(p.get("amp", 30.0)) / 100.0
	var out: Array = []
	for k in 2:
		var parts: Array = []
		var rot := deg_to_rad(float(p.get("angle", 6.0))) * (k - 0.5)
		if kind == "circles":
			var o := c + Vector2.from_angle(deg_to_rad(float(p.get("angle", 6.0)))) * (k - 0.5) * shift * minf(c.x, c.y)
			for i in range(1, ceili(reach * 1.3 / cell)):
				parts.append(L.dot(o, i * cell))
			out.append({"ink": k, "parts": parts, "stroke": true})
			continue
		if kind == "rays":
			var o := c + Vector2.from_angle(deg_to_rad(float(p.get("angle", 6.0)))) * (k - 0.5) * shift * minf(c.x, c.y)
			var n := maxi(roundi(TAU * minf(c.x, c.y) * 0.5 / cell), 8)
			for i in n:
				var d := Vector2.from_angle(TAU * i / n)
				parts.append(L.poly(PackedVector2Array([o + d * cell * 1.5, o + d * reach * 1.4])))
			out.append({"ink": k, "parts": parts, "open": true})
			continue
		var ux := Vector2.from_angle(rot)
		var uy := ux.orthogonal()
		for i in range(-ceili(reach / cell), ceili(reach / cell) + 1):
			var pts := PackedVector2Array()
			if shift < 0.01:
				pts = PackedVector2Array([c - ux * reach + uy * i * cell, c + ux * reach + uy * i * cell])
				parts.append(L.poly(pts))
				continue
			for s in 25:
				var x := lerpf(-reach, reach, s / 24.0)
				pts.append(c + ux * x + uy * (i * cell + sin(x / reach * PI * 2.0 + k * 0.8) * shift * cell * 5.0))
			parts.append(L.smooth(pts, false))
		out.append({"ink": k, "parts": parts, "open": true})
	return out

## Arte con hilos: rectas entre clavos de un contorno.
static func _strings(p: Dictionary, size: Vector2) -> Array:
	var c := size * 0.5
	var rad := minf(c.x, c.y) * 0.97 * float(p.get("size", 100.0)) / 100.0
	var n := clampi(int(p.get("amount", 160)), 6, 900)
	var k := float(p.get("freq", 2.0))
	var rot := deg_to_rad(float(p.get("angle", 0.0))) - PI / 2.0
	var sides: int = {"triangle": 3, "square": 4, "hexagon": 6}.get(String(p.get("shape", "circle")), 0)
	var nail := func(i: float) -> Vector2:
		var t := fposmod(i / n, 1.0)
		if sides == 0:
			return c + Vector2.from_angle(rot + TAU * t) * rad
		var s: float = t * sides
		var a := Vector2.from_angle(rot + TAU * floorf(s) / sides + (PI / 4.0 if sides == 4 else 0.0))
		var b := Vector2.from_angle(rot + TAU * (floorf(s) + 1.0) / sides + (PI / 4.0 if sides == 4 else 0.0))
		return c + a.lerp(b, s - floorf(s)) * rad * (1.28 if sides == 4 else 1.0)
	var layers := Dots._by_color(p)
	for l in layers:
		l["open"] = true
	for i in n:
		var a: Vector2 = nail.call(i)
		var b: Vector2 = nail.call(i * k)
		if a.distance_to(b) > 0.5:
			@warning_ignore("integer_division")
			layers[i * layers.size() / n]["parts"].append(L.poly(PackedVector2Array([a, b])))
	return layers
