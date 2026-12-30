# =============================================================================
# RUTA: res://script_gdscript/shapes/mannequin3d.gd
# MANIQUÍ 3D DE PERSONAJE (0.2.6), como el de Clip Studio Paint: una figura
# articulada para usar de referencia al dibujar. Se construye por código
# (cápsulas y esferas) con un esqueleto de articulaciones (Node3D anidados):
# cada articulación gira (X, Y, Z en grados). Poses listas y complexión.
#   datos: {pose: {articulación: [x, y, z]}, build: 0.8..1.4, head: 0.8..1.3}
# Unidades: metros (la altura ronda 1,75); VectorModel3D la encaja.
# =============================================================================
extends RefCounted

## articulación: [padre, posición respecto al padre, largo del segmento que
## cuelga (hacia -Y salvo los pies), radio]
const JOINTS := {
	"pelvis": ["", Vector3(0, 0.95, 0), 0.0, 0.13],
	"spine": ["pelvis", Vector3(0, 0.06, 0), 0.24, 0.12],
	"chest": ["spine", Vector3(0, 0.24, 0), 0.2, 0.15],
	"neck": ["chest", Vector3(0, 0.22, 0), 0.08, 0.05],
	"head": ["neck", Vector3(0, 0.09, 0), 0.0, 0.11],
	"shoulder_l": ["chest", Vector3(0.19, 0.18, 0), 0.29, 0.05],
	"elbow_l": ["shoulder_l", Vector3(0, -0.29, 0), 0.26, 0.042],
	"wrist_l": ["elbow_l", Vector3(0, -0.26, 0), 0.09, 0.035],
	"shoulder_r": ["chest", Vector3(-0.19, 0.18, 0), 0.29, 0.05],
	"elbow_r": ["shoulder_r", Vector3(0, -0.29, 0), 0.26, 0.042],
	"wrist_r": ["elbow_r", Vector3(0, -0.26, 0), 0.09, 0.035],
	"hip_l": ["pelvis", Vector3(0.1, -0.04, 0), 0.44, 0.07],
	"knee_l": ["hip_l", Vector3(0, -0.44, 0), 0.42, 0.055],
	"ankle_l": ["knee_l", Vector3(0, -0.42, 0), 0.0, 0.045],
	"hip_r": ["pelvis", Vector3(-0.1, -0.04, 0), 0.44, 0.07],
	"knee_r": ["hip_r", Vector3(0, -0.44, 0), 0.42, 0.055],
	"ankle_r": ["knee_r", Vector3(0, -0.42, 0), 0.0, 0.045],
}
## orden de construcción (padres antes que hijos) y nombres en la interfaz
const ORDER := ["pelvis", "spine", "chest", "neck", "head", "shoulder_l", "elbow_l", "wrist_l",
	"shoulder_r", "elbow_r", "wrist_r", "hip_l", "knee_l", "ankle_l", "hip_r", "knee_r", "ankle_r"]
const LABELS := {"pelvis": "Cadera (todo)", "spine": "Columna", "chest": "Pecho", "neck": "Cuello", "head": "Cabeza",
	"shoulder_l": "Hombro izq.", "elbow_l": "Codo izq.", "wrist_l": "Muñeca izq.",
	"shoulder_r": "Hombro der.", "elbow_r": "Codo der.", "wrist_r": "Muñeca der.",
	"hip_l": "Cadera izq.", "knee_l": "Rodilla izq.", "ankle_l": "Tobillo izq.",
	"hip_r": "Cadera der.", "knee_r": "Rodilla der.", "ankle_r": "Tobillo der."}

