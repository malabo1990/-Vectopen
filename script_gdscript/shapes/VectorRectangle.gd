@tool
extends VectorShape
class_name VectorRectangle

@export var size: Vector2 = Vector2(100, 100)

## Radios de esquina independientes (editor profesional). Backing real.
var _r_tl: float = 0.0
var _r_tr: float = 0.0
var _r_br: float = 0.0
var _r_bl: float = 0.0

## Radio UNIFORME de conveniencia: leer devuelve el promedio; escribir pone los
## 4 a la vez. Los tools y el serializador antiguo usan esta propiedad.
@export var corner_radius: float = 0.0:
	set(v):
		var r := maxf(0.0, v)
		_r_tl = r; _r_tr = r; _r_br = r; _r_bl = r
		queue_redraw()
	get:
		return (_r_tl + _r_tr + _r_br + _r_bl) * 0.25

@export var corner_tl: float = 0.0:
	set(v): _r_tl = maxf(0.0, v); queue_redraw()
	get: return _r_tl
@export var corner_tr: float = 0.0:
	set(v): _r_tr = maxf(0.0, v); queue_redraw()
	get: return _r_tr
@export var corner_br: float = 0.0:
	set(v): _r_br = maxf(0.0, v); queue_redraw()
	get: return _r_br
@export var corner_bl: float = 0.0:
	set(v): _r_bl = maxf(0.0, v); queue_redraw()
	get: return _r_bl

## Forma de las esquinas (informe de propuestas §1): 0 redonda · 1 redondeado
## INVERSO (arco cóncavo hacia dentro) · 2 chaflán (corte recto) · 3 muesca
## (corte cuadrado). El tamaño de cada esquina es su radio.
const CORNER_STYLES := ["round", "inverted", "chamfer", "notch", "zigzag", "sawtooth"]
const _MAX_STYLE := 5
@export_range(0, 5) var corner_style: int = 0:
	set(v):
		var cs := clampi(v, 0, _MAX_STYLE)
		corner_style = cs
		corner_styles = PackedInt32Array([cs, cs, cs, cs])
	get:
		# las cuatro iguales → ese tipo; distintas → el de arriba-izquierda
		return corner_styles[0] if corner_styles.size() == 4 else 0
## Tipo de CADA esquina (tl, tr, br, bl): «Tipo de esquina» las cambia todas.
@export var corner_styles: PackedInt32Array = PackedInt32Array([0, 0, 0, 0]):
	set(v):
		var o := PackedInt32Array([0, 0, 0, 0])
		for i in mini(4, v.size()):
			o[i] = clampi(v[i], 0, _MAX_STYLE)
		corner_styles = o
		queue_redraw()

func corner_styles_mixed() -> bool:
	return not (corner_styles[0] == corner_styles[1] and corner_styles[1] == corner_styles[2] and corner_styles[2] == corner_styles[3])

func set_corner_style_at(i: int, v: int) -> void:
	var o := corner_styles.duplicate()
	o[clampi(i, 0, 3)] = clampi(v, 0, _MAX_STYLE)
	corner_styles = o

## Los 4 radios como Vector4 (tl, tr, br, bl) — para el panel de transformación.
func get_corner_radii() -> Vector4:
	return Vector4(_r_tl, _r_tr, _r_br, _r_bl)

func set_corner_radii(v: Vector4) -> void:
	_r_tl = maxf(0.0, v.x)
	_r_tr = maxf(0.0, v.y)
	_r_br = maxf(0.0, v.z)
	_r_bl = maxf(0.0, v.w)
	queue_redraw()

const ROUNDED_RECT_CORNER_SEGMENTS: int = 16

## Per-side stroke widths (top, right, bottom, left). A negative component means
## "use stroke_width". All negative = classic uniform stroke.
@export var stroke_sides: Vector4 = Vector4(-1, -1, -1, -1):
	set(v):
		stroke_sides = v
		queue_redraw()

func has_side_strokes() -> bool:
	return stroke_sides.x >= 0.0 or stroke_sides.y >= 0.0 or stroke_sides.z >= 0.0 or stroke_sides.w >= 0.0

## Resolved widths (top, right, bottom, left).
func get_side_widths() -> Vector4:
	var out := Vector4()
	for i in 4:
		out[i] = stroke_sides[i] if stroke_sides[i] >= 0.0 else stroke_width
	return out

## Sets one side (0 top, 1 right, 2 bottom, 3 left); the others keep their width.
func set_side_width(side: int, w: float) -> void:
	var sides := get_side_widths()
	sides[clampi(side, 0, 3)] = maxf(0.0, w)
	stroke_sides = sides

func clear_side_strokes() -> void:
	if has_side_strokes():
		stroke_sides = Vector4(-1, -1, -1, -1)

func _init() -> void:
	_register_doc_extent("size")

