# =============================================================================
# VECTOPEN — PROFESSIONAL TOP BAR
# RUTA: res://script_gdscript/ui/pro/pro_top_bar.gd
# Compact full-width context toolbar for Professional mode. Balanced button
# sizes driven by UIScaleService icon size, and responsive collapsing for
# small screens (10–12") so right-side controls never clip off-screen.
# =============================================================================
class_name ProTopBar
extends PanelContainer

const FxActionIcons = preload("res://script_gdscript/ui/components/fx_action_icons.gd")
const AlignPanel = preload("res://script_gdscript/ui/components/align_panel.gd")

const BAR_HEIGHT := 34.0

var _row: HBoxContainer
var _brand: BrandMark
var _selection_buttons: Array[Button] = []
var _multi_buttons: Array[Button] = []
var _btn_undo: Button
var _btn_redo: Button
var _btn_align_pop: Button
var _align_popover: PanelContainer
var _lbl_selection: Label
var _sep_selection: Control
var _mode_selector: Control
var _btn_overflow: MenuButton
var _overflow_actions: Array[Dictionary] = []

# Collapsible context groups (in reverse priority order for narrow viewports)
var _grp_align: HBoxContainer
var _sep_align: Control
var _grp_bool: HBoxContainer
var _sep_bool: Control
var _grp_flip: HBoxContainer
var _sep_flip: Control
var _grp_order: HBoxContainer
var _group_defs: Array[Dictionary] = [] # [{box, sep, items: [{id, tip, icon, multi}]}]
var _selection_count: int = 0

func _ready() -> void:
	name = "ProTopBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_apply_bar_height()
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_top = 0.0
	_build()
	resized.connect(_update_responsive)
	get_viewport().size_changed.connect(_update_responsive)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _build)   # fuera de Pro está oculta
	elif tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m): _build())
	var sc := get_tree().root.get_node_or_null("UIScaleService") if get_tree() else null
	if sc and sc.has_signal("changed"):
		sc.changed.connect(func(_s: float) -> void: _update_responsive.call_deferred())
	if sc and sc.has_signal("icon_scale_changed"):
		sc.icon_scale_changed.connect(func(_s: float) -> void:
			_apply_bar_height()
			_build())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("selection_size_changed"):
		ic.selection_size_changed.connect(_on_selection_size_changed)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("history_changed"):
		hm.history_changed.connect(func(cu: bool, cr: bool, _u: String, _r: String): _update_history(cu, cr))

func _apply_bar_height() -> void:
	var h := ProUIStyle.bar_height()
	custom_minimum_size = Vector2(0, h)
	offset_bottom = h

