# =============================================================================
# VECTOPEN — PANEL DE CONFIGURACIÓN BÉZIER Y EDICIÓN DE NODOS
# RUTA: res://script_gdscript/ui/panel_bezier.gd
# Proporciona herramientas de manipulación de nodos estilo Affinity e Illustrator
# (Eliminar, Unir/Cerrar, Romper, Cúspide, Suave, Simétrico, Recto y Tamaño de Tiradores)
# =============================================================================
extends PanelContainer
const _PanelToolButtons = preload("res://script_gdscript/ui/components/panel_tool_buttons.gd")

signal closed

# Referencias UI
var _header_title: Label
@warning_ignore("unused_private_class_variable")
var _btn_close: Button
var _status_label: Label

var _btn_delete: Button
var _btn_join: Button
var _btn_split: Button
var _btn_join_line: Button
var _btn_close_path: Button
var _btn_simplify: Button
var _hint: Label
var _hint_t := 0.0
var _last_hint_key := ""

var _btn_mode_sharp: Button
var _btn_mode_smooth: Button
var _btn_mode_symmetric: Button
var _btn_mode_retract: Button

var _btn_handle_small: Button
var _btn_handle_medium: Button
var _btn_handle_large: Button

var _chk_all_handles: CheckBox
var _chk_closed: CheckBox
var _spin_stroke_width: NumericField
var _lbl_width: Label

## Estilo común con el resto (colores del tema, como Capas) — UX-07.
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
var _cards: Array[PanelContainer] = []
var _card_titles: Array[Label] = []
var _actions: Array[Button] = []

var _syncing: bool = false

func _ready() -> void:
	custom_minimum_size = Vector2(310, 0)
	ToolPanelDock.normalize_fonts(self)
	_build_ui()
	_connect_events()
	_connect_theme()
	_apply_theme()
	_sync_from_selection()

# ── Conexión con Eventos y Tema ───────────────────────────────────────────────

func _connect_theme() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	if tm:
		if tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
			if tm.has_method("connect_lazy"):
				if not has_meta("_lazy_theme"):
					set_meta("_lazy_theme", true)
					tm.connect_lazy(self, _on_theme_changed.bind(""))   # oculto: se re-estila al mostrarse
			else:
				tm.theme_changed.connect(_on_theme_changed)
		if tm.has_signal("color_slot_changed") and not tm.color_slot_changed.is_connected(_on_color_slot_changed):
			tm.color_slot_changed.connect(_on_color_slot_changed)

func _on_theme_changed(_mode: String) -> void:
	_apply_theme()

func _on_color_slot_changed(_slot: String, _color: Color) -> void:
	_apply_theme()

func _connect_events() -> void:
	var sm = get_node_or_null("/root/SelectionManager")
	if sm and sm.has_signal("selection_changed") and not sm.selection_changed.is_connected(_on_selection_changed):
		sm.selection_changed.connect(_on_selection_changed)

	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed") and not ic.changed.is_connected(_on_inspector_changed):
		ic.changed.connect(_on_inspector_changed)

	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_bezier_panel") and not ge.request_bezier_panel.is_connected(_on_request_bezier_panel):
		ge.request_bezier_panel.connect(_on_request_bezier_panel)

func _on_request_bezier_panel() -> void:
	var ge := get_node_or_null("/root/GlobalEvents")
	if is_instance_valid(ge) and ge.has_signal("request_tool_panel"):
		ge.emit_safe("request_tool_panel", "bezier")
	# Si nadie lo acopló (panel suelto, sin gestor de paneles), mostrarse
	# igualmente: antes el pedido no hacía nada (revisión 2026-12-11).
	if not visible:
		visible = true
		move_to_front()
	_sync_from_selection()

func _on_selection_changed(_sel: Array) -> void:
	_sync_from_selection()

func _on_inspector_changed(_props: Dictionary) -> void:
	_sync_from_selection()

# ── Construcción de la Interfaz Gráfica ─────────────────────────────────────────

