# =============================================================================
# RUTA: res://script_gdscript/shapes/path_cut.gd
# EDICIÓN DE TRAZADOS (destructiva, del día a día), como en Illustrator:
#   · CUCHILLO: una línea a mano alzada parte las figuras que cruza;
#   · BORRADOR vectorial: un trazo con grosor quita esa zona de las figuras;
#   · TIJERAS: clic sobre el contorno corta el trazado en ese punto;
#   · CONTORNEAR TRAZO: el borde de cualquier objeto pasa a ser una figura.
# Las piezas nuevas son trazados (VectorPath) con el estilo y los efectos de
# apariencia del original. Todo en coordenadas GLOBALES y en un deshacer.
# =============================================================================
extends RefCounted

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const CurveFit = preload("res://script_gdscript/shapes/curve_fit.gd")
const BrushRender = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const STYLE_KEYS := ["fill_color", "stroke_color", "stroke_width", "stroke_join", "stroke_style",
	"stroke_dash_len", "stroke_dash_gap", "fill_gradient", "fill_gradient_type", "fill_gradient_angle",
	"fill_gradient_p0", "fill_gradient_p1",
	"stroke_gradient", "stroke_gradient_type", "stroke_gradient_angle", "stroke_align",
	"stroke_cap_start", "stroke_cap_end", "stroke_miter_limit", "stroke_dash_offset", "stroke_dash_pattern",
	"stroke_behind_fill", "fill_rule"]
const STYLE_METAS := [&"fill_pattern", &"stroke_pattern", &"casts_shadow", &"filters"]

## ¿Se puede editar como trazado? (figuras, trazados Bézier y trazos de Pincel Line2D)
static func editable(n: Node) -> bool:
	if not is_instance_valid(n) or not (n is Node2D):
		return false
	if n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		return false
	if String(n.get_meta("shape_type", "")) in ["light", "group"]:
		return false
	if n is Line2D:
		return not n.has_meta("brush_ref") and (n as Line2D).points.size() >= 2
	return (n is VectorShape or n is VectorPath) and n.has_method("get_evaluated_geometry")

static func is_closed(n: Node) -> bool:
	if n is Line2D:
		return (n as Line2D).closed
	if n is VectorPath:
		return bool(n.get("closed")) or PathFx._offset_closes(n)
	if "closed" in n:
		return bool(n.get("closed"))
	return true

## Contornos del objeto en coordenadas globales (con sus efectos de forma).
static func global_polys(n: Node2D) -> Array:
	var xf := n.global_transform
	if n is Line2D:
		var pts := (n as Line2D).points
		return [xf * pts] if pts.size() >= 2 else []
	var out: Array = []
	for r in PathFx.effective_geometry(n):
		if (r as PackedVector2Array).size() >= 2:
			out.append(xf * (r as PackedVector2Array))
	return out

static func global_bounds(n: Node2D) -> Rect2:
	var b := Rect2()
	var first := true
	for r in global_polys(n):
		for p in r:
			if first:
				b = Rect2(p, Vector2.ZERO)
				first = false
			else:
				b = b.expand(p)
	return b