## Poses (grados). Lo que no aparece, a 0. Brazos: Z abre / cierra, X
## adelante / atrás; piernas: X adelante (negativo) / atrás.
const POSES := {
	"stand": {"shoulder_l": [0, 0, 8], "shoulder_r": [0, 0, -8], "elbow_l": [-8, 0, 0], "elbow_r": [-8, 0, 0]},
	"tpose": {"shoulder_l": [0, 0, 90], "shoulder_r": [0, 0, -90]},
	"walk": {"shoulder_l": [25, 0, 6], "shoulder_r": [-25, 0, -6], "elbow_l": [-20, 0, 0], "elbow_r": [-30, 0, 0],
		"hip_l": [-25, 0, 0], "hip_r": [18, 0, 0], "knee_l": [10, 0, 0], "knee_r": [28, 0, 0], "ankle_r": [-12, 0, 0], "chest": [0, 6, 0]},
	"run": {"spine": [-12, 0, 0], "shoulder_l": [55, 0, 10], "shoulder_r": [-50, 0, -10], "elbow_l": [-85, 0, 0], "elbow_r": [-85, 0, 0],
		"hip_l": [-60, 0, 0], "hip_r": [30, 0, 0], "knee_l": [70, 0, 0], "knee_r": [80, 0, 0], "ankle_l": [-15, 0, 0], "head": [10, 0, 0]},
	"sit": {"pelvis": [0, 0, 0], "hip_l": [-90, 0, 4], "hip_r": [-90, 0, -4], "knee_l": [90, 0, 0], "knee_r": [90, 0, 0],
		"shoulder_l": [-15, 0, 10], "shoulder_r": [-15, 0, -10], "elbow_l": [-50, 0, 0], "elbow_r": [-50, 0, 0]},
	"wave": {"shoulder_l": [0, 0, 8], "elbow_l": [-8, 0, 0], "shoulder_r": [0, 0, -150], "elbow_r": [0, 0, -35], "head": [0, -10, 4], "chest": [0, -6, 0]},
	"think": {"shoulder_l": [0, 0, 10], "shoulder_r": [-40, 0, -5], "elbow_r": [-140, 0, 0], "wrist_r": [0, 0, -20],
		"head": [8, 0, -10], "neck": [6, 0, 0], "hip_l": [-4, 0, 0], "hip_r": [6, 0, 0]},
	"jump": {"spine": [-6, 0, 0], "shoulder_l": [0, 0, 150], "shoulder_r": [0, 0, -150], "elbow_l": [0, 0, 20], "elbow_r": [0, 0, -20],
		"hip_l": [-35, 0, 6], "hip_r": [-20, 0, -6], "knee_l": [70, 0, 0], "knee_r": [55, 0, 0], "head": [-8, 0, 0]},
	"hero": {"shoulder_l": [0, 0, 30], "elbow_l": [0, 0, 90], "shoulder_r": [0, 0, -30], "elbow_r": [0, 0, -90],
		"hip_l": [0, 0, 8], "hip_r": [0, 0, -8], "chest": [-4, 0, 0], "head": [-6, 0, 0]},
}
const POSE_LABELS := [["stand", "De pie"], ["walk", "Caminar"], ["run", "Correr"], ["sit", "Sentado"],
	["wave", "Saludar"], ["think", "Pensar"], ["jump", "Saltar"], ["hero", "Héroe"], ["tpose", "En T"]]

## style: "figure" (la persona de person3d.gd, `figure` = "gnm:…"; también un
## archivo .glb con sus huesos o "complemento:…", ver `makers`), "wood" (maniquí
## articulado) o "human" (la figura de antes de la 0.3.3: los documentos que la
## llevan se ven igual)
static func default_data() -> Dictionary:
	return _Person.with_person({"pose": pose_copy("stand"), "build": 1.0, "head": 1.0}, {})

const _Person = preload("res://script_gdscript/shapes/person3d.gd")

## ¿Tiene esqueleto? ("wood" son piezas sueltas)
static func has_bones(data: Dictionary) -> bool:
	return String(data.get("style", "wood")) != "wood"

static func pose_copy(name: String) -> Dictionary:
	var out := {}
	var p: Dictionary = POSES.get(name, {})
	for k in p:
		out[k] = [float(p[k][0]), float(p[k][1]), float(p[k][2])]
	return out

