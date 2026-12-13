@tool
extends VectorShape
class_name VectorStar

## Constante kappa para redondeo cúbico Bézier tangente-continuo (G1).
const BEZIER_KAPPA := 0.55228475

@export var size: Vector2 = Vector2(100, 100):
	set(v):
		if size.is_equal_approx(v):
			return
		size = v
		_verts_cache.clear()
		queue_redraw()

@export var points_count: int = 5:
	set(v):
		var nv := maxi(3, v)
		if points_count == nv:
			return
		points_count = nv
		_verts_cache.clear()
		queue_redraw()

@export var inner_radius_ratio: float = 0.382:
	set(v):
		var nv := clampf(v, 0.05, 0.95)
		if is_equal_approx(inner_radius_ratio, nv):
			return
		inner_radius_ratio = nv
		_verts_cache.clear()
		queue_redraw()

@export var corner_radius: float = 0.0:
	set(v):
		var nv := maxf(0.0, v)
		if is_equal_approx(corner_radius, nv):
			return
		corner_radius = nv
		_verts_cache.clear()
		queue_redraw()

## Redondeo de los VALLES (vértices interiores); -1 = el mismo que el de las
## puntas (corner_radius). Puntas afiladas + valles redondos = "flor", etc.
@export var inner_corner_radius: float = -1.0:
	set(v):
		if is_equal_approx(inner_corner_radius, v):
			return
		inner_corner_radius = v
		_verts_cache.clear()
		queue_redraw()

## Giro de la estrella (°): 0 = una punta arriba.
@export var star_angle: float = 0.0:
	set(v):
		if is_equal_approx(star_angle, v):
			return
		star_angle = v
		_verts_cache.clear()
		queue_redraw()

## Curvatura de aristas (Bulge, -100..100 %): positivo = pétalos convexos, negativo = cóncavos.
@export var bulge: float = 0.0:
	set(v):
		var nv := clampf(v, -100.0, 100.0)
		if is_equal_approx(bulge, nv):
			return
		bulge = nv
		_verts_cache.clear()
		queue_redraw()

## Asimetría de la curvatura de arista (-80..80 %).
@export var bulge_skew: float = 0.0:
	set(v):
		var nv := clampf(v, -80.0, 80.0)
		if is_equal_approx(bulge_skew, nv):
			return
		bulge_skew = nv
		_verts_cache.clear()
		queue_redraw()

## Torsión de los valles interiores respecto a las puntas (-180..180°).
@export var twist: float = 0.0:
	set(v):
		var nv := clampf(v, -180.0, 180.0)
		if is_equal_approx(twist, nv):
			return
		twist = nv
		_verts_cache.clear()
		queue_redraw()

## Torsión radial / vórtice de las puntas exteriores (-120..120°).
@export var radial_twist: float = 0.0:
	set(v):
		var nv := clampf(v, -120.0, 120.0)
		if is_equal_approx(radial_twist, nv):
			return
		radial_twist = nv
		_verts_cache.clear()
		queue_redraw()

## Alternancia de radio en puntas impares (-80..80 %): Rosa de los Vientos, sellos…
@export var alt_radius: float = 0.0:
	set(v):
		var nv := clampf(v, -80.0, 80.0)
		if is_equal_approx(alt_radius, nv):
			return
		alt_radius = nv
		_verts_cache.clear()
		queue_redraw()

## Alternancia angular en puntas impares (-45..45°).
@export var alt_angle: float = 0.0:
	set(v):
		var nv := clampf(v, -45.0, 45.0)
		if is_equal_approx(alt_angle, nv):
			return
		alt_angle = nv
		_verts_cache.clear()
		queue_redraw()

var _verts_cache: PackedVector2Array = PackedVector2Array()
var _verts_cache_size: Vector2 = Vector2(-1, -1)

func _init() -> void:
	_register_doc_extent("size")

func get_effect_points() -> PackedVector2Array:
	return _cached_vertices()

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

