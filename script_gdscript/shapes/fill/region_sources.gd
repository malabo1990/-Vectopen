# =============================================================================
# RUTA: res://script_gdscript/shapes/fill/region_sources.gd
# QUÉ LÍNEAS CUENTAN en el Relleno inteligente: los objetos de la página, en
# orden de dibujo, separados en LÍMITES (trazos, trazados y figuras) y lo que
# TAPA (rellenos e imágenes). Da también las hebras de cada objeto; las de los
# trazos de pincel, que traen cientos de puntos, se pasan una sola vez a pocas
# curvas y se guardan hasta que cambien.
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")
const Simplify = preload("res://script_gdscript/shapes/paths/path_simplify.gd")
const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const Patterns = preload("res://script_gdscript/shapes/patterns.gd")

const META := "smart_fill"
const BRUSH_FIT := 0.15      # px: lo que se puede apartar la curva del trazo de pincel
const KEEP := 4000           # hebras guardadas
static var _next := 0

static var _cache := {}      # id → [firma, transform, hebras]

static func is_fill(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

## La página (artboard) de un objeto, o el nodo más alto si no hay.
static func page_of(n: Node) -> Node2D:
	var p := n
	var top := n as Node2D
	while p != null and p is Node2D:
		top = p as Node2D
		if "artboard_size" in p:
			break
		p = p.get_parent()
	return top

# ── objetos de la página ─────────────────────────────────────────────────────
## {"lines": [objeto…], "covers": [objeto…]} en orden de dibujo.
static func of_page(page: Node, only: Array = []) -> Dictionary:
	var out := {"lines": [], "covers": []}
	if page:
		_walk(page, only, only.is_empty(), out)
	return out

static func _walk(n: Node, only: Array, all: bool, out: Dictionary) -> void:
	for c in n.get_children():
		if not (c is Node2D) or not (c as Node2D).visible or String(c.name) in ["StrokeRender", "Contorno_Stroke", "Render_Visual"]:
			continue
		var take := all or c in only
		if PathCut.editable(c):
			if paints_area(c):
				out["covers"].append(c)
			if take and not is_fill(c):
				out["lines"].append(c)
		elif c is Sprite2D and (c as Sprite2D).texture:
			out["covers"].append(c)
		elif String(c.get_meta("shape_type", "")) == "group":
			_walk(c, only, take, out)

## ¿Tiene un relleno que tapa lo de debajo?
static func paints_area(n: Node) -> bool:
	if n is Line2D or not PathCut.is_closed(n):
		return false
	if n.has_method("has_gradient_fill") and n.has_gradient_fill():
		return true
	return ("fill_color" in n and (n.get("fill_color") as Color).a > 0.02) or not Patterns.fill_of(n).is_empty()

## Medio grosor visible del trazo, en global (0: sin trazo).
static func half_width(n: Node2D) -> float:
	var w := 0.0
	var align := 0
	if n is Line2D:
		w = (n as Line2D).width
	elif "stroke_width" in n and (n.get("stroke_color") as Color).a > 0.02:
		w = float(n.get("stroke_width"))
		align = int(n.get("stroke_align")) if "stroke_align" in n else 0
	return w * 0.5 * absf(n.global_transform.get_scale().x) if align == 0 else 0.0

# ── hebras ───────────────────────────────────────────────────────────────────
## Hebras de un objeto (globales), con su medio grosor ("half").
static func strands_of(n: Node2D) -> Array:
	var key := shape_key(n)
	var xf := n.global_transform
	var id := n.get_instance_id()
	var had: Array = _cache.get(id, [])
	if not had.is_empty() and had[0] == key and had[1] == xf:
		return had[2]
	var out: Array = []
	if n is Line2D and (n as Line2D).points.size() > 3:
		var l := n as Line2D
		var pts := l.points
		var closed := l.closed or pts[0].is_equal_approx(pts[pts.size() - 1]) and pts.size() > 8
		var k := maxf(absf(xf.get_scale().x), 0.001)
		var c := Simplify.points_to_curve(pts, closed, clampf(BRUSH_FIT, l.width * 0.02, l.width * 0.2) / k)
		var st := X.strand(X.nodes_of(c, xf), closed)
		st["node"] = n
		st["ring"] = 0
		out = [st] if int(st["n"]) >= 1 else []
	else:
		out = Trim.strands_of(n)
	var half := half_width(n)
	for st in out:
		st["half"] = half
		_next += 1
		st["uid"] = _next   # nueva cada vez que cambia: region_map.gd recuerda sus cruces
		st["hits"] = {}
	if _cache.size() > KEEP:
		_cache.clear()
	_cache[id] = [key, xf, out]
	return out

static func strands(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		out.append_array(strands_of(n))
	return out

## Firma de la GEOMETRÍA de un objeto (sin su sitio ni su color).
static func shape_key(n: Node2D) -> int:
	var fx: Variant = n.get("effects") if PathFx.node_has(n) else null
	if n is Line2D:
		return hash([(n as Line2D).points, (n as Line2D).closed, (n as Line2D).width, fx])
	var h: Array = [fx, n.get("stroke_width"), n.get("stroke_align"), (n.get("stroke_color") as Color).a > 0.02 if "stroke_color" in n else false]
	if n is VectorPath:
		h.append((n as VectorPath).closed)
		for c in [(n as VectorPath).curve] + (n as VectorPath).subpaths:
			h.append(curve_key(c))
	else:
		for ring in (n.get_evaluated_geometry() if n.has_method("get_evaluated_geometry") else []):
			h.append(ring)
	return hash(h)

static func curve_key(c: Curve2D) -> int:
	if c == null:
		return 0
	var h := PackedVector2Array()
	for i in c.point_count:
		h.append(c.get_point_position(i))
		h.append(c.get_point_in(i))
		h.append(c.get_point_out(i))
	return hash(h)

## ¿El punto (global) cae dentro de lo que pinta `n`?
static func covers_point(n: Node2D, p: Vector2) -> bool:
	if n is Sprite2D:
		return (n as Sprite2D).get_rect().has_point((n as Sprite2D).to_local(p))
	if not Trim.rough_box(n).grow(1.0).has_point(p):
		return false
	var inside := false
	for ring in PathCut.global_polys(n):
		if Geometry2D.is_point_in_polygon(p, ring):
			inside = not inside
	return inside
