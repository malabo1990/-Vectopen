# =============================================================================
# RUTA: res://script_gdscript/shapes/VectorPath.gd
# Trazo Bézier editable (Path2D).
#
# El estilo se expone con los MISMOS nombres que VectorShape
# (fill_color / stroke_color / stroke_width) para que InspectorCore y el panel
# de trazos lo traten igual que a un rectángulo o un polígono, sin ramas
# especiales. `closed` mantiene sincronizada la meta "is_closed" que ya usan
# el serializador y MoveTool.
# =============================================================================
@tool
extends Path2D
class_name VectorPath
const _Patterns = preload("res://script_gdscript/shapes/patterns.gd")
const _MeshFill = preload("res://script_gdscript/shapes/mesh_fill.gd")
const _FlatFill = preload("res://script_gdscript/shapes/flat_fill.gd")
const StrokeProfile = preload("res://script_gdscript/shapes/stroke_profile.gd")
const StrokeMarkers = preload("res://script_gdscript/shapes/stroke_markers.gd")
const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const _PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const _Lod = preload("res://script_gdscript/shapes/path_lod.gd")

## ¿Tiene efectos de forma activos?
func has_shape_fx() -> bool:
	return _PathFx.node_has(self)

@export var fill_color: Color = Color(0.09, 0.37, 0.65, 1.0):
	set(v):
		fill_color = v
		queue_redraw()

## RELLENO DEGRADADO (solo en cerrados), con los mismos campos que las figuras
## (path_gradient.gd): 0 lineal, 1 círculo, 2 cónico, 3 rombo, 4 cuadrado,
## 5 espiral, 6 reflejado.
const _Grad = preload("res://script_gdscript/shapes/path_gradient.gd")
@export var fill_gradient: Gradient = null:
	set(v):
		if fill_gradient and fill_gradient.changed.is_connected(_on_fill_gradient_changed):
			fill_gradient.changed.disconnect(_on_fill_gradient_changed)
		fill_gradient = v
		if v and not v.changed.is_connected(_on_fill_gradient_changed):
			v.changed.connect(_on_fill_gradient_changed)
		_on_fill_gradient_changed()
@export var fill_gradient_type: int = 0:
	set(v):
		fill_gradient_type = v
		_on_fill_gradient_changed()
## Radianes (0 = de izquierda a derecha). Con los dos puntos puestos, los gira.
@export var fill_gradient_angle: float = 0.0:
	set(v):
		fill_gradient_angle = v
		if not _internal_point_update and fill_gradient_p0 != _Grad.NONE and fill_gradient_p1 != _Grad.NONE:
			var linear := fill_gradient_type == 0
			var at := (fill_gradient_p0 + fill_gradient_p1) * 0.5 if linear else fill_gradient_p0
			var arm := Vector2.from_angle(v) * fill_gradient_p0.distance_to(fill_gradient_p1) * (0.5 if linear else 1.0)
			fill_gradient_p0 = at - arm if linear else at
			fill_gradient_p1 = at + arm
		_on_fill_gradient_changed()
@export var fill_gradient_p0: Vector2 = Vector2(-1, -1):
	set(v):
		fill_gradient_p0 = v
		_on_fill_gradient_changed()
@export var fill_gradient_p1: Vector2 = Vector2(-1, -1):
	set(v):
		fill_gradient_p1 = v
		_on_fill_gradient_changed()
var _internal_point_update := false
var _grad_tex: Texture2D = null
var _grad_box := Rect2()

func _on_fill_gradient_changed() -> void:
	_grad_tex = null
	queue_redraw()

func has_gradient_fill() -> bool:
	return fill_gradient != null and fill_gradient.get_point_count() >= 2

func clear_fill_gradient() -> void:
	fill_gradient = null

func get_gradient_p0_norm() -> Vector2:
	return _Grad.p0_of(self)

func get_gradient_p1_norm() -> Vector2:
	return _Grad.p1_of(self)

func set_gradient_points(p0_norm: Vector2, p1_norm: Vector2) -> void:
	fill_gradient_p0 = p0_norm
	fill_gradient_p1 = p1_norm
	if p0_norm.distance_squared_to(p1_norm) > 0.0001:
		_internal_point_update = true
		fill_gradient_angle = (p1_norm - p0_norm).angle()
		_internal_point_update = false

func set_gradient_endpoint_0(p: Vector2) -> void:
	set_gradient_points(p, get_gradient_p1_norm())

func set_gradient_endpoint_1(p: Vector2) -> void:
	set_gradient_points(get_gradient_p0_norm(), p)

func _ensure_grad_tex(box: Vector2 = Vector2.ZERO) -> Texture2D:
	if box != Vector2.ZERO and box != _grad_box.size:
		_grad_box.size = box
		_grad_tex = null
	if _grad_tex == null and has_gradient_fill():
		if _grad_box.size == Vector2.ZERO and curve:
			_grad_box = _Grad.bounds([closed_points(curve)] + sub_rings())
		_grad_tex = _Grad.texture(self, _grad_box.size)
	return _grad_tex

func _gradient_uvs(points: PackedVector2Array) -> PackedVector2Array:
	var box := _Grad.bounds([points])
	_ensure_grad_tex(box.size)
	return _Grad.uvs(self, points, box)

func _draw_gradient(rings: Array, evenodd: bool) -> void:
	var box: Rect2 = _Grad.bounds(rings)
	var tex := _ensure_grad_tex(box.size)
	var m := _cached_evenodd_mesh(rings, evenodd)
	if not m.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), m["indices"], m["points"], PackedColorArray([Color.WHITE]),
			_Grad.uvs(self, m["points"], box), PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
		return
	for poly in (_cached_evenodd(rings) if rings.size() > 1 else _cached_fill(rings[0])):
		draw_colored_polygon(poly, Color.WHITE, _Grad.uvs(self, poly, box), tex)

@export var stroke_color: Color = Color(0.22, 0.22, 0.22, 1.0):
	set(v):
		stroke_color = v
		queue_redraw()

@export var stroke_width: float = 2.0:
	set(v):
		stroke_width = maxf(0.0, v)
		queue_redraw()

@export var closed: bool = false:
	set(v):
		closed = v
		set_meta("is_closed", v)
		queue_redraw()

@export var effects: Array = []:
	set(v):
		effects = v
		queue_redraw()

## 0: Butt (Plano), 1: Round (Redondo), 2: Square (Cuadrado)
@export var stroke_cap_start: int = 0:
	set(v):
		stroke_cap_start = v
		queue_redraw()

@export var stroke_cap_end: int = 0:
	set(v):
		stroke_cap_end = v
		queue_redraw()

## 0: Solid, 1: Dashed, 2: Dotted, 3: Tapered, 4: Double
@export var stroke_style: int = 0:
	set(v):
		stroke_style = v
		queue_redraw()

## 0: None, 1: Arrow, 2: Triangle, 3: Circle, 4: Square
@export var stroke_pointer_start: int = 0:
	set(v):
		stroke_pointer_start = v
		queue_redraw()

@export var stroke_pointer_end: int = 0:
	set(v):
		stroke_pointer_end = v
		queue_redraw()

const StrokePaint = preload("res://script_gdscript/shapes/stroke_paint.gd")

