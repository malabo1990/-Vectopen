# =============================================================================
# FORMA REAL → SHADERS DE EFECTOS (sombra, brillo, bisel, desenfoque, luz…)
# Una sola puerta para que TODOS los efectos vean la misma silueta que el
# objeto dibuja: superelipse, anillo, arco, onda, esquinas especiales, efectos
# de trazado, trazados compuestos… y con AGUJEROS.
#
# El shader recorre un único polígono de hasta MAX puntos. Cada agujero se une
# al contorno con un «puente» de ida y vuelta: sus cruces se anulan (dentro /
# fuera y cobertura correctos) y sus dos aristas se marcan en u_poly_skip para
# que no cuenten en la distancia al borde (sin costura en bisel o sombra
# interior).
# =============================================================================
extends RefCounted

const MAX := 64

## Contornos → {points, skip (Vector2i, bits por arista), bounds (Vector4)}.
## `pregrow` crece la figura (los agujeros encogen) antes de empaquetar.
static func pack(contours: Array, pregrow: float = 0.0) -> Dictionary:
	var rings: Array = []
	for c in contours:
		if c is PackedVector2Array and (c as PackedVector2Array).size() >= 3:
			rings.append(c)
	if rings.is_empty():
		return {"points": PackedVector2Array(), "skip": Vector2i.ZERO, "bounds": Vector4.ZERO, "grown": false}
	# el contorno exterior = el de mayor área
	rings.sort_custom(func(a, b): return absf(_area(a)) > absf(_area(b)))
	var grown := false
	if absf(pregrow) > 0.01:
		var g: Array = []
		for k in rings.size():
			var d := pregrow if k == 0 else -pregrow
			var best := PackedVector2Array()
			for o in Geometry2D.offset_polygon(rings[k], d, Geometry2D.JOIN_ROUND):
				if o.size() > best.size():
					best = o
			if best.size() >= 3:
				g.append(best)
			elif k == 0:
				g.append(rings[0])
		rings = g
		grown = true
	# reparto de puntos según el perímetro (cada agujero gasta 2 de puente)
	var holes := mini(rings.size() - 1, 6)
	rings = rings.slice(0, holes + 1)
	var budget := MAX - holes * 2
	var per: Array = []
	var total := 0.0
	for r in rings:
		var p := _perimeter(r)
		per.append(p)
		total += p
	var outer := _subsample(rings[0], maxi(8, int(budget * per[0] / maxf(total, 0.001))))
	var outer_area := _area(outer)
	var pts := PackedVector2Array(outer)
	var skip_idx: Array = []
	for k in range(1, rings.size()):
		var n := maxi(6, int(budget * per[k] / maxf(total, 0.001)))
		var h := _subsample(rings[k], n)
		if signf(_area(h)) == signf(outer_area):
			h.reverse()
		if pts.size() + h.size() + 2 > MAX:
			break
		# par de puntos más cercano (contorno actual ↔ agujero)
		var ba := 0
		var bb := 0
		var bd := INF
		for i in pts.size():
			for j in h.size():
				var d := pts[i].distance_squared_to(h[j])
				if d < bd:
					bd = d
					ba = i
					bb = j
		var seq := PackedVector2Array()
		for i in range(ba + 1):
			seq.append(pts[i])
		skip_idx.append(seq.size())          # arista pts[ba] → h[bb]
		for j in h.size():
			seq.append(h[(bb + j) % h.size()])
		seq.append(h[bb])                    # cierra el agujero
		skip_idx.append(seq.size())          # arista h[bb] → pts[ba]
		seq.append(pts[ba])
		for i in range(ba + 1, pts.size()):
			seq.append(pts[i])
		# los índices de puente anteriores que quedan detrás se desplazan
		var shift := h.size() + 2
		for q in skip_idx.size() - 2:
			if skip_idx[q] > ba:
				skip_idx[q] += shift
		pts = seq
	var skip := Vector2i.ZERO
	for i in skip_idx:
		if i < 31:
			skip.x |= 1 << i
		elif i < 62:
			skip.y |= 1 << (i - 31)
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	return {"points": pts, "skip": skip, "bounds": Vector4(lo.x, lo.y, hi.x, hi.y), "grown": grown}

