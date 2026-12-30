# =============================================================================
# RUTA: res://script_gdscript/shapes/repeat.gd
# REPETIR (0.3.3): un objeto vivo que reparte copias de lo que lleva dentro.
#   · cuadrícula (con filas desplazadas y volteos), radial (con anillos),
#     espejo (1 a 12 ejes), a lo largo de un trazado (con copia en las
#     esquinas) y disperso (disco de Poisson: sin solaparse, con semilla).
# NO destructivo: un grupo (meta "repeat") con los ORIGINALES, la guía si la
# hay y las COPIAS, que son internas (no salen en Capas ni se guardan: se
# rehacen al abrir). Cambiar un parámetro solo RECOLOCA las copias; se vuelven
# a crear únicamente si cambia el aspecto del original. «Expandir» las deja
# como objetos normales; «Soltar» devuelve los originales sueltos.
# Las copias llevan la marca de los pasos de una Fusión (_blend_step) porque
# es la que ya entienden la exportación y las capturas: interno, pero se ve.
# =============================================================================
extends RefCounted

const META := "repeat"
const GROUP := "_vectopen_repeat"
const COPY_META := &"_repeat_copy"       # número de copia (1, 2, 3…)
const GUIDE_META := "_repeat_guide"
const STEP_META := &"_blend_step"
const INTERNAL := &"_vectopen_internal"
const MAX_COPIES := 2000
const MODES := ["grid", "radial", "mirror", "path", "scatter"]
const MODE_LABELS := {"grid": "Cuadrícula", "radial": "Radial", "mirror": "Espejo",
	"path": "En un trazado", "scatter": "Disperso"}

const DEFAULTS := {
	"mode": "grid",
	# cuadrícula
	"cols": 3, "rows": 3, "gap_x": 20.0, "gap_y": 20.0, "shift": 0.0, "flip_cols": false, "flip_rows": false,
	# radial
	"count": 8, "radius": 120.0, "sweep": 360.0, "rings": 1, "ring_gap": 20.0, "orient": true,
	# espejo
	"axes": 1, "axis_angle": 0.0, "axis_gap": 20.0,
	# a lo largo de un trazado
	"path_mode": "count", "spacing": 40.0, "offset": 0.0, "corners": false,
	# disperso
	"area_w": 400.0, "area_h": 300.0, "min_gap": 10.0, "seed": 1,
	# para todos: del original a la última copia
	"end_scale": 100.0, "end_rotation": 0.0, "end_opacity": 100.0,
	# variación al azar (misma semilla = mismo resultado)
	"jitter_pos": 0.0, "jitter_rot": 0.0, "jitter_scale": 0.0,
}
## Campos: [etiqueta, mínimo, máximo, paso, sufijo, modos en que se usa].
const FIELDS := {
	"cols": ["Columnas", 1, 200, 1, "", ["grid"]], "rows": ["Filas", 1, 200, 1, "", ["grid"]],
	"gap_x": ["Separación X", -2000, 5000, 1, " px", ["grid"]], "gap_y": ["Separación Y", -2000, 5000, 1, " px", ["grid"]],
	"shift": ["Desplazar filas", -100, 100, 1, " %", ["grid"]],
	"count": ["Copias", 1, 1000, 1, "", ["radial", "path", "scatter"]],
	"radius": ["Radio", 0, 10000, 1, " px", ["radial"]], "sweep": ["Arco", -360, 360, 1, "°", ["radial"]],
	"rings": ["Anillos", 1, 40, 1, "", ["radial"]], "ring_gap": ["Entre anillos", -2000, 5000, 1, " px", ["radial"]],
	"axes": ["Ejes", 1, 12, 1, "", ["mirror"]], "axis_angle": ["Ángulo", -360, 360, 1, "°", ["mirror"]],
	"axis_gap": ["Separación", -5000, 5000, 1, " px", ["mirror"]],
	"spacing": ["Distancia", 1, 5000, 1, " px", ["path"]], "offset": ["Desfase", -5000, 5000, 1, " px", ["path"]],
	"area_w": ["Ancho", 1, 20000, 1, " px", ["scatter"]], "area_h": ["Alto", 1, 20000, 1, " px", ["scatter"]],
	"min_gap": ["Separación", -2000, 5000, 1, " px", ["scatter"]],
	"end_scale": ["Escala final", 1, 1000, 1, " %", MODES], "end_rotation": ["Giro final", -3600, 3600, 1, "°", MODES],
	"end_opacity": ["Opacidad final", 0, 100, 1, " %", MODES],
	"jitter_pos": ["Mover", 0, 1000, 1, " px", MODES], "jitter_rot": ["Girar", 0, 180, 1, "°", MODES],
	"jitter_scale": ["Escalar", 0, 100, 1, " %", MODES], "seed": ["Semilla", 0, 99999, 1, "", MODES],
}

