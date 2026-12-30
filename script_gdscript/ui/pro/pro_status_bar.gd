# =============================================================================
# VECTOPEN — PROFESSIONAL STATUS BAR (Estilo Affinity Designer)
# RUTA: res://script_gdscript/ui/pro/pro_status_bar.gd
# Franja inferior discreta (24 px, solo modo Pro):
#  · Izquierda: pistas contextuales de atajos y modificadores de la herramienta.
#  · Derecha: contador de selección + control interactivo de zoom (− · 100 % · +).
# =============================================================================
class_name ProStatusBar
extends PanelContainer

const BAR_HEIGHT := 24.0

const TOOL_HINTS := {
	"select": "Clic: seleccionar · Mayús: múltiple · Alt+arrastrar: duplicar · Espacio: mover lienzo",
	"move": "Arrastrar: mover · Mayús: restringir eje · Flechas: mover 1 px · Espacio: lienzo",
	"nodeselection": "Clic: nodo · Mayús: varios · Doble clic en trazo: añadir nodo · Supr: borrar · Alt: romper tirador",
	"node": "Clic: nodo · Mayús: varios · Doble clic en trazo: añadir nodo · Supr: borrar · Alt: romper tirador",
	"pen": "Clic: vértice · Arrastrar: curva Bézier · Alt: romper tirador · Esc: terminar trazo",
	"bezier": "Clic: vértice · Arrastrar: curva Bézier · Alt: romper tirador · Esc: terminar trazo",
	"smartfill": "Clic: pintar una zona · Arrastrar: pintar varias · Alt+clic: quitar · Esc: terminar",
	"rectangle": "Arrastrar: rectángulo · Mayús: cuadrado · Alt: desde el centro",
	"ellipse": "Arrastrar: elipse · Mayús: círculo · Alt: desde el centro",
	"polygon": "Arrastrar: polígono · Mayús: restringir ángulo · Alt: desde el centro",
	"star": "Arrastrar: estrella · Mayús: restringir ángulo",
	"text": "Clic: texto artístico · Arrastrar: caja de texto · Esc: salir de edición",
	"brush": "Arrastrar: pintar trazo vectorial · [ / ]: cambiar grosor",
	"pencil": "Arrastrar: trazo libre · Doble clic: editar nodos",
}

var _row: HBoxContainer
var _lbl_hint: Label
var _lbl_sel: Label
var _btn_zoom: Button
var _active_tool: String = "select"
var _last_zoom: float = -1.0
var _canvas_cache: Node = null
var _tick: int = 0

func _ready() -> void:
	name = "ProStatusBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, BAR_HEIGHT)
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_top = -BAR_HEIGHT
	offset_bottom = 0.0
	_build()

	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m): _build())
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		if ge.has_signal("data_tool_changed"):
			ge.data_tool_changed.connect(_on_tool_changed)
		if ge.has_signal("tool_changed"):
			ge.tool_changed.connect(_on_tool_changed)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("selection_size_changed"):
		ic.selection_size_changed.connect(_on_selection_size_changed)

func _bar_style() -> StyleBoxFlat:
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 0, Color(0, 0, 0, 0), 8, 1)
	sb.border_color = ProUIStyle.col("BORDER")
	sb.border_width_top = 1
	return sb

func _build() -> void:
	add_theme_stylebox_override("panel", _bar_style())
	if is_instance_valid(_row):
		_row.visible = false
		_row.queue_free()

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 6)
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(_row)

	_lbl_hint = ProUIStyle.label(_hint_for(_active_tool), true, ProUIStyle.FONT_SIZE_SMALL)
	_lbl_hint.name = "StatusHint"
	_lbl_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_hint.clip_text = true
	_row.add_child(_lbl_hint)

	_lbl_sel = ProUIStyle.label(tr("Sin selección"), true, ProUIStyle.FONT_SIZE_SMALL)
	_lbl_sel.name = "StatusSelection"
	_row.add_child(_lbl_sel)
	_row.add_child(ProUIStyle.vsep())

	var btn_out := _zoom_btn("−", tr("Alejar (Ctrl+-)"))
	btn_out.name = "StatusZoomOut"
	btn_out.pressed.connect(func() -> void: _step_zoom(1.0 / 1.25))
	_row.add_child(btn_out)

	_btn_zoom = _zoom_btn("100 %", tr("Restablecer zoom al 100 %"))
	_btn_zoom.name = "StatusZoomLabel"
	_btn_zoom.custom_minimum_size = Vector2(46, 18)
	_btn_zoom.pressed.connect(_reset_zoom)
	_row.add_child(_btn_zoom)

	var btn_in := _zoom_btn("+", tr("Acercar (Ctrl++)"))
	btn_in.name = "StatusZoomIn"
	btn_in.pressed.connect(func() -> void: _step_zoom(1.25))
	_row.add_child(btn_in)

	var ic := get_node_or_null("/root/InspectorCore")
	var count: int = ic.selection().size() if ic and ic.has_method("selection") else 0
	_on_selection_size_changed(count)
	_last_zoom = -1.0
	_sync_zoom()

func _zoom_btn(txt: String, tip: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(20, 18)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	ProUIStyle.style_toggle(b, false)
	return b

func _hint_for(tool_id: String) -> String:
	return tr(TOOL_HINTS.get(tool_id, TOOL_HINTS["select"]))

func _on_tool_changed(tool_name: String) -> void:
	var norm := tool_name.strip_edges().to_lower()
	if norm == "":
		return
	_active_tool = norm
	if is_instance_valid(_lbl_hint):
		_lbl_hint.text = _hint_for(_active_tool)

func _on_selection_size_changed(count: int) -> void:
	if not is_instance_valid(_lbl_sel):
		return
	match count:
		0: _lbl_sel.text = tr("Sin selección")
		1: _lbl_sel.text = tr("1 objeto")
		_: _lbl_sel.text = tr("%d objetos") % count

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	_tick += 1
	if _tick % 10 == 0:
		_sync_zoom()

func _find_canvas() -> Node:
	if is_instance_valid(_canvas_cache) and _canvas_cache.is_inside_tree():
		return _canvas_cache
	if get_tree():
		var g := get_tree().get_first_node_in_group("_vectopen_canvas")
		if is_instance_valid(g):
			_canvas_cache = g
			return g
	var r := get_tree().root if get_tree() else null
	if r == null:
		return null
	for n in r.find_children("*", "", true, false):
		if "zoom_percentage" in n:
			_canvas_cache = n
			return n
	return null

func _sync_zoom() -> void:
	var c := _find_canvas()
	if is_instance_valid(c) and "zoom_percentage" in c and is_instance_valid(_btn_zoom):
		var z := roundf(float(c.zoom_percentage))
		if z != _last_zoom:
			_last_zoom = z
			_btn_zoom.text = "%d %%" % int(z)

func _step_zoom(factor: float) -> void:
	var c := _find_canvas()
	if not is_instance_valid(c):
		return
	if c.has_method("zoom_at_point") and "camera" in c and is_instance_valid(c.camera):
		c.zoom_at_point(factor, c.camera.position)
	elif "zoom_percentage" in c:
		c.zoom_percentage = clampf(float(c.zoom_percentage) * factor, 10.0, 5000.0)
	_sync_zoom()

func _reset_zoom() -> void:
	var c := _find_canvas()
	if not is_instance_valid(c):
		return
	if c.has_method("_reset_camera"):
		c._reset_camera()
	elif "zoom_percentage" in c:
		c.zoom_percentage = 100.0
	_sync_zoom()
