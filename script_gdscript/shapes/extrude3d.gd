# =============================================================================
# RUTA: res://script_gdscript/shapes/extrude3d.gd
# VECTOR → 3D REAL (0.2.6). De los contornos 2D de una figura (con huecos,
# regla par-impar) sale una malla 3D cerrada:
#   · cara frontal y trasera (triangulación con huecos, nativa);
#   · paredes laterales;
#   · BISEL redondeado (cuarto de círculo, N segmentos) delante y detrás.
# Normales suaves en las curvas y aristas vivas en las esquinas (> 35°).
# Unidades: píxeles del lienzo (x a la derecha, y ARRIBA en 3D, z hacia la
# cámara). Cada pieza (color) es una superficie con su material.
# =============================================================================
extends RefCounted

const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const Patterns = preload("res://script_gdscript/shapes/patterns.gd")

## Materiales: [rugosidad, metálico, clearcoat, especular]. El brillo
## especular moderado: un reflejo fuerte en la cara frontal la quemaba a
## blanco (el color del diseño tiene que verse).
const MATERIALS := {
	"matte": [0.9, 0.0, 0.0, 0.15],
	"glossy": [0.5, 0.0, 0.0, 0.22],
	"metal": [0.42, 0.8, 0.0, 0.35],
	"plastic": [0.62, 0.0, 0.0, 0.25],
}
const SHARP_DOT := 0.82   # cos(35°): más giro que esto = arista viva

static func _area(r: PackedVector2Array) -> float:
	var a := 0.0
	var n := r.size()
	for i in n:
		var p := r[i]
		var q := r[(i + 1) % n]
		a += p.x * q.y - q.x * p.y
	return a * 0.5

## Quita puntos repetidos / casi alineados (menos vértices, mismas formas).
## Una sola pasada (antes remove_at dentro del bucle: O(n²) con miles de nodos).
static func clean_ring(r: PackedVector2Array, eps: float = 0.05) -> PackedVector2Array:
	var out := PackedVector2Array()
	var e2 := eps * eps
	for p in r:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > e2:
			out.append(p)
	if out.size() > 2 and out[0].distance_squared_to(out[out.size() - 1]) <= e2:
		out.remove_at(out.size() - 1)
	if out.size() <= 3:
		return out
	var keep := PackedVector2Array()
	var n := out.size()
	for i in n:
		var a := keep[keep.size() - 1] if not keep.is_empty() else out[n - 1]
		var b := out[i]
		var c := out[(i + 1) % n]
		if absf((b - a).cross(c - b)) >= 1e-4 * maxf(1.0, (c - a).length()):
			keep.append(b)
	return keep if keep.size() >= 3 else out

## Simplifica un anillo cerrado (Ramer-Douglas-Peucker) con tolerancia `tol`
## en píxeles: las curvas horneadas traen miles de puntos que no se ven.
static func simplify_ring(r: PackedVector2Array, tol: float) -> PackedVector2Array:
	var n := r.size()
	if n <= 8 or tol <= 0.0:
		return r
	# partir por el punto más lejano del primero (dos polilíneas abiertas)
	var far := 0
	var fd := -1.0
	for i in n:
		var d := r[0].distance_squared_to(r[i])
		if d > fd:
			fd = d
			far = i
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[far] = 1
	var t2 := tol * tol
	var stack: Array[Vector2i] = [Vector2i(0, far), Vector2i(far, n)]
	while not stack.is_empty():
		var seg: Vector2i = stack.pop_back()
		var a := r[seg.x]
		var b := r[seg.y % n]
		var ab := b - a
		var L2 := ab.length_squared()
		var best := -1
		var bd := t2
		for i in range(seg.x + 1, seg.y):
			var ap := r[i] - a
			var d2: float
			if L2 < 1e-12:
				d2 = ap.length_squared()
			else:
				var cr := ab.cross(ap)
				d2 = cr * cr / L2
			if d2 > bd:
				bd = d2
				best = i
		if best >= 0:
			keep[best] = 1
			stack.append(Vector2i(seg.x, best))
			stack.append(Vector2i(best, seg.y))
	var out := PackedVector2Array()
	for i in n:
		if keep[i]:
			out.append(r[i])
	return out if out.size() >= 3 else r

