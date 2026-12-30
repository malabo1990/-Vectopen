# =============================================================================
# VECTOPEN — PANEL DE CONFIGURACIÓN DE PINCEL Y ESTILOS (KRITA / BLENDER)
# RUTA: res://script_gdscript/ui/panel_brush.gd
# Proporciona herramientas avanzadas de pincel vectorial: presets de trazo,
# grosor numérico, suavizado/estabilizador y opacidad dinámica.
# =============================================================================
extends PanelContainer
const _PanelToolButtons = preload("res://script_gdscript/ui/components/panel_tool_buttons.gd")

signal closed

# Referencias UI
var _header_title: Label
@warning_ignore("unused_private_class_variable")
var _btn_close: Button
var _spin_size: NumericField
var _spin_opacity: NumericField
var _opt_smoothing: OptionButton
var _style_buttons: Dictionary = {}
var _hint_label: Label

# Presión del lápiz (sensor de tamaño, como Krita)
var _pressure_bar: ProgressBar
var _pressure_status: Label
var _chk_pressure: CheckBox
var _spin_pmin: NumericField
var _opt_pcurve: OptionButton
var _spin_psmooth: NumericField
var _chk_speed: CheckBox
var _pressure_labels: Array[Label] = []

## Estilo común con el resto (colores del tema, como Capas) — UX-06.
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
var _section_labels: Array[Label] = []
var _row_labels: Array[Label] = []
var _separators: Array[HSeparator] = []
const _CURVES := [["Suave", 0.6], ["Lineal", 1.0], ["Firme", 1.7]]

var _syncing: bool = false

## UX-06: sin emojis; cada estilo se ve con una muestra DIBUJADA de su trazo
## (color del tema), como las muestras del panel de Trazo.
const STYLES_INFO := [
	{"id": "pencil", "name": "Lápiz", "desc": "Boceto fino y rápido"},
	{"id": "pen", "name": "Pluma", "desc": "Tinta y contorno nítido"},
	{"id": "marker", "name": "Marcador", "desc": "Trazo ancho y semi-opaco"},
	{"id": "calligraphy", "name": "Caligráfico", "desc": "Dinámica de variación angular"},
	{"id": "airbrush", "name": "Aerógrafo", "desc": "Trazo amplio y difuminado"},
	{"id": "object", "name": "Objeto", "desc": "Estampa figuras a lo largo del trazo"},
	{"id": "eraser", "name": "Borrador", "desc": "Elimina trazos vectoriales"},
]

func _ready() -> void:
	add_to_group("brush_panel")
	custom_minimum_size = Vector2(370, 0)   # los tres interruptores de «Figura» en una fila
	ToolPanelDock.normalize_fonts(self)
	_build_ui()
	_connect_events()
	_connect_theme()
	_apply_theme()
	_sync_from_tool()
	resized.connect(_fit_grids)
	_fit_grids()
	get_viewport().size_changed.connect(func() -> void: _keep_on_screen.call_deferred())

# ── Conexión con Eventos y Tema ───────────────────────────────────────────────

func _connect_theme() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	if tm:
		if tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
			tm.theme_changed.connect(_on_theme_changed)
		if tm.has_signal("color_slot_changed") and not tm.color_slot_changed.is_connected(_on_color_slot_changed):
			tm.color_slot_changed.connect(_on_color_slot_changed)

func _on_theme_changed(_mode: String) -> void:
	_apply_theme()

func _on_color_slot_changed(_slot: String, _color: Color) -> void:
	_apply_theme()

func _connect_events() -> void:
	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_brush_panel") and not ge.request_brush_panel.is_connected(_on_request_brush_panel):
		ge.request_brush_panel.connect(_on_request_brush_panel)

func _on_request_brush_panel() -> void:
	visible = true
	move_to_front()
	_sync_from_tool()
	_keep_on_screen.call_deferred()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		# Al mostrarse lee los valores de la herramienta (antes enseñaba los
		# de fábrica del panel: «Mínimo 0 %», presión desmarcada).
		(func() -> void:
			_sync_from_tool()
			_keep_on_screen()).call_deferred()

# ── Construcción de la Interfaz Gráfica ─────────────────────────────────────────

