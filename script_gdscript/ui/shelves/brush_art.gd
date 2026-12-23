# =============================================================================
# RUTA: res://script_gdscript/ui/shelves/brush_art.gd
# MINIATURA DE UN PINCEL (como los pinceles de Krita, con dibujos propios):
# un papel, el trazo REAL que deja ese pincel —mismo dibujo que en el lienzo—
# y la herramienta que lo está haciendo. En «Mis pinceles» el trazo sale con
# el grosor y la opacidad guardados.
# =============================================================================
extends Control

const BrushStrokeRender = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const DIR := "res://icon/UI/brushes/%s.svg"
const VIEW := Vector2(76, 56)   # las ilustraciones se dibujaron a esta medida
const PAPER := Color("f7f5f0")
## grosor, opacidad, color, presión, puntos del trazo (en medidas de VIEW)
const SPEC := {
	"pencil": [2.6, 0.95, "3a3d47", [[0.0, 0.5], [0.3, 1.0], [1.0, 0.8]], [6, 33, 12, 18, 22, 40, 37, 45]],
	"pen": [3.6, 1.0, "2450b8", [[0.0, 0.15], [0.4, 1.0], [0.75, 0.55], [1.0, 0.8]], [6, 34, 12, 16, 22, 42, 37, 45]],
	"marker": [9.0, 0.8, "f4692c", [[0.0, 1.0], [1.0, 1.0]], [9, 24, 16, 20, 20, 42, 37, 44]],
	"calligraphy": [8.0, 1.0, "2b2430", [[0.0, 0.6], [0.4, 1.0], [1.0, 1.0]], [8, 34, 13, 12, 21, 46, 36, 44]],
	"airbrush": [18.0, 0.75, "d33fa5", [[0.0, 0.6], [0.5, 1.0], [1.0, 0.9]], [13, 28, 17, 32, 21, 42, 29, 44]],
	"eraser": [9.0, 0.85, "5b86e6", [[0.0, 1.0], [1.0, 1.0]], [9, 18, 11, 26, 13, 32, 17, 37]],
}

var style_id := ""
var preset := {}
var _line: Line2D
var _tool: TextureRect

func _init(id: String, saved := {}) -> void:
	style_id = id
	preset = saved
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if SPEC.has(id):
		var s: Array = SPEC[id]
		_line = Line2D.new()
		_line.name = "SampleStroke"
		_line.set_meta("brush_style", id if id != "eraser" else "pen")
		_line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		_line.end_cap_mode = Line2D.LINE_CAP_ROUND
		_line.joint_mode = Line2D.LINE_JOINT_ROUND
		var curve := Curve.new()
		for p in s[3]:
			curve.add_point(Vector2(p[0], p[1]))
		_line.width_curve = curve
		_line.default_color = Color(Color(String(s[2])), _opacity())
		add_child(_line)
		BrushStrokeRender.attach(_line)
	_tool = TextureRect.new()
	_tool.name = "Tool"
	_tool.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tool.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tool.stretch_mode = TextureRect.STRETCH_SCALE
	_tool.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var path := DIR % id
	if ResourceLoader.exists(path):
		_tool.texture = load(path)
	add_child(_tool)
	resized.connect(_rebuild)

func _opacity() -> float:
	var base := float(SPEC[style_id][1])
	return clampf(base * float(preset["opacity"]), 0.25, 1.0) if preset.has("opacity") else base

## «Mis pinceles»: se nota si es fino o gordo sin salirse del papel.
func _width() -> float:
	if preset.has("width"):
		return clampf(1.0 + 1.6 * sqrt(maxf(0.0, float(preset["width"]))), 1.6, 18.0)
	return float(SPEC[style_id][0])

func _rebuild() -> void:
	queue_redraw()
	if size.x < 8.0 or size.y < 8.0:
		return
	# llena la tarjeta sin deformar (lo que sobra se recorta arriba a la dcha.)
	var k := maxf(size.x / VIEW.x, size.y / VIEW.y)
	var off := Vector2(0, size.y - VIEW.y * k)
	_tool.size = VIEW * k
	_tool.position = off
	if _line == null:
		return
	var p: Array = SPEC[style_id][4]
	var pts := PackedVector2Array()
	for i in 33:
		pts.append(off + k * Vector2(p[0], p[1]).bezier_interpolate(Vector2(p[2], p[3]), Vector2(p[4], p[5]), Vector2(p[6], p[7]), i / 32.0))
	_line.width = _width() * k
	_line.points = pts
	var r := BrushStrokeRender.of(_line)
	if r:
		r.queue_redraw()

func _draw() -> void:
	draw_style_box(ProUIStyle.flat(PAPER, 6, Color(0, 0, 0, 0.10)), Rect2(Vector2.ZERO, size))