## Orienta los anillos: exteriores con área > 0, huecos con área < 0 (par-impar
## por anidamiento). Así la normal (d.y, -d.x) siempre sale del material.
static func orient(rings: Array) -> Array:
	var out: Array = []
	var n := rings.size()
	for i in n:
		var r: PackedVector2Array = rings[i]
		if r.size() < 3:
			continue
		var probe := r[0]
		var depth := 0
		for j in n:
			if j != i and (rings[j] as PackedVector2Array).size() >= 3 and Geometry2D.is_point_in_polygon(probe, rings[j]):
				depth += 1
		var hole := depth % 2 == 1
		var a := _area(r)
		if (a < 0.0) != hole:
			r = r.duplicate()
			r.reverse()
		out.append(r)
	return out

## Malla de varias piezas: `pieces` = [{rings: [PackedVector2Array], color}].
## `p`: {depth, bevel, segments, material}.
static func build(pieces: Array, p: Dictionary) -> ArrayMesh:
	if String(p.get("mode", "extrude")) == "revolve":
		return build_revolve(pieces, p)
	var mesh := ArrayMesh.new()
	var depth := maxf(0.5, float(p.get("depth", 40.0)))
	var mat_key := String(p.get("material", "glossy"))
	var bshape := String(p.get("bevel_shape", "round"))
	var segs_req := int(p.get("segments", 4))
	if bshape == "flat":
		segs_req = 1
	var bev_req := 0.0 if bshape == "none" else float(p.get("bevel", 4.0))
	for pc in pieces:
		var prep := _prepared(pc)
		var rings: Array = prep["rings"]
		if rings.is_empty():
			continue
		var d := depth * float(pc.get("depth_scale", 1.0))
		# orden de capas: lo de arriba sale un poco por delante (sin parpadeo)
		var z0 := float(pc.get("z", 0.0)) * maxf(0.6, depth * 0.012)
		var arrays := _piece(rings, d, bev_req, segs_req, z0, prep)
		if arrays.is_empty():
			continue
		_add_uv(arrays, pc)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, piece_material(pc, mat_key))
	return mesh

## RENDIMIENTO: lo que no depende de profundidad / bisel se prepara UNA vez
## por contorno (limpiar, simplificar, orientar y triangular la tapa) y se
## guarda en caché: arrastrar «Profundidad» o «Bisel» solo rehace paredes.
static var _prep_cache := {}

static func _prepared(pc: Dictionary) -> Dictionary:
	var src: Array = pc.get("rings", [])
	var key := hash(src)
	var hit = _prep_cache.get(key)
	if hit is Dictionary:
		return hit
	if _prep_cache.size() > 128:
		_prep_cache.clear()
	var bb := Rect2()
	var first := true
	for r in src:
		for q in (r as PackedVector2Array):
			if first:
				bb = Rect2(q, Vector2.ZERO)
				first = false
			else:
				bb = bb.expand(q)
	# tolerancia ≈ un cuarto de píxel en un dibujo de 1000 px (invisible)
	var tol := clampf(bb.size.length() * 0.00025, 0.08, 0.6)
	var rings: Array = []
	for r in src:
		var c := simplify_ring(clean_ring(r), tol)
		if c.size() >= 3 and absf(_area(c)) > 0.5:
			rings.append(c)
	if not rings.is_empty():
		rings = orient(rings)
	var out := {"rings": rings}
	if not rings.is_empty():
		var tm := _triangulate(rings)
		# ¿la triangulación usa los puntos de los anillos en su orden? Entonces
		# sirve también para la tapa encogida por el bisel (misma topología).
		var cp: PackedVector2Array = tm["points"]
		var total := 0
		for r in rings:
			total += (r as PackedVector2Array).size()
		var same := cp.size() == total
		if same:
			var k := 0
			for r in rings:
				for q in (r as PackedVector2Array):
					if not cp[k].is_equal_approx(q):
						same = false
						break
					k += 1
				if not same:
					break
		out["cap"] = tm
		out["cap_same"] = same
	_prep_cache[key] = out
	return out