## USR-09: diseño COMPACTO. Sin deslizadores (las casillas numéricas ya
## permiten escribir, arrastrar y la rueda): primero el estilo, luego
## grosor y opacidad en una fila, suavizado y la presión resumida. Si no
## cabe en la pantalla se desplaza dentro del panel y nunca queda tapado.
func _build_ui() -> void:
	for child in get_children():
		child.queue_free()

	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k, TPS.PAD)
	_scroll.add_child(margin)
	margin.minimum_size_changed.connect(func() -> void: _keep_on_screen.call_deferred())

	var root_vbox := VBoxContainer.new()
	root_vbox.name = "Content"
	root_vbox.add_theme_constant_override("separation", TPS.SECTION_GAP)
	margin.add_child(root_vbox)

	_header_title = Label.new()
	_header_title.text = tr("Pincel y estilos")
	_header_title.add_theme_font_size_override("font_size", 13)
	root_vbox.add_child(_header_title)

	# 1. Estilo (dos columnas: nombre + muestra real del trazo) y dureza. En el
	# hueco que queda, el Borrador VECTORIAL (antes, un apartado para él solo)
	var sec_style := _section(root_vbox, "Estilo")
	var grid := GridContainer.new()
	grid.name = "BrushStyles"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", TPS.ROW_GAP)
	grid.add_theme_constant_override("v_separation", 2)
	sec_style.add_child(grid)
	_style_buttons.clear()
	for info in STYLES_INFO:
		var btn := Button.new()
		btn.name = "Style_" + String(info["id"])
		btn.text = tr(String(info["name"]))
		btn.tooltip_text = tr(String(info["desc"]))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, TPS.ROW_H)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.toggle_mode = true
		btn.add_theme_font_size_override("font_size", 11)
		var glyph := _BrushGlyph.new(String(info["id"]))
		glyph.name = "Sample"
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glyph.anchor_left = 0.56
		glyph.anchor_right = 1.0
		glyph.anchor_bottom = 1.0
		glyph.offset_right = -6
		glyph.offset_top = 4
		glyph.offset_bottom = -4
		btn.add_child(glyph)
		var s_id: String = info["id"]
		btn.pressed.connect(func(): _select_style(s_id))
		grid.add_child(btn)
		_style_buttons[s_id] = btn

	_style_grid = grid
	_eraser_row = _PanelToolButtons.row([
		["vector_eraser", "tool_eraser", "Borrador vectorial", "Borrador vectorial: arrastra para borrar zonas de las figuras ([ y ] cambian el grosor)"]])
	grid.add_child(_eraser_row)

	# 1 b. Dureza del lápiz (solo con el lápiz): 2H … 8B
	_grade_row = HBoxContainer.new()
	_grade_row.name = "PencilGrades"
	_grade_row.add_theme_constant_override("separation", 3)
	sec_style.add_child(_grade_row)
	var lg := Label.new()
	lg.text = tr("Dureza")
	lg.add_theme_font_size_override("font_size", 11)
	lg.tooltip_text = tr("H: mina dura, gris claro y fino · B: blanda, oscura y cubre más")
	lg.mouse_filter = Control.MOUSE_FILTER_STOP
	_grade_row.add_child(lg)
	_row_labels.append(lg)
	_grade_buttons.clear()
	for gr in BrushStrokeRenderScript.GRADE_ORDER:
		var gb := Button.new()
		gb.name = "Grade_" + gr
		gb.text = gr
		gb.toggle_mode = true
		gb.focus_mode = Control.FOCUS_NONE
		gb.custom_minimum_size = Vector2(22, 22)
		gb.clip_text = true   # las ocho durezas caben en una fila también en Modern
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gb.add_theme_font_size_override("font_size", 10)
		var g_id: String = gr
		gb.pressed.connect(func() -> void: _select_grade(g_id))
		_grade_row.add_child(gb)
		_grade_buttons[gr] = gb

	# 2. Figura (solo con el estilo Objeto)
	var sec_obj := _section(root_vbox, "Figura")
	_object_card = sec_obj.get_parent() as PanelContainer
	# hasta saber el estilo, ocultas (abierto sin la herramienta salían las dos)
	_object_card.visible = false
	_grade_row.visible = false
	_build_object_ui(sec_obj)

	# 3. Trazo: grosor y opacidad en una fila; suavizado debajo
	var sec_stroke := _section(root_vbox, "Trazo")
	var fields := GridContainer.new()
	fields.name = "Fields"
	fields.columns = 4
	_field_grids.append(fields)
	fields.add_theme_constant_override("h_separation", 6)
	fields.add_theme_constant_override("v_separation", 6)
	sec_stroke.add_child(fields)
	_spin_size = NumericField.new("", " px", 0.005, 100.0, 0.5)
	_spin_size.name = "FieldSize"
	_spin_size.decimals = 1
	_spin_size.adaptive_step = true   # antes no bajaba de 0,5
	_spin_size.value = 4.0
	_spin_size.value_changed.connect(_on_size_spin_changed)
	_field_pair(fields, "Grosor", _spin_size)
	_spin_opacity = NumericField.new("", " %", 5.0, 100.0, 1.0)
	_spin_opacity.name = "FieldOpacity"
	_spin_opacity.decimals = 0
	_spin_opacity.value = 100.0
	_spin_opacity.value_changed.connect(_on_opacity_spin_changed)
	_field_pair(fields, "Opacidad", _spin_opacity)

	var smooth_row := HBoxContainer.new()
	smooth_row.add_theme_constant_override("separation", 6)
	sec_stroke.add_child(smooth_row)
	var lbl_smooth := Label.new()
	lbl_smooth.text = tr("Suavizado")
	lbl_smooth.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_smooth.add_theme_font_size_override("font_size", 11)
	smooth_row.add_child(lbl_smooth)
	_row_labels.append(lbl_smooth)
	_opt_smoothing = OptionButton.new()
	_opt_smoothing.add_item(tr("Rápido (Boceto)"), 0)
	_opt_smoothing.add_item(tr("Equilibrado"), 1)
	_opt_smoothing.add_item(tr("Alto (Preciso)"), 2)
	_opt_smoothing.add_item(tr("Ultra Suave"), 3)
	_opt_smoothing.select(1)
	_opt_smoothing.custom_minimum_size = Vector2(120, 24)
	_opt_smoothing.focus_mode = Control.FOCUS_NONE
	_opt_smoothing.item_selected.connect(_on_smoothing_selected)
	smooth_row.add_child(_opt_smoothing)

	# 4. Presión del lápiz (su fila de título lleva el medidor)
	_build_pressure_ui(_section(root_vbox, ""))

	# 5. Al dibujar: qué pasa al soltar cada trazo.
	# Unión inteligente (el mismo ajuste que en «Bézier y nodos»)
	var sec_fill := _section(root_vbox, "Al dibujar")
	sec_fill.add_child(load("res://script_gdscript/ui/components/smart_join_options.gd").new())
	# RELLENO VECTORIAL: dibujar con el pincel y quedarse con una figura
	# rellena (SVG) en vez de un trazo (pedido del usuario)
	var chk_fill := CheckBox.new()
	chk_fill.name = "AutoFill"
	chk_fill.text = tr("Al terminar, convertir en relleno (SVG)")
	chk_fill.tooltip_text = tr("Cada trazo se convierte al soltar en una figura rellena editable, con su misma forma")
	chk_fill.focus_mode = Control.FOCUS_NONE
	chk_fill.add_theme_font_size_override("font_size", 11)
	chk_fill.button_pressed = BrushTool.auto_fill
	chk_fill.toggled.connect(func(on: bool) -> void:
		BrushTool.auto_fill = on
		var cfg := ConfigFile.new()
		cfg.load(BrushTool.PRESSURE_CFG)
		cfg.set_value("brush", "auto_fill", on)
		cfg.save(BrushTool.PRESSURE_CFG))
	# casilla + «Convertir» en UNA fila (el panel no crece con el relleno propio)
	var conv_row := HBoxContainer.new()
	conv_row.name = "ConvertRow"
	conv_row.add_theme_constant_override("separation", 6)
	sec_fill.add_child(conv_row)
	TPS.fit_text(chk_fill)
	chk_fill.clip_text = true
	chk_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chk_fill.text = tr("Convertir en SVG")
	conv_row.add_child(chk_fill)
	var to_fill := Button.new()
	to_fill.name = "ToFill"
	to_fill.text = tr("Convertir")
	to_fill.tooltip_text = tr("Los trazos de pincel seleccionados pasan a ser figuras rellenas (Ctrl+Mayús+O)")
	to_fill.focus_mode = Control.FOCUS_NONE
	to_fill.add_theme_font_size_override("font_size", 11)
	to_fill.pressed.connect(func() -> void:
		var pm := get_node_or_null("/root/PluginManager")
		var sm := get_node_or_null("/root/SelectionManager")
		if pm == null or sm == null:
			return
		var out: Array = []
		for n in sm.get_selected():
			if n is Line2D:
				var shp = pm.api.stroke_to_outline(n)
				if shp:
					out.append(shp)
		if not out.is_empty():
			sm.set_selection(out))
	conv_row.add_child(to_fill)
	_action_buttons.append(to_fill)

	# RELLENO PROPIO (sin convertir en curva): el área del trazo se pinta
	# detrás con el color de relleno; el trazo sigue siendo pincel
	var fill_row := HBoxContainer.new()
	fill_row.name = "BrushFillRow"
	fill_row.add_theme_constant_override("separation", 6)
	sec_fill.add_child(fill_row)
	var chk_new := CheckBox.new()
	chk_new.name = "FillNew"
	chk_new.text = tr("Trazos nuevos con relleno")
	chk_new.tooltip_text = tr("Cada trazo nuevo rellena su área con el color de relleno actual, sin convertirlo en curva")
	chk_new.focus_mode = Control.FOCUS_NONE
	chk_new.add_theme_font_size_override("font_size", 11)
	chk_new.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TPS.fit_text(chk_new)
	chk_new.button_pressed = BrushTool.fill_new
	chk_new.toggled.connect(func(on: bool) -> void:
		BrushTool.fill_new = on
		var cfg := ConfigFile.new()
		cfg.load(BrushTool.PRESSURE_CFG)
		cfg.set_value("brush", "fill_new", on)
		cfg.save(BrushTool.PRESSURE_CFG))
	fill_row.add_child(chk_new)
	# muestra del color de relleno: clic = el selector pasa a editar el relleno
	var sw := Button.new()
	sw.name = "FillSwatch"
	sw.custom_minimum_size = Vector2(26, 20)
	sw.focus_mode = Control.FOCUS_NONE
	sw.tooltip_text = tr("Color de relleno (clic: editarlo en el selector)")
	var paint_sw := func() -> void:
		var ccx := get_node_or_null("/root/ColorCore")
		var c: Color = ccx.fill_color if ccx else Color.TRANSPARENT
		var tmx = get_node_or_null("/root/ThemeManager")
		var sb := StyleBoxFlat.new()
		sb.bg_color = c if c.a > 0.01 else Color.TRANSPARENT
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(1)
		sb.border_color = tmx.get_color(tmx.Slot.BORDER) if tmx else Color.GRAY
		for k in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(k, sb)
		sw.text = "∅" if c.a <= 0.01 else ""
	paint_sw.call()
	var ccs := get_node_or_null("/root/ColorCore")
	if ccs and ccs.has_signal("changed"):
		# desconectar al salir (el panel se reconstruye: la función quedaba
		# apuntando a un panel borrado)
		var on_cc := func(_f, _s, _t) -> void:
			if is_instance_valid(sw):
				paint_sw.call()
		ccs.changed.connect(on_cc)
		sw.tree_exiting.connect(func() -> void:
			if ccs.changed.is_connected(on_cc):
				ccs.changed.disconnect(on_cc))
	sw.pressed.connect(func() -> void:
		var ccx := get_node_or_null("/root/ColorCore")
		if ccx:
			ccx.set_target("fill"))
	fill_row.add_child(sw)
	var no_fill := Button.new()
	no_fill.name = "RemoveFill"
	no_fill.icon = ProUIStyle.icon("res://icon/UI/close.svg", ProUIStyle.col("TEXT_SECONDARY"), 12)
	no_fill.custom_minimum_size = Vector2(22, 20)
	no_fill.tooltip_text = tr("Quitar el relleno de los trazos seleccionados")
	no_fill.focus_mode = Control.FOCUS_NONE
	no_fill.add_theme_font_size_override("font_size", 11)
	no_fill.pressed.connect(func() -> void:
		var ic := get_node_or_null("/root/InspectorCore")
		if ic:
			ic.apply("fill_color", Color.TRANSPARENT))
	fill_row.add_child(no_fill)   # una sola fila: el panel no crece

	# 6. Mis pinceles (pinceles personalizados guardados)
	_build_presets_ui(_section(root_vbox, "Mis pinceles"))

	_hint_label = Label.new()
	_hint_label.text = tr("Mayús: grosor  ·  Ctrl: recta  ·  Alt: continuar")
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 9)
	root_vbox.add_child(_hint_label)
	_keep_on_screen.call_deferred()