## Pieza nueva (VectorPath o Line2D de pincel) con el estilo de `src`, en el mismo padre.
## `piece_data` puede ser PackedVector2Array (puntos globales) o Curve2D (en espacio local de `src`).
static func make_piece(src: Node2D, piece_data: Variant, closed: bool) -> Node2D:
	if src is Line2D and piece_data is PackedVector2Array:
		return _make_brush_piece(src as Line2D, piece_data as PackedVector2Array, closed)
	var parent := src.get_parent() as Node2D
	var inv := parent.global_transform.affine_inverse() if parent else Transform2D.IDENTITY
	var path := VectorPath.new()
	if piece_data is Curve2D:
		# Corte exacto De Casteljau sobre un VectorPath: conserva 100 % la curva y sus tiradores
		var src_cv := piece_data as Curve2D
		var xf_to_parent := inv * src.global_transform
		var c := Vector2.ZERO
		var n := src_cv.point_count
		for i in n:
			c += xf_to_parent * src_cv.get_point_position(i)
		c /= maxf(float(n), 1.0)
		var out_cv := Curve2D.new()
		for i in n:
			var p_par: Vector2 = xf_to_parent * src_cv.get_point_position(i)
			var in_par: Vector2 = xf_to_parent.basis_xform(src_cv.get_point_in(i))
			var out_par: Vector2 = xf_to_parent.basis_xform(src_cv.get_point_out(i))
			out_cv.add_point(p_par - c, in_par, out_par)
		path.curve = out_cv
		# con dos nodos también se cierra si hay curva (una lente, un lazo)
		path.closed = closed and (n >= 3 or n == 2 and (out_cv.get_point_out(0) != Vector2.ZERO or out_cv.get_point_out(1) != Vector2.ZERO))
		path.position = c
	else:
		var global_pts := piece_data as PackedVector2Array
		var local := inv * global_pts
		var c := Vector2.ZERO
		for p in local:
			c += p
		c /= maxf(local.size(), 1)
		var centered := PackedVector2Array()
		centered.resize(local.size())
		for i in local.size():
			centered[i] = local[i] - c
		var is_cl := closed and centered.size() >= 3
		path.curve = _simplify_to_curve(centered, is_cl)
		path.closed = is_cl and path.curve.point_count >= 3
		path.position = c
	for k in STYLE_KEYS:
		if k in src and k in path:
			path.set(k, src.get(k))
	path.modulate = src.modulate   # la opacidad del objeto
	path.z_index = src.z_index
	for m in STYLE_METAS:
		if src.has_meta(m):
			var v: Variant = src.get_meta(m)
			path.set_meta(m, v.duplicate(true) if v is Dictionary or v is Array else v)
	if not closed and "fill_color" in path:
		path.fill_color = Color(0, 0, 0, 0)
	var keep: Array = []
	for fx in src.get("effects") if "effects" in src else []:
		if fx is Dictionary and not PathFx.is_shape_fx(String(fx.get("type", ""))):
			keep.append((fx as Dictionary).duplicate(true))
	path.effects = keep
	path.name = String(src.name)
	if src.has_meta("layer_name"):
		path.set_meta("layer_name", src.get_meta("layer_name"))
	return path

## Crea un nuevo trazo de Pincel (Line2D + StrokeRender) a partir de un fragmento cortado,
## conservando grosor, color, estilo, textura y curva de presión en su tramo correspondiente.
static func _make_brush_piece(src: Line2D, global_pts: PackedVector2Array, closed: bool) -> Line2D:
	var parent := src.get_parent() as Node2D
	var inv_parent := parent.global_transform.affine_inverse() if parent else Transform2D.IDENTITY
	var l := Line2D.new()
	l.transform = Transform2D.IDENTITY
	l.points = inv_parent * global_pts
	l.closed = closed
	l.width = src.width
	l.default_color = src.default_color
	l.joint_mode = src.joint_mode
	l.begin_cap_mode = src.begin_cap_mode
	l.end_cap_mode = src.end_cap_mode
	l.antialiased = src.antialiased
	l.texture = src.texture
	l.texture_mode = src.texture_mode
	l.gradient = src.gradient
	l.modulate = src.modulate
	l.z_index = src.z_index
	for m in src.get_meta_list():
		var ms := String(m)
		if ms == "brush_nodes":
			continue
		l.set_meta(m, src.get_meta(m))
	if src.width_curve != null:
		l.width_curve = _slice_width_curve(src, global_pts)
		if l.has_meta("stroke_profile"):   # se guarda en el archivo: el de su tramo
			var prof := PackedVector2Array()
			for i in l.width_curve.point_count:
				prof.append(l.width_curve.get_point_position(i))
			l.set_meta("stroke_profile", prof)
	l.name = String(src.name)
	BrushRender.attach(l)
	return l

