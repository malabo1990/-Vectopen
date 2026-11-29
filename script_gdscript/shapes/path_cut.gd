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
const STYLE_KEYS := ["fill_color", "stroke_color", "stroke_width", "stroke_join", "stroke_style",
	"stroke_dash_len", "stroke_dash_gap", "fill_gradient", "fill_gradient_type", "fill_gradient_angle",
	"stroke_gradient", "stroke_align"]

## ¿Se puede editar como trazado? (figuras y trazados, no textos ni imágenes)
static func editable(n: Node) -> bool:
	if not is_instance_valid(n) or not (n is Node2D):
		return false
	if n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
		return false
	if String(n.get_meta("shape_type", "")) in ["light", "group"]:
		return false
	return (n is VectorShape or n is VectorPath) and n.has_method("get_evaluated_geometry")

static func is_closed(n: Node) -> bool:
	if n is VectorPath:
		return bool(n.get("closed")) or PathFx._offset_closes(n)
	if "closed" in n:
		return bool(n.get("closed"))
	return true

## Contornos del objeto en coordenadas globales (con sus efectos de forma).
static func global_polys(n: Node2D) -> Array:
	var xf := n.global_transform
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

## Pieza nueva (trazado) con el estilo de `src`, en el mismo padre.
static func make_piece(src: Node2D, global_pts: PackedVector2Array, closed: bool) -> VectorPath:
	var parent := src.get_parent() as Node2D
	var inv := parent.global_transform.affine_inverse() if parent else Transform2D.IDENTITY
	var local := inv * global_pts
	var c := Vector2.ZERO
	for p in local:
		c += p
	c /= maxf(local.size(), 1)
	var path := VectorPath.new()
	var cv := Curve2D.new()
	for p in local:
		cv.add_point(p - c)
	path.curve = cv
	path.closed = closed and local.size() >= 3
	path.position = c
	for k in STYLE_KEYS:
		if k in src and k in path:
			path.set(k, src.get(k))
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

static func _outer(polys: Array) -> Array:
	return polys.filter(func(p) -> bool: return (p as PackedVector2Array).size() >= 3 and not Geometry2D.is_polygon_clockwise(p))

static func _norm(p: PackedVector2Array) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(p):
		var q := p.duplicate()
		q.reverse()
		return q
	return p

## CUCHILLO: piezas de `n` cortadas por `line` (global). [] si no lo cruza.
## Devuelve [[pts, closed], …].
static func knife_pieces(n: Node2D, line: PackedVector2Array) -> Array:
	if line.size() < 2:
		return []
	var lb := Rect2(line[0], Vector2.ZERO)
	for p in line:
		lb = lb.expand(p)
	if not lb.grow(2.0).intersects(global_bounds(n)):
		return []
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