var _scroll: ScrollContainer
const PanelFit := preload("res://script_gdscript/ui/components/panel_fit.gd")
var _last_fit_y := -99999.0
var _grade_row: HBoxContainer
var _grade_buttons: Dictionary = {}
const BrushStrokeRenderScript = preload("res://script_gdscript/shapes/brush_stroke_render.gd")

func _select_grade(grade: String) -> void:
	var tool = _get_brush_tool()
	if tool:
		tool.pencil_grade = grade
	_update_grade_buttons(grade)

func _update_grade_buttons(active: String) -> void:
	for g in _grade_buttons:
		var b: Button = _grade_buttons[g]
		b.set_pressed_no_signal(g == active)
		TPS.style_toggle(b, g == active)

## Etiqueta + casilla numérica dentro de una rejilla de 4 columnas.
# ── Mis pinceles (VGSE fase 6) ───────────────────────────────────────────────
const BrushPresets = preload("res://script_gdscript/tools/brush_presets.gd")
var _presets_flow: HFlowContainer
var _preset_name: LineEdit

func _build_presets_ui(parent: VBoxContainer) -> void:
	_presets_flow = HFlowContainer.new()
	_presets_flow.name = "BrushPresets"
	_presets_flow.add_theme_constant_override("h_separation", 4)
	_presets_flow.add_theme_constant_override("v_separation", 4)
	parent.add_child(_presets_flow)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	_preset_name = LineEdit.new()
	_preset_name.name = "PresetName"
	_preset_name.placeholder_text = tr("Nombre del pincel")
	_preset_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_name.custom_minimum_size = Vector2(0, 24)
	_preset_name.add_theme_font_size_override("font_size", 11)
	_preset_name.text_submitted.connect(func(_t: String) -> void: _save_preset())
	row.add_child(_preset_name)
	var save := Button.new()
	save.name = "PresetSave"
	save.text = tr("Guardar pincel")
	save.tooltip_text = tr("Guarda el pincel actual (estilo, grosor, opacidad, presión y figura) con este nombre")
	save.focus_mode = Control.FOCUS_NONE
	save.custom_minimum_size = Vector2(0, 24)
	save.add_theme_font_size_override("font_size", 10)
	save.pressed.connect(_save_preset)
	row.add_child(save)
	_action_buttons.append(save)
	_refresh_presets()

