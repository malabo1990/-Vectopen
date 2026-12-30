# =============================================================================
# RUTA: res://script_gdscript/shapes/person3d.gd
# PERSONA 3D: la figura humana del maniquí, con cuerpo, cara, gesto y manos
# ajustables. Sale del modelo GNM Body 4.0 de Google (Apache-2.0), reducido
# UNA vez con tools/person3d/bake.py: de 79 MB y 37.105 puntos a 0,9 MB y 14.000,
# con dos versiones más ligeras (4.500 y 1.200) que Godot elige solo según el
# tamaño en pantalla. Sin descargas, sin Python y sin IA en marcha.
#
# El modelo es LINEAL: puntos = plantilla + Σ valor · desplazamiento. La malla
# se hace al cambiar un ajuste; el documento guarda los ajustes ("gnm"), no la
# malla. Los huesos se llaman como los de la figura anterior: valen las mismas
# poses y tiradores. Metros, Y hacia arriba, mirando a +Z.
# =============================================================================
extends RefCounted

const PACK := "res://assets/models/person/person.res"
## Error de cada versión ligera (metros): Godot la usa si no llega a un píxel.
const LOD_ERROR := [0.0, 0.0013, 0.0045]
## Hueso del modelo → hueso de la figura de Vectopen (sin lado)
const BONES := {
	"hips": "spine", "spine_1": "spine.001", "spine_2": "spine.002", "spine_3": "spine.003", "neck": "spine.004",
	"head": "spine.005", "shoulder": "shoulder", "arm": "upper_arm", "elbow": "forearm", "hand": "hand",
	"leg": "thigh", "knee": "shin", "foot": "foot", "toe_base": "toe",
}
## Hacia qué articulación apunta cada hueso (las demás, a su primera hija)
const AIM := {"hips": "spine_1", "spine_3": "neck", "hand": "hand_middle_1"}
## Piezas de la malla y su color (la piel lleva el del maniquí).
const PARTS := [["Pupil", "17120f"], ["Iris", "5a4636"], ["Eyes", "f4f1ec"], ["Teeth", "efe9dc"], ["Mouth", "a8645c"], ["Skin", "d9c3b2"]]
const HAND_REST := 0.15   # manos relajadas de fábrica

static var _d := {}                    # datos leídos (una vez)
static var _names := PackedStringArray()

# ── datos del documento ──────────────────────────────────────────────────────
static func key_of(values: Dictionary) -> String:
	return "gnm:%x" % hash(values)

## ¿Este maniquí lleva la persona?
static func is_person(data: Dictionary) -> bool:
	return String(data.get("style", "")) == "figure" and String(data.get("figure", "")).begins_with("gnm:")

## Los mismos datos (pose, complexión…) con la persona `values`.
static func with_person(data: Dictionary, values: Dictionary) -> Dictionary:
	var d := data.duplicate(true)
	var clean := {}
	var keys := values.keys()
	keys.sort()
	for k in keys:
		if absf(float(values[k])) > 0.0001 or String(k).begins_with("hand_"):
			clean[k] = snappedf(float(values[k]), 0.001)
	d["gnm"] = clean
	d["style"] = "figure"
	d["figure"] = key_of(clean)
	return d

# ── lectura ──────────────────────────────────────────────────────────────────
static func ready() -> bool:
	if not _d.is_empty():
		return true
	var res: Resource = load(PACK)
	var b: PackedByteArray = res.get_meta("pack", PackedByteArray()) if res else PackedByteArray()
	if b.size() < 8:
		return false
	var n := b.decode_u32(0)
	var head: Dictionary = JSON.parse_string(b.slice(4, 4 + n).get_string_from_utf8())
	var raw := b.slice(4 + n).decompress(int(head["size"]), FileAccess.COMPRESSION_ZSTD)
	if raw.size() != int(head["size"]):
		return false
	var part := {}
	var at := 0
	for e in head["index"]:
		part[e[0]] = raw.slice(at, at + int(e[1]))
		at += int(e[1])
	var d := {"verts": part["verts"].to_vector3_array(), "joints": part["joints"].to_vector3_array(), "parents": part["parents"].to_int32_array(), "nfix": part["nfix"].to_vector3_array(),
		"bones": part["bones"].to_int32_array(), "weights": part["weights"].to_float32_array(), "sliders": {}, "tris": []}
	for lv in LOD_ERROR.size():
		d["tris"].append(range(PARTS.size()).map(func(p: int) -> PackedInt32Array: return part["tris_%d_%d" % [lv, p]].to_int32_array()))
	for k in head["sliders"]:
		d["sliders"][k] = {"idx": part["idx_" + k].to_int32_array(), "off": part["off_" + k].to_vector3_array(),
			"joints": part["jnt_" + k].to_vector3_array(), "group": head["sliders"][k][0], "min": float(head["sliders"][k][1])}
	_names = PackedStringArray(head["names"])
	_prepare(d)
	_d = d
	return true

