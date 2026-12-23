# =============================================================================
# RUTA: res://script_gdscript/ui/shelves/bottom_shelf.gd
# BARRA INFERIOR FLOTANTE (base de la de pinceles y la de trabajos recientes):
# una fila centrada abajo, en el hueco que dejan los paneles laterales, por
# encima de la barra de Modern o de la de estado de Pro. Si no cabe, la fila
# se desplaza en horizontal. Colores del tema actual.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const GAP := 12.0
const FIT_EVERY := 15   # fotogramas: seguir a un lateral que cambia de ancho

var row: HBoxContainer
var scroll: ScrollContainer
var _tick := 0

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	scroll = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	row = HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 6)
	scroll.add_child(row)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	_build()
	apply_theme()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm:
		tm.theme_changed.connect(func(_m: String) -> void: apply_theme())
		tm.color_slot_changed.connect(func(_s: String, _c: Color) -> void: apply_theme())
	get_viewport().size_changed.connect(func() -> void: fit.call_deferred())
	visibility_changed.connect(func() -> void:
		set_process(visible)
		if visible:
			fit.call_deferred())
	set_process(visible)

func _process(_d: float) -> void:
	_tick += 1
	if _tick % FIT_EVERY == 0:
		fit()

## A rellenar por cada barra.
func _build() -> void:
	pass

func apply_theme() -> void:
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 12, ProUIStyle.col("BORDER"), 8, 8)
	sb.shadow_color = Color(0, 0, 0, 0.22)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 4)
	add_theme_stylebox_override("panel", sb)

## Botón pequeño de la propia barra (plegar, cerrar).
func small_button(node_name: String, icon_path: String, tip: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	b.custom_minimum_size = Vector2(24, 24)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.set_meta("shelf_icon", icon_path)
	b.set_meta("tooltip_key", tip)
	retip(b)
	return b

static func retip(b: Button) -> void:
	b.tooltip_text = b.tr(String(b.get_meta("tooltip_key")))
	b.accessibility_name = b.tooltip_text

static func style_small(b: Button) -> void:
	b.icon = ProUIStyle.icon(String(b.get_meta("shelf_icon")), ProUIStyle.col("TEXT_SECONDARY"), 14)
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(Color(0, 0, 0, 0), 6))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 6))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 6))

## Tarjeta: superficie suave; la elegida, con el borde de acento.
static func style_card(b: Button, on: bool) -> void:
	var border := ProUIStyle.col("ACCENT") if on else Color(0, 0, 0, 0)
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 8, border))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 8, border))
	for k in ["pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(k, ProUIStyle.flat(ProUIStyle.col("ACCENT_SOFT") if on else ProUIStyle.col("BUTTON_PRESSED"), 8, border))
	b.add_theme_stylebox_override("focus", ProUIStyle.flat(Color(0, 0, 0, 0), 8, ProUIStyle.col("ACCENT")))

## Hueco libre abajo: [izquierda, derecha, borde inferior].
func free_span() -> Array:
	var vp := get_viewport_rect().size
	var left := 24.0
	var right := vp.x
	var bottom := vp.y
	var host := get_parent()
	if host == null:
		return [left, right, bottom]
	for p in ["DockedInspector", "ProStudio", "Layout/PanelContainer", "keyboard/PanelContainer", "ModernNavRail"]:
		var c := host.get_node_or_null(NodePath(p)) as Control
		if c == null or not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if r.size.x < 2.0 or r.size.x > vp.x * 0.6 or r.end.y < vp.y - 150.0:
			continue
		if r.get_center().x < vp.x * 0.5:
			left = maxf(left, r.end.x)
		else:
			right = minf(right, r.position.x)
	for p in ["ModernBottomToolbar", "ProStatusBar"]:
		var c := host.get_node_or_null(NodePath(p)) as Control
		if c and c.is_visible_in_tree():
			bottom = minf(bottom, c.get_global_rect().position.y)
	return [left, right, bottom]

func fit() -> void:
	if not is_inside_tree() or not visible:
		return
	var s := free_span()
	var room := maxf(160.0, float(s[1]) - float(s[0]) - GAP * 2.0)
	var want := row.get_combined_minimum_size()
	scroll.custom_minimum_size = Vector2.ZERO
	var others := get_combined_minimum_size().x
	scroll.custom_minimum_size = Vector2(minf(want.x, maxf(80.0, room - others)), want.y)
	var sz := get_combined_minimum_size()
	size = sz
	global_position = Vector2(roundf((float(s[0]) + float(s[1]) - sz.x) * 0.5), roundf(float(s[2]) - GAP - sz.y))