func _save_preset() -> void:
	var tool = _get_brush_tool()
	if tool == null:
		return
	var n := _preset_name.text.strip_edges()
	if n == "":
		n = tr("Pincel %d") % (BrushPresets.list().size() + 1)
	BrushPresets.add(n, tool)
	get_tree().call_group("brush_shelf", "refresh_presets")
	_preset_name.text = ""
	_refresh_presets()

func _refresh_presets() -> void:
	if not is_instance_valid(_presets_flow):
		return
	for c in _presets_flow.get_children():
		c.queue_free()
	for p in BrushPresets.list():
		var nm := String(p.get("name", ""))
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 0)
		var b := Button.new()
		b.name = "Preset_" + nm.validate_node_name()
		b.text = nm
		b.tooltip_text = tr("Usar este pincel")
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 22)
		b.add_theme_font_size_override("font_size", 10)
		b.pressed.connect(func() -> void:
			var tool = _get_brush_tool()
			if tool:
				BrushPresets.apply(p, tool)
				_sync_from_tool())
		chip.add_child(b)
		var x := Button.new()
		x.name = "PresetDel_" + nm.validate_node_name()
		x.text = "×"
		x.tooltip_text = tr("Borrar este pincel")
		x.focus_mode = Control.FOCUS_NONE
		x.custom_minimum_size = Vector2(20, 22)
		x.add_theme_font_size_override("font_size", 10)
		x.pressed.connect(func() -> void:
			BrushPresets.remove(nm)
			get_tree().call_group("brush_shelf", "refresh_presets")
			_refresh_presets())
		chip.add_child(x)
		_presets_flow.add_child(chip)
		TPS.style_action(b)
		TPS.style_action(x)

# ── Secciones en tarjetas ────────────────────────────────────────────────────
var _cards: Array = []
var _action_buttons: Array = []
var _checks: Array = []
var _object_card: PanelContainer

