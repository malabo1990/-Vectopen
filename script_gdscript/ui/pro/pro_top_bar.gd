# =============================================================================
# VECTOPEN — PROFESSIONAL TOP BAR
# RUTA: res://script_gdscript/ui/pro/pro_top_bar.gd
# Compact full-width context toolbar for Professional mode. Occupies the strip
# above the docked Layers panel and Studio so it uses the same panel color
# instead of leaving the window background exposed.
# =============================================================================
class_name ProTopBar
extends PanelContainer

const FxActionIcons = preload("res://script_gdscript/ui/components/fx_action_icons.gd")

const BAR_HEIGHT := 30.0

var _row: HBoxContainer
var _selection_buttons: Array[Button] = []
var _multi_buttons: Array[Button] = []
var _btn_undo: Button
var _btn_redo: Button
var _lbl_selection: Label
var _mode_selector: Control

func _ready() -> void:
	name = "ProTopBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, BAR_HEIGHT)
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_top = 0.0
	offset_bottom = BAR_HEIGHT
	_build()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m): _build())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("selection_size_changed"):
		ic.selection_size_changed.connect(_on_selection_size_changed)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("history_changed"):
		hm.history_changed.connect(func(cu: bool, cr: bool, _u: String, _r: String): _update_history(cu, cr))

