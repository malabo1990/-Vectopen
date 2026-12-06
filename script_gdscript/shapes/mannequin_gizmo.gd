# =============================================================================
# RUTA: res://script_gdscript/shapes/mannequin_gizmo.gd
# GIZMO DEL MANIQUÍ 3D EN EL LIENZO (como Clip Studio Paint). En modo
# edición 3D (doble clic en el maniquí):
#   · un punto en cada articulación (y líneas del esqueleto);
#   · arrastrar MANO o PIE: el brazo / la pierna entera la sigue (IK de dos
#     huesos: hombro + codo, cadera + rodilla), sin cambiar el codo de lado;
#   · arrastrar codo, rodilla, cabeza, cuello o pecho: gira la pieza de la
#     que cuelga para que apunte al ratón;
#   · al elegir una articulación aparecen sus ANILLOS de giro X / Y / Z (rojo,
#     verde, azul, en sus ejes) y un anillo libre (gira en el plano de la
#     pantalla). Cabeza = dirección de la cara; cadera = el cuerpo entero.
# Todo trabaja en el «espacio de la figura» (el nodo raíz de la figura, sin
# su escala) y escribe la pose del maniquí (grados, orden YXZ), así que vale
# para la figura humana y para la articulada. Deshacer: un paso por arrastre.
# =============================================================================
extends RefCounted

const M = preload("res://script_gdscript/shapes/mannequin3d.gd")

## articulación → hueso de la figura humana (male_base_mesh)
const HUMAN_BONES := {
	"pelvis": "spine", "spine": "spine.001", "chest": "spine.003", "neck": "spine.004", "head": "spine.005",
	"shoulder_l": "upper_arm.L", "elbow_l": "forearm.L", "wrist_l": "hand.L",
	"shoulder_r": "upper_arm.R", "elbow_r": "forearm.R", "wrist_r": "hand.R",
	"hip_l": "thigh.L", "knee_l": "shin.L", "ankle_l": "foot.L",
	"hip_r": "thigh.R", "knee_r": "shin.R", "ankle_r": "foot.R",
}
## arrastrar el extremo mueve la cadena entera (IK): extremo → [raíz, medio]
const IK_CHAINS := {
	"wrist_l": ["shoulder_l", "elbow_l"], "wrist_r": ["shoulder_r", "elbow_r"],
	"ankle_l": ["hip_l", "knee_l"], "ankle_r": ["hip_r", "knee_r"],
}
## arrastrar estas gira su padre para que apunte al ratón
const AIM := ["elbow_l", "elbow_r", "knee_l", "knee_r", "head", "neck", "chest"]

const DOT_R := 6.0        # px de pantalla
const HIT_R := 11.0
const RING_PX := 46.0     # radio de los anillos en pantalla
const RING_SEGS := 48
const AXIS_COLORS := [Color(0.93, 0.3, 0.33), Color(0.45, 0.82, 0.25), Color(0.3, 0.55, 0.98)]
const ACCENT := Color(1.0, 0.62, 0.12)

var model: Node2D = null
var selected := ""        # articulación elegida (anillos)
var hover := ""           # "joint:<j>" | "ring:<0..3>"
var _drag := ""           # lo que se arrastra
var _drag_prev := Vector2.ZERO
var _before = null        # pose antes del arrastre (deshacer)
var _moved := false

func _init(m: Node2D) -> void:
	model = m

# ── espacio de la figura ↔ lienzo ────────────────────────────────────────────
func _fig() -> Node3D:
	return model._current_imported_scene as Node3D if is_instance_valid(model._current_imported_scene) else null

func _human() -> bool:
	return String(model.mannequin.get("style", "wood")) == "human"

func _skeleton() -> Skeleton3D:
	var f := _fig()
	if f == null:
		return null
	var sks := f.find_children("*", "Skeleton3D", true, false)
	return sks[0] as Skeleton3D if not sks.is_empty() else null