func get_effect_points() -> PackedVector2Array:
	var rect: Rect2 = Rect2(-size/2, size)
	if _r_tl > 0 or _r_tr > 0 or _r_br > 0 or _r_bl > 0:
		return _generate_rounded_rect_vertices(rect)
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])

func get_shape_type_code() -> int:
	return 0

## Esquinas inversas, chaflán, muesca, zigzag… no son el rectángulo
## redondeado analítico: los efectos usan el contorno real.
func fx_needs_polygon() -> bool:
	for k in 4:
		if corner_styles[k] != 0 and [_r_tl, _r_tr, _r_br, _r_bl][k] > 0.0:
			return true
	return false

func get_shape_corner_radii() -> Vector4:
	return Vector4(_r_tl, _r_tr, _r_br, _r_bl)

func get_shape_size() -> Vector2:
	return size

func _draw() -> void:
	if _draw_path_fx():
		return
	var rect: Rect2 = Rect2(-size/2, size)
	var pts := get_effect_points()
	draw_effects_shadows(pts)

	if maybe_render_blur(pts):
		draw_effects_overlays(pts)
		return

	if has_side_strokes():
		draw_fill(pts)
		_draw_side_strokes(rect)
		draw_effects_overlays(pts)
		return

	if _r_tl > 0 or _r_tr > 0 or _r_br > 0 or _r_bl > 0:
		_draw_custom_rounded_rect(rect, fill_color, stroke_color, stroke_width, 0.0)
	else:
		# Relleno (plano o degradado — draw_fill decide)
		draw_fill(pts)

		# Borde
		if stroke_width > 0:
			var s_rect: Rect2 = rect
			if stroke_align == 1: # Inside
				s_rect = rect.grow(-stroke_width * 0.5)
			elif stroke_align == 2: # Outside
				s_rect = rect.grow(stroke_width * 0.5)
			# Con degradado en el trazo, draw_rect (un solo color) no sirve.
			# (con ancho variable / asimétrico, el contorno completo con perfil)
			if stroke_style == 0 and not has_gradient_stroke() and stroke_profile.is_empty() and stroke_bias.is_empty() and not _Patterns.has_stroke(self):
				var sp := _get_rendered_stroke_params(stroke_width, stroke_color)
				_draw_rect_outline_bands(s_rect, float(sp[0]), sp[1])
			else:
				var s_pts := PackedVector2Array([
					s_rect.position,
					Vector2(s_rect.end.x, s_rect.position.y),
					s_rect.end,
					Vector2(s_rect.position.x, s_rect.end.y),
				])
				draw_stroke_ring(s_pts)

	draw_effects_overlays(pts)

## Borde de un rectángulo como 4 bandas RELLENAS (memoria, VAL-39): un
## draw_rect sin rellenar con grosor se guarda como polígono (~8 KB por figura
## en el servidor de render); los rellenos alineados, ~0. Mismo dibujo: arriba
## y abajo a todo lo ancho, los lados entre medias (sin solapes: la
## transparencia no se duplica en las esquinas).
func _draw_rect_outline_bands(r: Rect2, w: float, col: Color) -> void:
	if w <= 0.0:
		return
	var h := w * 0.5
	var outer := r.grow(h)
	if outer.size.x <= w * 2.0 or outer.size.y <= w * 2.0:
		draw_rect(outer, col, true)   # tan pequeño que el borde lo llena
		return
	draw_rect(Rect2(outer.position, Vector2(outer.size.x, w)), col, true)
	draw_rect(Rect2(Vector2(outer.position.x, outer.end.y - w), Vector2(outer.size.x, w)), col, true)
	var side_h := outer.size.y - w * 2.0
	draw_rect(Rect2(Vector2(outer.position.x, outer.position.y + w), Vector2(w, side_h)), col, true)
	draw_rect(Rect2(Vector2(outer.end.x - w, outer.position.y + w), Vector2(w, side_h)), col, true)

## Dibuja el rectángulo redondeado como polígono propio (en vez de StyleBoxFlat,
## cuyo border_width/corner_radius son int en el motor y truncarían la precisión
## sub-píxel del radio y del grosor de trazo).
func _draw_custom_rounded_rect(rect: Rect2, _f_color: Color, _s_color: Color, s_width: float, _unused: float) -> void:
	var verts := _generate_rounded_rect_vertices(rect)

	draw_fill(verts)

	if s_width > 0:
		var stroke_rect: Rect2 = rect
		if stroke_align == 1: # Inside
			stroke_rect = rect.grow(-s_width * 0.5)
		elif stroke_align == 2: # Outside
			stroke_rect = rect.grow(s_width * 0.5)
		var s_verts := _generate_rounded_rect_vertices(stroke_rect)
		draw_stroke_ring(s_verts)