## Material de una pieza: su color o su DEGRADADO (la textura del degradado
## de la figura, con UV en el espacio de la figura: sigue por las paredes).
## Caché de materiales: al rehacer la malla (arrastrar un número) se
## reutilizan; un material nuevo en cada cambio costaba ~250 ms en la GPU.
static var _mat_cache := {}

static func piece_material(pc: Dictionary, key: String) -> StandardMaterial3D:
	if pc.get("pattern") is Dictionary:
		var pm := pattern_material(pc["pattern"], key)
		if pm:
			return pm
	var tex = pc.get("tex")
	var col: Color = pc.get("color", Color.WHITE)
	var ck := "%s|%s|%d" % [col.to_html(true), key, (tex as Object).get_instance_id() if tex is Texture2D else 0]
	var cached = _mat_cache.get(ck)
	if cached is StandardMaterial3D:
		return cached
	if _mat_cache.size() > 512:
		_mat_cache.clear()
	var m := material(col, key)
	_mat_cache[ck] = m
	if tex is Texture2D:
		m.albedo_texture = tex
		m.albedo_color = Color(1, 1, 1, m.albedo_color.a)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	return m

## PATRÓN como TEXTURA 3D: proyección triplanar en el espacio del objeto
## (unidades = px del lienzo): el motivo se repite igual en la cara, las
## paredes y el bisel, sin estirarse, con su escala del lienzo.
## `f` = {id, scale, rot, off, opacity} (como el meta fill_pattern).
static func pattern_material(f: Dictionary, key: String, unit: float = 1.0) -> StandardMaterial3D:
	var id := String(f.get("id", ""))
	var def := Patterns.get_def(id)
	if def.is_empty():
		return null
	var sc := maxf(float(f.get("scale", 1.0)), 0.001)
	var ck := "pat|%s|%d|%s|%.4f|%.4f" % [id, int(def.get("rev", 0)), key, sc, unit]
	var cached = _mat_cache.get(ck)
	if cached is StandardMaterial3D:
		return cached
	var tex := Patterns.texture(id, 2.0 * sc)
	if tex == null:
		return null
	var m := material(Color.WHITE, key)
	m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.texture_repeat = true
	m.uv1_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	var t := Patterns.tile_size(def) * sc / maxf(unit, 1e-6)
	m.uv1_scale = Vector3(1.0 / maxf(t.x, 1e-4), 1.0 / maxf(t.y, 1e-4), 1.0 / maxf(t.x, 1e-4))
	var off = f.get("off", [0.0, 0.0])
	if off is Array and (off as Array).size() >= 2:
		m.uv1_offset = Vector3(-float(off[0]) / maxf(t.x * unit, 1e-4), -float(off[1]) / maxf(t.y * unit, 1e-4), 0.0)
	var op := clampf(float(f.get("opacity", 1.0)), 0.0, 1.0)
	if op < 0.999:
		m.albedo_color.a = op
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if _mat_cache.size() > 512:
		_mat_cache.clear()
	_mat_cache[ck] = m
	return m

## UV del degradado: cada vértice → su punto 2D por la transformación de la
## pieza (espacio de la figura normalizado a su caja).
static func _add_uv(arrays: Array, pc: Dictionary) -> void:
	if not (pc.get("tex") is Texture2D):
		return
	var uvx: Transform2D = pc.get("uv_xf", Transform2D.IDENTITY)
	var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv := PackedVector2Array()
	uv.resize(vs.size())
	var rev := bool(pc.get("revolve", false))
	var ax := float(pc.get("_axis", 0.0))
	for i in vs.size():
		var q: Vector3 = vs[i]
		var p2 := Vector2(ax + Vector2(q.x, q.z).length(), -q.y) if rev else Vector2(q.x, -q.y)
		uv[i] = uvx * p2
	arrays[Mesh.ARRAY_TEX_UV] = uv