static var recorder: Callable = Callable()
static var _scheduled := false
static var _busy := false

const _Blend = preload("res://script_gdscript/shapes/blend.gd")
const _SG = preload("res://script_gdscript/shapes/stroke_geom.gd")
const _Turnos = preload("res://script_gdscript/utils/turnos.gd")

# ── consulta ────────────────────────────────────────────────────────────────
static func is_repeat(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

## La repetición que contiene a `n` (o `n` mismo); null si no hay.
static func repeat_of(n: Node) -> Node2D:
	var p := n
	while is_instance_valid(p) and not ("artboard_size" in p):
		if is_repeat(p):
			return p as Node2D
		p = p.get_parent()
	return null

static func params(g: Node) -> Dictionary:
	var p := DEFAULTS.duplicate()
	p.merge(g.get_meta(META, {}) as Dictionary, true)
	return p

static func guide_of(g: Node) -> Node2D:
	for c in g.get_children():
		if c is Node2D and c.has_meta(GUIDE_META):
			return c
	return null

## Los objetos que se repiten (sin copias, guía ni capas internas).
static func sources(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool:
		return c is Node2D and not c.has_meta(COPY_META) and not c.has_meta(GUIDE_META) and not c.has_meta(INTERNAL))

static func copies(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool: return c.has_meta(COPY_META))

## ¿Se puede repetir? (páginas, luces y modelos 3D no: cada copia sería otra
## luz o otra escena 3D entera).
static func can_repeat(n: Node) -> bool:
	return is_instance_valid(n) and n is Node2D and n.get_parent() != null and not ("artboard_size" in n) \
		and String(n.get_meta("shape_type", "")) != "light" and not (n is VectorModel3D) \
		and n.find_children("*", "VectorModel3D", true, false).is_empty() and repeat_of(n.get_parent()) == null

# ── geometría ───────────────────────────────────────────────────────────────
## Caja de `n` en el espacio de su padre.
static func bounds(n: Node2D) -> Rect2:
	if n is Sprite2D:
		return n.transform * (n as Sprite2D).get_rect()
	if String(n.get_meta("shape_type", "")) == "group":
		var out := Rect2()
		var has := false
		for c in n.get_children():
			if c is Node2D and (c as Node2D).visible and (not c.has_meta(INTERNAL) or c.has_meta(STEP_META)):
				var r := bounds(c)
				out = r if not has else out.merge(r)
				has = true
		if has:
			return n.transform * out
	var pts := _Blend.outline(n)
	if pts.is_empty():
		return Rect2(n.position - Vector2(20, 20), Vector2(40, 40))
	var b := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		b = b.expand(q)
	return b

static func unit_box(g: Node) -> Rect2:
	var out := Rect2()
	var has := false
	for s in sources(g):
		if not (s as Node2D).visible:
			continue
		var r := bounds(s)
		out = r if not has else out.merge(r)
		has = true
	return out

static func _about(c: Vector2, m: Transform2D) -> Transform2D:
	return Transform2D(0.0, c) * m * Transform2D(0.0, -c)

static func _reflect(angle: float) -> Transform2D:
	var x := Vector2(cos(2.0 * angle), sin(2.0 * angle))
	return Transform2D(x, Vector2(x.y, -x.x), Vector2.ZERO)

## Dónde va cada copia: transformaciones que se aplican al original (la
## primera es siempre la identidad: el original). `box`: caja del original.
static func placements(p: Dictionary, box: Rect2, guide := PackedVector2Array(), closed := false) -> Array:
	var c := box.get_center()
	var out: Array = []
	match String(p["mode"]):
		"radial": out = _radial(p, box, c)
		"mirror": out = _mirror(p, box, c)
		"path": out = _along(p, c, guide, closed)
		"scatter": out = _scatter(p, box, c, guide)
		_: out = _grid(p, box, c)
	if out.size() > MAX_COPIES:
		out.resize(MAX_COPIES)
	return _vary(p, out, c)

static func _grid(p: Dictionary, box: Rect2, c: Vector2) -> Array:
	var out: Array = []
	var step := Vector2(box.size.x + float(p["gap_x"]), box.size.y + float(p["gap_y"]))
	for r in maxi(1, int(p["rows"])):
		for k in maxi(1, int(p["cols"])):
			var at := Vector2(k * step.x + (step.x * float(p["shift"]) / 100.0 if r % 2 == 1 else 0.0), r * step.y)
			var m := Transform2D.IDENTITY
			if bool(p["flip_cols"]) and k % 2 == 1:
				m = Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2.ZERO)
			if bool(p["flip_rows"]) and r % 2 == 1:
				m = m * Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2.ZERO)
			out.append(Transform2D(0.0, at) * _about(c, m))
			if out.size() >= MAX_COPIES:
				return out
	return out

