# =============================================================================
# RUTA: res://script_gdscript/shapes/art/art_geometry.gd
# ARTE PROCEDURAL · Geometría y volumen: teselación, formas geométricas,
# guilloché, op art, paramétrico, low poly, isométrico y malla de alambre.
# =============================================================================
extends RefCounted

const L = preload("res://script_gdscript/shapes/art/art_lib.gd")
const Dots = preload("res://script_gdscript/shapes/art/art_dots.gd")

static func gen(id: String, p: Dictionary, size: Vector2) -> Array:
	match id:
		"tessellation": return _tessellation(p, size)
		"geometric": return _geometric(p, size)
		"guilloche": return _guilloche(p, size)
		"op_art": return _op_art(p, size)
		"parametric": return _parametric(p, size)
		"low_poly": return _low_poly(p, size)
		"isometric": return _isometric(p, size)
		"wireframe": return _wireframe(p, size)
	return []

## Color de una pieza: por zonas de ruido o al azar, según `rand`.
static func _pick(n: FastNoiseLite, r: RandomNumberGenerator, at: Vector2, count: int, rand: float) -> int:
	var t := clampf(n.get_noise_2dv(at) * 0.85 + 0.5, 0.0, 0.999)
	return clampi(int(lerpf(t, r.randf(), rand) * count), 0, count - 1)