## REVOLUCIÓN (como Illustrator): cada contorno gira alrededor de un eje
## vertical. p: {angle (°), axis (px a la izquierda del borde izquierdo),
## sides, material}. Con ángulo < 360 se cierran los extremos.
static func build_revolve(pieces: Array, p: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var ang := deg_to_rad(clampf(float(p.get("angle", 360.0)), 1.0, 360.0))
	var sides := clampi(int(p.get("sides", 48)), 6, 256)
	var full := ang >= TAU - 0.001
	var minx := INF
	for pc in pieces:
		for r in pc.get("rings", []):
			for q in (r as PackedVector2Array):
				minx = minf(minx, q.x)
	if minx == INF:
		return mesh
	var axis := minx - maxf(0.0, float(p.get("axis", 0.0)))
	var mat_key := String(p.get("material", "glossy"))
	for pc in pieces:
		var rings: Array = []
		for r in pc.get("rings", []):
			var c := clean_ring(r)
			if c.size() >= 3 and absf(_area(c)) > 0.5:
				rings.append(c)
		if rings.is_empty():
			continue
		rings = orient(rings)
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var idx := PackedInt32Array()
		for ring in rings:
			var rr: PackedVector2Array = ring
			var n := rr.size()
			var en := PackedVector2Array()
			en.resize(n)
			for i in n:
				var dd := rr[(i + 1) % n] - rr[i]
				en[i] = Vector2(dd.y, -dd.x).normalized()
			for i in n:
				var j := (i + 1) % n
				var e0 := en[(i - 1 + n) % n]
				var ni := (e0 + en[i]).normalized() if e0.dot(en[i]) >= SHARP_DOT else en[i]
				var nj := (en[i] + en[j]).normalized() if en[i].dot(en[j]) >= SHARP_DOT else en[i]
				for k in sides:
					var t1 := ang * k / sides
					var t2 := ang * (k + 1) / sides
					var base := verts.size()
					for pr in [[rr[i], ni, t1], [rr[j], nj, t1], [rr[j], nj, t2], [rr[i], ni, t2]]:
						var p2: Vector2 = pr[0]
						var rad := p2.x - axis
						var th: float = pr[2]
						verts.append(Vector3(rad * cos(th), -p2.y, rad * sin(th)))
						var nn: Vector2 = pr[1]
						norms.append(Vector3(nn.x * cos(th), -nn.y, nn.x * sin(th)).normalized())
					var tm2 := (t1 + t2) * 0.5
					_quad(idx, verts, base, Vector3(en[i].x * cos(tm2), -en[i].y, en[i].x * sin(tm2)))
		if not full:
			var tm := _triangulate(rings)
			var cp: PackedVector2Array = tm["points"]
			var ci: PackedInt32Array = tm["indices"]
			for th in [0.0, ang]:
				var base := verts.size()
				var nrm := Vector3(sin(th), 0, -cos(th)) * (1.0 if th == 0.0 else -1.0)
				for q in cp:
					var rad := q.x - axis
					verts.append(Vector3(rad * cos(th), -q.y, rad * sin(th)))
					norms.append(nrm)
				for t in range(0, ci.size(), 3):
					_tri(idx, verts, base + ci[t], base + ci[t + 1], base + ci[t + 2], nrm)
		if idx.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_INDEX] = idx
		var pc2: Dictionary = pc.duplicate()
		pc2["revolve"] = true
		pc2["_axis"] = axis
		_add_uv(arr, pc2)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, piece_material(pc, mat_key))
	return mesh