static func _slice_width_curve(src: Line2D, piece_global: PackedVector2Array) -> Curve:
	var wc := src.width_curve
	if wc == null or piece_global.size() < 2 or src.points.size() < 2:
		return wc.duplicate() if wc else null
	var orig_g := src.global_transform * src.points
	var cum := PackedFloat32Array([0.0])
	var total := 0.0
	for i in range(1, orig_g.size()):
		total += orig_g[i].distance_to(orig_g[i - 1])
		cum.append(total)
	if total < 0.001:
		return wc.duplicate()
	var t0 := _nearest_arc_t(orig_g, cum, total, piece_global[0])
	var t1 := _nearest_arc_t(orig_g, cum, total, piece_global[piece_global.size() - 1])
	var lo := minf(t0, t1)
	var hi := maxf(t0, t1)
	if hi - lo < 0.01:
		return wc.duplicate()
	var out := Curve.new()
	var samples := 12
	for i in samples + 1:
		var u := float(i) / float(samples)
		out.add_point(Vector2(u, wc.sample(lerpf(lo, hi, u))))
	return out

static func _nearest_arc_t(pts: PackedVector2Array, cum: PackedFloat32Array, total: float, p: Vector2) -> float:
	var best_d := INF
	var best_s := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := q.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best_s = cum[i] + a.distance_to(q)
	return clampf(best_s / maxf(total, 0.001), 0.0, 1.0)

## Reduce miles de vértices teselados (de Cuchillo, Tijeras, Borrador o Contornear)
## al mínimo de nodos Bézier reales:
##  1) elimina puntos duplicados y colineales en tramos rectos (esquinas exactas);
##  2) si quedan tramos curvos densos (> 10 puntos), ajusta cúbicas Bézier limpias
##     con CurveFit respetando las esquinas, manteniendo alto rendimiento y sin deformar.
static func _simplify_to_curve(pts: PackedVector2Array, closed: bool) -> Curve2D:
	var clean := _remove_collinear(pts, closed, 0.25)
	if clean.size() < 2:
		var cv0 := Curve2D.new()
		for p in pts:
			cv0.add_point(p)
		return cv0
	# Solo dejar recto sin CurveFit si TODOS los vértices son esquinas vivas (polígono puro)
	if clean.size() <= 12 and _is_pure_polygon(clean, closed):
		var cv_raw := Curve2D.new()
		for p in clean:
			cv_raw.add_point(p)
		return cv_raw
	# Calcular tamaño para una tolerancia muy fina (conserva la curva exacta sin deformar)
	var bb := Rect2(clean[0], Vector2.ZERO)
	for p in clean:
		bb = bb.expand(p)
	var err := clampf(maxf(bb.size.x, bb.size.y) * 0.0015, 0.15, 0.45)
	var fitted: Curve2D = CurveFit.fit_closed(clean, err) if closed else CurveFit.fit(clean, err)
	if fitted != null and fitted.point_count >= (3 if closed else 2):
		return fitted
	var cv_fb := Curve2D.new()
	for p in clean:
		cv_fb.add_point(p)
	return cv_fb

## Devuelve true solo si cada vértice tiene un giro marcado (> 30°): es un polígono
## de lados rectos, no una curva muestreada.
static func _is_pure_polygon(pts: PackedVector2Array, closed: bool) -> bool:
	var n := pts.size()
	if n <= 2:
		return true
	var cos_lim := cos(deg_to_rad(30.0))
	var start := 0 if closed else 1
	var stop := n if closed else n - 1
	for i in range(start, stop):
		var a := pts[(i - 1 + n) % n]
		var b := pts[i]
		var c := pts[(i + 1) % n]
		var v0 := (b - a).normalized()
		var v1 := (c - b).normalized()
		if v0.dot(v1) > cos_lim:
			return false
	return true