func _build() -> void:
	_apply_bar_height()
	add_theme_stylebox_override("panel", _bar_style())
	if is_instance_valid(_align_popover):
		_align_popover.queue_free()
		_align_popover = null
	if is_instance_valid(_row):
		# The mode selector is kept alive across rebuilds (it restyles itself).
		if is_instance_valid(_mode_selector) and _mode_selector.get_parent() == _row:
			_row.remove_child(_mode_selector)
		_row.visible = false
		_row.queue_free()
	_selection_buttons.clear()
	_multi_buttons.clear()
	_group_defs.clear()

	var bsz := ProUIStyle.bar_button_size()
	var ic_px := ProUIStyle.bar_icon_size()

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 2)
	_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(_row)

	# Marca común con Modern (mismo logo, letra y separación)
	_brand = BrandMark.new()
	_row.add_child(_brand)
	_row.add_child(ProUIStyle.vsep())

	_btn_undo = _action(_row, "↶", "", "Deshacer (Ctrl+Z)", "undo", bsz, ic_px)
	_btn_redo = _action(_row, "↷", "", "Rehacer (Ctrl+Y)", "redo", bsz, ic_px)
	for b in [_btn_undo, _btn_redo]:
		b.add_theme_font_size_override("font_size", clampi(ic_px, 12, 18))
	_row.add_child(ProUIStyle.vsep())

	# Imán de ajuste rápido (Snapping, como Affinity Designer)
	var btn_snap := _bar_icon_btn("res://icon/UI/magnet.svg", tr("Ajuste magnético (objetos y guías)"), bsz, ic_px)
	btn_snap.name = "BtnSnap"
	btn_snap.toggle_mode = true
	var sm := get_node_or_null("/root/SnapManager")
	var snap_on: bool = bool(sm.snap_to_objects or sm.snap_to_guides) if sm else true
	btn_snap.set_pressed_no_signal(snap_on)
	ProUIStyle.style_toggle(btn_snap, snap_on)
	btn_snap.toggled.connect(func(on: bool) -> void:
		ProUIStyle.style_toggle(btn_snap, on)
		var s := get_node_or_null("/root/SnapManager")
		if s:
			if s.has_method("set_snap_to_objects"):
				s.set_snap_to_objects(on)
			if s.has_method("set_snap_to_guides"):
				s.set_snap_to_guides(on))
	_row.add_child(btn_snap)
	_row.add_child(ProUIStyle.vsep())

	# Botón desplegable de Alineación y Distribución (popover estilo Affinity)
	_btn_align_pop = _bar_icon_btn("res://icon/UI/align_left_pro.svg", tr("Alinear y distribuir"), bsz, ic_px)
	_btn_align_pop.name = "BtnAlignPopover"
	_btn_align_pop.pressed.connect(_toggle_align_popover)
	_row.add_child(_btn_align_pop)
	_selection_buttons.append(_btn_align_pop)
	_sep_align = ProUIStyle.vsep()
	_row.add_child(_sep_align)

	# Grupo: Operaciones booleanas
	var bool_items := [
		["res://icon/UI/boolean_union.svg", "Unión Booleana (No destructiva)", "boolean_union", true],
		["res://icon/UI/boolean_subtract.svg", "Sustracción Booleana (No destructiva)", "boolean_subtract", true],
		["res://icon/UI/boolean_intersect.svg", "Intersección Booleana (No destructiva)", "boolean_intersect", true],
		["res://icon/UI/boolean_exclude.svg", "Exclusión Booleana / XOR (No destructiva)", "boolean_exclude", true],
		["res://icon/UI/shape_builder.svg", "Shape Builder (Smart Fusion)", "shape_builder", true],
		["res://icon/UI/boolean_flatten.svg", "Aplanar a Curvas Bézier", "boolean_flatten", false],
		["res://icon/UI/boolean_release.svg", "Liberar Booleano", "boolean_release", false],
	]
	_grp_bool = _make_group("GroupBool", bool_items, bsz, ic_px)
	_sep_bool = ProUIStyle.vsep()
	_row.add_child(_sep_bool)
	_group_defs.append({"box": _grp_bool, "sep": _sep_bool, "label": "Booleanas", "items": bool_items})

	# Grupo: Voltear
	var flip_items := [
		["res://icon/UI/flip.svg", "Voltear horizontal (Shift+H)", "flip_h", false],
		["res://icon/UI/flip-reverse.svg", "Voltear vertical (Shift+V)", "flip_v", false],
	]
	_grp_flip = _make_group("GroupFlip", flip_items, bsz, ic_px)
	_sep_flip = ProUIStyle.vsep()
	_row.add_child(_sep_flip)
	_group_defs.append({"box": _grp_flip, "sep": _sep_flip, "label": "Voltear", "items": flip_items})

	# Grupo: Orden Z
	var order_items := [
		["res://icon/UI/page-up.svg", "Traer al frente (Ctrl+Shift+])", "bring_to_front", false],
		["res://icon/UI/nav-arrow-up.svg", "Avanzar (Ctrl+])", "bring_forward", false],
		["res://icon/UI/nav-arrow-down.svg", "Retroceder (Ctrl+[)", "send_backward", false],
		["res://icon/UI/page-down.svg", "Enviar al fondo (Ctrl+Shift+[)", "send_to_back", false],
	]
	_grp_order = _make_group("GroupOrder", order_items, bsz, ic_px)
	_group_defs.append({"box": _grp_order, "sep": null, "label": "Orden", "items": order_items})

	# Botón de desbordamiento (⋯) para pantallas pequeñas (10–12"): solo aparece
	# cuando uno o más grupos contextuales se pliegan por falta de ancho.
	_btn_overflow = MenuButton.new()
	_btn_overflow.name = "BtnOverflow"
	_btn_overflow.text = "⋯"
	_btn_overflow.tooltip_text = tr("Más acciones")
	_btn_overflow.focus_mode = Control.FOCUS_NONE
	_btn_overflow.flat = false
	_btn_overflow.custom_minimum_size = bsz
	_btn_overflow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_btn_overflow.add_theme_font_size_override("font_size", 14)
	ProUIStyle.style_toggle(_btn_overflow, false)
	_btn_overflow.visible = false
	_btn_overflow.about_to_popup.connect(_populate_overflow_menu)
	_btn_overflow.get_popup().id_pressed.connect(_on_overflow_id_pressed)
	_row.add_child(_btn_overflow)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(spacer)

	_lbl_selection = ProUIStyle.label("", true, ProUIStyle.FONT_SIZE_SMALL)
	_row.add_child(_lbl_selection)
	_sep_selection = ProUIStyle.vsep()
	_row.add_child(_sep_selection)

	# Patrones, Vista previa y FxActionIcons: MISMO tamaño equilibrado que el resto de la barra.
	var btn_pat := _bar_icon_btn("res://icon/UI/pattern.svg", tr("Patrones"), bsz, ic_px)
	btn_pat.name = "BtnPatterns"
	btn_pat.pressed.connect(func() -> void:
		var pro := get_tree().root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))
		if not pro.is_empty():
			# seleccionar (no alternar: pulsar la pestaña activa la plegaría)
			pro[0]._select_tab_b((pro[0].TAB_TITLES["b"] as Array).find("Patrones")))
	_row.add_child(btn_pat)

	for spec in [
		["Panel_PREVIEW", "res://icon/UI/eye.svg", "Vista previa", "BtnPreview"],
	]:
		var fb := _bar_icon_btn(String(spec[1]), tr(String(spec[2])), bsz, ic_px)
		fb.name = String(spec[3])
		var pname := String(spec[0])
		fb.pressed.connect(func() -> void:
			var ge := get_node_or_null("/root/GlobalEvents")
			if ge and ge.has_signal("request_floating_panel"):
				ge.emit_safe("request_floating_panel", pname))
		_row.add_child(fb)

	# Shader · Script · Vectorizar · Complementos, junto a Exportar (UX-13).
	var fx_icons := FxActionIcons.create(func(icon_path: String, tip: String) -> Button:
		return _bar_icon_btn(icon_path, tip, bsz, ic_px), bsz)
	fx_icons.add_theme_constant_override("separation", 2)
	_row.add_child(fx_icons)

	# «Exportar» con texto, plano estilo Affinity (misma altura que los botones vecinos)
	var btn_export := Button.new()
	btn_export.text = tr("Exportar")
	btn_export.tooltip_text = tr("Exportar diseño (SVG, PNG, JPG, PDF)")
	btn_export.focus_mode = Control.FOCUS_NONE
	btn_export.custom_minimum_size = Vector2(56, bsz.y)
	btn_export.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_export.add_theme_stylebox_override("normal", ProUIStyle.flat(ProUIStyle.col("SURFACE_RAISED"), 4, ProUIStyle.col("BORDER_STRONG"), 9, 1))
	btn_export.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 4, ProUIStyle.col("ACCENT"), 9, 1))
	btn_export.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 4, ProUIStyle.col("ACCENT"), 9, 1))
	btn_export.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn_export.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT"))
	btn_export.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	btn_export.name = "BtnExport"
	btn_export.pressed.connect(func() -> void:
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_signal("request_export_dialog"):
			ge.emit_safe("request_export_dialog"))
	_row.add_child(btn_export)
	_row.add_child(ProUIStyle.vsep())

	# Lateral flotante (UX-14): sacarlo a su ventana y volver a acoplarlo.
	var btn_float := _bar_icon_btn("res://icon/UI/app-window.svg", tr("Inspector flotante (ventana propia)"), bsz, ic_px)
	btn_float.name = "BtnFloatInspector"
	btn_float.toggle_mode = true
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

	var btn_settings := _bar_icon_btn("res://icon/UI/settings.svg", tr("Configuración"), bsz, ic_px)
	btn_settings.name = "BtnSettings"
	btn_settings.pressed.connect(func():
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_signal("request_settings_dialog"):
			ge.emit_safe("request_settings_dialog"))
	_row.add_child(btn_settings)

	if not is_instance_valid(_mode_selector):
		_mode_selector = UIModeSelector.new()
		_mode_selector.compact = true
	_mode_selector.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(_mode_selector)

	var ic := get_node_or_null("/root/InspectorCore")
	var count: int = ic.selection().size() if ic and ic.has_method("selection") else 0
	_on_selection_size_changed(count)
	var hm := get_node_or_null("/root/HistoryManager")
	_update_history(hm.can_undo() if hm else false, hm.can_redo() if hm else false)
	_update_responsive.call_deferred()

