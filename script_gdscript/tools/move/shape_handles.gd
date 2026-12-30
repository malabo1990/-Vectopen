# =============================================================================
# RUTA: res://script_gdscript/tools/move/shape_handles.gd
# UI PARAMÉTRICA EN LIENZO DE ALTO RENDIMIENTO para figuras:
#   · VectorPolygon (regular): ● radio de esquina · ◆ lados
#   · VectorPolygon (gota):    ◆ curvatura de la gota
#   · VectorStar:              ◆ radio interior · ◆ puntas · ● redondeo exterior · ● redondeo interior (valles)
#   · VectorCircle:            ● hueco de anillo (Donut) · inicio (verde) / fin (rojo) / girar (azul)
#   (VectorRectangle queda fuera: ya tiene sus propios tiradores de esquina.)
# Rendimiento ultra alto:
#   · Cero asignaciones de StyleBox por frame (caché reutilizable).
#   · Cero llamadas a InspectorCore durante el arrastre (solo al soltar).
#   · Dirty-check estricto: solo recalcula geometría y redibuja si cambia el valor.
#   · Caja calculada en O(1) sin pedir get_effect_points().
# =============================================================================
extends RefCounted

const Badge = preload("res://script_gdscript/tools/move/guide_badge.gd")

const GRAB_PX := 9.0
const COLOR_HANDLE := Color(0.95, 0.38, 0.14, 1.0)
const COLOR_INNER_CORNER := Color(0.16, 0.58, 0.96, 1.0)  # azul vivo para distinguir valles/hueco del exterior
const COLOR_BULGE := Color(0.96, 0.62, 0.04, 1.0)         # ámbar CAD para curvatura de arista (Bulge)
const COLOR_LAME := Color(0.02, 0.71, 0.83, 1.0)          # cian CAD para Superelipse (Lamé)

var shape: Node2D = null
var hover := ""
var hover_chip := ""
var drag := ""
var _before := {}
var _drag_start_gm := Vector2.ZERO
var _drag_start_val := 0.0
var _hud_text := ""
var _chip_rects: Array = []   # [[Rect2 pantalla, id_accion]]
var _pill_sb: StyleBoxFlat = null

static func target(sel: Array) -> Node2D:
	if sel.size() != 1 or not is_instance_valid(sel[0]):
		return null
	var n = sel[0]
	if n is VectorPolygon or n is VectorStar or n is VectorCircle:
		return n
	return null

func _is_drop() -> bool:
	return is_instance_valid(shape) and shape is VectorPolygon and String(shape.get_meta("shape_kind", "")) == "drop"

func _is_custom() -> bool:
	return is_instance_valid(shape) and shape is VectorPolygon and String(shape.get_meta("shape_kind", "")).begins_with("custom_")

func _to_global(local_pt: Vector2) -> Vector2:
	return shape.to_global(local_pt)

func _to_local(global_pt: Vector2) -> Vector2:
	return shape.to_local(global_pt)

func _notify_inspector() -> void:
	var ml := Engine.get_main_loop() as SceneTree
	if ml == null:
		return
	var ic: Node = ml.root.get_node_or_null("InspectorCore")
	if ic and ic.has_method("current_props") and ic.has_signal("changed"):
		ic.changed.emit(ic.current_props())