## Posición de cada articulación en el espacio de la figura.
func joint_positions() -> Dictionary:
	var out := {}
	var f := _fig()
	if f == null or not f.is_inside_tree():
		return out
	var inv := f.global_transform.affine_inverse()
	if _human():
		var sk := _skeleton()
		if sk == null:
			return out
		var skx := sk.global_transform
		for j in M.ORDER:
			var b := sk.find_bone(String(HUMAN_BONES.get(j, "")))
			if b < 0:
				continue
			var pose := sk.get_bone_global_pose(b)
			var p := pose.origin
			if j == "head":
				p += pose.basis.y.normalized() * 0.11
			out[j] = inv * (skx * p)
	else:
		for j in M.ORDER:
			var n := f.find_child(j, true, false) as Node3D
			if n == null:
				continue
			var p := n.global_transform.origin
			if j == "head":
				p = n.global_transform * Vector3(0, 0.1, 0)
			out[j] = inv * p
	return out

func _cam() -> Camera3D:
	return model._camera

func _vp_size() -> Vector2:
	return Vector2(model._viewport.size) if is_instance_valid(model._viewport) else model.size

## Punto de la figura → coordenadas locales del objeto 2D.
func to_local2d(p_fig: Vector3) -> Vector2:
	var f := _fig()
	var cam := _cam()
	if f == null or cam == null or not cam.is_inside_tree():
		return Vector2.INF
	var w := f.global_transform * p_fig
	if cam.is_position_behind(w):
		return Vector2.INF
	var vp := cam.unproject_position(w)
	return vp / _vp_size() * model.size - model.size * 0.5

## Rayo (en el espacio de la figura) bajo un punto local 2D.
func _ray(local: Vector2) -> Array:
	var f := _fig()
	var cam := _cam()
	var vp: Vector2 = (local + model.size * 0.5) / model.size * _vp_size()
	var inv := f.global_transform.affine_inverse()
	var o := inv * cam.project_ray_origin(vp)
	var d := (inv.basis * cam.project_ray_normal(vp)).normalized()
	return [o, d]

## Hacia la cámara, en el espacio de la figura.
func _to_cam_fig() -> Vector3:
	var f := _fig()
	var cam := _cam()
	return (f.global_transform.basis.inverse() * cam.global_transform.basis.z).normalized()

## Punto del rayo del ratón en el plano (paralelo a la pantalla) que pasa por `through`.
func _mouse_on_plane(local: Vector2, through: Vector3) -> Vector3:
	var r := _ray(local)
	var o: Vector3 = r[0]
	var d: Vector3 = r[1]
	var n := _to_cam_fig()
	var den := d.dot(n)
	if absf(den) < 1e-6:
		return through
	var t := (through - o).dot(n) / den
	return o + d * t

func _px() -> float:
	var z: float = absf(model.get_global_transform_with_canvas().get_scale().x)
	return 1.0 / maxf(z, 0.0001)

# ── pose (datos del maniquí) ──────────────────────────────────────────────────
func _local_basis(j: String) -> Basis:
	var r: Vector3 = M.joint_rot(model.mannequin, j)
	return Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)), EULER_ORDER_YXZ)

func _set_local_basis(j: String, b: Basis) -> void:
	var e := b.orthonormalized().get_euler(EULER_ORDER_YXZ)
	model.set_joint(j, Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z)))

func _parent_basis(G: Dictionary, j: String) -> Basis:
	var p := String(M.JOINTS[j][0])
	return (G[p] as Transform3D).basis if p != "" else Basis.IDENTITY

## Gira la articulación `j` para que su segmento (de `j` a `child`) apunte
## en la dirección `want` (espacio de la figura). Arco más corto.
func _aim(j: String, child: String, want: Vector3) -> void:
	var G: Dictionary = M.joint_globals(model.mannequin)
	var cur: Vector3 = (G[child] as Transform3D).origin - (G[j] as Transform3D).origin
	if cur.length_squared() < 1e-10 or want.length_squared() < 1e-10:
		return
	cur = cur.normalized()
	want = want.normalized()
	if cur.dot(want) > 0.99999:
		return
	var R := Basis(Quaternion(cur, want)) if cur.dot(want) > -0.9999 else Basis(_any_perp(cur), PI)
	var gb: Basis = R * (G[j] as Transform3D).basis
	_set_local_basis(j, _parent_basis(G, j).inverse() * gb)