## El original arriba del círculo; los demás anillos, hacia fuera.
static func _radial(p: Dictionary, box: Rect2, c: Vector2) -> Array:
	var out: Array = []
	var radius := float(p["radius"])
	var o := c + Vector2(0, radius)
	var sweep := deg_to_rad(float(p["sweep"]))
	var full := absf(absf(sweep) - TAU) < 0.001
	for ring in maxi(1, int(p["rings"])):
		var rr := radius + ring * (box.size.y + float(p["ring_gap"]))
		var n := maxi(1, int(p["count"]))
		if ring > 0 and radius > 1.0:
			n = maxi(1, roundi(n * maxf(rr, 1.0) / radius))   # misma densidad
		for i in n:
			var a := sweep * (float(i) / n if full else (float(i) / (n - 1) if n > 1 else 0.0))
			var pos := o + Vector2(0, -rr).rotated(a)
			out.append(Transform2D(0.0, pos) * Transform2D(a if bool(p["orient"]) else 0.0, Vector2.ZERO) * Transform2D(0.0, -c))
			if out.size() >= MAX_COPIES:
				return out
	return out

## Centro de los ejes del espejo.
static func mirror_center(p: Dictionary, box: Rect2) -> Vector2:
	var d := Vector2.RIGHT.rotated(deg_to_rad(float(p["axis_angle"])))
	var half := absf(d.x) * box.size.x * 0.5 + absf(d.y) * box.size.y * 0.5
	return box.get_center() + d * (half + float(p["axis_gap"]) * 0.5)

static func _mirror(p: Dictionary, box: Rect2, _c: Vector2) -> Array:
	var out: Array = [Transform2D.IDENTITY]
	var n := clampi(int(p["axes"]), 1, 12)
	var o := mirror_center(p, box)
	var base := deg_to_rad(float(p["axis_angle"])) + PI * 0.5   # el eje, perpendicular a la dirección
	for k in n:
		out.append(_about(o, _reflect(base + PI * k / n)))
		if k > 0:
			out.append(_about(o, Transform2D(TAU * k / n, Vector2.ZERO)))
	return out

## [punto, ángulo] a la distancia `d` del trazado.
static func _at(pts: PackedVector2Array, cum: PackedFloat32Array, d: float) -> Array:
	var i := clampi(cum.bsearch(d) - 1, 0, pts.size() - 2)
	var seg := cum[i + 1] - cum[i]
	return [pts[i].lerp(pts[i + 1], clampf((d - cum[i]) / seg, 0.0, 1.0) if seg > 0.0001 else 0.0), (pts[i + 1] - pts[i]).angle()]