## Posiciones GLOBALES de los tiradores paramétricos de la figura activa (O(1)).
func points() -> Dictionary:
	var out := {}
	if not is_instance_valid(shape):
		return out
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if _is_drop():
			var r := float(s.get_meta("drop_radius", 50.0))
			var rot := float(s.get_meta("drop_rotation", 0.0))
			var curv := clampf(float(s.get_meta("drop_curvature", 0.5)), 0.0, 1.0)
			var qx := lerpf(0.22, 0.85, curv) * r
			out["drop_curve"] = _to_global(Vector2(qx, -1.15 * r).rotated(rot))
		elif _is_custom():
			# Formas personalizadas (corazón, escudo, nube…): tirador de redondeo arriba
			var inset := clampf(s.corner_radius + 10.0, 10.0, 42.0)
			out["corner"] = _to_global(Vector2(0.0, -56.0 + inset))
		else:
			var top_v := Vector2(0.0, -s.radius)
			if s.is_regular:
				var off := deg_to_rad(s.poly_angle) - PI / 2.0
				top_v = Vector2(cos(off) * s.radius * s.poly_aspect, sin(off) * s.radius)
				out["sides"] = _to_global(Vector2(s.radius * s.poly_aspect * 0.72, -s.radius * 0.25))
			elif not s.base_vertices.is_empty():
				top_v = s.base_vertices[0]
			elif not s.vertices.is_empty():
				top_v = s.vertices[0]
			var dir_in := -top_v.normalized() if top_v.length() > 1.0 else Vector2.DOWN
			var inset := clampf(s.corner_radius + 12.0, 12.0, maxf(14.0, top_v.length() * 0.65))
			out["corner"] = _to_global(top_v + dir_in * inset)
	elif shape is VectorStar:
		var st := shape as VectorStar
		var half := st.size * 0.5
		var n_pts := maxi(3, st.points_count)
		var step_a := TAU / float(n_pts * 2)
		var off := deg_to_rad(st.star_angle) - PI / 2.0
		# 1) Radio interior (primer valle)
		var a_in1 := step_a + off + deg_to_rad(st.twist)
		var p_val1 := Vector2(cos(a_in1) * half.x * st.inner_radius_ratio, sin(a_in1) * half.y * st.inner_radius_ratio)
		out["inner"] = _to_global(p_val1)
		# 2) Redondeo picos EXTERIORES (punta superior)
		var a_tip := off + deg_to_rad(st.radial_twist)
		var tip := Vector2(cos(a_tip) * half.x, sin(a_tip) * half.y)
		var dir_in := -tip.normalized() if tip.length() > 1.0 else Vector2.DOWN
		var inset_out := clampf(st.corner_radius + 12.0, 12.0, maxf(14.0, tip.length() * 0.48))
		out["corner"] = _to_global(tip + dir_in * inset_out)
		# 3) Redondeo picos INTERIORES / valles (valle izquierdo-superior para no chocar con 'inner')
		var a_in2 := -step_a + off + deg_to_rad(st.twist)
		var valley := Vector2(cos(a_in2) * half.x * st.inner_radius_ratio, sin(a_in2) * half.y * st.inner_radius_ratio)
		var dir_out := valley.normalized() if valley.length() > 1.0 else Vector2.UP
		var cur_in_r := st.corner_radius if st.inner_corner_radius < 0.0 else st.inner_corner_radius
		var inset_in := clampf(cur_in_r + 10.0, 10.0, maxf(12.0, minf(half.x, half.y) * 0.35))
		out["inner_corner"] = _to_global(valley + dir_out * inset_in)
		# 4) Curvatura de arista (Bulge) en el punto medio del primer segmento punta->valle
		var mid_edge := (tip + p_val1) * 0.5
		var edge_d := p_val1 - tip
		var edge_l := edge_d.length()
		if edge_l > 4.0:
			var edge_n := Vector2(edge_d.y / edge_l, -edge_d.x / edge_l)
			out["bulge"] = _to_global(mid_edge + edge_n * (edge_l * 0.375 * (st.bulge * 0.01)))
		# 5) Número de puntas
		out["points"] = _to_global(Vector2(half.x * 0.78, -half.y * 0.35))
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		var half := ci.size * 0.5
		# Tirador Superelipse (Lamé) en la diagonal superior derecha (-45°), pegado a la curva real
		out["lame"] = _to_global(ci.eval_point(-PI * 0.25, half))
		if ci.shape_mode == "whole":
			out["ring_hole"] = _to_global(Vector2(0.0, -minf(half.y * 0.25, 18.0)))
		elif ci.shape_mode == "donut":
			out["ring_hole"] = _to_global(Vector2(0.0, -half.y * ci.inner_radius_ratio))
		out.merge(_arc_points(ci, half))
	return out

const ARC_AT := 0.84   # a qué parte del radio van los tiradores de ángulo
const ARC_R := 8.0

func _is_full(ci: VectorCircle) -> bool:
	return ci.shape_mode == "whole" or is_equal_approx(VectorCircle.arc_span(ci.start_angle_deg, ci.end_angle_deg), TAU)

func _zoom_px() -> float:
	var vp := shape.get_viewport()
	return maxf(vp.get_canvas_transform().get_scale().x, 0.0002) if vp else 1.0

## Inicio, final y (entre los dos) girar. Cerca uno de otro se apartan un poco.
func _arc_points(ci: VectorCircle, half: Vector2) -> Dictionary:
	var a0 := deg_to_rad(ci.start_angle_deg)
	if _is_full(ci):
		return {"arc_end": _to_global(ci.eval_point(a0 if ci.shape_mode != "whole" else 0.0, half) * ARC_AT)}
	var span := VectorCircle.arc_span(ci.start_angle_deg, ci.end_angle_deg)
	var p0 := _to_global(ci.eval_point(a0, half) * ARC_AT)
	var p1 := _to_global(ci.eval_point(a0 + span, half) * ARC_AT)
	var z := _zoom_px()
	var off := Badge.spread(p0.distance_to(p1) * z, ARC_R) / z
	if off > 0.0:
		var sg := 1.0 if span > PI else -1.0
		p0 += _arc_dir(a0, half) * off * sg
		p1 -= _arc_dir(a0 + span, half) * off * sg
	var out := {"arc_start": p0, "arc_end": p1}
	if span > deg_to_rad(24.0):
		out["arc_spin"] = _to_global(ci.eval_point(a0 + span * 0.5, half) * ARC_AT)
	return out

## Hacia dónde crece el ángulo en `a` (global).
func _arc_dir(a: float, half: Vector2) -> Vector2:
	return shape.get_global_transform().basis_xform(Vector2(-sin(a) * half.x, cos(a) * half.y)).normalized()

## Ángulo de la figura (grados) bajo un punto suyo. En una elipse NO es el del
## ratón al centro: el tirador se separaba de él hasta 19°.
func _arc_angle(ci: VectorCircle, loc: Vector2) -> float:
	var half := ci.size * 0.5
	if not ci.has_parametric_deform():
		return rad_to_deg(atan2(loc.y / maxf(half.y, 0.001), loc.x / maxf(half.x, 0.001)))
	var best := INF
	var out := 0.0
	for i in 720:
		var d := absf(angle_difference(ci.eval_point(deg_to_rad(i * 0.5), half).angle(), loc.angle()))
		if d < best:
			best = d
			out = i * 0.5
	return out