static func _any_perp(v: Vector3) -> Vector3:
	var a := Vector3.UP if absf(v.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return v.cross(a).normalized()

## Gira la articulación alrededor de un eje del espacio de la figura (por su centro).
func _rotate_world(j: String, axis: Vector3, ang: float) -> void:
	var G: Dictionary = M.joint_globals(model.mannequin)
	var gb: Basis = Basis(axis.normalized(), ang) * (G[j] as Transform3D).basis
	_set_local_basis(j, _parent_basis(G, j).inverse() * gb)

## Gira la articulación alrededor de uno de SUS ejes (0 X, 1 Y, 2 Z).
func _rotate_local(j: String, k: int, ang: float) -> void:
	var e := [Vector3.RIGHT, Vector3.UP, Vector3.BACK][k] as Vector3
	_set_local_basis(j, _local_basis(j) * Basis(e, ang))

## IK de dos huesos hacia `target` (espacio de la figura), conservando el
## plano en el que se dobla la articulación del medio.
func _solve_ik(end: String, target: Vector3) -> void:
	var chain: Array = IK_CHAINS[end]
	var a_j: String = chain[0]
	var b_j: String = chain[1]
	var P := joint_positions()
	if not (P.has(a_j) and P.has(b_j) and P.has(end)):
		return
	var A: Vector3 = P[a_j]
	var B: Vector3 = P[b_j]
	var C: Vector3 = P[end]
	var l1 := A.distance_to(B)
	var l2 := B.distance_to(C)
	var to_t := target - A
	var d := clampf(to_t.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.0005)
	if to_t.length_squared() < 1e-10:
		return
	var u := to_t.normalized()
	# polo: hacia donde se dobla ahora el codo / la rodilla
	var pole := (B - A) - u * (B - A).dot(u)
	if pole.length_squared() < 1e-8:
		# brazo recto: doblar hacia delante (codo atrás, rodilla delante)
		pole = Vector3.BACK if end.begins_with("ankle") else -Vector3.BACK
		pole = pole - u * pole.dot(u)
	pole = pole.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var B2 := A + u * a + pole * h
	var C2 := A + u * d
	_aim(a_j, b_j, B2 - A)
	_aim(b_j, end, C2 - B2)

# ── anillos de giro ───────────────────────────────────────────────────────────
## Ejes (espacio de la figura) de la articulación elegida.
## (los de la pieza del maniquí: la pose se guarda en ellos)
func _joint_axes(j: String) -> Array:
	var G: Dictionary = M.joint_globals(model.mannequin)
	var gb: Basis = (G[j] as Transform3D).basis
	return [gb.x.normalized(), gb.y.normalized(), gb.z.normalized()]

func _ring_radius_fig(center: Vector3) -> float:
	# radio en la figura que se ve como RING_PX píxeles de pantalla
	var c2 := to_local2d(center)
	var right := (_fig().global_transform.basis.inverse() * _cam().global_transform.basis.x).normalized()
	var c3 := to_local2d(center + right * 0.1)
	if c2 == Vector2.INF or c3 == Vector2.INF:
		return 0.1
	var px_per := c2.distance_to(c3) / 0.1
	return (RING_PX * _px()) / maxf(px_per, 1e-5)

func _ring_points(center: Vector3, axis: Vector3, r: float) -> PackedVector2Array:
	var u := _any_perp(axis)
	var v := axis.cross(u).normalized()
	var out := PackedVector2Array()
	for i in RING_SEGS + 1:
		var t := TAU * i / RING_SEGS
		var p := to_local2d(center + (u * cos(t) + v * sin(t)) * r)
		if p == Vector2.INF:
			return PackedVector2Array()
		out.append(p)
	return out

func _rings() -> Array:
	if selected == "":
		return []
	var P := joint_positions()
	if not P.has(selected):
		return []
	var c: Vector3 = P[selected]
	var r := _ring_radius_fig(c)
	var out: Array = []
	var axes := _joint_axes(selected)
	for k in 3:
		out.append(_ring_points(c, axes[k], r))
	return out

static func _dist_to_poly(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[i], poly[i + 1])))
	return best