static func joint_rot(data: Dictionary, j: String) -> Vector3:
	var a = (data.get("pose", {}) as Dictionary).get(j)
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() >= 3 else Vector3.ZERO

## Construye la figura. Devuelve el nodo raíz (los pies tocan y = 0).
static func build(data: Dictionary, mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "Mannequin"
	var bk := clampf(float(data.get("build", 1.0)), 0.6, 1.6)
	var headk := clampf(float(data.get("head", 1.0)), 0.7, 1.4)
	var nodes := {}
	var joint_mat := mat
	for j in ORDER:
		var spec: Array = JOINTS[j]
		var n := Node3D.new()
		n.name = j
		n.position = spec[1]
		var r := joint_rot(data, j)
		n.rotation_degrees = r
		var parent: Node3D = root if String(spec[0]) == "" else nodes[String(spec[0])]
		parent.add_child(n)
		nodes[j] = n
		var rad := float(spec[3]) * bk
		var length := float(spec[2])
		# esfera de la articulación (la cabeza, más grande). El torso no
		# lleva bolas (la del pecho quedaba como un globo en medio).
		if j in ["spine", "chest"]:
			pass
		else:
			_add_joint_ball(n, j, rad, headk, joint_mat)
		# segmento (cápsula) que cuelga de la articulación
		if length > 0.0:
			var c := MeshInstance3D.new()
			var cm := CapsuleMesh.new()
			var seg_r := rad * (0.82 if j in ["spine", "neck"] else 0.9)
			if j == "chest":
				seg_r = rad
			cm.radius = seg_r
			cm.height = maxf(length + seg_r * 0.6, seg_r * 2.05)
			cm.radial_segments = 20
			cm.rings = 6
			c.mesh = cm
			c.material_override = mat
			var up: bool = j in ["spine", "chest", "neck"]
			c.position = Vector3(0, length * 0.5 if up else -length * 0.5, 0)
			if j == "chest":
				c.scale = Vector3(1.45, 1.0, 0.85)   # pecho más ancho que hondo
			n.add_child(c)
		# manos y pies
		if j.begins_with("wrist"):
			var h := MeshInstance3D.new()
			var hb := BoxMesh.new()
			hb.size = Vector3(0.05, 0.1, 0.025) * Vector3(bk, 1, bk)
			h.mesh = hb
			h.position = Vector3(0, -0.07, 0)
			h.material_override = mat
			n.add_child(h)
		if j.begins_with("ankle"):
			var f := MeshInstance3D.new()
			var fb := CapsuleMesh.new()
			fb.radius = 0.042 * bk
			fb.height = 0.22
			f.mesh = fb
			f.rotation_degrees = Vector3(90, 0, 0)
			f.position = Vector3(0, -0.04, 0.06)
			f.material_override = mat
			n.add_child(f)
	return root

static func _add_joint_ball(n: Node3D, j: String, rad: float, headk: float, mat: Material) -> void:
	var s := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 24
	sm.rings = 12
	if j == "head":
		var sr := rad * headk
		sm.radius = sr
		sm.height = sr * 2.3   # algo ovalada
		s.position = Vector3(0, sr * 0.9, 0)
	elif j == "pelvis":
		# pelvis: ancha y plana
		sm.radius = rad
		sm.height = rad * 2.0
		s.scale = Vector3(1.35, 0.75, 0.85)
	else:
		sm.radius = rad * 1.05
		sm.height = rad * 2.1
	s.mesh = sm
	s.material_override = mat
	n.add_child(s)

## Material del maniquí: gris claro mate (como Clip Studio) o el del modelo.
static func material(col: Color = Color(0.82, 0.8, 0.77)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.7
	m.metallic_specular = 0.25
	return m

# ── FIGURA HUMANA ANTERIOR (male_base_mesh.glb, CC0) ──────────────────────────────────
const HUMAN_SCENE := "res://assets/models/mannequin/male_base_mesh.glb"
const HUMAN_HEIGHT := 1.86

## Transformaciones globales (espacio de la figura) de las articulaciones
## del maniquí con la pose `data`, sin crear nodos.
static func joint_globals(data: Dictionary) -> Dictionary:
	var g := {}
	for j in ORDER:
		var spec: Array = JOINTS[j]
		var r := joint_rot(data, j)
		var local := Transform3D(Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)), EULER_ORDER_YXZ), spec[1])
		var parent := String(spec[0])
		g[j] = (g[parent] as Transform3D) * local if parent != "" else local
	return g

