@tool
extends VectorShape
class_name VectorCircle
const CornerRound = preload("res://script_gdscript/shapes/corner_round.gd")

@export var size: Vector2 = Vector2(100, 100):
	set(v):
		if size.is_equal_approx(v):
			return
		size = v
		_verts_cache.clear()
		queue_redraw()

## Modos geométricos paramétricos (Sección 16 de especificación):
## "whole" (círculo completo), "arc" (arco abierto), "pie" (sector),
## "chord" (segmento/cuerda), "donut" (anillo)
@export var shape_mode: String = "whole":
	set(v):
		if shape_mode == v:
			return
		shape_mode = v
		_verts_cache.clear()
		queue_redraw()

@export var start_angle_deg: float = 0.0:
	set(v):
		if is_equal_approx(start_angle_deg, v):
			return
		start_angle_deg = v
		_verts_cache.clear()
		queue_redraw()

@export var end_angle_deg: float = 360.0:
	set(v):
		if is_equal_approx(end_angle_deg, v):
			return
		end_angle_deg = v
		_verts_cache.clear()
		queue_redraw()

@export var inner_radius_ratio: float = 0.5:
	set(v):
		var nv := clampf(v, 0.01, 0.95)
		if is_equal_approx(inner_radius_ratio, nv):
			return
		inner_radius_ratio = nv
		_verts_cache.clear()
		queue_redraw()

## Superelipse / Exponente de Lamé (0.2..10.0): 0.5=Astroide, 1=Rombo, 2=Círculo, 4=Squircle iOS.
@export var lame_exp: float = 2.0:
	set(v):
		var nv := clampf(v, 0.2, 10.0)
		if is_equal_approx(lame_exp, nv):
			return
		lame_exp = nv
		_verts_cache.clear()
		queue_redraw()

## Onda armónica radial: frecuencia (0..24 ciclos).
@export var wave_freq: int = 0:
	set(v):
		var nv := clampi(v, 0, 24)
		if wave_freq == nv:
			return
		wave_freq = nv
		_verts_cache.clear()
		queue_redraw()

## Onda armónica radial: amplitud en px (0..100).
@export var wave_amp: float = 0.0:
	set(v):
		var nv := clampf(v, 0.0, 100.0)
		if is_equal_approx(wave_amp, nv):
			return
		wave_amp = nv
		_verts_cache.clear()
		queue_redraw()

## Onda armónica radial: fase en grados (0..360).
@export var wave_phase: float = 0.0:
	set(v):
		var nv := fposmod(v, 360.0)
		if is_equal_approx(wave_phase, nv):
			return
		wave_phase = nv
		_verts_cache.clear()
		queue_redraw()

## Conicidad / Perspectiva horizontal (-75..75 %).
@export var taper_x: float = 0.0:
	set(v):
		var nv := clampf(v, -75.0, 75.0)
		if is_equal_approx(taper_x, nv):
			return
		taper_x = nv
		_verts_cache.clear()
		queue_redraw()

## Conicidad / Perspectiva vertical (-75..75 %).
@export var taper_y: float = 0.0:
	set(v):
		var nv := clampf(v, -75.0, 75.0)
		if is_equal_approx(taper_y, nv):
			return
		taper_y = nv
		_verts_cache.clear()
		queue_redraw()

## Redondeo de esquinas en modos Sector / Cuerda / Anillo parcial (0..100 %).
@export var corner_round: float = 0.0:
	set(v):
		var nv := clampf(v, 0.0, 100.0)
		if is_equal_approx(corner_round, nv):
			return
		corner_round = nv
		_verts_cache.clear()
		queue_redraw()

const CIRCLE_QUALITY: int = 128
## Un arco a menos de esto de la vuelta completa (p. ej. 359,999°) cuenta como
## vuelta completa.
const FULL_TURN_TOLERANCE_DEG: float = 0.01

var _verts_cache: PackedVector2Array = PackedVector2Array()
var _verts_cache_size: Vector2 = Vector2(-1, -1)
var _ring_cache_key: String = ""
var _ring_cache_rings: Array = []
var _ring_cache_pts: PackedVector2Array = PackedVector2Array()
var _ring_cache_idx: PackedInt32Array = PackedInt32Array()
var _ring_cache_uvs: PackedVector2Array = PackedVector2Array()

func _init() -> void:
	_register_doc_extent("size")

func get_shape_type_code() -> int:
	return 1

func get_shape_size() -> Vector2:
	return size

func get_effect_points() -> PackedVector2Array:
	return _cached_vertices()