# ── entrada ───────────────────────────────────────────────────────────────────
## Qué hay bajo `local`: "joint:<j>", "ring:<0..2>", "ring:3" (libre) o "".
func hit(local: Vector2) -> String:
	var px := _px()
	var P := joint_positions()
	# 1. puntos (los de delante tienen prioridad: el más cercano)
	var best := ""
	var bd := HIT_R * px
	for j in P:
		var q := to_local2d(P[j])
		if q == Vector2.INF:
			continue
		var d := q.distance_to(local)
		if d < bd:
			bd = d
			best = j
	if best != "":
		return "joint:" + best
	# 2. anillos de la articulación elegida
	if selected != "" and P.has(selected):
		var rings := _rings()
		var bk := -1
		var br := 7.0 * px
		for k in rings.size():
			var dd := _dist_to_poly(local, rings[k])
			if dd < br:
				br = dd
				bk = k
		if bk >= 0:
			return "ring:%d" % bk
		var c := to_local2d(P[selected])
		if c != Vector2.INF and absf(c.distance_to(local) - (RING_PX + 12.0) * px) < 6.0 * px:
			return "ring:3"
	return ""

func set_hover(local: Vector2) -> bool:
	var h := hit(local)
	if h != hover:
		hover = h
		return true
	return false

func begin(local: Vector2) -> bool:
	var h := hit(local)
	if h == "":
		return false
	_drag = h
	_drag_prev = local
	_moved = false
	_before = (model.mannequin as Dictionary).duplicate(true)
	if h.begins_with("joint:"):
		selected = h.substr(6)
		model.emit_signal("pose_joint_selected", selected)
	model.begin_interactive_orbit()
	return true

func dragging() -> bool:
	return _drag != ""

func drag(local: Vector2) -> void:
	if _drag == "":
		return
	if local.distance_to(_drag_prev) < 0.01:
		return
	_moved = true
	var P := joint_positions()
	if _drag.begins_with("joint:"):
		var j := _drag.substr(6)
		if IK_CHAINS.has(j) and P.has(j):
			_solve_ik(j, _mouse_on_plane(local, P[j]))
		elif j in AIM and P.has(j):
			var parent := String(M.JOINTS[j][0])
			if P.has(parent):
				var tgt := _mouse_on_plane(local, P[j])
				var cur: Vector3 = P[j] - P[parent]
				var want: Vector3 = tgt - P[parent]
				_aim_by_delta(parent, cur, want)
	elif _drag.begins_with("ring:") and selected != "" and P.has(selected):
		var k := int(_drag.substr(5))
		var c := to_local2d(P[selected])
		if c != Vector2.INF:
			var a0 := (_drag_prev - c).angle()
			var a1 := (local - c).angle()
			var phi := wrapf(a1 - a0, -PI, PI)
			var tc := _to_cam_fig()
			if k == 3:
				_rotate_world(selected, tc, -phi)
			else:
				var axis: Vector3 = _joint_axes(selected)[k]
				var s := signf(axis.dot(tc))
				if absf(axis.dot(tc)) < 0.15:
					# anillo de canto: el movimiento a lo largo de la pantalla
					s = 1.0
				_rotate_local(selected, k, -phi * s)
	_drag_prev = local
	model.queue_redraw()

## Gira `parent` para que el segmento actual `cur` (posiciones visibles)
## pase a `want`. Se aplica en el espacio del maniquí por el giro relativo.
func _aim_by_delta(parent: String, cur: Vector3, want: Vector3) -> void:
	if cur.length_squared() < 1e-10 or want.length_squared() < 1e-10:
		return
	var c := cur.normalized()
	var w := want.normalized()
	if c.dot(w) > 0.99999:
		return
	var R := Basis(Quaternion(c, w))
	var G: Dictionary = M.joint_globals(model.mannequin)
	var gb: Basis = R * (G[parent] as Transform3D).basis
	_set_local_basis(parent, _parent_basis(G, parent).inverse() * gb)