## Hacia dónde apunta cada hueso del modelo humano según el maniquí.
static func _bone_targets(G: Dictionary) -> Dictionary:
	var dir := func(a: String, b: String) -> Vector3: return ((G[b] as Transform3D).origin - (G[a] as Transform3D).origin).normalized()
	var t := {
		"spine.001": dir.call("spine", "chest"), "spine.002": dir.call("spine", "chest"),
		"spine.003": dir.call("chest", "neck"), "spine.004": dir.call("neck", "head"),
		"spine.005": ((G["head"] as Transform3D).basis * Vector3.UP).normalized(),
	}
	for s: String in ["l", "r"]:
		var S: String = s.to_upper()
		t["upper_arm." + S] = dir.call("shoulder_" + s, "elbow_" + s)
		t["forearm." + S] = dir.call("elbow_" + s, "wrist_" + s)
		t["hand." + S] = ((G["wrist_" + s] as Transform3D).basis * Vector3.DOWN).normalized()
		t["thigh." + S] = dir.call("hip_" + s, "knee_" + s)
		t["shin." + S] = dir.call("knee_" + s, "ankle_" + s)
		t["foot." + S] = ((G["ankle_" + s] as Transform3D).basis * Vector3(0, -0.53, 0.85)).normalized()
	return t

## Hueso → articulación que lo gira sobre su propio eje (mirar a un lado…)
const TWIST := {"spine.001": "spine", "spine.003": "chest", "spine.004": "neck", "spine.005": "head",
	"upper_arm.L": "shoulder_l", "forearm.L": "elbow_l", "hand.L": "wrist_l", "thigh.L": "hip_l", "shin.L": "knee_l", "foot.L": "ankle_l",
	"upper_arm.R": "shoulder_r", "forearm.R": "elbow_r", "hand.R": "wrist_r", "thigh.R": "hip_r", "shin.R": "knee_r", "foot.R": "ankle_r"}

## Cuánto gira la articulación alrededor del eje de su pieza (radianes).
static func _own_twist(data: Dictionary, j: String) -> float:
	var r := joint_rot(data, j)
	if r.is_zero_approx():
		return 0.0
	var q := Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)), EULER_ORDER_YXZ).get_rotation_quaternion()
	var axis := Vector3.UP if j in ["spine", "chest", "neck", "head"] else Vector3.DOWN
	return wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w), -PI, PI)

