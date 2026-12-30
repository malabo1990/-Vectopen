# =============================================================================
# VECTOPEN — PANEL DE POLÍGONOS Y ESTRELLAS
# RUTA: res://script_gdscript/ui/panel_polygon.gd
#
# Cinco figuras paramétricas, cada una UNA sola cosa:
#   · Polígono: de 3 lados (triángulo) a "∞" (64+): cuadrado, rombo,
#     pentágono… son preajustes del MISMO polígono regular (lados, giro,
#     proporción, redondeo).
#   · Estrella: puntas, profundidad, redondeo de puntas y de valles, giro
#     (antes "estrella 4" y "estrella 5" eran dos botones).
#   · Rectángulo (radio o 4 esquinas), Elipse (anillo / tarta / arco), Gota.
#
# Edición EN VIVO sobre la selección: arrastrar un campo cambia la figura al
# momento y deja UN paso de deshacer al soltar (antes cada paso del
# deslizador era una entrada del historial y el panel se reconstruía entero
# con cada cambio, rompiendo el arrastre). La sincronización con la
# selección solo actualiza valores: nunca reconstruye los controles.
# =============================================================================
class_name PanelPolygon
extends PanelContainer

const NumField = preload("res://script_gdscript/ui/pro/pro_num_field.gd")
const CornerRound = preload("res://script_gdscript/shapes/corner_round.gd")

## Icono dibujado de una figura (contorno normalizado). Se pinta con el color
## del tema y queda nítido a cualquier escala; cada preajuste muestra SU
## geometría real (antes eran nombres de texto).
class ShapeIcon extends Control:
	var pts := PackedVector2Array()
	var color := Color.WHITE
	var fill_alpha := 0.18
	func _init(points: PackedVector2Array) -> void:
		pts = PanelPolygon._normalized(points)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
	func _draw() -> void:
		if pts.size() < 3:
			return
		var r := minf(size.x, size.y) * 0.36
		var c := size / 2.0
		var out := PackedVector2Array()
		for p in pts:
			out.append(c + p * r)
		if Geometry2D.triangulate_polygon(out).size() > 0:
			draw_colored_polygon(out, Color(color, fill_alpha))
		out.append(out[0])
		draw_polyline(out, color, 1.4, true)

signal shape_created(shape: Node)
signal closed

enum Kind { POLYGON, STAR, RECTANGLE, ELLIPSE, DROP, CUSTOM }

## Contornos de los iconos de pestaña y preajustes.
static func _normalized(points: PackedVector2Array) -> PackedVector2Array:
	if points.is_empty():
		return points
	var bb := Rect2(points[0], Vector2.ZERO)
	for p in points:
		bb = bb.expand(p)
	var k := 2.0 / maxf(bb.size.x, bb.size.y)
	var out := PackedVector2Array()
	for p in points:
		out.append((p - bb.get_center()) * k)
	return out