## ── Degradado en el trazo (opcional) ──────────────────────────────────────
## Con >= 2 puntos el trazo se pinta con este degradado (0 lineal, 1 radial)
## en vez de `stroke_color`. Ver StrokePaint.
@export var stroke_gradient: Gradient = null:
	set(v):
		if stroke_gradient and stroke_gradient.changed.is_connected(queue_redraw):
			stroke_gradient.changed.disconnect(queue_redraw)
		stroke_gradient = v
		if stroke_gradient and not stroke_gradient.changed.is_connected(queue_redraw):
			stroke_gradient.changed.connect(queue_redraw)
		queue_redraw()
@export var stroke_gradient_type: int = 0:
	set(v):
		stroke_gradient_type = v
		queue_redraw()
@export var stroke_gradient_angle: float = 0.0:
	set(v):
		stroke_gradient_angle = v
		queue_redraw()

func has_gradient_stroke() -> bool:
	return stroke_gradient != null and stroke_gradient.get_point_count() >= 2

func clear_stroke_gradient() -> void:
	stroke_gradient = null

func stroke_colors_for(points: PackedVector2Array) -> PackedColorArray:
	return StrokePaint.colors_for(points, stroke_gradient, stroke_gradient_type, stroke_gradient_angle)

## Subtrazados EXTRA del mismo objeto (agujeros o islas), rellenos con la
## regla par-impar: una "O" o un anillo vectorizado es UN trazado con su
## hueco (antes cada subtrazado era una forma rellena aparte que tapaba el
## interior).
## En un trazado ABIERTO son más líneas (arte procedural, tramas): se dibujan
## todas con el mismo trazo, sin cerrarse.
@export var subpaths: Array[Curve2D] = []:
	set(v):
		subpaths = v
		queue_redraw()

# Partes en caché: puntos, caja de cada una y del conjunto. Se rehacen cuando
# cambia la lista o alguna de las curvas (con miles de partes, volver a
# subdividirlas en cada redibujado costaba más que pintarlas).
## Regla de relleno con varias partes: 0 = par-impar (una parte dentro de otra
## es un hueco), 1 = «no cero» (lo que se solapa se suma; semitonos).
@export var fill_rule: int = 0:
	set(v):
		fill_rule = clampi(v, 0, 1)
		_eo_key = []
		_eo_mesh_key = []
		queue_redraw()

var _subs_ids: Array = []
var _subs_rev := 0
var _subs_rings: Array = []
var _subs_list: Array = []      # partes con al menos dos nodos
var _segments := 0
var _subs_rects: Array = []
var _subs_rect := Rect2()

func _on_sub_changed() -> void:
	_subs_ids = []
	queue_redraw()

func _subs_sync() -> void:
	var ids: Array = [closed]
	for c in subpaths:
		ids.append(c.get_instance_id() if c else 0)
	if ids == _subs_ids:
		return
	_subs_ids = ids
	_subs_rev += 1
	_subs_rings = []
	_subs_rects = []
	_subs_rect = Rect2()
	_subs_list = []
	_segments = _Lod.segments(curve, closed)
	for c in subpaths:
		if c == null or c.point_count < 2:
			continue
		if not c.changed.is_connected(_on_sub_changed):
			c.changed.connect(_on_sub_changed)
		_subs_list.append(c)
		_segments += _Lod.segments(c, closed)

## Puntos precisos de cada parte (sin la curva principal).
func sub_rings() -> Array:
	if subpaths.is_empty():
		return []
	_subs_sync()
	if _subs_rings.size() != _subs_list.size():
		_subs_rings = _subs_list.map(func(c: Curve2D) -> PackedVector2Array: return closed_points(c) if closed else StrokeGeom.curve_points(c))
	return _subs_rings

## Caja local de cada parte, en el mismo orden.
func sub_rects() -> Array:
	if subpaths.is_empty():
		return []
	_subs_sync()
	if _subs_rects.size() != _subs_list.size():
		_subs_rects = _subs_list.map(func(c: Curve2D) -> Rect2: return _Lod.box(c, closed))
		_subs_rect = _subs_rects[0] if not _subs_rects.is_empty() else Rect2()
		for r in _subs_rects:
			_subs_rect = _subs_rect.merge(r)
	return _subs_rects

## Con muchos tramos se dibuja con el detalle que pide el zoom (path_lod.gd).
var _lod_key: Array = []
var _lod_rings: Array = []

func _uses_lod() -> bool:
	if subpaths.is_empty() or not is_inside_tree():
		return false
	_subs_sync()
	return _segments >= _Lod.FROM

## Todas las partes, la principal la primera, con el detalle de `band`.
func _rings_at(band: int) -> Array:
	var key := [_subs_rev, closed, band, hash((curve.get("_data") as Dictionary).get("points"))]
	if key != _lod_key:
		_lod_key = key
		var err := _Lod.error_of(band)
		_lod_rings = [_Lod.ring(curve, closed, err)]
		for c in _subs_list:
			_lod_rings.append(_Lod.ring(c, closed, err))
	return _lod_rings

## Partes para saber dónde cae un clic: las que se ven.
func hit_rings() -> Array:
	return _rings_at(_lod_key[2] if not _lod_key.is_empty() else _Lod.band_of(self)).slice(1) if _uses_lod() else sub_rings()

## Caja local de todas las partes.
func subs_rect() -> Rect2:
	return _subs_rect if not sub_rects().is_empty() else Rect2()

## Perfil de grosor (StrokeProfile): puntos (t, w). Vacío = uniforme.
@export var stroke_profile: PackedVector2Array = PackedVector2Array():
	set(v):
		stroke_profile = StrokeProfile.normalize(v)
		queue_redraw()

## ANCHO ASIMÉTRICO (herramienta de ancho con Alt): puntos (t, b).
@export var stroke_bias: PackedVector2Array = PackedVector2Array():
	set(v):
		stroke_bias = StrokeProfile.normalize_bias(v)
		queue_redraw()

## Escala de las puntas de flecha (1 = 100 %).
@export var stroke_pointer_scale: float = 1.0:
	set(v):
		stroke_pointer_scale = clampf(v, 0.25, 5.0)
		queue_redraw()

@export var stroke_dash_len: float = 12.0:
	set(v):
		stroke_dash_len = maxf(1.0, v)
		queue_redraw()

@export var stroke_dash_gap: float = 8.0:
	set(v):
		stroke_dash_gap = maxf(1.0, v)
		queue_redraw()

## Unión entre tramos (UX-08): 0 inglete, 1 redonda, 2 bisel.
@export var stroke_join: int = 0:
	set(v):
		stroke_join = clampi(v, 0, 2)
		queue_redraw()

## Límite de inglete (como SVG/PDF): por encima, la esquina se bisela.
@export var stroke_miter_limit: float = 4.0:
	set(v):
		stroke_miter_limit = clampf(v, 1.0, 50.0)
		queue_redraw()

## UX-18: desfase del patrón de guiones (dónde empieza).
@export var stroke_dash_offset: float = 0.0:
	set(v):
		stroke_dash_offset = v
		queue_redraw()

## UX-18: patrón de guiones personalizado (guion, hueco, guion, hueco…).
## Vacío = guion / hueco de siempre.
@export var stroke_dash_pattern: PackedFloat32Array = PackedFloat32Array():
	set(v):
		stroke_dash_pattern = v
		queue_redraw()

## UX-18: trazo DETRÁS del relleno (el relleno tapa su mitad interior).
@export var stroke_behind_fill: bool = false:
	set(v):
		stroke_behind_fill = v
		queue_redraw()