static func _tessellation(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var layers := Dots._by_color(p)
	var r := L.rng(int(p["seed"]))
	var n := L.noise(int(p["seed"]), 2.2 / maxf(size.x, size.y))
	var rand := float(p.get("rand", 40.0)) / 100.0
	var gap := float(p.get("gap", 0.0))
	var put := func(pts: PackedVector2Array) -> void:
		var mid := Vector2.ZERO
		for q in pts:
			mid += q
		mid /= pts.size()
		if gap > 0.01:
			var small: Array = Geometry2D.offset_polygon(pts, -gap * 0.5, Geometry2D.JOIN_MITER)
			if small.is_empty():
				return
			pts = small[0]
		layers[_pick(n, r, mid, layers.size(), rand)]["parts"].append(L.poly(pts))
	var h := cell * 0.8660254
	match String(p.get("kind", "triangles")):
		"hexagons":
			var a := cell / 1.7320508
			for y in range(-1, ceili(size.y / (a * 1.5)) + 1):
				for x in range(-1, ceili(size.x / cell) + 1):
					var c := Vector2((x + (0.5 if y & 1 else 0.0)) * cell, y * a * 1.5)
					var pts := PackedVector2Array()
					for i in 6:
						pts.append(c + Vector2.from_angle(PI / 6.0 + TAU * i / 6.0) * a)
					put.call(pts)
		"rhombi":   # tres rombos por hexágono
			var a := cell / 1.7320508
			for y in range(-1, ceili(size.y / (a * 1.5)) + 1):
				for x in range(-1, ceili(size.x / cell) + 1):
					var c := Vector2((x + (0.5 if y & 1 else 0.0)) * cell, y * a * 1.5)
					for i in 3:
						var a0 := -PI / 2.0 + TAU * i / 3.0
						put.call(PackedVector2Array([c, c + Vector2.from_angle(a0 - PI / 3.0) * a, c + Vector2.from_angle(a0) * a, c + Vector2.from_angle(a0 + PI / 3.0) * a]))
		"kites":   # cada cuadrado partido en cuatro cometas giradas
			for y in ceili(size.y / cell):
				for x in ceili(size.x / cell):
					var o := Vector2(x, y) * cell
					var m := o + Vector2(0.5, 0.5) * cell
					var s := 0.22 * cell * (1.0 if (x + y) & 1 else -1.0)
					var mids := [o + Vector2(cell * 0.5 + s, 0), o + Vector2(cell, cell * 0.5 + s), o + Vector2(cell * 0.5 - s, cell), o + Vector2(0, cell * 0.5 - s)]
					var cor := [o + Vector2(cell, 0), o + Vector2(cell, cell), o + Vector2(0, cell), o]
					for i in 4:
						put.call(PackedVector2Array([m, mids[i], cor[i], mids[(i + 1) % 4]]))
		_:
			for y in ceili(size.y / h):
				for x in range(-1, ceili(size.x / cell) + 1):
					var o := Vector2((x + (0.5 if y & 1 else 0.0)) * cell, y * h)
					put.call(PackedVector2Array([o, o + Vector2(cell, 0), o + Vector2(cell * 0.5, h)]))
					put.call(PackedVector2Array([o + Vector2(cell, 0), o + Vector2(cell * 1.5, h), o + Vector2(cell * 0.5, h)]))
	return layers

## Composición de cuartos de círculo, medios círculos, triángulos y hojas.
static func _geometric(p: Dictionary, size: Vector2) -> Array:
	var nx := maxi(roundi(size.x / float(p["cell"])), 1)
	var ny := maxi(roundi(size.y / float(p["cell"])), 1)
	var s := Vector2(size.x / nx, size.y / ny)
	var layers := Dots._by_color(p)
	var r := L.rng(int(p["seed"]))
	var fill := float(p.get("amount", 88.0)) / 100.0
	var k := L.KAPPA
	for y in ny:
		for x in nx:
			var o := Vector2(x, y) * s
			var turn := r.randi_range(0, 3)
			var a := r.randi_range(0, layers.size() - 1)
			var b := (a + r.randi_range(1, maxi(layers.size() - 1, 1))) % layers.size()
			var kind := r.randi_range(0, 7)
			if r.randf() > fill:
				continue
			# en un cuadro de 1 × 1, girado `turn` cuartos de vuelta
			var put := func(ink: int, part: Array) -> void:
				var out := PackedVector2Array()
				for i in part.size():
					var q: Vector2 = part[i]
					if i % 3 == 2:
						q = (q - Vector2(0.5, 0.5)).rotated(turn * PI / 2.0) + Vector2(0.5, 0.5)
						out.append(o + q * s)
					else:
						out.append(q.rotated(turn * PI / 2.0) * s)
				layers[ink]["parts"].append(out)
			var z := Vector2.ZERO
			var full := [z, z, Vector2(0, 0), z, z, Vector2(1, 0), z, z, Vector2(1, 1), z, z, Vector2(0, 1)]
			var quarter := [z, z, Vector2(0, 0), z, Vector2(0, k), Vector2(1, 0), Vector2(k, 0), z, Vector2(0, 1)]
			var leaf := [Vector2(0, k), Vector2(k, 0), Vector2(0, 0), Vector2(0, -k), Vector2(-k, 0), Vector2(1, 1)]
			var tri := [z, z, Vector2(0, 0), z, z, Vector2(1, 0), z, z, Vector2(0, 1)]
			var half := [z, Vector2(0, 0.5 * k), Vector2(1, 0), Vector2(0.5 * k, 0), Vector2(-0.5 * k, 0), Vector2(0.5, 0.5), Vector2(0, 0.5 * k), z, Vector2(0, 0)]
			match kind:
				0: put.call(a, quarter)
				1:
					put.call(a, full)
					put.call(b, quarter)
				2: put.call(a, leaf)
				3:
					put.call(a, full)
					put.call(b, leaf)
				4: put.call(a, tri)
				5:
					put.call(a, half)
					put.call(b, _shift(half, Vector2(0, 0.5)))
				6:
					put.call(a, Array(L.dot(Vector2(0.5, 0.5), 0.5)))
					put.call(b, Array(L.dot(Vector2(0.5, 0.5), 0.22)))
				7:
					put.call(a, quarter)
					put.call(b, _scaled(quarter, 0.5))
	return layers

static func _shift(part: Array, d: Vector2) -> Array:
	var out := part.duplicate()
	for i in range(2, out.size(), 3):
		out[i] += d
	return out

static func _scaled(part: Array, k: float) -> Array:
	return part.map(func(q: Vector2) -> Vector2: return q * k)

## Guilloché: roseta de curvas cerradas entre dos ondas (billetes, diplomas).
static func _guilloche(p: Dictionary, size: Vector2) -> Array:
	var c := size * 0.5
	var rmax := minf(c.x, c.y) * float(p.get("size", 100.0)) / 100.0 * 0.97
	var n := clampi(int(p.get("amount", 40)), 1, 200)
	var lobes := maxi(roundi(float(p.get("freq", 9.0))), 1)
	var amp := float(p.get("amp", 45.0)) / 100.0
	var hole := 0.22
	var layers := Dots._by_color(p)
	var rot := deg_to_rad(float(p.get("angle", 0.0)))
	var sub := maxi(int(p.get("levels", 3)), 1)
	for i in n:
		var ph := TAU * i / n
		var pts := PackedVector2Array()
		var steps := clampi(lobes * sub * 10, 72, 720)
		for k in steps:
			var a := TAU * k / steps
			# radio entre dos envolventes onduladas; la fase reparte las líneas
			var inner := hole + 0.10 * amp * cos(a * lobes)
			var outer := 1.0 - 0.16 * amp + 0.16 * amp * cos(a * lobes)
			var t := 0.5 + 0.5 * sin(a * lobes * sub / 2.0 * (1.0 if lobes * sub % 2 == 0 else 2.0) + ph)
			pts.append(c + Vector2.from_angle(a + rot) * rmax * lerpf(inner, outer, t))
		@warning_ignore("integer_division")
		layers[i * layers.size() / n]["parts"].append(L.smooth(pts, true))
	return layers

## Op art: tablero o anillos deformados que parecen tener volumen.
static func _op_art(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var c := size * 0.5
	var amp := float(p.get("amp", 60.0)) / 100.0
	var freq := float(p.get("freq", 2.0))
	var parts: Array = []
	var kind := String(p.get("kind", "bulge"))
	if kind == "rings":
		var rmax := c.length()
		var n := ceili(rmax / cell)
		for i in range(n, 0, -1):
			var off := Vector2.from_angle(deg_to_rad(float(p.get("angle", 0.0)))) * sin(float(i) / n * PI * freq) * cell * amp * 3.0
			parts.append(L.dot(c + off, i * cell))
		return [{"ink": 0, "parts": parts}]
	var rad := minf(c.x, c.y) * 0.98
	var rot := deg_to_rad(float(p.get("angle", 0.0)))
	var warp := func(q: Vector2) -> Vector2:
		var d := q - c
		if kind == "waves":
			return q + Vector2(sin(d.y / size.y * PI * freq), sin(d.x / size.x * PI * freq)) * cell * amp * 1.6
		if kind == "twist":
			var t := clampf(1.0 - d.length() / c.length(), 0.0, 1.0)
			return c + d.rotated(t * t * amp * PI * freq * 0.5 + rot)
		# bola: dentro del círculo, la rejilla se hincha hacia fuera
		var u := d.length() / rad
		if u >= 1.0 or u < 1e-5:
			return q
		return c + d.lerp(d / u * sin(u * PI * 0.5), amp)
	var nx := ceili(c.x / cell) + 2
	var ny := ceili(c.y / cell) + 2
	for y in range(-ny, ny):
		for x in range(-nx, nx):
			if posmod(x + y, 2) == 0:
				continue
			var o := c + Vector2(x, y) * cell
			var pts := PackedVector2Array()
			for e in 4:
				var a: Vector2 = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)][e]
				var b: Vector2 = [Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0)][e]
				for k in 4:
					pts.append(warp.call(o + a.lerp(b, k / 4.0) * cell))
			parts.append(L.poly(pts))
	return [{"ink": 0, "parts": parts}]