## Listas que no cambian con los ajustes: puntos de los pies y de cada mano, y
## los puntos propios de cada pieza pequeña (ojos, dientes…).
static func _prepare(d: Dictionary) -> void:
	var v: PackedVector3Array = d["verts"]
	var feet := PackedInt32Array()
	for i in v.size():
		if v[i].y < 0.03:
			feet.append(i)
	d["feet"] = feet
	var bones: PackedInt32Array = d["bones"]
	var hands := {}
	for side in ["left", "right"]:
		var lo := _names.find(side + "_hand")
		var l := PackedInt32Array()
		for i in v.size():
			if bones[i * 4] >= lo and bones[i * 4] <= lo + 20:
				l.append(i)
		hands[side] = l
	d["hands"] = hands
	var small: Array = []
	for p in PARTS.size() - 1:
		var to := {}
		var own := PackedInt32Array()
		var lods: Array = []
		for lv in LOD_ERROR.size():
			var ix := PackedInt32Array()
			for i in d["tris"][lv][p]:
				if not to.has(i):
					to[i] = own.size()
					own.append(i)
				ix.append(to[i])
			lods.append(ix)
		var bs := PackedInt32Array()
		var ws := PackedFloat32Array()
		for i in own:
			bs.append_array(bones.slice(i * 4, i * 4 + 4))
			ws.append_array((d["weights"] as PackedFloat32Array).slice(i * 4, i * 4 + 4))
		small.append({"own": own, "lods": lods, "bones": bs, "weights": ws})
	d["small"] = small

## [clave, grupo, mínimo] de cada ajuste (los máximos son 1).
static func sliders() -> Array:
	var out: Array = []
	if ready():
		for k in _d["sliders"]:
			out.append([k, _d["sliders"][k]["group"], _d["sliders"][k]["min"]])
	return out

# ── la persona ───────────────────────────────────────────────────────────────
## Puntos y articulaciones de la persona `values` ({ajuste: valor}), de pie sobre
## y = 0. "hand_l" / "hand_r": 0 abierta … 1 puño.
static func body(values: Dictionary) -> Dictionary:
	if not ready():
		return {}
	var v: PackedVector3Array = (_d["verts"] as PackedVector3Array).duplicate()
	var j: PackedVector3Array = (_d["joints"] as PackedVector3Array).duplicate()
	var S: Dictionary = _d["sliders"]
	for key in values:
		var k := float(values[key]) if values[key] is float or values[key] is int else 0.0
		if not S.has(key) or is_zero_approx(k):
			continue
		k = clampf(k, -1.5, 1.5)
		var idx: PackedInt32Array = S[key]["idx"]
		var off: PackedVector3Array = S[key]["off"]
		for i in idx.size():
			v[idx[i]] += off[i] * k
		var js: PackedVector3Array = S[key]["joints"]
		for i in j.size():
			j[i] += js[i] * k
	for side in ["left", "right"]:
		var c := float(values.get("hand_" + side[0], HAND_REST))
		if c > 0.001:
			_curl(v, j, side, clampf(c, 0.0, 1.0))
	var low := INF
	for i: int in _d["feet"]:
		low = minf(low, v[i].y)
	var up := Transform3D(Basis.IDENTITY, Vector3(0, -low, 0))
	return {"verts": up * v, "joints": up * j}

## Cierra los dedos: cada falange gira sobre el eje de la palma.
static func _curl(v: PackedVector3Array, j: PackedVector3Array, side: String, k: float) -> void:
	var at := func(n: String) -> int: return _names.find(side + "_hand" + n)
	var hand: Vector3 = j[at.call("")]
	var across: Vector3 = (j[at.call("_index_1")] - j[at.call("_pinky_1")]).normalized()
	var along: Vector3 = (j[at.call("_middle_1")] - hand).normalized()
	# la palma mira hacia el cuerpo (y un poco hacia abajo, con los brazos abiertos)
	var palm := along.cross(across).normalized()
	if palm.dot(Vector3(-signf(hand.x), -0.5, 0.0)) < 0.0:
		palm = -palm
	var bend := along.cross(palm).normalized()
	var tip: Vector3 = (j[at.call("_thumb_4")] - j[at.call("_thumb_2")]).normalized()
	var cross_in := tip.cross((palm * 0.55 - across - along * 0.15).normalized()).normalized()
	var xf := {}
	for finger in ["thumb", "index", "middle", "ring", "pinky"]:
		var turn: Array = [0.15, 0.5, 0.95, 0.0] if finger == "thumb" else [1.45, 1.6, 1.0, 0.0]
		var axis := cross_in if finger == "thumb" else bend
		var g := Transform3D.IDENTITY
		for n in range(1, 5):
			var b: int = at.call("_%s_%d" % [finger, n])
			var rest: Vector3 = j[b]
			var r := Basis(axis, float(turn[n - 1]) * k)
			g = g * Transform3D(r, rest - r * rest)
			xf[b] = g
			j[b] = g * rest
	var bones: PackedInt32Array = _d["bones"]
	var weights: PackedFloat32Array = _d["weights"]
	for i: int in _d["hands"][side]:
		var a := i * 4
		var p := v[i]
		var q := Vector3.ZERO
		for m in 4:
			var w := weights[a + m]
			if w > 0.0:
				var bx := bones[a + m]
				q += ((xf[bx] as Transform3D) * p if xf.has(bx) else p) * w
		v[i] = q

