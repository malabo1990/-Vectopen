# =============================================================================
# RUTA: res://script_gdscript/canvas/bulk_geom.gd
# LOTES (documentos de cientos de miles de figuras): qué figuras pueden ir en
# un lote y su geometría como TRIÁNGULOS sueltos ya listos para la GPU.
#
# Una figura SENCILLA (rectángulo, elipse, estrella, polígono o trazado con
# relleno y trazo de un color, sin efectos, degradados, máscaras ni hijos) no
# necesita un nodo de Godot para verse: basta con sus triángulos. Un nodo por
# figura cuesta ~13 KB y ~25 µs por fotograma en el motor; en un lote la figura
# son sus datos comprimidos (~60 B) y unos triángulos en la GPU.
#
# Geometría SIN NODOS (se puede calcular en varios hilos a la vez):
#  · rectángulo, estrella y polígono: las mismas fórmulas que sus figuras;
#  · elipse: tantos lados como pida su tamaño EN PANTALLA (`lod` = píxeles
#    por unidad al construir); al acercarse, el bloque se rehace más fino;
#  · trazados: los puntos y el relleno con las funciones estáticas de
#    VectorPath / StrokeGeom (sin estado compartido: también en hilos);
#  · contorno: uniones a inglete (con su límite), redondas o en bisel, como
#    StrokeGeom, sin pasar por la malla general.
# Caché por forma: mil rectángulos iguales se calculan una vez.
# =============================================================================
extends RefCounted

const SG = preload("res://script_gdscript/shapes/stroke_geom.gd")
const FlatFill = preload("res://script_gdscript/shapes/flat_fill.gd")

## Figuras seguidas a partir de las cuales se agrupan en lotes.
const MIN_RUN := 256
## Figuras por bloque de dibujo (un nodo y una malla por bloque).
const TILE := 512
## Lado del contorno de una elipse en pantalla (px) al elegir sus lados.
const SEG_PX := 2.5

## Claves que puede tener una figura de lote (cualquier otra → nodo normal).
const COMMON := {"name": 1, "pos": 1, "rot": 1, "scale": 1, "visible": 1, "kind": 1,
	"fill": 1, "stroke": 1, "stroke_w": 1, "stroke_join": 1, "stroke_miter_limit": 1}
const KIND_KEYS := {
	"rect": {"size": 1, "corner": 1},
	"circle": {"size": 1, "shape_mode": 1, "start_angle_deg": 1, "end_angle_deg": 1, "inner_radius_ratio": 1},
	"star": {"size": 1, "points_count": 1, "inner_radius_ratio": 1, "corner_radius": 1,
		"inner_corner_radius": 1, "star_angle": 1},
	"poly": {"verts": 1, "closed": 1, "corner_radius": 1, "poly_angle": 1, "poly_aspect": 1,
		"radius": 1, "regular": 1, "sides": 1},
	"path": {"pts": 1, "in": 1, "out": 1, "path_closed": 1},
}

static var enabled := OS.get_environment("VECTOPEN_BULK") != "0"
static var _ser = null
static var _cache := {}

static func ser():
	if _ser == null:
		_ser = load("res://scripts/canvas/canvas_serializer.gd")
	return _ser

## ¿Puede esta figura (diccionario del serializador) ir en un lote?
static func eligible(d: Dictionary) -> bool:
	var kind := String(d.get("kind", ""))
	var kk: Dictionary = KIND_KEYS.get(kind, {})
	if kk.is_empty() or not bool(d.get("visible", true)):
		return false
	for k in d:
		if not (COMMON.has(k) or kk.has(k)):
			return false
	match kind:
		"rect":
			return is_zero_approx(float(d.get("corner", 0.0)))
		"circle":
			return String(d.get("shape_mode", "whole")) == "whole"
		"star":
			return is_zero_approx(float(d.get("corner_radius", 0.0))) and float(d.get("inner_corner_radius", -1.0)) <= 0.0
		"poly":
			return is_zero_approx(float(d.get("corner_radius", 0.0))) and not bool(d.get("regular", false))
	return true

## Cuántas figuras seguidas desde `from` pueden ir en un lote.
static func run_length(elements: Array, from: int, max_len: int = 1 << 30) -> int:
	var i := from
	var stop := mini(elements.size(), from + max_len)
	while i < stop and elements[i] is Dictionary and eligible(elements[i]):
		i += 1
	return i - from

## ¿Su geometría se calcula en el hilo principal? Ya ninguna: los trazados
## usan solo funciones estáticas sin estado compartido.
static func main_thread_only(_d: Dictionary) -> bool:
	return false