## Stroke with an independent width per side. Builds an outer and an inner
## ring with per-vertex offsets (mitred at sharp corners, width interpolated
## along rounded corners) and fills the band between them quad by quad.
func _draw_side_strokes(rect: Rect2) -> void:
	var rings := side_stroke_rings(rect)
	var outer: PackedVector2Array = rings[0]
	var inner: PackedVector2Array = rings[1]
	var col := stroke_color
	var count := outer.size()
	for i in count:
		var j := (i + 1) % count
		var quad := PackedVector2Array([outer[i], outer[j], inner[j], inner[i]])
		var area := (quad[1] - quad[0]).cross(quad[3] - quad[0]) + (quad[3] - quad[2]).cross(quad[1] - quad[2])
		if absf(area) < 0.0001:
			continue
		draw_flat_polygon(quad, col)

## [exterior, interior] de la banda del borde con un grosor por lado (la usa
## también la exportación vectorial).
func side_stroke_rings(rect: Rect2) -> Array:
	var w := get_side_widths()   # x top, y right, z bottom, w left
	var k_out := 0.5
	var k_in := -0.5
	if stroke_align == 1:        # inside
		k_out = 0.0
		k_in = -1.0
	elif stroke_align == 2:      # outside
		k_out = 1.0
		k_in = 0.0
	var max_r: float = minf(rect.size.x, rect.size.y) / 2.0
	var p := rect.position
	var e := rect.end
	# corner point, sign, arc centre offset, start angle, width at arc start/end
	var corners := [
		[p, Vector2(-1, -1), clampf(_r_tl, 0.0, max_r), PI, w.w, w.x],
		[Vector2(e.x, p.y), Vector2(1, -1), clampf(_r_tr, 0.0, max_r), -PI / 2.0, w.x, w.y],
		[e, Vector2(1, 1), clampf(_r_br, 0.0, max_r), 0.0, w.y, w.z],
		[Vector2(p.x, e.y), Vector2(-1, 1), clampf(_r_bl, 0.0, max_r), PI / 2.0, w.z, w.w],
	]
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for c in corners:
		var cp: Vector2 = c[0]
		var sg: Vector2 = c[1]
		var r: float = c[2]
		if r <= 0.0:
			# Sharp corner: x offset uses the vertical side, y the horizontal one
			var wx: float = w.w if sg.x < 0 else w.y
			var wy: float = w.x if sg.y < 0 else w.z
			var off := Vector2(sg.x * wx, sg.y * wy)
			outer.append(cp + off * k_out)
			inner.append(cp + off * k_in)
			continue
		var center: Vector2 = cp - sg * r
		for i in range(ROUNDED_RECT_CORNER_SEGMENTS + 1):
			var t := float(i) / ROUNDED_RECT_CORNER_SEGMENTS
			var a: float = c[3] + t * (PI / 2.0)
			var n := Vector2(cos(a), sin(a))
			var ww: float = lerpf(c[4], c[5], t)
			var pt: Vector2 = center + n * r
			outer.append(pt + n * ww * k_out)
			inner.append(pt + n * ww * k_in)
	return [outer, inner]

func _generate_rounded_rect_vertices(rect: Rect2) -> PackedVector2Array:
	var max_r: float = min(rect.size.x, rect.size.y) / 2.0
	var rtl: float = clampf(_r_tl, 0.0, max_r)
	var rtr: float = clampf(_r_tr, 0.0, max_r)
	var rbr: float = clampf(_r_br, 0.0, max_r)
	var rbl: float = clampf(_r_bl, 0.0, max_r)
	var corners := [
		{"center": rect.position + Vector2(rtl, rtl), "start": PI, "r": rtl},                                # TL
		{"center": rect.position + Vector2(rect.size.x - rtr, rtr), "start": -PI / 2.0, "r": rtr},           # TR
		{"center": rect.position + Vector2(rect.size.x - rbr, rect.size.y - rbr), "start": 0.0, "r": rbr},   # BR
		{"center": rect.position + Vector2(rbl, rect.size.y - rbl), "start": PI / 2.0, "r": rbl},            # BL
	]

	var tips := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var verts := PackedVector2Array()
	for k in corners.size():
		var corner: Dictionary = corners[k]
		var center: Vector2 = corner["center"]
		var start_angle: float = corner["start"]
		var r: float = corner["r"]
		if r <= 0.0:
			verts.append(center)   # esquina viva
			continue
		var a := center + Vector2(cos(start_angle), sin(start_angle)) * r            # sobre un lado
		var b := center + Vector2(cos(start_angle + PI / 2.0), sin(start_angle + PI / 2.0)) * r  # sobre el otro
		match corner_styles[k]:
			1:   # inverso: arco con centro en la punta de la esquina, hacia dentro
				var tip: Vector2 = tips[k]
				for i in range(ROUNDED_RECT_CORNER_SEGMENTS + 1):
					var ang: float = start_angle - PI / 2.0 - (float(i) / ROUNDED_RECT_CORNER_SEGMENTS) * (PI / 2.0)
					verts.append(tip + Vector2(cos(ang), sin(ang)) * r)
			2:   # chaflán
				verts.append(a)
				verts.append(b)
			3:   # muesca: entra en ángulo recto hasta el centro del redondeo
				verts.append(a)
				verts.append(center)
				verts.append(b)
			4, 5:   # zigzag (simétrico) / dientes de sierra, sobre el chaflán
				_teeth(verts, a, b, center, r, corner_styles[k] == 5)
			_:
				for i in range(ROUNDED_RECT_CORNER_SEGMENTS + 1):
					var angle: float = start_angle + (float(i) / ROUNDED_RECT_CORNER_SEGMENTS) * (PI / 2.0)
					verts.append(center + Vector2(cos(angle), sin(angle)) * r)
	return _clean_overlaps(verts)