static func _remove_collinear(pts: PackedVector2Array, closed: bool, eps: float) -> PackedVector2Array:
	var dedup := PackedVector2Array()
	for p in pts:
		if dedup.is_empty() or dedup[dedup.size() - 1].distance_to(p) > 0.15:
			dedup.append(p)
	if closed and dedup.size() > 2 and dedup[0].distance_to(dedup[dedup.size() - 1]) <= 0.15:
		dedup.remove_at(dedup.size() - 1)
	var n := dedup.size()
	if n <= 3:
		return dedup
	var out := PackedVector2Array()
	for i in n:
		if not closed and (i == 0 or i == n - 1):
			out.append(dedup[i])
			continue
		var a := dedup[(i - 1 + n) % n]
		var b := dedup[i]
		var c := dedup[(i + 1) % n]
		var ab := c - a
		var ab_len := ab.length()
		if ab_len < 0.0001:
			continue
		var perp := absf((b - a).cross(ab)) / ab_len
		# Si b está casi sobre el segmento a-c y entre a y c, es redundante
		var proj := (b - a).dot(ab) / (ab_len * ab_len)
		if perp > eps or proj < -0.01 or proj > 1.01:
			out.append(b)
	return out if out.size() >= (3 if closed else 2) else dedup

static func _outer(polys: Array) -> Array:
	return polys.filter(func(p) -> bool: return (p as PackedVector2Array).size() >= 3 and not Geometry2D.is_polygon_clockwise(p))

static func _norm(p: PackedVector2Array) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(p):
		var q := p.duplicate()
		q.reverse()
		return q
	return p

## CUCHILLO: piezas de `n` cortadas por `line` (global). [] si no lo cruza.
## Devuelve [[pts_or_Curve2D, closed], …].
static func knife_pieces(n: Node2D, line: PackedVector2Array) -> Array:
	if line.size() < 2:
		return []
	var lb := Rect2(line[0], Vector2.ZERO)
	for p in line:
		lb = lb.expand(p)
	if not lb.grow(2.0).intersects(global_bounds(n)):
		return []
	# Trazado Bézier ABIERTO sin efectos de forma: corte EXACTO por De Casteljau (cero deformación)
	if n is VectorPath and not is_closed(n) and _can_exact_curve_cut(n as VectorPath):
		var exact_open := _knife_open_bezier(n as VectorPath, line)
		if exact_open.size() >= 2:
			return exact_open
	var strip_polys := Geometry2D.offset_polyline(line, 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT)
	if strip_polys.is_empty():
		return []
	var out: Array = []
	var cut := false
	for poly in global_polys(n):
		if is_closed(n) and poly.size() >= 3:
			var parts: Array = [_norm(poly)]
			for strip in strip_polys:
				var next: Array = []
				for part in parts:
					next.append_array(_outer(Geometry2D.clip_polygons(part, strip)))
				parts = next
			if parts.size() >= 2:
				cut = true
			for part in parts:
				out.append([part, true])
		else:
			var segs: Array = [poly]
			for strip in strip_polys:
				var next2: Array = []
				for s in segs:
					next2.append_array(Geometry2D.clip_polyline_with_polygon(s, strip))
				segs = next2
			if segs.size() >= 2:
				cut = true
			for s in segs:
				if (s as PackedVector2Array).size() >= 2:
					out.append([s, false])
	return out if cut else []

## BORRADOR: piezas de `n` quitando la zona del trazo `stroke` de grosor
## `width` (global). null si no lo toca; [] si lo borra entero.
static func erase_pieces(n: Node2D, stroke: PackedVector2Array, width: float):
	if stroke.size() < 1:
		return null
	var pts := stroke
	if pts.size() == 1:
		pts = PackedVector2Array([stroke[0], stroke[0] + Vector2(0.01, 0)])
	var area := Geometry2D.offset_polyline(pts, width * 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)
	if area.is_empty():
		return null
	var ab := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		ab = ab.expand(p)
	if not ab.grow(width).intersects(global_bounds(n)):
		return null
	var touched := false
	var out: Array = []
	for poly in global_polys(n):
		if is_closed(n) and poly.size() >= 3:
			var parts: Array = [_norm(poly)]
			for a in area:
				var next: Array = []
				for part in parts:
					var res := Geometry2D.clip_polygons(part, a)
					if res.size() != 1 or res[0] != part:
						touched = true
					next.append_array(_outer(res))
				parts = next
			for part in parts:
				out.append([part, true])
		else:
			var segs: Array = [poly]
			for a in area:
				var next2: Array = []
				for s in segs:
					var res2 := Geometry2D.clip_polyline_with_polygon(s, a)
					if res2.size() != 1 or res2[0] != s:
						touched = true
					next2.append_array(res2)
				segs = next2
			for s in segs:
				if (s as PackedVector2Array).size() >= 2:
					out.append([s, false])
	if not touched:
		return null
	return out