## Pone los uniforms del polígono (crecido y original) en el material.
static func apply(mat: ShaderMaterial, contours: Array, pregrow: float) -> void:
	var orig := pack(contours, 0.0)
	var src := pack(contours, pregrow) if absf(pregrow) > 0.01 else orig
	mat.set_shader_parameter("u_shape_type", 2)
	mat.set_shader_parameter("u_poly_pregrow", pregrow if bool(src.get("grown", false)) else 0.0)
	mat.set_shader_parameter("u_orig_points", _arr(orig["points"]))
	mat.set_shader_parameter("u_orig_count", (orig["points"] as PackedVector2Array).size())
	mat.set_shader_parameter("u_orig_skip", orig["skip"])
	mat.set_shader_parameter("u_poly_points", _arr(src["points"]))
	mat.set_shader_parameter("u_poly_count", (src["points"] as PackedVector2Array).size())
	mat.set_shader_parameter("u_poly_skip", src["skip"])
	mat.set_shader_parameter("u_poly_bounds", src["bounds"])

static func _arr(p: PackedVector2Array) -> Array[Vector2]:
	var a: Array[Vector2] = []
	for q in p:
		a.append(q)
	return a

static func _area(p: PackedVector2Array) -> float:
	var s := 0.0
	var n := p.size()
	for i in n:
		var a := p[i]
		var b := p[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

static func _perimeter(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in p.size():
		s += p[i].distance_to(p[(i + 1) % p.size()])
	return s

## Reduce a `n` puntos SIN perder las puntas: primero por longitud de arco
## (si hay muchísimos) y luego Visvalingam (quita cada vez el punto que menos
## área aporta: las puntas de una estrella o de una superelipse se quedan).
static func _subsample(p: PackedVector2Array, n: int) -> PackedVector2Array:
	if p.size() <= n:
		return p
	var src := p
	if src.size() > n * 4:
		src = _arc_resample(src, n * 4)
	var pts: Array = Array(src)
	var m := pts.size()
	var area := PackedFloat32Array()
	area.resize(m)
	for i in m:
		area[i] = _tri(pts[(i - 1 + m) % m], pts[i], pts[(i + 1) % m])
	var alive := PackedByteArray()
	alive.resize(m)
	alive.fill(1)
	var prev := PackedInt32Array()
	var nxt := PackedInt32Array()
	prev.resize(m)
	nxt.resize(m)
	for i in m:
		prev[i] = (i - 1 + m) % m
		nxt[i] = (i + 1) % m
	var count := m
	while count > n:
		var bi := -1
		var ba := INF
		for i in m:
			if alive[i] == 1 and area[i] < ba:
				ba = area[i]
				bi = i
		alive[bi] = 0
		var a := prev[bi]
		var b := nxt[bi]
		nxt[a] = b
		prev[b] = a
		area[a] = _tri(pts[prev[a]], pts[a], pts[b])
		area[b] = _tri(pts[a], pts[b], pts[nxt[b]])
		count -= 1
	var out := PackedVector2Array()
	for i in m:
		if alive[i] == 1:
			out.append(pts[i])
	return out

static func _tri(a: Vector2, b: Vector2, c: Vector2) -> float:
	return absf((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y))

static func _arc_resample(p: PackedVector2Array, n: int) -> PackedVector2Array:
	var step := _perimeter(p) / float(n)
	var out := PackedVector2Array()
	out.append(p[0])
	var acc := 0.0
	var next := step
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		var l := a.distance_to(b)
		while acc + l >= next and out.size() < n:
			out.append(a.lerp(b, (next - acc) / maxf(l, 0.00001)))
			next += step
		acc += l
	return out