## Pone la pose del maniquí en el esqueleto del modelo humano: cada hueso
## gira (el arco más corto) hasta apuntar como su pieza del maniquí, y sobre su
## eje lo que gire la articulación.
static func pose_skeleton(sk: Skeleton3D, data: Dictionary) -> void:
	if String(data.get("style", "")) == "figure":
		_pose_figure(sk, data)
		return
	var G := joint_globals(data)
	var targets := _bone_targets(G)
	var pelvis_b: Basis = (G["pelvis"] as Transform3D).basis
	var glob := {}
	var n := sk.get_bone_count()
	var order: Array = []
	var pending: Array = []
	for i in n:
		if sk.get_bone_parent(i) < 0:
			pending.append(i)
	while not pending.is_empty():
		var i: int = pending.pop_front()
		order.append(i)
		for c in sk.get_bone_children(i):
			pending.append(c)
	for i in order:
		var p: int = sk.get_bone_parent(i)
		var pg: Transform3D = glob[p] if p >= 0 else Transform3D.IDENTITY
		var rest := sk.get_bone_rest(i)
		var cand := pg * rest
		var name := sk.get_bone_name(i)
		var nb := cand.basis
		if name == "spine":
			nb = pelvis_b * cand.basis
		elif targets.has(name):
			var cur := cand.basis.y.normalized()
			var tgt: Vector3 = targets[name]
			if cur.dot(tgt) < 0.9999 and tgt.length_squared() > 0.5:
				nb = Basis(Quaternion(cur, tgt)) * cand.basis
			var tw := _own_twist(data, String(TWIST[name])) if TWIST.has(name) else 0.0
			if absf(tw) > 0.001 and tgt.length_squared() > 0.5:
				nb = Basis(tgt, tw) * nb
		glob[i] = Transform3D(nb, cand.origin)
		var local := pg.basis.inverse() * nb
		sk.set_bone_pose_rotation(i, local.get_rotation_quaternion())
		sk.set_bone_pose_position(i, rest.origin)
		if name == "spine.005":
			var hk := clampf(float(data.get("head", 1.0)), 0.7, 1.4)
			sk.set_bone_pose_scale(i, Vector3.ONE * hk)

# ── PERSONA (person3d.gd) o figura propia (.glb con esqueleto) ───────────────
## Hueso → articulación del maniquí que lo mueve.
const FIGURE_JOINT := {"spine": "pelvis", "spine.001": "spine", "spine.002": "spine", "spine.003": "chest", "spine.004": "neck",
	"spine.005": "head", "upper_arm.L": "shoulder_l", "forearm.L": "elbow_l", "hand.L": "wrist_l", "thigh.L": "hip_l", "shin.L": "knee_l",
	"foot.L": "ankle_l", "upper_arm.R": "shoulder_r", "forearm.R": "elbow_r", "hand.R": "wrist_r", "thigh.R": "hip_r", "shin.R": "knee_r",
	"foot.R": "ankle_r"}
## El maniquí tiene estas piezas colgando; la figura puede venir con los
## brazos abiertos: primero se llevan a esa postura.
const HANGING := ["upper_arm", "forearm", "hand", "thigh", "shin"]

## Pose completa (también el giro sobre el eje) conservando la postura natural
## de la columna y los pies de la figura.
static func _pose_figure(sk: Skeleton3D, data: Dictionary) -> void:
	var G := joint_globals(data)
	var glob := {}
	# reposo global calculado aquí: pedírselo al esqueleto mientras se cambian
	# sus huesos le hacía dar por buena la pose anterior
	var grest := {}
	var todo: Array = Array(sk.get_parentless_bones())
	while not todo.is_empty():
		var i: int = todo.pop_front()
		todo.append_array(Array(sk.get_bone_children(i)))
		var p := sk.get_bone_parent(i)
		var pg: Transform3D = glob[p] if p >= 0 else Transform3D.IDENTITY
		var rest := sk.get_bone_rest(i)
		var name := sk.get_bone_name(i)
		grest[i] = (grest[p] as Transform3D) * rest if p >= 0 else rest
		var gr: Basis = (grest[i] as Transform3D).basis.orthonormalized()
		var nb := pg.basis * rest.basis
		if FIGURE_JOINT.has(name):
			var turn: Basis = (G[FIGURE_JOINT[name]] as Transform3D).basis
			if name == "spine.002":   # reparte el giro entre la columna y el pecho
				turn = turn.slerp((G["chest"] as Transform3D).basis, 0.5)
			if name.get_basename() in HANGING:
				turn = turn * Basis(Quaternion(gr.y.normalized(), Vector3.DOWN))
			nb = turn * gr
		elif name.begins_with("shoulder."):
			# el hombro acompaña al brazo que sube (si no, la axila se hunde)
			var chest: Basis = (G["chest"] as Transform3D).basis
			var arm: Vector3 = chest.inverse() * (G["shoulder_" + name.right(1).to_lower()] as Transform3D).basis * Vector3.DOWN
			var up := Vector3.DOWN.angle_to(arm) - deg_to_rad(55.0)
			if up > 0.0:
				var axis := Vector3.DOWN.cross(arm)
				if axis.length_squared() > 1e-6:
					nb = chest * Basis(axis.normalized(), up * 0.3) * gr
		glob[i] = Transform3D(nb, pg * rest.origin)
		sk.set_bone_pose_rotation(i, (pg.basis.inverse() * nb).get_rotation_quaternion())
		sk.set_bone_pose_position(i, rest.origin)
		if name == "spine.005":
			sk.set_bone_pose_scale(i, Vector3.ONE * clampf(float(data.get("head", 1.0)), 0.7, 1.4))