## TIJERAS: el contorno de `n` cortado en el punto más cercano a `at`
## (global, a menos de `tol`). [] si no está cerca del contorno.
static func scissor_pieces(n: Node2D, at: Vector2, tol: float) -> Array:
	# Trazado Bézier (abierto o cerrado) sin efectos de forma: corte EXACTO De Casteljau
	# — conserva el 100 % de las curvas y tiradores originales sin añadir ni deformar nodos.
	if n is VectorPath and _can_exact_curve_cut(n as VectorPath):
		return _scissor_exact_bezier(n as VectorPath, at, tol)
	var best := INF
	var best_ring := -1
	var best_i := -1
	var best_p := Vector2.ZERO
	var polys := global_polys(n)
	var closed := is_closed(n)
	for ri in polys.size():
		var ring: PackedVector2Array = polys[ri]
		var m := ring.size()
		var segs := m if closed else m - 1
		for i in segs:
			var q := Geometry2D.get_closest_point_to_segment(at, ring[i], ring[(i + 1) % m])
			var d := q.distance_to(at)
			if d < best:
				best = d
				best_ring = ri
				best_i = i
				best_p = q
	if best > tol or best_ring < 0:
		return []
	var out: Array = []
	for ri in polys.size():
		var ring: PackedVector2Array = polys[ri]
		if ri != best_ring:
			out.append([ring, closed])
			continue
		var m := ring.size()
		if closed:
			# un trazado abierto que empieza y acaba en el corte
			var open := PackedVector2Array([best_p])
			for k in m:
				open.append(ring[(best_i + 1 + k) % m])
			open.append(best_p)
			out.append([open, false])
		else:
			var a := ring.slice(0, best_i + 1)
			a.append(best_p)
			var b := PackedVector2Array([best_p])
			b.append_array(ring.slice(best_i + 1))
			if a.size() >= 2:
				out.append([a, false])
			if b.size() >= 2:
				out.append([b, false])
	return out

## CONTORNEAR TRAZO: el borde como figura(s) rellena(s) del color del trazo.
## [[pts, closed, es_hueco]…] en global. [] si no tiene borde.
static func outline_pieces(n: Node2D) -> Array:
	var w := float(n.get("stroke_width")) if "stroke_width" in n else 0.0
	if w <= 0.0:
		return []
	var k := n.global_transform.get_scale().x
	var hw := w * 0.5 * k
	var join := int(n.get("stroke_join")) if "stroke_join" in n else 0
	var jt: int = [Geometry2D.JOIN_MITER, Geometry2D.JOIN_ROUND, Geometry2D.JOIN_SQUARE][clampi(join, 0, 2)]
	var out: Array = []
	for poly in global_polys(n):
		if is_closed(n) and poly.size() >= 3:
			var p := _norm(poly)
			var outer := _outer(Geometry2D.offset_polygon(p, hw, jt))
			var inner := _outer(Geometry2D.offset_polygon(p, -hw, jt))
			for o in outer:
				var ring: Array = [o]
				for i in inner:
					ring.append(i)
				out.append(ring)
		else:
			for o in _outer(Geometry2D.offset_polyline(poly, hw, jt, Geometry2D.END_BUTT)):
				out.append([o])
	return out

# ── CORTE EXACTO DE CASTELJAU PARA TRAZADOS BÉZIER (cero deformación) ───────

static func _can_exact_curve_cut(vp: VectorPath) -> bool:
	if vp == null or vp.curve == null or vp.curve.point_count < 2:
		return false
	if vp.has_method("has_shape_fx") and vp.has_shape_fx():
		return false
	return true