func _build() -> void:
	add_theme_stylebox_override("panel", _bar_style())
	if is_instance_valid(_row):
		# The mode selector is kept alive across rebuilds (it restyles itself).
		if is_instance_valid(_mode_selector) and _mode_selector.get_parent() == _row:
			_row.remove_child(_mode_selector)
		_row.visible = false
		_row.queue_free()
	_selection_buttons.clear()
	_multi_buttons.clear()

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 2)
	_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(_row)

	_btn_undo = _action("↶", "", "Deshacer (Ctrl+Z)", "undo")
	_btn_redo = _action("↷", "", "Rehacer (Ctrl+Y)", "redo")
	for b in [_btn_undo, _btn_redo]:
		b.add_theme_font_size_override("font_size", 14)
	_row.add_child(ProUIStyle.vsep())

	_selection_buttons.append(_action("", "res://icon/UI/align_left_pro.svg", "Alinear a la izquierda", "align_left"))
	_selection_buttons.append(_action("", "res://icon/UI/align_center_h_pro.svg", "Centrar horizontalmente", "align_center_h"))
	_selection_buttons.append(_action("", "res://icon/UI/align_right_pro.svg", "Alinear a la derecha", "align_right"))
	_selection_buttons.append(_action("", "res://icon/UI/align_top_pro.svg", "Alinear arriba", "align_top"))
	_selection_buttons.append(_action("", "res://icon/UI/align_center_v_pro.svg", "Centrar verticalmente", "align_middle"))
	_selection_buttons.append(_action("", "res://icon/UI/align_bottom_pro.svg", "Alinear abajo", "align_bottom"))
	_multi_buttons.append(_action("", "res://icon/UI/distribute_h_pro.svg", "Distribuir horizontalmente", "dist_h"))
	_multi_buttons.append(_action("", "res://icon/UI/distribute_v_pro.svg", "Distribuir verticalmente", "dist_v"))
	_row.add_child(ProUIStyle.vsep())

	_multi_buttons.append(_action("", "res://icon/UI/boolean_union.svg", "Unión Booleana (No destructiva)", "boolean_union"))
	_multi_buttons.append(_action("", "res://icon/UI/boolean_subtract.svg", "Sustracción Booleana (No destructiva)", "boolean_subtract"))
	_multi_buttons.append(_action("", "res://icon/UI/boolean_intersect.svg", "Intersección Booleana (No destructiva)", "boolean_intersect"))
	_multi_buttons.append(_action("", "res://icon/UI/boolean_exclude.svg", "Exclusión Booleana / XOR (No destructiva)", "boolean_exclude"))
	_multi_buttons.append(_action("", "res://icon/UI/shape_builder.svg", "Shape Builder (Smart Fusion)", "shape_builder"))
	_selection_buttons.append(_action("", "res://icon/UI/boolean_flatten.svg", "Aplanar a Curvas Bézier", "boolean_flatten"))
	_selection_buttons.append(_action("", "res://icon/UI/boolean_release.svg", "Liberar Booleano", "boolean_release"))
	_row.add_child(ProUIStyle.vsep())

	_selection_buttons.append(_action("", "res://icon/UI/flip.svg", "Voltear horizontal (Shift+H)", "flip_h"))
	_selection_buttons.append(_action("", "res://icon/UI/flip-reverse.svg", "Voltear vertical (Shift+V)", "flip_v"))
	_row.add_child(ProUIStyle.vsep())

	_selection_buttons.append(_action("", "res://icon/UI/page-up.svg", "Traer al frente (Ctrl+Shift+])", "bring_to_front"))
	_selection_buttons.append(_action("", "res://icon/UI/nav-arrow-up.svg", "Avanzar (Ctrl+])", "bring_forward"))
	_selection_buttons.append(_action("", "res://icon/UI/nav-arrow-down.svg", "Retroceder (Ctrl+[)", "send_backward"))
	_selection_buttons.append(_action("", "res://icon/UI/page-down.svg", "Enviar al fondo (Ctrl+Shift+[)", "send_to_back"))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(spacer)

	_lbl_selection = ProUIStyle.label("", true, ProUIStyle.FONT_SIZE_SMALL)
	_row.add_child(_lbl_selection)
	_row.add_child(ProUIStyle.vsep())

	# Vista previa y Exportar (Pro no tenía forma de exportar). Efectos,
	# filtros, vectorizar y tipografía están en las pestañas del lateral.
	# PATRONES: abre la pestaña Patrones del inspector (al lado de Efectos)
	var btn_pat := ProUIStyle.action_button("", "", tr("Patrones"))
	btn_pat.name = "BtnPatterns"
	btn_pat.custom_minimum_size = Vector2(28, 26)
	var pimg := Image.new()
	if pimg.load_svg_from_string(_PATTERN_ICON, 1.0) == OK:
		btn_pat.icon = ImageTexture.create_from_image(pimg)
	btn_pat.pressed.connect(func() -> void:
		var pro := get_tree().root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))
		if not pro.is_empty():
			# seleccionar (no alternar: pulsar la pestaña activa la plegaría)
			pro[0]._select_tab_b((pro[0].TAB_TITLES["b"] as Array).find("Patrones")))
	_row.add_child(btn_pat)
	for spec in [
		["Panel_PREVIEW", "res://icon/UI/eye.svg", "Vista previa", "BtnPreview"],
	]:
		var fb := ProUIStyle.action_button("", String(spec[1]), tr(String(spec[2])))
		fb.custom_minimum_size = Vector2(24, 22)
		fb.name = String(spec[3])
		var pname := String(spec[0])
		fb.pressed.connect(func() -> void:
			var ge := get_node_or_null("/root/GlobalEvents")
			if ge and ge.has_signal("request_floating_panel"):
				ge.emit_safe("request_floating_panel", pname))
		_row.add_child(fb)
	# Shader · Script · Vectorizar · Complementos, junto a Exportar (UX-13).
	_row.add_child(FxActionIcons.create(func(icon_path: String, tip: String) -> Button:
		var b := ProUIStyle.action_button("", icon_path, tip)
		b.custom_minimum_size = Vector2(24, 22)
		return b, Vector2(24, 22)))
	var btn_export := ProUIStyle.action_button("", "res://icon/UI/Export.svg", tr("Exportar"))
	btn_export.custom_minimum_size = Vector2(24, 22)
	btn_export.name = "BtnExport"
	btn_export.pressed.connect(func() -> void:
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_signal("request_export_dialog"):
			ge.emit_safe("request_export_dialog"))
	_row.add_child(btn_export)
	_row.add_child(ProUIStyle.vsep())

	# Lateral flotante (UX-14): sacarlo a su ventana y volver a acoplarlo.
	var btn_float := ProUIStyle.action_button("", "res://icon/UI/app-window.svg", tr("Inspector flotante (ventana propia)"))
	btn_float.name = "BtnFloatInspector"
	btn_float.toggle_mode = true
	btn_float.custom_minimum_size = Vector2(24, 22)
	btn_float.toggled.connect(func(on: bool) -> void:
		var m := get_tree().root.find_child("AdaptiveUIManager", true, false)
		if m and m.has_method("set_inspector_floating"):
			m.set_inspector_floating(on))
	_row.add_child(btn_float)
	(func() -> void:
		var m := get_tree().root.find_child("AdaptiveUIManager", true, false) if is_inside_tree() else null
		if m and m.has_signal("inspector_floating_changed"):
			m.inspector_floating_changed.connect(func(on: bool) -> void:
				if is_instance_valid(btn_float):
					btn_float.set_pressed_no_signal(on))).call_deferred()

	var btn_settings := ProUIStyle.action_button("", "res://icon/UI/settings.svg", tr("Configuración"))
	btn_settings.custom_minimum_size = Vector2(24, 22)
	btn_settings.pressed.connect(func():
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_signal("request_settings_dialog"):
			ge.emit_safe("request_settings_dialog"))
	_row.add_child(btn_settings)

	if not is_instance_valid(_mode_selector):
		_mode_selector = UIModeSelector.new()
		_mode_selector.compact = true
	_row.add_child(_mode_selector)
	# LOGO de Vectopen arriba a la DERECHA (clic: Acerca de · comunidad ·
	# actualizaciones), como pidió el usuario
	_row.add_child(ProUIStyle.vsep())
	var logo := TextureRect.new()
	logo.name = "BrandLogo"
	logo.texture = load("res://icon/logo/logo_vectopen.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(34, 24)
	logo.tooltip_text = tr("Acerca de Vectopen")
	logo.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if ProUIStyle.is_dark():
		logo.modulate = Color(0.92, 0.92, 0.95)
		logo.self_modulate = Color(1, 1, 1)
	_row.add_child(logo)
	AboutPanel.register_anchor(logo)

	var ic := get_node_or_null("/root/InspectorCore")
	var count: int = ic.selection().size() if ic and ic.has_method("selection") else 0
	_on_selection_size_changed(count)
	var hm := get_node_or_null("/root/HistoryManager")
	_update_history(hm.can_undo() if hm else false, hm.can_redo() if hm else false)

const _PATTERN_ICON := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="#000" stroke-width="1.6"><rect x="3" y="3" width="18" height="18" rx="3"/></g><g fill="#000"><circle cx="8" cy="8" r="1.8"/><circle cx="16" cy="8" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="8" cy="16" r="1.8"/><circle cx="16" cy="16" r="1.8"/></g></svg>'

func _bar_style() -> StyleBoxFlat:
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 0, Color(0, 0, 0, 0), 8, 3)
	sb.border_color = ProUIStyle.col("BORDER")
	sb.border_width_bottom = 1
	return sb