var _arc_last := 0.0    # ángulo del ratón, seguido sin saltar de 360 a 0
var _arc_move := 0.0    # lo girado desde que se agarró
var _arc_way := 0       # desde la vuelta entera: 1 abre hacia delante, -1 hacia atrás

func _drag_arc(ci: VectorCircle, loc: Vector2) -> bool:
	var now := _arc_angle(ci, loc)
	_arc_move += wrapf(now - _arc_last, -180.0, 180.0)
	_arc_last = now
	var a := float(_before["start_angle_deg"])
	var full: bool = _before["shape_mode"] == "whole" or is_equal_approx(VectorCircle.arc_span(a, float(_before["end_angle_deg"])), TAU)
	if _before["shape_mode"] == "whole":
		a = 0.0
	var span := 360.0 if full else rad_to_deg(VectorCircle.arc_span(a, float(_before["end_angle_deg"])))
	var snap := func(v: float) -> float: return roundf(v / 15.0) * 15.0 if Input.is_key_pressed(KEY_SHIFT) else roundf(v)
	# Inicio y final no se cruzan: antes, al pasar uno sobre el otro, el sector
	# saltaba de casi nada a la vuelta entera.
	if drag == "arc_spin":
		a = snap.call(a + _arc_move)
	elif drag == "arc_start":
		var e := a + span
		a = clampf(snap.call(a + _arc_move), e - 360.0, e - 1.0)
		span = e - a
	else:
		if full:
			if _arc_way == 0 and absf(_arc_move) >= 2.0:
				_arc_way = 1 if _arc_move > 0.0 else -1
			if _arc_way == 0:
				return false
			span = 0.0 if _arc_way > 0 else 360.0
		span = clampf(snap.call(a + span + _arc_move) - a, 1.0, 360.0)
	var mode := ci.shape_mode
	if _before["shape_mode"] == "whole":
		mode = "whole" if span >= 359.99 else "pie"
	var na := fposmod(a, 360.0)
	var nb := fposmod(a + span, 360.0)
	if span >= 359.99:
		na = 0.0
		nb = 360.0
	elif nb < 0.01:
		nb = 360.0
	if mode == ci.shape_mode and is_equal_approx(na, ci.start_angle_deg) and is_equal_approx(nb, ci.end_angle_deg):
		return false
	ci.shape_mode = mode
	ci.start_angle_deg = na
	ci.end_angle_deg = nb
	_hud_text = _label_for(drag)
	return true

func hit(gm: Vector2, zoom: float) -> String:
	var tol_sq := pow(GRAB_PX / maxf(zoom, 0.0001), 2.0)
	var arc_sq := pow((ARC_R + 4.0) / maxf(zoom, 0.0001), 2.0)
	var best := ""
	var best_d := INF
	var pts := points()
	for key in pts:
		var d := gm.distance_squared_to(pts[key])
		if d <= (arc_sq if String(key).begins_with("arc_") else tol_sq) and d < best_d:   # el más cercano
			best_d = d
			best = key
	return best

func hit_chip(screen_pt: Vector2) -> String:
	for entry in _chip_rects:
		if (entry[0] as Rect2).has_point(screen_pt):
			return String(entry[1])
	return ""

func _label_for(key: String) -> String:
	if not is_instance_valid(shape):
		return ""
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if key == "drop_curve": return tr("Curvatura: %d%%") % int(roundf(float(s.get_meta("drop_curvature", 0.5)) * 100.0))
		if key == "sides": return tr("Lados: %d (arrastra ↑↓)") % s.sides
		if key == "corner": return tr("Radio: %d px") % int(roundf(s.corner_radius))
	elif shape is VectorStar:
		var st := shape as VectorStar
		if key == "inner": return tr("Interior: %d%% (Alt: torsión %d°)") % [int(roundf(st.inner_radius_ratio * 100.0)), int(roundf(st.twist))]
		if key == "points": return tr("Puntas: %d (arrastra ↑↓)") % st.points_count
		if key == "corner": return tr("Curva picos ext.: %d px") % int(roundf(st.corner_radius))
		if key == "bulge": return tr("Curvatura arista: %d%%") % int(roundf(st.bulge))
		if key == "inner_corner":
			var ir := st.corner_radius if st.inner_corner_radius < 0.0 else st.inner_corner_radius
			return tr("Curva picos int.: %d px") % int(roundf(ir))
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		if key == "lame": return tr("Superelipse Lamé: %.2f") % ci.lame_exp
		if key == "ring_hole":
			return tr("Hueco anillo: %d%%") % int(roundf(ci.inner_radius_ratio * 100.0)) if ci.shape_mode == "donut" else tr("Arrastra para abrir hueco de anillo")
		if ci.shape_mode == "whole": return tr("Arrastra para crear sector/arco")
		if key == "arc_start": return tr("Inicio: %d°") % int(roundf(ci.start_angle_deg))
		var span_txt := " · %d°" % int(roundf(rad_to_deg(VectorCircle.arc_span(ci.start_angle_deg, ci.end_angle_deg))))
		if key == "arc_end": return tr("Fin: %d°") % int(roundf(ci.end_angle_deg)) + span_txt
		if key == "arc_spin": return tr("Girar: %d°") % int(roundf(ci.start_angle_deg)) + span_txt
	return ""