func _cached_vertices() -> PackedVector2Array:
	if _verts_cache.is_empty() or _verts_cache_size != size:
		_verts_cache = _generate_vertices()
		_verts_cache_size = size
	return _verts_cache

func _generate_vertices() -> PackedVector2Array:
	return _generate_vertices_for_size(size)

## Genera los vértices crudos (alternando punta exterior y valle interior) para `target_size`.
func _raw_star_points(target_size: Vector2) -> PackedVector2Array:
	var half: Vector2 = target_size * 0.5
	var n: int = maxi(3, points_count)
	var total: int = n * 2
	var raw := PackedVector2Array()
	raw.resize(total)

	var base_rot: float = deg_to_rad(star_angle) - PI * 0.5
	var step: float = TAU / float(n)
	var twist_rad: float = deg_to_rad(twist)
	var radial_rad: float = deg_to_rad(radial_twist)
	var alt_f: float = alt_radius * 0.01
	var alt_a_rad: float = deg_to_rad(alt_angle)
	var has_alt: bool = absf(alt_f) > 0.0001 or absf(alt_a_rad) > 0.0001

	for i in range(n):
		var is_odd: bool = (i & 1) == 1
		var r_scale: float = 1.0
		var a_alt: float = 0.0
		if has_alt:
			r_scale = (1.0 - alt_f) if is_odd else (1.0 + alt_f * 0.25)
			if is_odd:
				a_alt = alt_a_rad
		var ang_out: float = base_rot + float(i) * step + radial_rad + a_alt
		raw[i * 2] = Vector2(cos(ang_out) * half.x * r_scale, sin(ang_out) * half.y * r_scale)

		var ang_in: float = base_rot + (float(i) + 0.5) * step + twist_rad
		raw[i * 2 + 1] = Vector2(cos(ang_in) * half.x * inner_radius_ratio, sin(ang_in) * half.y * inner_radius_ratio)
	return raw

## Evaluador rápido de Bézier cúbica: añade `steps` puntos (t = 1/steps .. 1) sin allocs extra.
static func _append_cubic(out: PackedVector2Array, p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int) -> void:
	var inv: float = 1.0 / float(steps)
	for s in range(1, steps + 1):
		var t: float = float(s) * inv
		var u: float = 1.0 - t
		var u2: float = u * u
		var t2: float = t * t
		out.append(p0 * (u2 * u) + p1 * (3.0 * u2 * t) + p2 * (3.0 * u * t2) + p3 * (t2 * t))

