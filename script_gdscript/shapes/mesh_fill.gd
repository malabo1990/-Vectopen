# =============================================================================
# RUTA: res://script_gdscript/shapes/mesh_fill.gd
# DEGRADADO DE MALLA (0.2.6), como la «Malla de degradado» de Illustrator o
# el «Relleno de malla» de Affinity: una rejilla de puntos de control, cada
# uno con su COLOR y su POSICIÓN; el color se funde suave (Catmull-Rom en
# posición y color) y se recorta a la forma de la figura.
#   meta "fill_mesh" = {cols, rows, pts: PackedVector2Array (espacio local),
#                       colors: PackedColorArray}   (fila a fila)
# Se dibuja con UNA orden (malla de triángulos con color por vértice), en
# caché hasta que cambian la malla o el contorno.
# =============================================================================
extends RefCounted

const META := "fill_mesh"
const SUB := 8              # subdivisiones por celda (máximo)
## ~32 pasos por lado en total: una malla densa no necesita tanto por celda.
static func sub_for(cols: int, rows: int) -> int:
	return clampi(int(32.0 / maxf(1.0, maxf(cols - 1, rows - 1))), 3, SUB)

static var _cache := {}     # instance_id → {key, mesh}

static func has(n: Object) -> bool:
	return n != null and n.has_meta(META) and (n.get_meta(META) as Dictionary).get("pts", PackedVector2Array()).size() >= 4

static func of(n: Object) -> Dictionary:
	return (n.get_meta(META) as Dictionary) if has(n) else {}

static func set_mesh(n: Node, d: Dictionary) -> void:
	if d.is_empty():
		if n.has_meta(META):
			n.remove_meta(META)
	else:
		n.set_meta(META, d)
	_cache.erase(n.get_instance_id())
	if n is CanvasItem:
		(n as CanvasItem).queue_redraw()

static func copy(d: Dictionary) -> Dictionary:
	return {"cols": int(d.get("cols", 3)), "rows": int(d.get("rows", 3)),
		"pts": PackedVector2Array(d.get("pts", PackedVector2Array())), "colors": PackedColorArray(d.get("colors", PackedColorArray()))}

## Malla nueva sobre la caja `bb` (espacio local) a partir del color `base`.
## preset: "soft" (centro iluminado), "corners" (cuatro tonos), "glow" (brillo
## arriba a la izquierda, sombra abajo a la derecha).
static func make(bb: Rect2, base: Color, cols: int = 3, rows: int = 3, preset: String = "soft") -> Dictionary:
	cols = clampi(cols, 2, 12)
	rows = clampi(rows, 2, 12)
	var pts := PackedVector2Array()
	var cs := PackedColorArray()
	for j in rows:
		for i in cols:
			var u := float(i) / (cols - 1)
			var v := float(j) / (rows - 1)
			pts.append(bb.position + bb.size * Vector2(u, v))
			cs.append(preset_color(base, u, v, preset))
	return {"cols": cols, "rows": rows, "pts": pts, "colors": cs}

static func preset_color(base: Color, u: float, v: float, preset: String) -> Color:
	match preset:
		"corners":
			var h := base.h
			var c00 := Color.from_hsv(h, base.s, base.v)
			var c10 := Color.from_hsv(fposmod(h + 0.12, 1.0), base.s, base.v)
			var c01 := Color.from_hsv(fposmod(h - 0.12, 1.0), base.s, base.v * 0.8)
			var c11 := Color.from_hsv(fposmod(h + 0.24, 1.0), base.s, base.v * 0.9)
			return c00.lerp(c10, u).lerp(c01.lerp(c11, u), v)
		"glow":
			var d := (u + v) * 0.5
			return base.lightened(0.55 * (1.0 - d)).darkened(0.45 * d)
		_:
			var dist := Vector2(u - 0.5, v - 0.5).length() / 0.7071
			return base.lightened(0.6 * (1.0 - clampf(dist, 0.0, 1.0)))