## Transformación de la figura (como Node2D: giro, escala, posición).
static func xform(d: Dictionary) -> Transform2D:
	var p = d.get("pos", [0, 0])
	var s = d.get("scale", [1, 1])
	return Transform2D(float(d.get("rot", 0.0)), Vector2(float(s[0]), float(s[1])), 0.0, Vector2(float(p[0]), float(p[1])))

static func _col(a) -> Color:
	if a is Array and (a as Array).size() >= 3:
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if (a as Array).size() > 3 else 1.0)
	return Color.WHITE

static func _v2(a, def := Vector2.ZERO) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() >= 2 else def

## Lados de una elipse de semiejes `half` vista a `lod` píxeles por unidad.
static func circle_segments(half: Vector2, lod: float) -> int:
	var r_px := maxf(half.x, half.y) * lod
	return clampi(int(ceil(TAU * r_px / SEG_PX)), 12, 128)

## Clave de la FORMA (lo que no depende de posición ni color); "" = sin caché.
static func _shape_key(d: Dictionary, lod: float) -> String:
	var kind := String(d.get("kind", ""))
	if kind == "path" or kind == "poly":
		return ""
	var parts := [kind, d.get("stroke_w", 0.0), d.get("stroke_join", 0), d.get("stroke_miter_limit", 4.0), d.get("size")]
	match kind:
		"circle":
			parts.append(circle_segments(_v2(d.get("size"), Vector2(40, 40)) * 0.5, lod))
		"star":
			parts.append_array([d.get("points_count"), d.get("inner_radius_ratio"), d.get("star_angle")])
	return str(parts)

## Geometría LOCAL: [relleno (triángulos sueltos), trazo (triángulos
## sueltos), caja local]. `cache`: diccionario propio de cada hilo.
static func local_geom(d: Dictionary, lod: float = 1.0, cache = null) -> Array:
	var c: Dictionary = _cache if cache == null else cache
	var key := _shape_key(d, lod)
	if key != "" and c.has(key):
		return c[key]
	var g := compute(d, lod)
	if key != "":
		if c.size() > 50000:
			c.clear()
		c[key] = g
	return g

# ── contornos (anillos) ─────────────────────────────────────────────────────
static func ring_of(d: Dictionary, lod: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	match String(d.get("kind", "")):
		"rect":
			var h := _v2(d.get("size"), Vector2(40, 40)) * 0.5
			out = PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)])
		"circle":
			var h := _v2(d.get("size"), Vector2(40, 40)) * 0.5
			if h.x <= 0.0 or h.y <= 0.0:
				return out
			var n := circle_segments(h, lod)
			out.resize(n)
			for i in n:
				var a := TAU * i / n
				out[i] = Vector2(cos(a) * h.x, sin(a) * h.y)
		"star":
			var h := _v2(d.get("size"), Vector2(50, 50)) * 0.5
			var total := int(d.get("points_count", 5)) * 2
			var inner := float(d.get("inner_radius_ratio", 0.382))
			var off := deg_to_rad(float(d.get("star_angle", 0.0))) - PI / 2.0
			out.resize(total)
			for i in total:
				var a := i * (TAU / float(total)) + off
				var rr := 1.0 if i % 2 == 0 else inner
				out[i] = Vector2(cos(a) * h.x * rr, sin(a) * h.y * rr)
		"poly":
			for v in d.get("verts", []):
				out.append(_v2(v))
	return out

static func _soup(idx: PackedInt32Array, pts: PackedVector2Array, out: PackedVector2Array) -> void:
	var n := out.size()
	out.resize(n + idx.size())
	for i in idx.size():
		out[n + i] = pts[idx[i]]

static func _fill_soup(poly: PackedVector2Array, out: PackedVector2Array, convex := false) -> void:
	var n := poly.size()
	if n < 3:
		return
	if convex:   # abanico: sin triangular
		var base := out.size()
		out.resize(base + (n - 2) * 3)
		var p0 := poly[0]
		for i in range(1, n - 1):
			var k := base + (i - 1) * 3
			out[k] = p0
			out[k + 1] = poly[i]
			out[k + 2] = poly[i + 1]
		return
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.size() >= 3:
		_soup(idx, poly, out)
		return
	for p in FlatFill.triangulable_polys(poly):
		_soup(Geometry2D.triangulate_polygon(p), p, out)