## Tarjeta con título (en versalitas atenuadas, como Capas): agrupa cada
## parte del panel (Estilo, Figura, Trazo, Presión) para que se lea de un
## vistazo. Devuelve el contenedor donde van sus filas.
func _section(parent: Control, title: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.name = "Card_" + (title if title != "" else "Presion")
	parent.add_child(card)
	_cards.append(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", TPS.ROW_GAP)
	card.add_child(v)
	if title != "":
		var l := Label.new()
		l.text = tr(title)
		v.add_child(l)
		_section_labels.append(l)
	return v

# ── Pincel de objeto (VGSE fase 2) ───────────────────────────────────────────
var _object_box: VBoxContainer
var _obj_spacing: NumericField
var _obj_scatter: NumericField
var _obj_rotate: CheckBox
var _obj_random: CheckBox
var _obj_each: CheckBox
var _obj_pattern: CheckBox
var _obj_pieces_grid: HFlowContainer
var _obj_pieces: Dictionary = {}   # "start_piece" / "corner_piece" / "end_piece" → NumericField

## Opciones del pincel de objeto (solo con ese estilo): qué figura se
## estampa (la selección o una de serie), separación, dispersión, giro y,
## con varias figuras, si van una a una o al azar.
func _build_object_ui(parent: VBoxContainer) -> void:
	_object_box = VBoxContainer.new()
	_object_box.name = "ObjectBrush"
	_object_box.add_theme_constant_override("separation", 5)
	parent.add_child(_object_box)
	# Filas que bajan de línea: en el inspector de Modern (280 px) los botones
	# de la derecha quedaban fuera de la vista.
	var row := _flow_row(_object_box, 3)
	for spec in [["ObjFromSelection", "Selección", "Usa las figuras seleccionadas como pincel"],
			["ObjStar", "Estrella", ""], ["ObjLeaf", "Hoja", ""], ["ObjDot", "Punto", ""]]:
		var b := Button.new()
		b.name = spec[0]
		b.text = tr(spec[1])
		if spec[2] != "":
			b.tooltip_text = tr(spec[2])
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 22)
		b.add_theme_font_size_override("font_size", 10)
		var id: String = spec[0]
		b.pressed.connect(func() -> void: _on_object_source(id))
		row.add_child(b)
		_action_buttons.append(b)
	var grid := GridContainer.new()
	grid.columns = 4
	_field_grids.append(grid)
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_object_box.add_child(grid)
	_obj_spacing = NumericField.new("", " %", 10.0, 500.0, 5.0)
	_obj_spacing.name = "ObjSpacing"
	_obj_spacing.decimals = 0
	_obj_spacing.value = 110.0
	_obj_spacing.tooltip_text = tr("Distancia entre figuras, en % de su tamaño")
	_obj_spacing.value_changed.connect(func(v: float) -> void: _set_obj("spacing", v / 100.0))
	_field_pair(grid, "Separación", _obj_spacing)
	_obj_scatter = NumericField.new("", " %", 0.0, 300.0, 5.0)
	_obj_scatter.name = "ObjScatter"
	_obj_scatter.decimals = 0
	_obj_scatter.value = 0.0
	_obj_scatter.tooltip_text = tr("Desplazamiento lateral al azar, en % del tamaño")
	_obj_scatter.value_changed.connect(func(v: float) -> void: _set_obj("scatter", v / 100.0))
	_field_pair(grid, "Dispersión", _obj_scatter)
	var checks := _flow_row(_object_box, 6)
	_obj_rotate = CheckBox.new()
	_obj_rotate.name = "ObjRotate"
	_obj_rotate.text = tr("Girar con el trazo")
	_obj_rotate.button_pressed = true
	_obj_rotate.toggled.connect(func(on: bool) -> void: _set_obj("rotate", on))
	_obj_random = CheckBox.new()
	_obj_random.name = "ObjRandom"
	_obj_random.text = tr("Al azar")
	_obj_random.tooltip_text = tr("Con varias figuras: elegir una al azar en cada estampa (si no, una tras otra)")
	_obj_random.toggled.connect(func(on: bool) -> void: _set_obj("multi", "random" if on else "sequence"))
	_obj_each = CheckBox.new()
	_obj_each.name = "ObjEach"
	_obj_each.text = tr("Una a una")
	_obj_each.tooltip_text = tr("Al usar la selección: cada figura es una estampa distinta (si no, todas juntas)")
	for cb in [_obj_rotate, _obj_random, _obj_each]:
		_checks.append(cb)
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", 10)
		checks.add_child(cb)
	_obj_pattern = CheckBox.new()
	_obj_pattern.name = "ObjPattern"
	_obj_pattern.text = tr("Patrón: doblar con la curva")
	_obj_pattern.tooltip_text = tr("La figura se repite y se dobla siguiendo el trazo (cenefas, marcos); si no, copias rígidas")
	_obj_pattern.focus_mode = Control.FOCUS_NONE
	_obj_pattern.add_theme_font_size_override("font_size", 10)
	_obj_pattern.toggled.connect(func(on: bool) -> void:
		_set_obj("mode", "pattern" if on else "stamp")
		if is_instance_valid(_obj_pieces_grid):
			_obj_pieces_grid.visible = on)
	_checks.append(_obj_pattern)
	TPS.fit_text(_obj_pattern)
	_object_box.add_child(_obj_pattern)
	# Piezas propias del patrón (como el pincel de motivo de Illustrator): nº
	# de figura de la selección («Una a una») para el inicio, las esquinas y
	# el final; 0 = ninguna (todo el trazo repite el lateral).
	_obj_pieces_grid = _flow_row(_object_box, 6)
	_obj_pieces_grid.name = "ObjPieces"
	for spec in [["start_piece", "Inicio", "Figura del principio del trazo"],
			["corner_piece", "Esquina", "Figura que va en cada esquina (giro brusco) del trazo"],
			["end_piece", "Final", "Figura del final del trazo"]]:
		var key: String = spec[0]
		var nf := NumericField.new("", "", 0.0, 20.0, 1.0)
		nf.name = "Obj_" + key
		nf.decimals = 0
		nf.value = 0.0
		nf.tooltip_text = tr(spec[2]) + "\n" + tr("Nº de figura de la selección (en orden, con «Una a una»); 0 = ninguna")
		nf.value_changed.connect(func(v: float) -> void: _set_obj(key, int(v) - 1))
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 4)
		pair.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_obj_pieces_grid.add_child(pair)
		_field_pair(pair, spec[1], nf)
		nf.custom_minimum_size = Vector2(44, 24)
		_obj_pieces[key] = nf

func _set_obj(key: String, value) -> void:
	if _syncing:
		return
	var tool = _get_brush_tool()
	if tool and tool.has_method("set_object_param"):
		tool.set_object_param(key, value)

func _on_object_source(id: String) -> void:
	var tool = _get_brush_tool()
	if tool == null or not tool.has_method("use_selection_as_object"):
		return
	match id:
		"ObjFromSelection":
			if not tool.use_selection_as_object(not _obj_each.button_pressed):
				var un := get_node_or_null("/root/UserNotices")
				if un and un.has_method("show_notice"):
					un.show_notice("warning", tr("Selecciona una o varias figuras para usarlas como pincel"))
				return
		"ObjStar":
			tool.set_object_preset("star")
		"ObjLeaf":
			tool.set_object_preset("leaf")
		"ObjDot":
			tool.set_object_preset("dot")
	if tool.brush_style != "object":
		_select_style("object")