static func _along(p: Dictionary, c: Vector2, guide: PackedVector2Array, closed: bool) -> Array:
	var pts := PackedVector2Array()
	for q in guide:
		if pts.is_empty() or pts[-1].distance_to(q) > 0.001:
			pts.append(q)
	if pts.size() < 2:
		return [Transform2D.IDENTITY]
	if closed and pts[0].distance_to(pts[-1]) > 0.01:
		pts.append(pts[0])
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[-1] + pts[i].distance_to(pts[i - 1]))
	var total := cum[-1]
	var n := maxi(1, int(p["count"]))
	var step := maxf(1.0, float(p["spacing"]))
	var by_step := String(p["path_mode"]) == "distance"
	# línea abierta: el desfase recorta el principio (positivo) o el final
	# (negativo); antes las copias que se salían se amontonaban en la punta
	var from := 0.0 if closed else clampf(float(p["offset"]), 0.0, total)
	var to := total if closed else clampf(total + minf(float(p["offset"]), 0.0), from, total)
	var at := PackedFloat32Array()
	var bend := {}   # distancia → ángulo medio en la esquina
	if bool(p["corners"]):
		var stops := PackedFloat32Array([0.0])
		for i in range(1, pts.size() - 1):
			var a0 := (pts[i] - pts[i - 1]).angle()
			var turn := angle_difference(a0, (pts[i + 1] - pts[i]).angle())
			if absf(turn) > deg_to_rad(25.0):
				stops.append(cum[i])
				bend[stops.size() - 1] = a0 + turn * 0.5
		stops.append(total)
		if not by_step:
			step = total / maxf(1.0, n if closed else n - 1)
		var angles := {}
		for s in stops.size() - 1:
			var length := stops[s + 1] - stops[s]
			var k := maxi(1, roundi(length / step))   # se ajusta para caer en la esquina
			if bend.has(s):
				angles[at.size()] = bend[s]
			for i in k:
				at.append(stops[s] + length * i / k)
		if not closed:
			at.append(total)
			var kept := PackedFloat32Array()
			var kept_angles := {}
			for i in at.size():
				if at[i] >= from - 0.01 and at[i] <= to + 0.01:
					if angles.has(i):
						kept_angles[kept.size()] = angles[i]
					kept.append(at[i])
			at = kept if not kept.is_empty() else PackedFloat32Array([from])
			angles = kept_angles
		bend = angles
	else:
		if by_step:
			n = int((to - from) / step + 0.0001) + (0 if closed else 1)
			n = maxi(1, n)
		for i in mini(n, MAX_COPIES):
			at.append(from + (step * i if by_step else (total * i / n if closed else (to - from) * i / maxf(1.0, n - 1))))
	var out: Array = []
	var a_first := 0.0
	for i in mini(at.size(), MAX_COPIES):
		var d := fposmod(at[i] + float(p["offset"]), total) if closed else at[i]
		var q := _at(pts, cum, d)
		var a: float = bend[i] if bend.has(i) and (not closed or is_zero_approx(float(p["offset"]))) else q[1]
		if i == 0:
			a_first = a
		# el original va al principio del trazado con SU giro; las demás giran
		# lo que gire el trazado desde ahí
		out.append(Transform2D(0.0, q[0]) * Transform2D(a - a_first if bool(p["orient"]) else 0.0, Vector2.ZERO) * Transform2D(0.0, -c))
	return out

## Disco de Poisson (Bridson): puntos al azar que nunca se acercan más de la
## medida del objeto + la separación. Un círculo se mide por su radio; lo demás
## por su caja (dos cajas se separan a lo ancho O a lo alto), y si las copias
## giran al azar, por el círculo que la encierra.
static func _scatter(p: Dictionary, box: Rect2, c: Vector2, guide: PackedVector2Array) -> Array:
	var poly := guide
	var area := Rect2(c - Vector2(float(p["area_w"]), float(p["area_h"])) * 0.5, Vector2(float(p["area_w"]), float(p["area_h"])))
	var first := c
	if poly.size() >= 3:
		area = Rect2(poly[0], Vector2.ZERO)
		for q in poly:
			area = area.expand(q)
		first = area.get_center()
		if not Geometry2D.is_point_in_polygon(first, poly):
			var tri := Geometry2D.triangulate_polygon(poly)
			if tri.size() >= 3:
				first = (poly[tri[0]] + poly[tri[1]] + poly[tri[2]]) / 3.0
	else:
		poly = PackedVector2Array()
	var gap := float(p["min_gap"])
	var need := Vector2(maxf(box.size.x + gap, 1.0), maxf(box.size.y + gap, 1.0))
	var turned := float(p["jitter_rot"]) > 0.0 or not is_zero_approx(float(p["end_rotation"]))
	var by_circle: bool = turned or bool(p.get("_round", false))
	if by_circle:
		var d := maxf(gap + (box.size.length() if turned and not bool(p.get("_round", false)) else maxf(box.size.x, box.size.y)), 1.0)
		need = Vector2(d, d)
	var r := maxf(need.x, need.y)
	var want := mini(maxi(1, int(p["count"])), MAX_COPIES)
	var cell := minf(need.x, need.y) / sqrt(2.0)   # como mucho un punto por casilla
	var near := Vector2i((need / cell).ceil())
	var grid := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), "poisson"])
	var pts: Array = [first]
	var active: Array = [0]
	grid[Vector2i(((first - area.position) / cell).floor())] = first
	while not active.is_empty() and pts.size() < want:
		var ai := rng.randi_range(0, active.size() - 1)
		var from: Vector2 = pts[active[ai]]
		var found := false
		for _k in 24:
			var q := from + Vector2.from_angle(rng.randf() * TAU) * r * (1.0 + rng.randf())
			if not area.has_point(q) or (not poly.is_empty() and not Geometry2D.is_point_in_polygon(q, poly)):
				continue
			var gq := Vector2i(((q - area.position) / cell).floor())
			var free := true
			for gx in range(-near.x, near.x + 1):
				for gy in range(-near.y, near.y + 1):
					var o = grid.get(gq + Vector2i(gx, gy))
					if o == null:
						continue
					var dv: Vector2 = ((o as Vector2) - q).abs()
					if (dv.length() < r) if by_circle else (dv.x < need.x and dv.y < need.y):
						free = false
						break
				if not free:
					break
			if free:
				grid[gq] = q
				active.append(pts.size())
				pts.append(q)
				found = true
				break
		if not found:
			active[ai] = active[-1]
			active.pop_back()
	return pts.map(func(q: Vector2) -> Transform2D: return Transform2D(0.0, q - c))