## Contorno de ancho `w` a lo largo de `ring` (cerrado o abierto, extremos
## planos) con unión a inglete (límite `miter`), redonda o en bisel.
static func stroke_soup(ring: PackedVector2Array, closed: bool, w: float, join: int, miter: float, out: PackedVector2Array) -> void:
	var pts := PackedVector2Array()
	for p in ring:   # sin puntos repetidos
		if pts.is_empty() or pts[pts.size() - 1].distance_squared_to(p) > 1e-10:
			pts.append(p)
	if closed and pts.size() > 2 and pts[0].distance_squared_to(pts[pts.size() - 1]) <= 1e-10:
		pts.resize(pts.size() - 1)
	var n := pts.size()
	if w <= 0.0 or n < 2:
		return
	var h := w * 0.5
	var lim := maxf(miter, 1.0)
	# normal de cada tramo
	var segs := n if closed else n - 1
	var nor := PackedVector2Array()
	nor.resize(segs)
	for i in segs:
		nor[i] = (pts[(i + 1) % n] - pts[i]).normalized().orthogonal()
	# puntos de cada lado en cada vértice: [izquierda_entrada, izquierda_salida, derecha_entrada, derecha_salida]
	var L_in := PackedVector2Array(); var L_out := PackedVector2Array()
	var R_in := PackedVector2Array(); var R_out := PackedVector2Array()
	L_in.resize(n); L_out.resize(n); R_in.resize(n); R_out.resize(n)
	for i in n:
		var p := pts[i]
		var has_prev := closed or i > 0
		var has_next := closed or i < n - 1
		var n0: Vector2 = nor[(i - 1 + segs) % segs] if has_prev else nor[0]
		var n1: Vector2 = nor[i % segs] if has_next else nor[segs - 1]
		if not has_prev:
			n0 = n1
		if not has_next:
			n1 = n0
		var m := n0 + n1
		var ml := m.length()
		var cos_h := n0.dot(n1)
		if ml < 1e-6:   # vuelta atrás: bisel
			L_in[i] = p + n0 * h; L_out[i] = p + n1 * h
			R_in[i] = p - n0 * h; R_out[i] = p - n1 * h
			continue
		m /= ml
		var d := h / maxf(m.dot(n1), 1e-6)
		var outer_left := n0.cross(n1) > 0.0   # giro hacia −normal: el exterior es +normal
		var miter_ok := join == 0 and d / h <= lim
		if cos_h > 0.9999 or miter_ok:
			L_in[i] = p + m * d; L_out[i] = L_in[i]
			R_in[i] = p - m * d; R_out[i] = R_in[i]
		else:
			# lado interior: inglete (corte); exterior: bisel o redondo
			var inner_d := minf(d, h * lim * 4.0)
			if outer_left:
				R_in[i] = p - m * inner_d; R_out[i] = R_in[i]
				L_in[i] = p + n0 * h; L_out[i] = p + n1 * h
			else:
				L_in[i] = p + m * inner_d; L_out[i] = L_in[i]
				R_in[i] = p - n0 * h; R_out[i] = p - n1 * h
	var k := out.size()
	out.resize(k + segs * 6)
	for i in segs:
		var j := (i + 1) % n
		var a := L_out[i]; var b := R_out[i]; var c := L_in[j]; var e := R_in[j]
		out[k] = a; out[k + 1] = c; out[k + 2] = e
		out[k + 3] = a; out[k + 4] = e; out[k + 5] = b
		k += 6
	# uniones (bisel / redondo) en el lado exterior
	for i in n:
		if L_in[i] == L_out[i] and R_in[i] == R_out[i]:
			continue
		if not closed and (i == 0 or i == n - 1):
			continue
		var p := pts[i]
		var a2: Vector2; var b2: Vector2
		if L_in[i] != L_out[i]:
			a2 = L_in[i]; b2 = L_out[i]
		else:
			a2 = R_in[i]; b2 = R_out[i]
		if join == 1:   # redonda: abanico
			var a0 := (a2 - p).angle()
			var da := wrapf((b2 - p).angle() - a0, -PI, PI)
			var steps := clampi(int(ceil(absf(da) / 0.35)), 1, 16)
			var prev := a2
			for s in range(1, steps + 1):
				var q := p + Vector2.from_angle(a0 + da * s / steps) * h
				out.append_array([p, prev, q])
				prev = q
		else:
			out.append_array([p, a2, b2])

