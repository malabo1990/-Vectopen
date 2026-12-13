# =============================================================================
# RUTA: res://script_gdscript/cad/bezier_cad.gd
# MOTOR CAD PARAMÉTRICO PARA TRAZADOS BÉZIER (VectorPath / Curve2D).
#
# Permite aplicar y resolver EN VIVO restricciones geométricas directamente
# sobre los nodos y segmentos de cualquier curva Bézier (incluyendo figuras
# geométricas convertidas a curvas con «Convertir a curvas»):
#   · seg_horizontal / seg_vertical : alinea un segmento (a → b) en Y o X
#   · seg_length / pt_distance      : distancia exacta o por fórmula entre nodos
#   · seg_parallel / seg_perpendicular : paralelismo (0°) o 90° entre segmentos
#   · seg_equal_length              : igualdad de longitudes entre segmentos
#   · seg_angle                     : ángulo exacto (grados) en un vértice
#   · pt_tangent                    : tangencia suave colineal de tiradores in/out
#   · pt_symmetry                   : simetría espejo de nodos + tiradores Bézier
#   · detect_suggestions            : detección automática en trazados Bézier
#   · draw_overlay                  : cotas y badges en vivo sobre el lienzo
# =============================================================================
extends RefCounted

const Expr = preload("res://script_gdscript/cad/parametric_expr.gd")

const PATH_META := "bezier_cad"

const COL_DIM := Color(0.14, 0.78, 0.88, 0.92)
const COL_BG := Color(0.10, 0.13, 0.18, 0.92)
const COL_TXT := Color(0.95, 0.97, 1.0, 1.0)

static func has_constraints(path: Node) -> bool:
	if not is_instance_valid(path) or not path.has_meta(PATH_META):
		return false
	var arr = path.get_meta(PATH_META)
	return arr is Array and not (arr as Array).is_empty()

static func get_constraints(path: Node) -> Array:
	if not is_instance_valid(path):
		return []
	if not path.has_meta(PATH_META) or not (path.get_meta(PATH_META) is Array):
		path.set_meta(PATH_META, [])
	return path.get_meta(PATH_META) as Array

static func add_constraint(path: Node, c: Dictionary) -> Dictionary:
	var list := get_constraints(path)
	var item := c.duplicate(true)
	if not item.has("id"):
		item["id"] = "bc_%d" % (list.size() + 1)
	if not item.has("enabled"):
		item["enabled"] = true
	list.append(item)
	path.set_meta(PATH_META, list)
	return item

static func clear_constraints(path: Node) -> void:
	if is_instance_valid(path) and path.has_meta(PATH_META):
		path.remove_meta(PATH_META)

static func _eval_val(c: Dictionary, key: String, fallback: float, vars: Dictionary) -> float:
	var ek := key + "_expr"
	if c.has(ek) and not String(c[ek]).strip_edges().is_empty():
		var r := Expr.eval(String(c[ek]), vars)
		if bool(r["ok"]):
			return float(r["value"])
	return float(c.get(key, fallback))

static func _valid_idx(curve: Curve2D, idx: int) -> bool:
	return idx >= 0 and idx < curve.point_count

## Resuelve iterativamente todas las restricciones CAD de `path`.
## `pinned_idx` es el índice del nodo que el usuario está arrastrando (anclado).
static func solve_path(path: Path2D, pinned_idx: int = -1, doc_vars: Dictionary = {}, iterations: int = 16) -> Dictionary:
	if not is_instance_valid(path) or not (path.curve is Curve2D):
		return {"converged": true, "max_error": 0.0}
	var list := get_constraints(path)
	if list.is_empty():
		return {"converged": true, "max_error": 0.0}
	var curve: Curve2D = path.curve
	var max_err := 0.0
	for _it in clampi(iterations, 1, 64):
		max_err = 0.0
		for raw in list:
			if not (raw is Dictionary):
				continue
			var c: Dictionary = raw
			if not bool(c.get("enabled", true)):
				continue
			var err := _apply_one(curve, c, pinned_idx, doc_vars)
			if err > max_err:
				max_err = err
		if max_err < 0.01:
			break
	if path.has_method("queue_redraw"):
		path.queue_redraw()
	return {"converged": max_err < 0.5, "max_error": max_err}

