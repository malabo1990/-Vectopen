# =============================================================================
# RUTA: res://script_gdscript/shapes/model_trace.gd
# CONTORNOS DE UN MODELO 3D → TRAZADOS (dibujo de línea desde la cámara).
# Vale para cualquier objeto 3D: maniquí, figura propia, extrusión o .glb.
#
#   · CONTORNO SUAVE: donde la superficie deja de mirar a la cámara. Se busca
#     DENTRO de cada triángulo (normal · vista = 0), así que la línea sale lisa
#     aunque la malla tenga facetas (Hertzmann y Zorin, 2000).
#   · ARISTAS: cantos con un ángulo mayor que el pedido, bordes abiertos y
#     fronteras entre piezas (iris, dientes…).
#   · OCULTAS: cada punto se compara con los triángulos que tiene delante.
#   · SILUETA: la mancha entera, con sus huecos, para rellenar.
# Todo se ajusta a curvas Bézier (curve_fit.gd). Coordenadas: las del objeto
# (centro en 0, 0).
# =============================================================================
extends RefCounted

const Fit = preload("res://script_gdscript/shapes/curve_fit.gd")
const Lib = preload("res://script_gdscript/shapes/art/art_lib.gd")
const RASTER := 900.0        # px del lado mayor para la silueta, como mucho
const MAX_TRIS := 400000
const TIGHT := 0.0028        # radio de un pliegue / tamaño del modelo

## Líneas y silueta en bruto. `opts`: detail (0..1), silhouette (bool).
static func trace(m: Node2D, opts := {}) -> Dictionary:
	var out := {"lines": [], "outline": [], "error": ""}
	var cam: Camera3D = m.get("_camera")
	var holder: Node3D = m.get("_model_container")
	if not is_instance_valid(cam) or not is_instance_valid(holder):
		out["error"] = "no model"
		return out
	var g := _geometry(m, holder, cam)
	if (g["tri"] as PackedInt32Array).is_empty():
		out["error"] = "no triangles" if not g["too_big"] else "too many triangles"
		return out
	if bool(opts.get("silhouette", true)):
		out["outline"] = _silhouette(g, m.size)
	out["lines"] = _lines(g, m.size, clampf(float(opts.get("detail", 0.5)), 0.0, 1.0))
	return out