func _make_group(gname: String, items: Array, bsz: Vector2, ic_px: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.name = gname
	box.add_theme_constant_override("separation", 2)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for it in items:
		var b := _action(box, "", String(it[0]), String(it[1]), String(it[2]), bsz, ic_px)
		if bool(it[3]):
			_multi_buttons.append(b)
		else:
			_selection_buttons.append(b)
	_row.add_child(box)
	return box

func _bar_icon_btn(icon_path: String, tip: String, bsz: Vector2, ic_px: int) -> Button:
	var b := ProUIStyle.action_button("", icon_path, tip)
	b.set_meta("pro_icon_size", ic_px)
	b.custom_minimum_size = bsz
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ProUIStyle.style_toggle(b, false)
	return b

func _bar_style() -> StyleBoxFlat:
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 0, Color(0, 0, 0, 0), 6, 3)
	sb.border_color = ProUIStyle.col("BORDER")
	sb.border_width_bottom = 1
	return sb

func _action(parent: Control, text: String, icon_path: String, tooltip: String, action_id: String, bsz: Vector2, ic_px: int) -> Button:
	var b := ProUIStyle.action_button(text, icon_path, tr(tooltip))
	b.set_meta("pro_icon_size", ic_px)
	b.custom_minimum_size = bsz
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if icon_path != "":
		ProUIStyle.style_toggle(b, false)
	b.set_meta("action_id", action_id)
	b.pressed.connect(func(): ContextMenuActions.execute(action_id, self))
	parent.add_child(b)
	return b

