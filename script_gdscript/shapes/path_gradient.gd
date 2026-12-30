# =============================================================================
# RUTA: res://script_gdscript/shapes/path_gradient.gd
# RELLENO DEGRADADO: la parte común de figuras y trazados Bézier. Las figuras
# (VectorShape) ya lo tenían; los trazados cerrados (VectorPath) no: solo color
# o patrón. Los dos usan los mismos campos (fill_gradient, fill_gradient_type,
# fill_gradient_angle, fill_gradient_p0 / p1, en 0..1 de su caja).
# =============================================================================
extends RefCounted

const NONE := Vector2(-1, -1)   # punto sin poner: sale del ángulo

static func p0_of(n: Object) -> Vector2:
	return ends_of(n.fill_gradient_type, n.fill_gradient_angle, n.fill_gradient_p0, n.fill_gradient_p1)[0]

static func p1_of(n: Object) -> Vector2:
	return ends_of(n.fill_gradient_type, n.fill_gradient_angle, n.fill_gradient_p0, n.fill_gradient_p1)[1]

static func ends_of(type: int, angle: float, p0: Vector2, p1: Vector2) -> Array:
	var mid := Vector2(0.5, 0.5)
	var arm := Vector2.from_angle(angle) * 0.45
	return [p0 if p0 != NONE else (mid if type != 0 else mid - arm), p1 if p1 != NONE else mid + arm]

## El círculo es redondo también en cajas alargadas: la textura va en un
## cuadrado del lado mayor y las UV se encogen igual.
static func uv_scale(n: Object, box: Vector2) -> Vector2:
	if n.fill_gradient_type != 1 or box.x <= 0.001 or box.y <= 0.001:
		return Vector2.ONE
	return box / maxf(box.x, box.y)

static func uvs(n: Object, points: PackedVector2Array, box: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(points.size())
	var k := uv_scale(n, box.size) / box.size.max(Vector2(0.001, 0.001))
	for i in points.size():
		out[i] = (points[i] - box.position) * k
	return out

static func bounds(rings: Array) -> Rect2:
	var out := Rect2()
	var first := true
	for r in rings:
		if (r as PackedVector2Array).is_empty():
			continue
		var lo: Vector2 = r[0]
		var hi: Vector2 = r[0]
		for p in r:
			lo = lo.min(p)
			hi = hi.max(p)
		out = Rect2(lo, hi - lo) if first else out.merge(Rect2(lo, hi - lo))
		first = false
	return out

## Textura del degradado para una caja de tamaño `box`.
static func texture(n: Object, box: Vector2) -> Texture2D:
	if n.fill_gradient_type in [3, 4, 5, 6]:
		return procedural(n.fill_gradient, n.fill_gradient_type, p0_of(n), p1_of(n), box)
	var gt := GradientTexture2D.new()
	gt.gradient = n.fill_gradient
	gt.repeat = GradientTexture2D.REPEAT_NONE
	gt.width = 256
	gt.height = 256
	gt.fill = [GradientTexture2D.FILL_LINEAR, GradientTexture2D.FILL_RADIAL, GradientTexture2D.FILL_CONIC][clampi(n.fill_gradient_type, 0, 2)]
	var k := uv_scale(n, box)
	gt.fill_from = p0_of(n) * k
	gt.fill_to = p1_of(n) * k
	return gt

## Rombo (3), cuadrado (4), espiral (5) y reflejado (6): píxel a píxel.
static func procedural(g: Gradient, type: int, p0: Vector2, p1: Vector2, box: Vector2) -> ImageTexture:
	if g == null or g.get_point_count() == 0:
		return null
	var res := 128 if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else 256
	var img := Image.create(res, res, false, Image.FORMAT_RGBA8)
	var size := box.max(Vector2.ONE)
	var a := p0 * size
	var d := p1 * size - a
	var radius := maxf(d.length(), 0.001)
	var turn := -d.angle()
	for y in res:
		for x in res:
			var v := (Vector2(x, y) / float(res - 1) * size - a).rotated(turn)
			var t := 0.0
			match type:
				3: t = (absf(v.x) + absf(v.y)) / radius
				4: t = maxf(absf(v.x), absf(v.y)) / radius
				5: t = fposmod(fposmod(v.angle() / TAU, 1.0) + (v.length() / radius) * 2.0, 1.0)
				6: t = absf(v.x) / radius
			img.set_pixel(x, y, g.sample(clampf(t, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
