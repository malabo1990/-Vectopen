# =============================================================================
# VECTOPEN — DEGRADADO EN EL TRAZO
# RUTA: res://script_gdscript/shapes/stroke_paint.gd
#
# Color por vértice para dibujar un trazo con degradado (lineal o radial)
# sobre la caja del propio trazo. Lo usan VectorShape (contornos de
# rectángulo, círculo, polígono, estrella) y VectorPath (trazos Bézier).
# Antes el trazo solo admitía un color plano: ColorCore convertía cualquier
# degradado en su primer color.
# =============================================================================

extends RefCounted

const LINEAR := 0
const RADIAL := 1

## Colores de `points` según el degradado. `angle` en radianes (lineal).
static func colors_for(points: PackedVector2Array, g: Gradient, type: int, angle: float) -> PackedColorArray:
	var out := PackedColorArray()
	if g == null or points.is_empty():
		return out
	var bb := Rect2(points[0], Vector2.ZERO)
	for p in points:
		bb = bb.expand(p)
	var c := bb.get_center()
	out.resize(points.size())
	if type == RADIAL:
		var r := maxf(bb.size.length() * 0.5, 0.001)
		for i in points.size():
			out[i] = g.sample(clampf(points[i].distance_to(c) / r, 0.0, 1.0))
		return out
	var dir := Vector2.from_angle(angle)
	# Proyección de las esquinas de la caja: el degradado cubre todo el trazo.
	var lo := INF
	var hi := -INF
	for k in [bb.position, bb.end, Vector2(bb.position.x, bb.end.y), Vector2(bb.end.x, bb.position.y)]:
		var d: float = (k - c).dot(dir)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	var span := maxf(hi - lo, 0.001)
	for i in points.size():
		out[i] = g.sample(clampf(((points[i] - c).dot(dir) - lo) / span, 0.0, 1.0))
	return out

## El color se interpola entre los vértices de la malla: en el borde de un
## rectángulo (solo las esquinas) se perdían las paradas intermedias. Parte los
## triángulos que cruzan una parada para que el degradado salga entero.
static func refine(m: Dictionary, g: Gradient, type: int, angle: float) -> void:
	var pts: PackedVector2Array = m["points"]
	var idx: PackedInt32Array = m["indices"]
	if g == null or idx.size() > 1500 or idx.size() < 3 or (type != RADIAL and g.get_point_count() <= 2 and g.get_offset(0) <= 0.0 and g.get_offset(g.get_point_count() - 1) >= 1.0):
		return
	var bb := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		bb = bb.expand(p)
	var c := bb.get_center()
	var tris: Array = []
	for i in range(0, idx.size() - 2, 3):
		tris.append(PackedVector2Array([pts[idx[i]], pts[idx[i + 1]], pts[idx[i + 2]]]))
	if type == RADIAL:
		var step := maxf(bb.size.length() / 24.0, 0.5)
		var done: Array = []
		while not tris.is_empty() and done.size() + tris.size() < 6000:
			var t: PackedVector2Array = tris.pop_back()
			var k := 0
			for e in 3:
				if t[e].distance_squared_to(t[(e + 1) % 3]) > t[k].distance_squared_to(t[(k + 1) % 3]):
					k = e
			var a := t[k]
			var b := t[(k + 1) % 3]
			var o := t[(k + 2) % 3]
			if a.distance_to(b) <= step:
				done.append(t)
				continue
			var mid := (a + b) * 0.5
			tris.append(PackedVector2Array([a, mid, o]))
			tris.append(PackedVector2Array([mid, b, o]))
		tris.append_array(done)
	else:
		var dir := Vector2.from_angle(angle)
		var half := 0.0005
		for q in [bb.position, Vector2(bb.position.x, bb.end.y)]:
			half = maxf(half, absf((q - c).dot(dir)))
		for i in g.get_point_count():
			var at := (g.get_offset(i) * 2.0 - 1.0) * half
			if absf(at) >= half - 0.001:
				continue
			var next: Array = []
			for t: PackedVector2Array in tris:
				_cut(t, c, dir, at, next)
			tris = next
	var np := PackedVector2Array()
	for t: PackedVector2Array in tris:
		np.append_array(t)
	m["points"] = np
	m["indices"] = PackedInt32Array(range(np.size()))

static func _cut(t: PackedVector2Array, c: Vector2, dir: Vector2, at: float, out: Array) -> void:
	var d := [(t[0] - c).dot(dir) - at, (t[1] - c).dot(dir) - at, (t[2] - c).dot(dir) - at]
	if (d[0] >= -0.001 and d[1] >= -0.001 and d[2] >= -0.001) or (d[0] <= 0.001 and d[1] <= 0.001 and d[2] <= 0.001):
		out.append(t)
		return
	for side in [1.0, -1.0]:
		var poly := PackedVector2Array()
		for i in 3:
			var j := (i + 1) % 3
			if d[i] * side >= 0.0:
				poly.append(t[i])
			if d[i] * d[j] < 0.0:
				poly.append(t[i].lerp(t[j], d[i] / (d[i] - d[j])))
		for i in range(1, poly.size() - 1):
			out.append(PackedVector2Array([poly[0], poly[i], poly[i + 1]]))