## Paramétrico: la superfórmula repetida, girando y encogiendo.
static func _parametric(p: Dictionary, size: Vector2) -> Array:
	var c := size * 0.5
	var rmax := minf(c.x, c.y) * float(p.get("size", 100.0)) / 100.0 * 0.96
	var n := clampi(int(p.get("amount", 36)), 1, 160)
	var m := maxi(int(p.get("levels", 6)), 1)
	var bend := float(p.get("amp", 45.0)) / 100.0
	var twist := deg_to_rad(float(p.get("angle", 40.0)))
	var layers := Dots._by_color(p)
	var steps := clampi(m * 16, 64, 360)
	var e1 := lerpf(1.6, 0.32, bend)
	var e2 := lerpf(1.7, 1.1, bend)
	for i in n:
		var t := float(i) / n
		var pts := PackedVector2Array()
		var top := 0.0
		for k in steps:
			var a := TAU * k / steps
			var f := pow(absf(cos(m * a / 4.0)), e2) + pow(absf(sin(m * a / 4.0)), e2)
			var r := pow(maxf(f, 1e-4), -1.0 / e1)
			top = maxf(top, r)
			pts.append(Vector2.from_angle(a + twist * t) * r)
		var q := PackedVector2Array()
		var k_r := rmax * (1.0 - t * 0.94) / top
		for v in pts:
			q.append(c + v * k_r)
		@warning_ignore("integer_division")
		layers[i * layers.size() / n]["parts"].append(L.smooth(q, true))
	return layers