func _generate_vertices_for_size(target_size: Vector2) -> PackedVector2Array:
	var raw: PackedVector2Array = _raw_star_points(target_size)
	var total: int = raw.size()
	if total < 3:
		return raw

	var inner_r: float = corner_radius if inner_corner_radius < 0.0 else maxf(0.0, inner_corner_radius)
	var has_round: bool = corner_radius > 0.05 or inner_r > 0.05
	var has_bulge: bool = absf(bulge) > 0.05
	if not has_round and not has_bulge:
		return raw

	var p_in_arr := PackedVector2Array()
	var p_out_arr := PackedVector2Array()
	var is_rounded := PackedByteArray()
	p_in_arr.resize(total)
	p_out_arr.resize(total)
	is_rounded.resize(total)

	for i in range(total):
		var curr: Vector2 = raw[i]
		var r: float = corner_radius if (i & 1) == 0 else inner_r
		if r > 0.05:
			var prev: Vector2 = raw[(i - 1 + total) % total]
			var nxt: Vector2 = raw[(i + 1) % total]
			var v1: Vector2 = prev - curr
			var v2: Vector2 = nxt - curr
			var d1: float = v1.length()
			var d2: float = v2.length()
			var min_d: float = minf(d1, d2)
			if min_d > 0.001:
				var cut: float = minf(r, min_d * 0.48)
				p_in_arr[i] = curr + (v1 / d1) * cut
				p_out_arr[i] = curr + (v2 / d2) * cut
				is_rounded[i] = 1
				continue
		p_in_arr[i] = curr
		p_out_arr[i] = curr
		is_rounded[i] = 0

	var bulge_f: float = bulge * 0.01
	var skew_f: float = bulge_skew * 0.01
	var t1: float = clampf(0.33 + skew_f * 0.3, 0.1, 0.9)
	var t2: float = clampf(0.67 + skew_f * 0.3, 0.1, 0.9)
	var corner_steps: int = 10
	var edge_steps: int = 12

	var out := PackedVector2Array()
	out.append(p_in_arr[0])
	for i in range(total):
		var curr: Vector2 = raw[i]
		var pin: Vector2 = p_in_arr[i]
		var pout: Vector2 = p_out_arr[i]
		# 1) Curva de vértice (redondeo cúbico G1 estilo VectorForge)
		if is_rounded[i] == 1:
			var cp1: Vector2 = pin + (curr - pin) * BEZIER_KAPPA
			var cp2: Vector2 = pout + (curr - pout) * BEZIER_KAPPA
			_append_cubic(out, pin, cp1, cp2, pout, corner_steps)
		# 2) Arista hacia el siguiente vértice (recta o curva Bulge)
		var next_i: int = (i + 1) % total
		var next_in: Vector2 = p_in_arr[next_i]
		if has_bulge:
			var delta: Vector2 = next_in - pout
			var seg_len: float = delta.length()
			if seg_len > 0.001:
				var normal := Vector2(delta.y / seg_len, -delta.x / seg_len)
				var offset_amp: float = seg_len * 0.5 * bulge_f
				var e_cp1: Vector2 = pout + delta * t1 + normal * offset_amp
				var e_cp2: Vector2 = pout + delta * t2 + normal * offset_amp
				_append_cubic(out, pout, e_cp1, e_cp2, next_in, edge_steps)
			elif next_i != 0:
				out.append(next_in)
		elif next_i != 0:
			out.append(next_in)

	if out.size() > 2 and out[0].distance_squared_to(out[out.size() - 1]) < 0.0004:
		out.resize(out.size() - 1)
	return out