## Rejillas «etiqueta casilla · etiqueta casilla». En el inspector de Modern no
## caben dos pares por fila y las etiquetas quedaban en «Ab…»: un par por fila.
var _field_grids: Array[GridContainer] = []

var _style_grid: GridContainer
var _eraser_row: Control
func _fit_grids() -> void:
	# el Borrador vectorial llena el hueco de la rejilla; en un lateral estrecho
	# su nombre no cabe entero ahí y baja a una fila propia
	if is_instance_valid(_eraser_row) and is_instance_valid(_style_grid):
		var home: Node = _style_grid if size.x >= 300.0 else _style_grid.get_parent()
		if _eraser_row.get_parent() != home:
			_eraser_row.reparent(home)
			if home != _style_grid:
				home.move_child(_eraser_row, _style_grid.get_index() + 1)
	for id in _style_buttons:   # y la muestra deja más sitio al nombre
		var sample := (_style_buttons[id] as Button).get_node_or_null("Sample") as Control
		if sample:
			sample.anchor_left = 0.56 if size.x >= 300.0 else 0.65
	for g in _field_grids:
		if is_instance_valid(g):
			g.columns = 4 if size.x >= 300.0 else 2

## Fila que baja de línea cuando no cabe.
func _flow_row(parent: Control, sep: int) -> HFlowContainer:
	var r := HFlowContainer.new()
	r.add_theme_constant_override("h_separation", sep)
	r.add_theme_constant_override("v_separation", 4)
	parent.add_child(r)
	return r

func _field_pair(grid: Container, text: String, field: NumericField) -> void:
	var l := Label.new()
	l.text = tr(text)
	l.add_theme_font_size_override("font_size", 11)
	grid.add_child(l)
	_row_labels.append(l)
	field.custom_minimum_size = Vector2(60, 24)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(field)

## Presión del lápiz, resumida: medidor en la misma fila que el título,
## mínimo y estabilizado como casillas numéricas.
func _build_pressure_ui(parent: VBoxContainer) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	parent.add_child(head)
	var title := Label.new()
	title.text = tr("Presión del lápiz")
	head.add_child(title)
	_section_labels.append(title)
	_pressure_bar = ProgressBar.new()
	_pressure_bar.min_value = 0.0
	_pressure_bar.max_value = 100.0
	_pressure_bar.show_percentage = false
	_pressure_bar.custom_minimum_size = Vector2(40, 6)
	_pressure_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pressure_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pressure_bar.tooltip_text = tr("Presión que llega ahora mismo del lápiz")
	head.add_child(_pressure_bar)
	_pressure_status = Label.new()
	_pressure_status.add_theme_font_size_override("font_size", 10)
	head.add_child(_pressure_status)
	_pressure_labels.append(_pressure_status)

	_chk_pressure = CheckBox.new()
	_chk_pressure.text = tr("Grosor según la presión")
	_chk_pressure.focus_mode = Control.FOCUS_NONE
	_chk_pressure.add_theme_font_size_override("font_size", 11)
	_chk_pressure.toggled.connect(func(on: bool) -> void:
		_set_pressure("pressure_size_enabled", on)
		_show_pressure_rows(on))
	TPS.fit_text(_chk_pressure)
	parent.add_child(_chk_pressure)

	var g := GridContainer.new()
	g.name = "PressureFields"
	g.columns = 4
	_field_grids.append(g)
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	parent.add_child(g)
	_pressure_rows = [g]
	_spin_pmin = NumericField.new("", " %", 0.0, 100.0, 1.0)
	_spin_pmin.name = "FieldPressureMin"
	_spin_pmin.decimals = 0
	_spin_pmin.tooltip_text = tr("Grosor con la presión mínima (porcentaje del grosor del pincel)")
	_spin_pmin.value_changed.connect(func(v: float) -> void: _set_pressure("pressure_min", v / 100.0))
	_field_pair(g, "Mínimo", _spin_pmin)
	_spin_psmooth = NumericField.new("", " %", 0.0, 90.0, 5.0)
	_spin_psmooth.name = "FieldPressureSmooth"
	_spin_psmooth.decimals = 0
	_spin_psmooth.tooltip_text = tr("Filtra el temblor de la presión (más = grosor más uniforme)")
	_spin_psmooth.value_changed.connect(func(v: float) -> void: _set_pressure("pressure_smoothing", v / 100.0))
	_field_pair(g, "Estabilizar", _spin_psmooth)

	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	parent.add_child(r2)
	_pressure_rows.append(r2)
	var lc := Label.new()
	lc.text = tr("Curva")
	lc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lc.add_theme_font_size_override("font_size", 11)
	r2.add_child(lc)
	_row_labels.append(lc)
	_opt_pcurve = OptionButton.new()
	for c in _CURVES:
		_opt_pcurve.add_item(tr(c[0]))
	_opt_pcurve.custom_minimum_size = Vector2(120, 24)
	_opt_pcurve.focus_mode = Control.FOCUS_NONE
	_opt_pcurve.tooltip_text = tr("Suave: poca fuerza ya engorda · Firme: hay que apretar más")
	_opt_pcurve.item_selected.connect(func(i: int) -> void: _set_pressure("pressure_gamma", float(_CURVES[i][1])))
	r2.add_child(_opt_pcurve)

	_chk_speed = CheckBox.new()
	_chk_speed.text = tr("Sin lápiz: simular con la velocidad")
	_chk_speed.tooltip_text = tr("Con ratón: rápido = fino, lento = grueso")
	_chk_speed.focus_mode = Control.FOCUS_NONE
	_chk_speed.add_theme_font_size_override("font_size", 11)
	_chk_speed.toggled.connect(func(on: bool) -> void: _set_pressure("speed_pressure", on))
	TPS.fit_text(_chk_speed)
	parent.add_child(_chk_speed)
	set_process(true)