func _ready() -> void:
	# Compat: los trazos cargados de disco traen el estado como meta.
	if has_meta("is_closed"):
		closed = bool(get_meta("is_closed"))
	if has_meta("stroke_cap_start"):
		stroke_cap_start = int(get_meta("stroke_cap_start"))
	if has_meta("stroke_cap_end"):
		stroke_cap_end = int(get_meta("stroke_cap_end"))
	if has_meta("stroke_style"):
		stroke_style = int(get_meta("stroke_style"))
	if has_meta("stroke_pointer_start"):
		stroke_pointer_start = int(get_meta("stroke_pointer_start"))
	if has_meta("stroke_pointer_end"):
		stroke_pointer_end = int(get_meta("stroke_pointer_end"))
	if has_meta("stroke_profile"):
		stroke_profile = StrokeProfile.normalize(get_meta("stroke_profile"))
	if has_meta("stroke_pointer_scale"):
		stroke_pointer_scale = float(get_meta("stroke_pointer_scale"))
	if has_meta("stroke_dash_len"):
		stroke_dash_len = float(get_meta("stroke_dash_len"))
	if has_meta("stroke_dash_gap"):
		stroke_dash_gap = float(get_meta("stroke_dash_gap"))
	if has_meta("stroke_join"):
		stroke_join = int(get_meta("stroke_join"))
	for k in ["stroke_dash_offset", "stroke_dash_pattern", "stroke_behind_fill"]:
		if has_meta(k):
			set(k, get_meta(k))
	if has_meta("stroke_miter_limit"):
		stroke_miter_limit = float(get_meta("stroke_miter_limit"))
	if curve and not curve.changed.is_connected(_solicitar_redibuja):
		curve.changed.connect(_solicitar_redibuja)
	queue_redraw()

func _solicitar_redibuja() -> void:
	queue_redraw()

func _draw() -> void:
	if not curve or curve.point_count < 2:
		return
	# Puntos PRECISOS (subdivisión adaptativa por ángulo) en vez de los
	# horneados cada 5 px: curvas lisas y uniones exactas a cualquier zoom.
	var parts: Array = []
	if effects.is_empty() and not has_shape_fx() and stroke_pointer_start == 0 and stroke_pointer_end == 0 and _uses_lod():
		var band := _Lod.band_of(self)
		parts = _rings_at(band)
		_Lod.watch(self, band)
	var pts: PackedVector2Array = parts[0] if not parts.is_empty() else (closed_points(curve) if closed else StrokeGeom.curve_points(curve))
	if pts.size() < 2:
		return
	# EFECTOS DE FORMA (path_fx.gd): la forma resultante en lugar del trazado
	if has_shape_fx():
		var base: Array = [pts] + sub_rings()
		if _PathFx.draw_node(self, base, closed):
			return

	if closed:
		if maybe_render_blur(pts):
			return
		draw_effects_shadows(pts)
		if subpaths.is_empty():
			var fc := _area_color()
			# UX-18: con «detrás del relleno» se pinta el trazo primero.
			if stroke_behind_fill and stroke_width > 0.0:
				_draw_stroke_mesh(pts, true)
			if has_meta(&"fill_mesh") and pts.size() >= 3 and not mask_by_stroke() and _MeshFill.has(self):
				_MeshFill.draw(self, [pts])
			elif has_meta(&"fill_pattern") and pts.size() >= 3 and _Patterns.has_fill(self) and not mask_by_stroke():
				var pm := _cached_evenodd_mesh([pts], false)
				if not pm.is_empty():
					_Patterns.draw_fill_mesh(self, pm["indices"], pm["points"])
				else:
					_Patterns.draw_fill(self, _cached_fill(pts))
			elif has_gradient_fill() and pts.size() >= 3 and not mask_by_stroke():
				_draw_gradient([pts], false)
			elif fc.a > 0.0 and pts.size() >= 3:
				# Contornos grandes: teselado nativo («no cero»), mucho más
				# rápido que unir con Clipper + triangular (VAL-66).
				var big_mesh := _cached_evenodd_mesh([pts], false) if pts.size() >= NATIVE_FILL_FROM else {}
				if not big_mesh.is_empty():
					RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),
						big_mesh["indices"], big_mesh["points"], PackedColorArray([fc]))
				else:
					for poly in _cached_fill(pts):
						_FlatFill.draw(self, poly, fc)
			if stroke_width > 0.0 and not stroke_behind_fill:
				_draw_stroke_mesh(pts, true)
		else:
			var rings: Array = parts if not parts.is_empty() else [pts] + sub_rings()
			var fc2 := _area_color()
			if stroke_behind_fill and stroke_width > 0.0:
				_draw_strokes(rings, true)
			if has_meta(&"fill_mesh") and not mask_by_stroke() and _MeshFill.has(self):
				_MeshFill.draw(self, rings)
			elif has_meta(&"fill_pattern") and _Patterns.has_fill(self) and not mask_by_stroke():
				var pm2 := _cached_evenodd_mesh(rings, fill_rule == 0)
				if not pm2.is_empty():
					_Patterns.draw_fill_mesh(self, pm2["indices"], pm2["points"])
				else:
					_Patterns.draw_fill(self, _cached_evenodd(rings))
			elif has_gradient_fill() and not mask_by_stroke():
				_draw_gradient(rings, fill_rule == 0)
			elif fc2.a > 0.0:
				var mesh := _cached_evenodd_mesh(rings, fill_rule == 0)
				if not mesh.is_empty():
					RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),
						mesh["indices"], mesh["points"], PackedColorArray([fc2]))
				else:
					for poly in _cached_evenodd(rings):
						_FlatFill.draw(self, poly, fc2)
			if stroke_width > 0.0 and not stroke_behind_fill:
				_draw_strokes(rings, true)
		draw_effects_overlays(pts)
	else:
		# Trazado ABIERTO con patrón de relleno (o usado como máscara): rellena su
		# área implícita sin obligar a cerrar manualmente el contorno.
		if has_meta(&"fill_pattern") and pts.size() >= 3 and _Patterns.has_fill(self) and not mask_by_stroke():
			_Patterns.draw_fill(self, _cached_fill(pts))
		elif _is_mask() and not mask_by_stroke() and pts.size() >= 3:
			for poly in fill_polygons(pts):
				_FlatFill.draw(self, poly, _area_color())
		if stroke_width > 0.0:
			# Bajo una punta la línea acaba en su base (punta afilada, y con el
			# estilo doble las dos líneas mueren dentro de la flecha).
			if subpaths.is_empty() or stroke_pointer_start > 0 or stroke_pointer_end > 0:
				for r in [pts] + sub_rings():
					_draw_stroke_mesh(_trim_for_pointers(r), false)
					_draw_pointers(r)
			else:
				_draw_strokes(parts if not parts.is_empty() else [pts] + sub_rings(), false)

## Relleno en caché (encargo 30: una foto vectorizada con 1 650 trazados y
## 890 000 puntos tardaba 25 s en dibujarse la primera vez y lo recalculaba
## en cada repintado). Clave barata: la curva, sus puntos y su longitud.
var _fill_key: Array = []
var _fill_cache: Array = []
const FILL_DECIMATE_FROM := 1500    # puntos: por encima, se quitan los sobrantes
const FILL_DECIMATE_TOL := 0.02     # px de documento (invisible hasta ~5000 %)
static func _ve():   # el exportador, solo si hace falta simplificar
	return load("res://script_gdscript/system/vector_export.gd")