## Efectos con la forma REAL: superelipse, onda, conicidad, anillo, arco,
## sector o cuerda ya no son la elipse analítica.
func fx_needs_polygon() -> bool:
	return shape_mode != "whole" or has_parametric_deform() or has_shape_fx()

func fx_contours(points: PackedVector2Array) -> Array:
	if has_shape_fx():
		return super.fx_contours(points)
	if is_full_ring():
		return _instance_ring_contours(size * 0.5)
	if shape_mode == "arc":
		# arco abierto: la silueta es su trazo
		var w := maxf(stroke_width, 1.0) * 0.5
		var polys := Geometry2D.offset_polyline(points, w, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)
		if not polys.is_empty():
			return polys
	return [points]

func has_parametric_deform() -> bool:
	return not is_equal_approx(lame_exp, 2.0) \
		or (wave_freq > 0 and absf(wave_amp) > 0.01) \
		or absf(taper_x) > 0.01 \
		or absf(taper_y) > 0.01

## Evaluador paramétrico unificado (Superelipse Lamé + Onda armónica + Conicidad).
func eval_point(theta: float, half: Vector2) -> Vector2:
	var c: float = cos(theta)
	var s: float = sin(theta)
	if not has_parametric_deform():
		return Vector2(c * half.x, s * half.y)
	var x: float
	var y: float
	if is_equal_approx(lame_exp, 2.0):
		x = c * half.x
		y = s * half.y
	else:
		var exp_p: float = 2.0 / clampf(lame_exp, 0.2, 10.0)
		x = (1.0 if c >= 0.0 else -1.0) * pow(absf(c), exp_p) * half.x
		y = (1.0 if s >= 0.0 else -1.0) * pow(absf(s), exp_p) * half.y
	if wave_freq > 0 and absf(wave_amp) > 0.01:
		var w: float = wave_amp * cos(float(wave_freq) * theta + deg_to_rad(wave_phase))
		x += c * w
		y += s * w
	if absf(taper_x) > 0.01 or absf(taper_y) > 0.01:
		var norm_x: float = x / maxf(half.x, 0.001)
		var norm_y: float = y / maxf(half.y, 0.001)
		x *= maxf(0.1, 1.0 + (taper_y * 0.01) * norm_y)
		y *= maxf(0.1, 1.0 + (taper_x * 0.01) * norm_x)
	return Vector2(x, y)

func _draw() -> void:
	if _draw_path_fx():
		return
	if fill_color.a <= 0 and stroke_width <= 0 and not has_gradient_fill() and not has_meta(&"fill_pattern") and not has_meta(&"fill_mesh") and effects.is_empty():
		return
	var verts: PackedVector2Array = _cached_vertices()
	if verts.is_empty():
		return
	draw_effects_shadows(verts)

	if maybe_render_blur(verts):
		draw_effects_overlays(verts)
		return

	if shape_mode == "arc":
		if stroke_width > 0 and verts.size() >= 2:
			var sp: Array = _get_rendered_stroke_params(stroke_width, stroke_color)
			if stroke_style == 0 and not has_gradient_stroke() and stroke_profile.is_empty() and stroke_bias.is_empty() and not _Patterns.has_stroke(self):
				draw_polyline(verts, sp[1], sp[0], true)
			else:
				var m: Dictionary = StrokeGeomJ.build(verts, false, stroke_style, float(sp[0]), 0, 0, stroke_profile,
					maxf(stroke_dash_len, 2.0), maxf(stroke_dash_gap, 2.0), stroke_join, stroke_miter_limit,
					stroke_dash_offset, stroke_dash_pattern, stroke_bias)
				if not (m["indices"] as PackedInt32Array).is_empty():
					if has_meta(&"stroke_pattern") and _Patterns.draw_stroke_mesh(self, m["indices"], m["points"]):
						pass
					else:
						var cols := PackedColorArray([sp[1]])
						if has_gradient_stroke():
							StrokePaint.refine(m, stroke_gradient, stroke_gradient_type, stroke_gradient_angle)
							cols = stroke_colors_for(m["points"])
						RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), m["indices"], m["points"], cols)
	elif is_full_ring():
		var stroke_size: Vector2 = size
		if stroke_align == 1:
			stroke_size = Vector2(maxf(0.0, size.x - stroke_width), maxf(0.0, size.y - stroke_width))
		elif stroke_align == 2:
			stroke_size = size + Vector2(stroke_width, stroke_width)
		_draw_full_ring(stroke_size)
	else:
		draw_fill(verts)
		if stroke_width > 0:
			var ring_verts: PackedVector2Array = verts
			if stroke_align == 1: # Inside
				var s_size: Vector2 = Vector2(maxf(0.0, size.x - stroke_width), maxf(0.0, size.y - stroke_width))
				ring_verts = _generate_vertices_for_size(s_size)
			elif stroke_align == 2: # Outside
				var s_size: Vector2 = size + Vector2(stroke_width, stroke_width)
				ring_verts = _generate_vertices_for_size(s_size)
			draw_stroke_ring(ring_verts)

	draw_effects_overlays(verts)