## Ajusta la visibilidad de elementos secundarios al ancho disponible (10–12").
func _update_responsive() -> void:
	if not is_instance_valid(_row) or not is_inside_tree():
		return
	var vp_w := get_viewport_rect().size.x
	var avail := vp_w - 12.0
	if avail <= 60.0:
		return

	# Empezar con todo visible y plegar progresivamente lo menos prioritario
	# hasta que el ancho mínimo quepa sin recortar los botones de la derecha.
	if is_instance_valid(_lbl_selection):
		_lbl_selection.visible = true
	if is_instance_valid(_sep_selection):
		_sep_selection.visible = true
	if is_instance_valid(_brand) and is_instance_valid(_brand.name_label):
		_brand.name_label.visible = true
	for gd in _group_defs:
		if is_instance_valid(gd["box"]):
			gd["box"].visible = true
		if is_instance_valid(gd["sep"]):
			gd["sep"].visible = true
	if is_instance_valid(_btn_overflow):
		_btn_overflow.visible = false

	# 1) Ocultar contador de selección ("Sin selección")
	if _row.get_combined_minimum_size().x > avail:
		if is_instance_valid(_lbl_selection):
			_lbl_selection.visible = false
		if is_instance_valid(_sep_selection):
			_sep_selection.visible = false

	# 2) Ocultar texto "Vectopen" dejando el logo clicable
	if _row.get_combined_minimum_size().x > avail:
		if is_instance_valid(_brand) and is_instance_valid(_brand.name_label):
			_brand.name_label.visible = false

	# 3) Plegar grupos contextuales (Orden → Voltear → Booleanas → Alinear) en «⋯»
	var any_collapsed := false
	for i in range(_group_defs.size() - 1, -1, -1):
		if _row.get_combined_minimum_size().x <= avail:
			break
		var gd: Dictionary = _group_defs[i]
		if is_instance_valid(gd["box"]):
			gd["box"].visible = false
		if is_instance_valid(gd["sep"]):
			gd["sep"].visible = false
		any_collapsed = true
		if is_instance_valid(_btn_overflow):
			_btn_overflow.visible = true

	if is_instance_valid(_btn_overflow):
		_btn_overflow.visible = any_collapsed

func _populate_overflow_menu() -> void:
	if not is_instance_valid(_btn_overflow):
		return
	var pop := _btn_overflow.get_popup()
	pop.clear()
	ProUIStyle.style_popup(pop)
	_overflow_actions.clear()
	var idx := 0
	var ic_px := ProUIStyle.icon_size()
	for gd in _group_defs:
		var box: Control = gd["box"]
		if not is_instance_valid(box) or box.visible:
			continue
		pop.add_separator(tr(String(gd["label"])))
		for it in gd["items"]:
			var need_multi := bool(it[3])
			var enabled := _selection_count >= (2 if need_multi else 1)
			var col := ProUIStyle.col("ICON_PRIMARY") if enabled else ProUIStyle.col("TEXT_DISABLED")
			var tex := ProUIStyle.icon(String(it[0]), col, ic_px)
			pop.add_icon_item(tex, tr(String(it[1])), idx)
			pop.set_item_disabled(pop.get_item_index(idx), not enabled)
			_overflow_actions.append({"id": String(it[2])})
			idx += 1