func end() -> void:
	if _drag == "":
		return
	_drag = ""
	model.end_interactive_orbit()
	var before = _before
	_before = null
	var after: Dictionary = (model.mannequin as Dictionary).duplicate(true)
	if not _moved or before == null or before == after:
		model.queue_redraw()
		return
	var hm := model.get_node_or_null("/root/HistoryManager")
	var mm := model
	if hm:
		hm.register_action("Posar maniquí")
		hm.add_do(func() -> void:
			if is_instance_valid(mm):
				mm.set_mannequin(after))
		hm.add_undo(func() -> void:
			if is_instance_valid(mm):
				mm.set_mannequin(before))
		hm.commit()
	model.emit_signal("pose_joint_selected", selected)
	model.queue_redraw()

# ── dibujo (lo llama VectorModel3D._draw en modo edición 3D) ─────────────────
const BONES_DRAW := [["pelvis", "spine"], ["spine", "chest"], ["chest", "neck"], ["neck", "head"],
	["chest", "shoulder_l"], ["shoulder_l", "elbow_l"], ["elbow_l", "wrist_l"],
	["chest", "shoulder_r"], ["shoulder_r", "elbow_r"], ["elbow_r", "wrist_r"],
	["pelvis", "hip_l"], ["hip_l", "knee_l"], ["knee_l", "ankle_l"],
	["pelvis", "hip_r"], ["hip_r", "knee_r"], ["knee_r", "ankle_r"]]

func draw(ci: CanvasItem) -> void:
	var P := joint_positions()
	if P.is_empty():
		return
	var px := _px()
	var L := {}
	for j in P:
		L[j] = to_local2d(P[j])
	for b in BONES_DRAW:
		var a: Vector2 = L.get(b[0], Vector2.INF)
		var c: Vector2 = L.get(b[1], Vector2.INF)
		if a != Vector2.INF and c != Vector2.INF:
			ci.draw_line(a, c, Color(0.1, 0.12, 0.16, 0.45), 2.6 * px, true)
			ci.draw_line(a, c, Color(1, 1, 1, 0.75), 1.2 * px, true)
	# anillos
	if selected != "" and L.has(selected) and L[selected] != Vector2.INF:
		var rings := _rings()
		for k in rings.size():
			var poly: PackedVector2Array = rings[k]
			if poly.size() < 2:
				continue
			var col: Color = AXIS_COLORS[k]
			var w := (3.2 if hover == "ring:%d" % k or _drag == "ring:%d" % k else 2.0) * px
			ci.draw_polyline(poly, Color(0, 0, 0, 0.35), w + 1.6 * px, true)
			ci.draw_polyline(poly, col, w, true)
		var free_on := hover == "ring:3" or _drag == "ring:3"
		ci.draw_arc(L[selected], (RING_PX + 12.0) * px, 0, TAU, 64, Color(0, 0, 0, 0.3), (3.4 if free_on else 2.6) * px, true)
		ci.draw_arc(L[selected], (RING_PX + 12.0) * px, 0, TAU, 64, Color(1, 1, 1, 0.95), (2.0 if free_on else 1.3) * px, true)
	# puntos
	for j in L:
		var q: Vector2 = L[j]
		if q == Vector2.INF:
			continue
		var is_sel: bool = j == selected
		var is_hov: bool = hover == "joint:" + j or _drag == "joint:" + j
		var r := DOT_R * px * (1.25 if is_hov else 1.0)
		if IK_CHAINS.has(j):
			r *= 1.15   # manos y pies: se arrastran (IK)
		ci.draw_circle(q, r + 1.4 * px, Color(0.08, 0.1, 0.14, 0.75))
		ci.draw_circle(q, r, ACCENT if is_sel else (Color(0.55, 0.85, 1.0) if is_hov else Color.WHITE))
	# nombre de la articulación elegida
	if selected != "" and L.has(selected) and L[selected] != Vector2.INF:
		var font := ThemeDB.fallback_font
		var label := TranslationServer.translate(String(M.LABELS.get(selected, selected)))
		var fs := int(maxf(8.0, 11.0))
		var pos: Vector2 = L[selected] + Vector2(10, -10) * px
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		ci.draw_set_transform(pos, 0.0, Vector2(px, px))
		ci.draw_rect(Rect2(Vector2(-4, -12), Vector2(tw + 8, 16)), Color(0.08, 0.1, 0.14, 0.85))
		ci.draw_string(font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