static func _apply_one(curve: Curve2D, c: Dictionary, pinned: int, vars: Dictionary) -> float:
	var kind := String(c.get("type", ""))
	match kind:
		"seg_horizontal", "horizontal":
			var a := int(c.get("a", -1))
			var b := int(c.get("b", -1))
			if not _valid_idx(curve, a) or not _valid_idx(curve, b):
				return 0.0
			var pa := curve.get_point_position(a)
			var pb := curve.get_point_position(b)
			var err := absf(pa.y - pb.y)
			if a == pinned:
				curve.set_point_position(b, Vector2(pb.x, pa.y))
			elif b == pinned:
				curve.set_point_position(a, Vector2(pa.x, pb.y))
			else:
				var my := (pa.y + pb.y) * 0.5
				curve.set_point_position(a, Vector2(pa.x, my))
				curve.set_point_position(b, Vector2(pb.x, my))
			return err

		"seg_vertical", "vertical":
			var a := int(c.get("a", -1))
			var b := int(c.get("b", -1))
			if not _valid_idx(curve, a) or not _valid_idx(curve, b):
				return 0.0
			var pa := curve.get_point_position(a)
			var pb := curve.get_point_position(b)
			var err := absf(pa.x - pb.x)
			if a == pinned:
				curve.set_point_position(b, Vector2(pa.x, pb.y))
			elif b == pinned:
				curve.set_point_position(a, Vector2(pb.x, pa.y))
			else:
				var mx := (pa.x + pb.x) * 0.5
				curve.set_point_position(a, Vector2(mx, pa.y))
				curve.set_point_position(b, Vector2(mx, pb.y))
			return err

		"seg_length", "pt_distance", "distance":
			var a := int(c.get("a", -1))
			var b := int(c.get("b", -1))
			if not _valid_idx(curve, a) or not _valid_idx(curve, b):
				return 0.0
			var target_d := maxf(1.0, _eval_val(c, "value", 100.0, vars))
			var pa := curve.get_point_position(a)
			var pb := curve.get_point_position(b)
			var diff := pb - pa
			var cur := diff.length()
			var err := absf(cur - target_d)
			if err < 0.001:
				return 0.0
			var dir := diff / cur if cur > 0.0001 else Vector2.RIGHT
			var corr := dir * (target_d - cur)
			if a == pinned:
				curve.set_point_position(b, pb + corr)
			elif b == pinned:
				curve.set_point_position(a, pa - corr)
			else:
				curve.set_point_position(a, pa - corr * 0.5)
				curve.set_point_position(b, pb + corr * 0.5)
			return err

		"seg_parallel", "parallel", "seg_perpendicular", "perpendicular":
			var a1 := int(c.get("a1", -1))
			var b1 := int(c.get("b1", -1))
			var a2 := int(c.get("a2", -1))
			var b2 := int(c.get("b2", -1))
			if not (_valid_idx(curve, a1) and _valid_idx(curve, b1) and _valid_idx(curve, a2) and _valid_idx(curve, b2)):
				return 0.0
			var v1 := curve.get_point_position(b1) - curve.get_point_position(a1)
			var v2 := curve.get_point_position(b2) - curve.get_point_position(a2)
			if v1.length_squared() < 0.0001 or v2.length_squared() < 0.0001:
				return 0.0
			var is_perp := kind.ends_with("perpendicular")
			var target_ang := v1.angle() + (PI * 0.5 if is_perp else 0.0)
			# Elegir la dirección (0° o 180° / +90° o -90°) más cercana al ángulo actual
			if absf(angle_difference(v2.angle(), target_ang + PI)) < absf(angle_difference(v2.angle(), target_ang)):
				target_ang += PI
			var err := absf(angle_difference(v2.angle(), target_ang))
			if err < 0.0005:
				return 0.0
			if b2 == pinned or a2 == pinned:
				# Si el usuario arrastra el 2º segmento, orientamos el 1º hacia él
				var inv_ang := v2.angle() - (PI * 0.5 if is_perp else 0.0)
				if absf(angle_difference(v1.angle(), inv_ang + PI)) < absf(angle_difference(v1.angle(), inv_ang)):
					inv_ang += PI
				var len1 := v1.length()
				curve.set_point_position(b1, curve.get_point_position(a1) + Vector2.from_angle(inv_ang) * len1)
			else:
				var len2 := v2.length()
				curve.set_point_position(b2, curve.get_point_position(a2) + Vector2.from_angle(target_ang) * len2)
			return rad_to_deg(err)

		"seg_equal_length", "equal_length":
			var a1 := int(c.get("a1", -1))
			var b1 := int(c.get("b1", -1))
			var a2 := int(c.get("a2", -1))
			var b2 := int(c.get("b2", -1))
			if not (_valid_idx(curve, a1) and _valid_idx(curve, b1) and _valid_idx(curve, a2) and _valid_idx(curve, b2)):
				return 0.0
			var ratio := maxf(0.01, _eval_val(c, "ratio", 1.0, vars))
			var p1a := curve.get_point_position(a1)
			var p1b := curve.get_point_position(b1)
			var p2a := curve.get_point_position(a2)
			var p2b := curve.get_point_position(b2)
			var l1 := p1a.distance_to(p1b)
			var l2 := p2a.distance_to(p2b)
			var target2 := l1 * ratio
			var err := absf(l2 - target2)
			if err < 0.001:
				return 0.0
			if a2 == pinned or b2 == pinned:
				var d1 := (p1b - p1a).normalized()
				if d1 == Vector2.ZERO: d1 = Vector2.RIGHT
				curve.set_point_position(b1, p1a + d1 * (l2 / ratio))
			else:
				var d2 := (p2b - p2a).normalized()
				if d2 == Vector2.ZERO: d2 = Vector2.RIGHT
				curve.set_point_position(b2, p2a + d2 * target2)
			return err

		"seg_angle", "angle":
			var a := int(c.get("a", -1))
			var b := int(c.get("b", -1))
			var ci := int(c.get("c", -1))
			if not (_valid_idx(curve, a) and _valid_idx(curve, b) and _valid_idx(curve, ci)):
				return 0.0
			var pb := curve.get_point_position(b)
			var v1 := curve.get_point_position(a) - pb
			var v2 := curve.get_point_position(ci) - pb
			if v1.length_squared() < 0.0001 or v2.length_squared() < 0.0001:
				return 0.0
			var deg_v := _eval_val(c, "value", 90.0, vars)
			var want := v1.angle() + deg_to_rad(deg_v)
			var err := absf(angle_difference(v2.angle(), want))
			if err < 0.0005:
				return 0.0
			curve.set_point_position(ci, pb + Vector2.from_angle(want) * v2.length())
			return rad_to_deg(err)

		"pt_tangent", "tangent":
			var idx := int(c.get("idx", c.get("a", -1)))
			if not _valid_idx(curve, idx):
				return 0.0
			var hi := curve.get_point_in(idx)
			var ho := curve.get_point_out(idx)
			if hi.length_squared() < 0.01 and ho.length_squared() < 0.01:
				# Crear tiradores tangentes automáticos según los nodos vecinos
				var prev_i := (idx - 1 + curve.point_count) % curve.point_count
				var next_i := (idx + 1) % curve.point_count
				var chord := curve.get_point_position(next_i) - curve.get_point_position(prev_i)
				if chord.length() > 1.0:
					var dir_t := chord.normalized() * (chord.length() * 0.18)
					curve.set_point_in(idx, -dir_t)
					curve.set_point_out(idx, dir_t)
					return 1.0
				return 0.0
			var dir_o := ho.normalized() if ho.length_squared() >= hi.length_squared() else (-hi).normalized()
			var want_in := -dir_o * hi.length()
			var want_out := dir_o * ho.length()
			var err := hi.distance_to(want_in) + ho.distance_to(want_out)
			curve.set_point_in(idx, want_in)
			curve.set_point_out(idx, want_out)
			return err

		"pt_symmetry", "symmetry":
			var a := int(c.get("a", -1))
			var b := int(c.get("b", -1))
			if not _valid_idx(curve, a) or not _valid_idx(curve, b):
				return 0.0
			var axis := String(c.get("axis", "vertical"))
			var ap := _eval_val(c, "axis_pos", 0.0, vars)
			var pa := curve.get_point_position(a)
			var pb := curve.get_point_position(b)
			if axis == "vertical":
				var mb := Vector2(2.0 * ap - pa.x, pa.y)
				var err := pb.distance_to(mb)
				if b == pinned:
					curve.set_point_position(a, Vector2(2.0 * ap - pb.x, pb.y))
					curve.set_point_in(a, Vector2(-curve.get_point_out(b).x, curve.get_point_out(b).y))
					curve.set_point_out(a, Vector2(-curve.get_point_in(b).x, curve.get_point_in(b).y))
				else:
					curve.set_point_position(b, mb)
					curve.set_point_in(b, Vector2(-curve.get_point_out(a).x, curve.get_point_out(a).y))
					curve.set_point_out(b, Vector2(-curve.get_point_in(a).x, curve.get_point_in(a).y))
				return err
			else:
				var mb2 := Vector2(pa.x, 2.0 * ap - pa.y)
				var err2 := pb.distance_to(mb2)
				if b == pinned:
					curve.set_point_position(a, Vector2(pb.x, 2.0 * ap - pb.y))
				else:
					curve.set_point_position(b, mb2)
				return err2
	return 0.0