func _keep_on_screen() -> void:
	PanelFit.fit(self, _scroll)
	if is_inside_tree():
		_last_fit_y = global_position.y

## Sin «Grosor según la presión», sus ajustes no hacen nada: no se enseñan.
var _pressure_rows: Array = []
func _show_pressure_rows(on: bool) -> void:
	for r in _pressure_rows:
		(r as Control).visible = on

func _set_pressure(prop: String, v: Variant) -> void:
	if _syncing:
		return
	var tool = _get_brush_tool()
	if tool:
		tool.set(prop, v)
		tool.save_pressure_settings()

func _sync_pressure_ui(tool) -> void:
	if not is_instance_valid(_chk_pressure) or tool == null:
		return
	_chk_pressure.button_pressed = tool.pressure_size_enabled
	_show_pressure_rows(tool.pressure_size_enabled)
	_spin_pmin.set_value_silent(round(tool.pressure_min * 100.0))
	var best := 0
	for i in _CURVES.size():
		if absf(float(_CURVES[i][1]) - tool.pressure_gamma) < absf(float(_CURVES[best][1]) - tool.pressure_gamma):
			best = i
	_opt_pcurve.select(best)
	_spin_psmooth.set_value_silent(round(tool.pressure_smoothing * 100.0))
	_chk_speed.button_pressed = tool.speed_pressure

## Medidor en vivo: así se ve al momento si la tableta manda presión.
func _process(_dt: float) -> void:
	if not visible or not is_instance_valid(_pressure_bar):
		return
	# Su contenedor lo ha movido en vertical (p. ej. bajo la barra de Smart):
	# recalcular el alto para que no sobresalga por abajo.
	if absf(global_position.y - _last_fit_y) > 1.0 and not PanelFit.is_docked(self):
		_keep_on_screen()
	var tool = _get_brush_tool()
	if tool == null:
		_pressure_status.text = tr("Pincel no activo")
		_pressure_bar.value = 0.0
		return
	_pressure_bar.value = clampf(tool.live_pressure, 0.0, 1.0) * 100.0
	if tool.pen_detected:
		_pressure_status.text = tr("Lápiz: %d %%") % int(round(tool.live_pressure * 100.0))
	else:
		_pressure_status.text = tr("Sin lápiz (ratón)")

func _create_h_separator() -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 6)
	_separators.append(sep)
	return sep

# ── Manejadores de Interacción ────────────────────────────────────────────────

func _get_brush_tool() -> BrushTool:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas) and canvas.has_method("get_current_tool"):
		var t = canvas.get_current_tool()
		if t is BrushTool:
			return t
	var tm = get_node_or_null("/root/ToolManager")
	if is_instance_valid(tm) and tm.has_method("get_tool"):
		var t = tm.get_tool("brush")
		if t is BrushTool:
			return t
	return null

func _sync_from_tool() -> void:
	if _syncing: return
	_syncing = true
	var tool = _get_brush_tool()
	if tool:
		if is_instance_valid(_spin_size):
			_spin_size.set_value_silent(tool.brush_width)
		if is_instance_valid(_spin_opacity):
			_spin_opacity.set_value_silent(tool.brush_opacity * 100.0)
		_update_active_style_button(tool.brush_style)
		if is_instance_valid(_grade_row):
			_grade_row.visible = tool.brush_style == "pencil"
			_update_grade_buttons(tool.pencil_grade)
		if is_instance_valid(_object_card):
			_object_card.visible = tool.brush_style == "object"
			if "object_params" in tool:
				var op: Dictionary = tool.object_params
				_obj_spacing.set_value_silent(float(op.get("spacing", 1.1)) * 100.0)
				_obj_scatter.set_value_silent(float(op.get("scatter", 0.0)) * 100.0)
				_obj_rotate.set_pressed_no_signal(bool(op.get("rotate", true)))
				_obj_random.set_pressed_no_signal(String(op.get("multi", "sequence")) == "random")
				_obj_pattern.set_pressed_no_signal(String(op.get("mode", "stamp")) == "pattern")
				for key in _obj_pieces:
					(_obj_pieces[key] as NumericField).set_value_silent(float(int(op.get(key, -1)) + 1))
				if is_instance_valid(_obj_pieces_grid):
					_obj_pieces_grid.visible = String(op.get("mode", "stamp")) == "pattern"
		_sync_pressure_ui(tool)
	_syncing = false

func _on_size_spin_changed(val: float) -> void:
	if _syncing: return
	var tool = _get_brush_tool()
	if tool:
		tool.brush_width = val

func _on_opacity_spin_changed(val: float) -> void:
	if _syncing: return
	var tool = _get_brush_tool()
	if tool:
		tool.brush_opacity = val / 100.0

func _on_smoothing_selected(idx: int) -> void:
	var tool = _get_brush_tool()
	if not tool: return
	match idx:
		0: tool.set_brush_preset("potato")
		1: tool.set_brush_preset("balanced")
		2: tool.set_brush_preset("high")
		3: tool.set_brush_preset("ultra")

func _select_style(style_id: String) -> void:
	var tool = _get_brush_tool()
	if tool:
		tool.apply_brush_style(style_id)
		_sync_from_tool()
	_update_active_style_button(style_id)

func _update_active_style_button(active_id: String) -> void:
	for s_id in _style_buttons:
		var btn: Button = _style_buttons[s_id]
		btn.button_pressed = (s_id == active_id)
		TPS.style_toggle(btn, btn.button_pressed)