## Construye una Curve2D cúbica exacta (mínimo de nodos, sin pérdida) para Convertir a curvas.
func build_exact_curve() -> Curve2D:
	var raw: PackedVector2Array = _raw_star_points(size)
	var total: int = raw.size()
	var cv := Curve2D.new()
	if total < 3:
		return cv

	var inner_r: float = corner_radius if inner_corner_radius < 0.0 else maxf(0.0, inner_corner_radius)
	var has_bulge: bool = absf(bulge) > 0.05
	var bulge_f: float = bulge * 0.01
	var skew_f: float = bulge_skew * 0.01
	var t1: float = clampf(0.33 + skew_f * 0.3, 0.1, 0.9)
	var t2: float = clampf(0.67 + skew_f * 0.3, 0.1, 0.9)

	# Precomputar puntos de corte por vértice
	var p_in_arr := PackedVector2Array()
	var p_out_arr := PackedVector2Array()
	var is_rounded := PackedByteArray()
	p_in_arr.resize(total)
	p_out_arr.resize(total)
	is_rounded.resize(total)

	for i in range(total):
		var curr: Vector2 = raw[i]
		var r: float = corner_radius if (i & 1) == 0 else inner_r
		if r > 0.05:
			var prev: Vector2 = raw[(i - 1 + total) % total]
			var nxt: Vector2 = raw[(i + 1) % total]
			var v1: Vector2 = prev - curr
			var v2: Vector2 = nxt - curr
			var d1: float = v1.length()
			var d2: float = v2.length()
			var min_d: float = minf(d1, d2)
			if min_d > 0.001:
				var cut: float = minf(r, min_d * 0.48)
				p_in_arr[i] = curr + (v1 / d1) * cut
				p_out_arr[i] = curr + (v2 / d2) * cut
				is_rounded[i] = 1
				continue
		p_in_arr[i] = curr
		p_out_arr[i] = curr
		is_rounded[i] = 0

	# Precomputar tiradores de arista (edge i va de p_out[i] a p_in[(i+1)%total])
	var edge_out_h := PackedVector2Array()
	var edge_in_h := PackedVector2Array()
	edge_out_h.resize(total)
	edge_in_h.resize(total)
	for i in range(total):
		if has_bulge:
			var p1: Vector2 = p_out_arr[i]
			var p2: Vector2 = p_in_arr[(i + 1) % total]
			var delta: Vector2 = p2 - p1
			var seg_len: float = delta.length()
			if seg_len > 0.001:
				var normal := Vector2(delta.y / seg_len, -delta.x / seg_len)
				var offset_amp: float = seg_len * 0.5 * bulge_f
				edge_out_h[i] = delta * t1 + normal * offset_amp
				edge_in_h[i] = (p1 + delta * t2 + normal * offset_amp) - p2
				continue
		edge_out_h[i] = Vector2.ZERO
		edge_in_h[i] = Vector2.ZERO

	# Ensamblar nodos (1 por esquina viva, 2 por esquina redondeada)
	var nodes: Array = []
	for i in range(total):
		var prev_edge: int = (i - 1 + total) % total
		var curr: Vector2 = raw[i]
		if is_rounded[i] == 1:
			var pin: Vector2 = p_in_arr[i]
			var pout: Vector2 = p_out_arr[i]
			nodes.append([pin, edge_in_h[prev_edge], (curr - pin) * BEZIER_KAPPA])
			nodes.append([pout, (curr - pout) * BEZIER_KAPPA, edge_out_h[i]])
		else:
			nodes.append([curr, edge_in_h[prev_edge], edge_out_h[i]])

	# Fusionar nodos coincidentes (cuando dos arcos adyacentes se tocan)
	var clean: Array = []
	for nd in nodes:
		if not clean.is_empty() and (clean[-1][0] as Vector2).distance_to(nd[0]) < 0.05:
			clean[-1][2] = nd[2]
			continue
		clean.append(nd)
	if clean.size() > 1 and (clean[0][0] as Vector2).distance_to(clean[-1][0]) < 0.05:
		clean[0][1] = clean[-1][1]
		clean.pop_back()
	for nd in clean:
		cv.add_point(nd[0], nd[1], nd[2])
	return cv

func to_svg() -> String:
	var verts: PackedVector2Array = _cached_vertices()
	if verts.is_empty():
		return ""
	var cx: float = doc_position.x
	var cy: float = doc_position.y
	var pts: PackedStringArray = PackedStringArray()
	for v in verts:
		pts.append("%.4f,%.4f" % [v.x + cx, v.y + cy])
	var filter_attr: String = get_svg_filter_attr()
	return '<polygon points="%s" fill="%s" stroke="%s" stroke-width="%.4f"%s />' % [
		" ".join(pts), fill_color.to_html(), stroke_color.to_html(), stroke_width, filter_attr
	]

func get_state() -> Dictionary:
	var s: Dictionary = super()
	s["type"] = "star"
	s["position"] = doc_position.to_v2()
	s["rotation"] = doc_rotation
	s["size"] = get_doc_extent().to_v2()
	s["points_count"] = points_count
	s["inner_radius_ratio"] = inner_radius_ratio
	s["corner_radius"] = corner_radius
	s["inner_corner_radius"] = inner_corner_radius
	s["star_angle"] = star_angle
	s["bulge"] = bulge
	s["bulge_skew"] = bulge_skew
	s["twist"] = twist
	s["radial_twist"] = radial_twist
	s["alt_radius"] = alt_radius
	s["alt_angle"] = alt_angle
	return s

func serialize() -> Dictionary:
	return get_state()