func begin(key: String, gm: Vector2) -> void:
	drag = key
	_drag_start_gm = gm
	_hud_text = _label_for(key)
	_before = {}
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if _is_drop():
			_before = {"drop_curvature": float(s.get_meta("drop_curvature", 0.5))}
			_drag_start_val = float(_before["drop_curvature"])
		else:
			_before = {"corner_radius": s.corner_radius, "sides": s.sides}
			_drag_start_val = float(s.sides) if key == "sides" else float(s.corner_radius)
	elif shape is VectorStar:
		var st := shape as VectorStar
		_before = {
			"inner_radius_ratio": st.inner_radius_ratio,
			"points_count": st.points_count,
			"corner_radius": st.corner_radius,
			"inner_corner_radius": st.inner_corner_radius,
			"bulge": st.bulge,
			"twist": st.twist,
		}
		if key == "points": _drag_start_val = float(st.points_count)
		elif key == "inner": _drag_start_val = st.inner_radius_ratio
		elif key == "bulge": _drag_start_val = st.bulge
		elif key == "inner_corner": _drag_start_val = st.corner_radius if st.inner_corner_radius < 0.0 else st.inner_corner_radius
		else: _drag_start_val = st.corner_radius
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		_before = {
			"shape_mode": ci.shape_mode,
			"inner_radius_ratio": ci.inner_radius_ratio,
			"start_angle_deg": ci.start_angle_deg,
			"end_angle_deg": ci.end_angle_deg,
			"lame_exp": ci.lame_exp,
		}
		_arc_last = _arc_angle(ci, _to_local(gm))
		_arc_move = 0.0
		_arc_way = 0
		if key == "ring_hole": _drag_start_val = ci.inner_radius_ratio
		elif key == "lame": _drag_start_val = ci.lame_exp
		elif key == "arc_start": _drag_start_val = ci.start_angle_deg
		else: _drag_start_val = ci.end_angle_deg

## Devuelve true SOLO si algún parámetro cambió realmente (evita redibujos inútiles).
func update(gm: Vector2) -> bool:
	if drag == "" or not is_instance_valid(shape):
		return false
	var loc := _to_local(gm)
	var changed := false
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if drag == "drop_curve" and _is_drop():
			var r := maxf(1.0, float(s.get_meta("drop_radius", 50.0)))
			var rot := float(s.get_meta("drop_rotation", 0.0))
			var unrot := loc.rotated(-rot)
			var nc := snappedf(clampf((absf(unrot.x) / r - 0.22) / 0.63, 0.0, 1.0), 0.01)
			var cur_c := float(s.get_meta("drop_curvature", 0.5))
			if absf(nc - cur_c) >= 0.01:
				s.set_meta("drop_curvature", nc)
				s.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(r, rot, nc)))
				s.queue_redraw()
				_hud_text = "Curvatura: %d%%" % int(roundf(nc * 100.0))
				changed = true
		elif drag == "corner":
			var base_r := 56.0 if _is_custom() else s.radius
			var max_r := maxf(1.0, base_r * 0.65)
			var nv := roundf(clampf(base_r - loc.length() - 10.0, 0.0, max_r))
			if absf(nv - s.corner_radius) >= 0.5:
				s.corner_radius = nv
				_hud_text = "Radio: %d px" % int(nv)
				changed = true
		elif drag == "sides":
			var dy := (_drag_start_gm.y - gm.y) / 14.0
			var ns := clampi(int(roundf(_drag_start_val + dy)), 3, 24)
			if ns != s.sides:
				s.sides = ns
				_hud_text = "Lados: %d" % ns
				changed = true
	elif shape is VectorStar:
		var st := shape as VectorStar
		var half := st.size * 0.5
		var min_h := minf(half.x, half.y)
		if drag == "inner":
			var norm_r := clampf(Vector2(loc.x / maxf(half.x, 1.0), loc.y / maxf(half.y, 1.0)).length(), 0.08, 0.92)
			if absf(norm_r - st.inner_radius_ratio) >= 0.004:
				st.inner_radius_ratio = norm_r
				_hud_text = "Interior: %d%%" % int(roundf(norm_r * 100.0))
				changed = true
			if Input.is_key_pressed(KEY_ALT):
				var step_a := TAU / float(maxi(3, st.points_count) * 2)
				var base_a := step_a + deg_to_rad(st.star_angle) - PI * 0.5
				var tw := clampf(roundf(rad_to_deg(wrapf(loc.angle() - base_a, -PI, PI))), -180.0, 180.0)
				if absf(tw - st.twist) >= 0.5:
					st.twist = tw
					_hud_text = TranslationServer.translate("Interior: %d%% · Torsión: %d°") % [int(roundf(st.inner_radius_ratio * 100.0)), int(tw)]
					changed = true
		elif drag == "bulge":
			var step_a := TAU / float(maxi(3, st.points_count) * 2)
			var off := deg_to_rad(st.star_angle) - PI * 0.5
			var a_tip := off + deg_to_rad(st.radial_twist)
			var a_in1 := step_a + off + deg_to_rad(st.twist)
			var tip := Vector2(cos(a_tip) * half.x, sin(a_tip) * half.y)
			var p_val1 := Vector2(cos(a_in1) * half.x * st.inner_radius_ratio, sin(a_in1) * half.y * st.inner_radius_ratio)
			var mid_edge := (tip + p_val1) * 0.5
			var edge_d := p_val1 - tip
			var edge_l := maxf(edge_d.length(), 4.0)
			var edge_n := Vector2(edge_d.y / edge_l, -edge_d.x / edge_l)
			var proj := (loc - mid_edge).dot(edge_n)
			var nb := roundf(clampf((proj / (edge_l * 0.375)) * 100.0, -100.0, 100.0))
			if absf(nb - st.bulge) >= 0.5:
				st.bulge = nb
				_hud_text = "Curvatura arista: %d%%" % int(nb)
				changed = true
		elif drag == "points":
			var dy := (_drag_start_gm.y - gm.y) / 14.0
			var np := clampi(int(roundf(_drag_start_val + dy)), 3, 24)
			if np != st.points_count:
				st.points_count = np
				_hud_text = "Puntas: %d" % np
				changed = true
		elif drag == "corner":
			var max_r := maxf(1.0, min_h * 0.45)
			var nv := roundf(clampf(min_h - loc.length() - 10.0, 0.0, max_r))
			if absf(nv - st.corner_radius) >= 0.5:
				st.corner_radius = nv
				_hud_text = "Picos ext.: %d px" % int(nv)
				changed = true
		elif drag == "inner_corner":
			var valley_r := min_h * st.inner_radius_ratio
			var max_r := maxf(1.0, min_h * 0.45)
			var nv := roundf(clampf(loc.length() - valley_r - 8.0, 0.0, max_r))
			var cur_ir := st.corner_radius if st.inner_corner_radius < 0.0 else st.inner_corner_radius
			if absf(nv - cur_ir) >= 0.5 or st.inner_corner_radius < 0.0:
				st.inner_corner_radius = nv
				_hud_text = "Picos int.: %d px" % int(nv)
				changed = true
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		var half := ci.size * 0.5
		if drag == "lame":
			var nx := absf(loc.x) / maxf(half.x, 1.0)
			var ny := absf(loc.y) / maxf(half.y, 1.0)
			var d_norm := clampf(Vector2(nx, ny).length() / 1.41421356, 0.10, 0.96)
			var nl := snappedf(clampf(log(0.5) / log(d_norm), 0.2, 10.0), 0.05)
			if absf(nl - ci.lame_exp) >= 0.04:
				ci.lame_exp = nl
				_hud_text = TranslationServer.translate("Superelipse Lamé: %.2f") % nl
				changed = true
		elif drag == "ring_hole":
			var norm_r := snappedf(clampf(Vector2(loc.x / maxf(half.x, 1.0), loc.y / maxf(half.y, 1.0)).length(), 0.05, 0.94), 0.01)
			if ci.shape_mode != "donut":
				ci.shape_mode = "donut"
				ci.start_angle_deg = 0.0
				ci.end_angle_deg = 360.0
				changed = true
			if absf(norm_r - ci.inner_radius_ratio) >= 0.01:
				ci.inner_radius_ratio = norm_r
				_hud_text = "Hueco anillo: %d%%" % int(roundf(norm_r * 100.0))
				changed = true
		else:
			changed = _drag_arc(ci, loc)
	return changed