func _cached_fill(pts: PackedVector2Array) -> Array:
	var key := [curve.get_instance_id() if curve else 0, curve.point_count if curve else 0,
		curve.get_baked_length() if curve else 0.0, pts.size()]
	if key == _fill_key:
		return _fill_cache
	var src := pts
	if pts.size() > FILL_DECIMATE_FROM:
		# El teselado por ángulo mete decenas de puntos en tramos de pocos px:
		# para RELLENAR sobran y el triangulador de Godot (O(n²)) se atasca.
		src = _ve()._simplify_ring(pts, FILL_DECIMATE_TOL)
	_fill_cache = fill_polygons(src)
	_fill_key = key
	return _fill_cache

## Igual con huecos (subtrazados): par-impar en caché, con anillos diezmados
## cuando son enormes (y vuelta a los originales si algo no triangula).
var _eo_key: Array = []
var _eo_cache: Array = []

func _cached_evenodd(rings: Array) -> Array:
	var key := [curve.get_instance_id() if curve else 0, curve.get_baked_length() if curve else 0.0, _subs_rev]
	for r in rings:
		key.append((r as PackedVector2Array).size())
	if key == _eo_key:
		return _eo_cache
	if fill_rule == 1:   # se suman: cada parte por su cuenta
		_eo_cache = []
		for r in rings:
			_eo_cache.append_array(fill_polygons(r))
		_eo_key = key
		return _eo_cache
	# Primero con los anillos diezmados (mucho más rápido); si alguna pieza no
	# se triangula, con los originales (más lento, pero sin huecos en el relleno).
	var big := false
	var src: Array = []
	for r in rings:
		var ring: PackedVector2Array = r
		if ring.size() > 300:
			big = true
			src.append(_ve()._simplify_ring(ring, FILL_DECIMATE_TOL))
		else:
			src.append(ring)
	var res: Array = []
	if big:
		res = StrokeGeom.evenodd_fill(src)
		for poly in res:
			if (poly as PackedVector2Array).size() >= 3 and Geometry2D.triangulate_polygon(poly).is_empty():
				res = []
				break
	if res.is_empty():
		res = StrokeGeom.evenodd_fill(rings)
	_eo_cache = res
	_eo_key = key
	return _eo_cache

## VAL-66: relleno par-impar teselado en NATIVO (lyon, rust/vectopen_io
## fill.rs): robusto con huecos «pellizcados» y anillos que se cruzan, donde
## el triangulador de Godot fallaba y se rehacía con todos los puntos
## (~0,5 s por forma al abrir una foto vectorizada). {} si no hay librería
## nativa (Android) o no se pudo teselar: entonces _cached_evenodd.
var _eo_mesh_key: Array = []
var _eo_mesh: Dictionary = {}

const NATIVE_FILL_FROM := 200   # puntos: contornos sin huecos por debajo, por GDScript

func _cached_evenodd_mesh(rings: Array, evenodd: bool = true) -> Dictionary:
	var key := [evenodd, curve.get_instance_id() if curve else 0, curve.get_baked_length() if curve else 0.0, _subs_rev]
	for r in rings:
		key.append((r as PackedVector2Array).size())
	if key == _eo_mesh_key:
		return _eo_mesh
	_eo_mesh_key = key
	_eo_mesh = {}
	var io: Object = StrokeGeom._native_geom()
	if io != null and io.has_method("fill_mesh"):
		var m: Dictionary = io.fill_mesh(rings, evenodd)
		if (m.get("indices", PackedInt32Array()) as PackedInt32Array).size() >= 3:
			_eo_mesh = m
	return _eo_mesh

## ¿Este trazado recorta a sus hijos (máscara de recorte)?
func _is_mask() -> bool:
	return clip_children != CanvasItem.CLIP_CHILDREN_DISABLED

## Color del área. Una máscara SIN relleno recorta igual por su geometría
## (el recorte de Godot usa el alfa de lo que dibuja el padre: sin nada
## dibujado, los hijos se veían enteros, sin recortar).
## MÁSCARA DE TRAZO (0.2.6): recorta con su línea, no con el área.
func mask_by_stroke() -> bool:
	return _is_mask() and String(get_meta(&"mask_by", "")) == "stroke"

## Máscara de RELLENO: el trazo no recorta (se ve encima, mask_stroke.gd).
func mask_by_fill_only() -> bool:
	return _is_mask() and String(get_meta(&"mask_by", "")) == "fill"

func _area_color() -> Color:
	if mask_by_stroke():
		return Color(0, 0, 0, 0)
	if fill_color.a <= 0.0 and _is_mask():
		return Color(1, 1, 1, 1)
	return fill_color

## Polígonos que rellenan `pts` con la regla par-impar. Si el contorno se
## cruza a sí mismo (dos Bézier que se cortan, una «S» cerrada) la
## triangulación falla y antes no se dibujaba NADA: ni relleno ni recorte.
## Se parte en piezas simples (con agujeros) y se rellenan esas.
## Regla de «no cero» (la de Illustrator / Affinity): se rellenan TODAS las
## zonas cerradas, recorridas en un sentido o en el otro. Ojo: la
## triangulación de Godot «funciona» con un contorno que se cruza pero deja
## el relleno a medias (faltaban lazos enteros). Se une el contorno consigo
## mismo (Clipper): sale el área real, con sus huecos si los hay.
static func fill_polygons(pts: PackedVector2Array) -> Array:
	if pts.size() < 3:
		return []
	var union: Array = Geometry2D.merge_polygons(pts, pts)
	var whole := absf(_signed_area(pts))
	# Contorno simple (no se cruza): una sola pieza con su misma área.
	if union.size() == 1 and absf(absf(_signed_area(union[0])) - whole) <= maxf(whole * 0.001, 0.01) \
			and not Geometry2D.triangulate_polygon(pts).is_empty():
		return [pts]
	if union.is_empty():
		return []
	# Las zonas se tocan en los puntos de cruce: la unión puede salir como un
	# contorno «pellizcado» que no se triangula. Se separa en anillos simples.
	var rings: Array = []
	for r in union:
		rings.append_array(_split_pinched(r))
	return _nest_fill(rings)

## Relleno de anillos simples con sus huecos: cada anillo se mide desde un
## punto de su INTERIOR (los anillos comparten los puntos de cruce, y medir
## desde un vértice daba resultados al azar). Profundidad par = relleno,
## sus hijos directos = huecos. Nunca deja una zona sin pintar: un hueco que
## rompe la pieza se omite, y una pieza que no se triangula se corta en
## franjas (antes «decompose» fallaba, la zona parpadeaba y salía un error).
static func _nest_fill(rings_in: Array) -> Array:
	# Fuera los lazos microscópicos (donde un nodo toca otro tramo).
	var total := 0.0
	for r in rings_in:
		total += absf(_signed_area(r))
	var rings: Array = []
	for r in rings_in:
		if absf(_signed_area(r)) > maxf(total * 1e-5, 0.05):
			rings.append(r)
	var n := rings.size()
	var probe := PackedVector2Array()
	probe.resize(n)
	var tri_ok: Array = []
	for i in n:
		var r: PackedVector2Array = rings[i]
		var idx := Geometry2D.triangulate_polygon(r)
		tri_ok.append(not idx.is_empty())
		probe[i] = ((r[idx[0]] + r[idx[1]] + r[idx[2]]) / 3.0) if not idx.is_empty() else r[0]
	var depth := PackedInt32Array()
	depth.resize(n)
	for i in n:
		var d := 0
		for j in n:
			if i != j and Geometry2D.is_point_in_polygon(probe[i], rings[j]):
				d += 1
		depth[i] = d
	var out: Array = []
	for i in n:
		if depth[i] % 2 == 1:
			continue
		var poly: PackedVector2Array = rings[i]
		var ok: bool = tri_ok[i]
		for j in n:
			if depth[j] == depth[i] + 1 and Geometry2D.is_point_in_polygon(probe[j], rings[i]):
				var cand := StrokeGeom.bridge(poly, rings[j])
				if not Geometry2D.triangulate_polygon(cand).is_empty():
					poly = cand
					ok = true
		if ok:
			out.append(poly)
		else:
			out.append_array(_strip_fill(rings[i]))
	return out