static var _figures := {}   # nombre → PackedScene (las últimas usadas)
## Complementos que saben construir figuras: "nombre" → Callable(datos) -> Node3D,
## para `figure` = "nombre:…". Sin el complemento se ve la de serie, con su pose.
static var makers := {}

## Deja lista una figura recién hecha (sin leerla del disco ni rehacerla).
static func offer_figure(key: String, fig: Node3D) -> void:
	var sc := PackedScene.new()
	if sc.pack(fig) != OK:
		return
	_figures.erase(key)
	_figures[key] = sc
	while _figures.size() > 8:
		_figures.erase(_figures.keys()[0])

static func _figure(data: Dictionary) -> Node3D:
	var key := String(data.get("figure", ""))
	if not _figures.has(key):
		var made: Node3D = null
		var maker = makers.get(key.get_slice(":", 0)) if ":" in key else null
		if _Person.is_person(data):
			made = _Person.figure(data.get("gnm", {}))
		elif maker is Callable and maker.is_valid():
			made = maker.call(data)
		elif key != "" and FileAccess.file_exists(key):
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_file(key, st) == OK:
				made = doc.generate_scene(st) as Node3D
		if made == null:
			return null
		for n in made.find_children("*", "", true, false):
			n.owner = made
		offer_figure(key, made)
		made.free()
	var sc: PackedScene = _figures.get(key)
	return sc.instantiate() as Node3D if sc else null

## La figura (humana o propia) con la pose y el color (mate, de maniquí).
static func build_human(data: Dictionary, mat: Material) -> Node3D:
	var root: Node3D = null
	if String(data.get("style", "")) == "figure":
		root = _figure(data)
	var own := root != null
	if not own:
		# (figura propia que falta: se ve la humana de serie, con su pose)
		if String(data.get("style", "")) == "figure":
			data = data.merged({"style": "human"}, true)
		var sc: PackedScene = load(HUMAN_SCENE)
		if sc == null:
			return null
		root = sc.instantiate() as Node3D
	root.name = "Human"
	var skin_only := own and root.find_child("Skin", true, false) != null
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if not skin_only or String(mi.name).begins_with("Skin"):
			(mi as MeshInstance3D).material_override = mat   # ojos, dientes…: los suyos
	var sks := root.find_children("*", "Skeleton3D", true, false)
	if not sks.is_empty():
		# el nodo «metarig» del glTF viene girado 90° y bajado 1 m (exportado
		# de Blender): fuera, para que mire al frente con los pies en y = 0
		var rig := (sks[0] as Node3D).get_parent() as Node3D
		while rig and rig != root:
			rig.transform = Transform3D.IDENTITY
			rig = rig.get_parent() as Node3D
		pose_skeleton(sks[0], data)
		# complexión: ancho y fondo (no la altura)
		var bk := clampf(float(data.get("build", 1.0)), 0.6, 1.6)
		root.scale = Vector3(bk, 1.0, bk)
	return root