## Detecta automáticamente restricciones geométricas casi satisfechas en un trazado Bézier.
static func detect_suggestions(path: Path2D, tolerance_px: float = 5.0) -> Array:
	var out: Array = []
	if not is_instance_valid(path) or not (path.curve is Curve2D):
		return out
	var curve: Curve2D = path.curve
	var n := curve.point_count
	if n < 2:
		return out
	var is_closed := bool(path.get("closed")) if "closed" in path else false
	var seg_count := n if is_closed else n - 1
	var segs: Array = []
	for i in seg_count:
		var j := (i + 1) % n
		var pa := curve.get_point_position(i)
		var pb := curve.get_point_position(j)
		var v := pb - pa
		var ln := v.length()
		if ln < 2.0:
			continue
		segs.append([i, j, v, ln])
		if absf(pa.y - pb.y) <= tolerance_px:
			out.append({"type": "seg_horizontal", "a": i, "b": j})
		elif absf(pa.x - pb.x) <= tolerance_px:
			out.append({"type": "seg_vertical", "a": i, "b": j})
	for si in segs.size():
		for sj in range(si + 1, segs.size()):
			var s1: Array = segs[si]
			var s2: Array = segs[sj]
			var v1: Vector2 = s1[2]
			var v2: Vector2 = s2[2]
			var l1: float = s1[3]
			var l2: float = s2[3]
			if absf(l1 - l2) <= tolerance_px:
				out.append({"type": "seg_equal_length", "a1": s1[0], "b1": s1[1], "a2": s2[0], "b2": s2[1], "ratio": 1.0})
			var da := absf(angle_difference(v1.angle(), v2.angle()))
			if da <= deg_to_rad(3.5) or absf(da - PI) <= deg_to_rad(3.5):
				out.append({"type": "seg_parallel", "a1": s1[0], "b1": s1[1], "a2": s2[0], "b2": s2[1]})
			elif absf(da - PI * 0.5) <= deg_to_rad(3.5):
				out.append({"type": "seg_perpendicular", "a1": s1[0], "b1": s1[1], "a2": s2[0], "b2": s2[1]})
	return out