## Plan B: la pieza cortada en franjas verticales (Clipper devuelve trozos
## simples) y se pintan los que se triangulan. Sin errores en el depurador.
static func _strip_fill(poly: PackedVector2Array, n_strips: int = 24) -> Array:
	var out: Array = []
	var r := Rect2(poly[0], Vector2.ZERO)
	for q in poly:
		r = r.expand(q)
	var w := maxf(r.size.x, 0.0001) / float(n_strips)
	for si in n_strips:
		var x0 := r.position.x + si * w - 0.001
		var x1 := x0 + w + 0.002
		var strip := PackedVector2Array([Vector2(x0, r.position.y - 1.0), Vector2(x1, r.position.y - 1.0), Vector2(x1, r.end.y + 1.0), Vector2(x0, r.end.y + 1.0)])
		for piece in Geometry2D.intersect_polygons(poly, strip):
			if (piece as PackedVector2Array).size() >= 3 and not Geometry2D.triangulate_polygon(piece).is_empty():
				out.append(piece)
	return out

## Parte un anillo que pasa dos veces por el mismo punto en anillos simples.
## Una tabla punto → posición en la pila: O(n) (antes se buscaba en toda la
## pila por cada punto: un contorno de 12 000 puntos tardaba más de 1 s).
static func _split_pinched(ring: PackedVector2Array) -> Array:
	var out: Array = []
	var stack := PackedVector2Array()
	var where := {}   # punto redondeado → índice en la pila
	for q in ring:
		var key := Vector2i(roundi(q.x * 1000.0), roundi(q.y * 1000.0))
		if where.has(key):
			var hit: int = where[key]
			var loop := stack.slice(hit)
			if loop.size() >= 3:
				out.append(loop)
			for k in range(hit, stack.size()):
				where.erase(Vector2i(roundi(stack[k].x * 1000.0), roundi(stack[k].y * 1000.0)))
			stack = stack.slice(0, hit)
		where[key] = stack.size()
		stack.append(q)
	if stack.size() >= 3:
		out.append(stack)
	return out

static func _signed_area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a * 0.5


## Puntos de una curva CERRADA incluyendo el tramo de cierre (último → primero)
## con sus asas. Curve2D no tiene ese tramo: antes se cerraba con una recta y
## a los círculos y formas curvas les faltaba un trozo (to_svg sí lo curvaba).
static func closed_points(c: Curve2D) -> PackedVector2Array:
	var pts := StrokeGeom.curve_points(c)
	var n := c.point_count
	if n < 2:
		return pts
	var o := c.get_point_out(n - 1)
	var i := c.get_point_in(0)
	if o.is_zero_approx() and i.is_zero_approx():
		return pts
	var seg := Curve2D.new()
	seg.add_point(c.get_point_position(n - 1), Vector2.ZERO, o)
	seg.add_point(c.get_point_position(0), i, Vector2.ZERO)
	var extra := StrokeGeom.curve_points(seg)
	if extra.size() > 2:
		pts.append_array(extra.slice(1, extra.size() - 1))
	return pts

## Grosor y color efectivos: por debajo de 1 px DE PANTALLA se dibuja a 1 px atenuado
## (si no, las líneas finas se ven punteadas o desaparecen).
func _render_width_color() -> Array:
	return StrokeGeom.render_width(self, stroke_width, stroke_color)

## Estilo efectivo + perfil (el "cónico" antiguo = sólido con perfil Afilado).
func _style_and_profile() -> Array:
	if stroke_style == 3:
		return [0, stroke_profile if not StrokeProfile.is_uniform(stroke_profile) else StrokeProfile.preset("taper")]
	return [stroke_style, stroke_profile if stroke_style == 0 else PackedVector2Array()]

func _stroke_mesh(pts: PackedVector2Array, is_closed: bool, width: float) -> Dictionary:
	var sp := _style_and_profile()
	return StrokeGeom.build(pts, is_closed, int(sp[0]), width,
		stroke_cap_start, stroke_cap_end, sp[1], stroke_dash_len, stroke_dash_gap,
		stroke_join, stroke_miter_limit, stroke_dash_offset, stroke_dash_pattern, stroke_bias)

var _strokes_key: Array = []
var _strokes: Dictionary = {}

## Trazo de TODAS las partes en una sola malla, en caché (un arte de 600
## líneas eran 600 mallas nuevas en cada redibujado).
func _draw_strokes(rings: Array, is_closed: bool) -> void:
	if rings.size() == 1:
		_draw_stroke_mesh(rings[0], is_closed)
		return
	if mask_by_fill_only():
		return
	var wc := _render_width_color()
	var key := [is_closed, wc[0], _subs_rev, _lod_key, hash(rings[0]), _style_and_profile(), stroke_cap_start, stroke_cap_end, stroke_dash_len,
		stroke_dash_gap, stroke_join, stroke_miter_limit, stroke_dash_offset, stroke_dash_pattern, stroke_bias]
	if key != _strokes_key:
		_strokes_key = key
		var pts := PackedVector2Array()
		var idx := PackedInt32Array()
		for r in rings:
			var m := _stroke_mesh(r, is_closed, float(wc[0]))
			var base := pts.size()
			pts.append_array(m["points"])
			for i in (m["indices"] as PackedInt32Array):
				idx.append(base + i)
		_strokes = {"points": pts, "indices": idx}
	_paint_stroke({"points": _strokes["points"], "indices": _strokes["indices"]}, wc)

func _draw_stroke_mesh(pts: PackedVector2Array, is_closed: bool) -> void:
	if mask_by_fill_only():
		return
	var wc := _render_width_color()
	_paint_stroke(_stroke_mesh(pts, is_closed, float(wc[0])), wc)

func _paint_stroke(m: Dictionary, wc: Array) -> void:
	if (m["indices"] as PackedInt32Array).is_empty():
		return
	if has_meta(&"stroke_pattern") and _Patterns.draw_stroke_mesh(self, m["indices"], m["points"]):
		return
	var cols := PackedColorArray([wc[1]])
	if has_gradient_stroke():
		StrokePaint.refine(m, stroke_gradient, stroke_gradient_type, stroke_gradient_angle)
		cols = stroke_colors_for(m["points"])
		var k: float = (wc[1] as Color).a / stroke_color.a if stroke_color.a > 0.0 else 1.0
		if k < 1.0:
			for i in cols.size():
				cols[i].a *= k
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), m["indices"], m["points"], cols)

func _pointer_size() -> float:
	return StrokeMarkers.size_for(stroke_width, stroke_pointer_scale)