static func poly_points(sides: int, angle_deg: float = 0.0, aspect: float = 1.0, round_px: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in sides:
		var a := TAU * i / sides - PI / 2.0 + deg_to_rad(angle_deg)
		pts.append(Vector2(cos(a) * aspect, sin(a)) * 40.0)
	return CornerRound.round(pts, PackedFloat32Array([round_px])) if round_px > 0.0 else pts

static func star_points(n: int, ratio: float, round_out: float = 0.0, round_in: float = -1.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := PI * i / n - PI / 2.0
		pts.append(Vector2(cos(a), sin(a)) * (40.0 if i % 2 == 0 else 40.0 * ratio))
	if round_out <= 0.0 and round_in <= 0.0:
		return pts
	return CornerRound.round(pts, _alt_radii(n, round_out, round_in if round_in >= 0.0 else round_out))

static func _alt_radii(n: int, a: float, b: float) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	for i in n * 2:
		r.append(a if i % 2 == 0 else b)
	return r

static func kind_icon(k: int) -> PackedVector2Array:
	match k:
		Kind.POLYGON: return poly_points(5)
		Kind.STAR: return star_points(5, 0.45)
		Kind.RECTANGLE: return CornerRound.round(PackedVector2Array([Vector2(-48, -34), Vector2(48, -34), Vector2(48, 34), Vector2(-48, 34)]), PackedFloat32Array([10.0]))
		Kind.ELLIPSE: return poly_points(48)
		Kind.DROP: return WaterDropTool.drop_points(40.0, 0.0, 0.5)
		Kind.CUSTOM: return custom_points("heart")
	return PackedVector2Array()

## Formas sueltas (corazón, flecha, nube…): contorno en ±1, listo para
## escalar. Curvas muestreadas como la gota, para que se puedan editar con
## nodos, combinar (booleanas) y exportar como cualquier polígono.
const CUSTOM_PRESETS := [
	["Corazón clásico", "heart"], ["Corazón suave", "heart_soft"], ["Corazón geométrico", "heart_geo"], ["Corazón estilizado", "heart_tall"],
	["Escudo", "shield"], ["Diamante", "diamond"], ["Hoja", "leaf"], ["Trébol", "clover"],
	["Flecha", "arrow"], ["Flecha doble", "arrow2"], ["Cruz", "cross"],
	["Luna", "moon"], ["Rayo", "bolt"], ["Bocadillo", "bubble"], ["Nube", "cloud"],
]
const DROP_PRESETS := [
	["Afilada", 0.0], ["Lágrima", 0.30], ["Clásica", 0.50], ["Redonda", 0.90],
]

static func _circle_pts(c: Vector2, r: float, n: int = 48) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		out.append(c + Vector2.from_angle(TAU * i / n) * r)
	return out

## De varios contornos (resultado de unir/recortar), el de mayor área.
static func _largest(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := -1.0
	for pp in polys:
		var poly: PackedVector2Array = pp
		var area := 0.0
		for i in poly.size():
			area += poly[i].cross(poly[(i + 1) % poly.size()])
		if absf(area) > best_area:
			best_area = absf(area)
			best = poly
	return best

static func custom_points(id: String) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match id:
		"heart":
			for i in 96:
				var t := TAU * i / 96.0
				pts.append(Vector2(16.0 * pow(sin(t), 3),
					-(13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t))))
		"heart_soft":
			for i in 96:
				var t := TAU * i / 96.0
				pts.append(Vector2(17.5 * pow(sin(t), 3),
					-(12.5 * cos(t) - 4.2 * cos(2 * t) - 1.4 * cos(3 * t) - 0.6 * cos(4 * t))))
		"heart_geo":
			var sq := PackedVector2Array([Vector2(0, 48), Vector2(-34, 14), Vector2(0, -20), Vector2(34, 14)])
			var c1 := _circle_pts(Vector2(-17, -3), 24.0, 48)
			var c2 := _circle_pts(Vector2(17, -3), 24.0, 48)
			pts = _largest(Geometry2D.merge_polygons(_largest(Geometry2D.merge_polygons(sq, c1)), c2))
		"heart_tall":
			for i in 96:
				var t := TAU * i / 96.0
				pts.append(Vector2(13.0 * pow(sin(t), 3),
					-(15.0 * cos(t) - 5.2 * cos(2 * t) - 2.2 * cos(3 * t) - cos(4 * t))))
		"shield":
			pts = PackedVector2Array([Vector2(0, -50), Vector2(42, -34), Vector2(38, 12), Vector2(0, 50), Vector2(-38, 12), Vector2(-42, -34)])
		"diamond":
			pts = PackedVector2Array([Vector2(-24, -44), Vector2(24, -44), Vector2(48, -14), Vector2(0, 48), Vector2(-48, -14)])
		"leaf":
			for i in 64:
				var t := float(i) / 64.0
				var x := sin(t * PI) * 34.0
				var y := lerpf(-50.0, 50.0, t)
				pts.append(Vector2(x, y))
			for i in range(63, -1, -1):
				var t := float(i) / 64.0
				var x := -sin(t * PI) * 34.0
				var y := lerpf(-50.0, 50.0, t)
				pts.append(Vector2(x, y))
		"clover":
			var base := _circle_pts(Vector2(0, -22), 24.0, 40)
			for c in [Vector2(22, 0), Vector2(0, 22), Vector2(-22, 0)]:
				base = _largest(Geometry2D.merge_polygons(base, _circle_pts(c, 24.0, 40)))
			pts = base
		"arrow":
			pts = PackedVector2Array([Vector2(-50, -14), Vector2(8, -14), Vector2(8, -36), Vector2(50, 0),
				Vector2(8, 36), Vector2(8, 14), Vector2(-50, 14)])
		"arrow2":
			pts = PackedVector2Array([Vector2(-50, 0), Vector2(-18, -32), Vector2(-18, -12), Vector2(18, -12),
				Vector2(18, -32), Vector2(50, 0), Vector2(18, 32), Vector2(18, 12), Vector2(-18, 12), Vector2(-18, 32)])
		"cross":
			var w := 16.0
			pts = PackedVector2Array([Vector2(-w, -50), Vector2(w, -50), Vector2(w, -w), Vector2(50, -w),
				Vector2(50, w), Vector2(w, w), Vector2(w, 50), Vector2(-w, 50), Vector2(-w, w),
				Vector2(-50, w), Vector2(-50, -w), Vector2(-w, -w)])
		"moon":
			pts = _largest(Geometry2D.clip_polygons(_circle_pts(Vector2.ZERO, 50.0, 96), _circle_pts(Vector2(24, -12), 42.0, 96)))
		"bolt":
			pts = PackedVector2Array([Vector2(10, -50), Vector2(-28, 8), Vector2(-4, 8), Vector2(-14, 50),
				Vector2(30, -10), Vector2(5, -10), Vector2(22, -50)])
		"bubble":
			var box := CornerRound.round(PackedVector2Array([Vector2(-50, -38), Vector2(50, -38), Vector2(50, 22), Vector2(-50, 22)]), PackedFloat32Array([14.0]))
			var tail := PackedVector2Array([Vector2(-28, 10), Vector2(-4, 10), Vector2(-34, 46)])
			pts = _largest(Geometry2D.merge_polygons(box, tail))
		"cloud":
			pts = PackedVector2Array([Vector2(-30, 4), Vector2(30, 4), Vector2(30, 28), Vector2(-30, 28)])
			for c in [[Vector2(-28, 8), 20.0], [Vector2(-8, -8), 24.0], [Vector2(16, -2), 20.0], [Vector2(32, 12), 16.0]]:
				pts = _largest(Geometry2D.merge_polygons(pts, _circle_pts(c[0], c[1])))
	return _normalized(pts)

const KIND_INFO := {
	Kind.POLYGON: {"label": "Polígono", "tip": "Polígono regular: de 3 lados a ∞"},
	Kind.STAR: {"label": "Estrella", "tip": "Estrella: puntas, profundidad y redondeo"},
	Kind.RECTANGLE: {"label": "Rectángulo", "tip": "Rectángulo / cuadrado con esquinas redondeadas"},
	Kind.ELLIPSE: {"label": "Elipse", "tip": "Elipse, anillo, tarta o arco"},
	Kind.DROP: {"label": "Gota", "tip": "Gota / lágrima"},
	Kind.CUSTOM: {"label": "Formas", "tip": "Corazón, flecha, cruz, luna, rayo, bocadillo, nube…"},
}

## Preajustes de polígono: [nombre, lados, giro°, proporción]
const POLY_PRESETS := [
	["Triángulo", 3, 0.0, 1.0], ["Cuadrado", 4, 45.0, 1.0], ["Rombo", 4, 0.0, 0.7],
	["Pentágono", 5, 0.0, 1.0], ["Hexágono", 6, 0.0, 1.0], ["Octógono", 8, 22.5, 1.0],
	["Dodecágono", 12, 0.0, 1.0], ["∞", 64, 0.0, 1.0],
]
## Preajustes de estrella (VectorForge): nombre + diccionario de parámetros.
const STAR_PRESETS := [
	["Clásica", {"points_count": 5, "inner_radius_ratio": 0.382, "star_radius": 0.0, "inner_corner_radius": -1.0, "bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Redondeada", {"points_count": 5, "inner_radius_ratio": 0.46, "star_radius": 10.0, "inner_corner_radius": 8.0, "bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Rosa de los Vientos", {"points_count": 8, "inner_radius_ratio": 0.28, "star_radius": 0.0, "inner_corner_radius": 0.0, "bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 42.0, "alt_angle": 0.0}],
	["Engranaje", {"points_count": 16, "inner_radius_ratio": 0.78, "star_radius": 2.5, "inner_corner_radius": 2.5, "bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Sello certificado", {"points_count": 24, "inner_radius_ratio": 0.86, "star_radius": 2.0, "inner_corner_radius": 2.0, "bulge": 12.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Flor geométrica", {"points_count": 8, "inner_radius_ratio": 0.54, "star_radius": 18.0, "inner_corner_radius": 0.0, "bulge": 38.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Espiral cósmica", {"points_count": 7, "inner_radius_ratio": 0.38, "star_radius": 4.0, "inner_corner_radius": 4.0, "bulge": -24.0, "bulge_skew": 18.0, "twist": 26.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
	["Brillo", {"points_count": 4, "inner_radius_ratio": 0.18, "star_radius": 0.0, "inner_corner_radius": 10.0, "bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0}],
]

## Preajustes de círculo / elipse (CircleForge): nombre + diccionario de parámetros.
const CIRCLE_PRESETS := [
	["Círculo puro", {"shape_mode": "whole", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 2.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Anillo (Donut)", {"shape_mode": "donut", "ring_ratio": 0.52, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 2.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Sector / Pac-Man", {"shape_mode": "pie", "ring_ratio": 0.5, "start_angle_deg": 35.0, "end_angle_deg": 325.0, "lame_exp": 2.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Arco 270°", {"shape_mode": "arc", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 270.0, "lame_exp": 2.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Squircle (iOS)", {"shape_mode": "whole", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 4.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Astroide / Lente", {"shape_mode": "whole", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 0.55, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Flor onda", {"shape_mode": "whole", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 2.0, "wave_freq": 8, "wave_amp": 9.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
	["Anillo Squircle", {"shape_mode": "donut", "ring_ratio": 0.55, "start_angle_deg": 0.0, "end_angle_deg": 360.0, "lame_exp": 4.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0}],
]

static func _star_preset_icon(cfg: Dictionary) -> PackedVector2Array:
	var st := VectorStar.new()
	st.size = Vector2(80, 80)
	st.points_count = int(cfg.get("points_count", 5))
	st.inner_radius_ratio = float(cfg.get("inner_radius_ratio", 0.382))
	st.corner_radius = float(cfg.get("star_radius", 0.0)) * 0.55
	var ir: float = float(cfg.get("inner_corner_radius", -1.0))
	st.inner_corner_radius = ir * 0.55 if ir >= 0.0 else -1.0
	st.bulge = float(cfg.get("bulge", 0.0))
	st.bulge_skew = float(cfg.get("bulge_skew", 0.0))
	st.twist = float(cfg.get("twist", 0.0))
	st.radial_twist = float(cfg.get("radial_twist", 0.0))
	st.alt_radius = float(cfg.get("alt_radius", 0.0))
	st.alt_angle = float(cfg.get("alt_angle", 0.0))
	var pts: PackedVector2Array = st.get_effect_points()
	st.free()
	return pts

static func _circle_preset_icon(cfg: Dictionary) -> PackedVector2Array:
	var ci := VectorCircle.new()
	ci.size = Vector2(80, 80)
	ci.shape_mode = String(cfg.get("shape_mode", "whole"))
	ci.inner_radius_ratio = float(cfg.get("ring_ratio", 0.5))
	ci.start_angle_deg = float(cfg.get("start_angle_deg", 0.0))
	ci.end_angle_deg = float(cfg.get("end_angle_deg", 360.0))
	ci.lame_exp = float(cfg.get("lame_exp", 2.0))
	ci.wave_freq = int(cfg.get("wave_freq", 0))
	ci.wave_amp = float(cfg.get("wave_amp", 0.0)) * 0.6
	ci.wave_phase = float(cfg.get("wave_phase", 0.0))
	ci.taper_x = float(cfg.get("taper_x", 0.0))
	ci.taper_y = float(cfg.get("taper_y", 0.0))
	var pts: PackedVector2Array = ci.get_effect_points()
	ci.free()
	return pts

var kind: Kind = Kind.POLYGON
var _advanced_mode: bool = false
var _mode_btns: Array[Button] = []
## Valores actuales (para crear figuras nuevas y mostrar).
var values := {
	"sides": 5, "corner_radius": 0.0, "poly_angle": 0.0, "poly_aspect": 1.0,
	"points_count": 5, "inner_radius_ratio": 0.382, "star_radius": 0.0, "inner_corner_radius": -1.0, "star_angle": 0.0,
	"bulge": 0.0, "bulge_skew": 0.0, "twist": 0.0, "radial_twist": 0.0, "alt_radius": 0.0, "alt_angle": 0.0,
	"rect_radius": 0.0, "independent": false, "corner_tl": 0.0, "corner_tr": 0.0, "corner_br": 0.0, "corner_bl": 0.0,
	"corner_style": "round", "corner_style_tl": "round", "corner_style_tr": "round", "corner_style_br": "round", "corner_style_bl": "round",
	"shape_mode": "whole", "ring_ratio": 0.5, "start_angle_deg": 0.0, "end_angle_deg": 360.0,
	"lame_exp": 2.0, "wave_freq": 0, "wave_amp": 0.0, "wave_phase": 0.0, "taper_x": 0.0, "taper_y": 0.0, "corner_round": 0.0,
	"drop_curvature": 0.5, "custom_shape": "heart",
}

## Valores del último panel abierto: las herramientas de dibujo (arrastrar
## en el lienzo) crean las figuras con ellos.
static var shared: Dictionary = {}

static func setting(key: String, def: Variant) -> Variant:
	return shared.get(key, def)

## Herramienta de dibujo de cada pestaña.
const KIND_TOOL := {Kind.POLYGON: "pentagon", Kind.STAR: "star", Kind.RECTANGLE: "rectangle",
	Kind.ELLIPSE: "ellipse", Kind.DROP: "waterdrop", Kind.CUSTOM: ""}

## Herramienta de dibujo de la figura elegida. La barra inferior de Modern
## tiene UN botón de figuras (como Smart) y activa esta.
static var current_tool: String = "pentagon"

## Herramientas que dibujan figuras de este panel -> su pestaña.
const TOOL_KIND := {"pentagon": Kind.POLYGON, "triangle": Kind.POLYGON, "star": Kind.STAR,
	"star4": Kind.STAR, "star5": Kind.STAR, "rectangle": Kind.RECTANGLE,
	"ellipse": Kind.ELLIPSE, "waterdrop": Kind.DROP}

var _title: Label = null
var _tabs: Dictionary = {}          # Kind -> Button
var _params: VBoxContainer = null
var _fields: Dictionary = {}        # clave de values -> control
var _status: Label = null
var _btn_create: Button = null
var _labels: Array[Label] = []
var _chips: Array[Button] = []
var _syncing := false
var _live_before: Dictionary = {}   # prop -> {figura: valor}

func _init() -> void:
	shared = values

func _ready() -> void:
	ToolPanelDock.normalize_fonts(self)
	_build()
	# Atajos (R, O, S…) o la barra de Modern: la pestaña sigue a la herramienta.
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("data_tool_changed"):
		ge.data_tool_changed.connect(func(t: String) -> void:
			var tl := String(t).to_lower()
			if TOOL_KIND.has(tl):
				current_tool = tl
				set_kind(TOOL_KIND[tl]))
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(_on_inspector_changed)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_dock.call_deferred()
			_on_inspector_changed({}))
	resized.connect(_dock)
	_apply_theme()
	_on_inspector_changed({})

## Separado 10 px de la barra de herramientas: el ancho real depende del
## contenido, así que el borde derecho se recoloca cada vez que cambia.
const DOCK_GAP := 10.0

func _dock() -> void:
	# Regla común de la interfaz: 10 px del BORDE EXTERIOR del panel de capas,
	# a su izquierda (Smart) o a su derecha (Modern / Professional).
	var adaptive := get_tree().root.find_child("AdaptiveUIManager", true, false) if is_inside_tree() else null
	if adaptive and adaptive.has_method("_align_subpanel"):
		adaptive._align_subpanel(self)
		return
	var bar := get_parent().get_node_or_null("PanelContainer") as Control if get_parent() else null
	if bar == null or bar == self:
		return
	var x := bar.position.x - DOCK_GAP - size.x
	if not is_equal_approx(position.x, x):
		position.x = x

# ── construcción ─────────────────────────────────────────────────────────────
func _build() -> void:
	for c in get_children():
		c.queue_free()
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_title = Label.new()
	_title.name = "PanelTitle"
	_update_title()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.add_theme_font_size_override("font_size", 13)
	header.add_child(_title)
	# Sin botón ✕: ocultaba el panel y no había forma de volver a abrirlo
	# (se muestra solo con su herramienta).

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	root.add_child(tabs)
	for k in KIND_INFO:
		var info: Dictionary = KIND_INFO[k]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = info["tip"]
		b.tooltip_text = "%s — %s" % [tr(String(info["label"])), tr(String(info["tip"]))]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 34)
		var ic := ShapeIcon.new(kind_icon(k))
		ic.name = "Icon"
		b.add_child(ic)
		b.pressed.connect(_on_tab.bind(k))
		tabs.add_child(b)
		_tabs[k] = b

	_params = VBoxContainer.new()
	_params.add_theme_constant_override("separation", 6)
	root.add_child(_params)

	root.add_child(HSeparator.new())
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 10)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(300, 0)
	root.add_child(_status)
	_btn_create = Button.new()
	_btn_create.text = "+ Crear en el centro"
	_btn_create.focus_mode = Control.FOCUS_NONE
	_btn_create.custom_minimum_size = Vector2(0, 28)
	_btn_create.pressed.connect(create_in_center)
	root.add_child(_btn_create)
	_build_params()

## Pestaña pulsada: cambia de figura y activa su herramienta de dibujo.
func _on_tab(k: Kind) -> void:
	set_kind(k)
	var ce = get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	# Formas sueltas: sin herramienta de arrastre, se crean con un clic.
	if ce and ce.has_method("switch_tool") and String(KIND_TOOL[k]) != "":
		ce.switch_tool(String(KIND_TOOL[k]))
	var sc := get_node_or_null("/root/SmartCursor")
	if sc and sc.has_method("set_tool_badge") and String(KIND_TOOL[k]) != "":
		sc.set_tool_badge(String(KIND_TOOL[k]))

## Cambia de figura. Solo aquí (y al cambiar de tipo de selección) se
## reconstruyen los controles.
func set_kind(k: Kind) -> void:
	if k == kind and not _fields.is_empty():
		return
	_commit_live()
	kind = k
	_update_title()
	if KIND_TOOL[k] != "" and KIND_TOOL[k] != current_tool and TOOL_KIND.get(current_tool, -1) != k:
		current_tool = KIND_TOOL[k]
	_build_params()
	_apply_theme()
	_refresh_status()

## Título acorde a la figura (VAL-18: con una elipse decía «POLÍGONOS Y ESTRELLAS»).
func _update_title() -> void:
	if is_instance_valid(_title):
		# como los demás paneles: «Figuras · Polígono», sin mayúsculas
		_title.text = "%s · %s" % [tr("Figuras"), tr(String(KIND_INFO[kind]["label"]))]

func _build_params() -> void:
	for c in _params.get_children():
		_params.remove_child(c)
		c.queue_free()
	_fields.clear()
	_chips.clear()
	_mode_btns.clear()
	match kind:
		Kind.POLYGON:
			_presets(POLY_PRESETS, func(p: Array) -> PackedVector2Array:
				return poly_points(mini(int(p[1]), 48), float(p[2]), float(p[3])), func(p: Array) -> void:
				_apply_values({"sides": p[1], "poly_angle": p[2], "poly_aspect": p[3]}))
			_field("sides", "Lados", 3, 1000, 1, "", "▲")
			_field("corner_radius", "Redondeo", 0, 500, 0.5, "px", "◜")
			_field("poly_angle", "Giro", -360, 360, 0.5, "°", "↻")
			_field("poly_aspect", "Proporción", 5, 500, 1, "%", "↔", 100.0)
		Kind.STAR:
			_mode_toggle_row()
			_presets(STAR_PRESETS, func(p: Array) -> PackedVector2Array:
				return _star_preset_icon(p[1] as Dictionary), func(p: Array) -> void:
				_apply_values((p[1] as Dictionary).duplicate()))
			_field("points_count", "Puntas", 3, 64, 1, "", "✦")
			_field("inner_radius_ratio", "Profundidad", 5, 95, 1, "%", "◇", 100.0)
			_field("star_radius", "Curva picos ext.", 0, 500, 0.5, "px", "◜")
			_field("inner_corner_radius", "Curva picos int.", -1, 500, 0.5, "px", "◡")
			_field("star_angle", "Giro", -360, 360, 0.5, "°", "↻")
			if _advanced_mode:
				_params.add_child(HSeparator.new())
				_field("bulge", "Curvatura arista", -100, 100, 1, "%", "◠")
				_field("bulge_skew", "Asimetría curva", -80, 80, 1, "%", "∿")
				_field("twist", "Torsión interior", -180, 180, 1, "°", "⟲")
				_field("radial_twist", "Torsión radial", -120, 120, 1, "°", "🌀")
				_field("alt_radius", "Alternar radio", -80, 80, 1, "%", "✧")
				_field("alt_angle", "Alternar ángulo", -45, 45, 0.5, "°", "∠")
			else:
				_hint("Picos int. -1 = igual que ext. · Activa Avanzado para Bulge, torsión y alternancia.")
		Kind.RECTANGLE:
			_field("rect_radius", "Redondeo", 0, 1000, 0.5, "px", "◜")
			_corner_style_row("corner_style", "Tipo de esquina")
			var chk := CheckBox.new()
			chk.text = "Esquinas independientes"
			chk.focus_mode = Control.FOCUS_NONE
			chk.button_pressed = bool(values["independent"])
			chk.toggled.connect(func(on: bool) -> void:
				if _syncing:
					return
				values["independent"] = on
				_build_params()
				_apply_theme())
			_params.add_child(chk)
			_fields["independent"] = chk
			if bool(values["independent"]):
				for c in [["corner_tl", "Arriba izq."], ["corner_tr", "Arriba der."], ["corner_br", "Abajo der."], ["corner_bl", "Abajo izq."]]:
					_field(c[0], c[1], 0, 1000, 0.5, "px", "◜")
					_corner_style_row("corner_style_" + String(c[0]).substr(7), "   Tipo")
		Kind.ELLIPSE:
			_mode_toggle_row()
			_presets(CIRCLE_PRESETS, func(p: Array) -> PackedVector2Array:
				return _circle_preset_icon(p[1] as Dictionary), func(p: Array) -> void:
				_apply_values((p[1] as Dictionary).duplicate()))
			var row := _row("Forma")
			var opt := OptionButton.new()
			for it in [["whole", "Elipse completa"], ["donut", "Anillo"], ["pie", "Tarta / sector"], ["arc", "Arco abierto"], ["chord", "Cuerda"]]:
				opt.add_item(it[1])
				opt.set_item_metadata(opt.item_count - 1, it[0])
			opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			opt.item_selected.connect(func(i: int) -> void:
				if not _syncing:
					_apply_values({"shape_mode": String(opt.get_item_metadata(i))}))
			row.add_child(opt)
			_fields["shape_mode"] = opt
			_field("ring_ratio", "Hueco del anillo", 5, 95, 1, "%", "◎", 100.0)
			_field("start_angle_deg", "Ángulo inicio", -360, 360, 1, "°", "∠")
			_field("end_angle_deg", "Ángulo fin", -360, 360, 1, "°", "∠")
			if _advanced_mode:
				_params.add_child(HSeparator.new())
				_field("lame_exp", "Superelipse (Lamé)", 0.2, 10.0, 0.05, "", "▢")
				_field("wave_freq", "Onda frecuencia", 0, 24, 1, "", "∿")
				_field("wave_amp", "Onda amplitud", 0, 100, 0.5, "px", "↕")
				_field("wave_phase", "Onda fase", 0, 360, 1, "°", "↻")
				_field("taper_x", "Conicidad X", -75, 75, 1, "%", "↔")
				_field("taper_y", "Conicidad Y", -75, 75, 1, "%", "↕")
				_field("corner_round", "Redondeo extremos", 0, 100, 1, "%", "◜")
			else:
				_hint("Activa Avanzado para Squircle (Lamé), ondas armónicas y conicidad.")
		Kind.DROP:
			_presets(DROP_PRESETS, func(p: Array) -> PackedVector2Array:
				return WaterDropTool.drop_points(40.0, 0.0, float(p[1])), func(p: Array) -> void:
				_apply_values({"drop_curvature": float(p[1])}))
			_field("drop_curvature", "Curvatura", 0, 100, 1, "%", "◠", 100.0)
			_hint("0 % = lados rectos · 50 % = gota clásica · 100 % = muy redonda")
		Kind.CUSTOM:
			_presets(CUSTOM_PRESETS, func(p: Array) -> PackedVector2Array:
				return custom_points(String(p[1])), func(p: Array) -> void:
				values["custom_shape"] = String(p[1])
				create_in_center())
			_field("corner_radius", "Redondeo", 0, 100, 1, " px", "╭")
			_hint("Clic en una forma (4 tipos de corazón, escudo, hoja, trébol…) para crearla.")
	_sync_fields()

## Tipos de esquina del rectángulo (redonda, redondeado INVERSO, chaflán…),
## con el dibujo de cada uno. Antes solo estaban en el inspector.
const CORNER_STYLE_ITEMS := [["round", "Redonda"], ["inverted", "Redondeado inverso"], ["chamfer", "Chaflán"],
	["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Dientes de sierra"]]

func _corner_style_row(key: String, text: String) -> void:
	var row := _row(text)
	var opt := OptionButton.new()
	opt.name = "CornerStyle_" + key
	opt.focus_mode = Control.FOCUS_NONE
	for it in CORNER_STYLE_ITEMS:
		opt.add_icon_item(_corner_icon(String(it[0])), it[1])
		opt.set_item_metadata(opt.item_count - 1, it[0])
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.item_selected.connect(func(i: int) -> void:
		if _syncing:
			return
		var st := String(opt.get_item_metadata(i))
		var d := {key: st}
		if key == "corner_style":
			for k in ["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"]:
				values[k] = st
		_apply_values(d))
	row.add_child(opt)
	_fields[key] = opt

## Icono 16 px del tipo de esquina: la esquina superior derecha dibujada.
static func _corner_icon(style: String) -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var R := VectorRectangle.new()
	R.size = Vector2(56, 56)
	R.corner_radius = 22.0
	R.corner_style = CORNER_STYLE_ITEMS.map(func(x): return x[0]).find(style)
	var pts: PackedVector2Array = R.get_effect_points()
	R.free()
	var col := Color(0.35, 0.38, 0.45)
	for y in n:
		for x in n:
			# vista de la esquina ↗: de (-4,-28)…(28,4) en coordenadas de la figura
			var p := Vector2(-4.0 + x, -28.0 + y)
			if Geometry2D.is_point_in_polygon(p, pts):
				img.set_pixel(x, y, col)
	img.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)

func _mode_toggle_row() -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	_params.add_child(hb)
	for pair in [["Simple", false], ["Avanzado", true]]:
		var b := Button.new()
		b.text = tr(String(pair[0]))
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 24)
		b.add_theme_font_size_override("font_size", 11)
		var adv_flag: bool = bool(pair[1])
		b.set_meta("adv", adv_flag)
		b.pressed.connect(func() -> void:
			if _advanced_mode == adv_flag:
				return
			_advanced_mode = adv_flag
			_build_params()
			_apply_theme())
		hb.add_child(b)
		_mode_btns.append(b)

func _row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_params.add_child(row)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(110, 0)
	l.add_theme_font_size_override("font_size", 11)
	_labels.append(l)
	row.add_child(l)
	return row

func _hint(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	l.add_theme_font_size_override("font_size", 10)
	l.set_meta("hint", true)
	_labels.append(l)
	_params.add_child(l)

## Campo con arrastre (ProNumField): en vivo al arrastrar, un deshacer al
## soltar; escribir un número aplica con un deshacer. `scale` = factor de
## visualización (proporciones en %).
@warning_ignore("shadowed_variable_base_class")
func _field(key: String, text: String, lo: float, hi: float, step: float, suffix: String, glyph: String, scale: float = 1.0) -> void:
	var row := _row(text)
	var f: Control = NumField.new("", glyph, text)
	f.min_value = lo
	f.max_value = hi
	f.step = step
	if key.contains("radius"):
		f.adaptive_step = true   # redondeos pequeños con zoom extremo (0,005…)
	f.suffix = suffix
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.set_meta("scale", scale)
	f.scrub_changed.connect(func(v: float) -> void: _live(key, v / scale))
	f.scrub_ended.connect(func(_v: float) -> void: _commit_live())
	f.value_changed.connect(func(v: float) -> void:
		if not _syncing and _live_before.is_empty():
			_apply_values({key: v / scale}))
	row.add_child(f)
	_fields[key] = f

func _presets(list: Array, icon_of: Callable, apply: Callable) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	_params.add_child(flow)
	for p in list:
		var b := Button.new()
		b.tooltip_text = String(p[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(34, 34)
		var ic := ShapeIcon.new(icon_of.call(p))
		ic.name = "Icon"
		b.add_child(ic)
		b.pressed.connect(func() -> void: apply.call(p))
		flow.add_child(b)
		_chips.append(b)

# ── propiedades de la figura ─────────────────────────────────────────────────
## Clave del panel → propiedad de InspectorCore (en esta figura).
func _prop_of(key: String) -> String:
	match key:
		"star_radius", "rect_radius":
			return "corner_radius"
		"ring_ratio":
			return "inner_radius_ratio"
	return key

## Figuras de la selección que este panel edita según la pestaña.
func targets() -> Array:
	var ic := get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic and ic.has_method("selection") else []
	var out: Array = []
	for s in sel:
		if is_instance_valid(s) and kind_of(s) == kind:
			out.append(s)
	return out

static func kind_of(s: Node) -> int:
	if s is VectorStar:
		return Kind.STAR
	if s is VectorRectangle:
		return Kind.RECTANGLE
	if s is VectorCircle:
		return Kind.ELLIPSE
	if s is VectorPolygon:
		var sk := String(s.get_meta("shape_kind", ""))
		if sk.begins_with("custom_"):
			return -1   # forma suelta: se edita con nodos, no con este panel
		return Kind.DROP if sk == "drop" else Kind.POLYGON
	return -1

## Aplica varios valores con UN paso de deshacer (y los guarda para crear).
func _apply_values(d: Dictionary) -> void:
	for k in d:
		values[k] = d[k]
	_sync_fields()
	var ts := targets()
	if ts.is_empty():
		_refresh_status()
		return
	var props := {}
	for k in d:
		props[_prop_of(k)] = d[k]
	var ic := get_node_or_null("/root/InspectorCore")
	_syncing = true
	if ic and ic.has_method("apply_multi"):
		ic.apply_multi(props, "Figura · %s" % String(KIND_INFO[kind]["label"]).to_lower())
	_syncing = false
	_refresh_status()

func _live(key: String, v: float) -> void:
	values[key] = v
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null or not ic.has_method("_write"):
		return
	var prop := _prop_of(key)
	if not _live_before.has(prop):
		var before := {}
		for s in targets():
			var b = ic._read(s, prop)
			if b != null:
				before[s] = b
		_live_before[prop] = before
	_syncing = true
	for s in (_live_before[prop] as Dictionary):
		if is_instance_valid(s):
			ic._write(s, prop, v)
	ic.post_write_live()
	_syncing = false

func _commit_live() -> void:
	if _live_before.is_empty():
		return
	var ic := get_node_or_null("/root/InspectorCore")
	var before := _live_before
	_live_before = {}
	if ic and ic.has_method("commit_live_multi"):
		_syncing = true
		ic.commit_live_multi(before, "Figura · %s" % String(KIND_INFO[kind]["label"]).to_lower())
		_syncing = false
	_refresh_status()

# ── sincronización con la selección ──────────────────────────────────────────
func _ic_apply(_props: Dictionary = {}) -> void:
	if _syncing or not is_inside_tree() or not _live_before.is_empty():
		return
	var ic := get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic and ic.has_method("selection") else []
	var first: Node = null
	for s in sel:
		if is_instance_valid(s) and kind_of(s) >= 0:
			first = s
			break
	if first:
		var k: int = kind_of(first)
		if k != kind:
			kind = k as Kind
			_update_title()
			_build_params()
			_apply_theme()
		_read_from(first)
	_refresh_status()

func _read_from(s: Node) -> void:
	match kind:
		Kind.POLYGON:
			values["sides"] = int(s.sides) if s.is_regular else (s.base_vertices.size() if not s.base_vertices.is_empty() else int(s.sides))
			values["corner_radius"] = float(s.corner_radius)
			values["poly_angle"] = float(s.poly_angle)
			values["poly_aspect"] = float(s.poly_aspect)
		Kind.STAR:
			values["points_count"] = int(s.points_count)
			values["inner_radius_ratio"] = float(s.inner_radius_ratio)
			values["star_radius"] = float(s.corner_radius)
			values["inner_corner_radius"] = float(s.inner_corner_radius)
			values["star_angle"] = float(s.star_angle)
			values["bulge"] = float(s.bulge)
			values["bulge_skew"] = float(s.bulge_skew)
			values["twist"] = float(s.twist)
			values["radial_twist"] = float(s.radial_twist)
			values["alt_radius"] = float(s.alt_radius)
			values["alt_angle"] = float(s.alt_angle)
		Kind.RECTANGLE:
			var c: Vector4 = s.get_corner_radii()
			values["rect_radius"] = float(s.corner_radius)
			values["corner_tl"] = c.x
			values["corner_tr"] = c.y
			values["corner_br"] = c.z
			values["corner_bl"] = c.w
			var cs: PackedInt32Array = s.corner_styles
			var names: Array = CORNER_STYLE_ITEMS.map(func(x): return x[0])
			values["corner_style"] = names[clampi(int(s.corner_style), 0, names.size() - 1)]
			for i in 4:
				values[["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"][i]] = names[clampi(int(cs[i]), 0, names.size() - 1)]
			var indep: bool = not (is_equal_approx(c.x, c.y) and is_equal_approx(c.y, c.z) and is_equal_approx(c.z, c.w)) \
				or s.corner_styles_mixed()
			if indep and not bool(values["independent"]):
				values["independent"] = true
				_build_params()
				_apply_theme()
		Kind.ELLIPSE:
			values["shape_mode"] = String(s.shape_mode)
			values["ring_ratio"] = float(s.inner_radius_ratio)
			values["start_angle_deg"] = float(s.start_angle_deg)
			values["end_angle_deg"] = float(s.end_angle_deg)
			values["lame_exp"] = float(s.lame_exp)
			values["wave_freq"] = int(s.wave_freq)
			values["wave_amp"] = float(s.wave_amp)
			values["wave_phase"] = float(s.wave_phase)
			values["taper_x"] = float(s.taper_x)
			values["taper_y"] = float(s.taper_y)
			values["corner_round"] = float(s.corner_round)
		Kind.DROP:
			values["drop_curvature"] = float(s.get_meta("drop_curvature", 0.5))
	_sync_fields()

## Pone los valores en los controles SIN emitir ni reconstruir.
func _sync_fields() -> void:
	_syncing = true
	for k in _fields:
		var f = _fields[k]
		if not is_instance_valid(f):
			continue
		if f is CheckBox:
			f.set_pressed_no_signal(bool(values[k]))
		elif f is OptionButton:
			for i in f.item_count:
				if String(f.get_item_metadata(i)) == String(values.get(k, "")):
					f.select(i)
		elif f.has_method("set_value_no_signal"):
			f.set_value_no_signal(float(values[k]) * float(f.get_meta("scale", 1.0)))
	_syncing = false
	for b in _tabs:
		_style_tab(_tabs[b], b == kind)

func _refresh_status() -> void:
	if not is_instance_valid(_status):
		return
	# Formas sueltas: no hay edición en vivo, el aviso sobraba.
	_status.visible = kind != Kind.CUSTOM
	var n := targets().size()
	_status.text = (tr("Editando en vivo: %d %s") % [n, tr(String(KIND_INFO[kind]["label"]))]) if n > 0 \
		else tr("Los cambios se aplican en vivo a las figuras de este tipo seleccionadas.")

# ── crear ────────────────────────────────────────────────────────────────────
func create_in_center() -> Node:
	var artboard := _get_active_artboard()
	if artboard == null:
		return null
	var ab_size: Vector2 = artboard.artboard_size if "artboard_size" in artboard else Vector2(800, 600)
	var center := ab_size / 2.0
	var node: Node2D = null
	match kind:
		Kind.POLYGON:
			var p := VectorPolygon.new()
			var sides := int(values["sides"])
			p.name = NameUtils.unique_child_name(artboard, _poly_name(sides))
			p.set_doc_position(DVec2.from_v2(center))
			p.radius = 70.0
			p.poly_angle = float(values["poly_angle"])
			p.poly_aspect = float(values["poly_aspect"])
			p.corner_radius = float(values["corner_radius"])
			p.sides = sides
			p.is_regular = true
			node = p
		Kind.STAR:
			var st := VectorStar.new()
			st.name = NameUtils.unique_child_name(artboard, "Estrella")
			st.size = Vector2(140, 140)
			st.points_count = int(values["points_count"])
			st.inner_radius_ratio = float(values["inner_radius_ratio"])
			st.corner_radius = float(values["star_radius"])
			st.inner_corner_radius = float(values["inner_corner_radius"])
			st.star_angle = float(values["star_angle"])
			st.bulge = float(values["bulge"])
			st.bulge_skew = float(values["bulge_skew"])
			st.twist = float(values["twist"])
			st.radial_twist = float(values["radial_twist"])
			st.alt_radius = float(values["alt_radius"])
			st.alt_angle = float(values["alt_angle"])
			st.set_doc_position(DVec2.from_v2(center))
			node = st
		Kind.RECTANGLE:
			var r := VectorRectangle.new()
			r.name = NameUtils.unique_child_name(artboard, "Rectángulo")
			r.size = Vector2(140, 100)
			r.set_doc_position(DVec2.from_v2(center))
			r.corner_radius = float(values["rect_radius"])
			if bool(values["independent"]):
				r.set_corner_radii(Vector4(values["corner_tl"], values["corner_tr"], values["corner_br"], values["corner_bl"]))
			var names: Array = CORNER_STYLE_ITEMS.map(func(x): return x[0])
			if bool(values["independent"]):
				for i in 4:
					r.set_corner_style_at(i, maxi(names.find(String(values[["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"][i]])), 0))
			else:
				r.corner_style = maxi(names.find(String(values["corner_style"])), 0)
			node = r
		Kind.ELLIPSE:
			var c := VectorCircle.new()
			c.name = NameUtils.unique_child_name(artboard, "Elipse")
			c.size = Vector2(140, 140)
			c.set_doc_position(DVec2.from_v2(center))
			c.shape_mode = String(values["shape_mode"])
			c.inner_radius_ratio = float(values["ring_ratio"])
			c.start_angle_deg = float(values["start_angle_deg"])
			c.end_angle_deg = float(values["end_angle_deg"])
			c.lame_exp = float(values["lame_exp"])
			c.wave_freq = int(values["wave_freq"])
			c.wave_amp = float(values["wave_amp"])
			c.wave_phase = float(values["wave_phase"])
			c.taper_x = float(values["taper_x"])
			c.taper_y = float(values["taper_y"])
			c.corner_round = float(values["corner_round"])
			node = c
		Kind.CUSTOM:
			var cid := String(values["custom_shape"])
			var cs := VectorPolygon.new()
			var cname := "Forma"
			for cp in CUSTOM_PRESETS:
				if cp[1] == cid:
					cname = String(cp[0])
			cs.name = NameUtils.unique_child_name(artboard, cname)
			cs.set_doc_position(DVec2.from_v2(center))
			cs.set_meta("shape_kind", "custom_" + cid)
			var verts := PackedVector2Array()
			for v in custom_points(cid):
				verts.append(v * 70.0)
			cs.set_doc_vertices(DVec2.array_from_v2(verts))
			node = cs
		Kind.DROP:
			var d := VectorPolygon.new()
			d.name = NameUtils.unique_child_name(artboard, "Gota")
			d.set_doc_position(DVec2.from_v2(center))
			d.set_meta("shape_kind", "drop")
			d.set_meta("drop_radius", 50.0)
			d.set_meta("drop_rotation", 0.0)
			d.set_meta("drop_curvature", float(values["drop_curvature"]))
			d.set_doc_vertices(DVec2.array_from_v2(WaterDropTool.drop_points(50.0, 0.0, float(values["drop_curvature"]))))
			node = d
	var dp := get_node_or_null("/root/DrawPreferences")
	if "fill_color" in node:
		node.fill_color = dp.fill_color if dp else Color(0.88, 0.88, 0.88)
		node.stroke_color = dp.stroke_color if dp else Color(0.1, 0.1, 0.1)
		node.stroke_width = float(dp.get("stroke_width")) if dp and dp.get("stroke_width") != null else 2.0
	artboard.add_child(node)
	node.owner = artboard
	shape_created.emit(node)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("record_create"):
		hm.record_create(node)
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("set_selection"):
		sm.set_selection([node])
	return node

static func _poly_name(sides: int) -> String:
	match sides:
		3: return "Triángulo"
		4: return "Cuadrilátero"
		5: return "Pentágono"
		6: return "Hexágono"
		8: return "Octógono"
	return "Polígono %d" % sides

func _get_active_artboard() -> Node:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if canvas:
		var m = canvas.get_node_or_null("manager_script")
		if m and m.has_method("get_active_artboard"):
			return m.get_active_artboard()
	return null

# ── tema ─────────────────────────────────────────────────────────────────────
func _apply_theme() -> void:
	add_theme_stylebox_override("panel", ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 10, ProUIStyle.col("BORDER"), 0, 0))
	if is_instance_valid(_title):
		_title.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	for l in _labels:
		if is_instance_valid(l):
			l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY") if l.has_meta("hint") else ProUIStyle.col("PANEL_TEXT"))
	if is_instance_valid(_status):
		_status.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	for k in _tabs:
		_style_tab(_tabs[k], k == kind)
	for b in _mode_btns:
		if is_instance_valid(b):
			var on: bool = bool(b.get_meta("adv", false)) == _advanced_mode
			var tm_m := get_node_or_null("/root/ThemeManager")
			var act_m: Color = tm_m.get_interactive_color() if tm_m and tm_m.has_method("get_interactive_color") else ProUIStyle.col("ACCENT")
			var sb_m := ProUIStyle.flat(ProUIStyle.col("SURFACE_RAISED") if on else ProUIStyle.col("INPUT_BG"), 4, act_m if on else ProUIStyle.col("BORDER"), 6, 1)
			for st_m in ["normal", "hover", "pressed"]:
				b.add_theme_stylebox_override(st_m, sb_m)
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			b.add_theme_color_override("font_color", act_m if on else ProUIStyle.col("TEXT_SECONDARY"))
	for b in _chips:
		if is_instance_valid(b):
			b.add_theme_stylebox_override("normal", ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 4, ProUIStyle.col("INPUT_BORDER"), 6, 0))
			b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 4, ProUIStyle.col("BORDER_STRONG"), 6, 0))
			b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 4, ProUIStyle.col("ACCENT"), 6, 0))
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			_tint(b, ProUIStyle.col("PANEL_TEXT"))
	for f in _fields.values():
		if not is_instance_valid(f):
			continue
		if f.has_method("apply_theme"):
			f.apply_theme()
		elif f is CheckBox:
			ProUIStyle.style_check(f)
			f.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
		elif f is OptionButton:
			ProUIStyle.style_option(f)
	if is_instance_valid(_btn_create):
		# neutro, como los botones de los demás paneles (antes azul macizo)
		load("res://script_gdscript/ui/components/tool_panel_style.gd").style_action(_btn_create)

func _style_tab(b: Button, on: bool) -> void:
	if not is_instance_valid(b):
		return
	var tm := get_node_or_null("/root/ThemeManager")
	var act: Color = tm.get_interactive_color() if tm and tm.has_method("get_interactive_color") else ProUIStyle.col("ACCENT")
	var sb := ProUIStyle.flat(ProUIStyle.col("SURFACE_RAISED") if on else ProUIStyle.col("BUTTON_BG"), 5,
		act if on else ProUIStyle.col("BORDER"), 6, 2)
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_tint(b, act if on else ProUIStyle.col("TEXT_SECONDARY"))

func _tint(b: Button, c: Color) -> void:
	var ic := b.get_node_or_null("Icon") as ShapeIcon
	if ic:
		ic.color = c
		ic.queue_redraw()

# ── Actualización perezosa (rendimiento al arrastrar) ───────────────────────
# Oculto: no se actualiza (queda pendiente y se pone al día al mostrarse).
# Visible: como mucho una vez por fotograma (un ratón rápido manda varios
# movimientos por fotograma; antes cada uno recalculaba todo el panel).
var _ic_pending := false
var _ic_dirty := false
var _ic_props: Dictionary = {}

func _on_inspector_changed(props: Dictionary = {}) -> void:
	_ic_props = props
	if not is_visible_in_tree():
		_ic_dirty = true
		if not visibility_changed.is_connected(_ic_on_visible):
			visibility_changed.connect(_ic_on_visible)
		return
	if _ic_pending:
		return
	_ic_pending = true
	_ic_flush.call_deferred()

func _ic_flush() -> void:
	_ic_pending = false
	if is_instance_valid(self) and is_inside_tree():
		_ic_dirty = false
		_ic_apply(_ic_props)

func _ic_on_visible() -> void:
	if _ic_dirty and is_visible_in_tree():
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("current_props"):
			_ic_props = ic.current_props()
		_on_inspector_changed(_ic_props)
