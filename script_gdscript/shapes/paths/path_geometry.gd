# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_geometry.gd
# GEOMETRÍA DE TRAZADOS sobre objetos del documento: lo que comparten la API
# (que lo aplica) y el panel (que lo enseña antes de aplicarlo).
# Aquí no se cambia nada: solo se calcula.
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Offset = preload("res://script_gdscript/shapes/paths/path_offset.gd")
const Simplify = preload("res://script_gdscript/shapes/paths/path_simplify.gd")
const Smooth = preload("res://script_gdscript/shapes/paths/path_smooth.gd")
const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")
const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")

## Contornos de un objeto en global, aplanados muy finos para desplazarlos.
static func rings_of(n: Node2D, bare: bool = false) -> Array:
	return Trim.strands_of(n, bare).map(func(st: Dictionary) -> PackedVector2Array:
		if st.has("poly"):
			return st["pts"]
		return X.strand(st["nodes"], st["closed"], Offset.FLAT)["pts"])

## Contorno desplazado de `n`, en global: {"closed", "curves": [Curve2D…]}
## (en un cerrado, los contornos de dentro son huecos). opts: join 0 pico ·
## 1 redonda · 2 bisel, miter, side 0 los dos · 1 izquierda · 2 derecha y
## cap 0 redondo · 1 recto · 2 cuadrado (los dos últimos, solo en abiertos),
## reverse (sentido contrario), bare (sin contar sus efectos de forma).
static func offset_of(n: Node2D, d: float, opts: Dictionary = {}) -> Dictionary:
	var bare := bool(opts.get("bare", false))
	var closed: bool = bool(n.get("closed")) if bare and "closed" in n else bare or PathCut.is_closed(n)
	var out := Offset.curves(rings_of(n, bare), closed, d, opts)
	if bool(opts.get("reverse", false)):
		out["curves"] = out["curves"].map(func(c: Curve2D) -> Curve2D: return reversed(c))
	return out

static func reversed(c: Curve2D) -> Curve2D:
	var r := Curve2D.new()
	for i in range(c.point_count - 1, -1, -1):
		r.add_point(c.get_point_position(i), c.get_point_out(i), c.get_point_in(i))
	return r

## Objeto nuevo con el contorno desplazado y el estilo de `n` (sin meterlo en
## la página), o null si no queda nada.
static func offset_node(n: Node2D, d: float, opts: Dictionary = {}) -> Node2D:
	var got := offset_of(n, d, opts)
	var curves: Array = got["curves"]
	if curves.is_empty():
		return null
	var node: Node2D
	if n is Line2D:   # pincel: sigue siendo pincel (una pieza por contorno, la mayor)
		curves.sort_custom(func(a: Curve2D, b: Curve2D) -> bool: return a.get_baked_length() > b.get_baked_length())
		var st := X.strand(X.nodes_of(curves[0]), got["closed"], 0.05)
		node = PathCut.make_piece(n, st["pts"], got["closed"])
	else:
		var back := n.global_transform.affine_inverse()
		var path := PathCut.make_piece(n, X.curve_of(X.nodes_of(curves[0]), back), got["closed"]) as VectorPath
		var par := n.get_parent() as Node2D
		var to_path := Transform2D(0.0, -path.position) * (par.global_transform.affine_inverse() if par else Transform2D.IDENTITY)
		var subs: Array[Curve2D] = []
		for i in range(1, curves.size()):
			subs.append(X.curve_of(X.nodes_of(curves[i]), to_path))
		if not subs.is_empty():
			path.subpaths = subs
			path.fill_rule = 0
		node = path
	return node

## «Expandir» cuando el único efecto de forma es «Desplazar»: se calcula desde
## las curvas del objeto (pocos nodos) y no desde lo ya aplanado. null si no.
static func expand_offset(n: Node2D) -> Node2D:
	var fxs: Array = PathCut.PathFx.active(n.get("effects") if "effects" in n else [])
	if fxs.size() != 1 or String(fxs[0]["type"]) != "Offset Path" or not PathCut.PathFx.group_chain(n).is_empty() \
			or n.has_meta("envelope_warp") or n.has_meta("topology_deform"):
		return null
	var o: Dictionary = PathCut.PathFx.defaults("Offset Path").merged(fxs[0], true)
	o["bare"] = true
	# el efecto trabaja en el espacio del objeto; con escala, no es lo mismo
	var s := n.global_transform.get_scale().abs()
	if absf(s.x - s.y) > 0.001 * s.x:
		return null
	return offset_node(n, float(o["distance"]) * s.x, o)

## ¿Se puede suavizar? Trazados Bézier y trazos de pincel sueltos.
static func can_smooth(n: Node) -> bool:
	return PathCut.editable(n) and (n is VectorPath or n is Line2D)

## Trazado o trazo de pincel suavizado, sin aplicarlo: como `simplified`. Los
## contornos que ya eran lisos salen igual; "changed" dice si cambia alguno.
static func smoothed(n: Node2D, amount: float, opts: Dictionary = {}) -> Dictionary:
	var out := {"curves": [], "before": 0, "after": 0, "error": 0.0, "changed": false}
	var rs: Array = []
	if n is Line2D:
		rs.append(Smooth.smooth_points((n as Line2D).points, (n as Line2D).closed, amount, opts))
	else:
		var p := n as VectorPath
		for c in [p.curve] + p.subpaths:
			if c != null:
				var r := Smooth.smooth(c, p.closed, amount, opts)
				if r["curve"] == c:
					r["same"] = true
				rs.append(r)
	for r in rs:
		if r["curve"] != null:
			out["curves"].append(r["curve"])
			out["changed"] = out["changed"] or not r.has("same")
		out["before"] += r["before"]
		out["after"] += r["after"]
		out["error"] = maxf(out["error"], r["error"])
	return out

## Puntos de un trazo de pincel para la curva `c`, cerrados como los de antes.
static func brush_points(l: Line2D, c: Curve2D) -> PackedVector2Array:
	if not l.closed:
		return StrokeGeom.curve_points(c)
	var ring := c.duplicate() as Curve2D
	ring.add_point(c.get_point_position(0), c.get_point_in(0))
	var pts := StrokeGeom.curve_points(ring)
	if not l.points[0].is_equal_approx(l.points[l.points.size() - 1]):
		pts.remove_at(pts.size() - 1)
	return pts

## Trazado simplificado, sin aplicarlo: {"curves", "before", "after", "error"}
## (curvas en el espacio de `p`; el error, en px del objeto).
static func simplified(p: VectorPath, tolerance: float, opts: Dictionary = {}) -> Dictionary:
	var out := {"curves": [], "before": 0, "after": 0, "error": 0.0}
	for c in [p.curve] + p.subpaths:
		if c == null:
			continue
		var r := Simplify.simplify(c, p.closed, maxf(tolerance, 0.02), opts)
		out["curves"].append(r["curve"])
		out["before"] += r["before"]
		out["after"] += r["after"]
		out["error"] = maxf(out["error"], r["error"])
	return out