## Recorrido angular en radianes; 0 o casi 360° = vuelta completa (TAU).
static func arc_span(start_deg: float, end_deg: float) -> float:
	var span_deg: float = fposmod(end_deg - start_deg, 360.0)
	if span_deg < FULL_TURN_TOLERANCE_DEG or span_deg > 360.0 - FULL_TURN_TOLERANCE_DEG:
		return TAU
	return deg_to_rad(span_deg)

## Anillo de vuelta completa: se dibuja como DOS circunferencias cerradas
## (sin el segmento radial que unía la exterior con la interior).
func is_full_ring() -> bool:
	return shape_mode == "donut" and is_equal_approx(arc_span(start_angle_deg, end_angle_deg), TAU)

## [exterior, interior] de un anillo completo, cada una cerrada y sin repetir
## el primer punto. `half` = semiejes exteriores.
static func ring_contours(half: Vector2, ratio: float, center: Vector2 = Vector2.ZERO, quality: int = CIRCLE_QUALITY) -> Array[PackedVector2Array]:
	var inner: Vector2 = half * clampf(ratio, 0.01, 0.95)
	var outer_pts := PackedVector2Array()
	var inner_pts := PackedVector2Array()
	outer_pts.resize(quality)
	inner_pts.resize(quality)
	for i in range(quality):
		var a: float = (i * TAU) / float(quality)
		var d := Vector2(cos(a), sin(a))
		outer_pts[i] = center + d * half
		inner_pts[i] = center + d * inner
	return [outer_pts, inner_pts]

func _instance_ring_contours(half: Vector2, center: Vector2 = Vector2.ZERO) -> Array[PackedVector2Array]:
	if not has_parametric_deform():
		return ring_contours(half, inner_radius_ratio, center, CIRCLE_QUALITY)
	var inner: Vector2 = half * clampf(inner_radius_ratio, 0.01, 0.95)
	var q: int = maxi(CIRCLE_QUALITY, wave_freq * 16)
	var outer_pts := PackedVector2Array()
	var inner_pts := PackedVector2Array()
	outer_pts.resize(q)
	inner_pts.resize(q)
	for i in range(q):
		var a: float = (i * TAU) / float(q)
		outer_pts[i] = center + eval_point(a, half)
		inner_pts[i] = center + eval_point(a, inner)
	return [outer_pts, inner_pts]