# ── geometría vista desde la cámara ─────────────────────────────────────────
## at: posición 2D · eye: posición en la cámara · face: normal · vista (> 0 mira
## a la cámara) · pid: mismo número = mismo sitio · tri: triángulos.
static func _geometry(m: Node2D, holder: Node3D, cam: Camera3D) -> Dictionary:
	var at := PackedVector2Array()
	var eye := PackedVector3Array()
	var face := PackedFloat32Array()
	var norm := PackedVector3Array()
	var pid := PackedInt32Array()
	var tri := PackedInt32Array()
	var piece := PackedInt32Array()     # pieza de cada triángulo
	var spots := {}
	var ortho := cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var size: Vector2 = m.size
	# altura del encuadre a distancia 1 (Camera3D: KEEP_HEIGHT)
	var k := size.y / (cam.size if ortho else 2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	var inv := cam.global_transform.affine_inverse()
	var n_piece := 0
	for mi: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var mesh: Mesh = mi.mesh
		var xf := inv * mi.global_transform
		if mi.skin and mi.get_node_or_null(mi.skeleton) is Skeleton3D:
			var posed := mi.bake_mesh_from_current_skeleton_pose()
			if posed:
				mesh = posed
		var nxf := xf.basis.inverse().transposed()
		var flip := xf.basis.determinant() < 0.0
		for s in mesh.get_surface_count():
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var a := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				idx = PackedInt32Array(range(v.size()))
			if tri.size() + idx.size() > MAX_TRIS * 3:
				return {"tri": PackedInt32Array(), "too_big": true}
			if nrm.size() != v.size():
				nrm = _flat_normals(v, idx)
			var base := at.size()
			at.resize(base + v.size())
			eye.resize(base + v.size())
			face.resize(base + v.size())
			norm.resize(base + v.size())
			pid.resize(base + v.size())
			for i in v.size():
				var p := xf * v[i]
				var n := (nxf * nrm[i]).normalized()
				var w := 1.0 if ortho else maxf(-p.z, 0.001)
				eye[base + i] = p
				norm[base + i] = n
				at[base + i] = Vector2(p.x, -p.y) * (k / w)
				face[base + i] = n.z if ortho else -n.dot(p.normalized())
				var key := Vector3i((p * 20000.0).round())
				var id: int = spots.get(key, -1)
				if id < 0:
					id = spots.size()
					spots[key] = id
				pid[base + i] = id
			for t in range(0, idx.size(), 3):
				# Godot: la cara buena gira como el reloj
				tri.append(base + idx[t])
				tri.append(base + idx[t + (1 if flip else 2)])
				tri.append(base + idx[t + (2 if flip else 1)])
				piece.append(n_piece)
			n_piece += 1
	return {"at": at, "eye": eye, "face": face, "norm": norm, "pid": pid, "tri": tri, "piece": piece, "k": k, "ortho": ortho, "spots": spots.size(), "too_big": false}

static func _flat_normals(v: PackedVector3Array, idx: PackedInt32Array) -> PackedVector3Array:
	var n := PackedVector3Array()
	n.resize(v.size())
	for t in range(0, idx.size(), 3):
		var f := (v[idx[t + 2]] - v[idx[t]]).cross(v[idx[t + 1]] - v[idx[t]])
		for q in 3:
			n[idx[t + q]] += f
	return n

# ── silueta ──────────────────────────────────────────────────────────────────
## Anillos cerrados [puntos] de la mancha (fuera y huecos, en sentido contrario).
static func _silhouette(g: Dictionary, size: Vector2) -> Array:
	var at: PackedVector2Array = g["at"]
	var tri: PackedInt32Array = g["tri"]
	var eye: PackedVector3Array = g["eye"]
	var half := size * 0.5
	var box := Rect2()
	var first := true
	for i in at.size():
		if absf(at[i].x) < size.x and absf(at[i].y) < size.y:
			box = Rect2(at[i], Vector2.ZERO) if first else box.expand(at[i])
			first = false
	box = box.intersection(Rect2(-half, size))
	if first or box.size.x < 0.5 or box.size.y < 0.5:
		return []
	# al doble de fino y promediado: bordes suaves sin pedir una imagen a la GPU
	var r := clampf(maxf(box.size.x, box.size.y) * 1.5, 420.0, RASTER) * 2.0 / maxf(box.size.x, box.size.y)
	var nx := int(ceil(box.size.x * r / 2.0)) + 3
	var ny := int(ceil(box.size.y * r / 2.0)) + 3
	var W := nx * 2
	var H := ny * 2
	var cover := PackedByteArray()
	cover.resize(W * H)
	var off := Vector2(2, 2) - box.position * r
	# Lo que se sale del encuadre se corta ahí, con un margen vacío alrededor: si
	# la mancha tocaba el borde, su contorno quedaba abierto y no había silueta.
	var x1 := int(2.0 + box.size.x * r)
	var bottom := int(2.0 + box.size.y * r)
	for t in range(0, tri.size(), 3):
		var a := at[tri[t]] * r + off
		var b := at[tri[t + 1]] * r + off
		var c := at[tri[t + 2]] * r + off
		# de espaldas: lo tapa (o lo repite) la cara de delante
		if (b - a).cross(c - a) >= 0.0 or eye[tri[t]].z > -0.01 or eye[tri[t + 1]].z > -0.01 or eye[tri[t + 2]].z > -0.01:
			continue
		var y0 := maxi(int(ceil(minf(a.y, minf(b.y, c.y)) - 0.5)), 2)
		var y1 := mini(int(floor(maxf(a.y, maxf(b.y, c.y)) - 0.5)), bottom)
		for y in range(y0, y1 + 1):
			var yc := float(y) + 0.5
			var lo := INF
			var hi := -INF
			if (a.y <= yc) != (b.y <= yc):
				var x := a.x + (b.x - a.x) * (yc - a.y) / (b.y - a.y)
				lo = minf(lo, x)
				hi = maxf(hi, x)
			if (b.y <= yc) != (c.y <= yc):
				var x := b.x + (c.x - b.x) * (yc - b.y) / (c.y - b.y)
				lo = minf(lo, x)
				hi = maxf(hi, x)
			if (c.y <= yc) != (a.y <= yc):
				var x := c.x + (a.x - c.x) * (yc - c.y) / (a.y - c.y)
				lo = minf(lo, x)
				hi = maxf(hi, x)
			var row := y * W
			for x in range(maxi(int(ceil(lo - 0.5)), 2), mini(int(floor(hi - 0.5)), x1) + 1):
				cover[row + x] = 255
	var im := Image.create_from_data(W, H, false, Image.FORMAT_L8, cover)
	im.resize(nx, ny, Image.INTERPOLATE_BILINEAR)     # justo la mitad: la media de cada 4
	im.convert(Image.FORMAT_RF)
	var v := im.get_data().to_float32_array()
	var out: Array = []
	for c in Lib.contours(v, nx, ny, 0.5, Vector2.ONE * (2.0 / r), (Vector2.ONE - off) / r):
		if c[1] and absf(_area(c[0])) > size.x * size.y * 0.00004:
			out.append(c[0])
	return out

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a * 0.5

# ── líneas ───────────────────────────────────────────────────────────────────
static func _lines(g: Dictionary, size: Vector2, detail: float) -> Array:
	var eye: PackedVector3Array = g["eye"]
	var face: PackedFloat32Array = g["face"]
	var pid: PackedInt32Array = g["pid"]
	var tri: PackedInt32Array = g["tri"]
	var piece: PackedInt32Array = g["piece"]
	var limit := cos(deg_to_rad(lerpf(80.0, 22.0, detail)))
	var spots := int(g["spots"])
	var norm: PackedVector3Array = g["norm"]
	var box := AABB(eye[0], Vector3.ZERO)
	for p in eye:
		box = box.expand(p)
	var tight := box.get_longest_axis_size() * TIGHT
	var loose := {}                     # nodo → largo de su arista
	# aristas de los triángulos que se ven en algún punto
	var edge_of := {}
	var e_tri := PackedInt32Array()     # arista → 2 triángulos (−1: no hay)
	var normals := PackedVector3Array()
	@warning_ignore("integer_division")
	var n_tri := tri.size() / 3
	normals.resize(n_tri)
	var points := {}                    # nodo → posición en la cámara
	var links: Array = [{}, {}]         # suaves / aristas: nodo → vecinos
	for t in n_tri:
		var i := t * 3
		var a := tri[i]
		var b := tri[i + 1]
		var c := tri[i + 2]
		if face[a] <= 0.0 and face[b] <= 0.0 and face[c] <= 0.0:
			continue
		normals[t] = (eye[b] - eye[a]).cross(eye[c] - eye[a]).normalized()
		var cut := PackedInt64Array()
		for q in 3:
			var u := tri[i + q]
			var w := tri[i + (q + 1) % 3]
			var pu := pid[u]
			var pw := pid[w]
			if pu == pw:
				continue
			var key := mini(pu, pw) * spots + maxi(pu, pw)
			var e: int = edge_of.get(key, -1)
			if e < 0:
				@warning_ignore("integer_division")
				e = e_tri.size() / 2
				edge_of[key] = e
				e_tri.append(i + q)
				e_tri.append(-1)
			elif e_tri[e * 2 + 1] < 0:
				e_tri[e * 2 + 1] = i + q
			if (face[u] > 0.0) != (face[w] > 0.0):
				var id := spots + key
				cut.append(id)
				if not points.has(id):
					points[id] = eye[u].lerp(eye[w], face[u] / (face[u] - face[w]))
					loose[id] = eye[u].distance_to(eye[w])
		if cut.size() == 2:
			_link(links[0], cut[0], cut[1])
	@warning_ignore("integer_division")
	for e in e_tri.size() / 2:
		var c0 := e_tri[e * 2]
		var c1 := e_tri[e * 2 + 1]
		@warning_ignore("integer_division")
		var t0 := c0 / 3
		var sharp := c1 < 0
		var u := tri[c0]
		var w := tri[t0 * 3 + (c0 + 1) % 3]
		if not sharp:
			@warning_ignore("integer_division")
			var t1 := c1 / 3
			var bend := normals[t0].dot(normals[t1])
			sharp = piece[t0] != piece[t1] or bend < limit
			if sharp and piece[t0] == piece[t1]:
				# sombreado suave (mismas normales a los dos lados): solo es un
				# pliegue si se dobla en muy poco sitio (párpado, labios); en una
				# malla de pocos triángulos es la curva normal del cuerpo
				var u1 := tri[c1]
				var w1 := tri[t1 * 3 + (c1 + 1) % 3]
				if pid[u1] != pid[u]:
					var hold := u1
					u1 = w1
					w1 = hold
				if norm[u].dot(norm[u1]) > 0.98 and norm[w].dot(norm[w1]) > 0.98:
					var wide := (eye[tri[t0 * 3 + (c0 + 2) % 3]] - eye[u]).slide((eye[w] - eye[u]).normalized()).length()
					sharp = wide < tight * acos(clampf(bend, -1.0, 1.0))
		if not sharp:
			continue
		if c1 < 0 and (face[u] <= 0.0 or face[w] <= 0.0):
			continue     # borde de lo que no se ha mirado: ya lo da el contorno suave
		points[pid[u]] = eye[u]
		points[pid[w]] = eye[w]
		_link(links[1], pid[u], pid[w])
	var see := _depth_grid(g, size)
	var out: Array = []
	var shortest := maxf(size.x, size.y) * 0.012
	for kind in 2:
		for chain in _chains(links[kind]):
			for run in _visible_runs(chain, points, loose, g, see, size):
				if _length(run) >= shortest * (1.0 if kind == 0 else 1.4):
					out.append(run)
	return out

static func _link(d: Dictionary, a: int, b: int) -> void:
	if not d.has(a):
		d[a] = []
	if not d.has(b):
		d[b] = []
	(d[a] as Array).append(b)
	(d[b] as Array).append(a)

## Nodos encadenados. En un cruce (3 o más) la línea se corta.
static func _chains(d: Dictionary) -> Array:
	var out: Array = []
	var used := {}
	var key := func(a: int, b: int) -> Vector2i: return Vector2i(mini(a, b), maxi(a, b))
	for pass_i in 2:
		for s: int in d:
			if pass_i == 0 and (d[s] as Array).size() == 2:
				continue     # primero desde los extremos y los cruces
			for n0: int in d[s]:
				if used.has(key.call(s, n0)):
					continue
				var c := PackedInt64Array([s, n0])
				used[key.call(s, n0)] = true
				var cur: int = n0
				while (d[cur] as Array).size() == 2:
					var go := -1
					for q: int in d[cur]:
						if not used.has(key.call(cur, q)):
							go = q
					if go < 0:
						break
					used[key.call(cur, go)] = true
					c.append(go)
					cur = go
				out.append(c)
	return out

## Casillas de la pantalla con los triángulos que miran a la cámara.
static func _depth_grid(g: Dictionary, size: Vector2) -> Dictionary:
	var at: PackedVector2Array = g["at"]
	var tri: PackedInt32Array = g["tri"]
	var eye: PackedVector3Array = g["eye"]
	var cell := maxf(size.x, size.y) / 90.0
	var nx := int(size.x / cell) + 1
	var ny := int(size.y / cell) + 1
	var cells: Array = []
	cells.resize(nx * ny)
	var half := size * 0.5
	var near := INF
	var far := -INF
	for t in range(0, tri.size(), 3):
		var a := at[tri[t]] + half
		var b := at[tri[t + 1]] + half
		var c := at[tri[t + 2]] + half
		if (b - a).cross(c - a) >= 0.0:
			continue
		var z := eye[tri[t]].z
		near = minf(near, z)
		far = maxf(far, z)
		var x0 := maxi(int(minf(a.x, minf(b.x, c.x)) / cell), 0)
		var x1 := mini(int(maxf(a.x, maxf(b.x, c.x)) / cell), nx - 1)
		var y0 := maxi(int(minf(a.y, minf(b.y, c.y)) / cell), 0)
		var y1 := mini(int(maxf(a.y, maxf(b.y, c.y)) / cell), ny - 1)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				if cells[y * nx + x] == null:
					cells[y * nx + x] = []
				(cells[y * nx + x] as Array).append(t)
	return {"cells": cells, "cell": cell, "nx": nx, "ny": ny, "slack": maxf(far - near, 0.001)}

static func _project(g: Dictionary, p: Vector3) -> Vector2:
	return Vector2(p.x, -p.y) * (float(g["k"]) / (1.0 if g["ortho"] else maxf(-p.z, 0.001)))

## ¿Hay algo delante de `p`? `slack`: lo que se perdona a la propia superficie.
static func _hidden(g: Dictionary, see: Dictionary, p: Vector3, q: Vector2, half: Vector2, slack: float) -> bool:
	var cell: float = see["cell"]
	var cx := int((q.x + half.x) / cell)
	var cy := int((q.y + half.y) / cell)
	if q.x < -half.x or q.y < -half.y or cx >= int(see["nx"]) or cy >= int(see["ny"]):
		return true     # fuera del encuadre
	var list = see["cells"][cy * int(see["nx"]) + cx]
	if list == null:
		return false
	var at: PackedVector2Array = g["at"]
	var tri: PackedInt32Array = g["tri"]
	var eye: PackedVector3Array = g["eye"]
	var ortho: bool = g["ortho"]
	for t: int in list:
		var a := at[tri[t]]
		var b := at[tri[t + 1]]
		var c := at[tri[t + 2]]
		var area := (b - a).cross(c - a)
		var wa := (b - q).cross(c - q) / area
		var wb := (c - q).cross(a - q) / area
		var wc := 1.0 - wa - wb
		if wa < 0.0 or wb < 0.0 or wc < 0.0:
			continue
		var za := eye[tri[t]].z
		var zb := eye[tri[t + 1]].z
		var zc := eye[tri[t + 2]].z
		var z := (wa * za + wb * zb + wc * zc) if ortho else 1.0 / (wa / za + wb / zb + wc / zc)
		if z > p.z + slack:
			return true
	return false

static func _visible_runs(chain: PackedInt64Array, points: Dictionary, loose: Dictionary, g: Dictionary, see: Dictionary, size: Vector2) -> Array:
	var half := size * 0.5
	var step := maxf(size.x, size.y) * 0.006
	var base := float(see["slack"]) * 0.018
	var pts := PackedVector2Array()
	var seen: Array[bool] = []
	for i in chain.size():
		var p: Vector3 = points[chain[i]]
		var q := _project(g, p)
		# el contorno suave va por dentro de los triángulos: con pocos y grandes, el
		# de al lado queda delante de él sin taparlo de verdad
		var slack := maxf(base, float(loose.get(chain[i], 0.0)) * 1.2)
		if i > 0:     # tramos largos (un cubo): por partes
			var p0: Vector3 = points[chain[i - 1]]
			var n := int(q.distance_to(_project(g, p0)) / step)
			for s in range(1, n + 1):
				var pm := p0.lerp(p, float(s) / float(n + 1))
				pts.append(_project(g, pm))
				seen.append(not _hidden(g, see, pm, pts[-1], half, slack))
		pts.append(q)
		seen.append(not _hidden(g, see, p, q, half, slack))
	# huecos de un par de puntos: ruido del cálculo, no algo que tape
	var i := 0
	while i < seen.size():
		if seen[i]:
			i += 1
			continue
		var j := i
		while j < seen.size() and not seen[j]:
			j += 1
		var gap := 0.0
		for q in range(maxi(i, 1), mini(j + 1, pts.size())):
			gap += pts[q].distance_to(pts[q - 1])
		if i > 0 and j < seen.size() and gap < step * 1.5:
			for q in range(i, j):
				seen[q] = true
		i = j
	var out: Array = []
	var run := PackedVector2Array()
	for q in pts.size():
		if seen[q]:
			run.append(pts[q])
		if (not seen[q] or q == pts.size() - 1) and not run.is_empty():
			if run.size() > 1:
				out.append(run)
			run = PackedVector2Array()
	# una línea cerrada cortada: sus dos puntas son la misma línea
	if out.size() > 1 and chain[0] == chain[-1] and seen[0] and seen[-1]:
		var last: PackedVector2Array = out.pop_back()
		last.append_array((out[0] as PackedVector2Array).slice(1))
		out[0] = last
	return out

static func _length(p: PackedVector2Array) -> float:
	var l := 0.0
	for i in range(1, p.size()):
		l += p[i].distance_to(p[i - 1])
	return l

# ── al documento ─────────────────────────────────────────────────────────────
## Grupo nuevo encima del modelo: «Silueta» (si se pide) y una línea por trazo.
## opts: detail 0..1 · silhouette · width (px) · color · fill. Sin meter en la página
## (eso y el deshacer, en VectopenAPI.trace_3d).
static func to_vectors(m: Node2D, opts := {}) -> Node2D:
	var data := trace(m, opts)
	if (data["lines"] as Array).is_empty() and (data["outline"] as Array).is_empty():
		return null
	var big := maxf(m.size.x, m.size.y)
	var width := float(opts.get("width", maxf(big * 0.004, 0.75)))
	var color: Color = opts.get("color", Color(0.09, 0.09, 0.11))
	var err := big * 0.0011
	var g := Node2D.new()
	g.name = String(TranslationServer.translate("Contornos"))
	g.set_meta("shape_type", "group")
	g.transform = m.transform
	var rings: Array = data["outline"]
	if not rings.is_empty():
		rings.sort_custom(func(a, b) -> bool: return absf(_area(a)) > absf(_area(b)))
		var shape := _path(TranslationServer.translate("Silueta"), Fit.fit_closed(rings[0], err), true)
		if rings.size() > 1:
			var holes: Array[Curve2D] = []
			for r in rings.slice(1):
				holes.append(Fit.fit_closed(r, err))
			shape.subpaths = holes
		shape.fill_color = opts.get("fill", Color.WHITE)
		shape.stroke_width = 0.0
		g.add_child(shape)
	var lines: Array = data["lines"]
	lines.sort_custom(func(a, b) -> bool: return _length(a) > _length(b))
	for l: PackedVector2Array in lines:
		var closed := l.size() > 6 and l[0].distance_to(l[-1]) < big * 0.002
		var p := _path("%s %d" % [TranslationServer.translate("Línea"), g.get_child_count()], Fit.fit_closed(l.slice(0, -1), err) if closed else Fit.fit(l, err), closed)
		p.fill_color = Color(0, 0, 0, 0)
		p.stroke_color = color
		p.stroke_width = width
		p.stroke_cap_start = 1
		p.stroke_cap_end = 1
		p.stroke_join = 1
		g.add_child(p)
	return g

static func _path(name: String, c: Curve2D, closed: bool) -> VectorPath:
	var p := VectorPath.new()
	p.name = name
	p.curve = c
	p.closed = closed
	p.set_meta(&"is_closed", closed)
	return p