## Grosor de línea de las puntas "de contorno" (flecha abierta, barra,
## anillo, triángulo hueco): el de la línea real del estilo.
func _pointer_line_width(at_start: bool) -> float:
	var sp := _style_and_profile()
	match int(sp[0]):
		4:
			return StrokeGeom.double_metrics(stroke_width).x
		9, 11, 12, 14:
			return maxf(1.0, stroke_width * 0.2)
		10:
			return maxf(1.0, stroke_width * 0.55)
	var prof: PackedVector2Array = sp[1]
	if not StrokeProfile.is_uniform(prof):
		return maxf(1.0, stroke_width * StrokeProfile.sample(prof, 0.0 if at_start else 1.0))
	return stroke_width

## Cuánto se acorta el cuerpo bajo cada punta, según su tipo y el estilo.
func _trim_len(type: int) -> float:
	# Con el doble, el borde exterior de las dos líneas está a ±grosor/2,
	# igual que el de una línea simple: el mismo recorte sirve para ambos.
	return StrokeMarkers.trim(type, _pointer_size(), stroke_width)

func _trim_for_pointers(points: PackedVector2Array) -> PackedVector2Array:
	var p := points
	if stroke_pointer_start > 0:
		p = StrokeMarkers.trim_points(p, _trim_len(stroke_pointer_start), true)
	if stroke_pointer_end > 0:
		p = StrokeMarkers.trim_points(p, _trim_len(stroke_pointer_end), false)
	return p if p.size() >= 2 else points

func _draw_pointers(points: PackedVector2Array) -> void:
	if closed or points.size() < 2:
		return
	var sz := _pointer_size()
	var col: Color = _render_width_color()[1]
	if stroke_pointer_start > 0:
		StrokeMarkers.draw(self, points[0], _end_dir(points, true, sz), stroke_pointer_start, sz, col, _pointer_line_width(true))
	if stroke_pointer_end > 0:
		StrokeMarkers.draw(self, points[points.size() - 1], _end_dir(points, false, sz), stroke_pointer_end, sz, col, _pointer_line_width(false))

## Dirección de la punta medida a lo largo del último tramo de longitud ~sz/2
## (el último segmento de la curva puede ser casi un punto y la flecha salía
## torcida).
func _end_dir(points: PackedVector2Array, at_start: bool, sz: float) -> Vector2:
	var n := points.size()
	var tip: Vector2 = points[0] if at_start else points[n - 1]
	var ref: Vector2 = tip
	var acc := 0.0
	for k in range(1, n):
		var q: Vector2 = points[k] if at_start else points[n - 1 - k]
		acc += q.distance_to(ref)
		ref = q
		if acc >= sz * 0.5:
			break
	var d := tip - ref
	return d.normalized() if d.length_squared() > 1e-10 else Vector2.RIGHT

func is_path_closed() -> bool:
	return closed

## Exporta este path como elemento <path> SVG a partir de los puntos horneados
## Curvas EXACTAS: cada tramo como Bézier cúbica (C) con sus manejadores
## (antes, la polilínea horneada cada 5 px).
func to_svg() -> String:
	if not curve or curve.point_count < 2:
		return ""
	var o := position
	var d := ""
	for cv in [curve] + Array(subpaths):
		var n: int = cv.point_count if cv else 0
		if n < 2:
			continue
		var p0: Vector2 = cv.get_point_position(0) + o
		d += "M %f,%f " % [p0.x, p0.y]
		var segs := n if closed else n - 1
		for k in segs:
			var i := k
			var j := (k + 1) % n
			var a: Vector2 = cv.get_point_position(i) + o
			var b: Vector2 = cv.get_point_position(j) + o
			var c1: Vector2 = a + cv.get_point_out(i)
			var c2: Vector2 = b + cv.get_point_in(j)
			d += "C %f,%f %f,%f %f,%f " % [c1.x, c1.y, c2.x, c2.y, b.x, b.y]
		if closed:
			d += "Z "
	d = d.strip_edges()

	var fill: String = fill_color.to_html() if (closed and fill_color.a > 0.0) else "none"
	var cap_str: String = "butt"
	if stroke_cap_end == 1: cap_str = "round"
	elif stroke_cap_end == 2: cap_str = "square"

	var dash_str: String = "none"
	var dl := stroke_dash_len
	var dg := stroke_dash_gap
	match stroke_style:
		1: dash_str = "%f,%f" % [dl, dg]
		2: dash_str = "0.01,%f" % [dg + stroke_width]
		5: dash_str = "%f,%f,0.01,%f" % [dl, dg, dg]
		6: dash_str = "%f,%f,0.01,%f,0.01,%f" % [dl, dg, dg, dg]
		7: dash_str = "%f,%f" % [dl * 2.5, dg]
		8: dash_str = "%f,%f" % [maxf(stroke_width, dl * 0.35), dg * 0.6]
		13: dash_str = "%f,%f" % [stroke_width, dg]

	return '<path d="%s" fill="%s"%s stroke="%s" stroke-width="%f" stroke-linecap="%s" stroke-dasharray="%s" />' % [
		d, fill, "" if subpaths.is_empty() or fill_rule == 1 else ' fill-rule="evenodd"', stroke_color.to_html(), stroke_width, cap_str, dash_str
	]

## Efectos en GPU con los shaders gaussianos exactos de las figuras
## (fx_poly_gpu). Canvas items propios en este diccionario.
const FxPolyGpu = preload("res://script_gdscript/shapes/fx_poly_gpu.gd")
const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")
var _fxgpu: Dictionary = {}

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and not _fxgpu.is_empty():
		FxPolyGpu.update_light_dirs(self, _fxgpu)
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE:
		FxPolyGpu.free_all(_fxgpu)

func _active_fx(kind: String) -> Dictionary:
	for fx in effects:
		if fx is Dictionary and bool(fx.get("enabled", true)) \
				and String(fx.get("type", "")).to_lower().replace(" ", "_") == kind:
			return fx
	return {}

## Desenfoque del trazado cerrado (antes no hacía nada).
func maybe_render_blur(points: PackedVector2Array) -> bool:
	var fx := _active_fx("blur")
	if fx.is_empty() or not is_inside_tree():
		FxPolyGpu.clear(_fxgpu, "blur")
		return false
	if not FxPolyGpu.blur(self, _fxgpu, points, fx, fill_color, stroke_color, stroke_width):
		return false
	for k in ["shadow", "inner", "glow"]:
		FxPolyGpu.clear(_fxgpu, k)
	return true

func draw_effects_shadows(points: PackedVector2Array) -> void:
	if _active_fx("drop_shadow").is_empty():
		FxPolyGpu.clear(_fxgpu, "shadow")
	var ds_n := 0
	if not effects.is_empty() and points.size() >= 3:
		for fx in FxLight.migrate_list(effects):
			if not (fx is Dictionary) or not bool(fx.get("enabled", true)):
				continue
			var type: String = FxLight.canonical(String(fx.get("type", "")))
			if type == "drop_shadow":
				# cada sombra en su capa (antes cada una borraba la anterior)
				_render_drop_shadow(points, fx, "shadow" if ds_n == 0 else "shadow%d" % ds_n)
				ds_n += 1
			elif type == "extrusion":
				_render_3d_extrusion(points, fx)
	FxPolyGpu.clear_extra(_fxgpu, "shadow", ds_n)