func finish() -> void:
	if drag == "" or not is_instance_valid(shape):
		drag = ""
		_hud_text = ""
		return
	var target_shape := shape
	var before := _before.duplicate()
	var after := {}
	if _is_drop():
		after = {"drop_curvature": float(target_shape.get_meta("drop_curvature", 0.5))}
	else:
		for k in _before:
			if k in target_shape:
				after[k] = target_shape.get(k)
	drag = ""
	_hud_text = ""
	_notify_inspector()
	if var_to_str(after) == var_to_str(before):
		return
	if _is_drop():
		var r := float(target_shape.get_meta("drop_radius", 50.0))
		var rot := float(target_shape.get_meta("drop_rotation", 0.0))
		var hm: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("HistoryManager")
		if hm:
			var c_after := float(after["drop_curvature"])
			var c_before := float(before["drop_curvature"])
			hm.register_action("Gota · curvatura")
			hm.add_do(func() -> void:
				if is_instance_valid(target_shape):
					target_shape.set_meta("drop_curvature", c_after)
					target_shape.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(r, rot, c_after)))
					target_shape.queue_redraw()
					_notify_inspector())
			hm.add_undo(func() -> void:
				if is_instance_valid(target_shape):
					target_shape.set_meta("drop_curvature", c_before)
					target_shape.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(r, rot, c_before)))
					target_shape.queue_redraw()
					_notify_inspector())
			hm.commit()
	else:
		_commit_undo("Forma · ajuste paramétrico", target_shape, before, after)

func _commit_undo(action_name: String, target_shape: Node2D, before: Dictionary, after: Dictionary) -> void:
	var ml := Engine.get_main_loop() as SceneTree
	var hm: Node = ml.root.get_node_or_null("HistoryManager") if ml else null
	if hm:
		hm.register_action(action_name)
		hm.add_do(func() -> void:
			if is_instance_valid(target_shape):
				for k2 in after: target_shape.set(k2, after[k2])
				target_shape.queue_redraw()
				_notify_inspector())
		hm.add_undo(func() -> void:
			if is_instance_valid(target_shape):
				for k2 in before: target_shape.set(k2, before[k2])
				target_shape.queue_redraw()
				_notify_inspector())
		hm.commit()