func _build_ui() -> void:
	for child in get_children():
		child.queue_free()

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(root_vbox)

	# 1. Cabecera (Header)
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vbox.add_child(header)

	_header_title = Label.new()
	_header_title.text = "Bézier y nodos"
	_header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_title.add_theme_font_size_override("font_size", 13)
	header.add_child(_header_title)

	# Sin botón ✕: ocultaba el panel y no había forma de volver a abrirlo
	# (se muestra solo con su herramienta).

	# Subtítulo informativo
	_status_label = Label.new()
	_status_label.text = "Selecciona un trazo o nodo"
	_status_label.add_theme_font_size_override("font_size", 10)
	root_vbox.add_child(_status_label)

	# 2. Tarjeta: Acciones de nodos (rejilla 2×3 con iconos + qué hará cada una)
	var actions_card := _create_card(tr("Acciones de nodos"))
	root_vbox.add_child(actions_card)
	var actions_box := actions_card.get_child(0) as VBoxContainer
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	actions_box.add_child(grid)
	const IC := "res://icon/UI/nodes/"
	_btn_delete = _create_action_button(tr("Eliminar"), tr("Borra los nodos seleccionados y ajusta los vecinos para que la curva conserve su forma (Supr). Ctrl+Supr: borrar sin ajustar."), IC + "node_delete.svg")
	_btn_delete.name = "NodeDelete"
	_btn_delete.pressed.connect(_on_btn_delete_pressed)
	grid.add_child(_btn_delete)
	_btn_simplify = _create_action_button(tr("Simplificar"), tr("Quita los nodos que sobran sin cambiar la forma del trazado."), IC + "node_simplify.svg")
	_btn_simplify.name = "NodeSimplify"
	_btn_simplify.pressed.connect(_on_btn_simplify_pressed)
	grid.add_child(_btn_simplify)
	_btn_join = _create_action_button(tr("Unir"), tr("Une dos extremos en un solo nodo (cierra el trazado o lo junta con el extremo libre más cercano de otro trazado), o junta dos nodos vecinos (Mayús+J). Para elegir con qué nodo de OTRO elemento (trazado o figura) se une: Mayús+clic en ese nodo."), IC + "node_join.svg")
	_btn_join.name = "NodeJoin"
	_btn_join.pressed.connect(_on_btn_join_pressed)
	grid.add_child(_btn_join)
	_btn_join_line = _create_action_button(tr("Unir con línea"), tr("Conecta los dos extremos con un tramo recto nuevo (Alt+J)."), IC + "node_join_line.svg")
	_btn_join_line.name = "NodeJoinLine"
	_btn_join_line.pressed.connect(_on_btn_join_line_pressed)
	grid.add_child(_btn_join_line)
	_btn_split = _create_action_button(tr("Dividir"), tr("Rompe el trazado en los nodos seleccionados; cada trozo conserva el estilo (Mayús+B)."), IC + "node_split.svg")
	_btn_split.name = "NodeSplit"
	_btn_split.pressed.connect(_on_btn_split_pressed)
	grid.add_child(_btn_split)
	_btn_close_path = _create_action_button(tr("Cerrar / abrir"), tr("Cierra el trazado (relleno) o lo abre."), IC + "node_close.svg")
	_btn_close_path.name = "NodeClose"
	_btn_close_path.pressed.connect(_on_btn_close_pressed)
	grid.add_child(_btn_close_path)
	_hint = Label.new()
	_hint.name = "NodeHint"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 10)
	_hint.custom_minimum_size = Vector2(0, 28)
	actions_box.add_child(_hint)

	# 2 b. Tarjeta: Cortar trazados (antes, botones sueltos en la barra)
	var cut_card := _create_card(tr("Cortar trazados"))
	cut_card.name = "CutCard"
	root_vbox.add_child(cut_card)
	(cut_card.get_child(0) as VBoxContainer).add_child(_PanelToolButtons.row([
		["knife", "tool_knife", "Cuchillo", "Cuchillo: arrastra una línea para partir las figuras que cruza"],
		["scissors", "tool_scissors", "Tijeras", "Tijeras: clic en un contorno para cortarlo en ese punto"]]))

	# 3. Tarjeta: Conversión de Nodos (Affinity / Illustrator)
	var modes_card := _create_card("Tipo de nodo")
	root_vbox.add_child(modes_card)
	var modes_box := modes_card.get_child(0) as VBoxContainer

	var modes_grid := GridContainer.new()
	modes_grid.columns = 2
	modes_grid.add_theme_constant_override("h_separation", 6)
	modes_grid.add_theme_constant_override("v_separation", 6)
	modes_box.add_child(modes_grid)

	_btn_mode_sharp = _create_action_button("Cúspide", "Tiradores independientes en ángulo (esquinas pronunciadas)", IC + "node_cusp.svg")
	_btn_mode_sharp.pressed.connect(func(): _apply_node_mode("sharp"))
	modes_grid.add_child(_btn_mode_sharp)

	_btn_mode_smooth = _create_action_button("Suave", "Tiradores opuestos alineados en tangente continua", IC + "node_smooth.svg")
	_btn_mode_smooth.pressed.connect(func(): _apply_node_mode("smooth"))
	modes_grid.add_child(_btn_mode_smooth)

	_btn_mode_symmetric = _create_action_button("Simétrico", "Tiradores alineados con igual longitud y curvatura uniforme", IC + "node_symmetric.svg")
	_btn_mode_symmetric.pressed.connect(func(): _apply_node_mode("symmetric"))
	modes_grid.add_child(_btn_mode_symmetric)

	_btn_mode_retract = _create_action_button("Recto", "Retira todos los tiradores, dejando un vértice recto", IC + "node_retract.svg")
	_btn_mode_retract.pressed.connect(func(): _apply_node_mode("retract"))
	modes_grid.add_child(_btn_mode_retract)

	# 4. Tarjeta: Ajustes de Tiradores y Visualización
	var handles_card := _create_card("Tiradores")
	root_vbox.add_child(handles_card)
	var handles_box := handles_card.get_child(0) as VBoxContainer

	var handles_row := HBoxContainer.new()
	handles_row.add_theme_constant_override("separation", 6)
	handles_box.add_child(handles_row)

	_btn_handle_small = _create_toggle_button("Pequeño", true)
	_btn_handle_small.pressed.connect(func(): _set_handle_size("small"))
	handles_row.add_child(_btn_handle_small)

	_btn_handle_medium = _create_toggle_button("Medio", false)
	_btn_handle_medium.pressed.connect(func(): _set_handle_size("medium"))
	handles_row.add_child(_btn_handle_medium)

	_btn_handle_large = _create_toggle_button("Grande", false)
	_btn_handle_large.pressed.connect(func(): _set_handle_size("large"))
	handles_row.add_child(_btn_handle_large)

	_chk_all_handles = CheckBox.new()
	_chk_all_handles.text = "Mostrar tiradores siempre"
	_chk_all_handles.button_pressed = true
	_chk_all_handles.focus_mode = Control.FOCUS_NONE
	_chk_all_handles.toggled.connect(_on_all_handles_toggled)
	handles_box.add_child(_chk_all_handles)

	# 5. Tarjeta: Propiedades Rápidas del Trazo
	var stroke_card := _create_card("Trazo")
	root_vbox.add_child(stroke_card)
	var stroke_box := stroke_card.get_child(0) as VBoxContainer

	var closed_row := HBoxContainer.new()
	stroke_box.add_child(closed_row)

	_chk_closed = CheckBox.new()
	_chk_closed.text = "Cerrado (con relleno)"
	_chk_closed.focus_mode = Control.FOCUS_NONE
	_chk_closed.toggled.connect(_on_closed_toggled)
	closed_row.add_child(_chk_closed)

	var stroke_w_row := HBoxContainer.new()
	stroke_box.add_child(stroke_w_row)

	_lbl_width = Label.new()
	_lbl_width.text = "Grosor"
	_lbl_width.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stroke_w_row.add_child(_lbl_width)

	# Campo numérico común (arrastrar con el lápiz, escribir, Intro).
	_spin_stroke_width = NumericField.new("", " px", 0.0, 100.0, 0.5)
	_spin_stroke_width.adaptive_step = true   # antes no bajaba de 0,5
	_spin_stroke_width.value = 2.0
	_spin_stroke_width.custom_minimum_size = Vector2(90, 24)
	_spin_stroke_width.value_changed.connect(_on_stroke_width_changed)
	stroke_w_row.add_child(_spin_stroke_width)