## Progresión (escala, giro) y variación al azar. La copia 0 no se toca.
static func _vary(p: Dictionary, list: Array, c: Vector2) -> Array:
	var es := float(p["end_scale"]) / 100.0
	var er := deg_to_rad(float(p["end_rotation"]))
	var jp := float(p["jitter_pos"])
	var jr := deg_to_rad(float(p["jitter_rot"]))
	var js := float(p["jitter_scale"]) / 100.0
	if is_equal_approx(es, 1.0) and is_zero_approx(er) and is_zero_approx(jp) and is_zero_approx(jr) and is_zero_approx(js):
		return list
	var rng := RandomNumberGenerator.new()
	var last := maxf(1.0, list.size() - 1)
	for i in range(1, list.size()):
		# la semilla es de CADA copia: añadir copias no cambia las anteriores
		rng.seed = hash([int(p["seed"]), i])
		var move := Vector2.from_angle(rng.randf() * TAU) * jp * sqrt(rng.randf())
		var turn := er * i / last + jr * rng.randf_range(-1.0, 1.0)
		var sc := maxf(0.01, lerpf(1.0, es, i / last) * (1.0 + js * rng.randf_range(-1.0, 1.0)))
		var m := Transform2D(turn, Vector2.ZERO).scaled_local(Vector2(sc, sc))
		list[i] = Transform2D(0.0, move) * (list[i] as Transform2D) * _about(c, m)
	return list

static func opacity_at(p: Dictionary, i: int, n: int) -> float:
	return lerpf(1.0, clampf(float(p["end_opacity"]) / 100.0, 0.0, 1.0), float(i) / maxf(1.0, n - 1))

# ── copias ──────────────────────────────────────────────────────────────────
static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

## Firma del ASPECTO de un objeto (sin su sitio).
static func _look(n: Node2D) -> Variant:
	if n is Sprite2D or (String(n.get_meta("shape_type", "")) == "group" and not n.find_children("*", "Sprite2D", true, false).is_empty()):
		# con imágenes: su textura por identidad (guardarla en PNG para firmarla
		# costaba cientos de milisegundos en cada paso)
		var metas := {}
		for k in n.get_meta_list():
			if not String(k).begins_with("_"):
				metas[k] = n.get_meta(k)
		var kids: Array = n.get_children().filter(func(c) -> bool: return c is Node2D and not c.has_meta(INTERNAL))
		return hash([var_to_str(metas), n.modulate, n.self_modulate, n.clip_children, n.scale, n.rotation, n.visible, n.material.get_instance_id() if n.material else 0,
			(n as Sprite2D).texture.get_instance_id() if n is Sprite2D and (n as Sprite2D).texture else 0,
			kids.map(func(c) -> Variant: return [_look(c), (c as Node2D).transform])])
	return hash([load("res://script_gdscript/canvas/object_snapshots.gd").signature(n), n.visible])

static func _clone(s: Node2D) -> Node2D:
	var c: Node2D = s.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
	load("res://script_gdscript/text/text_core.gd").resync_texts(c)
	load("res://script_gdscript/shapes/object_brush.gd").own_copies(s, c)
	# lo VIVO de dentro (componentes, fusiones, repeticiones) queda fijo en la
	# copia: quien manda es el original
	for n in [c] + c.find_children("*", "", true, false):
		if n.has_meta(META) or n.has_meta("blend") or n.has_meta("symbol_id"):
			for k in [META, "blend", "symbol_id", "symbol_sig", "symbol_overrides"]:
				if n.has_meta(k):
					n.remove_meta(k)
			for gr in [GROUP, _Blend.GROUP, "vectopen_symbol"]:
				if n.is_in_group(gr):
					n.remove_from_group(gr)
		if n != c and (n.has_meta(COPY_META) or n.has_meta(STEP_META)):
			for k in [COPY_META, STEP_META, INTERNAL]:
				if n.has_meta(k):
					n.remove_meta(k)
	return c

static func _place(n: Node2D, xf: Transform2D) -> void:
	n.transform = xf
	if n is VectorShape and (n as VectorShape)._doc_position_set:
		(n as VectorShape).set_doc_position(DVec2.from_v2(xf.origin))