func trigger_chip(chip_id: String, host: Node) -> bool:
	if not is_instance_valid(shape) or chip_id == "":
		return false
	if chip_id == "to_bezier":
		ContextMenuActions.execute("to_bezier", host)
		return true
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if chip_id == "drop_cycle" and _is_drop():
			var cur := float(s.get_meta("drop_curvature", 0.5))
			var presets := [0.0, 0.30, 0.50, 0.85]
			var next_c := 0.0
			for p in presets:
				if p > cur + 0.04:
					next_c = p
					break
			var r := float(s.get_meta("drop_radius", 50.0))
			var rot := float(s.get_meta("drop_rotation", 0.0))
			s.set_meta("drop_curvature", next_c)
			s.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(r, rot, next_c)))
			s.queue_redraw()
			_notify_inspector()
			return true
		if chip_id == "sides_minus" or chip_id == "sides_plus":
			var before := {"sides": s.sides}
			s.sides = clampi(s.sides + (-1 if chip_id == "sides_minus" else 1), 3, 24)
			_commit_undo("Polígono · lados", s, before, {"sides": s.sides})
			_notify_inspector()
			return true
		if chip_id == "corner_toggle":
			var before := {"corner_radius": s.corner_radius}
			s.corner_radius = 0.0 if s.corner_radius > 0.5 else roundf(minf(20.0, maxf(40.0, s.radius) * 0.22))
			_commit_undo("Polígono · redondeo", s, before, {"corner_radius": s.corner_radius})
			_notify_inspector()
			return true
	elif shape is VectorStar:
		var st := shape as VectorStar
		if chip_id == "points_minus" or chip_id == "points_plus":
			var before := {"points_count": st.points_count}
			st.points_count = clampi(st.points_count + (-1 if chip_id == "points_minus" else 1), 3, 24)
			_commit_undo("Estrella · puntas", st, before, {"points_count": st.points_count})
			_notify_inspector()
			return true
		if chip_id == "bulge_cycle":
			var before := {"bulge": st.bulge}
			var presets := [-35.0, 0.0, 35.0, 65.0]
			var next_b := -35.0
			for p in presets:
				if p > st.bulge + 2.0:
					next_b = p
					break
			st.bulge = next_b
			_commit_undo("Estrella · curvatura arista", st, before, {"bulge": st.bulge})
			_notify_inspector()
			return true
		if chip_id == "inner_cycle":
			var before := {"inner_radius_ratio": st.inner_radius_ratio}
			var presets := [0.25, 0.382, 0.55, 0.72]
			var next_r := 0.25
			for p in presets:
				if p > st.inner_radius_ratio + 0.04:
					next_r = p
					break
			st.inner_radius_ratio = next_r
			_commit_undo("Estrella · radio interior", st, before, {"inner_radius_ratio": st.inner_radius_ratio})
			_notify_inspector()
			return true
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		if chip_id == "circle_mode":
			var modes := ["whole", "donut", "pie", "arc", "chord"]
			var cur_i := modes.find(ci.shape_mode)
			var before := {"shape_mode": ci.shape_mode, "start_angle_deg": ci.start_angle_deg, "end_angle_deg": ci.end_angle_deg, "inner_radius_ratio": ci.inner_radius_ratio}
			ci.shape_mode = modes[(cur_i + 1) % modes.size()]
			if ci.shape_mode == "donut":
				ci.start_angle_deg = 0.0
				ci.end_angle_deg = 360.0
			elif ci.shape_mode != "whole" and absf(ci.end_angle_deg - ci.start_angle_deg) < 1.0:
				ci.start_angle_deg = 0.0
				ci.end_angle_deg = 270.0
			_commit_undo("Círculo · modo", ci, before, {"shape_mode": ci.shape_mode, "start_angle_deg": ci.start_angle_deg, "end_angle_deg": ci.end_angle_deg, "inner_radius_ratio": ci.inner_radius_ratio})
			_notify_inspector()
			return true
		if chip_id == "lame_cycle":
			var before := {"lame_exp": ci.lame_exp}
			var presets := [0.55, 1.0, 2.0, 4.0]
			var next_l := 0.55
			for p in presets:
				if p > ci.lame_exp + 0.15:
					next_l = p
					break
			ci.lame_exp = next_l
			_commit_undo("Círculo · superelipse Lamé", ci, before, {"lame_exp": ci.lame_exp})
			_notify_inspector()
			return true
		if chip_id == "ring_cycle":
			var before := {"shape_mode": ci.shape_mode, "inner_radius_ratio": ci.inner_radius_ratio}
			ci.shape_mode = "donut"
			var presets := [0.25, 0.50, 0.70, 0.85]
			var next_r := 0.25
			for p in presets:
				if p > ci.inner_radius_ratio + 0.04:
					next_r = p
					break
			ci.inner_radius_ratio = next_r
			_commit_undo("Círculo · hueco de anillo", ci, before, {"shape_mode": "donut", "inner_radius_ratio": next_r})
			_notify_inspector()
			return true
	return false

func cancel() -> void:
	if drag != "" and is_instance_valid(shape):
		if _is_drop() and _before.has("drop_curvature"):
			var r := float(shape.get_meta("drop_radius", 50.0))
			var rot := float(shape.get_meta("drop_rotation", 0.0))
			var c_b := float(_before["drop_curvature"])
			shape.set_meta("drop_curvature", c_b)
			shape.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(r, rot, c_b)))
		else:
			for k in _before:
				if k in shape:
					shape.set(k, _before[k])
		shape.queue_redraw()
		_notify_inspector()
	drag = ""
	_hud_text = ""