static func material(col: Color, key: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var spec: Array = MATERIALS.get(key, MATERIALS["glossy"])
	m.albedo_color = Color(col.r, col.g, col.b, 1.0)
	m.roughness = spec[0]
	m.metallic = spec[1]
	m.metallic_specular = spec[3]
	if float(spec[2]) > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = spec[2]
		m.clearcoat_roughness = 0.2
	if col.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = col.a
	return m

## 2D (y abajo) → 3D (y arriba).
static func _v(p: Vector2, z: float) -> Vector3:
	return Vector3(p.x, -p.y, z)

static func _n(n2: Vector2, nz: float) -> Vector3:
	return Vector3(n2.x, -n2.y, nz).normalized()

static func _piece(rings: Array, depth: float, bevel_req: float, segs: int, z0: float, prep: Dictionary = {}) -> Array:
	var zf := depth * 0.5
	# El bisel no puede pasar de media profundidad ni de una fracción de la
	# pieza más estrecha (si no, las paredes se cruzan).
	var bevel := clampf(bevel_req, 0.0, zf * 0.95)
	# Grosor de la pieza ≈ 2·área / perímetro (un círculo: su radio; una
	# banda —un trazo—: su ancho). El bisel no pasa de ~1/3.
	var area := 0.0
	var per := 0.0
	for r in rings:
		area += _area(r)
		var rr: PackedVector2Array = r
		for i in rr.size():
			per += rr[i].distance_to(rr[(i + 1) % rr.size()])
	var thick := 2.0 * absf(area) / maxf(per, 0.001)
	bevel = minf(bevel, thick * 0.3)
	segs = clampi(segs, 1, 12) if bevel > 0.01 else 0
	# perfil: [inset, z, nf (peso normal plano), nz]
	var prof: Array = []
	if segs == 0:
		prof = [[0.0, zf, 1.0, 0.0], [0.0, -zf, 1.0, 0.0]]
	else:
		for k in segs + 1:
			var ph := PI * 0.5 * k / segs
			prof.append([bevel - bevel * sin(ph), (zf - bevel) + bevel * cos(ph), sin(ph), cos(ph)])
		for k in range(segs, -1, -1):
			var ph := PI * 0.5 * k / segs
			prof.append([bevel - bevel * sin(ph), -((zf - bevel) + bevel * cos(ph)), sin(ph), -cos(ph)])
	var nl := prof.size()
	# tamaño total (reservado de una vez: sin append en el bucle)
	var nverts := 0
	var nidx := 0
	var ring_info: Array = []
	for r in rings:
		var ring: PackedVector2Array = r
		var n := ring.size()
		var en := PackedVector2Array()
		en.resize(n)
		for i in n:
			var dd := ring[(i + 1) % n] - ring[i]
			en[i] = Vector2(dd.y, -dd.x).normalized()
		var vn := PackedVector2Array()
		var miter := PackedVector2Array()
		vn.resize(n)
		miter.resize(n)
		# por vértice: hueco donde empieza su arista y donde acaba la anterior
		# (iguales si es suave; dos vértices si es arista viva)
		var start_slot := PackedInt32Array()
		var end_slot := PackedInt32Array()
		start_slot.resize(n)
		end_slot.resize(n)
		var slot_n := PackedVector2Array()   # normal 2D de cada hueco
		var slot_v := PackedInt32Array()     # vértice del anillo de cada hueco
		for i in n:
			var a := en[(i - 1 + n) % n]
			var b := en[i]
			var s := a + b
			s = s.normalized() if s.length_squared() > 1e-8 else b
			vn[i] = s
			miter[i] = s / maxf(s.dot(b), 0.35)
			if a.dot(b) >= SHARP_DOT:
				end_slot[i] = slot_n.size()
				start_slot[i] = slot_n.size()
				slot_n.append(s)
				slot_v.append(i)
			else:
				end_slot[i] = slot_n.size()
				slot_n.append(a)
				slot_v.append(i)
				start_slot[i] = slot_n.size()
				slot_n.append(b)
				slot_v.append(i)
		var m := slot_n.size()
		ring_info.append({"ring": ring, "n": n, "m": m, "miter": miter, "ss": start_slot, "es": end_slot, "sn": slot_n, "sv": slot_v, "base": nverts})
		nverts += m * nl
		nidx += (nl - 1) * n * 6
	var tm: Dictionary = {}
	var cap_same := bool(prep.get("cap_same", false))
	if cap_same:
		tm = prep["cap"]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(nverts)
	norms.resize(nverts)
	idx.resize(nidx)
	var ii := 0
	var cap_rings: Array = []
	for info in ring_info:
		var ring: PackedVector2Array = info["ring"]
		var n: int = info["n"]
		var m: int = info["m"]
		var miter: PackedVector2Array = info["miter"]
		var ss: PackedInt32Array = info["ss"]
		var es: PackedInt32Array = info["es"]
		var sn: PackedVector2Array = info["sn"]
		var sv: PackedInt32Array = info["sv"]
		var base: int = info["base"]
		var cap := PackedVector2Array()
		cap.resize(n)
		for L in nl:
			var pr: Array = prof[L]
			var ins := float(pr[0])
			var z := float(pr[1]) + z0
			var nf := float(pr[2])
			var nz := float(pr[3])
			var o := base + L * m
			for k in m:
				var vi := sv[k]
				var p2 := ring[vi] - miter[vi] * ins
				verts[o + k] = Vector3(p2.x, -p2.y, z)
				var q := sn[k] * nf
				norms[o + k] = Vector3(q.x, -q.y, nz).normalized()
			if L == 0:
				for i in n:
					cap[i] = ring[i] - miter[i] * ins
		cap_rings.append(cap)
		# giro de los triángulos: el mismo en todo el anillo (se mide una vez)
		var flip := false
		for i in n:
			var j := (i + 1) % n
			var a3 := verts[base + ss[i]]
			var b3 := verts[base + es[j]]
			var c3 := verts[base + m + es[j]]
			var g := (b3 - a3).cross(c3 - a3)
			if g.length_squared() > 1e-12:
				var want := Vector3(sn[ss[i]].x, -sn[ss[i]].y, 0.0)
				flip = g.dot(want) > 0.0
				break
		for L in nl - 1:
			var o0 := base + L * m
			var o1 := o0 + m
			for i in n:
				var j := (i + 1) % n
				var a := o0 + ss[i]
				var b := o0 + es[j]
				var c := o1 + es[j]
				var d := o1 + ss[i]
				if flip:
					idx[ii] = a; idx[ii + 1] = c; idx[ii + 2] = b
					idx[ii + 3] = a; idx[ii + 4] = d; idx[ii + 5] = c
				else:
					idx[ii] = a; idx[ii + 1] = b; idx[ii + 2] = c
					idx[ii + 3] = a; idx[ii + 4] = c; idx[ii + 5] = d
				ii += 6
	# tapas (con huecos): frontal +z, trasera -z
	var cp: PackedVector2Array
	var ci: PackedInt32Array
	if cap_same:
		cp = PackedVector2Array()
		for c in cap_rings:
			cp.append_array(c)
		ci = tm["indices"]
	else:
		tm = _triangulate(cap_rings)
		cp = tm["points"]
		ci = tm["indices"]
	if ci.size() >= 3:
		# orientación de la triangulación (constante): la del primer triángulo útil
		var ccw := true
		for t in range(0, ci.size(), 3):
			var cr := (cp[ci[t + 1]] - cp[ci[t]]).cross(cp[ci[t + 2]] - cp[ci[t]])
			if absf(cr) > 1e-9:
				ccw = cr > 0.0
				break
		for side in [1.0, -1.0]:
			var vb := verts.size()
			var cn := cp.size()
			verts.resize(vb + cn)
			norms.resize(vb + cn)
			var zc: float = side * zf + z0
			var nrm := Vector3(0, 0, side)
			for k in cn:
				verts[vb + k] = Vector3(cp[k].x, -cp[k].y, zc)
				norms[vb + k] = nrm
			# 2D ccw con y invertida → horario visto desde +z; Godot dibuja de
			# frente lo horario. Trasera al revés.
			var keep_order: bool = ccw == (side > 0.0)
			var ib := idx.size()
			idx.resize(ib + ci.size())
			for t in range(0, ci.size(), 3):
				idx[ib + t] = vb + ci[t]
				if keep_order:
					idx[ib + t + 1] = vb + ci[t + 1]
					idx[ib + t + 2] = vb + ci[t + 2]
				else:
					idx[ib + t + 1] = vb + ci[t + 2]
					idx[ib + t + 2] = vb + ci[t + 1]
	if idx.is_empty():
		return []
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	return arr

static func _bounds(r: PackedVector2Array) -> Rect2:
	var bb := Rect2(r[0], Vector2.ZERO)
	for q in r:
		bb = bb.expand(q)
	return bb

## Triángulo con el giro que Godot dibuja de frente (horario visto desde
## la normal deseada).
static func _tri(idx: PackedInt32Array, v: PackedVector3Array, a: int, b: int, c: int, want: Vector3) -> void:
	var g := (v[b] - v[a]).cross(v[c] - v[a])
	if g.dot(want) > 0.0:
		idx.append(a); idx.append(c); idx.append(b)
	else:
		idx.append(a); idx.append(b); idx.append(c)

static func _quad(idx: PackedInt32Array, v: PackedVector3Array, base: int, want: Vector3) -> void:
	_tri(idx, v, base, base + 1, base + 2, want)
	_tri(idx, v, base, base + 2, base + 3, want)

## Triangulación par-impar con huecos (nativa si está; si no, cada anillo
## exterior sin sus huecos, mejor que nada).
static func _triangulate(rings: Array) -> Dictionary:
	var io: Object = StrokeGeom._native_geom()
	if io != null and io.has_method("fill_mesh"):
		var m: Dictionary = io.fill_mesh(rings, true)
		if (m.get("indices", PackedInt32Array()) as PackedInt32Array).size() >= 3:
			return m
	var pts := PackedVector2Array()
	var ind := PackedInt32Array()
	for r in rings:
		if _area(r) <= 0.0:
			continue
		var t := Geometry2D.triangulate_polygon(r)
		var b := pts.size()
		pts.append_array(r)
		for k in t:
			ind.append(b + k)
	return {"points": pts, "indices": ind}

# ── contornos desde los objetos del lienzo ───────────────────────────────────

## Piezas 3D de `node` (figura, trazado o grupo) en el espacio local de
## `root`: [{rings, color, z}]. Relleno y trazo (el trazo como anillo con su
## grosor, un poco por delante).
static func pieces_of(node: Node, root: Node2D, out: Array = [], order: Array = [0]) -> Array:
	if not (node is CanvasItem) or not (node as CanvasItem).visible:
		return out
	var is_text := node is Node2D and String(node.get_meta("shape_type", "")).begins_with("text")
	if is_text:
		_add_text(node, root, out, order)
		return out   # sus hijos son la etiqueta y el editor: ya están incluidos
	if node is Line2D and not String(node.name).begins_with("_"):
		_add_brush(node, root, out, order)
		return out   # su hijo StrokeRender es solo el dibujo
	if node is Node2D and node != root and (node is VectorShape or node is Path2D):
		_add_shape(node, root, out, order)
	elif node == root and (node is VectorShape or node is Path2D):
		_add_shape(node, root, out, order)
	for c in node.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			pieces_of(c, root, out, order)
	return out

## TEXTO → 3D: los contornos reales de las letras (los mismos que usan las
## sombras de luz), con los huecos de «o», «a», «e»… resueltos por Clipper.
static func _add_text(n: Node2D, root: Node2D, out: Array, order: Array) -> void:
	var lb = n.get_node_or_null("DisplayLabel")
	if lb == null or not lb.has_method("shadow_polygons"):
		return
	var xf: Transform2D = root.global_transform.affine_inverse() * n.global_transform * (lb as Control).get_transform()
	var rings: Array = []
	# Contornos reales (con los huecos de «o», «a», «d»… aparte); los de
	# shadow_polygons() vienen triangulados y el 3D rellenaba los huecos.
	var src: Array = lb.glyph_contours() if lb.has_method("glyph_contours") else lb.shadow_polygons()
	for p in src:
		var rr: PackedVector2Array = xf * (p as PackedVector2Array)
		if rr.size() >= 3:
			rings.append(rr)
	if rings.is_empty():
		return
	var col: Color = n.get_meta("text_color", Color.BLACK)
	order[0] += 1
	out.append({"rings": rings, "color": col, "z": float(order[0]), "node": n, "prop": ""})

## TRAZO DE PINCEL → 3D: la banda del trazo (su grosor) con extremos y
## uniones redondeados, del color del trazo.
static func _add_brush(l: Line2D, root: Node2D, out: Array, order: Array) -> void:
	if l.points.size() < 2:
		return
	var xf: Transform2D = root.global_transform.affine_inverse() * l.global_transform
	var half := maxf(l.width, 1.0) * 0.5
	var rings: Array = []
	for o in Geometry2D.offset_polyline(l.points, half, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
		var rr: PackedVector2Array = xf * o
		if rr.size() >= 3:
			rings.append(rr)
	if rings.is_empty():
		return
	order[0] += 1
	out.append({"rings": rings, "color": l.default_color, "z": float(order[0]), "node": l, "prop": "default_color"})

static func _add_shape(n: Node2D, root: Node2D, out: Array, order: Array) -> void:
	var xf: Transform2D = root.global_transform.affine_inverse() * n.global_transform
	var rings: Array = []
	var closed := true
	if "closed" in n:
		closed = bool(n.get("closed"))
	if PathFx.node_has(n):
		# EFECTOS DE FORMA (onda, zigzag, arco, repetición…): la extrusión
		# sigue la forma CON sus efectos, como se ve en el lienzo
		for r in PathFx.effective_geometry(n):
			if (r as PackedVector2Array).size() >= 3:
				rings.append(r)
		if PathFx._own_offset(PathFx.active(n.get("effects") if "effects" in n else [])):
			closed = true
	elif n is VectorPath:
		var vp: VectorPath = n
		closed = bool(vp.get("closed")) if "closed" in vp else true
		var main: PackedVector2Array = VectorPath.closed_points(vp.curve) if closed else vp.curve.get_baked_points()
		rings.append(main)
		if "subpaths" in vp:
			for sc in vp.subpaths:
				if sc:
					rings.append(VectorPath.closed_points(sc))
	elif n.has_method("get_effect_points"):
		rings.append(n.get_effect_points())
	var rings_t: Array = []
	for r in rings:
		var rr: PackedVector2Array = xf * (r as PackedVector2Array)
		if closed and rr.size() >= 3:
			# Contorno con «costura» (el anillo: exterior e interior unidos por
			# un corte de ancho cero) → exterior + hueco reales (Clipper).
			var u: Array = Geometry2D.merge_polygons(rr, rr)
			if u.size() >= 2:
				rings_t.append_array(u)
				continue
		rings_t.append(rr)
	var fill: Color = n.get("fill_color") if "fill_color" in n else Color(0, 0, 0, 0)
	var sw := float(n.get("stroke_width")) if "stroke_width" in n else 0.0
	var sc: Color = n.get("stroke_color") if "stroke_color" in n else Color(0, 0, 0, 0)
	var k := xf.get_scale().x
	order[0] += 1
	var z := float(order[0])    # orden de capas (build lo escala con la profundidad)
	var has_grad: bool = n.has_method("has_gradient_fill") and n.has_gradient_fill()
	var has_pat := Patterns.has_fill(n)
	if closed and (fill.a > 0.0 or has_grad or has_pat):
		var piece := {"rings": rings_t, "color": fill if fill.a > 0.0 else Color.WHITE, "z": z, "node": n, "prop": "fill_color"}
		if has_pat:
			# PATRÓN de la figura → textura del 3D (en px del lienzo, con la
			# escala del objeto)
			var pf: Dictionary = Patterns.fill_of(n).duplicate(true)
			pf["scale"] = float(pf.get("scale", 1.0)) * absf(k)
			piece["pattern"] = pf
		if has_grad and n.has_method("_ensure_grad_tex") and not rings.is_empty():
			var tex: Texture2D = n._ensure_grad_tex()
			var bb := _bounds(rings[0])
			if tex and bb.size.x > 0.001 and bb.size.y > 0.001:
				piece["tex"] = tex
				# pieza (espacio de root) → espacio de la figura → caja 0..1
				piece["uv_xf"] = Transform2D(0.0, Vector2(1.0 / bb.size.x, 1.0 / bb.size.y), 0.0, Vector2.ZERO) * Transform2D(0.0, -bb.position) * xf.affine_inverse()
		out.append(piece)
	if sw > 0.0 and sc.a > 0.0:
		var half := sw * 0.5 * absf(k)
		var srings: Array = []
		for r in rings_t:
			var rr: PackedVector2Array = r
			if rr.size() < 2:
				continue
			if closed:
				for o in Geometry2D.offset_polygon(rr, half, Geometry2D.JOIN_MITER):
					srings.append(o)
				for o in Geometry2D.offset_polygon(rr, -half, Geometry2D.JOIN_MITER):
					srings.append(o)
			else:
				for o in Geometry2D.offset_polyline(rr, half, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
					srings.append(o)
		if not srings.is_empty():
			var spc := {"rings": srings, "color": sc, "z": z + 0.5, "depth_scale": 1.0, "node": n, "prop": "stroke_color"}
			if Patterns.has_fill(n, "stroke"):
				var sf: Dictionary = Patterns.fill_of(n, "stroke").duplicate(true)
				sf["scale"] = float(sf.get("scale", 1.0)) * absf(k)
				spc["pattern"] = sf
			out.append(spc)