static func _seg_ctrl(cv: Curve2D, i: int) -> Array:
	var j := (i + 1) % cv.point_count
	var p0 := cv.get_point_position(i)
	var p3 := cv.get_point_position(j)
	return [p0, p0 + cv.get_point_out(i), p3 + cv.get_point_in(j), p3]

static func _bez(c: Array, t: float) -> Vector2:
	var u := 1.0 - t
	return c[0] * u * u * u + c[1] * 3.0 * u * u * t + c[2] * 3.0 * u * t * t + c[3] * t * t * t

static func _de_casteljau(c: Array, t: float) -> Dictionary:
	var p0: Vector2 = c[0]
	var p1: Vector2 = c[1]
	var p2: Vector2 = c[2]
	var p3: Vector2 = c[3]
	var q0 := p0.lerp(p1, t)
	var q1 := p1.lerp(p2, t)
	var q2 := p2.lerp(p3, t)
	var r0 := q0.lerp(q1, t)
	var r1 := q1.lerp(q2, t)
	var sp := r0.lerp(r1, t)
	return {
		"pt": sp,
		"left_out": q0 - p0,
		"mid_in": r0 - sp,
		"mid_out": r1 - sp,
		"right_in": q2 - p3,
	}

## TIJERAS exactas sobre un VectorPath: parte la cúbica en el punto más cercano
## mediante De Casteljau conservando exactamente la curva original y sus tiradores.
static func _scissor_exact_bezier(vp: VectorPath, at_global: Vector2, tol_global: float) -> Array:
	var cv := vp.curve
	var n := cv.point_count
	var closed := is_closed(vp)
	var num_segs := n if closed else n - 1
	var inv_xf := vp.global_transform.affine_inverse()
	var at_loc := inv_xf * at_global
	var sc := maxf(vp.global_transform.get_scale().length() * 0.70710678, 0.0001)
	var tol_loc := tol_global / sc

	var best_seg := -1
	var best_t := 0.5
	var best_d2 := INF
	for i in num_segs:
		var c := _seg_ctrl(cv, i)
		for s in 33:
			var tv := float(s) / 32.0
			var d2 := at_loc.distance_squared_to(_bez(c, tv))
			if d2 < best_d2:
				best_d2 = d2
				best_seg = i
				best_t = tv
	if best_seg < 0:
		return []
	var c_best := _seg_ctrl(cv, best_seg)
	var lo := maxf(best_t - 1.0 / 32.0, 0.0)
	var hi := minf(best_t + 1.0 / 32.0, 1.0)
	for _it in 16:
		var m1 := lerpf(lo, hi, 1.0 / 3.0)
		var m2 := lerpf(lo, hi, 2.0 / 3.0)
		if at_loc.distance_squared_to(_bez(c_best, m1)) < at_loc.distance_squared_to(_bez(c_best, m2)):
			hi = m2
		else:
			lo = m1
	best_t = clampf((lo + hi) * 0.5, 0.001, 0.999)
	if at_loc.distance_to(_bez(c_best, best_t)) > tol_loc:
		return []

	var sp := _de_casteljau(c_best, best_t)
	if closed:
		# Un trazado abierto que empieza y acaba en el corte exacto, conservando TODAS las curvas
		var out_cv := Curve2D.new()
		out_cv.add_point(sp["pt"], Vector2.ZERO, sp["mid_out"])
		var j := (best_seg + 1) % n
		for step in n:
			var idx := (j + step) % n
			var p := cv.get_point_position(idx)
			var hin: Vector2 = sp["right_in"] if step == 0 else cv.get_point_in(idx)
			var hout: Vector2 = sp["left_out"] if step == n - 1 else cv.get_point_out(idx)
			out_cv.add_point(p, hin, hout)
		out_cv.add_point(sp["pt"], sp["mid_in"], Vector2.ZERO)
		return [[out_cv, false]]
	else:
		var a_cv := Curve2D.new()
		for i in best_seg + 1:
			var p := cv.get_point_position(i)
			var hin: Vector2 = cv.get_point_in(i) if i > 0 else Vector2.ZERO
			var hout: Vector2 = sp["left_out"] if i == best_seg else cv.get_point_out(i)
			a_cv.add_point(p, hin, hout)
		a_cv.add_point(sp["pt"], sp["mid_in"], Vector2.ZERO)

		var b_cv := Curve2D.new()
		b_cv.add_point(sp["pt"], Vector2.ZERO, sp["mid_out"])
		for i in range(best_seg + 1, n):
			var p := cv.get_point_position(i)
			var hin: Vector2 = sp["right_in"] if i == best_seg + 1 else cv.get_point_in(i)
			var hout: Vector2 = cv.get_point_out(i) if i < n - 1 else Vector2.ZERO
			b_cv.add_point(p, hin, hout)
		return [[a_cv, false], [b_cv, false]]