static func _drop(g: Node, list: Array) -> void:
	for c in list:
		g.remove_child(c)
		c.queue_free()

## Contorno de la guía en el espacio del grupo, y si es cerrada.
static func guide_points(g: Node) -> Array:
	var gd := guide_of(g)
	if gd == null:
		return [PackedVector2Array(), false]
	return [_Blend.outline(gd), _Blend._closed(gd)]

## Con guía el original va a su sitio en ella; al quitarla vuelve al de antes
## (guardado en "_home": diferencia entre los dos).
static func _anchor(g: Node2D, p: Dictionary, gp: Array) -> void:
	var by_guide: bool = String(p["mode"]) in ["path", "scatter"] and (gp[0] as PackedVector2Array).size() >= 2
	var home: Array = p.get("_home", [])
	if not by_guide and home.is_empty():
		return
	var c := unit_box(g).get_center()
	var to := c
	if by_guide:
		var q := p.duplicate()
		for k in ["jitter_pos", "jitter_rot", "jitter_scale"]:
			q[k] = 0.0
		q["count"] = 1
		var first: Array = placements(q, unit_box(g), gp[0], gp[1])
		to = (first[0] as Transform2D) * c
		if home.is_empty():
			p["_home"] = [c.x, c.y]
	else:
		to = Vector2(float(home[0]), float(home[1]))
		p.erase("_home")
	var raw: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	raw.erase("_home")
	if p.has("_home"):
		raw["_home"] = p["_home"]
	g.set_meta(META, raw)
	if to.distance_to(c) > 0.0005:
		for s in sources(g):
			_place(s, Transform2D(0.0, to - c) * (s as Node2D).transform)

## Recoloca las copias (y las crea o quita si hace falta). Sin historial.
static func rebuild(g: Node2D) -> void:
	if not is_repeat(g):
		return
	var was := _busy
	_busy = true
	var p := params(g)
	var gp := guide_points(g)
	_anchor(g, p, gp)
	var src := sources(g)
	p["_round"] = src.size() == 1 and src[0] is VectorCircle and is_equal_approx(src[0].size.x, src[0].size.y)
	var list: Array = placements(p, unit_box(g), gp[0], gp[1]) if not src.is_empty() else [Transform2D.IDENTITY]
	if not src.is_empty() and list.size() * src.size() > MAX_COPIES:
		list.resize(maxi(1, int(float(MAX_COPIES) / src.size())))
	var look := hash(src.map(_look))
	var have := copies(g)
	if int(g.get_meta("_repeat_look", 0)) != look or have.size() % maxi(1, src.size()) != 0:
		_drop(g, have)
		have = []
		g.set_meta("_repeat_look", look)
	var need := (list.size() - 1) * src.size()
	if have.size() > need:
		_drop(g, have.slice(need))
		have = have.slice(0, need)
	for i in range(have.size(), need):
		var c := _clone(src[i % src.size()])
		c.set_meta(COPY_META, 1 + int(float(i) / src.size()))
		c.set_meta(STEP_META, i)
		c.set_meta(INTERNAL, true)
		# sin «_» delante: con él, un clic en la copia no cogía el grupo
		c.name = "Copia %d" % (i + 1)
		_place(c, (list[1 + int(float(i) / src.size())] as Transform2D) * (src[i % src.size()] as Node2D).transform)
		g.add_child(c)
		have.append(c)
	for i in need:
		var k := 1 + int(float(i) / src.size())
		var s: Node2D = src[i % src.size()]
		var xf: Transform2D = (list[k] as Transform2D) * s.transform
		if have[i].transform != xf:
			_place(have[i], xf)
		have[i].modulate.a = s.modulate.a * opacity_at(p, k, list.size())
	g.set_meta("_repeat_sig", signature(g))
	_busy = was

## Firma de todo lo que define la repetición.
static func signature(g: Node2D) -> int:
	var parts: Array = [var_to_str(params(g))]
	for s in sources(g):
		parts.append([_look(s), (s as Node2D).transform, s.modulate.a])
	var gp := guide_points(g)
	parts.append(gp[0])
	return hash(parts)

# ── operaciones (con deshacer) ──────────────────────────────────────────────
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

