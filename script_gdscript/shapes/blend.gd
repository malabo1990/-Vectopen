# =============================================================================
# RUTA: res://script_gdscript/shapes/blend.gd
# FUSIÓN (Blend, como Illustrator / Affinity — informe de propuestas §3).
# Genera objetos intermedios entre dos figuras A y B:
#   · forma: los dos contornos remuestreados por longitud (mismo nº de
#     puntos, mismo sentido, punto de inicio alineado) e interpolados;
#   · color de relleno y de trazo, grosor de trazo y opacidad;
#   · pasos fijos («steps») o por distancia entre copias («distance»);
#   · a lo largo de un trazado guía opcional, orientadas o no con él.
# NO destructiva: un grupo «Fusión» (meta "blend") con A, B, la guía y los
# intermedios (meta "_blend_step"). Tras cada paso del historial, si A, B o
# la guía cambiaron (firma), los intermedios se rehacen solos. «Expandir»
# los deja como figuras independientes.
# =============================================================================
extends RefCounted

const META := "blend"
const GROUP := "_vectopen_blend"
const STEP_META := "_blend_step"
const END_META := "_blend_end"      # posición en la cadena: 0 = A, 1 = B, 2 = C…
const SPINE_META := "_blend_spine"
const SAMPLES := 128
const _SG = preload("res://script_gdscript/shapes/stroke_geom.gd")
const DEFAULTS := {"mode": "steps", "steps": 5, "spacing": 40.0, "orient": false, "rot_scale": false,
	"ease": "linear", "bend": 0.0, "mid_scale": 100.0, "color_space": "perceptual",
	"single": false, "offset_x": 36.0, "offset_y": 36.0, "end_scale": 100.0,
	"end_rotation": 0.0, "use_end_color": true, "end_color": "#1e293b",
	"end_opacity": 1.0, "front_on_top": true,
	# Sombra proyectada del 3D falso (2026-12-11): silueta del volumen entero.
	"shadow": false, "shadow_color": "#0f172a", "shadow_opacity": 0.45,
	"shadow_x": 18.0, "shadow_y": 24.0, "shadow_blur": 16.0}
const EASES := ["linear", "in", "out", "inout", "smooth"]
const _OB = preload("res://script_gdscript/shapes/object_brush.gd")
const _BR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
## (0.3) Parámetros activos durante rebuild (color perceptual…).
static var _perceptual := true

static var recorder: Callable = Callable()
static var _scheduled := false
static var _busy := false