## Calcula la geometría local (sin caché).
static func compute(d: Dictionary, lod: float = 1.0) -> Array:
	var fill := PackedVector2Array()
	var stroke := PackedVector2Array()
	var w := float(d.get("stroke_w", 0.0))
	var join := int(d.get("stroke_join", 0))
	var miter := float(d.get("stroke_miter_limit", 4.0))
	var kind := String(d.get("kind", ""))
	if kind == "path":
		_path_geom(d, w, join, miter, fill, stroke, lod)
	else:
		var ring := ring_of(d, lod)
		var closed := kind != "poly" or bool(d.get("closed", true))
		if closed:
			_fill_soup(ring, fill, kind == "rect" or kind == "circle")
		stroke_soup(ring, closed, w, join, miter, stroke)
	var box := Rect2()
	var first := true
	for arr in [fill, stroke]:
		for p in arr:
			if first:
				box = Rect2(p, Vector2.ZERO)
				first = false
			else:
				box = box.expand(p)
	return [fill, stroke, box]

static func _curve(pts_a, in_a, out_a) -> Curve2D:
	var c := Curve2D.new()
	var pts: Array = pts_a if pts_a is Array else []
	var ins: Array = in_a if in_a is Array else []
	var outs: Array = out_a if out_a is Array else []
	for i in pts.size():
		c.add_point(_v2(pts[i]), _v2(ins[i]) if i < ins.size() else Vector2.ZERO, _v2(outs[i]) if i < outs.size() else Vector2.ZERO)
	return c

## Puntos de una curva según su tamaño EN PANTALLA: los tramos rectos, sus
## extremos; los curvos, tantos puntos como pida su longitud a `lod` píxeles
## por unidad (como las elipses). StrokeGeom.curve_points subdivide por
## ángulo sin mirar el tamaño: una elipse de 10 px salía con 100+ puntos y
## 500 000 figuras llenaban 20 GB.
static func flat_points(pts_a, in_a, out_a, closed: bool, lod: float) -> PackedVector2Array:
	var pts: Array = pts_a if pts_a is Array else []
	var ins: Array = in_a if in_a is Array else []
	var outs: Array = out_a if out_a is Array else []
	var n := pts.size()
	var out := PackedVector2Array()
	if n == 0:
		return out
	out.append(_v2(pts[0]))
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		var a := _v2(pts[i])
		var b := _v2(pts[j])
		var c1 := a + (_v2(outs[i]) if i < outs.size() else Vector2.ZERO)
		var c2 := b + (_v2(ins[j]) if j < ins.size() else Vector2.ZERO)
		if c1.is_equal_approx(a) and c2.is_equal_approx(b):
			if not (closed and j == 0):
				out.append(b)
			continue
		var length := (a.distance_to(c1) + c1.distance_to(c2) + c2.distance_to(b) + a.distance_to(b)) * 0.5
		var steps := clampi(int(ceil(length * lod / SEG_PX)), 2, 64)
		for k in range(1, steps + 1):
			if closed and j == 0 and k == steps:
				break
			var t := float(k) / steps
			var u := 1.0 - t
			out.append(a * (u * u * u) + c1 * (3.0 * u * u * t) + c2 * (3.0 * u * t * t) + b * (t * t * t))
	return out

## ¿El trazado tiene tramos curvos? (su detalle depende del zoom)
static func has_curves(d: Dictionary) -> bool:
	for key in ["in", "out"]:
		for v in d.get(key, []):
			if v is Array and (v as Array).size() >= 2 and (absf(float(v[0])) > 1e-9 or absf(float(v[1])) > 1e-9):
				return true
	return false

## Trazado: puntos según el zoom y relleno como VectorPath (contorno simple:
## triangulado directo; si se cruza, la regla par-impar de fill_polygons).
static func _path_geom(d: Dictionary, w: float, join: int, miter: float, fill: PackedVector2Array, stroke: PackedVector2Array, lod: float = 1.0) -> void:
	var closed := bool(d.get("path_closed", false))
	var pts := flat_points(d.get("pts"), d.get("in"), d.get("out"), closed, lod)
	if pts.size() < 2:
		return
	if closed:
		if pts.size() >= 3:
			var idx := Geometry2D.triangulate_polygon(pts)
			if idx.size() >= 3:
				_soup(idx, pts, fill)
			else:
				for poly in VectorPath.fill_polygons(pts):
					_fill_soup(poly, fill)
		stroke_soup(pts, true, w, join, miter, stroke)
	else:
		stroke_soup(pts, false, w, join, miter, stroke)

## Caja de una caja local tras la transformación.
static func xbox(xf: Transform2D, r: Rect2) -> Rect2:
	var a := xf * r.position
	var out := Rect2(a, Vector2.ZERO)
	out = out.expand(xf * Vector2(r.end.x, r.position.y))
	out = out.expand(xf * r.end)
	out = out.expand(xf * Vector2(r.position.x, r.end.y))
	return out
