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
static func clean_ring(r: PackedVector2Array, eps: float = 0.05) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in r:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > eps * eps:
			out.append(p)
	if out.size() > 2 and out[0].distance_squared_to(out[out.size() - 1]) <= eps * eps:
		out.remove_at(out.size() - 1)
	# colineales
	var i := 0
	while out.size() > 3 and i < out.size():
		var a := out[(i - 1 + out.size()) % out.size()]
		var b := out[i]
		var c := out[(i + 1) % out.size()]
		if absf((b - a).cross(c - b)) < 1e-4 * maxf(1.0, (c - a).length()):
			out.remove_at(i)
		else:
			i += 1
	return out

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
		var rings: Array = []
		for r in pc.get("rings", []):
			var c := clean_ring(r)
			if c.size() >= 3 and absf(_area(c)) > 0.5:
				rings.append(c)
		if rings.is_empty():
			continue
		rings = orient(rings)
		var d := depth * float(pc.get("depth_scale", 1.0))
		# orden de capas: lo de arriba sale un poco por delante (sin parpadeo)
		var z0 := float(pc.get("z", 0.0)) * maxf(0.6, depth * 0.012)
		var arrays := _piece(rings, d, bev_req, segs_req, z0)
		if arrays.is_empty():
			continue
		_add_uv(arrays, pc)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, piece_material(pc, mat_key))
	return mesh

## Material de una pieza: su color o su DEGRADADO (la textura del degradado
## de la figura, con UV en el espacio de la figura: sigue por las paredes).
## Caché de materiales: al rehacer la malla (arrastrar un número) se
## reutilizan; un material nuevo en cada cambio costaba ~250 ms en la GPU.
static var _mat_cache := {}

static func piece_material(pc: Dictionary, key: String) -> StandardMaterial3D:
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

static func _piece(rings: Array, depth: float, bevel_req: float, segs: int, z0: float) -> Array:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var zf := depth * 0.5
	# El bisel no puede pasar de media profundidad ni de una fracción de la
	# pieza más estrecha (si no, las paredes se cruzan).
	var bevel := clampf(bevel_req, 0.0, zf * 0.95)
	# Grosor de la pieza ≈ 2·área / perímetro (un círculo: su radio; una
	# banda —un trazo—: su ancho). El bisel no pasa de ~1/3: si no, en las
	# piezas finas las paredes se cruzan.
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
	var cap_rings: Array = []
	for r in rings:
		var ring: PackedVector2Array = r
		var n := ring.size()
		# normales de arista (salen del material) y de vértice
		var en := PackedVector2Array()
		en.resize(n)
		for i in n:
			var dd := ring[(i + 1) % n] - ring[i]
			en[i] = Vector2(dd.y, -dd.x).normalized()
		var vn := PackedVector2Array()
		var miter := PackedVector2Array()
		var soft := PackedByteArray()
		vn.resize(n)
		miter.resize(n)
		soft.resize(n)
		for i in n:
			var a := en[(i - 1 + n) % n]
			var b := en[i]
			var s := (a + b)
			s = s.normalized() if s.length_squared() > 1e-8 else b
			vn[i] = s
			soft[i] = 1 if a.dot(b) >= SHARP_DOT else 0
			miter[i] = s / maxf(s.dot(b), 0.35)
		# anillo del contorno de cada paso del perfil
		var level_pts: Array = []
		for pr in prof:
			var lp := PackedVector2Array()
			lp.resize(n)
			for i in n:
				lp[i] = ring[i] - miter[i] * float(pr[0])
			level_pts.append(lp)
		# franjas entre pasos (normales por vértice; duplicadas en aristas vivas)
		for L in prof.size() - 1:
			var A: PackedVector2Array = level_pts[L]
			var B: PackedVector2Array = level_pts[L + 1]
			var pa: Array = prof[L]
			var pb: Array = prof[L + 1]
			for i in n:
				var j := (i + 1) % n
				var ni_2 := vn[i] if soft[i] else en[i]
				var nj_2 := vn[j] if soft[j] else en[i]
				var base := verts.size()
				verts.append(_v(A[i], float(pa[1]) + z0)); norms.append(_n(ni_2 * float(pa[2]), float(pa[3])))
				verts.append(_v(A[j], float(pa[1]) + z0)); norms.append(_n(nj_2 * float(pa[2]), float(pa[3])))
				verts.append(_v(B[j], float(pb[1]) + z0)); norms.append(_n(nj_2 * float(pb[2]), float(pb[3])))
				verts.append(_v(B[i], float(pb[1]) + z0)); norms.append(_n(ni_2 * float(pb[2]), float(pb[3])))
				_quad(idx, verts, base, _n(en[i], 0.0))
		cap_rings.append(level_pts[0])
	# tapas (con huecos): frontal +z, trasera -z
	var tm := _triangulate(cap_rings)
	var cp: PackedVector2Array = tm["points"]
	var ci: PackedInt32Array = tm["indices"]
	for side in [1.0, -1.0]:
		var base := verts.size()
		for q in cp:
			verts.append(_v(q, side * zf + z0))
			norms.append(Vector3(0, 0, side))
		for t in range(0, ci.size(), 3):
			_tri(idx, verts, base + ci[t], base + ci[t + 1], base + ci[t + 2], Vector3(0, 0, side))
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
	if node is Node2D and node != root and (node is VectorShape or node is Path2D):
		_add_shape(node, root, out, order)
	elif node == root and (node is VectorShape or node is Path2D):
		_add_shape(node, root, out, order)
	for c in node.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			pieces_of(c, root, out, order)
	return out

static func _add_shape(n: Node2D, root: Node2D, out: Array, order: Array) -> void:
	var xf: Transform2D = root.global_transform.affine_inverse() * n.global_transform
	var rings: Array = []
	var closed := true
	if n is VectorPath:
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
	if closed and (fill.a > 0.0 or has_grad):
		var piece := {"rings": rings_t, "color": fill if fill.a > 0.0 else Color.WHITE, "z": z, "node": n, "prop": "fill_color"}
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
			out.append({"rings": srings, "color": sc, "z": z + 0.5, "depth_scale": 1.0, "node": n, "prop": "stroke_color"})