func _action(text: String, icon_path: String, tooltip: String, action_id: String) -> Button:
	var b := ProUIStyle.action_button(text, icon_path, tr(tooltip))
	b.custom_minimum_size = Vector2(28, 26)
	b.set_meta("action_id", action_id)
	b.pressed.connect(func(): ContextMenuActions.execute(action_id, self))
	_row.add_child(b)
	return b

func _on_selection_size_changed(count: int) -> void:
	for b in _selection_buttons:
		_set_enabled(b, count >= 1)
	for b in _multi_buttons:
		_set_enabled(b, count >= 2)
	if is_instance_valid(_lbl_selection):
		match count:
			0: _lbl_selection.text = tr("Sin selección")
			1: _lbl_selection.text = tr("1 objeto")
			_: _lbl_selection.text = tr("%d objetos") % count

func _update_history(can_undo: bool, can_redo: bool) -> void:
	_set_enabled(_btn_undo, can_undo)
	_set_enabled(_btn_redo, can_redo)

func _set_enabled(b: Button, on: bool) -> void:
	if not is_instance_valid(b):
		return
	b.disabled = not on
	b.modulate.a = 1.0 if on else 0.35

## Buttons bound to an action id, for tests and tooling.
func get_action_button(action_id: String) -> Button:
	if not is_instance_valid(_row):
		return null
	for c in _row.get_children():
		if c is Button and String(c.get_meta("action_id", "")) == action_id:
			return c
	return null