## CUCHILLO exacto sobre un VectorPath abierto: encuentra los cruces exactos
## entre la línea del cuchillo y cada cúbica y parte con De Casteljau.
static func _knife_open_bezier(vp: VectorPath, line_global: PackedVector2Array) -> Array:
	var inv_xf := vp.global_transform.affine_inverse()
	var line_loc := inv_xf * line_global
	var cv := vp.curve
	var n := cv.point_count
	var hits: Array = []   # [{seg, t}]
	const SUB := 32
	for i in range(n - 1):
		var c := _seg_ctrl(cv, i)
		var prev_p := _bez(c, 0.0)
		for s in range(1, SUB + 1):
			var t1 := float(s) / float(SUB)
			var cur_p := _bez(c, t1)
			var t0 := float(s - 1) / float(SUB)
			for k in range(line_loc.size() - 1):
				var inter = Geometry2D.segment_intersects_segment(prev_p, cur_p, line_loc[k], line_loc[k + 1])
				if inter != null:
					var seg_len := prev_p.distance_to(cur_p)
					var frac := (prev_p.distance_to(inter as Vector2) / seg_len) if seg_len > 0.0001 else 0.5
					var t_hit := clampf(lerpf(t0, t1, frac), 0.002, 0.998)
					# Evitar duplicados muy juntos
					var dup := false
					for h in hits:
						if int(h["seg"]) == i and absf(float(h["t"]) - t_hit) < 0.01:
							dup = true
							break
					if not dup:
						hits.append({"seg": i, "t": t_hit})
			prev_p = cur_p
	if hits.is_empty():
		return []
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["seg"]) != int(b["seg"]):
			return int(a["seg"]) < int(b["seg"])
		return float(a["t"]) < float(b["t"])
	)
	# Partir secuencialmente desde el último corte hacia el primero
	var working := cv.duplicate() as Curve2D
	var pieces: Array = []
	for hi in range(hits.size() - 1, -1, -1):
		var seg_i: int = int(hits[hi]["seg"])
		var tv: float = float(hits[hi]["t"])
		var split := _split_open_curve(working, seg_i, tv)
		working = split[0]
		pieces.push_front([split[1], false])
	pieces.push_front([working, false])
	return pieces

static func _split_open_curve(cv: Curve2D, seg_i: int, t: float) -> Array:
	var n := cv.point_count
	var c := _seg_ctrl(cv, seg_i)
	var sp := _de_casteljau(c, t)
	var left_cv := Curve2D.new()
	for i in seg_i + 1:
		var p := cv.get_point_position(i)
		var hin: Vector2 = cv.get_point_in(i) if i > 0 else Vector2.ZERO
		var hout: Vector2 = sp["left_out"] if i == seg_i else cv.get_point_out(i)
		left_cv.add_point(p, hin, hout)
	left_cv.add_point(sp["pt"], sp["mid_in"], Vector2.ZERO)

	var right_cv := Curve2D.new()
	right_cv.add_point(sp["pt"], Vector2.ZERO, sp["mid_out"])
	for i in range(seg_i + 1, n):
		var p := cv.get_point_position(i)
		var hin: Vector2 = sp["right_in"] if i == seg_i + 1 else cv.get_point_in(i)
		var hout: Vector2 = cv.get_point_out(i) if i < n - 1 else Vector2.ZERO
		right_cv.add_point(p, hin, hout)
	return [left_cv, right_cv]