# ── figura con esqueleto ─────────────────────────────────────────────────────
static func bone_name(n: String) -> String:
	for s in ["left_", "right_"]:
		if n.begins_with(s):
			var base := n.trim_prefix(s)
			return String(BONES.get(base, base)) + (".L" if s == "left_" else ".R")
	return String(BONES.get(n, n))

## Malla con esqueleto lista para el maniquí.
static func figure(values: Dictionary) -> Node3D:
	var b := body(values)
	if b.is_empty():
		return null
	var v: PackedVector3Array = b["verts"]
	var j: PackedVector3Array = b["joints"]
	var root := Node3D.new()
	root.name = "Person"
	var sk := Skeleton3D.new()
	sk.name = "Skeleton"
	root.add_child(sk)
	var parents: PackedInt32Array = _d["parents"]
	var rest: Array[Transform3D] = []
	var skin := Skin.new()
	for i in _names.size():
		var g := Transform3D(_bone_basis(i, j, parents, rest), j[i])
		rest.append(g)
		sk.add_bone(bone_name(_names[i]))
		if parents[i] >= 0:
			sk.set_bone_parent(i, parents[i])
			sk.set_bone_rest(i, rest[parents[i]].affine_inverse() * g)
		else:
			sk.set_bone_rest(i, g)
		skin.add_bind(i, g.affine_inverse())
	sk.reset_bone_poses()
	var nrm := _normals(v)
	for p in PARTS.size():
		sk.add_child(_piece(p, v, nrm, skin))
	for n in root.find_children("*", "", true, false):
		n.owner = root
	return root

## Eje Y a lo largo del hueso (como la figura anterior).
static func _bone_basis(i: int, j: PackedVector3Array, parents: PackedInt32Array, rest: Array[Transform3D]) -> Basis:
	var n := _names[i]
	var side := n.get_slice("_", 0) + "_" if n.begins_with("left_") or n.begins_with("right_") else ""
	var base := n.trim_prefix(side)
	var child := _names.find(side + String(AIM[base])) if AIM.has(base) else parents.find(i)
	var y := Vector3.UP
	if base != "head" and not base.ends_with("eye"):
		if child < 0:
			return rest[parents[i]].basis
		y = (j[child] - j[i]).normalized()
	var x := y.cross(Vector3.BACK)
	if x.length_squared() < 0.05:
		x = Vector3.RIGHT
	x = (x - y * x.dot(y)).normalized()
	return Basis(x, y, x.cross(y))

static func _normals(v: PackedVector3Array) -> PackedVector3Array:
	var n := PackedVector3Array()
	n.resize(v.size())
	for t: PackedInt32Array in _d["tris"][0]:
		for i in range(0, t.size(), 3):
			var a := t[i]
			var b := t[i + 1]
			var c := t[i + 2]
			var o := v[a]
			var f := (v[c] - o).cross(v[b] - o)
			n[a] += f
			n[b] += f
			n[c] += f
	var fix: PackedVector3Array = _d["nfix"]   # la luz de la malla completa
	for i in n.size():
		n[i] = (n[i].normalized() + fix[i]).normalized()
	return n

static var _mats: Array = []   # uno por pieza, el mismo en todas las personas
static func _material(p: int) -> StandardMaterial3D:
	if _mats.is_empty():
		for e in PARTS:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(String(e[1]))
			mat.roughness = 0.7
			mat.metallic_specular = 0.25
			_mats.append(mat)
	return _mats[p]

static func _piece(p: int, v: PackedVector3Array, nrm: PackedVector3Array, skin: Skin) -> MeshInstance3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var lods := {}
	if p == PARTS.size() - 1:
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = nrm
		a[Mesh.ARRAY_BONES] = _d["bones"]
		a[Mesh.ARRAY_WEIGHTS] = _d["weights"]
		a[Mesh.ARRAY_INDEX] = _d["tris"][0][p]
		for lv in range(1, LOD_ERROR.size()):
			lods[LOD_ERROR[lv]] = _d["tris"][lv][p]
	else:
		var s: Dictionary = _d["small"][p]
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		for i: int in s["own"]:
			vs.append(v[i])
			ns.append(nrm[i])
		a[Mesh.ARRAY_VERTEX] = vs
		a[Mesh.ARRAY_NORMAL] = ns
		a[Mesh.ARRAY_BONES] = s["bones"]
		a[Mesh.ARRAY_WEIGHTS] = s["weights"]
		a[Mesh.ARRAY_INDEX] = s["lods"][0]
		for lv in range(1, LOD_ERROR.size()):
			if not (s["lods"][lv] as PackedInt32Array).is_empty():
				lods[LOD_ERROR[lv]] = s["lods"][lv]
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods)
	m.surface_set_material(0, _material(p))
	var mi := MeshInstance3D.new()
	mi.name = String(PARTS[p][0])
	mi.mesh = m
	mi.skin = skin
	mi.skeleton = NodePath("..")
	return mi
