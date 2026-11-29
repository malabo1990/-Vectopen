# =============================================================================
# RUTA: res://script_gdscript/ui/recolor_dialog.gd
# RECOLOREAR ILUSTRACIÓN…: los colores de la selección, cada uno con su color
# nuevo, y ajustes de tono / saturación / luminosidad para todos a la vez.
# Vista previa EN VIVO (se ve en el lienzo mientras se ajusta); Aceptar deja
# un único paso de deshacer; Cancelar lo devuelve todo.
# =============================================================================
extends Window

var api
var nodes: Array = []
var _rows: Array = []            # [{from: Color, picker: ColorPickerButton}]
var s_hue: HSlider
var s_sat: HSlider
var s_light: HSlider
var _applied := false
var _hm: Node

static func open(tree: SceneTree, sel: Array) -> Window:
	var w: Window = load("res://script_gdscript/ui/recolor_dialog.gd").new()
	var pm := tree.root.get_node_or_null("PluginManager")
	w.api = pm.api if pm else null
	w.nodes = sel.duplicate()
	tree.root.add_child(w)
	var tm := tree.root.get_node_or_null("ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(w.get_node("UiRoot"))
	w.popup_centered(Vector2i(420, 520))
	return w

func _init() -> void:
	title = tr("Recolorear ilustración")
	name = "RecolorDialog"
	transient = true
	wrap_controls = true
	min_size = Vector2i(380, 420)
	close_requested.connect(cancel)

func _ready() -> void:
	_hm = get_node_or_null("/root/HistoryManager")
	var bg := PanelContainer.new()
	bg.name = "UiRoot"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = ProUIStyle.col("PANEL_BG")
	sb.set_content_margin_all(12)
	bg.add_theme_stylebox_override("panel", sb)
	add_child(bg)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	bg.add_child(v)
	var info := Label.new()
	info.name = "Info"
	v.add_child(info)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size.y = 180
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.name = "Colors"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var cols: Array = api.artwork_colors(nodes) if api else []
	info.text = tr("%d colores en %d objeto(s)") % [cols.size(), nodes.size()]
	for e in cols:
		var row := HBoxContainer.new()
		var from := ColorRect.new()
		from.color = e["color"]
		from.custom_minimum_size = Vector2(40, 22)
		row.add_child(from)
		var arrow := Label.new()
		arrow.text = "→"
		row.add_child(arrow)
		var pick := ColorPickerButton.new()
		pick.name = "To_" + (e["color"] as Color).to_html(false)
		pick.color = e["color"]
		pick.edit_alpha = false
		pick.custom_minimum_size = Vector2(80, 22)
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.color_changed.connect(func(_c: Color) -> void: preview())
		row.add_child(pick)
		var cnt := Label.new()
		cnt.text = "×%d" % int(e["count"])
		cnt.add_theme_font_size_override("font_size", 10)
		row.add_child(cnt)
		list.add_child(row)
		_rows.append({"from": e["color"], "picker": pick})
	var grid := GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	s_hue = _slider(grid, "Tono", -180, 180, "Hue")
	s_sat = _slider(grid, "Saturación", -100, 100, "Saturation")
	s_light = _slider(grid, "Luminosidad", -100, 100, "Lightness")
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	var reset := Button.new()
	reset.name = "Reset"
	reset.text = tr("Restablecer")
	reset.pressed.connect(func() -> void:
		for r in _rows:
			(r["picker"] as ColorPickerButton).color = r["from"]
		for s in [s_hue, s_sat, s_light]:
			s.set_value_no_signal(0)
		preview())
	btns.add_child(reset)
	var cancel_b := Button.new()
	cancel_b.name = "Cancel"
	cancel_b.text = tr("Cancelar")
	cancel_b.pressed.connect(cancel)
	btns.add_child(cancel_b)
	var ok := Button.new()
	ok.name = "Ok"
	ok.text = tr("Aceptar")
	ok.pressed.connect(accept)
	btns.add_child(ok)
	v.add_child(btns)
	for lbl in bg.find_children("*", "Label", true, false):
		(lbl as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))

func _slider(grid: GridContainer, label: String, lo: float, hi: float, nm: String) -> HSlider:
	var l := Label.new()
	l.text = tr(label)
	grid.add_child(l)
	var s := HSlider.new()
	s.name = nm
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.custom_minimum_size.x = 220
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v: float) -> void: preview())
	grid.add_child(s)
	return s

func mapping() -> Dictionary:
	var m := {}
	for r in _rows:
		var to: Color = (r["picker"] as ColorPickerButton).color
		if not to.is_equal_approx(r["from"]):
			m[(r["from"] as Color).to_html(false)] = to
	return m

func adjust() -> Dictionary:
	return {"hue": s_hue.value, "saturation": s_sat.value, "lightness": s_light.value}

## Vista previa: deshace la anterior y aplica la actual (un solo paso vivo).
func preview() -> void:
	if api == null:
		return
	if _applied and _hm:
		_hm.undo()
		_applied = false
	var n: int = api.recolor(nodes, mapping(), adjust())
	_applied = n > 0

func accept() -> void:
	_applied = false   # se queda (un paso de deshacer en el historial)
	queue_free()

func cancel() -> void:
	if _applied and _hm:
		_hm.undo()
	_applied = false
	queue_free()