func _chip_specs() -> Array:
	var rows: Array = []
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if _is_drop():
			rows.append(["btn", "drop_cycle", tr("Curva: %d%%") % int(roundf(float(s.get_meta("drop_curvature", 0.5)) * 100.0))])
		elif _is_custom():
			rows.append(["btn", "corner_toggle", tr("Radio: %d px") % int(roundf(s.corner_radius))])
		else:
			if s.is_regular:
				rows.append(["step", "sides_minus", tr("Lados: %d") % s.sides, "sides_plus"])
			rows.append(["btn", "corner_toggle", tr("Radio: %d px") % int(roundf(s.corner_radius))])
	elif shape is VectorStar:
		var st := shape as VectorStar
		rows.append(["step", "points_minus", tr("Puntas: %d") % st.points_count, "points_plus"])
		rows.append(["btn", "inner_cycle", tr("Interior: %d%%") % int(roundf(st.inner_radius_ratio * 100.0))])
		rows.append(["btn", "bulge_cycle", tr("Curva: %d%%") % int(roundf(st.bulge))])
	elif shape is VectorCircle:
		var ci := shape as VectorCircle
		var m_lbl: String = String({"whole": "Completo", "donut": "Anillo", "pie": "Sector", "arc": "Arco", "chord": "Cuerda"}.get(ci.shape_mode, ci.shape_mode))
		rows.append(["btn", "circle_mode", tr("Modo: %s") % tr(m_lbl)])
		if ci.shape_mode == "donut":
			rows.append(["btn", "ring_cycle", tr("Hueco: %d%%") % int(roundf(ci.inner_radius_ratio * 100.0))])
		var lame_lbl := "Círculo" if is_equal_approx(ci.lame_exp, 2.0) else ("Squircle" if ci.lame_exp >= 3.2 else ("Astroide" if ci.lame_exp < 0.8 else ("Rombo" if ci.lame_exp < 1.3 else "n=%.1f" % ci.lame_exp)))
		rows.append(["btn", "lame_cycle", tr("Lamé: %s") % tr(lame_lbl)])
	rows.append(["btn", "to_bezier", tr("A curvas")])
	return rows

func _fast_local_bounds() -> Rect2:
	if shape is VectorPolygon:
		var s := shape as VectorPolygon
		if _is_drop():
			var r := float(s.get_meta("drop_radius", 50.0))
			return Rect2(-r, -1.8 * r, r * 2.0, 2.8 * r)
		var rx := maxf(50.0, s.radius * s.poly_aspect)
		var ry := maxf(50.0, s.radius)
		return Rect2(-rx, -ry, rx * 2.0, ry * 2.0)
	if shape is VectorStar:
		var sz := (shape as VectorStar).size
		return Rect2(-sz * 0.5, sz)
	if shape is VectorCircle:
		var sz := (shape as VectorCircle).size
		return Rect2(-sz * 0.5, sz)
	return Rect2(-40, -40, 80, 80)