## Dibuja cotas y badges CAD directamente sobre los segmentos del trazado Bézier en edición.
static func draw_overlay(c: Node2D, path: Path2D, zoom: float) -> void:
	if not is_instance_valid(c) or not is_instance_valid(path) or not (path.curve is Curve2D):
		return
	if not has_constraints(path):
		return
	var curve: Curve2D = path.curve
	var z := maxf(zoom, 0.0002)
	var lw := 1.25 / z
	var font := ThemeDB.fallback_font
	var fs := maxi(9, int(round(10.0 / z)))
	for raw in get_constraints(path):
		if not (raw is Dictionary) or not bool((raw as Dictionary).get("enabled", true)):
			continue
		var item: Dictionary = raw
		var t := String(item.get("type", ""))
		var p1 := Vector2.ZERO
		var p2 := Vector2.ZERO
		var lbl := ""
		var has_seg := false
		if t in ["seg_horizontal", "horizontal", "seg_vertical", "vertical", "seg_length", "pt_distance", "distance", "pt_symmetry", "symmetry"]:
			var a := int(item.get("a", -1))
			var b := int(item.get("b", -1))
			if _valid_idx(curve, a) and _valid_idx(curve, b):
				p1 = c.to_local(path.to_global(curve.get_point_position(a)))
				p2 = c.to_local(path.to_global(curve.get_point_position(b)))
				has_seg = true
				match t:
					"seg_horizontal", "horizontal": lbl = "―"
					"seg_vertical", "vertical": lbl = "│"
					"pt_symmetry", "symmetry": lbl = "⇄"
					_: lbl = "%.0f px" % float(item.get("value", curve.get_point_position(a).distance_to(curve.get_point_position(b))))
		elif t in ["seg_parallel", "parallel", "seg_perpendicular", "perpendicular", "seg_equal_length", "equal_length"]:
			var a2 := int(item.get("a2", -1))
			var b2 := int(item.get("b2", -1))
			if _valid_idx(curve, a2) and _valid_idx(curve, b2):
				p1 = c.to_local(path.to_global(curve.get_point_position(a2)))
				p2 = c.to_local(path.to_global(curve.get_point_position(b2)))
				has_seg = true
				lbl = "⊥" if t.ends_with("perpendicular") else ("∥" if t.ends_with("parallel") else "=")
		elif t in ["pt_tangent", "tangent"]:
			var idx := int(item.get("idx", item.get("a", -1)))
			if _valid_idx(curve, idx):
				p1 = c.to_local(path.to_global(curve.get_point_position(idx)))
				p2 = p1
				has_seg = true
				lbl = "◎"
		if not has_seg:
			continue
		if p1.distance_squared_to(p2) > 1.0:
			c.draw_dashed_line(p1, p2, COL_DIM, lw, 5.0 / z, true)
		var mid := (p1 + p2) * 0.5
		var tsz := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		var pad := Vector2(6.0 / z, 3.0 / z)
		var pill := Rect2(mid - tsz * 0.5 - pad, tsz + pad * 2.0)
		c.draw_rect(pill, COL_BG, true)
		c.draw_rect(pill, COL_DIM, false, lw)
		c.draw_string(font, Vector2(pill.position.x + pad.x, pill.position.y + pill.size.y - pad.y - 1.0 / z), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_TXT)