func _draw_full_ring(target_size: Vector2) -> void:
	var cache_key := "%.3f|%.3f|%.4f|%.3f|%d|%.2f|%.1f|%.2f|%.2f" % [
		size.x, size.y, inner_radius_ratio, lame_exp, wave_freq, wave_amp, wave_phase, taper_x, taper_y
	]
	if cache_key != _ring_cache_key or _ring_cache_rings.is_empty():
		_ring_cache_key = cache_key
		_ring_cache_rings = _instance_ring_contours(size * 0.5)
		var outer_c: PackedVector2Array = _ring_cache_rings[0]
		var inner_c: PackedVector2Array = _ring_cache_rings[1]
		var nc: int = outer_c.size()
		_ring_cache_pts = PackedVector2Array(outer_c)
		_ring_cache_pts.append_array(inner_c)
		_ring_cache_idx = PackedInt32Array()
		_ring_cache_idx.resize(nc * 6)
		for i in range(nc):
			var j: int = (i + 1) % nc
			var o := i * 6
			_ring_cache_idx[o] = i
			_ring_cache_idx[o + 1] = j
			_ring_cache_idx[o + 2] = nc + i
			_ring_cache_idx[o + 3] = j
			_ring_cache_idx[o + 4] = nc + j
			_ring_cache_idx[o + 5] = nc + i
		var bb := _points_bounds(outer_c)
		var sx := maxf(bb.size.x, 0.001)
		var sy := maxf(bb.size.y, 0.001)
		_ring_cache_uvs = PackedVector2Array()
		_ring_cache_uvs.resize(_ring_cache_pts.size())
		for i in _ring_cache_pts.size():
			var p := _ring_cache_pts[i]
			_ring_cache_uvs[i] = Vector2((p.x - bb.position.x) / sx, (p.y - bb.position.y) / sy)

	var outer: PackedVector2Array = _ring_cache_rings[0]
	var inner: PackedVector2Array = _ring_cache_rings[1]
	# Relleno: tira de triángulos cacheada (cero trig y cero allocs en redibujos)
	if has_meta(&"fill_mesh") and _MeshFill.draw(self, [outer, inner]):
		pass
	elif has_meta(&"fill_pattern") and _Patterns.draw_fill_mesh(self, _ring_cache_idx, _ring_cache_pts):
		pass
	elif has_gradient_fill() or fill_color.a > 0.0:
		var cols := PackedColorArray()
		var col: Color = Color.WHITE if has_gradient_fill() else fill_color
		cols.resize(_ring_cache_pts.size())
		cols.fill(col)
		var uvs := _ring_cache_uvs if has_gradient_fill() else PackedVector2Array()
		var tex := RID()
		if has_gradient_fill():
			var t: Texture2D = _ensure_grad_tex(_points_bounds(_ring_cache_rings[0]).size)
			var k := grad_uv_scale()
			if k != Vector2.ONE:
				uvs = Transform2D(Vector2(k.x, 0), Vector2(0, k.y), Vector2.ZERO) * uvs
			if t:
				tex = t.get_rid()
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _ring_cache_idx, _ring_cache_pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), tex)
	# Trazo: cada circunferencia por separado.
	if stroke_width > 0.0:
		var stroke_rings: Array = _ring_cache_rings
		if not target_size.is_equal_approx(size):
			stroke_rings = _instance_ring_contours(target_size * 0.5)
		draw_stroke_ring(stroke_rings[0])
		draw_stroke_ring(stroke_rings[1])

func _cached_vertices() -> PackedVector2Array:
	if _verts_cache.is_empty() or _verts_cache_size != size:
		_verts_cache = _generate_vertices()
		_verts_cache_size = size
	return _verts_cache

func _generate_vertices() -> PackedVector2Array:
	return _generate_vertices_for_size(size)

func _generate_vertices_for_size(target_size: Vector2) -> PackedVector2Array:
	var verts: PackedVector2Array = PackedVector2Array()
	var half: Vector2 = target_size * 0.5
	if half.x <= 0.0 or half.y <= 0.0:
		return verts

	var quality: int = maxi(CIRCLE_QUALITY, wave_freq * 16) if wave_freq > 0 and absf(wave_amp) > 0.01 else CIRCLE_QUALITY

	if shape_mode == "whole":
		verts.resize(quality)
		for i in range(quality):
			var angle: float = (i * TAU) / float(quality)
			verts[i] = eval_point(angle, half)
		return verts

	var s_rad: float = deg_to_rad(start_angle_deg)
	var span: float = arc_span(start_angle_deg, end_angle_deg)
	var steps: int = maxi(12, int(round((span / TAU) * float(quality))))
	var min_h: float = minf(half.x, half.y)
	var do_round: bool = corner_round > 0.1 and shape_mode in ["pie", "chord", "donut"] and not is_equal_approx(span, TAU)

	match shape_mode:
		"arc":
			verts.resize(steps + 1)
			for i in range(steps + 1):
				var a: float = s_rad + span * (float(i) / float(steps))
				verts[i] = eval_point(a, half)
		"pie":
			verts.append(Vector2.ZERO)
			for i in range(steps + 1):
				var a: float = s_rad + span * (float(i) / float(steps))
				verts.append(eval_point(a, half))
			if do_round:
				var r_px: float = min_h * 0.28 * (corner_round * 0.01)
				var radii := PackedFloat32Array()
				radii.resize(verts.size())
				radii.fill(0.0)
				radii[0] = r_px
				radii[1] = r_px
				radii[verts.size() - 1] = r_px
				verts = CornerRound.round(verts, radii, 0.35)
		"chord":
			verts.resize(steps + 1)
			for i in range(steps + 1):
				var a: float = s_rad + span * (float(i) / float(steps))
				verts[i] = eval_point(a, half)
			if do_round:
				var r_px: float = min_h * 0.25 * (corner_round * 0.01)
				var radii := PackedFloat32Array()
				radii.resize(verts.size())
				radii.fill(0.0)
				radii[0] = r_px
				radii[verts.size() - 1] = r_px
				verts = CornerRound.round(verts, radii, 0.35)
		"donut":
			var inner: Vector2 = half * clampf(inner_radius_ratio, 0.01, 0.95)
			if is_equal_approx(span, TAU):
				for i in range(quality):
					var a: float = (i * TAU) / float(quality)
					verts.append(eval_point(a, half))
				verts.append(eval_point(0.0, half))
				verts.append(eval_point(0.0, inner))
				for i in range(quality, -1, -1):
					var a: float = (i * TAU) / float(quality)
					verts.append(eval_point(a, inner))
			else:
				for i in range(steps + 1):
					var a: float = s_rad + span * (float(i) / float(steps))
					verts.append(eval_point(a, half))
				for i in range(steps, -1, -1):
					var a: float = s_rad + span * (float(i) / float(steps))
					verts.append(eval_point(a, inner))
				if do_round:
					var thick: float = min_h * (1.0 - inner_radius_ratio)
					var r_px: float = thick * 0.45 * (corner_round * 0.01)
					var radii := PackedFloat32Array()
					radii.resize(verts.size())
					radii.fill(0.0)
					radii[0] = r_px
					radii[steps] = r_px
					radii[steps + 1] = r_px
					radii[verts.size() - 1] = r_px
					verts = CornerRound.round(verts, radii, 0.35)
		_:
			verts.resize(quality)
			for i in range(quality):
				var angle: float = (i * TAU) / float(quality)
				verts[i] = eval_point(angle, half)

	return verts