## Low poly: triángulos de Delaunay con luz inclinada.
static func _low_poly(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var r := L.rng(int(p["seed"]))
	var pts := L.jittered(size, cell, float(p.get("rand", 75.0)) / 100.0, r, 1)
	# borde exacto: puntos sobre el marco
	var keep := PackedVector2Array()
	for q in pts:
		if q.x > cell * 0.3 and q.y > cell * 0.3 and q.x < size.x - cell * 0.3 and q.y < size.y - cell * 0.3:
			keep.append(q)
	var nx := maxi(roundi(size.x / cell), 1)
	var ny := maxi(roundi(size.y / cell), 1)
	for i in nx + 1:
		keep.append(Vector2(size.x * i / nx, 0.0))
		keep.append(Vector2(size.x * i / nx, size.y))
	for i in range(1, ny):
		keep.append(Vector2(0.0, size.y * i / ny))
		keep.append(Vector2(size.x, size.y * i / ny))
	var n := L.noise(int(p["seed"]), float(p.get("freq", 1.6)) / maxf(size.x, size.y))
	var layers := Dots._by_color(p)
	var tone := L.tone({"tone": p.get("tone", "linear"), "dir": p.get("dir", 90.0), "image": p.get("image", ""), "contrast": p.get("contrast", 50.0), "invert": p.get("invert", false)}, size)
	var relief := float(p.get("amp", 45.0)) / 100.0
	var z := PackedFloat32Array()
	for q in keep:
		z.append(n.get_noise_2dv(q))
	var tri := Geometry2D.triangulate_delaunay(keep)
	for t in range(0, tri.size(), 3):
		var a := keep[tri[t]]
		var b := keep[tri[t + 1]]
		var c := keep[tri[t + 2]]
		if absf((b - a).cross(c - a)) < 0.01:
			continue
		var k := cell * 2.2
		var nrm := Vector3(b.x - a.x, b.y - a.y, (z[tri[t + 1]] - z[tri[t]]) * k).cross(Vector3(c.x - a.x, c.y - a.y, (z[tri[t + 2]] - z[tri[t]]) * k)).normalized()
		if nrm.z < 0.0:
			nrm = -nrm
		var light := nrm.dot(Vector3(-0.55, -0.65, 0.53))
		var v: float = tone.call((a + b + c) / 3.0) + (light - 0.53) * relief * 1.6
		layers[clampi(int(clampf(v, 0.0, 0.999) * layers.size()), 0, layers.size() - 1)]["parts"].append(L.poly(PackedVector2Array([a, b, c])))
	return layers

## Bloques isométricos de altura variable; tres caras, tres tonos. Lo que
## queda detrás de otro bloque se recorta de verdad: el resultado es plano y
## tiene una sola pieza por color.
static func _isometric(p: Dictionary, size: Vector2) -> Array:
	var cell := float(p["cell"])
	var r := L.rng(int(p["seed"]))
	var n := L.noise(int(p["seed"]), 2.5 / maxf(size.x, size.y))
	var rand := float(p.get("rand", 50.0)) / 100.0
	var hw := cell * 0.5
	var hh := cell * 0.28867513
	var hmax := cell * 3.0 * float(p.get("amp", 60.0)) / 100.0
	var cols := maxi((p.get("colors", []) as Array).size(), 1)
	var parts: Array = []
	for i in cols * 3:
		parts.append([])
	var rows := ceili((size.y + hmax) / hh) + 3
	var tall: Array = []   # altura y color de cada bloque
	for y in rows:
		var row: Array = []
		for x in ceili(size.x / cell) + 2:
			var at := _iso_at(x, y, cell, hh)
			var t := clampf(lerpf(n.get_noise_2dv(at) * 0.8 + 0.5, r.randf(), rand), 0.0, 0.999)
			row.append([cell * 0.12 + hmax * t, int(t * cols)])
		tall.append(row)
	var ahead := ceili((hmax + cell) / hh) + 1
	for y in rows:
		for x in (tall[y] as Array).size():
			var at := _iso_at(x, y, cell, hh)
			var top := at - Vector2(0, tall[y][x][0])
			var faces := [
				PackedVector2Array([top + Vector2(0, -hh), top + Vector2(hw, 0), top + Vector2(0, hh), top + Vector2(-hw, 0)]),
				PackedVector2Array([top + Vector2(-hw, 0), top + Vector2(0, hh), at + Vector2(0, hh), at + Vector2(-hw, 0)]),
				PackedVector2Array([top + Vector2(hw, 0), at + Vector2(hw, 0), at + Vector2(0, hh), top + Vector2(0, hh)])]
			var fronts: Array = []   # siluetas de los bloques de delante
			for yy in range(y + 1, mini(y + ahead, rows)):
				for xx in range(maxi(x - 1, 0), mini(x + 2, (tall[yy] as Array).size())):
					var a2 := _iso_at(xx, yy, cell, hh)
					if absf(a2.x - at.x) >= cell - 0.01 or a2.y - float(tall[yy][xx][0]) - hh >= at.y + hh:
						continue
					var t2 := a2 - Vector2(0, tall[yy][xx][0])
					fronts.append(PackedVector2Array([t2 + Vector2(0, -hh), t2 + Vector2(hw, 0), a2 + Vector2(hw, 0), a2 + Vector2(0, hh), a2 + Vector2(-hw, 0), t2 + Vector2(-hw, 0)]))
			for f in 3:
				var left: Array = [faces[f]]
				for s in fronts:
					var rest: Array = []
					for q in left:
						rest.append_array(Geometry2D.clip_polygons(q, s))
					left = rest
					if left.is_empty():
						break
				for q in left:
					if _area(q) > cell * cell * 0.0008:
						parts[int(tall[y][x][1]) * 3 + f].append(L.poly(q))
	var out: Array = []
	for i in parts.size():
		if not (parts[i] as Array).is_empty():
			@warning_ignore("integer_division")
			out.append({"ink": i / 3, "shade": [0.16, 0.0, -0.2][i % 3], "parts": parts[i]})
	return out

static func _iso_at(x: int, y: int, cell: float, hh: float) -> Vector2:
	return Vector2((x - 0.5 + (0.5 if y & 1 else 0.0)) * cell, (y - 1) * hh)

static func _area(q: PackedVector2Array) -> float:
	var s := 0.0
	for i in q.size():
		s += q[i].cross(q[(i + 1) % q.size()])
	return absf(s) * 0.5

## Terreno en malla de alambre con perspectiva; lo de delante tapa lo de detrás.
static func _wireframe(p: Dictionary, size: Vector2) -> Array:
	var nx := clampi(int(p.get("amount", 40)), 4, 160)
	var ny := clampi(int(p.get("levels", 26)), 3, 90)
	var amp := float(p.get("amp", 55.0)) / 100.0
	var n := L.noise(int(p["seed"]), float(p.get("freq", 3.0)), 3)
	var horizon := size.y * 0.24
	var grid := String(p.get("kind", "mesh")) == "mesh"
	var cols := maxi((p.get("colors", []) as Array).size(), 1)
	var pts: Array = []
	for y in ny + 1:
		var d := float(y) / ny   # 0 lejos, 1 cerca
		var persp := pow(d, 1.7)
		var row := PackedVector2Array()
		for x in nx + 1:
			var u := float(x) / nx - 0.5
			var flat := lerpf(0.55, 1.0, smoothstep(0.0, 0.5, absf(u) * 2.0))
			var z := (n.get_noise_2d(u * 1.6 + 5.0, d * 1.3 + float(p.get("seed", 1)) * 0.01) + 0.18) * amp * flat
			row.append(Vector2(size.x * 0.5 + u * size.x * lerpf(1.05, 2.4, persp), lerpf(horizon, size.y * 1.12, persp) - maxf(z, -0.05) * size.y * lerpf(0.42, 0.7, persp)))
		pts.append(row)
	var out: Array = []
	for y in range(0, ny):
		@warning_ignore("integer_division")
		var ink := y * cols / ny
		var a: PackedVector2Array = pts[y]
		var b: PackedVector2Array = pts[y + 1]
		if grid:
			var cells: Array = []
			for x in nx:
				cells.append(L.poly(PackedVector2Array([a[x], a[x + 1], b[x + 1], b[x]])))
			out.append({"ink": ink, "parts": cells, "hide": true, "row": y})
		else:   # perfiles: cada línea con su cuerpo opaco debajo
			var body := b.duplicate()
			body.append(Vector2(b[b.size() - 1].x, size.y * 1.4))
			body.append(Vector2(b[0].x, size.y * 1.4))
			out.append({"ink": ink, "parts": [L.poly(body)], "hide": true, "row": y})
	return out