# ── Helpers de Creación de Widgets ────────────────────────────────────────────

## Grupo con cabecera (estilo del tema: superficie + borde fino).
func _create_card(title: String) -> PanelContainer:
	var pc := PanelContainer.new()
	_cards.append(pc)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	pc.add_child(vb)

	var lbl := Label.new()
	lbl.text = title
	vb.add_child(lbl)
	_card_titles.append(lbl)

	return pc

func _create_action_button(text: String, tooltip: String, icon_path: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.custom_minimum_size = Vector2(0, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	if icon_path != "":
		b.set_meta("tps_icon", icon_path)
	_actions.append(b)
	return b

func _create_toggle_button(text: String, is_active: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_pressed = is_active
	b.custom_minimum_size = Vector2(0, 24)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	return b

# ── Lógica de Operaciones de Nodos y Trazo ─────────────────────────────────────

func _get_active_path() -> Path2D:
	var sm = get_node_or_null("/root/SelectionManager")
	if is_instance_valid(sm) and sm.has_method("get_selected"):
		for item in sm.get_selected():
			if item is Path2D and is_instance_valid(item.curve):
				return item

	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas) and "current_tool" in canvas:
		var ct = canvas.current_tool
		if is_instance_valid(ct):
			if "edit_path" in ct and is_instance_valid(ct.edit_path):
				return ct.edit_path
			if "_last_path" in ct and is_instance_valid(ct._last_path):
				return ct._last_path
			if "current_path" in ct and is_instance_valid(ct.current_path):
				return ct.current_path

	return null

func _get_node_tool() -> NodeSelectionTool:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas) and "current_tool" in canvas:
		if canvas.current_tool is NodeSelectionTool:
			return canvas.current_tool
	return null

func _sync_from_selection() -> void:
	if _syncing:
		return
	_syncing = true

	var path := _get_active_path()
	var node_tool := _get_node_tool()

	if is_instance_valid(path) and is_instance_valid(path.curve):
		var n_pts = path.curve.point_count
		var n_sel = node_tool.selected_nodes.size() if is_instance_valid(node_tool) else 0
		_status_label.text = tr("%s: %d puntos (%d seleccionados)") % [path.name, n_pts, n_sel]

		if "closed" in path:
			_chk_closed.button_pressed = path.closed
		if "stroke_width" in path:
			_spin_stroke_width.value = path.stroke_width
	else:
		_status_label.text = "Ningún trazo Bézier seleccionado"

	_syncing = false

func _on_btn_delete_pressed() -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.delete_selected_nodes()
		_sync_from_selection()
		return

	# Fallback si estamos en beziertool
	var path := _get_active_path()
	if is_instance_valid(path) and is_instance_valid(path.curve) and path.curve.point_count > 0:
		path.curve.remove_point(path.curve.point_count - 1)
		path.queue_redraw()
		var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
		if canvas: canvas.queue_redraw()
		_sync_from_selection()

func _on_btn_join_pressed() -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.join_selected("merge")
		_sync_from_selection()

func _on_btn_join_line_pressed() -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.join_selected("line")
		_sync_from_selection()

func _on_btn_close_pressed() -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.join_or_close_path()
		_sync_from_selection()
		return
	var path := _get_active_path()
	if is_instance_valid(path) and "closed" in path:
		path.closed = not path.closed
		path.queue_redraw()
		_sync_from_selection()

func _on_btn_split_pressed() -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.split_curve_at_selected()
		_sync_from_selection()

func _on_btn_simplify_pressed() -> void:
	var path := _get_active_path()
	var pm := get_node_or_null("/root/PluginManager")
	if not is_instance_valid(path) or pm == null or pm.api == null:
		return
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.selected_nodes.clear()
	var removed: int = pm.api.simplify_path([path], 1.0)
	var un := get_node_or_null("/root/UserNotices")
	if un and un.has_method("show_notice"):
		un.show_notice("info", tr("Simplificado: %d nodos menos.") % removed if removed > 0 else tr("Este trazado ya no tiene nodos de sobra."))
	_sync_from_selection()

## Activa los botones según la selección y explica qué hará cada uno.
func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_hint_t -= delta
	if _hint_t > 0.0:
		return
	_hint_t = 0.15
	_refresh_actions()

func _refresh_actions() -> void:
	if not is_instance_valid(_hint):
		return
	var nt := _get_node_tool()
	var path := _get_active_path()
	var has_path := is_instance_valid(path) and path.curve != null
	var n_sel: int = nt.selected_nodes.size() if is_instance_valid(nt) else 0
	var jk: String = nt.join_kind() if is_instance_valid(nt) else ""
	var key := "%s|%d|%s|%d" % [has_path, n_sel, jk, path.curve.point_count if has_path else 0]
	if key == _last_hint_key:
		return
	_last_hint_key = key
	_btn_delete.disabled = n_sel == 0
	_btn_join.disabled = jk == ""
	_btn_join_line.disabled = jk == "" or jk == "neighbors"
	_btn_split.disabled = n_sel == 0
	_btn_close_path.disabled = not has_path
	_btn_simplify.disabled = not has_path or path.curve.point_count < 3
	var txt := ""
	if not has_path:
		txt = tr("Haz doble clic en un trazado para editar sus nodos.")
	elif n_sel == 0:
		txt = tr("Haz clic en un nodo para seleccionarlo (Mayús: varios). Doble clic en la línea: añadir nodo.")
	else:
		match jk:
			"close":
				txt = tr("Los dos extremos: «Unir» los funde en un nodo y cierra; «Unir con línea» los conecta con un tramo recto.")
			"other":
				txt = tr("Extremo: «Unir» lo junta con el extremo libre más cercano de otro trazado; «Unir con línea» los conecta con un tramo recto.")
			"neighbors":
				txt = tr("Dos nodos vecinos: «Unir» los convierte en uno. «Eliminar» conserva la forma.")
			_:
				txt = tr("%d nodos: «Eliminar» conserva la forma; «Dividir» rompe el trazado en ellos.") % n_sel
	_hint.text = txt

func _apply_node_mode(mode: String) -> void:
	var node_tool := _get_node_tool()
	if is_instance_valid(node_tool):
		node_tool.set_selected_nodes_mode(mode)
		_sync_from_selection()
		return

	# Si la herramienta de nodos no está activa, activarla y aplicar
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
		canvas.switch_tool("nodeselection")
		var nt := _get_node_tool()
		if is_instance_valid(nt):
			nt.set_selected_nodes_mode(mode)
			_sync_from_selection()

func _set_handle_size(size_name: String) -> void:
	_btn_handle_small.button_pressed = (size_name == "small")
	_btn_handle_medium.button_pressed = (size_name == "medium")
	_btn_handle_large.button_pressed = (size_name == "large")
	_style_handle_toggles()

	var r: float = 3.2
	match size_name:
		"small": r = 3.0
		"medium": r = 4.5
		"large": r = 6.0

	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas):
		canvas.set_meta("bezier_handle_radius", r)
		canvas.queue_redraw()