# ── Estilización y Adaptabilidad al Tema ──────────────────────────────────────
## Todo con los colores del tema actual (UX-06): antes fondo, textos y
## secundarios eran fijos (claro / oscuro escritos a mano).
func _apply_theme() -> void:
	TPS.apply_frame(self)
	for g in _grade_buttons:
		TPS.style_toggle(_grade_buttons[g], (_grade_buttons[g] as Button).button_pressed)
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			var gsb := (_grade_buttons[g] as Button).get_theme_stylebox(st)
			if gsb is StyleBoxFlat:
				gsb.content_margin_left = 2
				gsb.content_margin_right = 2
	TPS.style_title(_header_title)
	TPS.style_muted(_hint_label)
	for l in _section_labels:
		TPS.style_section_label(l)
	for l in _row_labels:
		TPS.style_text(l)
	for l in _pressure_labels:
		TPS.style_muted(l)
	for sp in _separators:
		TPS.style_separator(sp)
	# medidor de presión: el del tema no se distinguía del panel en oscuro
	_pressure_bar.add_theme_stylebox_override("background", ProUIStyle.flat(ProUIStyle.col("BORDER_STRONG"), 3))
	_pressure_bar.add_theme_stylebox_override("fill", ProUIStyle.flat(ProUIStyle.col("ICON_PRIMARY"), 3))
	for s_id in _style_buttons:
		var btn: Button = _style_buttons[s_id]
		TPS.style_toggle(btn, btn.button_pressed)
		var g := btn.get_node_or_null("Sample") as Control
		if g:
			g.call("refresh_color")
			g.queue_redraw()
	for card in _cards:
		TPS.style_card(card)
	for b in _action_buttons:
		TPS.style_action(b)
	for cb in [_chk_pressure, _chk_speed] + _checks:
		if is_instance_valid(cb):
			for k in ["font_color", "font_hover_color", "font_pressed_color"]:
				cb.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT"))


## Muestra de cada estilo (UX-16): un TRAZO REAL (Line2D) pintado por el mismo
## render que el lienzo (BrushStrokeRender, con la textura del estilo), con su
## grosor, opacidad, remates y presión. Lo que se ve es lo que se pinta.
class _BrushGlyph extends Control:
	const BrushStrokeRender = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
	## grosor relativo al alto, opacidad, puntos de la curva de presión
	const SPEC := {
		"pencil": [0.10, 0.85, [[0.0, 0.55], [0.15, 1.0], [0.85, 0.9], [1.0, 0.5]]],
		"pen": [0.16, 1.0, [[0.0, 0.15], [0.35, 1.0], [0.7, 0.85], [1.0, 0.1]]],
		"marker": [0.55, 0.7, [[0.0, 1.0], [1.0, 1.0]]],
		"calligraphy": [0.42, 1.0, [[0.0, 0.25], [0.2, 1.0], [0.45, 0.3], [0.7, 1.0], [1.0, 0.2]]],
		"airbrush": [0.85, 0.55, [[0.0, 0.6], [0.5, 1.0], [1.0, 0.6]]],
		"object": [0.6, 1.0, [[0.0, 0.7], [0.5, 1.0], [1.0, 0.7]]],
	}
	var style_id := ""
	var _line: Line2D = null
	func _init(id: String) -> void:
		style_id = id
		clip_contents = true
		resized.connect(_rebuild)
	static func _a(c: Color, a: float) -> Color:
		var out := c
		out.a = a
		return out
	func _rebuild() -> void:
		queue_redraw()
		if not SPEC.has(style_id) or size.x < 10.0 or size.y < 6.0:
			return
		if _line == null:
			_line = Line2D.new()
			_line.name = "SampleStroke"
			_line.set_meta("brush_style", style_id)
			_line.begin_cap_mode = Line2D.LINE_CAP_BOX if style_id == "marker" else Line2D.LINE_CAP_ROUND
			_line.end_cap_mode = _line.begin_cap_mode
			_line.joint_mode = Line2D.LINE_JOINT_ROUND
			var wc := Curve.new()
			for pt in SPEC[style_id][2]:
				wc.add_point(Vector2(pt[0], pt[1]))
			_line.width_curve = wc
			add_child(_line)
			BrushStrokeRender.attach(_line)
		var h := size.y
		var spec: Array = SPEC[style_id]
		_line.width = maxf(1.2, h * float(spec[0]))
		_line.default_color = _a(ProUIStyle.col("PANEL_TEXT"), float(spec[1]))
		var pad := _line.width * 0.6 + 2.0
		var pts := PackedVector2Array()
		var n := 40
		for i in n:
			var t := float(i) / float(n - 1)
			pts.append(Vector2(pad + t * (size.x - pad * 2.0), h * 0.5 + sin(t * TAU) * (h * 0.5 - pad) * 0.8))
		_line.points = pts
		var r = _line.get_node_or_null(BrushStrokeRender.NODE_NAME)
		if r:
			r.queue_redraw()
	func refresh_color() -> void:
		if _line:
			_line.default_color = _a(ProUIStyle.col("PANEL_TEXT"), float(SPEC[style_id][1]))
	func _draw() -> void:
		if style_id != "eraser":
			return
		# Borrador: un trazo que se borra (discontinuo y atenuado) y la goma.
		var col := ProUIStyle.col("PANEL_TEXT")
		var h := size.y
		var n := 28
		var pts := PackedVector2Array()
		for i in n:
			var t := float(i) / float(n - 1)
			pts.append(Vector2(4.0 + t * (size.x - 22.0), h * 0.5 + sin(t * TAU) * h * 0.28))
		for i in range(0, n - 1, 3):
			draw_line(pts[i], pts[i + 1], _a(col, 0.45), 2.0, true)
		var e := Rect2(Vector2(size.x - 18.0, h * 0.5 - 6.0), Vector2(14, 10))
		var sb := StyleBoxFlat.new()
		sb.bg_color = _a(col, 0.15)
		sb.border_color = col
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		draw_style_box(sb, e)