## Rehace la rejilla con otro número de filas / columnas conservando la forma
## y los colores (se muestrea la malla actual).
static func resample(d: Dictionary, cols: int, rows: int) -> Dictionary:
	cols = clampi(cols, 2, 12)
	rows = clampi(rows, 2, 12)
	var pts := PackedVector2Array()
	var cs := PackedColorArray()
	var oc := int(d["cols"])
	var orr := int(d["rows"])
	for j in rows:
		for i in cols:
			var e := eval(d, float(i) / (cols - 1) * (oc - 1), float(j) / (rows - 1) * (orr - 1))
			pts.append(e[0])
			cs.append(e[1])
	return {"cols": cols, "rows": rows, "pts": pts, "colors": cs}

static func _cr(p0, p1, p2, p3, t: float):
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

static func _crc(c0: Color, c1: Color, c2: Color, c3: Color, t: float) -> Color:
	var v: Vector4 = _cr(Vector4(c0.r, c0.g, c0.b, c0.a), Vector4(c1.r, c1.g, c1.b, c1.a), Vector4(c2.r, c2.g, c2.b, c2.a), Vector4(c3.r, c3.g, c3.b, c3.a), t)
	return Color(clampf(v.x, 0, 1), clampf(v.y, 0, 1), clampf(v.z, 0, 1), clampf(v.w, 0, 1))

## Punto y color de la superficie en (u, v) (coordenadas de rejilla).
static func eval(d: Dictionary, u: float, v: float) -> Array:
	var cols := int(d["cols"])
	var rows := int(d["rows"])
	var pts: PackedVector2Array = d["pts"]
	var cs: PackedColorArray = d["colors"]
	var i := clampi(int(floor(u)), 0, cols - 2)
	var j := clampi(int(floor(v)), 0, rows - 2)
	var tu := u - i
	var tv := v - j
	var rp: Array = []
	var rc: Array = []
	for dj in range(-1, 3):
		var jj := clampi(j + dj, 0, rows - 1)
		var a := []
		var b := []
		for di in range(-1, 3):
			var ii := clampi(i + di, 0, cols - 1)
			a.append(pts[jj * cols + ii])
			b.append(cs[jj * cols + ii])
		rp.append(_cr(a[0], a[1], a[2], a[3], tu))
		rc.append(_crc(b[0], b[1], b[2], b[3], tu))
	return [_cr(rp[0], rp[1], rp[2], rp[3], tv), _crc(rc[0], rc[1], rc[2], rc[3], tv)]

# ── teselado recortado a la figura ───────────────────────────────────────────
static func _inside(p: Vector2, rings: Array) -> bool:
	var k := 0
	for r in rings:
		if Geometry2D.is_point_in_polygon(p, r):
			k += 1
	return k % 2 == 1