func draw_effects_overlays(points: PackedVector2Array) -> void:
	if _active_fx("inner_shadow").is_empty():
		FxPolyGpu.clear(_fxgpu, "inner")
	if _active_fx("inner_glow").is_empty():
		FxPolyGpu.clear(_fxgpu, "glow")
	FxPolyGpu.clear(_fxgpu, "blur")
	var light_used: Array = []
	var inner_n := 0
	for fx in FxLight.migrate_list(effects):
		if not (fx is Dictionary) or not bool(fx.get("enabled", true)) or points.size() < 3:
			continue
		var type: String = FxLight.canonical(String(fx.get("type", "")))
		if type in ["3d", "bevel_emboss"]:
			if is_inside_tree() and not light_used.has(type):
				light_used.append(type)
				FxPolyGpu.light(self, _fxgpu, points, fx, type)
				set_notify_transform(true)
			continue
		match type:
			"inner_shadow":
				_render_inner_shadow(points, fx, "inner" if inner_n == 0 else "inner%d" % inner_n)
				inner_n += 1
			"outline":
				_render_outline_effect(points, fx)
			"color_overlay":
				_render_color_overlay(points, fx)
			"gradient_overlay":
				_render_gradient_overlay(points, fx)
			"inner_glow":
				_render_inner_glow(points, fx)
	for k in ["3d", "bevel_emboss"]:
		if not light_used.has(k):
			FxPolyGpu.clear(_fxgpu, k + "mul")
			FxPolyGpu.clear(_fxgpu, k + "scr")
	FxPolyGpu.clear_extra(_fxgpu, "inner", inner_n)

func _parse_fx_color(val: Variant, default_col: Color) -> Color:
	if val is Color:
		return val
	if val is String:
		return Color.from_string(val, default_col)
	if val is Array and val.size() >= 3:
		var a: float = float(val[3]) if val.size() >= 4 else 1.0
		return Color(float(val[0]), float(val[1]), float(val[2]), a)
	return default_col

func _render_drop_shadow(points: PackedVector2Array, fx: Dictionary, key: String = "shadow") -> void:
	var offset := Vector2(float(fx.get("offset_x", 4.0)), float(fx.get("offset_y", 4.0)))
	var blur := maxf(0.0, float(fx.get("blur", 6.0)))
	var spread := float(fx.get("spread", 0.0))
	var base_col := _parse_fx_color(fx.get("color", null), Color(0.0, 0.0, 0.0, 0.4))
	if base_col.a <= 0.001:
		return
	if is_inside_tree():
		FxPolyGpu.drop_shadow(self, _fxgpu, points, fx, key)
		return

	if blur <= 0.5:
		var shifted := PackedVector2Array()
		for p in points:
			shifted.append(p + offset)
		if spread != 0.0:
			var polys := Geometry2D.offset_polygon(shifted, spread, Geometry2D.JOIN_ROUND)
			for poly in polys:
				var outside := Geometry2D.clip_polygons(poly, points)
				for out_p in outside:
					if out_p.size() >= 3:
						draw_colored_polygon(out_p, base_col)
		else:
			var outside := Geometry2D.clip_polygons(shifted, points)
			for out_p in outside:
				if out_p.size() >= 3:
					draw_colored_polygon(out_p, base_col)
		return

	# Falloff multi-paso de alta densidad (22 pasadas con curva Gaussiana continua)
	var passes: int = clampi(int(blur * 1.5), 12, 24)
	var max_expand: float = blur * 1.4 + spread
	var min_expand: float = spread - blur * 0.15

	for i in range(passes):
		var t: float = float(i) / float(passes - 1) if passes > 1 else 0.0
		var exp_dist: float = lerpf(min_expand, max_expand, t)
		var factor: float = exp(-2.5 * t * t)
		var pass_alpha: float = (base_col.a / float(passes)) * factor * 1.85
		pass_alpha = clampf(pass_alpha, 0.002, 1.0)
		var pass_col := Color(base_col.r, base_col.g, base_col.b, pass_alpha)

		var offset_pts := Geometry2D.offset_polygon(points, exp_dist, Geometry2D.JOIN_ROUND)
		if offset_pts.is_empty():
			continue
		for poly in offset_pts:
			if poly.size() >= 3:
				var translated := PackedVector2Array()
				for pt in poly:
					translated.append(pt + offset)
				var outside := Geometry2D.clip_polygons(translated, points)
				for out_p in outside:
					if out_p.size() >= 3:
						draw_colored_polygon(out_p, pass_col)

func _render_inner_shadow(points: PackedVector2Array, fx: Dictionary, key: String = "inner") -> void:
	var offset := Vector2(float(fx.get("offset_x", 2.0)), float(fx.get("offset_y", 2.0)))
	var blur := maxf(0.5, float(fx.get("blur", 4.0)))
	var spread := float(fx.get("spread", fx.get("choke", 0.0)))
	var base_col := _parse_fx_color(fx.get("color", null), Color(0.0, 0.0, 0.0, 0.5))
	if base_col.a <= 0.001 or points.size() < 3:
		return
	if is_inside_tree():
		FxPolyGpu.inner_shadow(self, _fxgpu, key, points, fx)
		return

	var passes: int = clampi(int(blur * 1.5), 8, 20)
	for i in range(passes):
		var t: float = float(i) / float(passes - 1) if passes > 1 else 0.0
		var inward: float = lerpf(0.0, blur * 1.2, t)
		var factor: float = exp(-2.2 * t * t)
		var pass_alpha: float = (base_col.a / float(passes)) * factor * 2.0
		pass_alpha = clampf(pass_alpha, 0.002, 1.0)
		var pass_col := Color(base_col.r, base_col.g, base_col.b, pass_alpha)

		var shifted := PackedVector2Array()
		for pt in points:
			shifted.append(pt + offset)

		var caster_polys: Array[PackedVector2Array]
		var total_offset: float = spread - inward
		if absf(total_offset) > 0.05:
			caster_polys = Geometry2D.offset_polygon(shifted, -total_offset, Geometry2D.JOIN_ROUND)
		else:
			caster_polys = [shifted]

		if caster_polys.is_empty():
			draw_colored_polygon(points, pass_col)
		else:
			for caster in caster_polys:
				if caster.size() >= 3:
					var crescents := Geometry2D.clip_polygons(points, caster)
					for cres in crescents:
						if cres.size() >= 3:
							draw_colored_polygon(cres, pass_col)

func _render_outline_effect(points: PackedVector2Array, fx: Dictionary) -> void:
	var width := maxf(0.5, float(fx.get("width", 2.0)))
	var col := _parse_fx_color(fx.get("color", null), Color.BLACK)
	if col.a <= 0.001:
		return
	# Contorno EXTERIOR: banda de `width` pegada por fuera del borde.
	var outer := Geometry2D.offset_polygon(points, width * 0.5, Geometry2D.JOIN_ROUND)
	if outer.is_empty():
		outer = [points]
	for poly in outer:
		var ring := PackedVector2Array(poly)
		if ring.size() < 2:
			continue
		ring.append(ring[0])
		draw_polyline(ring, col, width, true)