## Repite `objs` (hermanos). `guide`: trazado para «En un trazado» o figura
## cerrada que limita «Disperso».
static func make(objs: Array, opts: Dictionary = {}, guide: Node2D = null) -> Node2D:
	if objs.is_empty() or objs.any(func(o) -> bool: return not can_repeat(o)):
		return null
	var parent: Node = (objs[0] as Node).get_parent()
	if objs.any(func(o) -> bool: return (o as Node).get_parent() != parent) or (guide != null and guide.get_parent() != parent):
		return null
	var list := objs.duplicate()
	list.sort_custom(func(a, b) -> bool: return a.get_index() < b.get_index())
	list = load("res://script_gdscript/shapes/object_brush.gd").with_sources(list).filter(func(n) -> bool: return n.get_parent() == parent)
	var g := Node2D.new()
	g.name = NameUtils.unique_child_name(parent, "Repetición")
	g.set_meta("shape_type", "group")
	var p := opts.duplicate()
	if not p.has("mode"):
		p["mode"] = "path" if guide != null else "grid"
	g.set_meta(META, p)
	var all := ([guide] if guide != null else []) + list
	var at: Dictionary = {}
	for n in all:
		at[n] = [n.get_index(), n.transform]
	var order := all.duplicate()
	order.sort_custom(func(a, b) -> bool: return at[a][0] < at[b][0])
	var lo: int = at[order[0]][0]
	var do_fn := func() -> void:
		for n in all:
			parent.remove_child(n)
			g.add_child(n)
		if guide != null:
			guide.set_meta(GUIDE_META, true)
		g.set_meta(META, p.duplicate())
		parent.add_child(g)
		parent.move_child(g, mini(lo, parent.get_child_count() - 1))
		g.owner = parent if "artboard_size" in parent else parent.owner
		g.add_to_group(GROUP)
		rebuild(g)
	var undo_fn := func() -> void:
		_drop(g, copies(g))
		parent.remove_child(g)
		for n in order:
			g.remove_child(n)
			parent.add_child(n)
			parent.move_child(n, mini(at[n][0], parent.get_child_count() - 1))
			_place(n, at[n][1])
		if guide != null:
			guide.remove_meta(GUIDE_META)
	_commit("Repetir · crear", do_fn, undo_fn)
	return g

static func set_params(g: Node2D, opts: Dictionary, action := "Repetir · ajustes") -> void:
	var before: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var after := before.duplicate()
	after.merge(opts, true)
	_commit(action, _apply_params.bind(g, after), _apply_params.bind(g, before))

static func _apply_params(g: Node2D, p: Dictionary) -> void:
	if not is_instance_valid(g):
		return
	# el sitio de antes de la guía es del momento, no del parámetro
	var q := p.duplicate()
	var now: Dictionary = g.get_meta(META, {})
	q.erase("_home")
	if now.has("_home"):
		q["_home"] = now["_home"]
	g.set_meta(META, q)
	rebuild(g)

## Las copias pasan a ser objetos normales; el grupo, un grupo corriente.
static func expand(g: Node2D) -> void:
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var list := copies(g)
	for c in list:   # fusiones con muchos pasos: una figura por paso
		for n in [c] + c.find_children("*", "Node2D", true, false):
			if n.has_method("step_node") and n.get_parent():
				_Blend.loosen(n.get_parent())
	var gd := guide_of(g)
	var names: Array = []
	var used := {}
	for c in g.get_children():
		used[String(c.name)] = true
	var src := sources(g)
	for i in list.size():
		var base := String((src[i % src.size()] as Node).name)
		var k := 2
		while used.has("%s %d" % [base, k]):
			k += 1
		used["%s %d" % [base, k]] = true
		names.append(["%s %d" % [base, k], String(list[i].name), int(list[i].get_meta(COPY_META)), int(list[i].get_meta(STEP_META))])
	_commit("Repetir · expandir", func() -> void:
		for i in list.size():
			for m in [COPY_META, STEP_META, INTERNAL]:
				list[i].remove_meta(m)
			list[i].name = names[i][0]
			list[i].owner = g.owner
		if gd:
			gd.remove_meta(GUIDE_META)
		g.remove_meta(META)
		g.remove_from_group(GROUP)
		_Blend.layers_changed(), func() -> void:
		for i in list.size():
			list[i].name = names[i][1]
			list[i].set_meta(COPY_META, names[i][2])
			list[i].set_meta(STEP_META, names[i][3])
			list[i].set_meta(INTERNAL, true)
		if gd:
			gd.set_meta(GUIDE_META, true)
		g.set_meta(META, p.duplicate())
		g.add_to_group(GROUP)
		_Blend.layers_changed())