static func is_blend(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

static func is_single_blend(n: Node) -> bool:
	return is_blend(n) and bool((n.get_meta(META, {}) as Dictionary).get("single", false))

static func _mark_step(step: Node, idx: int) -> void:
	step.set_meta(STEP_META, idx)
	# Oculto en el panel Capas (layers_system.gd omite _vectopen_internal)
	# para evitar llenar Capas con decenas de pasos intermedios / 3D falso.
	step.set_meta(&"_vectopen_internal", true)

static func blend_of(n: Node) -> Node2D:
	var p := n
	while p and not ("artboard_size" in p):
		if is_blend(p):
			return p
		p = p.get_parent()
	return null

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

# ── geometría ────────────────────────────────────────────────────────────────
## Contorno de `n` en coordenadas del grupo (cerrado salvo trazados abiertos).
static func outline(n: Node2D) -> PackedVector2Array:
	var rr := rings(n)
	return rr[0] if not rr.is_empty() else PackedVector2Array()

## Contornos de `n` en coordenadas del grupo: [exterior, agujeros…]. Con
## EFECTOS DE FORMA (onda, zigzag…) la forma ya deformada (antes la fusión
## usaba la forma sin efectos y el primer paso «saltaba»). Los trazados con
## agujeros (letras «O», anillos) dan también sus agujeros.
static func rings(n: Node2D) -> Array:
	var out: Array = []
	if not (n is Line2D) and not _is_text(n) and _PathFx.node_has(n):
		var geo: Array = _PathFx.effective_geometry(n)
		var best := -1
		var best_a := -1.0
		for i in geo.size():
			var a := absf(_area(geo[i]))
			if (geo[i] as PackedVector2Array).size() >= 3 and a > best_a:
				best_a = a
				best = i
		if best >= 0:
			out.append(n.transform * (geo[best] as PackedVector2Array))
			for i in geo.size():
				if i != best and (geo[i] as PackedVector2Array).size() >= 3:
					out.append(n.transform * (geo[i] as PackedVector2Array))
			return out
	out.append(_raw_outline(n))
	if n is VectorPath and (n as VectorPath).closed and "subpaths" in n:
		for sc in n.get("subpaths"):
			if sc is Curve2D and (sc as Curve2D).point_count >= 3:
				out.append(n.transform * VectorPath.closed_points(sc))
	return out

## Puntos de un trazado, recordados mientras no cambien sus nodos (la firma y
## los pasos los piden varias veces por cambio).
static var _curves := {}   # id de la curva → [huella, puntos]
static func _curve_pts(c: Curve2D, closed: bool) -> PackedVector2Array:
	if c == null:
		return PackedVector2Array()
	var key := hash([c.get("_data"), closed])
	var had: Array = _curves.get(c.get_instance_id(), [])
	if not had.is_empty() and had[0] == key:
		return had[1]
	var pts: PackedVector2Array = VectorPath.closed_points(c) if closed else _SG.curve_points(c)
	if _curves.size() > 256:
		_curves.clear()
	_curves[c.get_instance_id()] = [key, pts]
	return pts

static func _raw_outline(n: Node2D) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if n is VectorPath:
		pts = _curve_pts((n as VectorPath).curve, (n as VectorPath).closed)
	elif n is Line2D:
		pts = (n as Line2D).points   # trazo de pincel: abierto
	elif _is_text(n):
		# texto: su caja (para el centro y la guía; los pasos copian el texto)
		var w := float(n.get_meta("width", 100.0))
		var h := float(n.get_meta("height", 30.0))
		var lb: Node = n.get_node_or_null("DisplayLabel")
		if lb is Control:
			w = (lb as Control).size.x
			h = (lb as Control).size.y
		pts = PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
	elif n.has_method("get_effect_points"):
		pts = n.get_effect_points()
	return n.transform * pts

## ¿Es un GRUPO de objetos (no una figura)? Sus hijos se fusionan por parejas.
static func _is_group(n: Node) -> bool:
	if not (n is Node2D) or n is VectorShape or n is Path2D or n is Line2D or _is_text(n):
		return false
	return not _group_parts(n).is_empty()

## Hijos de un grupo que se pueden fusionar (figuras, trazados, trazos).
static func _group_parts(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal") \
				and (c is VectorShape or c is VectorPath or c is Line2D) and outline(c).size() >= 2:
			out.append(c)
	return out

static func _closed(n: Node) -> bool:
	if n is Line2D:
		return false
	return not (n is VectorPath) or (n as VectorPath).closed

static func _is_text(n: Node) -> bool:
	return String(n.get_meta("shape_type", "")).begins_with("text")

static func _cum(p: PackedVector2Array, closed: bool) -> PackedFloat32Array:
	var c := PackedFloat32Array([0.0])
	var m := p.size() + (1 if closed else 0)
	for i in range(1, m):
		c.append(c[i - 1] + p[(i - 1) % p.size()].distance_to(p[i % p.size()]))
	return c

## `count` puntos repartidos por longitud de arco.
static func resample(p: PackedVector2Array, count: int, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if p.size() < 2:
		for i in count:
			out.append(p[0] if p.size() > 0 else Vector2.ZERO)
		return out
	var cum := _cum(p, closed)
	var total := cum[cum.size() - 1]
	var j := 0
	var denom := float(count) if closed else float(maxi(count - 1, 1))
	for k in count:
		var d := total * float(k) / denom
		while j < cum.size() - 2 and cum[j + 1] < d:
			j += 1
		var seg := maxf(cum[j + 1] - cum[j], 0.000001)
		var t := clampf((d - cum[j]) / seg, 0.0, 1.0)
		out.append(p[j % p.size()].lerp(p[(j + 1) % p.size()], t))
	return out

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a * 0.5

static func _centroid(p: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for v in p:
		c += v
	return c / maxf(p.size(), 1)

## B con el mismo sentido que A y girado para que su inicio case con el de A.
static func align(a: PackedVector2Array, b: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var bb := b.duplicate()
	if closed and signf(_area(a)) != signf(_area(bb)):
		bb.reverse()
	if not closed:
		# trazados abiertos: el sentido que acerque más los extremos
		if a[0].distance_to(bb[0]) + a[a.size() - 1].distance_to(bb[bb.size() - 1]) > \
				a[0].distance_to(bb[bb.size() - 1]) + a[a.size() - 1].distance_to(bb[0]):
			bb.reverse()
		return bb
	var ca := _centroid(a)
	var cb := _centroid(bb)
	var n := a.size()
	var best := 0
	var best_d := INF
	for s in n:
		var d := 0.0
		for i in range(0, n, 4):
			d += ((a[i] - ca) - (bb[(i + s) % n] - cb)).length_squared()
		if d < best_d:
			best_d = d
			best = s
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = bb[(i + best) % n]
	return out

## Contorno cerrado abierto por el punto más cercano a `near` (fusión de un
## trazado abierto con una figura cerrada: antes salía un zigzag).
static func _open_at(p: PackedVector2Array, near: Vector2) -> PackedVector2Array:
	if p.size() < 2:
		return p
	var bi := 0
	var bd := INF
	for i in p.size():
		var d := p[i].distance_squared_to(near)
		if d < bd:
			bd = d
			bi = i
	var out := PackedVector2Array()
	for i in p.size() + 1:
		out.append(p[(bi + i) % p.size()])
	return out

## Índices de las ESQUINAS (giro > 35°) de un contorno cerrado.
static func _corners(p: PackedVector2Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := p.size()
	if n < 3 or n > 400:
		return out
	for i in n:
		var d1 := p[i] - p[(i - 1 + n) % n]
		var d2 := p[(i + 1) % n] - p[i]
		if d1.length_squared() < 1e-8 or d2.length_squared() < 1e-8:
			continue
		if absf(d1.angle_to(d2)) > deg_to_rad(35.0):
			out.append(i)
	return out

## Puntos de `p` entre los índices i0 → i1 (cerrado, con vuelta) remuestreados
## a `count` puntos (sin el último).
static func _segment(p: PackedVector2Array, i0: int, i1: int, count: int) -> PackedVector2Array:
	var poly := PackedVector2Array()
	var n := p.size()
	var i := i0
	poly.append(p[i])
	while i != i1:
		i = (i + 1) % n
		poly.append(p[i])
	var full := resample(poly, count + 1, false)
	full.remove_at(full.size() - 1)
	return full

## correspond() recordado: cambiar pasos, colores o mover una figura entera no
## cambia qué punto va con cuál.
static var _pairs := {}   # ids de A y B → [contorno A, contorno B, cerrado, puntos A, puntos B]
static func _pair(A: Node, Bn: Node, ra: PackedVector2Array, rb: PackedVector2Array, closed: bool) -> Array:
	var id := Vector2i(hash(A.get_instance_id()), hash(Bn.get_instance_id()))
	var had: Array = _pairs.get(id, [])
	if not had.is_empty() and had[2] == closed and not ra.is_empty() and not rb.is_empty():
		var da := _shift_of(had[0], ra)
		var db := _shift_of(had[1], rb)
		if da != Vector2.INF and db != Vector2.INF and (closed or da.distance_squared_to(db) < 1e-6):
			return [Transform2D(0.0, da) * (had[3] as PackedVector2Array), Transform2D(0.0, db) * (had[4] as PackedVector2Array)]
	var out := correspond(ra, rb, closed)
	if _pairs.size() > 128:
		_pairs.clear()
	_pairs[id] = [ra, rb, closed, out[0], out[1]]
	return out

## Cuánto se ha movido un contorno entero (INF: ha cambiado de forma).
static func _shift_of(a: PackedVector2Array, b: PackedVector2Array) -> Vector2:
	if a.size() != b.size():
		return Vector2.INF
	var d := b[0] - a[0]
	for i in a.size():
		if (a[i] + d).distance_squared_to(b[i]) > 1e-6:
			return Vector2.INF
	return d

## CORRESPONDENCIA de A y B: mismo nº de puntos. Con el MISMO número de
## esquinas, esquina con esquina (los pasos conservan las esquinas vivas: un
## cuadrado girado no encoge ni se redondea); si no, por longitud de arco.
static func correspond(a_raw: PackedVector2Array, b_raw: PackedVector2Array, closed: bool) -> Array:
	if closed:
		var bb := b_raw.duplicate()
		if signf(_area(a_raw)) != signf(_area(bb)):
			bb.reverse()
		var ca := _corners(a_raw)
		var cb := _corners(bb)
		if ca.size() >= 3 and ca.size() == cb.size() and ca.size() <= 64:
			var k := ca.size()
			var ma := _centroid(a_raw)
			var mb := _centroid(bb)
			var best := 0
			var bd := INF
			for sft in k:
				var d := 0.0
				for j in k:
					d += ((a_raw[ca[j]] - ma) - (bb[cb[(j + sft) % k]] - mb)).length_squared()
				if d < bd:
					bd = d
					best = sft
			var oa := PackedVector2Array()
			var ob := PackedVector2Array()
			var per := maxi(4, int(float(SAMPLES) / float(k)))
			for j in k:
				oa.append_array(_segment(a_raw, ca[j], ca[(j + 1) % k], per))
				ob.append_array(_segment(bb, cb[(j + best) % k], cb[(j + best + 1) % k], per))
			return [oa, ob]
		# distinto nº de esquinas y las dos «vistas enteras desde su centro»
		# (cuadrado → estrella, círculo → corazón…): por ÁNGULO alrededor del
		# centro → el paso crece de una a otra sin temblar ni retorcerse
		var c_a := _centroid(resample(a_raw, 64, true))
		var c_b := _centroid(resample(bb, 64, true))
		if _star_shaped(a_raw, c_a) and _star_shaped(bb, c_b):
			var pa_p := _polar(a_raw, c_a, SAMPLES * 2)
			var pb_p := _polar(bb, c_b, SAMPLES * 2)
			if pa_p.size() == SAMPLES * 2 and pb_p.size() == SAMPLES * 2:
				return [pa_p, pb_p]
		var pa := resample(a_raw, SAMPLES, true)
		return [pa, align(pa, resample(bb, SAMPLES, true), true)]
	var pa2 := resample(a_raw, SAMPLES, false)
	return [pa2, align(pa2, resample(b_raw, SAMPLES, false), false)]

# ── EFECTOS Y FILTROS en los pasos (0.3) ─────────────────────────────────────
## Lista de efectos de APARIENCIA de `n` (sin los de forma: esos ya van en el
## contorno fusionado).
static func _appearance_fx(n: Node) -> Array:
	var src = n.get("effects") if "effects" in n else n.get_meta("effects", [])
	var out: Array = []
	if src is Array:
		for fx in src:
			if fx is Dictionary and not _PathFx.is_shape_fx(String(fx.get("type", ""))):
				out.append(fx)
	return out

## Mezcla dos listas de efectos / filtros: mismos tipos en el mismo orden →
## cada valor interpolado (números, colores); si no, los de A hasta la mitad.
static func mix_fx(la: Array, lb: Array, t: float) -> Array:
	var same := la.size() == lb.size()
	if same:
		for i in la.size():
			if String((la[i] as Dictionary).get("type", "")) != String((lb[i] as Dictionary).get("type", "")):
				same = false
				break
	if not same:
		return (la if t < 0.5 else lb).duplicate(true)
	var out: Array = []
	for i in la.size():
		var a: Dictionary = la[i]
		var b: Dictionary = lb[i]
		var m := a.duplicate(true)
		for k in a:
			if not b.has(k):
				continue
			var va = a[k]
			var vb = b[k]
			if (va is float or va is int) and (vb is float or vb is int) and not (va is bool):
				m[k] = lerpf(float(va), float(vb), t)
			elif va is Color and vb is Color:
				m[k] = mix_col(va, vb, t)
			elif va is Vector2 and vb is Vector2:
				m[k] = (va as Vector2).lerp(vb, t)
			elif va is Array and vb is Array and (va as Array).size() == (vb as Array).size():
				var arr: Array = []
				for j in (va as Array).size():
					var x = va[j]
					var y = vb[j]
					if x is Color and y is Color:
						arr.append(mix_col(x, y, t))
					elif (x is float or x is int) and (y is float or y is int):
						arr.append(lerpf(float(x), float(y), t))
					else:
						arr.append(x if t < 0.5 else y)
				m[k] = arr
			else:
				m[k] = va if t < 0.5 else vb
		out.append(m)
	return out

## Pone en el paso `s` los efectos y filtros intermedios de A y B.
static func _apply_fx(s: Node, a: Node, b: Node, t: float) -> void:
	var fx := mix_fx(_appearance_fx(a), _appearance_fx(b), t)
	if not fx.is_empty():
		if "effects" in s:
			s.set("effects", fx)
		else:
			s.set_meta("effects", fx)
	var fa = a.get_meta("filters", [])
	var fb = b.get_meta("filters", [])
	if (fa is Array and not (fa as Array).is_empty()) or (fb is Array and not (fb as Array).is_empty()):
		var fl := mix_fx(fa if fa is Array else [], fb if fb is Array else [], t)
		if not fl.is_empty():
			s.set_meta("filters", fl)
			if s.is_inside_tree():
				load("res://script_gdscript/shapes/filter_fx.gd").sync(s)
			else:
				s.tree_entered.connect(func() -> void: load("res://script_gdscript/shapes/filter_fx.gd").sync(s), CONNECT_ONE_SHOT)

## Paso 3D entre dos modelos: transformación, cámara, luz, color, material;
## figuras del mismo tipo o extrusiones (sus contornos 2D fusionados).
static func _model_step(a: Node2D, b: Node2D, t: float) -> Node2D:
	var M3 = load("res://script_gdscript/shapes/VectorModel3D.gd")
	var m = M3.new()
	m.size = (a.get("size") as Vector2).lerp(b.get("size"), t)
	m.model_rotation = (a.model_rotation as Vector3).lerp(b.model_rotation, t)
	m.light_preset = a.light_preset if t < 0.5 else b.light_preset
	m.light_rotation = (a.light_rotation as Vector3).lerp(b.light_rotation, t)
	m.light_color = mix_col(a.light_color, b.light_color, t)
	m.light_energy = lerpf(a.light_energy, b.light_energy, t)
	m.ambient_energy = lerpf(a.ambient_energy, b.ambient_energy, t)
	m.shadow_softness = lerpf(a.shadow_softness, b.shadow_softness, t)
	m.ground_shadow = a.ground_shadow if t < 0.5 else b.ground_shadow
	m.camera_fov = lerpf(a.camera_fov, b.camera_fov, t)
	m.view_yaw = lerpf(a.view_yaw, b.view_yaw, t)
	m.view_pitch = lerpf(a.view_pitch, b.view_pitch, t)
	m.extrude_material = a.extrude_material if t < 0.5 else b.extrude_material
	if a.is_primitive() and b.is_primitive():
		m.prim_color = mix_col(a.prim_color, b.prim_color, t)
		m._prim_fit_kind = a.prim_kind if t < 0.5 else b.prim_kind
		m.prim_kind = a.prim_kind if t < 0.5 else b.prim_kind
		m.camera_distance = lerpf(a.camera_distance, b.camera_distance, t)
	elif a.is_extruded() and b.is_extruded():
		var pcs: Array = []
		var na: int = a.extrude_pieces.size()
		var nb: int = b.extrude_pieces.size()
		for i in mini(na, nb):
			var pa: Dictionary = a.extrude_pieces[i]
			var pb: Dictionary = b.extrude_pieces[i]
			var ra: PackedVector2Array = pa["rings"][0]
			var rb: PackedVector2Array = pb["rings"][0]
			var cp := correspond(ra, rb, true)
			pcs.append({"rings": [_lerp_pts(cp[0], cp[1], t)],
				"color": mix_col(pa.get("color", Color.WHITE), pb.get("color", Color.WHITE), t), "z": float(pa.get("z", 0.0))})
		m.mode3d = a.mode3d if t < 0.5 else b.mode3d
		m.bevel_shape = a.bevel_shape if t < 0.5 else b.bevel_shape
		m.set_extrude(pcs, lerpf(a.extrude_depth, b.extrude_depth, t), lerpf(a.extrude_bevel, b.extrude_bevel, t))
		m.camera_distance = lerpf(a.camera_distance, b.camera_distance, t)
	elif a.is_mannequin() and b.is_mannequin():
		var d: Dictionary = (a.mannequin if t < 0.5 else b.mannequin).duplicate(true)
		var pose := {}
		var M = load("res://script_gdscript/shapes/mannequin3d.gd")
		for j in M.ORDER:
			var r: Vector3 = M.joint_rot(a.mannequin, j).lerp(M.joint_rot(b.mannequin, j), t)
			pose[j] = [r.x, r.y, r.z]
		d["pose"] = pose
		m.set_mannequin(d)
		m.camera_distance = lerpf(a.camera_distance, b.camera_distance, t)
	else:
		var src: Node2D = a if t < 0.5 else b
		if not String(src.model_path).is_empty():
			m.model_path = src.model_path
		m.camera_distance = src.camera_distance
	return m

## ¿Se ve todo el contorno desde `c` (el ángulo avanza siempre igual)?
static func _star_shaped(p: PackedVector2Array, c: Vector2) -> bool:
	var q := resample(p, 96, true)
	var total := 0.0
	var sgn := 0.0
	for i in q.size():
		var a0 := (q[i] - c).angle()
		var a1 := (q[(i + 1) % q.size()] - c).angle()
		var d := wrapf(a1 - a0, -PI, PI)
		if absf(d) < 1e-5:
			continue
		if sgn == 0.0:
			sgn = signf(d)
		elif signf(d) != sgn:
			return false
		total += d
		if (q[i] - c).length() < 0.5:
			return false
	return absf(absf(total) - TAU) < 0.05

## Contorno muestreado por ÁNGULO desde `c`: `count` rayos repartidos. Cada
## tramo del contorno solo mira los rayos que caen en él (antes, cada rayo
## recorría todo el contorno: 0,35 s con dos dibujos de 300 nodos).
static func _polar(p: PackedVector2Array, c: Vector2, count: int) -> PackedVector2Array:
	var n := p.size()
	# sentido del contorno: los rayos en el mismo sentido que él
	var dir_s := -1.0 if _area(p) < 0.0 else 1.0
	var step := TAU / float(count)
	var best := PackedFloat64Array()
	best.resize(count)
	best.fill(-1.0)
	for i in n:
		var a := p[i] - c
		var b := p[(i + 1) % n] - c
		var u0 := dir_s * a.angle() / step
		var u1 := u0 + dir_s * wrapf(b.angle() - a.angle(), -PI, PI) / step
		var s := b - a
		for k in range(ceili(minf(u0, u1) - 1e-5), floori(maxf(u0, u1) + 1e-5) + 1):
			var e := Vector2.from_angle(dir_s * step * float(k))
			var den := e.cross(s)
			var d := a.cross(s) / den if absf(den) > 1e-9 else maxf(a.length(), b.length())
			var r := posmod(k, count)
			if d > best[r]:
				best[r] = d
	var out := PackedVector2Array()
	out.resize(count)
	for k in count:
		if best[k] < 0.0:
			return PackedVector2Array()
		out[k] = c + Vector2.from_angle(dir_s * step * float(k)) * best[k]
	return out

## Color intermedio: PERCEPTUAL (OKLab) por defecto: de rojo a verde pasa por
## amarillo y no por un marrón apagado, como en Affinity / Figma.
static func mix_col(a: Color, b: Color, t: float) -> Color:
	if not _perceptual:
		return a.lerp(b, t)
	var la := _oklab(a)
	var lb := _oklab(b)
	var c := _from_oklab(la.lerp(lb, t))
	c.a = lerpf(a.a, b.a, t)
	return c

static func _oklab(c: Color) -> Vector3:
	var r := c.srgb_to_linear()
	var l := 0.4122214708 * r.r + 0.5363325363 * r.g + 0.0514459929 * r.b
	var m := 0.2119034982 * r.r + 0.6806995451 * r.g + 0.1073969566 * r.b
	var s2 := 0.0883024619 * r.r + 0.2817188376 * r.g + 0.6299787005 * r.b
	l = pow(maxf(l, 0.0), 1.0 / 3.0)
	m = pow(maxf(m, 0.0), 1.0 / 3.0)
	s2 = pow(maxf(s2, 0.0), 1.0 / 3.0)
	return Vector3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s2,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s2,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s2)

static func _from_oklab(v: Vector3) -> Color:
	var l := v.x + 0.3963377774 * v.y + 0.2158037573 * v.z
	var m := v.x - 0.1055613458 * v.y - 0.0638541728 * v.z
	var s2 := v.x - 0.0894841775 * v.y - 1.2914855480 * v.z
	l = l * l * l
	m = m * m * m
	s2 = s2 * s2 * s2
	var lin := Color(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s2,
		-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s2,
		-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s2)
	lin.r = clampf(lin.r, 0.0, 1.0)
	lin.g = clampf(lin.g, 0.0, 1.0)
	lin.b = clampf(lin.b, 0.0, 1.0)
	return lin.linear_to_srgb()

## Aceleración del reparto (como el perfil de fusión de Affinity).
static func ease_t(t: float, mode: String) -> float:
	match mode:
		"in": return t * t
		"out": return 1.0 - (1.0 - t) * (1.0 - t)
		"inout": return 2.0 * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 2.0) * 0.5
		"smooth": return t * t * (3.0 - 2.0 * t)
	return t

## Curvatura del recorrido (sin guía) y escala en el centro: transformación
## del paso `t` (alrededor del centro `c` del paso, recorrido de ca a cb).
static func _shape_xf(t: float, ca: Vector2, cb: Vector2, c: Vector2, p: Dictionary, orient: bool) -> Transform2D:
	var bend := clampf(float(p.get("bend", 0.0)) / 100.0, -1.0, 1.0)
	var ms := clampf(float(p.get("mid_scale", 100.0)) / 100.0, 0.05, 5.0)
	var dir := cb - ca
	var L := dir.length()
	var off := Vector2.ZERO
	var rot := 0.0
	if absf(bend) > 0.0001 and L > 0.001:
		var perp := dir.orthogonal() / L
		off = perp * sin(PI * t) * bend * L * 0.5
		if orient:
			var tang := dir + perp * cos(PI * t) * PI * bend * L * 0.5
			rot = tang.angle() - dir.angle()
	var k := 1.0 + (ms - 1.0) * sin(PI * t)
	return Transform2D(rot, Vector2(k, k), 0.0, c + off) * Transform2D(0.0, -c)

## Quita puntos alineados (contorno cerrado): esquinas nítidas, menos peso.
static func _tidy(pts: PackedVector2Array, closed: bool) -> PackedVector2Array:
	if not closed or pts.size() < 8:
		return pts
	var X = load("res://script_gdscript/shapes/extrude3d.gd")
	var r: PackedVector2Array = X.simplify_ring(pts, 0.12)
	return r if r.size() >= 3 else pts

static func _lerp_pts(a: PackedVector2Array, b: PackedVector2Array, t: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = a[i].lerp(b[i], t)
	return out

## Punto y tangente a la fracción `f` de una polilínea.
static func _at(p: PackedVector2Array, cum: PackedFloat32Array, f: float) -> Array:
	var total := cum[cum.size() - 1]
	var d := clampf(f, 0.0, 1.0) * total
	for i in range(1, cum.size()):
		if cum[i] >= d:
			var seg := maxf(cum[i] - cum[i - 1], 0.000001)
			var q := p[i - 1].lerp(p[i % p.size()], (d - cum[i - 1]) / seg)
			return [q, (p[i % p.size()] - p[i - 1]).normalized()]
	return [p[p.size() - 1], (p[p.size() - 1] - p[maxi(p.size() - 2, 0)]).normalized()]

# ── crear / rehacer / expandir ───────────────────────────────────────────────
## Objetos clave de la fusión, en orden de la cadena (A → B → C …).
static func keys(g: Node2D) -> Array:
	var out: Array = []
	for c in g.get_children():
		if c is Node2D and c.has_meta(END_META) and not c.has_meta(STEP_META):
			out.append(c)
	out.sort_custom(func(x, y) -> bool: return int(x.get_meta(END_META)) < int(y.get_meta(END_META)))
	return out

static func spine_of(g: Node2D) -> Node2D:
	for c in g.get_children():
		if c is Node2D and c.has_meta(SPINE_META):
			return c
	return null

## [primera clave, última clave, guía] (compatibilidad con la fusión de dos).
static func ends(g: Node2D) -> Array:
	var k := keys(g)
	return [k[0] if k.size() > 0 else null, k[-1] if k.size() > 1 else null, spine_of(g)]

static func params(g: Node2D) -> Dictionary:
	var p := DEFAULTS.duplicate()
	p.merge(g.get_meta(META, {}) as Dictionary, true)
	return p

static func _count(g: Node2D, a_pts: PackedVector2Array, b_pts: PackedVector2Array, spine_len: float) -> int:
	var p := params(g)
	if String(p["mode"]) == "distance":
		var dist := spine_len if spine_len > 0.0 else _centroid(a_pts).distance_to(_centroid(b_pts))
		return clampi(int(floor(dist / maxf(float(p["spacing"]), 0.5))) - 1, 0, 500)
	return clampi(int(p["steps"]), 0, 500)

## Firma de lo que define la fusión (A, B, guía, parámetros).
static func signature(g: Node2D) -> int:
	var e: Array = keys(g)
	e.append(spine_of(g))
	var parts: Array = [var_to_str(params(g))]
	for n in e:
		if n == null:
			parts.append(0)
			continue
		if _OB.is_linked(n):
			# su forma sale de estos datos: calcular el contorno de todas las
			# letras en cada paso del historial costaba ~1 ms por fusión
			parts.append([(n as Line2D).points, n.transform, _BR.shape_fx_key(n)])
		else:
			parts.append(outline(n))
		if _is_group(n):
			parts.append(n.transform)
			for c in _group_parts(n):
				parts.append([outline(c), c.get("fill_color"), c.get("stroke_color"), c.get("stroke_width"), c.modulate])
		for k in ["fill_color", "stroke_color", "stroke_width"]:
			parts.append(n.get(k))
		if n is Line2D:
			parts.append([(n as Line2D).width, (n as Line2D).default_color, _BR._obj_hash(n.get_meta("brush_obj", {})) if n.has_meta("brush_ref") else 0])
		if _is_text(n):
			parts.append([n.get_meta("text", ""), n.get_meta("font_size", 0), n.get_meta("fill_color") if n.has_meta("fill_color") else 0, n.position, n.rotation, n.get_meta("text_color", 0), n.get_meta("font_weight", 0), n.get_meta("font_family", ""), n.get_meta("stroke_width", 0), n.get_meta("stroke_color", 0), n.get_meta("runs", [])])
		if _has_grad(n):
			var gg: Gradient = n.get("fill_gradient")
			parts.append([gg.offsets, gg.colors, n.get("fill_gradient_type"), n.get("fill_gradient_angle"), n.get("fill_gradient_p0"), n.get("fill_gradient_p1")])
		parts.append(n.modulate)
		parts.append([_appearance_fx(n), n.get_meta("filters", [])])
		if n.has_method("is_mannequin"):
			parts.append(n.get_state() if n.has_method("get_state") else 0)
			parts.append(n.mannequin)
	return hash(parts)

## Rehace los intermedios (sin historial).
static func rebuild(g: Node2D) -> void:
	if not is_instance_valid(g):
		return
	_rebuild(g)
	if g.has_meta(&"_views"):   # las que ya no hacen falta
		for v in g.get_meta(&"_views"):
			if is_instance_valid(v):
				g.remove_child(v)
				v.queue_free()
		g.remove_meta(&"_views")
	if g.has_meta(&"_ln_vol"):   # ya no hace falta (sin pasos, otra cara…)
		var c = g.get_meta(&"_ln_vol")
		g.remove_meta(&"_ln_vol")
		if is_instance_valid(c):
			g.remove_child(c)
			c.queue_free()

static func _rebuild(g: Node2D) -> void:
	var views: Array = []
	for c in g.get_children():
		if c.has_meta(STEP_META):
			if c.has_meta(&"_blend_shadow") and not g.has_meta(&"_shadow_reuse"):
				# Se queda EN el árbol y se reutiliza: sacarla y volver a meterla
				# (o crearla de nuevo) rehacía su sombra GPU: ~10 ms por fotograma
				# al arrastrar la barra de pasos.
				g.set_meta(&"_shadow_reuse", c)
				continue
			if c.has_meta(&"_txt_step"):
				# Pasos de TEXTO del 3D falso: se quedan y se recolocan (crear
				# 24 textos nuevos en cada movimiento del ratón congelaba).
				var pool: Array = g.get_meta(&"_txt_pool", [])
				pool.append(c)
				g.set_meta(&"_txt_pool", pool)
				continue
			if c.has_meta(_OB.TINT):   # volumen del texto en curva: se reutiliza
				g.set_meta(&"_ln_vol", c)
				continue
			if c.has_meta(_View.DATA):   # todos los pasos en un objeto: se reutiliza
				views.append(c)
				continue
			g.remove_child(c)
			c.queue_free()
	if not views.is_empty():
		g.set_meta(&"_views", views)
	# Cadena A → B → C …: intermedios entre cada par consecutivo de claves; la
	# guía (si la hay) se reparte a lo largo de TODA la cadena.
	var K := keys(g)
	var S: Node2D = spine_of(g)
	var P := params(g)
	_perceptual = String(P.get("color_space", "perceptual")) != "rgb"
	if bool(P.get("single", false)) and K.size() >= 1:
		var sp_s := PackedVector2Array()
		var sc_s := PackedFloat32Array()
		if S != null:
			sp_s = outline(S)
			sc_s = _cum(sp_s, false)
		_rebuild_single(g, K[0], P, sp_s, sc_s)
		_drop_text_pool(g)
		_drop_unused_shadow(g)
		g.set_meta("_blend_sig", signature(g))
		return
	_drop_text_pool(g)
	_drop_unused_shadow(g)
	if K.size() < 2:
		return
	var closed := true
	for k in K:
		closed = closed and _closed(k)
	var spine := PackedVector2Array()
	var scum := PackedFloat32Array()
	if S != null:
		spine = outline(S)
		scum = _cum(spine, false)
	var spine_len: float = scum[scum.size() - 1] if scum.size() > 0 else 0.0
	var segs := K.size() - 1
	var orient := bool(P["orient"])
	var ease_mode := String(P.get("ease", "linear"))
	for si in segs:
		var A: Node2D = K[si]
		var Bn: Node2D = K[si + 1]
		var seg_closed := closed and _closed(A) and _closed(Bn)
		var ra := outline(A)
		var rb := outline(Bn)
		if not seg_closed:
			# abierto ↔ cerrado: la cerrada se abre por el punto más cercano
			if _closed(A) and ra.size() >= 2:
				ra = _open_at(ra, rb[0] if rb.size() > 0 else Vector2.ZERO)
			if _closed(Bn) and rb.size() >= 2:
				rb = _open_at(rb, ra[0])
		var cp := _pair(A, Bn, ra, rb, seg_closed)
		var pa: PackedVector2Array = cp[0]
		var pb: PackedVector2Array = cp[1]
		# agujeros por parejas (letras, anillos); los que sobran se encogen
		var ha: Array = rings(A).slice(1) if seg_closed else []
		var hb: Array = rings(Bn).slice(1) if seg_closed else []
		var n := _count(g, pa, pb, spine_len / segs if spine_len > 0.0 else 0.0)
		var ca := _centroid(pa)
		var cb := _centroid(pb)
		# Textos: cada paso es una COPIA del texto con posición, giro, escala,
		# tamaño de letra y color interpolados (el texto de A hasta la mitad;
		# después el de B).
		if _is_text(A) and _is_text(Bn) and String(A.get_meta("text", "")) != String(Bn.get_meta("text", "")):
			# Textos DISTINTOS: transformación real letra a letra (antes cada
			# paso era una copia de A o de B y cambiaba de golpe a la mitad).
			var parts_a := _text_parts(A)
			var parts_b := _text_parts(Bn)
			if not parts_a.is_empty() and not parts_b.is_empty():
				_text_morph(g, A, Bn, parts_a, parts_b, n, si, segs, ca, cb, P, orient, ease_mode, spine, scum)
				continue
		if _is_text(A) and _is_text(Bn):
			for i in n:
				var lt2 := ease_t(float(i + 1) / float(n + 1), ease_mode)
				var ts := _text_step(A, Bn, lt2)
				if ts == null:
					continue
				if spine.size() >= 2:
					var at2: Array = _at(spine, scum, (float(si) + lt2) / float(segs))
					ts.position += (at2[0] as Vector2) - ca.lerp(cb, lt2)
				else:
					# curvatura / escala en el centro (alrededor de su posición)
					var xt := _shape_xf(lt2, ca, cb, ts.position, P, orient)
					ts.position = xt * ts.position
					ts.rotation += xt.get_rotation()
					ts.scale *= xt.get_scale()
				ts.name = "Paso %d-%d" % [si + 1, i + 1] if segs > 1 else "Paso %d" % (i + 1)
				_mark_step(ts, si * 1000 + i)
				g.add_child(ts)
				g.move_child(ts, Bn.get_index())
			continue
		# MODELOS 3D: cada paso es un modelo 3D intermedio
		if A.has_method("is_mannequin") and Bn.has_method("is_mannequin"):
			for i in n:
				var lt4 := ease_t(float(i + 1) / float(n + 1), ease_mode)
				var m3: Node2D = _model_step(A, Bn, lt4)
				var c4 := ca.lerp(cb, lt4)
				var pos4: Vector2 = A.position.lerp(Bn.position, lt4)
				if spine.size() >= 2:
					var at4: Array = _at(spine, scum, (float(si) + lt4) / float(segs))
					pos4 = at4[0]
				else:
					var x4 := _shape_xf(lt4, ca, cb, c4, P, orient)
					pos4 = x4 * pos4
					m3.size *= x4.get_scale().x
				m3.position = pos4
				m3.rotation = lerp_angle(A.rotation, Bn.rotation, lt4)
				m3.modulate.a = lerpf(A.modulate.a, Bn.modulate.a, lt4)
				_apply_fx(m3, A, Bn, lt4)
				m3.name = "Paso %d-%d" % [si + 1, i + 1] if segs > 1 else "Paso %d" % (i + 1)
				_mark_step(m3, si * 1000 + i)
				g.add_child(m3)
				g.move_child(m3, Bn.get_index())
			continue
		# GRUPOS: cada paso es un grupo con sus hijos fusionados por parejas
		# (en orden) y la transformación del grupo interpolada
		if _is_group(A) and _is_group(Bn):
			var pa_parts := _group_parts(A)
			var pb_parts := _group_parts(Bn)
			var m := mini(pa_parts.size(), pb_parts.size())
			for i in n:
				var lt3 := ease_t(float(i + 1) / float(n + 1), ease_mode)
				var grp := Node2D.new()
				grp.name = "Paso %d-%d" % [si + 1, i + 1] if segs > 1 else "Paso %d" % (i + 1)
				grp.set_meta("shape_type", "group")
				grp.position = A.position.lerp(Bn.position, lt3)
				grp.rotation = lerp_angle(A.rotation, Bn.rotation, lt3)
				grp.scale = A.scale.lerp(Bn.scale, lt3)
				if spine.size() >= 2:
					var at3: Array = _at(spine, scum, (float(si) + lt3) / float(segs))
					grp.position = at3[0]
					if orient:
						grp.rotation = (at3[1] as Vector2).angle()
				else:
					var xg := _shape_xf(lt3, ca, cb, ca.lerp(cb, lt3), P, orient)
					grp.position = xg * grp.position
					grp.rotation += xg.get_rotation()
					grp.scale *= xg.get_scale()
				for k in m:
					var ca_n: Node2D = pa_parts[k]
					var cb_n: Node2D = pb_parts[k]
					var cc := _closed(ca_n) and _closed(cb_n)
					var qq := correspond(outline(ca_n), outline(cb_n), cc)
					var child := _step_node(ca_n, cb_n, _tidy(_lerp_pts(qq[0], qq[1], lt3), cc), lt3, cc)
					if child:
						grp.add_child(child)
				# piezas SOBRANTES (los grupos no tienen las mismas): las de A se
				# desvanecen y las de B aparecen poco a poco
				for side in [[pa_parts, 1.0], [pb_parts, 0.0]]:
					var parts: Array = side[0]
					for k in range(m, parts.size()):
						var pn: Node2D = parts[k]
						var pc := _closed(pn)
						var extra := _step_node(pn, pn, resample(outline(pn), SAMPLES, pc), 0.0, pc)
						if extra:
							extra.modulate.a *= absf(float(side[1]) - lt3)
							grp.add_child(extra)
				_mark_step(grp, si * 1000 + i)
				g.add_child(grp)
				g.move_child(grp, Bn.get_index())
			continue
		# «Girar y escalar»: la forma se interpola SIN su giro / escala y luego
		# se aplican giro y escala intermedios (un cuadrado girado no encoge)
		var rot_scale := bool(params(g).get("rot_scale", false)) and not (A is Line2D)
		var la_pts := PackedVector2Array()
		var lb_pts := PackedVector2Array()
		if rot_scale:
			var lcp := correspond(A.transform.affine_inverse() * ra, Bn.transform.affine_inverse() * rb, seg_closed)
			la_pts = lcp[0]
			lb_pts = lcp[1]
		var as_line := A is Line2D and Bn is Line2D
		var hole_pairs: Array = []
		for h in maxi(ha.size(), hb.size()):
			if h < ha.size() and h < hb.size():
				hole_pairs.append(correspond(ha[h], hb[h], true) + [0])
			elif h < ha.size():
				hole_pairs.append([ha[h], ha[h], -1])   # de A: desaparece
			else:
				hole_pairs.append([hb[h], hb[h], 1])    # de B: aparece
		var ctx := {"a": A, "b": Bn, "pa": pa, "pb": pb, "la": la_pts, "lb": lb_pts, "rot_scale": rot_scale, "holes": hole_pairs,
			"spine": spine, "scum": scum, "si": si, "segs": segs, "p": P, "orient": orient, "ease": ease_mode, "closed": seg_closed,
			"ca": ca, "cb": cb, "n": n, "perceptual": _perceptual}
		if not as_line and _fits_view(ctx):
			_view_steps(g, ctx)
			continue
		for i in n:
			if not as_line:
				var s := _figure_step(ctx, i)
				_mark_step(s, si * 1000 + i)
				g.add_child(s)
				g.move_child(s, Bn.get_index())   # justo debajo de la clave siguiente
				continue
			# Pincel → pincel: trazos de pincel con puntos, grosor y color
			# interpolados y el mismo estilo de pincel que A.
			var lt := ease_t(float(i + 1) / float(n + 1), ease_mode)
			var la := A as Line2D
			var lb2 := Bn as Line2D
			var ln := Line2D.new()
			ln.points = _step_xf(ctx, lt) * _lerp_pts(pa, pb, lt)
			ln.width = lerpf(la.width, lb2.width, lt)
			ln.default_color = mix_col(la.default_color, lb2.default_color, lt)
			ln.width_curve = la.width_curve
			ln.joint_mode = la.joint_mode
			ln.begin_cap_mode = la.begin_cap_mode
			ln.end_cap_mode = la.end_cap_mode
			ln.modulate.a = lerpf(la.modulate.a, lb2.modulate.a, lt)
			_apply_fx(ln, la, lb2, lt)
			for mk in ["brush_style", "nib_angle", "brush_obj", "brush_texture", "brush_geo"]:
				if la.has_meta(mk):
					ln.set_meta(mk, la.get_meta(mk))
			ln.name = "Paso %d-%d" % [si + 1, i + 1] if segs > 1 else "Paso %d" % (i + 1)
			_mark_step(ln, si * 1000 + i)
			g.add_child(ln)
			g.move_child(ln, Bn.get_index())
			if ln.has_meta("brush_style"):
				load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(ln)
	g.set_meta("_blend_sig", signature(g))

# ── pasos de figuras ─────────────────────────────────────────────────────────
## Colocación del paso en el momento `lt`: guía, curvatura y escala en el centro.
static func _step_xf(c: Dictionary, lt: float) -> Transform2D:
	var c_now: Vector2 = (c["ca"] as Vector2).lerp(c["cb"], lt)
	if (c["spine"] as PackedVector2Array).size() >= 2:
		var at: Array = _at(c["spine"], c["scum"], (float(c["si"]) + lt) / float(c["segs"]))
		return Transform2D((at[1] as Vector2).angle() if c["orient"] else 0.0, at[0]) * Transform2D(0.0, -c_now)
	return _shape_xf(lt, c["ca"], c["cb"], c_now, c["p"], c["orient"])

## Paso `i` de una fusión de figuras o trazados, como figura normal.
static func _figure_step(c: Dictionary, i: int) -> Node2D:
	if not is_instance_valid(c["a"]) or not is_instance_valid(c["b"]):
		return null
	_perceptual = c["perceptual"]
	var A: Node2D = c["a"]
	var Bn: Node2D = c["b"]
	var closed: bool = c["closed"]
	var lt := ease_t(float(i + 1) / float(int(c["n"]) + 1), c["ease"])
	var ca: Vector2 = c["ca"]
	var cb: Vector2 = c["cb"]
	var c_now := ca.lerp(cb, lt)
	var pts: PackedVector2Array
	if c["rot_scale"]:
		pts = _mid_xf(A, Bn, lt) * _lerp_pts(c["la"], c["lb"], lt)
	else:
		pts = _lerp_pts(c["pa"], c["pb"], lt)
	var step_xf := _step_xf(c, lt)
	pts = _tidy(step_xf * pts, closed)
	# agujeros del paso
	var holes: Array = []
	for hp in c["holes"]:
		var hpts: PackedVector2Array
		if int(hp[2]) == 0:
			hpts = _lerp_pts(hp[0], hp[1], lt)
		else:
			var k_h := (1.0 - lt) if int(hp[2]) < 0 else lt
			var hc := _centroid(hp[0])
			# el agujero viaja con su figura (de A o de B) mientras se cierra / abre
			var mv := (c_now - ca) if int(hp[2]) < 0 else (c_now - cb)
			hpts = Transform2D(0.0, Vector2(k_h, k_h), 0.0, hc + mv) * (Transform2D(0.0, -hc) * (hp[0] as PackedVector2Array))
			if k_h < 0.03:
				continue
		holes.append(step_xf * hpts)
	var s: Node2D
	if closed and (_has_grad(A) or _has_grad(Bn)):
		# Con DEGRADADO: polígono (VectorShape, que sí lo dibuja) con el
		# degradado interpolado entre las dos claves.
		var pg := VectorPolygon.new()
		pg.is_regular = false
		pg.vertices = pts
		_lerp_gradient(pg, A, Bn, lt)
		s = pg
	else:
		var curve := Curve2D.new()
		for v in pts:
			curve.add_point(v)
		var vp := VectorPath.new()
		vp.curve = curve
		vp.closed = closed
		if not holes.is_empty() and "subpaths" in vp:
			var subs: Array[Curve2D] = []   # (tipado: un Array sin tipo no se asignaba)
			for hpts2 in holes:
				var hc2 := Curve2D.new()
				for v2 in (hpts2 as PackedVector2Array):
					hc2.add_point(v2)
				subs.append(hc2)
			vp.subpaths = subs
		s = vp
	s.name = "Paso %d-%d" % [int(c["si"]) + 1, i + 1] if int(c["segs"]) > 1 else "Paso %d" % (i + 1)
	s.fill_color = mix_col(_get_col(A, "fill_color"), _get_col(Bn, "fill_color"), lt)
	s.stroke_color = mix_col(_get_col(A, "stroke_color"), _get_col(Bn, "stroke_color"), lt)
	s.stroke_width = _mid_width(A, Bn, lt)
	s.modulate.a = lerpf(A.modulate.a, Bn.modulate.a, lt)
	_apply_fx(s, A, Bn, lt)
	return s

static func _mid_xf(a: Node2D, b: Node2D, t: float) -> Transform2D:
	return Transform2D(lerp_angle(a.rotation, b.rotation, t), a.scale.lerp(b.scale, t), 0.0, a.position.lerp(b.position, t))

static func _mid_width(a: Node2D, b: Node2D, t: float) -> float:
	return lerpf(float(a.get("stroke_width") if "stroke_width" in a else 0.0), float(b.get("stroke_width") if "stroke_width" in b else 0.0), t)

## ── muchos pasos: todos en un solo objeto (blend_steps_view.gd) ──
const VIEW_FROM := 33        # pasos: hasta 32, una figura por paso, como siempre
const VIEW_FROM_GRAD := 9    # con degradado cada figura cuesta diez veces más
static var one_view := true   # falso: siempre una figura por paso (pruebas)
const _View = preload("res://script_gdscript/shapes/blend_steps_view.gd")
const _PG = preload("res://script_gdscript/shapes/path_gradient.gd")

## ¿Los pasos son solo relleno y línea? (sin agujeros, efectos ni filtros)
static func _fits_view(c: Dictionary) -> bool:
	var A: Node2D = c["a"]
	var Bn: Node2D = c["b"]
	var grad: bool = c["closed"] and (_has_grad(A) or _has_grad(Bn))
	if not one_view or int(c["n"]) < (VIEW_FROM_GRAD if grad else VIEW_FROM) or not (c["holes"] as Array).is_empty() or (c["pa"] as PackedVector2Array).size() < 2:
		return false
	for k in [A, Bn]:
		if not _appearance_fx(k).is_empty() or not (k.get_meta("filters", []) as Array).is_empty():
			return false
	return true

static func _view_steps(g: Node2D, c: Dictionary) -> void:
	var A: Node2D = c["a"]
	var Bn: Node2D = c["b"]
	var n: int = c["n"]
	var si: int = c["si"]
	var closed: bool = c["closed"]
	var view: Node2D = null
	var old: Array = g.get_meta(&"_views", [])
	for v in old:   # el de antes: se queda en su sitio
		if is_instance_valid(v) and int(v.get_meta(STEP_META, -1)) == si * 1000:
			view = v
	old.erase(view)
	if view == null:
		view = _View.new()
		view.name = "Pasos %d" % (si + 1) if int(c["segs"]) > 1 else "Pasos"
		_mark_step(view, si * 1000)
		g.add_child(view)
	if view.get_index() != Bn.get_index() - 1:
		g.move_child(view, Bn.get_index() - (1 if view.get_index() < Bn.get_index() else 0))
	var had: Dictionary = view.data()
	# contornos alrededor de su centro: mover una clave no los cambia
	var rot_scale: bool = c["rot_scale"]
	var la: PackedVector2Array = c["la"] if rot_scale else Transform2D(0.0, -(c["ca"] as Vector2)) * (c["pa"] as PackedVector2Array)
	var lb: PackedVector2Array = c["lb"] if rot_scale else Transform2D(0.0, -(c["cb"] as Vector2)) * (c["pb"] as PackedVector2Array)
	var grad := closed and (_has_grad(A) or _has_grad(Bn))
	var fa := _get_col(A, "fill_color")
	var fb := _get_col(Bn, "fill_color")
	var sa := _get_col(A, "stroke_color")
	var sb := _get_col(Bn, "stroke_color")
	var with_fill := closed and (grad or fa.a > 0.0 or fb.a > 0.0)
	var with_line := (_mid_width(A, Bn, 0.0) > 0.0 or _mid_width(A, Bn, 1.0) > 0.0) and (sa.a > 0.0 or sb.a > 0.0)
	var geo: Dictionary = had.get("geo", {})
	if geo.is_empty() or had["closed"] != closed or geo["line"] != with_line or had["with_fill"] != with_fill \
			or not _same_pts(had["la"], la) or not _same_pts(had["lb"], lb):
		geo = _View.geometry(la, lb, closed, with_fill, with_line)
	else:
		la = had["la"]
		lb = had["lb"]
	var t := PackedFloat32Array()
	var width := PackedFloat32Array()
	var alpha := PackedFloat32Array()
	var xf: Array = []
	for arr in [t, width, alpha]:
		arr.resize(n)
	xf.resize(n)
	var ease_mode: String = c["ease"]
	var plain: bool = not rot_scale and (c["spine"] as PackedVector2Array).size() < 2 \
		and is_zero_approx(float(c["p"].get("bend", 0.0))) and is_equal_approx(float(c["p"].get("mid_scale", 100.0)), 100.0)
	var turns := false
	for i in n:
		var lt := ease_t(float(i + 1) / float(n + 1), ease_mode)
		t[i] = lt
		width[i] = _mid_width(A, Bn, lt)
		alpha[i] = lerpf(A.modulate.a, Bn.modulate.a, lt)
		var c_now: Vector2 = (c["ca"] as Vector2).lerp(c["cb"], lt)
		if plain:
			xf[i] = Transform2D(0.0, c_now)
		else:
			xf[i] = _step_xf(c, lt) * (_mid_xf(A, Bn, lt) if rot_scale else Transform2D(0.0, c_now))
			turns = turns or absf((xf[i] as Transform2D).x.y) > 1e-6 or absf((xf[i] as Transform2D).y.x) > 1e-6
	var d := {"geo": geo, "la": la, "lb": lb, "closed": closed, "with_fill": with_fill, "t": t, "xf": xf, "width": width, "alpha": alpha,
		"make": _figure_step_of.bind(c, si)}
	var ckey := hash([fa, fb, sa, sb, t, _perceptual])
	if had.get("ckey") == ckey:
		d["fill"] = had["fill"]
		d["line"] = had["line"]
	else:
		d["fill"] = _mix_row(fa, fb, t)
		d["line"] = _mix_row(sa, sb, t)
	d["ckey"] = ckey
	if grad:
		_view_gradient(d, had, A, Bn, turns)
	view.set_data(d)

## Paso `i` pedido por el objeto único que está en `g`. En una copia de la
## fusión, los datos hablan de las claves del original: se toman las suyas.
static func _figure_step_of(i: int, g: Node, c: Dictionary, si: int) -> Node2D:
	if not is_instance_valid(c["a"]) or (g != null and (c["a"] as Node).get_parent() != g):
		var K := keys(g) if g is Node2D else []
		if si + 1 >= K.size():
			return null
		c["a"] = K[si]
		c["b"] = K[si + 1]
	return _figure_step(c, i)

## Los mismos contornos, salvo el redondeo de restar otro centro.
static func _same_pts(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i].distance_squared_to(b[i]) > 1e-5:
			return false
	return true

static func _mix_row(a: Color, b: Color, t: PackedFloat32Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(t.size())
	if a == b:
		out.fill(a)
		return out
	for i in t.size():
		out[i] = mix_col(a, b, t[i])
	return out

const RAMP_W := 256
const RAMP_ROWS := 33

## Degradado de todos los pasos: una imagen con la mezcla de colores (de A
## arriba a B abajo) y, por paso, su tipo, sus puntos y la caja de la forma.
static func _view_gradient(d: Dictionary, had: Dictionary, A: Node2D, Bn: Node2D, turns: bool) -> void:
	var ga := _grad_of(A)
	var gb := _grad_of(Bn)
	var rkey := hash([ga.offsets, ga.colors, ga.interpolation_mode, gb.offsets, gb.colors, gb.interpolation_mode, _perceptual])
	if had.get("rkey") == rkey:
		d["ramp"] = had["ramp"]
	else:
		var dst := VectorPolygon.new()
		var img := Image.create(RAMP_W, RAMP_ROWS, false, Image.FORMAT_RGBA8)
		for r in RAMP_ROWS:
			_lerp_gradient(dst, A, Bn, float(r) / float(RAMP_ROWS - 1))
			for x in RAMP_W:
				img.set_pixel(x, r, dst.fill_gradient.sample(float(x) / float(RAMP_W - 1)))
		dst.free()
		d["ramp"] = ImageTexture.create_from_image(img)
	d["rkey"] = rkey
	var t: PackedFloat32Array = d["t"]
	var types := PackedInt32Array()
	var gends: Array = []
	for lt in t:
		var gm := _grad_place(A, Bn, lt)
		var ends_at := _PG.ends_of(gm[0], gm[1], gm[2], gm[3])
		types.append(gm[0])
		gends.append(Vector4(ends_at[0].x, ends_at[0].y, ends_at[1].x, ends_at[1].y))
	d["gtype"] = types
	d["gends"] = gends
	# caja de cada paso: sin giros, la de la mezcla (se mira en 33 momentos)
	var boxes: Array = []
	if turns:
		for i in t.size():
			boxes.append(_bounds_of((d["xf"][i] as Transform2D) * _View.mixed(d["geo"], t[i])))
	else:
		var geo: Dictionary = d["geo"]
		if not geo.has("boxes"):
			var bs: Array = []
			for k in 33:
				bs.append(_bounds_of(_View.mixed(geo, float(k) / 32.0)))
			geo["boxes"] = bs
		for i in t.size():
			var f := clampf(t[i], 0.0, 1.0) * 32.0
			var k := mini(int(f), 31)
			var b0: Rect2 = geo["boxes"][k]
			var b1: Rect2 = geo["boxes"][k + 1]
			var x: Transform2D = d["xf"][i]
			boxes.append(x * Rect2(b0.position.lerp(b1.position, f - k), b0.size.lerp(b1.size, f - k)))
	d["boxes"] = boxes

## Interpolación de transformación / 3D falso desde UN solo objeto A (sin objeto B
## y sin crear capas visibles en Capas). Soporta texto, figuras, trazados y líneas.
static func _rebuild_single(g: Node2D, A: Node2D, P: Dictionary, spine: PackedVector2Array, scum: PackedFloat32Array) -> void:
	var n := clampi(int(P.get("steps", 24)), 0, 500)
	if String(P.get("mode", "steps")) == "distance":
		var dist_v := Vector2(float(P.get("offset_x", 36.0)), float(P.get("offset_y", 36.0))).length()
		var sp_len := scum[scum.size() - 1] if scum.size() > 0 else 0.0
		n = clampi(int(floor((sp_len if sp_len > 0.0 else dist_v) / maxf(float(P.get("spacing", 4.0)), 0.5))), 0, 500)
	if n <= 0:
		return
	var ease_mode := String(P.get("ease", "linear"))
	var off := Vector2(float(P.get("offset_x", 36.0)), float(P.get("offset_y", 36.0)))
	var end_sc := clampf(float(P.get("end_scale", 100.0)) / 100.0, 0.05, 8.0)
	var end_rot := deg_to_rad(float(P.get("end_rotation", 0.0)))
	var use_col := bool(P.get("use_end_color", true))
	var ec_raw = P.get("end_color", "#1e293b")
	var end_col: Color = ec_raw if ec_raw is Color else Color.from_string(String(ec_raw), Color(0.12, 0.16, 0.23, 1.0))
	var end_op := clampf(float(P.get("end_opacity", 1.0)), 0.0, 1.0)
	var front_top := bool(P.get("front_on_top", true))
	var orient := bool(P.get("orient", false))

	var ra := outline(A)
	var ca := _centroid(ra) if ra.size() >= 2 else A.position
	var cb := ca + off
	var is_txt := _is_text(A)
	var is_ln := A is Line2D
	var seg_closed := _closed(A)
	var ha: Array = rings(A).slice(1) if (not is_txt and not is_ln and seg_closed) else []
	var base_fill := _get_col(A, "fill_color")
	var base_stroke := _get_col(A, "stroke_color")
	var base_sw := float(A.get("stroke_width")) if "stroke_width" in A else 0.0
	# COLOR DEL VOLUMEN (lateral de la extrusión): si está activo, los pasos
	# usan ese color en vez del de la cara (y van hacia el color final si
	# también está activo). Relleno y trazo, para un lateral sólido.
	var use_side := bool(P.get("use_side_color", false))
	var side_col := Color.WHITE
	if use_side:
		var sd_raw = P.get("side_color", "#b91c1c")
		side_col = sd_raw if sd_raw is Color else Color.from_string(String(sd_raw), Color(0.73, 0.11, 0.11, 1.0))
		base_fill = Color(side_col.r, side_col.g, side_col.b, base_fill.a)
		if base_stroke.a > 0.01:
			base_stroke = Color(side_col.r, side_col.g, side_col.b, base_stroke.a)
	# Texto: plantilla serializada UNA vez (sin efectos ni filtros) y pasos
	# reutilizados si el texto no cambió desde la última vez.
	var txt_tpl := {}
	var txt_pool: Array = []
	var txt_fill = null
	var txt_stroke = null
	if is_txt:
		txt_tpl = _text_step_template(A)
		var tsig := hash(var_to_str(txt_tpl))
		if int(g.get_meta(&"_txt_sig", 0)) == tsig:
			txt_pool = g.get_meta(&"_txt_pool", [])
			g.remove_meta(&"_txt_pool")
		g.set_meta(&"_txt_sig", tsig)
		var ic0: Node = _tree().root.get_node_or_null("InspectorCore") if _tree() else null
		if ic0 and ic0.has_method("_read"):
			txt_fill = ic0._read(A, "fill_color")
			txt_stroke = ic0._read(A, "stroke_color")
		if use_side:
			txt_fill = side_col
			if txt_stroke is Color and (txt_stroke as Color).a > 0.01:
				txt_stroke = Color(side_col.r, side_col.g, side_col.b, (txt_stroke as Color).a)

	# Si front_on_top es true, pintamos del paso más lejano (t=1) al más cercano
	# debajo de A, así el texto/figura original queda nítido encima del volumen 3D.
	var indices: Array = []
	if front_top:
		for i in range(n, 0, -1):
			indices.append(i)
	else:
		for i in range(1, n + 1):
			indices.append(i)

	var linked := _OB.is_linked(A)
	var vol: Array = []
	# Pasos reutilizados: casi siempre ya están en su orden; reordenar 24
	# nodos en cada movimiento del ratón costaba ~4 ms. Se comprueba al final.
	var placed: Array = []
	for step_ord in indices.size():
		var idx: int = indices[step_ord]
		var lt := ease_t(float(idx) / float(n), ease_mode)
		var sc := lerpf(1.0, end_sc, lt)
		var rot := end_rot * lt
		var c_now := ca.lerp(cb, lt)
		var step_xf := Transform2D.IDENTITY
		if spine.size() >= 2:
			var at: Array = _at(spine, scum, lt)
			var ang: float = (at[1] as Vector2).angle() + rot if orient else rot
			step_xf = Transform2D(ang, Vector2(sc, sc), 0.0, at[0]) * Transform2D(0.0, -ca)
		else:
			var bend_xf := _shape_xf(lt, ca, cb, c_now, P, orient)
			var base_xf := Transform2D(rot, Vector2(sc, sc), 0.0, c_now) * Transform2D(0.0, -ca)
			step_xf = bend_xf * base_xf

		var node: Node2D = null
		if is_txt:
			node = _text_single_step(A, step_xf, lt, use_col, end_col, end_op, txt_tpl, txt_pool, txt_fill, txt_stroke)
		elif is_ln:
			var la := A as Line2D
			if linked:   # TEXTO EN TRAZADO: todos los pasos en un solo trazo
				vol.append([step_xf * A.transform, lt, lerpf(la.modulate.a, la.modulate.a * end_op, lt)])
				continue
			var ln := Line2D.new()
			var lpts := PackedVector2Array()
			for v in la.points:
				lpts.append(step_xf * (A.transform * v))
			ln.points = lpts
			ln.width = la.width * sc
			var l0: Color = Color(side_col.r, side_col.g, side_col.b, la.default_color.a) if use_side else la.default_color
			ln.default_color = mix_col(l0, end_col, lt) if use_col else l0
			ln.width_curve = la.width_curve
			ln.joint_mode = la.joint_mode
			ln.begin_cap_mode = la.begin_cap_mode
			ln.end_cap_mode = la.end_cap_mode
			ln.modulate.a = lerpf(la.modulate.a, la.modulate.a * end_op, lt)
			for mk in ["brush_style", "nib_angle", "brush_obj", "brush_texture", "brush_geo"]:
				if la.has_meta(mk):
					ln.set_meta(mk, la.get_meta(mk))
			node = ln
		elif ra.size() >= 2:
			var pts := PackedVector2Array()
			for v in ra:
				pts.append(step_xf * v)
			pts = _tidy(pts, seg_closed)
			var curve := Curve2D.new()
			for v2 in pts:
				curve.add_point(v2)
			var vp := VectorPath.new()
			vp.curve = curve
			vp.closed = seg_closed
			if not ha.is_empty() and "subpaths" in vp:
				var subs: Array[Curve2D] = []
				for hring in ha:
					var hc := Curve2D.new()
					for hv in (hring as PackedVector2Array):
						hc.add_point(step_xf * hv)
					subs.append(hc)
				vp.subpaths = subs
			vp.fill_color = mix_col(base_fill, end_col, lt) if use_col else base_fill
			vp.stroke_color = mix_col(base_stroke, end_col, lt) if (use_col and base_stroke.a > 0.01) else base_stroke
			vp.stroke_width = base_sw * sc
			vp.modulate.a = lerpf(A.modulate.a, A.modulate.a * end_op, lt)
			node = vp

		if node == null:
			continue
		var nm := "Paso %d" % idx
		if String(node.name) != nm:   # renombrar comprueba los hermanos: caro
			node.name = nm
		_mark_step(node, idx - 1)
		if node.get_parent() != g:
			g.add_child(node)
		placed.append(node)
		if node is Line2D and node.has_meta("brush_style"):
			_BR.attach(node)
	if not vol.is_empty():
		placed.append(_volume(g, A as Line2D, {"base": side_col if use_side else null, "end": end_col if use_col else null, "steps": vol}))
	# Orden final: pasos del más lejano al más cercano y la cara ENCIMA
	# (front_on_top) o la cara debajo y luego los pasos. Solo se reordena si
	# hace falta. (Ojo: move_child(n, índice_de_A) con n ANTES de A lo deja
	# DETRÁS de A: así la cara acababa tapada por el volumen.)
	if not placed.is_empty():
		var first := A.get_index() - placed.size() if front_top else A.get_index() + 1
		var ordered := true
		for i in placed.size():
			if (placed[i] as Node).get_index() != first + i:
				ordered = false
				break
		if not ordered:
			if not front_top:
				g.move_child(A, -1)
			for pn in placed:
				g.move_child(pn, -1)
			if front_top:
				g.move_child(A, -1)
	if not txt_pool.is_empty():
		g.set_meta(&"_txt_pool", txt_pool)   # sobrantes (menos pasos): fuera
	if bool(P.get("shadow", false)) and ra.size() >= 3 and not is_ln:
		_add_single_shadow(g, ra, n, P, ca, cb, end_sc, end_rot, ease_mode, orient, spine, scum)

## Copia de los datos del pincel con los colores mezclados.
## El trazo único del volumen de un texto en curva (object_brush.gd, TINT).
static func _volume(g: Node2D, la: Line2D, tint: Dictionary) -> Line2D:
	var ln: Line2D = null
	if g.has_meta(&"_ln_vol"):
		ln = g.get_meta(&"_ln_vol")
		g.remove_meta(&"_ln_vol")
	if not is_instance_valid(ln):
		ln = Line2D.new()
		ln.name = "Volumen"
	if ln.points != la.points:
		ln.points = la.points
	ln.width = la.width
	ln.default_color = la.default_color
	ln.set_meta("brush_style", "object")
	ln.set_meta(_OB.TINT, tint)
	# los efectos de forma (Onda…) también dan forma al volumen
	var sfx: Array = _BR.shape_fx(la)
	if not sfx.is_empty():
		ln.set_meta("effects", sfx.duplicate(true))
	elif ln.has_meta("effects"):
		ln.remove_meta("effects")
	_mark_step(ln, 0)
	if ln.get_parent() != g:
		g.add_child(ln)
	_BR.attach(ln)
	return ln

static func tint_col(c: Color, base: Variant, end: Variant, t: float) -> Color:
	if base is Color:
		c = Color(base.r, base.g, base.b, c.a)
	return mix_col(c, end, t) if end is Color else c

static func _tint_brush(bo: Dictionary, base: Variant, end: Variant, t: float) -> Dictionary:
	var OB = load("res://script_gdscript/shapes/object_brush.gd")
	var src: Array = OB.from_data(bo.get("src", []))
	for obj in src:
		for pc in obj:
			pc["col"] = tint_col(pc["col"], base, end, t)
	var out := bo.duplicate()
	out["src"] = OB.to_data(src)
	return out

## Sombra guardada para reutilizar que esta vez no hizo falta (sombra
## desactivada, fusión de dos objetos…): se libera.
static func _drop_unused_shadow(g: Node2D) -> void:
	if g.has_meta(&"_shadow_reuse"):
		var old = g.get_meta(&"_shadow_reuse")
		g.remove_meta(&"_shadow_reuse")
		if is_instance_valid(old):
			if (old as Node).get_parent():
				(old as Node).get_parent().remove_child(old)
			(old as Node).queue_free()

## Sombra del 3D falso: la silueta de TODO el volumen (unión de la cara y
## de unos pasos repartidos; como mucho 12 uniones = barato) con la sombra
## paralela de los efectos (GPU, color / desplazamiento / desenfoque). Va
## la primera del grupo, debajo de todo, y se rehace con la fusión.
static func _add_single_shadow(g: Node2D, ra: PackedVector2Array, n: int, P: Dictionary, ca: Vector2, cb: Vector2,
		end_sc: float, end_rot: float, ease_mode: String, orient: bool, spine: PackedVector2Array, scum: PackedFloat32Array) -> void:
	var sil: PackedVector2Array = ra
	var samples := mini(n, 12)
	for k in range(1, samples + 1):
		var idx := int(round(float(k) * float(n) / float(samples)))
		var lt := ease_t(float(idx) / float(n), ease_mode)
		var sc := lerpf(1.0, end_sc, lt)
		var rot := end_rot * lt
		var xf := Transform2D.IDENTITY
		if spine.size() >= 2:
			var at: Array = _at(spine, scum, lt)
			var ang: float = (at[1] as Vector2).angle() + rot if orient else rot
			xf = Transform2D(ang, Vector2(sc, sc), 0.0, at[0]) * Transform2D(0.0, -ca)
		else:
			var c_now := ca.lerp(cb, lt)
			xf = _shape_xf(lt, ca, cb, c_now, P, orient) * Transform2D(rot, Vector2(sc, sc), 0.0, c_now) * Transform2D(0.0, -ca)
		var step_pts := PackedVector2Array()
		for v in ra:
			step_pts.append(xf * v)
		var merged := Geometry2D.merge_polygons(sil, step_pts)
		var best := PackedVector2Array()
		var best_a := 0.0
		for poly in merged:
			var a := absf(_area(poly))
			if a > best_a:
				best_a = a
				best = poly
		if best.size() >= 3:
			sil = best
	var sc_raw = P.get("shadow_color", "#0f172a")
	var sc_col: Color = sc_raw if sc_raw is Color else Color.from_string(String(sc_raw), Color(0.06, 0.09, 0.16))
	sc_col.a = clampf(float(P.get("shadow_opacity", 0.45)), 0.0, 1.0)
	var curve := Curve2D.new()
	for v in sil:
		curve.add_point(v)
	var fx := [{"type": "drop_shadow", "enabled": true, "color": sc_col.to_html(true),
		"offset_x": float(P.get("shadow_x", 18.0)), "offset_y": float(P.get("shadow_y", 24.0)),
		"blur": maxf(0.0, float(P.get("shadow_blur", 16.0))), "spread": 0.0}]
	var old = g.get_meta(&"_shadow_reuse") if g.has_meta(&"_shadow_reuse") else null
	if g.has_meta(&"_shadow_reuse"):
		g.remove_meta(&"_shadow_reuse")
	if is_instance_valid(old) and old is VectorPath:
		var vr := old as VectorPath
		vr.curve = curve
		if var_to_str(vr.effects) != var_to_str(fx):
			vr.effects = fx
		if vr.get_parent() != g:
			g.add_child(vr)
		g.move_child(vr, 0)
		return
	var vp := VectorPath.new()
	vp.curve = curve
	vp.closed = true
	vp.fill_color = Color(0, 0, 0, 0)
	vp.stroke_width = 0.0
	vp.effects = fx
	vp.name = "Sombra 3D"
	_mark_step(vp, -1)
	vp.set_meta(&"_blend_shadow", true)
	g.add_child(vp)
	g.move_child(vp, 0)

## Claves visuales que NO pasan a los pasos del volumen: los efectos y
## filtros son de la CARA delantera (como el 3D de Illustrator). Copiarlos a
## 24 pasos multiplicaba el coste por 24 (10 efectos + 5 filtros = 360 capas:
## congelaba la app al arrastrar un indicador).
const STEP_DROP_KEYS := ["fx", "filters", "layer_fx", "custom_shader", "material", "fx_meta", "children",
	# un paso NO es máscara: cada uno recortaba (y pintaba su contorno) aparte
	"clip", "clip_mask", "clip_mask_target", "mask_by", "label_clip"]

static func _text_step_template(a: Node2D) -> Dictionary:
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var d: Dictionary = CS._serialize_element(a)
	for k in STEP_DROP_KEYS:
		d.erase(k)
	for k in ["pos", "rot", "scale", "name", STEP_META, END_META, SPINE_META]:
		d.erase(k)   # una copia NO es clave de la fusión (keys() la tomaba por la cara)
	return d

static func _drop_text_pool(g: Node2D) -> void:
	if not g.has_meta(&"_txt_pool"):
		return
	for c in g.get_meta(&"_txt_pool"):
		if is_instance_valid(c):
			if (c as Node).get_parent():
				(c as Node).get_parent().remove_child(c)
			(c as Node).queue_free()
	g.remove_meta(&"_txt_pool")

static func _text_single_step(a: Node2D, step_xf: Transform2D, t: float, use_col: bool, end_col: Color, end_op: float,
		tpl: Dictionary = {}, pool: Array = [], fill0 = null, stroke0 = null) -> Node2D:
	var n: Node2D = null
	var reused := false
	while not pool.is_empty() and n == null:
		var cand = pool.pop_front()   # mismo orden que el bucle: cada paso conserva su nombre
		if is_instance_valid(cand):
			n = cand
			reused = true
	if n == null:
		var CS = load("res://scripts/canvas/canvas_serializer.gd")
		var d: Dictionary = tpl.duplicate(true) if not tpl.is_empty() else _text_step_template(a)
		d["pos"] = [0.0, 0.0]
		d["rot"] = 0.0
		d["scale"] = [1.0, 1.0]
		d["name"] = String(a.name)
		var holder := Node2D.new()
		CS.instantiate_elements(holder, [d])
		if holder.get_child_count() == 0:
			holder.free()
			return null
		n = holder.get_child(0)
		holder.remove_child(n)
		holder.free()
		for mk in [END_META, SPINE_META]:
			if n.has_meta(mk):
				n.remove_meta(mk)
		n.set_meta(&"_txt_step", true)
	var xf := step_xf * a.transform
	n.position = xf.origin
	n.rotation = xf.get_rotation()
	n.scale = xf.get_scale()
	n.modulate.a = lerpf(a.modulate.a, a.modulate.a * end_op, t)
	var ic: Node = _tree().root.get_node_or_null("InspectorCore") if _tree() else null
	if ic and ic.has_method("_read") and ic.has_method("_write_prop"):
		var ca = fill0 if fill0 != null else ic._read(a, "fill_color")
		var cs = stroke0 if stroke0 != null else ic._read(a, "stroke_color")
		# el lateral se oscurece hacia el color final: relleno Y trazo (como
		# en las figuras; antes el trazo del texto quedaba sin sombrear)
		# lo último escrito se guarda en el paso: leer por el inspector 48
		# veces por movimiento costaba ~5 ms
		# Solo si el color cambia DE VERDAD: con un paso más (cápsula de pasos)
		# cada copia cambia ~2/255 o menos y reescribirlo rehacía la
		# maquetación de las 100 copias (~110 ms por fotograma al arrastrar).
		if ca is Color:
			var want_f: Color = mix_col(ca, end_col, t) if use_col else ca
			if not reused or not _col_close(n.get_meta(&"_b3d_f", false), want_f):
				ic._write_prop(n, "fill_color", want_f)
				n.set_meta(&"_b3d_f", want_f)
		if cs is Color and (cs as Color).a > 0.01:
			var want_s: Color = mix_col(cs, end_col, t) if use_col else cs
			if not reused or not _col_close(n.get_meta(&"_b3d_s", false), want_s):
				ic._write_prop(n, "stroke_color", want_s)
				n.set_meta(&"_b3d_s", want_s)
	return n

## ¿Colores iguales a la vista? (diferencia < 2,5/255 por canal)
static func _col_close(a, b: Color) -> bool:
	if not (a is Color):
		return false
	var c := a as Color
	return absf(c.r - b.r) < 0.01 and absf(c.g - b.g) < 0.01 and absf(c.b - b.b) < 0.01 and absf(c.a - b.a) < 0.01

## Un paso (trazado o polígono con degradado) entre las piezas `a` y `b`.
static func _step_node(a: Node2D, b: Node2D, pts: PackedVector2Array, t: float, closed: bool) -> Node2D:
	var s: Node2D
	if closed and (_has_grad(a) or _has_grad(b)):
		var pg := VectorPolygon.new()
		pg.is_regular = false
		pg.vertices = pts
		_lerp_gradient(pg, a, b, t)
		s = pg
	else:
		var curve := Curve2D.new()
		for v in pts:
			curve.add_point(v)
		var vp := VectorPath.new()
		vp.curve = curve
		vp.closed = closed
		s = vp
	s.name = String(a.name)
	s.fill_color = mix_col(_get_col(a, "fill_color"), _get_col(b, "fill_color"), t)
	s.stroke_color = mix_col(_get_col(a, "stroke_color"), _get_col(b, "stroke_color"), t)
	s.stroke_width = lerpf(float(a.get("stroke_width") if "stroke_width" in a else 0.0), float(b.get("stroke_width") if "stroke_width" in b else 0.0), t)
	s.modulate.a = lerpf(a.modulate.a, b.modulate.a, t)
	_apply_fx(s, a, b, t)
	return s

## Paso de TEXTO entre A y B en `t` (copia por el serializador del proyecto).
## Piezas de las letras de un texto, en coordenadas del grupo:
## [{"outer": contorno, "holes": [agujeros…]}, …] en orden de lectura. Una
## letra puede dar varias piezas (la «i»: palo y punto).
static func _text_parts(n: Node2D) -> Array:
	var lb = n.get_node_or_null("DisplayLabel")
	if lb == null or not lb.has_method("glyph_shapes"):
		return []
	var xf: Transform2D = n.transform * (lb as Control).get_transform()
	var out: Array = []
	for glyph in lb.glyph_shapes():
		var cs: Array = (glyph as Array).duplicate()
		cs.sort_custom(func(p, q) -> bool: return absf(_area(p)) > absf(_area(q)))
		var comps: Array = []
		for c in cs:
			var host = null
			for comp in comps:
				if Geometry2D.is_point_in_polygon((c as PackedVector2Array)[0], comp["outer"]):
					host = comp
					break
			if host != null:
				(host["holes"] as Array).append(c)
			else:
				comps.append({"outer": c, "holes": []})
		comps.sort_custom(func(p, q) -> bool: return _centroid(p["outer"]).x < _centroid(q["outer"]).x)
		for comp in comps:
			var holes: Array = []
			for h in comp["holes"]:
				holes.append(xf * (h as PackedVector2Array))
			out.append({"outer": xf * (comp["outer"] as PackedVector2Array), "holes": holes})
	return out

static func _text_color(n: Node) -> Color:
	var ic: Node = _tree().root.get_node_or_null("InspectorCore") if _tree() else null
	if ic and ic.has_method("_read"):
		var c = ic._read(n, "fill_color")
		if c is Color:
			return c
	return n.get_meta("text_color", Color.BLACK)

## Pasos de la fusión entre dos textos distintos: cada paso es un grupo con
## una forma por letra. Las letras se emparejan en orden; con sus agujeros
## emparejados también (los que sobran se cierran / abren). Las letras que
## sobran en un texto encogen hasta desaparecer (o crecen desde nada).
static func _text_morph(g: Node2D, A: Node2D, Bn: Node2D, pa_parts: Array, pb_parts: Array, n: int, si: int, segs: int,
		ca: Vector2, cb: Vector2, P: Dictionary, orient: bool, ease_mode: String, spine: PackedVector2Array, scum: PackedFloat32Array) -> void:
	var col_a := _text_color(A)
	var col_b := _text_color(Bn)
	var m := mini(pa_parts.size(), pb_parts.size())
	var pairs: Array = []
	for k in maxi(pa_parts.size(), pb_parts.size()):
		if k < m:
			var qa: Dictionary = pa_parts[k]
			var qb: Dictionary = pb_parts[k]
			var cp := correspond(qa["outer"], qb["outer"], true)
			var hp: Array = []
			var ha: Array = qa["holes"]
			var hb: Array = qb["holes"]
			for h in maxi(ha.size(), hb.size()):
				if h < ha.size() and h < hb.size():
					hp.append(correspond(ha[h], hb[h], true) + [0])
				elif h < ha.size():
					hp.append([ha[h], ha[h], -1])
				else:
					hp.append([hb[h], hb[h], 1])
			pairs.append({"a": cp[0], "b": cp[1], "holes": hp, "side": 0})
		else:
			var extra: Dictionary = pa_parts[k] if k < pa_parts.size() else pb_parts[k]
			var side := -1 if k < pa_parts.size() else 1
			pairs.append({"a": extra["outer"], "b": extra["outer"], "holes": (extra["holes"] as Array).map(func(h): return [h, h, side]), "side": side})
	for i in n:
		var lt := ease_t(float(i + 1) / float(n + 1), ease_mode)
		var c_now := ca.lerp(cb, lt)
		var step_xf := Transform2D.IDENTITY
		if spine.size() >= 2:
			var at: Array = _at(spine, scum, (float(si) + lt) / float(segs))
			var xf := Transform2D(0.0, at[0])
			if orient:
				xf = Transform2D((at[1] as Vector2).angle(), at[0])
			step_xf = xf * Transform2D(0.0, -c_now)
		else:
			step_xf = _shape_xf(lt, ca, cb, c_now, P, orient)
		var grp := Node2D.new()
		grp.name = "Paso %d-%d" % [si + 1, i + 1] if segs > 1 else "Paso %d" % (i + 1)
		grp.set_meta("shape_type", "group")
		grp.modulate.a = lerpf(A.modulate.a, Bn.modulate.a, lt)
		var col := mix_col(col_a, col_b, lt)
		for pr in pairs:
			var side := int(pr["side"])
			var pts: PackedVector2Array
			var shrink := 1.0
			var mv := Vector2.ZERO
			if side == 0:
				pts = _lerp_pts(pr["a"], pr["b"], lt)
			else:
				shrink = (1.0 - lt) if side < 0 else lt
				if shrink < 0.03:
					continue
				var pc := _centroid(pr["a"])
				mv = (c_now - ca) if side < 0 else (c_now - cb)
				pts = Transform2D(0.0, Vector2(shrink, shrink), 0.0, pc + mv) * (Transform2D(0.0, -pc) * (pr["a"] as PackedVector2Array))
			var subs: Array[Curve2D] = []
			for hp in pr["holes"]:
				var hpts: PackedVector2Array
				var hs := int(hp[2])
				if hs == 0:
					hpts = _lerp_pts(hp[0], hp[1], lt)
				else:
					var k_h := (1.0 - lt) if hs < 0 else lt
					if side != 0:
						k_h = shrink
					if k_h < 0.03:
						continue
					var hc := _centroid(hp[0])
					var hmv := mv if side != 0 else ((c_now - ca) * 0.0)
					var base: PackedVector2Array = hp[0]
					if side != 0:
						# agujero de una letra sobrante: encoge con ella
						var pc2 := _centroid(pr["a"])
						base = Transform2D(0.0, Vector2(shrink, shrink), 0.0, pc2 + mv) * (Transform2D(0.0, -pc2) * base)
						hpts = base
					else:
						hpts = Transform2D(0.0, Vector2(k_h, k_h), 0.0, hc + hmv) * (Transform2D(0.0, -hc) * base)
				var hcv := Curve2D.new()
				for v in step_xf * hpts:
					hcv.add_point(v)
				subs.append(hcv)
			var curve := Curve2D.new()
			for v in _tidy(step_xf * pts, true):
				curve.add_point(v)
			var vp := VectorPath.new()
			vp.curve = curve
			vp.closed = true
			if not subs.is_empty() and "subpaths" in vp:
				vp.subpaths = subs
			vp.fill_color = col
			vp.stroke_width = 0.0
			grp.add_child(vp)
		_apply_fx(grp, A, Bn, lt)
		_mark_step(grp, si * 1000 + i)
		g.add_child(grp)
		g.move_child(grp, Bn.get_index())

static func _text_step(a: Node2D, b: Node2D, t: float) -> Node2D:
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var src: Node2D = a if t < 0.5 else b
	var d: Dictionary = CS._serialize_element(src)
	var holder := Node2D.new()
	CS.instantiate_elements(holder, [d])
	if holder.get_child_count() == 0:
		holder.free()
		return null
	var n: Node2D = holder.get_child(0)
	holder.remove_child(n)
	holder.free()
	n.position = a.position.lerp(b.position, t)
	n.rotation = lerp_angle(a.rotation, b.rotation, t)
	n.scale = a.scale.lerp(b.scale, t)
	n.modulate.a = lerpf(a.modulate.a, b.modulate.a, t)
	var ic: Node = _tree().root.get_node_or_null("InspectorCore") if _tree() else null
	if ic and ic.has_method("_read") and ic.has_method("_write_prop"):
		var fa = ic._read(a, "font_size")
		var fb = ic._read(b, "font_size")
		if fa != null and fb != null:
			ic._write_prop(n, "font_size", lerpf(float(fa), float(fb), t))
		var ca = ic._read(a, "fill_color")
		var cb = ic._read(b, "fill_color")
		if ca is Color and cb is Color:
			ic._write_prop(n, "fill_color", mix_col(ca, cb, t))
	return n

static func _has_grad(n: Node) -> bool:
	return "fill_gradient" in n and n.get("fill_gradient") is Gradient and (n.get("fill_gradient") as Gradient).get_point_count() >= 2

## Degradado de `n` como Gradient (un color liso = degradado de ese color).
static func _grad_of(n: Node) -> Gradient:
	if _has_grad(n):
		return n.get("fill_gradient")
	var g := Gradient.new()
	var c := _get_col(n, "fill_color")
	g.set_color(0, c)
	g.set_color(1, c)
	return g

## Degradado del paso `t` entre A y B: paradas de los dos, colores mezclados;
## tipo, ángulo y puntos también interpolados.
static func _lerp_gradient(dst: Node, a: Node, b: Node, t: float) -> void:
	var ga := _grad_of(a)
	var gb := _grad_of(b)
	var offs: Array = []
	for g in [ga, gb]:
		for i in g.get_point_count():
			var o := snappedf(g.get_offset(i), 0.0001)
			if not offs.has(o):
				offs.append(o)
	offs.sort()
	var out := Gradient.new()
	out.offsets = PackedFloat32Array(offs)
	var cols := PackedColorArray()
	for o in offs:
		cols.append(mix_col(ga.sample(o), gb.sample(o), t))
	out.colors = cols
	dst.fill_gradient = out
	var gm := _grad_place(a, b, t)
	dst.fill_gradient_type = gm[0]
	dst.fill_gradient_angle = gm[1]
	if gm[2] != Vector2(-1, -1):
		dst.fill_gradient_p0 = gm[2]
		dst.fill_gradient_p1 = gm[3]

## Tipo, ángulo y puntos del degradado en el paso `t`.
static func _grad_place(a: Node, b: Node, t: float) -> Array:
	var has_a := _has_grad(a)
	var has_b := _has_grad(b)
	var src_t: Node = a if (has_a and (t < 0.5 or not has_b)) else b
	var aa: float = float(a.get("fill_gradient_angle")) if has_a else float(b.get("fill_gradient_angle"))
	var ab: float = float(b.get("fill_gradient_angle")) if has_b else aa
	var none := Vector2(-1, -1)
	var p0a: Vector2 = a.get("fill_gradient_p0") if has_a else none
	var p0b: Vector2 = b.get("fill_gradient_p0") if has_b else none
	var p1a: Vector2 = a.get("fill_gradient_p1") if has_a else none
	var p1b: Vector2 = b.get("fill_gradient_p1") if has_b else none
	var out := [int(src_t.get("fill_gradient_type")) if "fill_gradient_type" in src_t else 0, lerp_angle(aa, ab, t), none, none]
	if p0a != none and p0b != none:
		out[2] = p0a.lerp(p0b, t)
		out[3] = p1a.lerp(p1b, t)
	elif p0a != none or p0b != none:
		out[2] = p0a if p0a != none else p0b
		out[3] = p1a if p1a != none else p1b
	return out

static func _get_col(n: Node, k: String) -> Color:
	return n.get(k) if k in n and n.get(k) is Color else Color(0, 0, 0, 0)

## Crea una Fusión de transformación / 3D falso desde UN solo objeto `a`
## (sin crear capas intermedias visibles en Capas).
## Si `n` está DENTRO de una máscara y la tapa entera, su volumen no se vería
## nunca (queda detrás de él mismo): el 3D va en la máscara, con `n` en su cara.
static func target_3d(n: Node2D) -> Node2D:
	var m := n.get_parent() as Node2D
	if m == null or load("res://script_gdscript/shapes/mask_mode.gd").mode_of(m) == "" or blend_of(m) != null:
		return n
	var VL = load("res://script_gdscript/shapes/vector_light.gd")
	if not VL.casts(m):
		return n
	var inner := _bounds_of(outline(n))
	if n is Sprite2D:
		inner = n.transform * (n as Sprite2D).get_rect()
	var outer := Rect2()
	for q in VL.shadow_polys(m):
		var b := _bounds_of(q)
		outer = b if outer.size == Vector2.ZERO else outer.merge(b)
	return m if outer.size != Vector2.ZERO and inner.grow(1.0).encloses(outer) else n

static func _bounds_of(p: PackedVector2Array) -> Rect2:
	if p.is_empty():
		return Rect2()
	var r := Rect2(p[0], Vector2.ZERO)
	for q in p:
		r = r.expand(q)
	return r

static func make_transform(a: Node2D, opts: Dictionary = {}) -> Node2D:
	if not is_instance_valid(a):
		return null
	var parent: Node = a.get_parent()
	if parent == null:
		return null
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, "Fusión 3D")
	g.set_meta("shape_type", "group")
	var p := DEFAULTS.duplicate()
	p["single"] = true
	p["steps"] = 24
	p["offset_x"] = 36.0
	p["offset_y"] = 36.0
	p["use_end_color"] = true
	p["end_color"] = "#1e293b"
	p["front_on_top"] = true
	p.merge(opts, true)
	g.set_meta(META, p)
	var lo: int = a.get_index()
	var do_fn := func() -> void:
		parent.add_child(g)
		parent.move_child(g, lo)
		a.get_parent().remove_child(a)
		g.add_child(a)
		a.set_meta(END_META, 0)
		g.add_to_group(GROUP)
		rebuild(g)
	var undo_fn := func() -> void:
		for c in g.get_children():
			if c.has_meta(STEP_META):
				g.remove_child(c)
				c.queue_free()
		if is_instance_valid(a) and a.get_parent() == g:
			g.remove_child(a)
			parent.add_child(a)
			parent.move_child(a, mini(lo, parent.get_child_count() - 1))
			if a.has_meta(END_META):
				a.remove_meta(END_META)
		if g.get_parent():
			g.get_parent().remove_child(g)
	_commit("Fusión 3D · crear", do_fn, undo_fn)
	return g

## Crea la fusión de `a` y `b` (hermanos) con `opts`; `spine` opcional.
## Devuelve el grupo. El historial lo pone quien llama (API) con `recorder`.
static func make(a: Node2D, b: Node2D, opts: Dictionary = {}, spine: Node2D = null) -> Node2D:
	return make_chain([a, b], opts, spine)

## Fusión de VARIOS objetos (A → B → C …), en el orden de `objs` (la API y el
## menú los pasan de abajo arriba, como Illustrator). Todos hermanos.
static func make_chain(objs: Array, opts: Dictionary = {}, spine: Node2D = null) -> Node2D:
	if objs.size() < 2:
		return null
	var parent: Node = (objs[0] as Node).get_parent()
	for o in objs:
		if not (o is Node2D) or (o as Node).get_parent() != parent:
			return null
	if parent == null:
		return null
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, "Fusión")
	g.set_meta("shape_type", "group")
	var p := DEFAULTS.duplicate()
	p.merge(opts, true)
	g.set_meta(META, p)
	var lo: int = objs.map(func(o) -> int: return (o as Node).get_index()).min()
	var do_fn := func() -> void:
		parent.add_child(g)
		parent.move_child(g, lo)
		var all: Array = objs.duplicate()
		if spine != null:
			all.append(spine)
		for n in all:
			n.get_parent().remove_child(n)
			g.add_child(n)
		for i in objs.size():
			(objs[i] as Node).set_meta(END_META, i)
		if spine:
			spine.set_meta(SPINE_META, true)
			g.move_child(spine, 0)
		g.add_to_group(GROUP)
		rebuild(g)
	var undo_fn := func() -> void:
		for c in g.get_children():
			if c.has_meta(STEP_META):
				g.remove_child(c)
				c.queue_free()
		var all: Array = [spine] + objs
		for n in all:
			if n != null and n.get_parent() == g:
				g.remove_child(n)
				parent.add_child(n)
				parent.move_child(n, mini(lo, parent.get_child_count() - 1))
				for m in [END_META, SPINE_META]:
					if n.has_meta(m):
						n.remove_meta(m)
		if g.get_parent():
			g.get_parent().remove_child(g)
	_commit("Fusión · crear", do_fn, undo_fn)
	return g

## Cambia parámetros (pasos, modo, separación, orientar) con deshacer.
static func set_params(g: Node2D, opts: Dictionary) -> void:
	var before: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var after := before.duplicate()
	after.merge(opts, true)
	_commit("Fusión · ajustes", func() -> void:
		g.set_meta(META, after.duplicate())
		rebuild(g), func() -> void:
		g.set_meta(META, before.duplicate())
		rebuild(g))

## «Expandir»: los intermedios pasan a ser figuras normales; el grupo queda
## como grupo corriente.
static func expand(g: Node2D) -> void:
	loosen(g)
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var marks: Array = []
	for c in g.get_children():
		for m in [STEP_META, END_META, SPINE_META, &"_vectopen_internal"]:
			if c.has_meta(m):
				marks.append([c, m, c.get_meta(m)])
	# volumen del texto en curva: se separa en un trazo por paso, cada uno con
	# sus propias letras
	var own: Array = []
	for c in g.get_children():
		if not c.has_meta(_OB.TINT):
			continue
		var f: Line2D = _OB.vol_face(c)
		if f == null:
			continue
		var tn: Dictionary = c.get_meta(_OB.TINT)
		var made: Array = []
		for st in tn["steps"]:
			var ln := Line2D.new()
			ln.name = "Paso %d" % (made.size() + 1)
			ln.points = f.points
			ln.width = f.width
			ln.default_color = f.default_color
			ln.transform = st[0]
			ln.modulate.a = st[2]
			ln.set_meta("brush_style", "object")
			ln.set_meta("brush_obj", _tint_brush(f.get_meta("brush_obj", {}), tn["base"], tn["end"], st[1]))
			if c.has_meta("effects"):
				ln.set_meta("effects", (c.get_meta("effects") as Array).duplicate(true))
			made.append(ln)
		own.append([c, made])
	_commit("Fusión · expandir", func() -> void:
		for o in own:
			var at: int = o[0].get_index()
			g.remove_child(o[0])
			for i in o[1].size():
				g.add_child(o[1][i])
				g.move_child(o[1][i], at + i)
				_BR.attach(o[1][i])
		for mk in marks:
			if is_instance_valid(mk[0]):
				mk[0].remove_meta(mk[1])
		g.remove_meta(META)
		g.remove_from_group(GROUP)
		layers_changed(), func() -> void:
		for o in own:
			var at: int = o[1][0].get_index()
			for ln in o[1]:
				g.remove_child(ln)
			g.add_child(o[0])
			g.move_child(o[0], at)
		for mk in marks:
			if is_instance_valid(mk[0]):
				mk[0].set_meta(mk[1], mk[2])
		g.set_meta(META, p.duplicate())
		g.add_to_group(GROUP)
		layers_changed())

## Los pasos que van juntos en un objeto pasan a ser una figura cada uno.
static func loosen(g: Node) -> void:
	for v in g.get_children():
		if not v.has_meta(_View.DATA):
			continue
		var at: int = v.get_index()
		var base := int(v.get_meta(STEP_META, 0))
		var internal := v.has_meta(&"_vectopen_internal")
		g.remove_child(v)
		for i in v.step_count():
			var s: Node2D = v.step_node(i)
			if s == null:
				continue
			if internal:
				_mark_step(s, base + i)
			g.add_child(s)
			g.move_child(s, at)
			at += 1
		v.queue_free()

## Los pasos dejan de ser internos (o vuelven a serlo): Capas los relee.
static func layers_changed() -> void:
	var st := Engine.get_main_loop() as SceneTree
	if st:
		st.call_group(&"_vectopen_layers_panel", "structure_changed")

## «Invertir orden»: la cadena va al revés (C → B → A); el apilado de las
## claves se respeta.
static func reverse(g: Node2D) -> void:
	var k := keys(g)
	if k.size() < 2:
		return
	var set_order := func(list: Array) -> void:
		for i in list.size():
			if is_instance_valid(list[i]):
				(list[i] as Node).set_meta(END_META, i)
		rebuild(g)
	var rev := k.duplicate()
	rev.reverse()
	_commit("Fusión · invertir orden", set_order.bind(rev), set_order.bind(k))

## «Soltar fusión»: quita los pasos y deja las claves (y la guía) sueltas
## donde estaba el grupo. Lo contrario de crearla.
static func release(g: Node2D) -> void:
	var parent := g.get_parent()
	if parent == null:
		return
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var k := keys(g)
	var sp := spine_of(g)
	var at := g.get_index()
	var members: Array = load("res://script_gdscript/shapes/object_brush.gd").with_sources(([sp] if sp else []) + k).filter(func(n) -> bool: return n.get_parent() == g)
	# si la fusión se movió, giró o escaló, lo de dentro se queda donde se ve
	# (volvía a su sitio de antes de fusionar, 2026-12-23)
	var xfs: Array = members.map(func(n) -> Transform2D: return n.transform)
	var marks: Array = []
	for n in members:
		for m in [END_META, SPINE_META]:
			if n.has_meta(m):
				marks.append([n, m, n.get_meta(m)])
	var do_fn := func() -> void:
		for c in g.get_children():
			if c.has_meta(STEP_META):
				g.remove_child(c)
				c.queue_free()
		var i := 0
		for n in members:
			if is_instance_valid(n) and n.get_parent() == g:
				g.remove_child(n)
				n.transform = g.transform * n.transform
				parent.add_child(n)
				parent.move_child(n, mini(at + i, parent.get_child_count() - 1))
				i += 1
		for mk in marks:
			if is_instance_valid(mk[0]) and mk[0].has_meta(mk[1]):
				mk[0].remove_meta(mk[1])
		g.remove_from_group(GROUP)
		if g.get_parent():
			g.get_parent().remove_child(g)
	var undo_fn := func() -> void:
		parent.add_child(g)
		parent.move_child(g, mini(at, parent.get_child_count() - 1))
		for i in members.size():
			var n = members[i]
			if is_instance_valid(n) and n.get_parent():
				n.get_parent().remove_child(n)
				n.transform = xfs[i]
				g.add_child(n)
		for mk in marks:
			if is_instance_valid(mk[0]):
				mk[0].set_meta(mk[1], mk[2])
		if sp:
			g.move_child(sp, 0)
		g.set_meta(META, p.duplicate())
		g.add_to_group(GROUP)
		rebuild(g)
	_commit("Fusión · soltar", do_fn, undo_fn)

static func _commit(action: String, do_fn: Callable, undo_fn: Callable) -> void:
	if recorder.is_valid():
		recorder.call(action, do_fn, undo_fn)
		do_fn.call()
		return
	var hm: Node = _tree().root.get_node_or_null("HistoryManager") if _tree() else null
	if hm:
		hm.register_action(action)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()

# ── propiedades del inspector (InspectorCore pone el deshacer) ──────────────
# «blend_step_mode» (pasos fijos / por distancia). Antes se llamaba
# «blend_mode» y tapaba el MODO DE FUSIÓN de la capa (Multiplicar, Pantalla…):
# el desplegable del panel Capas no hacía nada.
const PROPS := ["blend_steps", "blend_step_mode", "blend_spacing", "blend_orient", "blend_rot_scale",
	"blend_ease", "blend_bend", "blend_mid_scale", "blend_color_space",
	"blend_offset_x", "blend_offset_y", "blend_end_scale", "blend_end_rotation",
	"blend_end_opacity", "blend_front_on_top", "blend_use_end_color", "blend_end_color",
	"blend_use_side_color", "blend_side_color",
	"blend_shadow", "blend_shadow_color", "blend_shadow_opacity", "blend_shadow_x", "blend_shadow_y", "blend_shadow_blur"]

static func handles(prop: String) -> bool:
	return PROPS.has(prop)

static func read_prop(n: Node, prop: String) -> Variant:
	if not is_blend(n):
		return null
	var p := params(n)
	match prop:
		"blend_steps": return float(p["steps"])
		"blend_step_mode": return String(p["mode"])
		"blend_spacing": return float(p["spacing"])
		"blend_orient": return bool(p["orient"])
		"blend_rot_scale": return bool(p.get("rot_scale", false))
		"blend_ease": return String(p.get("ease", "linear"))
		"blend_bend": return float(p.get("bend", 0.0))
		"blend_mid_scale": return float(p.get("mid_scale", 100.0))
		"blend_color_space": return String(p.get("color_space", "perceptual"))
		"blend_offset_x": return float(p.get("offset_x", 36.0))
		"blend_offset_y": return float(p.get("offset_y", 36.0))
		"blend_end_scale": return float(p.get("end_scale", 100.0))
		"blend_end_rotation": return float(p.get("end_rotation", 0.0))
		"blend_end_opacity": return float(p.get("end_opacity", 1.0)) * 100.0
		"blend_front_on_top": return bool(p.get("front_on_top", true))
		"blend_use_end_color": return bool(p.get("use_end_color", true))
		"blend_end_color":
			var ec = p.get("end_color", "#1e293b")
			return ec if ec is Color else Color.from_string(String(ec), Color(0.12, 0.16, 0.23, 1.0))
		"blend_use_side_color": return bool(p.get("use_side_color", false))
		"blend_side_color":
			var sdc = p.get("side_color", "#b91c1c")
			return sdc if sdc is Color else Color.from_string(String(sdc), Color(0.73, 0.11, 0.11, 1.0))
		"blend_shadow": return bool(p.get("shadow", false))
		"blend_shadow_color":
			var sc = p.get("shadow_color", "#0f172a")
			return sc if sc is Color else Color.from_string(String(sc), Color(0.06, 0.09, 0.16))
		"blend_shadow_opacity": return float(p.get("shadow_opacity", 0.45)) * 100.0
		"blend_shadow_x": return float(p.get("shadow_x", 18.0))
		"blend_shadow_y": return float(p.get("shadow_y", 24.0))
		"blend_shadow_blur": return float(p.get("shadow_blur", 16.0))
	return null

static func write_prop(n: Node, prop: String, value: Variant) -> void:
	if not is_blend(n):
		return
	var p: Dictionary = (n.get_meta(META) as Dictionary).duplicate()
	match prop:
		"blend_steps": p["steps"] = clampi(int(round(float(value))), 0, 500)
		"blend_step_mode": p["mode"] = "distance" if String(value) == "distance" else "steps"
		"blend_spacing": p["spacing"] = maxf(0.5, float(value))
		"blend_orient": p["orient"] = bool(value)
		"blend_rot_scale": p["rot_scale"] = bool(value)
		"blend_ease": p["ease"] = String(value) if String(value) in EASES else "linear"
		"blend_bend": p["bend"] = clampf(float(value), -150.0, 150.0)
		"blend_mid_scale": p["mid_scale"] = clampf(float(value), 5.0, 500.0)
		"blend_color_space": p["color_space"] = "rgb" if String(value) == "rgb" else "perceptual"
		"blend_offset_x": p["offset_x"] = clampf(float(value), -2000.0, 2000.0)
		"blend_offset_y": p["offset_y"] = clampf(float(value), -2000.0, 2000.0)
		"blend_end_scale": p["end_scale"] = clampf(float(value), 5.0, 500.0)
		"blend_end_rotation": p["end_rotation"] = clampf(float(value), -720.0, 720.0)
		"blend_end_opacity": p["end_opacity"] = clampf(float(value) / 100.0, 0.0, 1.0)
		"blend_front_on_top": p["front_on_top"] = bool(value)
		"blend_use_end_color": p["use_end_color"] = bool(value)
		"blend_end_color": p["end_color"] = (value as Color).to_html(true) if value is Color else String(value)
		"blend_use_side_color": p["use_side_color"] = bool(value)
		"blend_side_color": p["side_color"] = (value as Color).to_html(true) if value is Color else String(value)
		"blend_shadow": p["shadow"] = bool(value)
		"blend_shadow_color": p["shadow_color"] = (value as Color).to_html(false) if value is Color else String(value)
		"blend_shadow_opacity": p["shadow_opacity"] = clampf(float(value) / 100.0, 0.0, 1.0)
		"blend_shadow_x": p["shadow_x"] = clampf(float(value), -2000.0, 2000.0)
		"blend_shadow_y": p["shadow_y"] = clampf(float(value), -2000.0, 2000.0)
		"blend_shadow_blur": p["shadow_blur"] = clampf(float(value), 0.0, 200.0)
	n.set_meta(META, p)
	rebuild(n)

# ── sincronización automática ────────────────────────────────────────────────
## Tras cada paso del historial (HistoryManager): rehacer las fusiones cuyos
## extremos cambiaron. En diferido, una vez por fotograma.
static func on_history_step() -> void:
	if _busy or _tree() == null or _tree().get_nodes_in_group(GROUP).is_empty():
		return
	if not _scheduled:
		_scheduled = true
		(func() -> void:
			_scheduled = false
			_Turnos.run(&"blend", _tree().get_nodes_in_group(GROUP), _sync_one)).call_deferred()

## Al escribir en un texto que es clave de una fusión (la cara del 3D
## falso): rehacerla EN VIVO, agrupando las teclas (espera `delay`). Antes el
## volumen seguía con el texto viejo hasta salir de la edición.
static var _soon_pending := false
static func sync_soon(n: Node, delay := 0.15) -> void:
	if _soon_pending or _tree() == null or blend_of(n) == null:
		return
	_soon_pending = true
	_tree().create_timer(delay).timeout.connect(func() -> void:
		_soon_pending = false
		sync_now())

static func sync_now() -> int:
	if _tree() == null:
		return 0
	var n := 0
	for g in _tree().get_nodes_in_group(GROUP):
		n += int(_sync_one(g))
	return n

const _Turnos = preload("res://script_gdscript/utils/turnos.gd")

## Rehace UNA fusión si cambió lo que la define.
static func _sync_one(g: Node) -> bool:
	if not is_blend(g):
		return false
	var old := int(g.get_meta("_blend_sig", 0))
	var now := signature(g)
	if old == -1:
		g.set_meta("_blend_sig", now)   # recién abierta: ya trae sus pasos
		return false
	if old == now:
		return false
	_busy = true
	rebuild(g)
	_busy = false
	return true

## Al abrir un documento: los grupos con meta "blend" vuelven al grupo de
## sincronización (los intermedios ya vienen guardados).
static func adopt(g: Node) -> void:
	if is_blend(g):
		g.add_to_group(GROUP)
		g.set_meta("_blend_sig", -1)
		for c in g.get_children():
			if c.has_meta(STEP_META):
				c.set_meta(&"_vectopen_internal", true)
		# Los pasos son internos y el guardado los omite (no llenan Capas):
		# al reabrir hay que rehacerlos. Antes la fusión volvía SIN pasos
		# (9 figuras → 3) y «Expandir» no daba nada.
		(func() -> void:
			if not is_instance_valid(g) or not g.is_inside_tree():
				return
			# la 2.ª fusión recibía un nombre interno («_Node2D_…») y al reabrir
			# Capas la escondía: también en documentos ya guardados
			if String(g.name).begins_with("_") or String(g.name).begins_with("@"):
				g.name = NameUtils.unique_child_name(g.get_parent(), "Fusión 3D" if bool(params(g).get("single", false)) else "Fusión")
			for c in g.get_children():
				if c.has_meta(STEP_META) and not c.has_meta(&"_blend_shadow"):
					return
			rebuild(g)).call_deferred()