func _on_all_handles_toggled(pressed: bool) -> void:
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if is_instance_valid(canvas):
		canvas.set_meta("bezier_show_all_handles", pressed)
		canvas.queue_redraw()

func _on_closed_toggled(pressed: bool) -> void:
	if _syncing: return
	var path := _get_active_path()
	if is_instance_valid(path):
		if "closed" in path:
			path.closed = pressed
		path.queue_redraw()
		var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
		if canvas: canvas.queue_redraw()

func _on_stroke_width_changed(val: float) -> void:
	if _syncing: return
	var path := _get_active_path()
	if is_instance_valid(path):
		if "stroke_width" in path:
			path.stroke_width = val
		path.queue_redraw()
		var canvas = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
		if canvas: canvas.queue_redraw()

# ── Aplicación de Tema ────────────────────────────────────────────────────────
## Todo con los colores del tema actual (UX-07): antes el fondo y los textos
## eran fijos y las tarjetas, gris al 8 % en claro y en oscuro.
func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_header_title)
	TPS.style_muted(_status_label)
	if is_instance_valid(_hint):
		TPS.style_muted(_hint)
	for c in _cards:
		TPS.style_card(c)
	for l in _card_titles:
		TPS.style_section_label(l)
	for b in _actions:
		TPS.style_action(b)
	TPS.style_text(_lbl_width)
	_style_handle_toggles()

func _style_handle_toggles() -> void:
	for b in [_btn_handle_small, _btn_handle_medium, _btn_handle_large]:
		TPS.style_toggle(b, is_instance_valid(b) and b.button_pressed)