## Superposición de degradado con el degradado PROPIO del efecto (colores,
## posiciones y ángulo), igual que en VectorShape.
func _render_gradient_overlay(points: PackedVector2Array, fx: Dictionary) -> void:
	var opacity := clampf(float(fx.get("opacity", 1.0)), 0.0, 1.0)
	if opacity <= 0.001 or points.size() < 3:
		return
	var tex: Texture2D = load("res://script_gdscript/text/text_fx.gd")._gradient_texture(fx)
	var lo := points[0]
	var hi := points[0]
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	var sz := (hi - lo).max(Vector2(0.001, 0.001))
	var uvs := PackedVector2Array()
	uvs.resize(points.size())
	for i in points.size():
		uvs[i] = (points[i] - lo) / sz
	draw_colored_polygon(points, Color(1, 1, 1, opacity), uvs, tex)

func _render_color_overlay(points: PackedVector2Array, fx: Dictionary) -> void:
	var col := _parse_fx_color(fx.get("color", null), Color(1.0, 0.0, 0.0, 1.0))
	var opacity := clampf(float(fx.get("opacity", 1.0)), 0.0, 1.0)
	var final_col := Color(col.r, col.g, col.b, col.a * opacity)
	if final_col.a <= 0.001:
		return
	draw_colored_polygon(points, final_col)

func _render_inner_glow(points: PackedVector2Array, fx: Dictionary) -> void:
	var col := _parse_fx_color(fx.get("color", null), Color.WHITE)
	# radius / opacity del panel (antes "intensity", que el panel no envía).
	var radius := maxf(0.5, float(fx.get("radius", 8.0 * float(fx.get("intensity", 1.0)))))
	var opacity := clampf(float(fx.get("opacity", 1.0)), 0.0, 1.0)
	var glow_fx := {
		"offset_x": 0.0,
		"offset_y": 0.0,
		"blur": radius,
		"color": Color(col.r, col.g, col.b, clampf(col.a * opacity, 0.0, 1.0))
	}
	if is_inside_tree():
		FxPolyGpu.inner_glow(self, _fxgpu, points, fx)
		return
	_render_inner_shadow(points, glow_fx)

func _render_3d_extrusion(points: PackedVector2Array, fx: Dictionary) -> void:
	# Malla con paredes iluminadas por una luz fija y degradado de profundidad
	# (fx_extrude.gd). Antes la luz iba opuesta a la extrusión: todas las
	# paredes visibles salían casi igual de oscuras y parecía una sombra.
	if points.size() < 3:
		return
	var base_col: Color = fill_color if fill_color.a > 0.05 else (stroke_color if stroke_color.a > 0.05 else Color(0.5, 0.5, 0.5, 1.0))
	@warning_ignore("integer_division")
	var key := var_to_str([fx, base_col, points.size(), points[0], points[points.size() / 2]])
	if key != _extrude_key:
		_extrude_key = key
		_extrude_mesh = load("res://script_gdscript/shapes/fx_extrude.gd").build([points], [points], fx, base_col)
	if _extrude_mesh:
		draw_mesh(_extrude_mesh, null)

var _extrude_mesh: ArrayMesh = null
var _extrude_key := ""

func get_evaluated_geometry() -> Array[PackedVector2Array]:
	if not curve:
		return []
	var pts := curve.get_baked_points()
	if pts.is_empty():
		return []
	var out: Array[PackedVector2Array] = [pts]
	# VAL-16: agujeros, islas y líneas sueltas también son geometría del objeto
	for c in subpaths:
		if c and c.point_count >= (3 if closed else 2):
			out.append(c.get_baked_points())
	return out

## Contornos reales para los efectos: trazado cerrado con agujeros / islas.
func fx_contours(points: PackedVector2Array) -> Array:
	if closed:
		var g: Array = get_evaluated_geometry()
		if g.size() > 1:
			return g
	return [points]

func get_effect_points() -> PackedVector2Array:
	if not curve:
		return PackedVector2Array()
	return curve.get_baked_points()

func _render_3d_bevel(points: PackedVector2Array, fx: Dictionary) -> void:
	if points.size() < 3:
		return
	var bevel_size: float = maxf(0.0, float(fx.get("bevel", 8.0)))
	var highlight_pct: float = clampf(float(fx.get("highlight", 70.0)), 0.0, 100.0)
	var shadow_pct: float = clampf(float(fx.get("shadow", 60.0)), 0.0, 100.0)
	var angle_deg: float = float(fx.get("angle", 45.0))
	var rad: float = deg_to_rad(angle_deg)
	var dir := Vector2(cos(rad), sin(rad))
	var light_dir := -dir

	if bevel_size <= 0.2:
		return

	# Bisel suave multi-paso con mayor densidad (16 pases) y decaimiento continuo
	var passes: int = clampi(int(bevel_size * 1.5), 8, 18)
	for i in range(passes):
		var t0: float = float(i) / float(passes)
		var t1: float = float(i + 1) / float(passes)
		var d0: float = bevel_size * t0
		var d1: float = bevel_size * t1

		var outer_polys: Array[PackedVector2Array]
		if d0 > 0.05:
			outer_polys = Geometry2D.offset_polygon(points, -d0, Geometry2D.JOIN_ROUND)
		else:
			outer_polys = [points]
		if outer_polys.is_empty():
			continue

		var inner_polys := Geometry2D.offset_polygon(points, -d1, Geometry2D.JOIN_ROUND)
		if inner_polys.is_empty():
			continue

		var bands := Geometry2D.clip_polygons(outer_polys[0], inner_polys[0])
		if bands.is_empty():
			continue

		var shift_dist: float = (d1 - d0) * 1.2 + 0.5

		# Highlight
		if highlight_pct > 0.5:
			var shifted_for_hl := PackedVector2Array()
			for pt in inner_polys[0]:
				shifted_for_hl.append(pt - light_dir * shift_dist)
			var hl_alpha: float = (highlight_pct / 100.0) * pow(1.0 - t0, 0.8) * (0.8 / float(passes))
			hl_alpha = clampf(hl_alpha, 0.002, 0.9)
			var hl_col := Color(1.0, 1.0, 1.0, hl_alpha)
			for b_poly in bands:
				var hl_crescents := Geometry2D.clip_polygons(b_poly, shifted_for_hl)
				for cres in hl_crescents:
					if cres.size() >= 3:
						draw_colored_polygon(cres, hl_col)

		# Shadow
		if shadow_pct > 0.5:
			var shifted_for_sh := PackedVector2Array()
			for pt in inner_polys[0]:
				shifted_for_sh.append(pt + light_dir * shift_dist)
			var sh_alpha: float = (shadow_pct / 100.0) * pow(1.0 - t0, 0.8) * (0.8 / float(passes))
			sh_alpha = clampf(sh_alpha, 0.002, 0.9)
			var sh_col := Color(0.0, 0.0, 0.0, sh_alpha)
			for b_poly in bands:
				var sh_crescents := Geometry2D.clip_polygons(b_poly, shifted_for_sh)
				for cres in sh_crescents:
					if cres.size() >= 3:
						draw_colored_polygon(cres, sh_col)

	# Cresta especular suave
	if highlight_pct > 10.0 and points.size() >= 3:
		var shifted_edge := PackedVector2Array()
		for pt in points:
			shifted_edge.append(pt - light_dir * 1.2)
		var edge_hl := Geometry2D.clip_polygons(points, shifted_edge)
		var edge_col := Color(1.0, 1.0, 1.0, clampf((highlight_pct / 100.0) * 0.35, 0.02, 0.7))
		for poly in edge_hl:
			if poly.size() >= 3:
				draw_colored_polygon(poly, edge_col)