func _on_overflow_id_pressed(id: int) -> void:
	if id >= 0 and id < _overflow_actions.size():
		ContextMenuActions.execute(String(_overflow_actions[id]["id"]), self)

func _on_selection_size_changed(count: int) -> void:
	_selection_count = count
	for b in _selection_buttons:
		_set_enabled(b, count >= 1)
	for b in _multi_buttons:
		_set_enabled(b, count >= 2)
	if is_instance_valid(_lbl_selection):
		match count:
			0: _lbl_selection.text = tr("Sin selección")
			1: _lbl_selection.text = tr("1 objeto")
			_: _lbl_selection.text = tr("%d objetos") % count
	_update_responsive.call_deferred()

func _update_history(can_undo: bool, can_redo: bool) -> void:
	_set_enabled(_btn_undo, can_undo)
	_set_enabled(_btn_redo, can_redo)

func _set_enabled(b: Button, on: bool) -> void:
	if not is_instance_valid(b):
		return
	b.disabled = not on
	b.modulate.a = 1.0 if on else 0.35

# ── Popover de Alineación estilo Affinity ────────────────────────────────────
func _ensure_align_popover() -> void:
	if is_instance_valid(_align_popover):
		return
	_align_popover = PanelContainer.new()
	_align_popover.name = "ProAlignPopover"
	_align_popover.top_level = true
	_align_popover.visible = false
	_align_popover.z_index = 250
	_align_popover.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_align_popover.custom_minimum_size = Vector2(268, 0)
	_align_popover.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_align_popover.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 6, ProUIStyle.col("BORDER_STRONG"), 10, 8)
	sb.shadow_color = Color(0, 0, 0, 0.35 if ProUIStyle.is_dark() else 0.14)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	_align_popover.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(248, 0)
	vb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_align_popover.add_child(vb)
	var hdr := HBoxContainer.new()
	var title := ProUIStyle.label(tr("Alinear y distribuir"), false, ProUIStyle.FONT_SIZE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var btn_x := ProUIStyle.action_button("✕", "", tr("Cerrar"))
	btn_x.pressed.connect(func() -> void: _align_popover.visible = false)
	hdr.add_child(btn_x)
	vb.add_child(hdr)
	vb.add_child(ProUIStyle.hline())
	var ap := AlignPanel.new()
	ap.name = "AlignPanel"
	ap.custom_minimum_size = Vector2(248, 0)
	ap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	vb.add_child(ap)
	var hint := ap.find_child("AlignHint", true, false) as Control
	if hint:
		hint.custom_minimum_size = Vector2(248, 0)
	add_child(_align_popover)

func _toggle_align_popover() -> void:
	_ensure_align_popover()
	if not is_instance_valid(_align_popover):
		return
	if _align_popover.visible:
		_align_popover.visible = false
		return
	_align_popover.visible = true
	_align_popover.size = Vector2(268.0, 0.0)
	_align_popover.reset_size()
	(func() -> void:
		if is_instance_valid(_align_popover) and _align_popover.visible:
			_align_popover.size = Vector2(268.0, 0.0)
			_align_popover.reset_size()).call_deferred()
	var pw := maxf(_align_popover.size.x, 268.0)
	var ph := _align_popover.size.y
	var vp := get_viewport_rect().size
	var px := clampf(_btn_align_pop.global_position.x, 8.0, maxf(8.0, vp.x - pw - 8.0))
	var py := clampf(_btn_align_pop.global_position.y + _btn_align_pop.size.y + 4.0, 34.0, maxf(34.0, vp.y - ph - 8.0))
	_align_popover.global_position = Vector2(px, py)

func _input(event: InputEvent) -> void:
	if not (is_instance_valid(_align_popover) and _align_popover.is_visible_in_tree()):
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_align_popover.visible = false
		if get_viewport():
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		var mp := get_global_mouse_position()
		for c in [_align_popover, _btn_align_pop]:
			if is_instance_valid(c) and ProUIStyle.hit_deep(c, mp):
				return
		_align_popover.visible = false

## Buttons bound to an action id, for tests and tooling.
func get_action_button(action_id: String) -> Button:
	if not is_instance_valid(_row):
		return null
	for c in _row.find_children("*", "Button", true, false):
		if c is Button and String(c.get_meta("action_id", "")) == action_id:
			return c
	return null