func draw(c: Node2D, zoom: float) -> void:
	_chip_rects.clear()
	if not is_instance_valid(shape):
		return
	var k := 1.0 / maxf(zoom, 0.0002)
	var pts := points()
	var center_c := c.to_local(shape.global_position)
	for key in pts:
		var p: Vector2 = c.to_local(pts[key])
		var on: bool = hover == key or drag == key
		var col := COLOR_HANDLE
		if key in ["inner_corner", "ring_hole"]:
			col = COLOR_INNER_CORNER
		elif key == "bulge":
			col = COLOR_BULGE
		elif key == "lame":
			col = COLOR_LAME
		if String(key).begins_with("arc_"):
			var kind: String = {"arc_start": "start", "arc_end": "end"}.get(key, "spin")
			_dashed(c, center_c, p, Color(Badge.color_of(kind), 0.9 if on else 0.5), k)
			var ci := shape as VectorCircle
			var th := deg_to_rad(ci.start_angle_deg)
			if key == "arc_end":
				th = 0.0 if ci.shape_mode == "whole" else deg_to_rad(ci.end_angle_deg)
			elif key == "arc_spin":
				th += VectorCircle.arc_span(ci.start_angle_deg, ci.end_angle_deg) * 0.5
			Badge.draw(c, kind, p, _arc_dir(th, ci.size * 0.5), k, on, null, ARC_R)
			continue
		if on:
			_dashed(c, center_c, p, Color(col, 0.55), k)
		var r := (6.4 if on else 4.8) * k
		if key in ["sides", "points", "inner", "drop_curve", "bulge"]:
			var diam := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
			c.draw_colored_polygon(diam, col if on else Color.WHITE)
			c.draw_polyline(diam + PackedVector2Array([diam[0]]), col, (2.0 if on else 1.5) * k, true)
		else:
			c.draw_circle(p, r, col if on else Color.WHITE)
			c.draw_arc(p, r, 0.0, TAU, 20, col, (2.0 if on else 1.5) * k, true)

	var active_key := drag if drag != "" else hover
	var tip_txt := _hud_text if (drag != "" and _hud_text != "") else (_label_for(active_key) if active_key != "" else "")
	var font := ThemeDB.fallback_font
	if active_key != "" and tip_txt != "" and pts.has(active_key) and font:
		var p_hud: Vector2 = c.to_local(pts[active_key]) + Vector2(12.0, -10.0) * k
		var tsz := font.get_string_size(tip_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
		var pad := Vector2(7.0, 4.0)
		var box_sz := (tsz + pad * 2.0) * k
		c.draw_rect(Rect2(p_hud, box_sz), Color(0.11, 0.12, 0.15, 0.90), true)
		c.draw_rect(Rect2(p_hud, box_sz), Color(1.0, 1.0, 1.0, 0.25), false, 1.0 * k)
		c.draw_set_transform(p_hud + Vector2(pad.x, pad.y + tsz.y * 0.8) * k, 0.0, Vector2(k, k))
		c.draw_string(font, Vector2.ZERO, tip_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Sin chips flotantes a la izquierda en figuras (reservados exclusivamente a FxDirector).

func _draw_floating_chips(c: Node2D, font: Font, k: float) -> void:
	var bb := _fast_local_bounds()
	var vp_xf: Transform2D = c.get_viewport().get_canvas_transform()
	var corners := [bb.position, Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]
	var left := INF
	var top := INF
	for q in corners:
		var sq: Vector2 = vp_xf * shape.to_global(q)
		left = minf(left, sq.x)
		top = minf(top, sq.y)

	var ml := Engine.get_main_loop() as SceneTree
	var tm := ml.root.get_node_or_null("ThemeManager") if ml else null
	var is_dark: bool = tm != null and tm.has_method("is_dark") and tm.is_dark()
	if _pill_sb == null:
		_pill_sb = StyleBoxFlat.new()
		_pill_sb.set_border_width_all(1)
		_pill_sb.set_corner_radius_all(11)
	var bg_col := Color(0.16, 0.17, 0.20, 0.95) if is_dark else Color(1.0, 1.0, 1.0, 0.96)
	var bg_hov := Color(0.24, 0.26, 0.30, 0.98) if is_dark else Color(0.93, 0.95, 0.98, 0.98)
	var bd_col := Color(0.32, 0.34, 0.38, 1.0) if is_dark else Color(0.78, 0.81, 0.86, 1.0)
	var fg_col := Color(0.94, 0.95, 0.97, 1.0) if is_dark else Color(0.14, 0.16, 0.20, 1.0)

	var rows := _chip_specs()
	var colw := 106.0
	for row in rows:
		var lbl := String(row[2])
		var need := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + (48.0 if row[0] == "step" else 18.0)
		colw = maxf(colw, need)
	var x := maxf(8.0, left - colw - 20.0)
	var y := maxf(68.0, top)
	var h := 22.0
	var inv_vp := vp_xf.affine_inverse()
	for row in rows:
		var rs := Rect2(x, y, colw, h)
		var rl_pos := c.to_local(inv_vp * rs.position)
		if row[0] == "step":
			var id_m := String(row[1])
			var lbl := String(row[2])
			var id_p := String(row[3])
			var r_m := Rect2(x, y, 20.0, h)
			var r_p := Rect2(x + colw - 20.0, y, 20.0, h)
			_chip_rects.append([r_m, id_m])
			_chip_rects.append([r_p, id_p])
			_draw_pill(c, rl_pos, rs.size, bg_col, bd_col, k)
			if hover_chip == id_m:
				_draw_pill(c, rl_pos, Vector2(20.0, h), bg_hov, COLOR_HANDLE, k)
			if hover_chip == id_p:
				_draw_pill(c, c.to_local(inv_vp * r_p.position), Vector2(20.0, h), bg_hov, COLOR_HANDLE, k)
			c.draw_set_transform(rl_pos, 0.0, Vector2(k, k))
			c.draw_string(font, Vector2(6, 15), "−", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fg_col)
			var lw := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			c.draw_string(font, Vector2((colw - lw) * 0.5, 15), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, fg_col)
			c.draw_string(font, Vector2(colw - 14, 15), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fg_col)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			var id_b := String(row[1])
			var lbl := String(row[2])
			_chip_rects.append([rs, id_b])
			var on := hover_chip == id_b
			_draw_pill(c, rl_pos, rs.size, bg_hov if on else bg_col, COLOR_HANDLE if on else bd_col, k)
			c.draw_set_transform(rl_pos, 0.0, Vector2(k, k))
			var lw := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			c.draw_string(font, Vector2((colw - lw) * 0.5, 15), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, fg_col)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		y += 26.0

func _draw_pill(c: Node2D, pos_local: Vector2, sz_screen: Vector2, bg: Color, bd: Color, k: float) -> void:
	_pill_sb.bg_color = bg
	_pill_sb.border_color = bd
	c.draw_set_transform(pos_local, 0.0, Vector2(k, k))
	_pill_sb.draw(c.get_canvas_item(), Rect2(Vector2.ZERO, sz_screen))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _dashed(c: Node2D, a: Vector2, b: Vector2, col: Color, k: float) -> void:
	var d := b - a
	var L := d.length()
	if L < 1.0:
		return
	var u := d / L
	var s := 0.0
	while s < L:
		c.draw_line(a + u * s, a + u * minf(s + 4.5 * k, L), col, 1.1 * k, true)
		s += 8.0 * k