## En una figura estrecha con mucho redondeo, las esquinas en chaflán, muesca,
## zigzag o sierra de dos lados se PISAN: el contorno se cruza (sin relleno) o
## deja «paredes» de grosor cero que el borde pintaba como líneas sueltas. Se
## queda la silueta exterior limpia (unión consigo mismo). Sin cruces, igual.
func _clean_overlaps(verts: PackedVector2Array) -> PackedVector2Array:
	var fancy := false
	for k in 4:
		if int(corner_styles[k]) >= 2:
			fancy = true
	if not fancy or verts.size() < 4:
		return verts
	var outs: Array = []
	var holes := 0
	for m in Geometry2D.merge_polygons(verts, verts):
		if Geometry2D.is_polygon_clockwise(m):
			holes += 1
		else:
			outs.append(m)
	if outs.size() == 1 and (holes > 0 or (outs[0] as PackedVector2Array).size() != verts.size()):
		return outs[0]
	return verts

## Dientes entre `a` y `b` (el chaflán), hacia el centro del redondeo:
## unos 6 px por diente; zigzag = picos simétricos, sierra = rampa + corte.
func _teeth(verts: PackedVector2Array, a: Vector2, b: Vector2, center: Vector2, r: float, saw: bool) -> void:
	var n := clampi(int(round(a.distance_to(b) / 6.0)), 2, 64)
	var mid := (a + b) * 0.5
	var inward := (center - mid).normalized()
	var amp := minf(r * 0.18, a.distance_to(b) / float(n))
	verts.append(a)
	for i in n:
		var p0 := a.lerp(b, float(i) / n)
		var p1 := a.lerp(b, float(i + 1) / n)
		if saw:
			verts.append(p1 + inward * amp)   # rampa hasta el pico…
			verts.append(p1)                  # …y corte recto
		else:
			verts.append((p0 + p1) * 0.5 + inward * amp)
			verts.append(p1)

func set_selected(selected: bool):
	is_selected = selected
	if selected:
		# Ejemplo: un ligero brillo o cambio de escala
		modulate = Color(1.2, 1.2, 1.2, 1.0) 
	else:
		modulate = Color(1, 1, 1, 1)
	queue_redraw() # Forzar a que se vuelva a dibujar

func get_state() -> Dictionary:
	var s: Dictionary = super()
	s["type"] = "rectangle"
	s["position"] = doc_position.to_v2()
	s["size"] = get_doc_extent().to_v2()
	s["rotation"] = doc_rotation
	return s

func serialize() -> Dictionary:
	return get_state()

func to_svg() -> String:
	# Agregamos soporte para corner_radius en SVG (rx). Formateado a 4 decimales
	# desde doc-space (doble precisión), no desde la caché de renderizado float32.
	var px: float = doc_position.x
	var py: float = doc_position.y
	var sx: float = get_doc_extent().x
	var sy: float = get_doc_extent().y
	var filter_attr: String = get_svg_filter_attr()
	var svg = '<rect x="%.4f" y="%.4f" width="%.4f" height="%.4f" rx="%.4f" fill="%s" stroke="%s" stroke-width="%.4f" transform="rotate(%.4f %.4f %.4f)"%s />' % [
		px - sx / 2.0,
		py - sy / 2.0,
		sx, sy,
		corner_radius,
		fill_color.to_html(),
		stroke_color.to_html(),
		stroke_width,
		rad_to_deg(doc_rotation),
		px, py,
		filter_attr
	]
	return svg

# Nota: Asegúrate de que la clase Layer esté definida o usa Node
func copy_to_layer(target_layer: Node):
	# Asumiendo que target_layer tiene acceso al manager a través de su padre
	var parent = target_layer.get_parent()
	if parent.has_method("create_rectangle"):
		parent.create_rectangle(
			position, size, target_layer.name
		)
		# Lógica para copiar propiedades al nuevo objeto...