## Coordenadas (s, t) de `p` dentro del cuadrilátero a-b-c-d (bilineal inversa).
static func _inv_bilinear(p: Vector2, a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Vector2:
	var e := b - a
	var f := d - a
	var g := a - b + c - d
	var h := p - a
	var k2 := g.cross(f)
	var k1 := e.cross(f) + h.cross(g)
	var k0 := h.cross(e)
	var v := 0.0
	if absf(k2) < 1e-6:
		v = -k0 / k1 if absf(k1) > 1e-9 else 0.0
	else:
		var w := k1 * k1 - 4.0 * k0 * k2
		if w < 0.0:
			w = 0.0
		w = sqrt(w)
		v = (-k1 - w) / (2.0 * k2)
		if v < -0.01 or v > 1.01:
			v = (-k1 + w) / (2.0 * k2)
	var den := e + g * v
	var u := (h.x - f.x * v) / den.x if absf(den.x) > absf(den.y) else (h.y - f.y * v) / den.y if absf(den.y) > 1e-9 else 0.0
	return Vector2(clampf(u, 0, 1), clampf(v, 0, 1))

## Malla de triángulos {points, colors, indices} de `d` recortada a `rings`
## (par-impar), en caché por nodo.
static func mesh_for(n: Object, d: Dictionary, rings: Array) -> Dictionary:
	var key := hash([d, rings.size(), (rings[0] as PackedVector2Array).size() if not rings.is_empty() else 0,
		(rings[0] as PackedVector2Array)[0] if not rings.is_empty() and (rings[0] as PackedVector2Array).size() > 0 else Vector2.ZERO,
		_bounds_all(rings)])
	var id := n.get_instance_id()
	var c = _cache.get(id)
	if c is Dictionary and c["key"] == key:
		return c["mesh"]
	var m := build(d, rings)
	if _cache.size() > 512:
		_cache.clear()
	_cache[id] = {"key": key, "mesh": m}
	return m

static func _bounds_all(rings: Array) -> Rect2:
	var bb := Rect2()
	var first := true
	for r in rings:
		for q in (r as PackedVector2Array):
			if first:
				bb = Rect2(q, Vector2.ZERO)
				first = false
			else:
				bb = bb.expand(q)
	return bb

static func build(d: Dictionary, rings: Array) -> Dictionary:
	var cols := int(d["cols"])
	var rows := int(d["rows"])
	var sub := sub_for(cols, rows)
	var nu := (cols - 1) * sub + 1
	var nv := (rows - 1) * sub + 1
	var P := PackedVector2Array()
	var C := PackedColorArray()
	P.resize(nu * nv)
	C.resize(nu * nv)
	for b in nv:
		for a in nu:
			var e := eval(d, float(a) / sub, float(b) / sub)
			P[b * nu + a] = e[0]
			C[b * nu + a] = e[1]
	var inside := PackedByteArray()
	inside.resize(nu * nv)
	for k in nu * nv:
		inside[k] = 1 if _inside(P[k], rings) else 0
	var bb := _bounds_all(rings)
	var outer: Array = []
	var holes: Array = []
	for r in rings:
		var depth := 0
		for r2 in rings:
			if r2 != r and (r as PackedVector2Array).size() > 0 and Geometry2D.is_point_in_polygon((r as PackedVector2Array)[0], r2):
				depth += 1
		(holes if depth % 2 == 1 else outer).append(r)
	var pts := PackedVector2Array()
	var cols_out := PackedColorArray()
	var idx := PackedInt32Array()
	for b in nv - 1:
		for a in nu - 1:
			var i00 := b * nu + a
			var i10 := i00 + 1
			var i01 := i00 + nu
			var i11 := i01 + 1
			var q := PackedVector2Array([P[i00], P[i10], P[i11], P[i01]])
			var n_in := inside[i00] + inside[i10] + inside[i11] + inside[i01]
			var qb := Rect2(q[0], Vector2.ZERO).expand(q[1]).expand(q[2]).expand(q[3])
			if not qb.intersects(bb, true):
				continue
			if n_in == 4 and holes.is_empty():
				var base := pts.size()
				pts.append_array(q)
				cols_out.append_array(PackedColorArray([C[i00], C[i10], C[i11], C[i01]]))
				idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
				continue
			# en el borde: recortar el cuadrilátero con la figura (Clipper)
			var parts: Array = []
			for o in outer:
				parts.append_array(Geometry2D.intersect_polygons(q, o))
			for h in holes:
				var next: Array = []
				for pp in parts:
					next.append_array(Geometry2D.clip_polygons(pp, h))
				parts = next
			for pp in parts:
				var poly: PackedVector2Array = pp
				if poly.size() < 3:
					continue
				var tri := Geometry2D.triangulate_polygon(poly)
				if tri.is_empty():
					continue
				var base := pts.size()
				for v in poly:
					var st := _inv_bilinear(v, q[0], q[1], q[2], q[3])
					var top := C[i00].lerp(C[i10], st.x)
					var bot := C[i01].lerp(C[i11], st.x)
					pts.append(v)
					cols_out.append(top.lerp(bot, st.y))
				for t in tri:
					idx.append(base + t)
	return {"points": pts, "colors": cols_out, "indices": idx}

## Dibuja el relleno de malla de `ci` recortado a `rings`. false si no tiene.
static func draw(ci: CanvasItem, rings: Array) -> bool:
	if not has(ci) or rings.is_empty():
		return false
	var m := mesh_for(ci, of(ci), rings)
	if (m["indices"] as PackedInt32Array).is_empty():
		return true
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), m["indices"], m["points"], m["colors"])
	return true

## Color medio (para exportar a formatos sin mallas).
static func average_color(d: Dictionary) -> Color:
	var cs: PackedColorArray = d.get("colors", PackedColorArray())
	if cs.is_empty():
		return Color.WHITE
	var acc := Vector4.ZERO
	for c in cs:
		acc += Vector4(c.r, c.g, c.b, c.a)
	acc /= cs.size()
	return Color(acc.x, acc.y, acc.z, acc.w)