func to_svg() -> String:
	var extent: DVec2 = get_doc_extent()
	var cx: float = doc_position.x
	var cy: float = doc_position.y
	var rx: float = extent.x * 0.5
	var ry: float = extent.y * 0.5
	var filter_attr: String = get_svg_filter_attr()
	if shape_mode == "whole" and not has_parametric_deform():
		return '<ellipse cx="%.4f" cy="%.4f" rx="%.4f" ry="%.4f" fill="%s" stroke="%s" stroke-width="%.4f"%s />' % [
			cx, cy, rx, ry,
			fill_color.to_html(), stroke_color.to_html(), stroke_width,
			filter_attr
		]
	if is_full_ring():
		var rings: Array[PackedVector2Array] = _instance_ring_contours(Vector2(rx, ry), Vector2(cx, cy))
		var sub: PackedStringArray = PackedStringArray()
		for ring in rings:
			var seg: PackedStringArray = PackedStringArray()
			for i in range(ring.size()):
				seg.append(("M %.4f %.4f" if i == 0 else "L %.4f %.4f") % [ring[i].x, ring[i].y])
			sub.append(" ".join(seg) + " Z")
		return '<path d="%s" fill-rule="evenodd" fill="%s" stroke="%s" stroke-width="%.4f"%s />' % [
			" ".join(sub), fill_color.to_html(), stroke_color.to_html(), stroke_width, filter_attr
		]
	var verts: PackedVector2Array = _cached_vertices()
	if verts.is_empty():
		return ""
	var d_parts: PackedStringArray = PackedStringArray()
	for i in range(verts.size()):
		var p: Vector2 = verts[i] + Vector2(cx, cy)
		if i == 0:
			d_parts.append("M %.4f %.4f" % [p.x, p.y])
		else:
			d_parts.append("L %.4f %.4f" % [p.x, p.y])
	if shape_mode != "arc":
		d_parts.append("Z")
	var fill_str: String = "none" if shape_mode == "arc" else fill_color.to_html()
	return '<path d="%s" fill="%s" stroke="%s" stroke-width="%.4f"%s />' % [
		" ".join(d_parts), fill_str, stroke_color.to_html(), stroke_width, filter_attr
	]

func get_state() -> Dictionary:
	var s: Dictionary = super()
	s["type"] = "circle"
	s["position"] = doc_position.to_v2()
	s["rotation"] = doc_rotation
	s["size"] = get_doc_extent().to_v2()
	s["shape_mode"] = shape_mode
	s["start_angle_deg"] = start_angle_deg
	s["end_angle_deg"] = end_angle_deg
	s["inner_radius_ratio"] = inner_radius_ratio
	s["lame_exp"] = lame_exp
	s["wave_freq"] = wave_freq
	s["wave_amp"] = wave_amp
	s["wave_phase"] = wave_phase
	s["taper_x"] = taper_x
	s["taper_y"] = taper_y
	s["corner_round"] = corner_round
	return s

func serialize() -> Dictionary:
	return get_state()