## Quita las copias y deja los originales (y la guía) sueltos donde se ven.
static func release(g: Node2D) -> Array:
	var parent := g.get_parent()
	if parent == null:
		return []
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate()
	var gd := guide_of(g)
	var members: Array = g.get_children().filter(func(c) -> bool: return not c.has_meta(COPY_META))
	var xfs: Array = members.map(func(n) -> Transform2D: return n.transform)
	var at := g.get_index()
	_commit("Repetir · soltar", func() -> void:
		_drop(g, copies(g))
		parent.remove_child(g)
		for i in members.size():
			g.remove_child(members[i])
			parent.add_child(members[i])
			parent.move_child(members[i], mini(at + i, parent.get_child_count() - 1))
			_place(members[i], g.transform * xfs[i])
			members[i].owner = g.owner
		if gd:
			gd.remove_meta(GUIDE_META)
		g.remove_from_group(GROUP), func() -> void:
		for i in members.size():
			parent.remove_child(members[i])
			g.add_child(members[i])
			_place(members[i], xfs[i])
		if gd:
			gd.set_meta(GUIDE_META, true)
		g.set_meta(META, p.duplicate())
		parent.add_child(g)
		parent.move_child(g, mini(at, parent.get_child_count() - 1))
		g.add_to_group(GROUP)
		rebuild(g))
	return members.filter(func(n) -> bool: return (n as CanvasItem).visible)

# ── propiedades («repeat_cols», «repeat_mode»…: InspectorCore pone el deshacer)
static func handles(prop: String) -> bool:
	return prop.begins_with("repeat_") and DEFAULTS.has(prop.trim_prefix("repeat_"))

static func read_prop(n: Node, prop: String) -> Variant:
	if not is_repeat(n) or not handles(prop):
		return null
	var k := prop.trim_prefix("repeat_")
	var v = params(n)[k]
	return float(v) if FIELDS.has(k) else v

## Valor válido para el parámetro `k`.
static func clean(k: String, v: Variant) -> Variant:
	if FIELDS.has(k):
		var f: Array = FIELDS[k]
		var x := clampf(float(v), float(f[1]), float(f[2]))
		if DEFAULTS[k] is int:
			return roundi(x)
		return x
	if DEFAULTS.get(k) is bool:
		return bool(v)
	if k == "mode":
		return String(v) if String(v) in MODES else "grid"
	if k == "path_mode":
		return "distance" if String(v) == "distance" else "count"
	return v

static func write_prop(n: Node, prop: String, value: Variant) -> void:
	if not is_repeat(n) or not handles(prop):
		return
	var k := prop.trim_prefix("repeat_")
	var p: Dictionary = (n.get_meta(META) as Dictionary).duplicate()
	p[k] = clean(k, value)
	n.set_meta(META, p)
	rebuild(n)

# ── cambiar el tamaño con los tiradores: las medidas, en proporción ──────────
static func scaled_params(p: Dictionary, s: Vector2) -> Dictionary:
	var q := p.duplicate()
	var all := params_of(p)
	var u := sqrt(maxf(s.x * s.y, 0.0))
	for k in ["gap_x", "area_w"]:
		q[k] = float(all[k]) * s.x
	for k in ["gap_y", "area_h", "ring_gap"]:
		q[k] = float(all[k]) * s.y
	for k in ["radius", "axis_gap", "spacing", "offset", "min_gap", "jitter_pos"]:
		q[k] = float(all[k]) * u
	return q

static func params_of(p: Dictionary) -> Dictionary:
	var out := DEFAULTS.duplicate()
	out.merge(p, true)
	return out

# ── sincronización automática ───────────────────────────────────────────────
static func on_history_step() -> void:
	if _busy or _tree() == null or _tree().get_nodes_in_group(GROUP).is_empty():
		return
	if not _scheduled:
		_scheduled = true
		(func() -> void:
			_scheduled = false
			_Turnos.run(&"repeat", _tree().get_nodes_in_group(GROUP), sync_one)).call_deferred()

static func sync_one(g: Node) -> bool:
	if not is_repeat(g) or _busy or int(g.get_meta("_repeat_sig", 0)) == signature(g as Node2D):
		return false
	rebuild(g as Node2D)
	return true

static func sync_now() -> int:
	var n := 0
	if _tree():
		for g in _tree().get_nodes_in_group(GROUP):
			n += int(sync_one(g))
	return n

## Al abrir un documento: las copias no se guardan, se rehacen aquí.
static func adopt(g: Node) -> void:
	if not is_repeat(g):
		return
	g.add_to_group(GROUP)
	(func() -> void:
		if not is_instance_valid(g):
			return
		if not g.is_inside_tree():
			g.tree_entered.connect(func() -> void: adopt(g), CONNECT_ONE_SHOT)
			return
		if String(g.name).begins_with("_") or String(g.name).begins_with("@"):
			g.name = NameUtils.unique_child_name(g.get_parent(), "Repetición")
		if copies(g).is_empty():
			rebuild(g as Node2D)).call_deferred()
