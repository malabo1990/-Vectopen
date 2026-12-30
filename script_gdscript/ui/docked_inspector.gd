# =============================================================================
# VECTOPEN — INSPECTOR LATERAL DOCKEADO (DOCKED INSPECTOR)
# RUTA: res://script_gdscript/ui/docked_inspector.gd
# Modos: Modern Panel (Figma UI3 / Apple Style) | Professional Panel (Affinity)
# Conectado a InspectorCore como fuente unica de verdad para la seleccion y Undo
# =============================================================================
class_name DockedInspector
extends PanelContainer

signal closed()

const VectorBooleanScript = preload("res://script_gdscript/shapes/VectorBoolean.gd")


# ── Botón Swatch personalizado con previsualización para Modern UI ──
class ColorSwatchButton extends Button:
	signal color_changed(new_color: Color)
	var color: Color = Color.WHITE:
		set(val):
			color = val
			queue_redraw()

	func _init(initial_color: Color = Color.WHITE) -> void:
		color = initial_color
		custom_minimum_size = Vector2(24, 24)
		focus_mode = Control.FOCUS_NONE
		flat = true

	func _draw() -> void:
		var r := Rect2(Vector2(2, 2), size - Vector2(4, 4))
		if color.a < 1.0:
			draw_rect(r, Color(0.85, 0.85, 0.87, 1.0), true)
		draw_rect(r, color, true)
		draw_rect(r, Color(0, 0, 0, 0.2), false, 1.0)

# ── Popover de Color (Panel completo de Smart UI) ──
var _color_popover: PanelContainer
var _color_popover_header_title: Label
var _pickr_instance: GestorColor
var _active_color_target: String = ""

# ── Nodos de cabecera ──
var lbl_title: Label
var _name_edit: LineEdit = null

func _set_title(t: String, editable: bool) -> void:
	lbl_title.text = t
	if is_instance_valid(_name_edit):
		if not _name_edit.has_focus():
			_name_edit.text = t
		_name_edit.visible = editable
		lbl_title.visible = not editable

func _commit_name() -> void:
	if not is_instance_valid(_name_edit) or not _name_edit.visible:
		return
	var t := _name_edit.text.strip_edges()
	if t == "" or t == lbl_title.text:
		_name_edit.text = lbl_title.text
		return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("name", t)
		lbl_title.text = t
var lbl_selection: Label
var mode_selector: Control

# ── Contenedor de contenido con Scroll ──
var scroll_container: ScrollContainer
var content_container: VBoxContainer

# ── Sección Lienzo / Página (cuando no hay selección) ──
var sec_canvas: VBoxContainer
var picker_canvas_bg: Button
var lbl_canvas_hex: Label
var lbl_canvas_size: Label

# ── Sección Alineación (Barra segmentada de 8 botones) ──
var sec_align: VBoxContainer
var align_container: HBoxContainer
var _boolean_header: Control = null
var _boolean_bar_panel: PanelContainer
var boolean_container: VBoxContainer


# ── Sección Transformación (Cuadrícula compacta de 2 columnas) ──
var transform_panel: TransformPanel

# ── Sección Apariencia (Opacidad y visibilidad) ──
var sec_appearance: VBoxContainer
var spin_opacity: NumericField
var btn_toggle_visibility: Button
var _current_item_visible: bool = true

# ── Sección Tipografía (Texto contextual) ──
var sec_typography: VBoxContainer
var opt_font_family: OptionButton
var spin_font_size: NumericField
var opt_font_weight: OptionButton
var spin_font_line_spacing: NumericField
var spin_font_letter_spacing: NumericField
var spin_font_columns: NumericField
var spin_font_column_gap: NumericField
var row_font_columns: HBoxContainer
var btn_align_left: Button
var btn_align_center: Button
var btn_align_right: Button

# ── Sección Relleno (Fill) ──
var sec_fill: VBoxContainer
var picker_fill: Button
var lbl_fill_hex: Label

# ── Sección Trazo (Stroke) ──
var sec_stroke: VBoxContainer
var picker_stroke: Button
var spin_stroke_width: NumericField
var opt_stroke_align: OptionButton

# ── Sección Efectos ──
var sec_effects: VBoxContainer
var btn_shadow_toggle: Button
var _has_shadow: bool = false

# ── Sección Exportación ──
var sec_export: VBoxContainer
var opt_export_format: OptionButton
var btn_export_selection: Button

# ── Secciones Paramétricas (Secciones 15, 16, 17) ──
var sec_parametric_circle: VBoxContainer
var opt_circle_mode: OptionButton
var spin_circle_start_angle: NumericField
var spin_circle_end_angle: NumericField
var spin_circle_inner_radius: NumericField

var sec_parametric_star: VBoxContainer
var spin_star_points: NumericField
var spin_star_inner_radius: NumericField
var spin_star_corner_radius: NumericField

var sec_parametric_rect: VBoxContainer
var spin_rect_corner_radius: NumericField

# ── Sección Panel de Herramienta (Modern: polygon/text/Selector/bezier/brush) ──
var sec_tool: ToolPanelDock

# ── Sección Modelo 3D ──
var sec_3d_model: VBoxContainer
var lbl_3d_path: Label
var btn_3d_change_file: Button
var spin_3d_rot_x: NumericField
var spin_3d_rot_y: NumericField
var spin_3d_rot_z: NumericField
var spin_3d_distance: NumericField
var spin_3d_fov: NumericField
var spin_3d_light_energy: NumericField
var opt_3d_preset: OptionButton
var chk_3d_shadows: CheckBox
var spin_3d_ambient: NumericField
var cpb_3d_light_color: ColorPickerButton
var btn_3d_ortho: Button
var btn_3d_reset_view: Button

# ── Estado de sincronización y tema ──
var _syncing: bool = false
var _is_dense: bool = false
var _has_selection: bool = false

# Tokens de color estándar (Figma UI3 neutral)
var _C_BG_INPUT := Color(0.945, 0.945, 0.961, 1.0) # #f1f1f5
var _C_BORDER_INPUT := Color(0.86, 0.86, 0.88, 1.0)
var _C_TEXT := Color(0.12, 0.12, 0.15, 1.0)
var _C_MUTED := Color(0.50, 0.50, 0.55, 1.0)
var _C_ACCENT := Color(0.04, 0.52, 1.0, 1.0)

var _pill_panels: Array[PanelContainer] = []
var _chip_buttons: Array[Button] = []
var _align_bar_panel: PanelContainer = null

func _ready() -> void:
	var tm0 := get_node_or_null("/root/ThemeManager")
	if tm0 and tm0.has_method("adopt"):
		tm0.adopt(self)   # UX-15: tema de Vectopen, no el de Godot por defecto
	_pull_theme_tokens()
	_setup_panel_style()
	_build_ui()
	_connect_inspector_core()
	_update_from_inspector()
	var tm = get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(_on_theme_changed)
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		if ge.has_signal("gradient_stop_selected") and not ge.gradient_stop_selected.is_connected(_on_external_gradient_active):
			ge.gradient_stop_selected.connect(_on_external_gradient_active)
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_signal("paint_changed") and not cc.paint_changed.is_connected(_on_colorcore_paint_changed_modern):
		cc.paint_changed.connect(_on_colorcore_paint_changed_modern)
	if cc and cc.has_signal("changed") and not cc.changed.is_connected(_on_colorcore_target_modern):
		cc.changed.connect(_on_colorcore_target_modern)

## UX-15: las etiquetas (cabeceras de sección, «Opacidad»…) se colorean al
## crearse; al cambiar de tema se quedaban con el gris del tema anterior
## (en oscuro, #666666 sobre #202020: 2,8:1). Se pasan a los colores nuevos.
func _remap_label_colors(old_text: Color, old_muted: Color) -> void:
	for n in find_children("*", "Label", true, false):
		var l := n as Label
		if not l.has_theme_color_override("font_color"):
			continue
		var c := l.get_theme_color("font_color")
		if l.has_meta("header_title_key"):
			l.add_theme_color_override("font_color", _C_TEXT)
		elif c.is_equal_approx(old_muted):
			l.add_theme_color_override("font_color", _C_MUTED)
		elif c.is_equal_approx(old_text):
			l.add_theme_color_override("font_color", _C_TEXT)

func _pull_theme_tokens() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	var is_dark := false
	if tm:
		if tm.has_method("is_dark"):
			is_dark = tm.is_dark()
		elif tm.has_method("get_mode"):
			is_dark = tm.get_mode() == "dark"
		elif "current_mode" in tm:
			is_dark = tm.current_mode == "dark"

	if tm and "Slot" in tm:
		var S = tm.Slot
		_C_BG_INPUT = tm.get_color(S.INPUT_BG)
		_C_BORDER_INPUT = tm.get_color(S.INPUT_BORDER)
		_C_TEXT = tm.get_color(S.PANEL_TEXT)
		_C_MUTED = tm.get_color(S.TEXT_SECONDARY)
		_C_ACCENT = tm.get_color(S.ACCENT)
	elif is_dark:
		_C_BG_INPUT = Color(0.173, 0.173, 0.18, 1.0) # #2c2c2e
		_C_BORDER_INPUT = Color(1.0, 1.0, 1.0, 0.12)
		_C_TEXT = Color(0.96, 0.96, 0.97, 1.0)
		_C_MUTED = Color(0.58, 0.58, 0.62, 1.0)
		_C_ACCENT = Color(0.35, 0.50, 0.68, 1.0)
	else:
		_C_BG_INPUT = Color(0.945, 0.945, 0.961, 1.0) # #f1f1f5
		_C_BORDER_INPUT = Color(0.86, 0.86, 0.88, 1.0)
		_C_TEXT = Color(0.12, 0.12, 0.15, 1.0)
		_C_MUTED = Color(0.50, 0.50, 0.55, 1.0)
		_C_ACCENT = Color(0.35, 0.50, 0.68, 1.0)

func _setup_panel_style() -> void:
	custom_minimum_size = Vector2(240, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	z_index = 50

	var tm = get_node_or_null("/root/ThemeManager")
	var bg_col := Color(0.98, 0.98, 0.99, 1.0) if _C_TEXT.v < 0.5 else Color(0.12, 0.12, 0.13, 1.0)
	var border_col := _C_BORDER_INPUT
	if tm and "Slot" in tm:
		bg_col = tm.get_color(tm.Slot.PANEL_BG)
		border_col = tm.get_color(tm.Slot.BORDER)

	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_width_left = 1
	sb.border_color = border_col
	# márgenes como Figma: los laterales los pone cada bloque (cabecera y
	# contenido), así las líneas entre secciones van de borde a borde
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	add_theme_stylebox_override("panel", sb)

func _on_theme_changed(_mode: String = "") -> void:
	var old_text := _C_TEXT
	var old_muted := _C_MUTED
	_pull_theme_tokens()
	_setup_panel_style()
	_remap_label_colors(old_text, old_muted)
	if is_instance_valid(lbl_title):
		lbl_title.add_theme_color_override("font_color", _C_TEXT)
	if is_instance_valid(_name_edit):
		_name_edit.add_theme_color_override("font_color", _C_TEXT)
	for fh in _fold_heads:
		if is_instance_valid(fh):
			fh.add_theme_color_override("font_color", _C_TEXT)
			fh.add_theme_color_override("font_hover_color", _C_TEXT)
	if is_instance_valid(lbl_selection):
		lbl_selection.add_theme_color_override("font_color", _C_MUTED)
	if is_instance_valid(lbl_fill_hex):
		lbl_fill_hex.add_theme_color_override("font_color", _C_TEXT)
	if is_instance_valid(lbl_canvas_hex):
		lbl_canvas_hex.add_theme_color_override("font_color", _C_TEXT)
	if is_instance_valid(lbl_canvas_size):
		lbl_canvas_size.add_theme_color_override("font_color", _C_MUTED)
	if is_instance_valid(spin_opacity):
		_style_spinbox(spin_opacity)
	if is_instance_valid(spin_stroke_width):
		_style_spinbox(spin_stroke_width)
	if is_instance_valid(opt_stroke_align):
		_style_option_button(opt_stroke_align)
	if is_instance_valid(opt_export_format):
		_style_option_button(opt_export_format)
	if is_instance_valid(opt_circle_mode):
		_style_option_button(opt_circle_mode)
	if is_instance_valid(opt_font_family):
		_style_option_button(opt_font_family)
	if is_instance_valid(opt_font_weight):
		_style_option_button(opt_font_weight)
	if is_instance_valid(spin_3d_rot_x): _style_spinbox(spin_3d_rot_x)
	if is_instance_valid(spin_3d_rot_y): _style_spinbox(spin_3d_rot_y)
	if is_instance_valid(spin_3d_rot_z): _style_spinbox(spin_3d_rot_z)
	if is_instance_valid(spin_3d_distance): _style_spinbox(spin_3d_distance)
	if is_instance_valid(spin_3d_fov): _style_spinbox(spin_3d_fov)
	if is_instance_valid(spin_3d_light_energy): _style_spinbox(spin_3d_light_energy)
	if is_instance_valid(lbl_3d_path): lbl_3d_path.add_theme_color_override("font_color", _C_TEXT)
	if is_instance_valid(align_container):
		for btn in align_container.get_children():
			if btn is Button:
				_update_flat_icon_button_theme(btn)
	if is_instance_valid(_align_bar_panel):
		var bar_sb := StyleBoxFlat.new()
		bar_sb.bg_color = _C_BG_INPUT
		bar_sb.set_corner_radius_all(6)
		bar_sb.set_content_margin_all(2)
		_align_bar_panel.add_theme_stylebox_override("panel", bar_sb)
	if is_instance_valid(_boolean_header):
		_boolean_header.add_theme_color_override("font_color", _C_TEXT)
	if is_instance_valid(_boolean_bar_panel):
		var bool_sb := StyleBoxFlat.new()
		bool_sb.bg_color = _C_BG_INPUT
		bool_sb.set_corner_radius_all(6)
		bool_sb.set_content_margin_all(2)
		_boolean_bar_panel.add_theme_stylebox_override("panel", bool_sb)
	if is_instance_valid(boolean_container):
		for row in boolean_container.get_children():
			if row is BoxContainer:
				for btn in row.get_children():
					if btn is Button:
						_update_flat_icon_button_theme(btn)
	for pc in _pill_panels:
		if is_instance_valid(pc):
			_style_input_pill(pc)
	for btn in _chip_buttons:
		if is_instance_valid(btn):
			_update_chip_button_theme(btn)
	if is_instance_valid(picker_canvas_bg):
		_style_color_picker(picker_canvas_bg)
	if is_instance_valid(picker_fill):
		_style_color_picker(picker_fill)
	if is_instance_valid(picker_stroke):
		_style_color_picker(picker_stroke)
	if is_instance_valid(_color_popover):
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.98, 0.98, 0.99, 1.0) if _C_TEXT.v < 0.5 else Color(0.14, 0.14, 0.15, 1.0)
		sb.set_corner_radius_all(8)
		sb.set_border_width_all(1)
		sb.border_color = _C_BORDER_INPUT
		sb.shadow_color = Color(0, 0, 0, 0.28)
		sb.shadow_size = 14
		sb.shadow_offset = Vector2(0, 4)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		_color_popover.add_theme_stylebox_override("panel", sb)

func _build_ui() -> void:
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 8)
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root_vbox)

	# ── 1. CABECERA LIMPIA (SIN SELECTOR DE MODO DUPLICADO) ──
	var header_m := MarginContainer.new()
	header_m.add_theme_constant_override("margin_left", PAD_L)
	header_m.add_theme_constant_override("margin_right", PAD_R)
	header_m.add_theme_constant_override("margin_top", 4)
	header_m.add_theme_constant_override("margin_bottom", 4)
	root_vbox.add_child(header_m)
	var header := VBoxContainer.new()
	header.add_theme_constant_override("separation", 2)
	header_m.add_child(header)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	header.add_child(title_row)

	lbl_title = Label.new()
	lbl_title.text = "Inspector"
	lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_title.add_theme_font_size_override("font_size", 13)   # título de panel unificado
	lbl_title.add_theme_color_override("font_color", _C_TEXT)
	lbl_title.add_theme_font_override("font", _semibold())
	lbl_title.clip_text = true
	lbl_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(lbl_title)
	# NOMBRE EDITABLE en la cabecera (como Figma): con un objeto, el título es
	# el campo del nombre de la capa (Intro / salir del campo = renombrar)
	_name_edit = LineEdit.new()
	_name_edit.name = "InspectorName"
	_name_edit.flat = true
	_name_edit.visible = false
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_font_override("font", _semibold())
	_name_edit.add_theme_color_override("font_color", _C_TEXT)
	_name_edit.tooltip_text = tr("Nombre de la capa")
	_name_edit.text_submitted.connect(func(_t: String) -> void:
		_commit_name()
		_name_edit.release_focus())
	_name_edit.focus_exited.connect(_commit_name)
	title_row.add_child(_name_edit)
	title_row.move_child(_name_edit, lbl_title.get_index() + 1)

	# El selector de modo se mantiene instanciado para compatibilidad de tests,
	# pero invisible y sin ocupar espacio en el panel de propiedades (se aloja en TopBar)
	var selector_script = preload("res://script_gdscript/ui/ui_mode_selector.gd")
	mode_selector = selector_script.new()
	mode_selector.visible = false
	add_child(mode_selector)

	lbl_selection = Label.new()
	lbl_selection.text = tr("No selection")
	lbl_selection.add_theme_font_size_override("font_size", 10)
	lbl_selection.add_theme_color_override("font_color", _C_MUTED)
	lbl_selection.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# una sola línea: nombre a la izquierda, número de objetos a la derecha
	title_row.add_child(lbl_selection)

	var sep1 := HSeparator.new()
	sep1.add_theme_constant_override("separation", 6)
	_style_separator(sep1)
	root_vbox.add_child(sep1)

	# ── 2. CONTENEDOR CON SCROLL PARA SECCIONES ──
	scroll_container = ScrollContainer.new()
	scroll_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# SHOW_NEVER (no DISABLED): el ancho mínimo del contenido no ensancha el
	# inspector; mide siempre lo del lateral (igual que el Studio de Pro)
	scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	# nunca se desplaza de lado (ni al llevar un control a la vista)
	scroll_container.get_h_scroll_bar().value_changed.connect(func(_v: float) -> void:
		if scroll_container.scroll_horizontal != 0:
			scroll_container.scroll_horizontal = 0)
	root_vbox.add_child(scroll_container)
	# Botón central + arrastrar = desplazar (como en Capas).
	preload("res://script_gdscript/ui/components/middle_drag_scroll.gd").attach(scroll_container)

	# contenido con márgenes (Figma: nada pegado al borde) y una línea fina de
	# borde a borde entre secciones, con aire arriba y abajo
	var content_m := MarginContainer.new()
	content_m.name = "ContentMargin"
	content_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_m.add_theme_constant_override("margin_left", PAD_L)
	content_m.add_theme_constant_override("margin_right", PAD_R)
	content_m.add_theme_constant_override("margin_top", 6)
	content_m.add_theme_constant_override("margin_bottom", 16)
	scroll_container.add_child(content_m)
	content_container = VBoxContainer.new()
	content_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_container.add_theme_constant_override("separation", SECTION_GAP)
	content_m.add_child(content_container)
	content_container.draw.connect(_draw_section_lines)
	content_container.sort_children.connect(content_container.queue_redraw)

	# ── SECCION VACÍA: PROPIEDADES DE LIENZO / PÁGINA (CUANDO NO HAY SELECCIÓN) ──
	_build_canvas_section()

	# ── SECCIÓN: PANEL DE HERRAMIENTA (Modern acopla aquí los paneles flotantes) ──
	_build_tool_section()

	# ── SECCION A: ALINEACION (BARRA SEGMENTADA INTEGRADA DE 8 BOTONES) ──
	_build_align_section()

	# ── SECCION B: TRANSFORM COMPACTO (FIGMA 2-COLUMN GRID) ──
	transform_panel = TransformPanel.new()
	transform_panel.name = "DockedTransformPanel"
	content_container.add_child(transform_panel)

	# ── SECCION C: APARIENCIA (OPACIDAD Y VISIBILIDAD) ──
	_build_appearance_section()

	# ── SECCION D: TIPOGRAFÍA (TEXTO CONTEXTUAL) ──
	_build_typography_section()

	# ── SECCIONES PARAMÉTRICAS (CÍRCULO, ESTRELLA, ESQUINAS) ──
	_build_parametric_circle_section()
	_build_parametric_star_section()
	_build_parametric_rect_section()
	_build_parametric_polygon_section()
	_build_3d_model_section()

	# Lo que el modelo tiene y Modern no mostraba (UX-06).
	# (sin «Nombre» ni «Visible»: ya están en Capas y en el ojo de Opacidad;
	# los tipos de cada esquina, en un apartado plegable debajo)
	var extra_group := VBoxContainer.new()
	extra_group.name = "ExtraGroup"
	extra_group.add_theme_constant_override("separation", 10)
	content_container.add_child(extra_group)
	# 2026-12-14: antes era un bloque SIN cabecera justo debajo de Apariencia
	# (párrafo, esquinas, luces, tablas…): parecía de Apariencia y no se
	# plegaba con nada. Ahora: sección propia con título; el párrafo y el
	# texto avanzado van en Tipografía y las esquinas en Apariencia.
	extra_group.add_child(_create_section_header("Propiedades del objeto"))
	var main_props := InspectorExtraProps.create(["is_regular", "poly_angle", "poly_aspect", "inner_corner_radius", "star_angle",
		"drop_curvature",
		"light_rotation_x", "light_rotation_y",
		"path_text_content", "path_text_size", "path_text_spacing",
		"path_text_align", "path_text_offset", "path_text_start", "path_text_end",
		"path_text_valign", "path_text_shift", "path_text_overflow", "path_text_reverse", "path_text_flip",
		"pattern_start_piece", "pattern_corner_piece", "pattern_end_piece",
		"brush_texture", "brush_texture_mode", "brush_texture_scale", "brush_texture_strength",
		"brush_color_jitter", "brush_geo", "brush_geo_amount", "brush_geo_size", "brush_nib_angle",
		"blend_step_mode", "blend_steps", "blend_spacing", "blend_orient",
		"layout_mode", "layout_gap", "layout_padding", "layout_align", "layout_cross", "layout_columns", "layout_wrap_width", "layout_auto",
		"layout_item_margin", "layout_item_min", "layout_item_max", "layout_item_fill",
		"lamp_type", "lamp_color", "lamp_energy", "lamp_radius", "lamp_angle", "lamp_falloff", "lamp_mode", "lamp_shadows",
		"lamp_cone", "lamp_shadow_color", "lamp_shadow_soft", "lamp_shadow_length", "lamp_shadow_fade", "lamp_height", "casts_shadow", "group_shadow_joint",
		"table_header", "table_zebra", "table_font_size", "table_row_h", "table_border", "table_align",
		"table_header_bg", "table_header_fg", "table_cell_bg", "table_zebra_bg", "table_text_color", "table_border_color"], "ExtraProps")
	extra_group.add_child(main_props)
	extra_group.visible = false
	main_props.rows_changed.connect(func(any: bool) -> void:
		if extra_group.visible != any:
			extra_group.visible = any
			if any:
				_reapply_collapsed.call_deferred())
	# Esquinas → dentro de Apariencia (en _apply_section_order)
	_extra_corner = VBoxContainer.new()
	_extra_corner.name = "ExtraCornerBlock"
	_extra_corner.add_theme_constant_override("separation", 8)
	_extra_corner.add_child(InspectorExtraProps.create(["corner_style"], "ExtraCorner"))
	_extra_corner.add_child(_fold("Tipo por esquina", InspectorExtraProps.create(["corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl"], "ExtraCornerTypes")))
	content_container.add_child(_extra_corner)
	# Párrafo + texto avanzado → dentro de Tipografía
	_extra_text = VBoxContainer.new()
	_extra_text.name = "ExtraTextBlock"
	_extra_text.add_theme_constant_override("separation", 8)
	var par_lbl := Label.new()
	par_lbl.name = "ParagraphTitle"
	par_lbl.text = tr("Párrafo")
	par_lbl.add_theme_font_size_override("font_size", 11)
	par_lbl.add_theme_color_override("font_color", _C_MUTED)
	par_lbl.visible = false
	_extra_text.add_child(par_lbl)
	var par := InspectorExtraProps.create(["text_align", "text_valign", "indent_left", "indent_right", "indent_first", "space_before", "space_after", "list_type", "list_start", "list_indent", "drop_cap", "drop_cap_chars", "drop_cap_gap", "tab_stops", "columns", "column_gap"], "ExtraParagraph")
	par.rows_changed.connect(func(any: bool) -> void: par_lbl.visible = any)
	_extra_text.add_child(par)
	# dirección, idioma y funciones OpenType: poco usadas → plegadas
	_extra_text.add_child(_fold("Texto avanzado", InspectorExtraProps.create(["text_orientation", "text_direction", "text_language", "ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh"], "ExtraTextAdvanced")))
	content_container.add_child(_extra_text)

	# ── SECCION E: RELLENO (FILL - FILA COMPACTA) ──
	_build_fill_section()

	# ── SECCION F: TRAZO ──
	# UX-08: el panel de Trazo COMPLETO de Smart (color, grosor, alineación,
	# extremos, estilo, perfil y unión), no la fila compacta de antes
	# («Center/Inside/Outside» a 9 px, ojo y «−»).
	_build_stroke_section()

	# ── SECCION G: EFECTOS (SHADOW - FILA COMPACTA) ──
	_build_effects_section()
	# (Patrones: botón «Patrones» de la barra de arriba → panel flotante)
	# Filtros y Vectorizar también aquí (antes solo en la ventana de Smart).
	content_container.add_child(InspectorFxSections.create(InspectorFxSections.FILTERS, "SecFilters"))
	content_container.add_child(InspectorFxSections.create(InspectorFxSections.VECTORIZE, "SecVectorize"))
	content_container.add_child(InspectorFxSections.create(InspectorFxSections.MATERIAL, "SecMaterial"))
	content_container.add_child(InspectorFxSections.create(InspectorFxSections.SHADER, "SecShader"))
	content_container.add_child(InspectorFxSections.create(InspectorFxSections.SCRIPT, "SecScript"))

	# ── SECCION H: EXPORTAR (SOLO CUANDO HAY ELEMENTO SELECCIONADO) ──
	_build_export_section()
	_apply_section_order()
	# Tipografía, Trazo y Efectos completos (~130 ms) y los módulos plegables:
	# al arrancar no hay selección y esas secciones están ocultas → se
	# construyen JUSTO DESPUÉS del primer fotograma (antes, en una prueba o si
	# algo pide el inspector ya, con ensure_full_panels()).
	if _built_by_test():
		ensure_full_panels.call_deferred()
	else:
		RenderingServer.frame_post_draw.connect(ensure_full_panels, CONNECT_ONE_SHOT | CONNECT_DEFERRED)

## Orden de las secciones (2026-12-14, petición del usuario): primero lo que
## se usa para DISEÑAR — 1 Alinear y booleanas, 2 Relleno, 3 Trazo,
## 4 Tipografía, 5 Efectos y debajo Apariencia (opacidad), 6 Filtros (oculto
## si el objeto no tiene; y el resto de FX) — y al
## FINAL los paramétricos y la medida / posición / rotación, que ya se
## cambian arrastrando la caja de selección. Exportar, lo último.
var _extra_corner: VBoxContainer = null
var _extra_text: VBoxContainer = null

func _apply_section_order() -> void:
	_place_module_blocks()
	_apply_section_order_main()

## Bloques que van DENTRO de su módulo (se pliegan con él). Se repite tras
## montar los paneles completos: _embed_full guarda lo anterior en un
## contenedor oculto (LegacyHidden).
func _place_module_blocks() -> void:
	for pr in [[_extra_corner, sec_appearance], [_extra_text, sec_typography]]:
		var blk: Control = pr[0]
		var host: Control = pr[1]
		if is_instance_valid(blk) and is_instance_valid(host) and blk.get_parent() != host:
			blk.get_parent().remove_child(blk)
			host.add_child(blk)
		elif is_instance_valid(blk) and is_instance_valid(host):
			host.move_child(blk, -1)

func _apply_section_order_main() -> void:
	var order: Array = [sec_canvas, sec_tool, sec_align, sec_fill, sec_stroke,
		sec_typography, sec_effects, sec_appearance]
	for nm in ["SecFilters", "SecVectorize", "SecMaterial", "SecShader", "SecScript"]:
		order.append(content_container.get_node_or_null(nm))
	order += [sec_parametric_circle, sec_parametric_star, sec_parametric_rect, sec_parametric_polygon,
		sec_3d_model, content_container.get_node_or_null("ExtraGroup"), transform_panel, sec_export]
	var i := 0
	for n in order:
		if is_instance_valid(n) and n.get_parent() == content_container:
			content_container.move_child(n, i)
			i += 1

var _full_panels_done := false

## Construye ya los paneles completos (si aún no lo estaban). Idempotente.
func ensure_full_panels() -> void:
	if _full_panels_done or not is_inside_tree():
		return
	_full_panels_done = true
	_embed_full(sec_typography, "res://scenes/ui/panel_tooltext.tscn", "FullTypography")
	_embed_full(sec_stroke, "res://scenes/ui/panel_trazos.tscn", "FullStroke")
	_embed_full(sec_effects, "res://scenes/ui/panels/effects/effects.tscn", "FullEffects")
	_place_module_blocks()
	_hook_full_stroke_color()
	_effects_header_add()
	_stroke_header_add()
	# módulos plegables (clic en el título), como pidió el usuario
	_setup_collapsibles()
	_update_from_inspector()

func _built_by_test() -> bool:
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://test/"):
			return true
	return false

const InspectorFxSections = preload("res://script_gdscript/ui/components/inspector_fx_sections.gd")
const InspectorExtraProps = preload("res://script_gdscript/ui/components/inspector_extra_props.gd")
const SmartEmbed = preload("res://script_gdscript/ui/components/smart_embed.gd")

## Filas reducidas de antes: dentro de un contenedor OCULTO (siguen vivas para
## la sincronización, pero nada puede volver a mostrarlas por error).
func _hide_legacy(section: Control, nodes: Array) -> void:
	var holder := VBoxContainer.new()
	holder.name = "LegacyHidden"
	holder.visible = false
	section.add_child(holder)
	for n in nodes:
		if is_instance_valid(n) and n != holder:
			n.reparent(holder, false)

## La sección usa el componente COMPLETO de Smart (tipografía entera, lista
## de efectos entera) en vez de la versión reducida de antes. Las filas
## reducidas se ocultan (se conservan: el resto del inspector aún las
## sincroniza); la cabecera de la sección se queda.
func _embed_full(section: Control, scene_path: String, node_name: String) -> void:
	if not is_instance_valid(section):
		return
	var first := true
	var legacy: Array = []
	for c in section.get_children():
		if first:
			first = false
			# El «+» de la cabecera hacía otra cosa (solo sombra): el
			# componente completo trae su propio botón de añadir.
			for b in c.get_children():
				if b is Button:
					b.visible = false
			continue
		legacy.append(c)
	_hide_legacy(section, legacy)
	SmartEmbed.embed(scene_path, section, node_name, SmartEmbed.TITLE_PATHS.get(scene_path, []))

func _build_tool_section() -> void:
	# Dock compartido con ProStudio (ver tool_panel_dock.gd).
	sec_tool = ToolPanelDock.new(_create_section_header("TOOL"))
	sec_tool.name = "ToolPanelSection"
	sec_tool.content_changed.connect(func() -> void: _dedupe_parametric.call_deferred())
	content_container.add_child(sec_tool)

## Modern UI: acopla un panel de herramienta (polygon/text/Selector/bezier/brush)
## dentro del inspector en lugar de dejarlo flotando junto al lienzo.
func host_tool_panel(panel: Control) -> void:
	if is_instance_valid(sec_tool):
		sec_tool.host(panel)

## Devuelve los paneles acoplados a `target_parent` (la columna Herramientas).
func release_tool_panels(target_parent: Node) -> void:
	if is_instance_valid(sec_tool):
		sec_tool.release_all(target_parent)

## Ayuda del «+» de cada sección: frase entera, porque el género cambia en cada
## idioma («Nuevo» + «exportar» salía mal hasta en español).
const ADD_TIPS := {"FILL": "Nuevo relleno", "STROKE": "Nuevo trazo", "EFFECTS": "Nuevo efecto", "EXPORT": "Nueva exportación"}

func _create_section_header(title: String, on_add: Callable = Callable()) -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var lbl := Label.new()
	lbl.text = _sentence(tr(title))
	lbl.set_meta("header_title_key", title)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", _C_TEXT)
	lbl.add_theme_font_override("font", _semibold())
	hbox.add_child(lbl)

	if on_add.is_valid():
		var btn_add := _create_chip_button("+", tr(String(ADD_TIPS.get(title, "New"))), Vector2(20, 20))
		btn_add.pressed.connect(on_add)
		hbox.add_child(btn_add)

	return hbox

## Efectos como Figma: «+» en la cabecera (el menú del panel completo) y sin
## el botón grande «+ Añadir efecto».
func _effects_header_add() -> void:
	if not is_instance_valid(sec_effects) or sec_effects.get_child_count() == 0:
		return
	var fx_panel: Node = null
	for n in sec_effects.find_children("*", "", true, false):
		if n.has_method("open_add_menu"):
			fx_panel = n
			break
	if fx_panel == null:
		return
	fx_panel.set("header_add", true)
	# sin márgenes laterales propios (la sección ya los pone)
	var fmc := (fx_panel as Node).get_node_or_null("MarginContainer") as MarginContainer
	if fmc:
		fmc.add_theme_constant_override("margin_left", 0)
		fmc.add_theme_constant_override("margin_right", 0)
	var big: Node = fx_panel.get("_add_button")
	if big is Control:
		(big as Control).visible = false
	var head := sec_effects.get_child(0)
	var plus: Button = null
	for b in head.get_children():
		if b is Button:
			plus = b
	if plus == null:
		plus = _create_chip_button("+", tr("Añadir efecto"), Vector2(20, 20))
		head.add_child(plus)
	for c in plus.pressed.get_connections():
		plus.pressed.disconnect(c["callable"])
	plus.tooltip_text = tr("Añadir efecto")
	plus.visible = true
	plus.name = "EffectsAdd"
	var fp := fx_panel
	plus.pressed.connect(func() -> void: fp.open_add_menu(plus))

var _fold_heads: Array = []

const PAD_L := 14
const PAD_R := 10
const SECTION_GAP := 22
const SECTION_LINES := false

## Líneas entre secciones (como Figma): de borde a borde del panel, a mitad
## del hueco entre una sección visible y la siguiente. Los plegables y las
## piezas que van con la sección anterior no llevan línea.
func _draw_section_lines() -> void:
	# Sin líneas: las secciones se separan solo con aire (SECTION_GAP); el
	# usuario prefiere una estructura limpia, sin rayas (2026-12-14).
	if not SECTION_LINES:
		return
	var first := true
	var col := _C_BORDER_INPUT
	for c in content_container.get_children():
		var ctl := c as Control
		if ctl == null or not ctl.visible or ctl.size.y < 2.0:
			continue
		if first:
			first = false
			continue
		if ctl.has_meta("_no_line"):
			continue
		var y := ctl.position.y - float(content_container.get_theme_constant("separation")) * 0.5
		content_container.draw_line(Vector2(-PAD_L, y), Vector2(content_container.size.x + PAD_R, y), col, 1.0)

# ── MÓDULOS PLEGABLES ────────────────────────────────────────────────────────
# Clic en el título de un módulo (Diseño, Apariencia, Relleno, Trazo…) = lo
# pliega / despliega; una flechita ▾ / ▸ lo indica y se recuerda entre
# sesiones. Plegado, solo queda el título (con su «+» si lo tiene).
var _collapsible: Array = []          # [[sección, cabecera, clave], …]
var _collapsed := {}                  # clave → true
const COLLAPSE_KEY := "inspector_collapsed"

func _setup_collapsibles() -> void:
	var LS = load("res://script_gdscript/ui/panels/layers_settings.gd")
	var cfg := ConfigFile.new()
	cfg.load(LS.CFG)
	var saved = cfg.get_value("panel", COLLAPSE_KEY, {})
	# lanzado por una prueba (-s res://test/…): todo desplegado, sin depender
	# de lo que el usuario dejó plegado
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://test/"):
			saved = {}
	_collapsed = (saved as Dictionary).duplicate() if saved is Dictionary else {}
	var pairs: Array = [[sec_canvas, "page"], [sec_tool, "tool"], [sec_align, "align"], [sec_appearance, "appearance"],
		[sec_typography, "typography"], [sec_fill, "fill"], [sec_stroke, "stroke"], [sec_effects, "effects"], [sec_export, "export"],
		[content_container.get_node_or_null("ExtraGroup"), "object"]]
	for pr in pairs:
		var sec: Control = pr[0]
		if is_instance_valid(sec) and sec.get_child_count() > 0:
			_make_collapsible(sec, sec.get_child(0) as Control, String(pr[1]))
	# Diseño: su cabecera va dentro del panel de transformación
	if is_instance_valid(transform_panel):
		for c in transform_panel.get_children():
			if c is VBoxContainer and c.get_child_count() > 0:
				_make_collapsible(c, c.get_child(0) as Control, "design")
				break
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p = null) -> void: _reapply_collapsed.call_deferred())
	_reapply_collapsed()

func _make_collapsible(sec: Control, head: Control, key: String) -> void:
	if head == null or head.has_meta("_collapse_key"):
		return
	head.set_meta("_collapse_key", key)
	# Chevron fino a la DERECHA, a 10 px del marco del panel (antes un
	# triángulo a la izquierda pegado al marco). Se reserva su hueco al final
	# de la cabecera: los botones («+», ojo) quedan a su izquierda.
	head.set_meta("collapsed", false)
	if head is BoxContainer and head.get_node_or_null("ChevronSlot") == null:
		var slot := Control.new()
		slot.name = "ChevronSlot"
		slot.custom_minimum_size = Vector2(CHEVRON_SLOT, 0)
		slot.mouse_filter = Control.MOUSE_FILTER_PASS
		head.add_child(slot)
	head.draw.connect(func() -> void:
		var cy := head.size.y * 0.5
		var x := _chevron_x(head)
		var col := _C_MUTED
		var pts := PackedVector2Array([Vector2(x - 2, cy - 4.5), Vector2(x + 2.5, cy), Vector2(x - 2, cy + 4.5)]) \
			if bool(head.get_meta("collapsed", false)) else \
			PackedVector2Array([Vector2(x - 4.5, cy - 2), Vector2(x, cy + 2.5), Vector2(x + 4.5, cy - 2)])
		head.draw_polyline(pts, col, 1.5, true))
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	head.tooltip_text = tr("Clic: plegar / desplegar")
	for c in head.get_children():
		if c is Label:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_PASS
	head.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
			# (los botones de la cabecera —«+», ojo— van solos)
			var hov := get_viewport().gui_get_hovered_control()
			if hov is BaseButton and hov != head:
				return
			_toggle_collapsed(key)
			head.accept_event())
	_collapsible.append([sec, head, key])

const CHEVRON_SLOT := 22.0
const CHEVRON_MARGIN := 10.0   # del borde derecho del panel al chevron

## X (local de la cabecera) del centro del chevron: a CHEVRON_MARGIN del
## marco derecho del inspector, sin pasar del final de la cabecera.
func _chevron_x(head: Control) -> float:
	var frame_r := get_global_rect().end.x
	var vs := find_children("*", "VScrollBar", true, false)
	for v in vs:
		if (v as Control).is_visible_in_tree() and (v as Control).get_global_rect().end.x >= frame_r - 2.0:
			frame_r = (v as Control).get_global_rect().position.x
	var gx := frame_r - CHEVRON_MARGIN - 4.5
	var lx := (head.get_global_transform().affine_inverse() * Vector2(gx, 0)).x
	return clampf(lx, head.size.x - CHEVRON_SLOT + 4.5, head.size.x + CHEVRON_MARGIN)

func _toggle_collapsed(key: String) -> void:
	if bool(_collapsed.get(key, false)):
		_collapsed.erase(key)
	else:
		_collapsed[key] = true
	load("res://script_gdscript/ui/panels/layers_settings.gd").save_value(COLLAPSE_KEY, _collapsed.duplicate())
	for e in _collapsible:
		if String(e[2]) == key and is_instance_valid(e[0]) and is_instance_valid(e[1]):
			var sec: Control = e[0]
			var head: Control = e[1]
			if bool(_collapsed.get(key, false)):
				_collapse(sec, head)
			else:
				# desplegar: lo que estaba a la vista vuelve (luego la
				# sincronización de la selección pone cada fila en su sitio)
				for c in sec.get_children():
					if c != head and c is CanvasItem and c.has_meta("_vis_before"):
						(c as CanvasItem).visible = bool(c.get_meta("_vis_before"))
						c.remove_meta("_vis_before")
				_set_arrow(head, false)
				var ic = get_node_or_null("/root/InspectorCore")
				if ic and ic.has_signal("changed") and ic.has_method("current_props"):
					ic.changed.emit(ic.current_props())
	content_container.queue_redraw()

func _collapse(sec: Control, head: Control) -> void:
	for c in sec.get_children():
		if c != head and c is CanvasItem:
			if not c.has_meta("_vis_before"):
				c.set_meta("_vis_before", (c as CanvasItem).visible)
			(c as CanvasItem).visible = false
	_set_arrow(head, true)

func _set_arrow(head: Control, collapsed: bool) -> void:
	head.set_meta("collapsed", collapsed)
	head.queue_redraw()

## Tras cada cambio de selección: los módulos plegados siguen plegados (la
## sincronización vuelve a mostrar sus filas).
func _reapply_collapsed() -> void:
	# (cabeceras que se rehicieron o borraron: fuera de la lista)
	_collapsible = _collapsible.filter(func(e) -> bool: return is_instance_valid(e[0]) and is_instance_valid(e[1]))
	for e in _collapsible:
		var sec: Control = e[0]
		var head: Control = e[1]
		if not is_instance_valid(sec):
			continue
		if bool(_collapsed.get(String(e[2]), false)):
			for c in sec.get_children():
				if c != head and c is CanvasItem and (c as CanvasItem).visible:
					c.set_meta("_vis_before", true)
					(c as CanvasItem).visible = false
			_set_arrow(head, true)
		else:
			_set_arrow(head, false)
	content_container.queue_redraw()

## Trazo como Figma: sin trazo, solo «Trazo  +»; con trazo, sus controles.
var _stroke_plus: Button = null

func _stroke_header_add() -> void:
	if not is_instance_valid(sec_stroke) or sec_stroke.get_child_count() == 0:
		return
	var head := sec_stroke.get_child(0)
	_stroke_plus = _create_chip_button("+", tr("Añadir trazo"), Vector2(20, 20))
	_stroke_plus.name = "StrokeAdd"
	head.add_child(_stroke_plus)
	_stroke_plus.pressed.connect(func() -> void:
		var ic = get_node_or_null("/root/InspectorCore")
		if ic == null:
			return
		var props: Dictionary = ic.current_props()
		var col: Color = props.get("stroke_color", {}).get("value", Color.BLACK) if props.has("stroke_color") else Color.BLACK
		if ic.has_method("apply_multi"):
			ic.apply_multi({"stroke_width": 1.0, "stroke_color": Color(col.r, col.g, col.b, 1.0) if col.a > 0.01 else Color.BLACK}, "Añadir trazo")
		else:
			ic.apply("stroke_width", 1.0)
		_update_stroke_empty.call_deferred())
	var ic2 = get_node_or_null("/root/InspectorCore")
	if ic2 and ic2.has_signal("changed"):
		ic2.changed.connect(func(_p = null) -> void: _update_stroke_empty.call_deferred())
	_update_stroke_empty()

func _update_stroke_empty() -> void:
	if not is_instance_valid(sec_stroke) or not is_instance_valid(_stroke_plus):
		return
	var ic = get_node_or_null("/root/InspectorCore")
	var props: Dictionary = ic.current_props() if ic else {}
	if not props.has("stroke_width"):
		return
	var w := float(props["stroke_width"].get("value", 0.0))
	var c: Color = props.get("stroke_color", {}).get("value", Color(0, 0, 0, 0)) if props.has("stroke_color") else Color(0, 0, 0, 0)
	var mixed := bool(props["stroke_width"].get("mixed", false))
	var has := mixed or (w > 0.01 and c.a > 0.01)
	var full := sec_stroke.find_child("FullStroke", true, false) as Control
	if full:
		full.visible = has and not bool(_collapsed.get("stroke", false))
	_stroke_plus.visible = not has

## Apartado PLEGABLE (cerrado por defecto) para opciones poco usadas: la
## cabecera solo aparece si su contenido tiene algo que mostrar.
func _fold(title: String, inner: Control) -> Control:
	var box := VBoxContainer.new()
	box.name = "Fold_" + title.replace(" ", "_")
	box.add_theme_constant_override("separation", 4)
	var head := Button.new()
	head.flat = true
	head.focus_mode = Control.FOCUS_NONE
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.add_theme_font_size_override("font_size", 11)
	head.add_theme_color_override("font_color", _C_TEXT)
	head.add_theme_color_override("font_hover_color", _C_TEXT)
	head.set_meta("_fold_head", true)
	_fold_heads.append(head)
	head.text = "▸  " + tr(title)
	box.add_child(head)
	var body := VBoxContainer.new()
	body.visible = false
	box.add_child(body)
	body.add_child(inner)
	head.pressed.connect(func() -> void:
		body.visible = not body.visible
		head.text = ("▾  " if body.visible else "▸  ") + tr(title))
	var upd := func() -> void: box.visible = inner.visible
	inner.visibility_changed.connect(upd)
	upd.call_deferred()
	return box

## Títulos de sección como Figma: en tipo frase («Relleno», no «RELLENO»).
static func _sentence(t: String) -> String:
	if t == t.to_upper() and t.length() > 1 and not preload("res://script_gdscript/ui/components/tool_panel_style.gd")._keeps_caps(t):
		var low := t.to_lower()
		return low.substr(0, 1).to_upper() + low.substr(1)
	return t

static var _semibold_font: Font = null
## Fuente seminegrita para los títulos (la de la interfaz con algo de peso).
static func _semibold() -> Font:
	if _semibold_font == null:
		var fv := FontVariation.new()
		fv.base_font = ThemeDB.fallback_font
		var th := ThemeDB.get_project_theme()
		if th and th.default_font:
			fv.base_font = th.default_font
		fv.variation_embolden = 0.45
		_semibold_font = fv
	return _semibold_font

func _add_section_header(title: String, on_add: Callable = Callable()) -> void:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 6)
	_style_separator(sep)
	content_container.add_child(sep)
	content_container.add_child(_create_section_header(title, on_add))

func _style_separator(sep: HSeparator) -> void:
	# sin línea: solo aire (diseño limpio, 2026-12-14)
	sep.add_theme_stylebox_override("separator", StyleBoxEmpty.new())

# ── PROPIEDADES DE PÁGINA (ESTADO "NO SELECTION") ──
func _build_canvas_section() -> void:
	sec_canvas = VBoxContainer.new()
	sec_canvas.add_theme_constant_override("separation", 8)
	content_container.add_child(sec_canvas)

	sec_canvas.add_child(_create_section_header("PAGE"))

	var row_bg := HBoxContainer.new()
	row_bg.add_theme_constant_override("separation", 6)
	sec_canvas.add_child(row_bg)

	picker_canvas_bg = ColorSwatchButton.new(Color.WHITE)
	_style_color_picker(picker_canvas_bg)
	picker_canvas_bg.color_changed.connect(_on_canvas_bg_changed)
	picker_canvas_bg.pressed.connect(func(): _open_color_popover("canvas", picker_canvas_bg))
	row_bg.add_child(picker_canvas_bg)

	lbl_canvas_hex = Label.new()
	lbl_canvas_hex.text = "#FFFFFF"
	lbl_canvas_hex.add_theme_font_size_override("font_size", 11)
	lbl_canvas_hex.add_theme_color_override("font_color", _C_TEXT)
	lbl_canvas_hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_bg.add_child(_wrap_input_pill(lbl_canvas_hex))

	# UX-05: las filas de arriba no funcionaban (el color emitía una señal que
	# nadie escuchaba; el tamaño era un texto fijo). Se ocultan y la sección
	# usa el componente común de Página (el mismo que Pro).
	row_bg.visible = false
	var page := PageSection.new(false, false)
	page.name = "ModernPageSection"
	sec_canvas.add_child(page)

	var row_dim := HBoxContainer.new()
	row_dim.visible = false
	row_dim.add_theme_constant_override("separation", 6)
	sec_canvas.add_child(row_dim)

	lbl_canvas_size = Label.new()
	lbl_canvas_size.text = "1920 × 1080 px"
	lbl_canvas_size.add_theme_font_size_override("font_size", 10)
	lbl_canvas_size.add_theme_color_override("font_color", _C_MUTED)
	lbl_canvas_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_dim.add_child(_wrap_input_pill(lbl_canvas_size))

	var hint_lbl := Label.new()
	hint_lbl.text = "Selecciona un objeto para editar sus propiedades."
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_font_size_override("font_size", 9)
	hint_lbl.add_theme_color_override("font_color", _C_MUTED)
	sec_canvas.add_child(hint_lbl)

# ── SECCIÓN ALINEACIÓN (8 BOTONES SIN BORDES PESADOS) ──
func _build_align_section() -> void:
	sec_align = VBoxContainer.new()
	sec_align.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_align)

	sec_align.add_child(_create_section_header("ALIGNMENT"))
	# Panel común Alinear y distribuir (Alinear a, alinear, distribuir,
	# espacio fijo): el mismo en Smart, Modern y Pro.
	var align_panel = preload("res://script_gdscript/ui/components/align_panel.gd").new()
	align_panel.compact = true   # Modern: una fila, como Figma
	sec_align.add_child(align_panel)

	# ── Sub-barra Booleana (Union, Subtract, Intersect, Exclude / Actions) ──
	_boolean_header = _create_section_header("BOOLEAN OPERATIONS")
	sec_align.add_child(_boolean_header)

	_boolean_bar_panel = PanelContainer.new()
	var bool_sb := StyleBoxFlat.new()
	bool_sb.bg_color = _C_BG_INPUT
	bool_sb.border_width_left = 1
	bool_sb.border_width_right = 1
	bool_sb.border_width_top = 1
	bool_sb.border_width_bottom = 1
	bool_sb.border_color = _C_BORDER_INPUT
	bool_sb.set_corner_radius_all(6)
	bool_sb.content_margin_left = 2
	bool_sb.content_margin_right = 2
	bool_sb.content_margin_top = 2
	bool_sb.content_margin_bottom = 2
	bool_sb.set_border_width_all(0)   # sin caja con borde: fila de iconos sobre el fondo de campo
	_boolean_bar_panel.add_theme_stylebox_override("panel", bool_sb)
	sec_align.add_child(_boolean_bar_panel)

	boolean_container = VBoxContainer.new()
	boolean_container.add_theme_constant_override("separation", 4)
	boolean_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boolean_bar_panel.add_child(boolean_container)

	var row_ops := HBoxContainer.new()
	row_ops.alignment = BoxContainer.ALIGNMENT_CENTER
	row_ops.add_theme_constant_override("separation", 4)
	boolean_container.add_child(row_ops)

	# una sola fila (como Figma): 4 operaciones | 3 acciones
	var row_acts := row_ops

	var bool_ops_primary := [
		{"key": "union", "tooltip": "Unión Booleana (No destructiva)", "icon": "res://icon/UI/boolean_union.svg", "fallback": "⋃"},
		{"key": "subtract", "tooltip": "Sustracción Booleana (No destructiva)", "icon": "res://icon/UI/boolean_subtract.svg", "fallback": "−"},
		{"key": "intersect", "tooltip": "Intersección Booleana (No destructiva)", "icon": "res://icon/UI/boolean_intersect.svg", "fallback": "⋂"},
		{"key": "exclude", "tooltip": "Exclusión Booleana / XOR (No destructiva)", "icon": "res://icon/UI/boolean_exclude.svg", "fallback": "⨂"}
	]

	var bool_ops_secondary := [
		{"key": "shape_builder", "tooltip": "Shape Builder (Smart Fusion Shift+M)", "icon": "res://icon/UI/shape_builder.svg", "fallback": "✦"},
		{"key": "flatten", "tooltip": "Aplanar a Curvas Bézier (Convert to Curves)", "icon": "res://icon/UI/boolean_flatten.svg", "fallback": "⤹"},
		{"key": "release", "tooltip": "Liberar Componentes (Desagrupar Booleano)", "icon": "res://icon/UI/boolean_release.svg", "fallback": "⛶"}
	]

	for b in bool_ops_primary:
		var btn := _create_flat_icon_button(b["fallback"], b["tooltip"], Vector2(28, 26))
		if ResourceLoader.exists(b["icon"]):
			var raw_tex: Texture2D = load(b["icon"])
			var tm = get_node_or_null("/root/ThemeManager")
			if tm and tm.has_method("make_white_icon"):
				btn.icon = tm.make_white_icon(raw_tex, 16)
			else:
				btn.icon = raw_tex
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
			btn.expand_icon = false
			btn.text = ""
		var k: String = b["key"]
		btn.pressed.connect(func(): _on_boolean_action_pressed(k))
		row_ops.add_child(btn)

	var bsep := VSeparator.new()
	bsep.custom_minimum_size = Vector2(6, 0)
	row_ops.add_child(bsep)
	for b in bool_ops_secondary:
		var btn := _create_flat_icon_button(b["fallback"], b["tooltip"], Vector2(28, 26))
		if ResourceLoader.exists(b["icon"]):
			var raw_tex: Texture2D = load(b["icon"])
			var tm = get_node_or_null("/root/ThemeManager")
			if tm and tm.has_method("make_white_icon"):
				btn.icon = tm.make_white_icon(raw_tex, 16)
			else:
				btn.icon = raw_tex
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
			btn.expand_icon = false
			btn.text = ""
		var k: String = b["key"]
		btn.pressed.connect(func(): _on_boolean_action_pressed(k))
		row_acts.add_child(btn)

func _on_boolean_action_pressed(op: String) -> void:
	var bc = get_node_or_null("/root/BooleanCore")
	if is_instance_valid(bc) and bc.has_method("apply_operation"):
		bc.apply_operation(op)
		return
	if op == "shape_builder":
		var cnv = get_tree().get_first_node_in_group("_vectopen_canvas")
		if cnv and cnv.has_method("switch_tool"):
			cnv.switch_tool("shape_builder")
		return

	var ic = get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic else []
	if sel.is_empty():
		return

	if sel.size() == 1 and sel[0] is VectorBooleanScript:
		var target_vb = sel[0]
		target_vb.set("operation", op)
		return

	if sel.size() < 2:
		return

	var first_shape = sel[0]
	var parent: Node = first_shape.get_parent()
	if not is_instance_valid(parent):
		return

	var vb: VectorShape = VectorBooleanScript.new() as VectorShape
	vb.name = "Boolean_" + op.capitalize()
	vb.set("operation", op)
	if "fill_color" in first_shape:
		vb.fill_color = first_shape.fill_color
	if "stroke_color" in first_shape:
		vb.stroke_color = first_shape.stroke_color
	if "stroke_width" in first_shape:
		vb.stroke_width = first_shape.stroke_width

	var insert_idx: int = first_shape.get_index()
	parent.add_child(vb)
	parent.move_child(vb, insert_idx)

	for s in sel:
		if is_instance_valid(s) and s.get_parent() == parent:
			s.reparent(vb, true)

	vb.call("invalidate_cache")


	var hm = get_node_or_null("/root/HistoryManager")
	if is_instance_valid(hm) and hm.has_method("create_action"):
		hm.create_action("Boolean " + op.capitalize())
		hm.commit_action()

	# InspectorCore no tiene set_selection: la selección vive en
	# SelectionManager (el espejo de abajo es solo compat para bounding_box).
	var sm = get_node_or_null("/root/SelectionManager")
	if is_instance_valid(sm) and sm.has_method("set_selection"):
		sm.set_selection([vb])
	var canvas = get_tree().get_first_node_in_group("_vectopen_canvas")
	if canvas and "current_tool" in canvas and canvas.current_tool and "selected_shapes" in canvas.current_tool:
		canvas.current_tool.selected_shapes.assign([vb])


# ── SECCIÓN APARIENCIA ──
func _build_appearance_section() -> void:
	sec_appearance = VBoxContainer.new()
	sec_appearance.add_theme_constant_override("separation", 6)
	content_container.add_child(sec_appearance)

	# Como Figma: el ojo en la cabecera y «Opacidad» encima de su campo
	var head := _create_section_header("APPEARANCE")
	sec_appearance.add_child(head)
	btn_toggle_visibility = _create_chip_button("👁", "Alternar visibilidad del objeto", Vector2(24, 22))
	btn_toggle_visibility.pressed.connect(_on_toggle_visibility_pressed)
	head.add_child(btn_toggle_visibility)

	var lbl_op := Label.new()
	lbl_op.text = tr("Opacidad")
	lbl_op.add_theme_font_size_override("font_size", 10)
	lbl_op.add_theme_color_override("font_color", _C_MUTED)
	sec_appearance.add_child(lbl_op)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	sec_appearance.add_child(row)
	spin_opacity = NumericField.new("", "%", 0.0, 100.0, 1.0)
	spin_opacity.value = 100.0
	spin_opacity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin_opacity.value_changed.connect(_on_fill_opacity_changed)
	row.add_child(spin_opacity)

# ── SECCIÓN TIPOGRAFÍA (TEXTO CONTEXTUAL - SECCIÓN 4.2) ──
func _build_typography_section() -> void:
	sec_typography = VBoxContainer.new()
	sec_typography.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_typography)

	sec_typography.add_child(_create_section_header("TYPOGRAPHY"))

	# Fila 1: Familia y Peso
	var row_font := HBoxContainer.new()
	row_font.add_theme_constant_override("separation", 4)
	sec_typography.add_child(row_font)

	opt_font_family = OptionButton.new()
	opt_font_family.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_font_family.custom_minimum_size = Vector2(0, 22)
	opt_font_family.focus_mode = Control.FOCUS_NONE
	opt_font_family.add_theme_font_size_override("font_size", 10)
	for f in ["Inter", "Roboto", "Segoe UI", "Arial", "Consolas"]:
		opt_font_family.add_item(f)
	_style_option_button(opt_font_family)
	opt_font_family.item_selected.connect(_on_font_family_selected)
	row_font.add_child(opt_font_family)

	opt_font_weight = OptionButton.new()
	opt_font_weight.custom_minimum_size = Vector2(68, 22)
	opt_font_weight.focus_mode = Control.FOCUS_NONE
	opt_font_weight.add_theme_font_size_override("font_size", 10)
	for w in ["Regular", "Medium", "Bold", "Italic"]:
		opt_font_weight.add_item(w)
	_style_option_button(opt_font_weight)
	opt_font_weight.item_selected.connect(_on_font_weight_selected)
	row_font.add_child(opt_font_weight)

	# Fila 2: Tamaño y Alineación
	var row_size_align := HBoxContainer.new()
	row_size_align.add_theme_constant_override("separation", 4)
	sec_typography.add_child(row_size_align)

	spin_font_size = NumericField.new("Size", " pt", 6.0, 500.0, 1.0)
	spin_font_size.value = 16.0
	spin_font_size.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_font_size, "font_size", 1.0, true)
	row_size_align.add_child(spin_font_size)

	var align_row := HBoxContainer.new()
	align_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	align_row.add_theme_constant_override("separation", 2)
	row_size_align.add_child(align_row)

	btn_align_left = _create_chip_button("⇤", "Alinear a la izquierda", Vector2(24, 22))
	btn_align_left.pressed.connect(func(): _set_text_align("left"))
	align_row.add_child(btn_align_left)

	btn_align_center = _create_chip_button("≡", "Centrar texto", Vector2(24, 22))
	btn_align_center.pressed.connect(func(): _set_text_align("center"))
	align_row.add_child(btn_align_center)

	btn_align_right = _create_chip_button("⇥", "Alinear a la derecha", Vector2(24, 22))
	btn_align_right.pressed.connect(func(): _set_text_align("right"))
	align_row.add_child(btn_align_right)

	# Fila 3: Interlineado y Tracking
	var row_spacing := HBoxContainer.new()
	row_spacing.add_theme_constant_override("separation", 4)
	sec_typography.add_child(row_spacing)

	spin_font_line_spacing = NumericField.new("Line", " px", -50.0, 200.0, 1.0)
	spin_font_line_spacing.custom_minimum_size = Vector2(80, 22)
	spin_font_line_spacing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_font_line_spacing, "line_spacing")
	row_spacing.add_child(spin_font_line_spacing)

	spin_font_letter_spacing = NumericField.new("Track", " px", -20.0, 100.0, 0.5)
	spin_font_letter_spacing.custom_minimum_size = Vector2(80, 22)
	spin_font_letter_spacing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_font_letter_spacing, "letter_spacing")
	row_spacing.add_child(spin_font_letter_spacing)

	# Fila 4: Columnas y Medianil
	row_font_columns = HBoxContainer.new()
	row_font_columns.add_theme_constant_override("separation", 4)
	sec_typography.add_child(row_font_columns)

	spin_font_columns = NumericField.new("Cols", "", 1.0, 16.0, 1.0)
	spin_font_columns.custom_minimum_size = Vector2(80, 22)
	spin_font_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_font_columns, "columns", 1.0, true)
	row_font_columns.add_child(spin_font_columns)

	spin_font_column_gap = NumericField.new("Gap", " px", 0.0, 200.0, 1.0)
	spin_font_column_gap.custom_minimum_size = Vector2(80, 22)
	spin_font_column_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_font_column_gap, "column_gap")
	row_font_columns.add_child(spin_font_column_gap)

func _on_font_family_selected(idx: int) -> void:
	if _syncing: return
	var font_name: String = opt_font_family.get_item_text(idx)
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("font_family", font_name)

func _on_font_weight_selected(idx: int) -> void:
	if _syncing: return
	var weight_name: String = opt_font_weight.get_item_text(idx).to_lower()
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		var w_val: int = 400
		var is_it: bool = false
		match weight_name:
			"medium": w_val = 500
			"bold": w_val = 700
			"italic":
				w_val = 400
				is_it = true
		ic.apply("font_weight", w_val)
		ic.apply("font_italic", is_it)

func _on_font_size_changed(val: float) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("font_size", val)

func _set_text_align(align_val: String) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("text_align", align_val)
	_sync_text_align_buttons(align_val)

func _sync_text_align_buttons(align_val: String) -> void:
	if is_instance_valid(btn_align_left):
		btn_align_left.modulate = _C_ACCENT if align_val == "left" else Color.WHITE
	if is_instance_valid(btn_align_center):
		btn_align_center.modulate = _C_ACCENT if align_val == "center" else Color.WHITE
	if is_instance_valid(btn_align_right):
		btn_align_right.modulate = _C_ACCENT if align_val == "right" else Color.WHITE

# ── SECCIONES PARAMÉTRICAS (SECCIÓN 15, 16, 17) ──
func _build_parametric_circle_section() -> void:
	sec_parametric_circle = VBoxContainer.new()
	sec_parametric_circle.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_parametric_circle)

	sec_parametric_circle.add_child(_create_section_header("ELLIPSE GEOMETRY"))

	var row_mode := HBoxContainer.new()
	row_mode.add_theme_constant_override("separation", 4)
	sec_parametric_circle.add_child(row_mode)

	opt_circle_mode = OptionButton.new()
	opt_circle_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_circle_mode.custom_minimum_size = Vector2(0, 22)
	opt_circle_mode.focus_mode = Control.FOCUS_NONE
	opt_circle_mode.add_theme_font_size_override("font_size", 10)
	opt_circle_mode.add_item("Completo")
	opt_circle_mode.add_item("Arco")
	opt_circle_mode.add_item("Sector / Pie")
	opt_circle_mode.add_item("Cuerda")
	opt_circle_mode.add_item("Anillo / Donut")
	_style_option_button(opt_circle_mode)
	opt_circle_mode.item_selected.connect(func(idx: int):
		var modes: Array[String] = ["whole", "arc", "pie", "chord", "donut"]
		var m: String = modes[idx] if idx < modes.size() else "whole"
		_set_circle_param("shape_mode", m)
		_update_circle_mode_fields()
	)
	row_mode.add_child(opt_circle_mode)

	var row_angles := HBoxContainer.new()
	row_angles.add_theme_constant_override("separation", 4)
	sec_parametric_circle.add_child(row_angles)

	spin_circle_start_angle = NumericField.new("Start", "°", 0.0, 360.0, 1.0)
	spin_circle_start_angle.value = 0.0
	spin_circle_start_angle.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_circle_start_angle, "start_angle_deg")
	row_angles.add_child(spin_circle_start_angle)

	spin_circle_end_angle = NumericField.new("End", "°", 0.0, 360.0, 1.0)
	spin_circle_end_angle.value = 360.0
	spin_circle_end_angle.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_circle_end_angle, "end_angle_deg")
	row_angles.add_child(spin_circle_end_angle)

	var row_inner := HBoxContainer.new()
	row_inner.add_theme_constant_override("separation", 4)
	sec_parametric_circle.add_child(row_inner)

	spin_circle_inner_radius = NumericField.new("Inner", "%", 1.0, 95.0, 1.0)
	spin_circle_inner_radius.value = 50.0
	spin_circle_inner_radius.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_circle_inner_radius, "inner_radius_ratio", 0.01)
	row_inner.add_child(spin_circle_inner_radius)

func _build_parametric_star_section() -> void:
	sec_parametric_star = VBoxContainer.new()
	sec_parametric_star.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_parametric_star)

	sec_parametric_star.add_child(_create_section_header("STAR GEOMETRY"))

	var row_pts_ratio := HBoxContainer.new()
	row_pts_ratio.add_theme_constant_override("separation", 4)
	sec_parametric_star.add_child(row_pts_ratio)

	spin_star_points = NumericField.new("Points", "", 3.0, 64.0, 1.0)
	spin_star_points.value = 5.0
	spin_star_points.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_star_points, "points_count", 1.0, true)
	row_pts_ratio.add_child(spin_star_points)

	spin_star_inner_radius = NumericField.new("Ratio", "%", 5.0, 95.0, 1.0)
	spin_star_inner_radius.value = 38.2
	spin_star_inner_radius.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_star_inner_radius, "inner_radius_ratio", 0.01)
	row_pts_ratio.add_child(spin_star_inner_radius)

	var row_round := HBoxContainer.new()
	row_round.add_theme_constant_override("separation", 4)
	sec_parametric_star.add_child(row_round)

	spin_star_corner_radius = NumericField.new("Round", " px", 0.0, 50.0, 1.0)
	spin_star_corner_radius.adaptive_step = true
	spin_star_corner_radius.value = 0.0
	spin_star_corner_radius.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_star_corner_radius, "corner_radius")
	row_round.add_child(spin_star_corner_radius)

func _build_parametric_rect_section() -> void:
	sec_parametric_rect = VBoxContainer.new()
	sec_parametric_rect.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_parametric_rect)

	sec_parametric_rect.add_child(_create_section_header("CORNER RADIUS"))

	var row_radius := HBoxContainer.new()
	row_radius.add_theme_constant_override("separation", 4)
	sec_parametric_rect.add_child(row_radius)

	spin_rect_corner_radius = NumericField.new("Radius", " px", 0.0, 500.0, 1.0)
	spin_rect_corner_radius.adaptive_step = true
	spin_rect_corner_radius.value = 0.0
	spin_rect_corner_radius.custom_minimum_size = Vector2(80, 22)
	_bind_live_param(spin_rect_corner_radius, "corner_radius")
	row_radius.add_child(spin_rect_corner_radius)

var sec_parametric_polygon: VBoxContainer
var spin_poly_sides: NumericField
var spin_poly_radius: NumericField
var _row_poly_sides: HBoxContainer
## prop -> {shape: value before the drag}, while a parametric field is scrubbed
var _live_before: Dictionary = {}

func _build_parametric_polygon_section() -> void:
	sec_parametric_polygon = VBoxContainer.new()
	sec_parametric_polygon.add_theme_constant_override("separation", 4)
	sec_parametric_polygon.visible = false
	content_container.add_child(sec_parametric_polygon)
	sec_parametric_polygon.add_child(_create_section_header("POLYGON"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	sec_parametric_polygon.add_child(row)
	_row_poly_sides = row

	spin_poly_sides = NumericField.new("Sides", "", 3.0, 64.0, 1.0)
	spin_poly_sides.value = 5.0
	spin_poly_sides.custom_minimum_size = Vector2(80, 22)
	spin_poly_sides.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_poly_sides, "sides", 1.0, true)
	row.add_child(spin_poly_sides)

	spin_poly_radius = NumericField.new("Round", " px", 0.0, 200.0, 1.0)
	spin_poly_radius.value = 0.0
	spin_poly_radius.custom_minimum_size = Vector2(80, 22)
	spin_poly_radius.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_live_param(spin_poly_radius, "corner_radius")
	sec_parametric_polygon.add_child(spin_poly_radius)

func _sync_polygon_controls(shape: VectorPolygon) -> void:
	_syncing = true
	# Only regular polygons have a side count to edit; on a free-form polygon
	# changing it would replace the drawn shape.
	if is_instance_valid(_row_poly_sides):
		_row_poly_sides.visible = shape.is_regular
	if is_instance_valid(spin_poly_sides):
		spin_poly_sides.value = float(shape.sides)
	if is_instance_valid(spin_poly_radius):
		spin_poly_radius.value = shape.corner_radius
	_syncing = false

## Parametric fields: a click/typed value is one undo step; while dragging the
## figure updates live and a single undo step is recorded on release (instead
## of one per pixel of scrubbing).
func _bind_live_param(field: NumericField, prop: String, p_scale: float = 1.0, as_int: bool = false) -> void:
	var to_value := func(v: float) -> Variant:
		var x := v * p_scale
		if as_int:
			return int(round(x))
		return x
	field.drag_started.connect(func():
		var ic = get_node_or_null("/root/InspectorCore")
		if ic == null:
			return
		var before := {}
		for sh in ic.selection():
			before[sh] = ic._read(sh, prop)
		_live_before[prop] = before
	)
	field.value_changed.connect(func(v: float):
		if _syncing:
			return
		var ic = get_node_or_null("/root/InspectorCore")
		if ic == null:
			return
		if _live_before.has(prop):
			for sh in ic.selection():
				ic._write(sh, prop, to_value.call(v))
			ic._post_write()
		else:
			ic.apply(prop, to_value.call(v))
		if prop == "shape_mode":
			_update_circle_mode_fields()
	)
	field.drag_ended.connect(func():
		var ic = get_node_or_null("/root/InspectorCore")
		if ic and _live_before.has(prop):
			ic.commit_live(prop, _live_before[prop])
		_live_before.erase(prop)
	)

## Start/end only matter for arc, pie and chord; the inner ratio only for donut.
func _update_circle_mode_fields() -> void:
	if not is_instance_valid(opt_circle_mode):
		return
	var modes: Array[String] = ["whole", "arc", "pie", "chord", "donut"]
	var mode: String = modes[clampi(opt_circle_mode.selected, 0, modes.size() - 1)]
	var angles := mode in ["arc", "pie", "chord"]
	if is_instance_valid(spin_circle_start_angle):
		spin_circle_start_angle.get_parent().visible = angles
	if is_instance_valid(spin_circle_inner_radius):
		spin_circle_inner_radius.get_parent().visible = mode == "donut"

func _set_circle_param(param: String, val: Variant) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(param, val)

func _set_star_param(param: String, val: Variant) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(param, val)

func _set_rect_param(param: String, val: Variant) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(param, val)

func _sync_circle_controls(shape: VectorCircle) -> void:
	_syncing = true
	var modes: Array[String] = ["whole", "arc", "pie", "chord", "donut"]
	var idx: int = modes.find(shape.shape_mode)
	if idx >= 0 and is_instance_valid(opt_circle_mode):
		opt_circle_mode.selected = idx
	if is_instance_valid(spin_circle_start_angle):
		spin_circle_start_angle.value = shape.start_angle_deg
	if is_instance_valid(spin_circle_end_angle):
		spin_circle_end_angle.value = shape.end_angle_deg
	if is_instance_valid(spin_circle_inner_radius):
		spin_circle_inner_radius.value = shape.inner_radius_ratio * 100.0
	_syncing = false
	_update_circle_mode_fields()

func _sync_star_controls(shape: VectorStar) -> void:
	_syncing = true
	if is_instance_valid(spin_star_points):
		spin_star_points.value = float(shape.points_count)
	if is_instance_valid(spin_star_inner_radius):
		spin_star_inner_radius.value = shape.inner_radius_ratio * 100.0
	if is_instance_valid(spin_star_corner_radius):
		spin_star_corner_radius.value = shape.corner_radius
	_syncing = false

func _sync_rect_controls(shape: VectorRectangle) -> void:
	_syncing = true
	if is_instance_valid(spin_rect_corner_radius):
		spin_rect_corner_radius.value = shape.corner_radius
	_syncing = false

func _build_3d_model_section() -> void:
	sec_3d_model = VBoxContainer.new()
	sec_3d_model.add_theme_constant_override("separation", 6)
	content_container.add_child(sec_3d_model)

	sec_3d_model.add_child(_create_section_header("3D MODEL"))

	var row_file := HBoxContainer.new()
	row_file.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_file)

	lbl_3d_path = Label.new()
	lbl_3d_path.text = "Cubo (básico)"
	lbl_3d_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_3d_path.add_theme_font_size_override("font_size", 10)
	lbl_3d_path.add_theme_color_override("font_color", _C_TEXT)
	lbl_3d_path.clip_text = true
	row_file.add_child(_wrap_input_pill(lbl_3d_path))

	# Vector → 3D: profundidad, bisel y material (solo en los modelos que salen
	# de un vector; las filas se ocultan solas en un .glb).
	sec_3d_model.add_child(InspectorExtraProps.create(["extrude_depth", "extrude_bevel", "extrude_material"], "Extrude3D"))
	btn_3d_change_file = _create_chip_button("📂", "Cambiar archivo 3D (.glb / .gltf)", Vector2(24, 24))
	btn_3d_change_file.pressed.connect(_on_change_3d_file_pressed)
	row_file.add_child(btn_3d_change_file)

	var row_rot_xy := HBoxContainer.new()
	row_rot_xy.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_rot_xy)

	spin_3d_rot_x = NumericField.new("Rot X", "°", -360.0, 360.0, 1.0)
	spin_3d_rot_x.custom_minimum_size = Vector2(80, 22)
	spin_3d_rot_x.value_changed.connect(func(v: float): _set_3d_param("model_rotation_x", v))
	row_rot_xy.add_child(spin_3d_rot_x)

	spin_3d_rot_y = NumericField.new("Rot Y", "°", -360.0, 360.0, 1.0)
	spin_3d_rot_y.custom_minimum_size = Vector2(80, 22)
	spin_3d_rot_y.value_changed.connect(func(v: float): _set_3d_param("model_rotation_y", v))
	row_rot_xy.add_child(spin_3d_rot_y)

	var row_rot_z_fov := HBoxContainer.new()
	row_rot_z_fov.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_rot_z_fov)

	spin_3d_rot_z = NumericField.new("Rot Z", "°", -360.0, 360.0, 1.0)
	spin_3d_rot_z.custom_minimum_size = Vector2(80, 22)
	spin_3d_rot_z.value_changed.connect(func(v: float): _set_3d_param("model_rotation_z", v))
	row_rot_z_fov.add_child(spin_3d_rot_z)

	spin_3d_fov = NumericField.new("FOV", "°", 10.0, 120.0, 1.0)
	spin_3d_fov.custom_minimum_size = Vector2(80, 22)
	spin_3d_fov.value = 45.0
	spin_3d_fov.value_changed.connect(func(v: float): _set_3d_param("camera_fov", v))
	row_rot_z_fov.add_child(spin_3d_fov)

	var row_cam_light := HBoxContainer.new()
	row_cam_light.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_cam_light)

	spin_3d_distance = NumericField.new("Dist", "", 0.2, 50.0, 0.1)
	spin_3d_distance.custom_minimum_size = Vector2(80, 22)
	spin_3d_distance.value = 3.5
	spin_3d_distance.value_changed.connect(func(v: float): _set_3d_param("camera_distance", v))
	row_cam_light.add_child(spin_3d_distance)

	spin_3d_light_energy = NumericField.new("Luz", "", 0.0, 10.0, 0.1)
	spin_3d_light_energy.custom_minimum_size = Vector2(80, 22)
	spin_3d_light_energy.value = 1.2
	spin_3d_light_energy.value_changed.connect(func(v: float): _set_3d_param("light_energy", v))
	row_cam_light.add_child(spin_3d_light_energy)

	# ── Iluminación: esquema, sombras, ambiente y color de la luz principal ──
	var row_light := HBoxContainer.new()
	row_light.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_light)
	opt_3d_preset = OptionButton.new()
	opt_3d_preset.name = "LightPreset"
	opt_3d_preset.tooltip_text = "Esquema de luces (Alt + arrastrar sobre el modelo gira la luz)"
	opt_3d_preset.focus_mode = Control.FOCUS_NONE
	opt_3d_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_3d_preset.add_theme_font_size_override("font_size", 10)
	for preset in VectorModel3D.LIGHT_PRESETS.keys():
		opt_3d_preset.add_item(String(preset))
	opt_3d_preset.item_selected.connect(func(i: int): _set_3d_param("light_preset", opt_3d_preset.get_item_text(i)))
	row_light.add_child(opt_3d_preset)
	chk_3d_shadows = CheckBox.new()
	chk_3d_shadows.name = "Shadows"
	chk_3d_shadows.text = "Sombras"
	chk_3d_shadows.focus_mode = Control.FOCUS_NONE
	chk_3d_shadows.button_pressed = true
	chk_3d_shadows.add_theme_font_size_override("font_size", 10)
	chk_3d_shadows.toggled.connect(func(on: bool): _set_3d_param("model_shadows", on))
	row_light.add_child(chk_3d_shadows)

	var row_amb := HBoxContainer.new()
	row_amb.add_theme_constant_override("separation", 4)
	sec_3d_model.add_child(row_amb)
	spin_3d_ambient = NumericField.new("Amb", "", 0.0, 4.0, 0.1)
	spin_3d_ambient.custom_minimum_size = Vector2(80, 22)
	spin_3d_ambient.value = 1.0
	spin_3d_ambient.tooltip_text = "Luz ambiente (cielo)"
	spin_3d_ambient.value_changed.connect(func(v: float): _set_3d_param("ambient_energy", v))
	row_amb.add_child(spin_3d_ambient)
	cpb_3d_light_color = ColorPickerButton.new()
	cpb_3d_light_color.name = "LightColor"
	cpb_3d_light_color.color = Color.WHITE
	cpb_3d_light_color.tooltip_text = "Color de la luz principal"
	cpb_3d_light_color.custom_minimum_size = Vector2(36, 22)
	cpb_3d_light_color.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cpb_3d_light_color.color_changed.connect(func(c: Color): _set_3d_param("light_color", c))
	row_amb.add_child(cpb_3d_light_color)

	# ── Vistas rápidas (como el teclado numérico de Blender) ──
	var row_views := HFlowContainer.new()
	row_views.add_theme_constant_override("h_separation", 3)
	row_views.add_theme_constant_override("v_separation", 3)
	sec_3d_model.add_child(row_views)
	for v in [["Frente", "front", "1"], ["Derecha", "right", "3"], ["Arriba", "top", "7"], ["Iso", "iso", "9"]]:
		var vb := _create_chip_button(v[0], tr("Vista: %s (tecla %s; Ctrl = opuesta)") % [tr(String(v[0])), v[2]], Vector2(0, 22))
		vb.pressed.connect(_on_3d_view.bind(v[1]))
		row_views.add_child(vb)
	btn_3d_ortho = _create_chip_button("Orto", "Perspectiva / ortográfica (tecla 5)", Vector2(0, 22))
	btn_3d_ortho.toggle_mode = true
	btn_3d_ortho.toggled.connect(func(on: bool): _set_3d_param("camera_ortho", on))
	row_views.add_child(btn_3d_ortho)
	var bf := _create_chip_button("Encuadrar", "Centrar y encuadrar el modelo (tecla F)", Vector2(0, 22))
	bf.pressed.connect(_on_3d_view.bind("frame"))
	row_views.add_child(bf)

	btn_3d_reset_view = _create_chip_button("Restablecer vista 3D", "Restablecer rotacion orbital y distancia de camara", Vector2(0, 24))
	btn_3d_reset_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_3d_reset_view.pressed.connect(_on_3d_reset_view_pressed)
	sec_3d_model.add_child(btn_3d_reset_view)

	var hint_lbl := Label.new()
	hint_lbl.text = "Tip: Doble clic en el lienzo para rotar y zoom con el ratón."
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.add_theme_font_size_override("font_size", 9)
	hint_lbl.add_theme_color_override("font_color", _C_MUTED)
	sec_3d_model.add_child(hint_lbl)

## Vistas rápidas sobre los modelos 3D seleccionados (la vista se guarda
## con el proyecto, pero no es un paso de deshacer, como en Blender).
func _on_3d_view(view_name: String) -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var sel: Array = ic.selection()
	for s in sel:
		if s is VectorModel3D:
			if view_name == "frame":
				# La distancia es una propiedad del Inspector: con deshacer.
				if sel.size() == 1 and ic.has_method("apply"):
					ic.apply("camera_distance", s.frame_distance())
				s.frame_model()
			else:
				s.set_view(view_name)

func _set_3d_param(param: String, val: Variant) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(param, val)

func _on_change_3d_file_pressed() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.glb ; Modelos 3D GLB (*.glb)", "*.gltf ; Modelos 3D GLTF (*.gltf)"])
	fd.title = "Seleccionar Modelo 3D"
	fd.file_selected.connect(func(path: String):
		_set_3d_param("model_path", path)
		if is_instance_valid(lbl_3d_path):
			lbl_3d_path.text = path.get_file()
		fd.queue_free()
	)
	fd.canceled.connect(func(): fd.queue_free())
	var root := get_tree().root if get_tree() else null
	if root:
		root.add_child(fd)
		fd.popup_centered_ratio(0.7)

func _on_3d_reset_view_pressed() -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("selection"):
		var sel: Array = ic.selection().filter(func(s): return is_instance_valid(s) and s.has_method("reset_view"))
		load("res://script_gdscript/shapes/VectorModel3D.gd").reset_view_undoable(sel)
		for s in sel:
			_sync_3d_controls(s)

## Origen del modelo: su archivo, «Desde vector» o el cubo de ejemplo.
func _model_source_text(model) -> String:
	if model.has_method("is_extruded") and model.is_extruded():
		return tr("Desde vector (extrusión)")
	var mp: String = model.model_path if "model_path" in model else ""
	return mp.get_file() if not mp.is_empty() else tr("Cubo (básico)")

func _sync_3d_controls(model) -> void:
	_syncing = true
	if is_instance_valid(lbl_3d_path):
		lbl_3d_path.text = _model_source_text(model)
	if is_instance_valid(spin_3d_rot_x) and "model_rotation" in model:
		spin_3d_rot_x.value = model.model_rotation.x
	if is_instance_valid(spin_3d_rot_y) and "model_rotation" in model:
		spin_3d_rot_y.value = model.model_rotation.y
	if is_instance_valid(spin_3d_rot_z) and "model_rotation" in model:
		spin_3d_rot_z.value = model.model_rotation.z
	if is_instance_valid(spin_3d_fov) and "camera_fov" in model:
		spin_3d_fov.value = model.camera_fov
	if is_instance_valid(spin_3d_distance) and "camera_distance" in model:
		spin_3d_distance.value = model.camera_distance
	if is_instance_valid(spin_3d_light_energy) and "light_energy" in model:
		spin_3d_light_energy.value = model.light_energy
	_sync_3d_light_controls(model.light_preset, model.model_shadows, model.ambient_energy, model.light_color, model.camera_ortho)
	_syncing = false

func _sync_3d_light_controls(preset: String, shadows: bool, ambient: float, color: Color, ortho: bool) -> void:
	if is_instance_valid(opt_3d_preset):
		for i in opt_3d_preset.item_count:
			if opt_3d_preset.get_item_text(i) == preset:
				opt_3d_preset.select(i)
	if is_instance_valid(chk_3d_shadows):
		chk_3d_shadows.set_pressed_no_signal(shadows)
	if is_instance_valid(spin_3d_ambient):
		spin_3d_ambient.value = ambient
	if is_instance_valid(cpb_3d_light_color):
		cpb_3d_light_color.color = color
	if is_instance_valid(btn_3d_ortho):
		btn_3d_ortho.set_pressed_no_signal(ortho)


# ── SECCIÓN RELLENO (FILL) ──
func _build_fill_section() -> void:
	sec_fill = VBoxContainer.new()
	sec_fill.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_fill)

	sec_fill.add_child(_create_section_header("FILL", func(): _on_fill_color_changed(Color.WHITE)))

	# Fila compacta: Muestra + HEX + Opacidad + Ojo + Menos
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	sec_fill.add_child(row)

	picker_fill = ColorSwatchButton.new(Color.WHITE)
	_style_color_picker(picker_fill)
	picker_fill.color_changed.connect(_on_fill_color_changed)
	picker_fill.pressed.connect(func(): _open_color_popover("fill", picker_fill))
	row.add_child(picker_fill)

	lbl_fill_hex = Label.new()
	lbl_fill_hex.text = "#FFFFFF"
	lbl_fill_hex.add_theme_font_size_override("font_size", 11)
	lbl_fill_hex.add_theme_color_override("font_color", _C_TEXT)
	lbl_fill_hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_wrap_input_pill(lbl_fill_hex))

	var btn_eye := _create_chip_button("👁", "Alternar relleno", Vector2(24, 24))
	btn_eye.pressed.connect(func(): _toggle_paint("fill_color"))
	row.add_child(btn_eye)

	var btn_minus := _create_chip_button("−", "Quitar relleno", Vector2(24, 24))
	btn_minus.pressed.connect(func(): _on_fill_color_changed(Color(1, 1, 1, 0)))
	row.add_child(btn_minus)

# ── SECCIÓN TRAZO (STROKE) ──
func _build_stroke_section() -> void:
	sec_stroke = VBoxContainer.new()
	sec_stroke.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_stroke)

	sec_stroke.add_child(_create_section_header("STROKE", func(): _on_stroke_width_changed(1.0)))

	# Fila compacta: Muestra + Grosor + Alineación + Ojo + Menos
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	sec_stroke.add_child(row)

	picker_stroke = ColorSwatchButton.new(Color.BLACK)
	_style_color_picker(picker_stroke)
	picker_stroke.color_changed.connect(_on_stroke_color_changed)
	picker_stroke.pressed.connect(func(): _open_color_popover("stroke", picker_stroke))
	row.add_child(picker_stroke)

	spin_stroke_width = NumericField.new("", " px", 0.0, 500.0, 0.5)
	spin_stroke_width.adaptive_step = true   # hasta 0,005 (mucho zoom)
	spin_stroke_width.value = 1.0
	spin_stroke_width.custom_minimum_size = Vector2(62, 24)
	spin_stroke_width.value_changed.connect(_on_stroke_width_changed)
	row.add_child(spin_stroke_width)

	opt_stroke_align = OptionButton.new()
	opt_stroke_align.add_item("Center")
	opt_stroke_align.add_item("Inside")
	opt_stroke_align.add_item("Outside")
	opt_stroke_align.custom_minimum_size = Vector2(68, 24)
	opt_stroke_align.focus_mode = Control.FOCUS_NONE
	opt_stroke_align.add_theme_font_size_override("font_size", 9)
	_style_option_button(opt_stroke_align)
	# Antes no estaba conectado: elegir Interior/Exterior no hacía nada.
	opt_stroke_align.item_selected.connect(func(i: int) -> void:
		if _syncing: return
		var ic = get_node_or_null("/root/InspectorCore")
		if ic: ic.apply("stroke_align", i))
	row.add_child(opt_stroke_align)

	var btn_eye := _create_chip_button("👁", "Alternar trazo", Vector2(24, 24))
	btn_eye.pressed.connect(func(): _toggle_paint("stroke_color"))
	row.add_child(btn_eye)

	var btn_minus := _create_chip_button("−", "Quitar trazo", Vector2(24, 24))
	btn_minus.pressed.connect(func(): _on_stroke_width_changed(0.0))
	row.add_child(btn_minus)

# ── SECCIÓN EFECTOS ──
func _build_effects_section() -> void:
	sec_effects = VBoxContainer.new()
	sec_effects.add_theme_constant_override("separation", 4)
	content_container.add_child(sec_effects)

	sec_effects.add_child(_create_section_header("EFFECTS", func(): _on_shadow_toggle_pressed()))

	# Fila compacta: Nombre de efecto + Ajustes + Ojo + Menos
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	sec_effects.add_child(row)

	btn_shadow_toggle = _create_chip_button(tr("▨ Drop Shadow"), "Alternar sombra suave", Vector2(0, 24))
	btn_shadow_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_shadow_toggle.pressed.connect(_on_shadow_toggle_pressed)
	row.add_child(btn_shadow_toggle)

	var btn_cfg := _create_chip_button("⚙", "Ajustes de sombra", Vector2(24, 24))
	row.add_child(btn_cfg)

	var btn_eye := _create_chip_button("👁", "Alternar sombra", Vector2(24, 24))
	btn_eye.pressed.connect(_on_shadow_toggle_pressed)
	row.add_child(btn_eye)

	var btn_minus := _create_chip_button("−", "Quitar sombra", Vector2(24, 24))
	btn_minus.pressed.connect(func():
		if _has_shadow: _on_shadow_toggle_pressed()
	)
	row.add_child(btn_minus)

	var resp_sec: Control = preload("res://script_gdscript/ui/components/responsive_deform_section.gd").new()
	content_container.add_child(resp_sec)

# ── SECCIÓN EXPORTAR (CONSOLIDADA AL FINAL) ──
func _build_export_section() -> void:
	sec_export = VBoxContainer.new()
	sec_export.add_theme_constant_override("separation", 6)
	content_container.add_child(sec_export)

	sec_export.add_child(_create_section_header("EXPORT", func(): _on_export_selection_pressed()))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	sec_export.add_child(row)

	opt_export_format = OptionButton.new()
	opt_export_format.add_item("PNG")
	opt_export_format.add_item("SVG")
	opt_export_format.add_item("JPG")
	opt_export_format.add_item("PDF")
	opt_export_format.custom_minimum_size = Vector2(62, 24)
	opt_export_format.focus_mode = Control.FOCUS_NONE
	opt_export_format.add_theme_font_size_override("font_size", 10)
	_style_option_button(opt_export_format)
	row.add_child(opt_export_format)

	btn_export_selection = _create_chip_button(tr("Export"), "Exportar seleccion activa", Vector2(0, 24))
	btn_export_selection.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_export_selection.pressed.connect(_on_export_selection_pressed)
	row.add_child(btn_export_selection)

# ── HELPERS DE ESTILOS DE COMPONENTES ──
func _style_input_pill(pc: PanelContainer) -> void:
	if not is_instance_valid(pc):
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = _C_BG_INPUT
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	sb.border_color = _C_BORDER_INPUT
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)

func _wrap_input_pill(inner: Control) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pill_panels.append(pc)
	_style_input_pill(pc)
	pc.add_child(inner)
	return pc

func _style_spinbox(sb: Variant) -> void:
	if not is_instance_valid(sb):
		return
	if sb.has_method("get_line_edit"):
		var le = sb.get_line_edit()
		if is_instance_valid(le):
			le.add_theme_font_size_override("font_size", 10)
			le.add_theme_color_override("font_color", _C_TEXT)
			var sbf := StyleBoxFlat.new()
			sbf.bg_color = _C_BG_INPUT
			sbf.set_corner_radius_all(4)
			sbf.set_border_width_all(1)
			sbf.border_color = _C_BORDER_INPUT
			sbf.content_margin_left = 6
			sbf.content_margin_right = 6
			sbf.content_margin_top = 2
			sbf.content_margin_bottom = 2
			le.add_theme_stylebox_override("normal", sbf)
			le.add_theme_stylebox_override("focus", sbf)

func _style_color_picker(cp: Button) -> void:
	cp.focus_mode = Control.FOCUS_NONE
	var sbf := StyleBoxFlat.new()
	sbf.set_corner_radius_all(4)
	sbf.set_border_width_all(1)
	sbf.border_color = _C_BORDER_INPUT
	sbf.draw_center = false
	sbf.content_margin_left = 2
	sbf.content_margin_right = 2
	sbf.content_margin_top = 2
	sbf.content_margin_bottom = 2
	cp.add_theme_stylebox_override("normal", sbf)
	cp.add_theme_stylebox_override("hover", sbf)

func _style_option_button(opt: OptionButton) -> void:
	if not is_instance_valid(opt):
		return
	var sbf := StyleBoxFlat.new()
	sbf.bg_color = _C_BG_INPUT
	sbf.set_corner_radius_all(4)
	sbf.set_border_width_all(1)
	sbf.border_color = _C_BORDER_INPUT
	sbf.content_margin_left = 8
	sbf.content_margin_right = 6
	sbf.content_margin_top = 2
	sbf.content_margin_bottom = 2

	var hover_sbf := sbf.duplicate() as StyleBoxFlat
	hover_sbf.bg_color = Color(0.88, 0.88, 0.91, 1.0) if _C_TEXT.v < 0.5 else Color(0.24, 0.24, 0.26, 1.0)

	var press_sbf := sbf.duplicate() as StyleBoxFlat
	press_sbf.bg_color = Color(0.82, 0.82, 0.86, 1.0) if _C_TEXT.v < 0.5 else Color(0.30, 0.30, 0.32, 1.0)
	press_sbf.border_color = _C_ACCENT

	opt.add_theme_stylebox_override("normal", sbf)
	opt.add_theme_stylebox_override("hover", hover_sbf)
	opt.add_theme_stylebox_override("pressed", press_sbf)
	opt.add_theme_stylebox_override("focus", sbf)
	opt.add_theme_stylebox_override("disabled", sbf)

	opt.add_theme_color_override("font_color", _C_TEXT)
	opt.add_theme_color_override("font_hover_color", _C_TEXT)
	opt.add_theme_color_override("font_pressed_color", _C_TEXT)
	opt.add_theme_color_override("font_focus_color", _C_TEXT)
	opt.add_theme_color_override("font_disabled_color", _C_MUTED)

	var pop := opt.get_popup()
	if is_instance_valid(pop):
		var pop_sb := StyleBoxFlat.new()
		var is_light: bool = _C_TEXT.v < 0.5
		pop_sb.bg_color = Color(0.98, 0.98, 0.99, 1.0) if is_light else Color(0.14, 0.14, 0.16, 1.0)
		pop_sb.border_color = _C_BORDER_INPUT
		pop_sb.set_border_width_all(1)
		pop_sb.set_corner_radius_all(6)
		pop_sb.content_margin_left = 6
		pop_sb.content_margin_right = 6
		pop_sb.content_margin_top = 4
		pop_sb.content_margin_bottom = 4
		pop_sb.shadow_color = Color(0, 0, 0, 0.12 if is_light else 0.40)
		pop_sb.shadow_size = 8
		pop_sb.shadow_offset = Vector2(0, 3)
		pop.add_theme_stylebox_override("panel", pop_sb)

		var pop_hov := StyleBoxFlat.new()
		pop_hov.bg_color = Color(_C_ACCENT.r, _C_ACCENT.g, _C_ACCENT.b, 0.18 if is_light else 0.35)
		pop_hov.set_corner_radius_all(4)
		pop.add_theme_stylebox_override("hover", pop_hov)

		pop.add_theme_color_override("font_color", _C_TEXT)
		pop.add_theme_color_override("font_hover_color", _C_TEXT)
		pop.add_theme_color_override("font_disabled_color", _C_MUTED)
		pop.add_theme_color_override("font_separator_color", _C_BORDER_INPUT)

func _update_flat_icon_button_theme(btn: Button) -> void:
	if not is_instance_valid(btn):
		return
	var tm = get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var icon_color: Color = tm.get_color(S.ICON_PRIMARY) if (tm and S) else _C_TEXT
	var hover_color: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else _C_TEXT
	var hover_bg: Color = tm.get_color(S.INPUT_HOVER) if (tm and S) else (Color(0.88, 0.88, 0.91, 1.0) if _C_TEXT.v < 0.5 else Color(0.24, 0.24, 0.26, 1.0))
	var press_bg: Color = tm.get_color(S.BUTTON_PRESSED) if (tm and S) else (Color(0.82, 0.82, 0.86, 1.0) if _C_TEXT.v < 0.5 else Color(0.30, 0.30, 0.32, 1.0))

	var hover_sb := StyleBoxFlat.new()
	hover_sb.bg_color = hover_bg
	hover_sb.set_corner_radius_all(4)

	var press_sb := StyleBoxFlat.new()
	press_sb.bg_color = press_bg
	press_sb.set_corner_radius_all(4)

	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", press_sb)
	btn.add_theme_color_override("icon_normal_color", icon_color)
	btn.add_theme_color_override("icon_hover_color", hover_color)
	btn.add_theme_color_override("icon_pressed_color", _C_ACCENT)
	btn.add_theme_color_override("icon_focus_color", icon_color)
	btn.add_theme_color_override("font_color", _C_TEXT)

func _create_flat_icon_button(btn_text: String, tooltip: String, min_size: Vector2) -> Button:
	var btn := Button.new()
	btn.text = btn_text
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 10)
	_update_flat_icon_button_theme(btn)
	return btn

func _update_chip_button_theme(btn: Button) -> void:
	if not is_instance_valid(btn):
		return
	var norm_sb := StyleBoxFlat.new()
	norm_sb.bg_color = _C_BG_INPUT
	norm_sb.set_corner_radius_all(4)
	norm_sb.set_border_width_all(1)
	norm_sb.border_color = _C_BORDER_INPUT
	norm_sb.content_margin_left = 4
	norm_sb.content_margin_right = 4
	norm_sb.content_margin_top = 2
	norm_sb.content_margin_bottom = 2

	var hover_sb := norm_sb.duplicate() as StyleBoxFlat
	hover_sb.bg_color = Color(0.88, 0.88, 0.91, 1.0) if _C_TEXT.v < 0.5 else Color(0.24, 0.24, 0.26, 1.0)

	var press_sb := norm_sb.duplicate() as StyleBoxFlat
	press_sb.bg_color = Color(0.82, 0.82, 0.86, 1.0) if _C_TEXT.v < 0.5 else Color(0.30, 0.30, 0.32, 1.0)

	btn.add_theme_stylebox_override("normal", norm_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", press_sb)
	btn.add_theme_color_override("font_color", _C_TEXT)

func _create_chip_button(btn_text: String, tooltip: String, min_size: Vector2) -> Button:
	var btn := Button.new()
	btn.text = btn_text
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 10)
	_chip_buttons.append(btn)
	_update_chip_button_theme(btn)
	return btn

# ── CONEXIÓN Y EVENTOS ──
func _connect_inspector_core() -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if ic:
		if ic.has_signal("changed") and not ic.changed.is_connected(_on_inspector_changed):
			ic.changed.connect(_on_inspector_changed)
		if ic.has_signal("selection_size_changed") and not ic.selection_size_changed.is_connected(_on_selection_size_changed):
			ic.selection_size_changed.connect(_on_selection_size_changed)

	var lm = get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed") and not lm.language_changed.is_connected(_on_language_changed):
		lm.language_changed.connect(_on_language_changed)

func _on_language_changed(_locale: String) -> void:
	for lbl in find_children("", "Label", true, false):
		if lbl.has_meta("header_title_key"):
			lbl.text = _sentence(tr(String(lbl.get_meta("header_title_key"))))

func _on_align_pressed(direction: String) -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if not ic: return
	if direction == "dist_h":
		if ic.has_method("distribute"): ic.distribute("horizontal")
	elif direction == "dist_v":
		if ic.has_method("distribute"): ic.distribute("vertical")
	elif ic.has_method("align"):
		ic.align(direction)

func _on_canvas_bg_changed(color: Color) -> void:
	if is_instance_valid(lbl_canvas_hex):
		lbl_canvas_hex.text = "#" + color.to_html(false).to_upper()
	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_canvas_color_change"):
		ge.emit_safe("request_canvas_color_change", color)

func _on_fill_color_changed(color: Color) -> void:
	if is_instance_valid(lbl_fill_hex):
		lbl_fill_hex.text = "#" + color.to_html(false).to_upper()
	if not _syncing:
		var cc = get_node_or_null("/root/ColorCore")
		if cc and cc.has_method("set_color"):
			cc.set_color(color, "fill")
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("fill_color", color)

func _on_fill_opacity_changed(val: float) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("opacity", val / 100.0)

func _on_toggle_visibility_pressed() -> void:
	_current_item_visible = !_current_item_visible
	btn_toggle_visibility.text = "👁" if _current_item_visible else "Ø"
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("visible", _current_item_visible)

func _on_stroke_color_changed(color: Color) -> void:
	if not _syncing:
		var cc = get_node_or_null("/root/ColorCore")
		if cc and cc.has_method("set_color"):
			cc.set_color(color, "stroke")
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("stroke_color", color)

## Ojo de Relleno / Trazo: lo oculta (alfa 0) y lo vuelve a mostrar con el
## alfa que tenía. Antes el de relleno ocultaba el OBJETO y el de trazo no
## hacía nada.
var _paint_alpha := {}
func _toggle_paint(prop: String) -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if ic == null or ic.selection().is_empty():
		return
	var cur = ic._read(ic.selection()[0], prop)
	if not (cur is Color):
		return
	var c: Color = cur
	if c.a > 0.0:
		_paint_alpha[prop] = c.a
		c.a = 0.0
	else:
		c.a = float(_paint_alpha.get(prop, 1.0))
	ic.apply(prop, c)

func _on_stroke_width_changed(val: float) -> void:
	if _syncing: return
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("stroke_width", val)

func _on_shadow_toggle_pressed() -> void:
	_has_shadow = !_has_shadow
	btn_shadow_toggle.modulate = Color(0.7, 1.0, 0.7) if _has_shadow else Color.WHITE
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		var effects := []
		if _has_shadow:
			effects.append({"type": "drop_shadow", "offset": Vector2(0, 4), "color": Color(0, 0, 0, 0.25), "blur": 8.0})
		ic.apply("effects", effects)

func _on_export_selection_pressed() -> void:
	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_export_dialog"):
		ge.emit_safe("request_export_dialog")

func _get_selected_kind() -> String:
	var ic = get_node_or_null("/root/InspectorCore")
	if not ic or not ic.has_method("selection"):
		return "shape"
	var sel: Array = ic.selection()
	if sel.is_empty():
		return "none"
	if sel.size() > 1:
		return "multi"
	var shape = sel[0]
	if not is_instance_valid(shape):
		return "shape"
	if shape is Line2D and shape.has_meta("brush_ref"):
		return "text"   # texto en trazado: tipografía de su texto de origen
	if shape is VectorCircle:
		return "circle"
	if shape is VectorStar:
		return "star"
	if shape is VectorRectangle:
		return "rect"
	if shape.has_method("rotate_orbit") or (shape.has_meta("shape_type") and shape.get_meta("shape_type") == "3d"):
		return "model3d"
	if shape.has_meta("shape_type"):
		var st := String(shape.get_meta("shape_type"))
		if st.begins_with("text"):
			return "text"
		if st == "image":
			return "image"
		if st == "group":
			return "group"
	if shape.has_meta("is_group") or shape.name.begins_with("Group") or shape is CanvasGroup:
		return "group"
	if shape is Sprite2D or shape.has_meta("image_path"):
		return "image"
	return "shape"

## Con el panel Polígonos abierto arriba (sección Herramienta), sus campos ya
## editan en vivo la figura seleccionada: las secciones paramétricas de abajo
## (ELLIPSE GEOMETRY, STAR GEOMETRY…) repetían lo mismo dos veces.
func _dedupe_parametric() -> void:
	if not is_instance_valid(sec_tool) or not sec_tool.visible:
		return
	var poly_open := false
	for p in sec_tool.hosted_panels():
		if is_instance_valid(p) and p is PanelPolygon and (p as Control).visible:
			poly_open = not (p as PanelPolygon).targets().is_empty()
	if not poly_open:
		return
	for sec in [sec_parametric_circle, sec_parametric_star, sec_parametric_rect, sec_parametric_polygon]:
		if is_instance_valid(sec):
			sec.visible = false

## «RADIO DE ESQUINAS» repetía lo que ya hace el bloque Esquinas de DISEÑO
## (TL/TR/BL/BR con enlace para un solo valor): se oculta cuando éste se ve.
func _dedupe_corner_radius() -> void:
	if not is_instance_valid(sec_parametric_rect) or not is_instance_valid(transform_panel):
		return
	var block: Array = transform_panel.get("_corners_block") if "_corners_block" in transform_panel else []
	if not block.is_empty() and is_instance_valid(block[0]) and (block[0] as Control).visible:
		sec_parametric_rect.visible = false

# ── ACTUALIZACIÓN DE SELECCIÓN Y PROPIEDADES ──
func _on_selection_size_changed(count: int) -> void:
	_has_selection = count > 0
	_dedupe_parametric.call_deferred()
	_dedupe_corner_radius.call_deferred()
	if count == 0:
		_set_title(tr("Page"), false)
		lbl_selection.text = tr("No selection")
		if is_instance_valid(sec_canvas): sec_canvas.visible = true
		if is_instance_valid(sec_align): sec_align.visible = false
		if is_instance_valid(transform_panel): transform_panel.visible = false
		if is_instance_valid(sec_appearance): sec_appearance.visible = false
		if is_instance_valid(sec_typography): sec_typography.visible = false
		if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
		if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
		if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
		if is_instance_valid(sec_parametric_polygon): sec_parametric_polygon.visible = false
		if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
		if is_instance_valid(sec_fill): sec_fill.visible = false
		if is_instance_valid(sec_stroke): sec_stroke.visible = false
		if is_instance_valid(sec_effects): sec_effects.visible = false
		if is_instance_valid(sec_export): sec_export.visible = false
	else:
		if is_instance_valid(sec_canvas): sec_canvas.visible = false
		# El título de Relleno pasa a «Color del texto» con un texto; con
		# cualquier otra cosa vuelve a «Relleno» (antes se quedaba cambiado).
		if is_instance_valid(sec_fill) and sec_fill.get_child_count() > 0:
			var fh := sec_fill.get_child(0)
			if fh.get_child_count() > 0 and fh.get_child(0) is Label:
				(fh.get_child(0) as Label).text = _sentence(tr("FILL"))
		var kind := _get_selected_kind()
		var ic = get_node_or_null("/root/InspectorCore")
		var sel_node: Node = null
		if ic and ic.has_method("selection"):
			var sel: Array = ic.selection()
			if not sel.is_empty():
				sel_node = sel[0]

		var is_poly: bool = count == 1 and sel_node is VectorPolygon
		if is_instance_valid(sec_parametric_polygon):
			sec_parametric_polygon.visible = is_poly
		if is_poly:
			_sync_polygon_controls(sel_node)

		match kind:
			"circle":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = true
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill): sec_fill.visible = true
				if is_instance_valid(sec_stroke): sec_stroke.visible = true
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
				if sel_node is VectorCircle: _sync_circle_controls(sel_node)
			"star":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = true
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill): sec_fill.visible = true
				if is_instance_valid(sec_stroke): sec_stroke.visible = true
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
				if sel_node is VectorStar: _sync_star_controls(sel_node)
			"rect":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = true
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill): sec_fill.visible = true
				if is_instance_valid(sec_stroke): sec_stroke.visible = true
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
				if sel_node is VectorRectangle: _sync_rect_controls(sel_node)
			"model3d":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = true
				if is_instance_valid(sec_fill): sec_fill.visible = false
				if is_instance_valid(sec_stroke): sec_stroke.visible = false
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
				if sel_node: _sync_3d_controls(sel_node)
			"text":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = true
				if is_instance_valid(row_font_columns):
					var is_para: bool = sel_node != null and sel_node.has_meta("shape_type") and str(sel_node.get_meta("shape_type")) == "text_paragraph"
					row_font_columns.visible = is_para
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill):
					sec_fill.visible = true
					var hdr = sec_fill.get_child(0) if sec_fill.get_child_count() > 0 else null
					if hdr and hdr.get_child_count() > 0 and hdr.get_child(0) is Label:
						hdr.get_child(0).text = _sentence(tr("TEXT COLOR"))
				if is_instance_valid(sec_stroke): sec_stroke.visible = true
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
			"image":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill): sec_fill.visible = false
				if is_instance_valid(sec_stroke): sec_stroke.visible = false
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
			"group":
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill): sec_fill.visible = false
				if is_instance_valid(sec_stroke): sec_stroke.visible = false
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true
			_: # "shape", "multi"
				if is_instance_valid(sec_align): sec_align.visible = true
				if is_instance_valid(transform_panel): transform_panel.visible = true
				if is_instance_valid(sec_appearance): sec_appearance.visible = true
				if is_instance_valid(sec_typography): sec_typography.visible = false
				if is_instance_valid(sec_parametric_circle): sec_parametric_circle.visible = false
				if is_instance_valid(sec_parametric_star): sec_parametric_star.visible = false
				if is_instance_valid(sec_parametric_rect): sec_parametric_rect.visible = false
				if is_instance_valid(sec_3d_model): sec_3d_model.visible = false
				if is_instance_valid(sec_fill):
					sec_fill.visible = true
					var hdr = sec_fill.get_child(0) if sec_fill.get_child_count() > 0 else null
					if hdr and hdr.get_child_count() > 0 and hdr.get_child(0) is Label:
						hdr.get_child(0).text = _sentence(tr("FILL"))
				if is_instance_valid(sec_stroke): sec_stroke.visible = true
				if is_instance_valid(sec_effects): sec_effects.visible = true
				if is_instance_valid(sec_export): sec_export.visible = true

		if count == 1:
			var props: Dictionary = ic.current_props() if ic else {}
			var sname = props.get("name", {}).get("value", "Rectangle")
			_set_title(str(sname), true)
			lbl_selection.text = tr("1 object selected")
		else:
			_set_title(tr("Selection"), false)
			lbl_selection.text = tr("%d objects selected") % count

		var show_bool: bool = count > 1 or (sel_node != null and sel_node is VectorBooleanScript)
		if is_instance_valid(_boolean_header):
			_boolean_header.visible = show_bool
		if is_instance_valid(_boolean_bar_panel):
			_boolean_bar_panel.visible = show_bool

func _on_inspector_changed(props: Dictionary) -> void:
	# hay selección antes del primer fotograma: los paneles completos, ya
	if not _full_panels_done and not props.is_empty():
		ensure_full_panels()
	_syncing = true
	if is_instance_valid(picker_fill) and props.has("fill_color") and not props["fill_color"].get("mixed", false):
		var col: Color = props["fill_color"]["value"]
		picker_fill.color = col
		if is_instance_valid(lbl_fill_hex):
			lbl_fill_hex.text = "#" + col.to_html(false).to_upper()
	if is_instance_valid(spin_opacity) and props.has("opacity") and not props["opacity"].get("mixed", false):
		spin_opacity.value = float(props["opacity"]["value"]) * 100.0
	if is_instance_valid(picker_stroke) and props.has("stroke_color") and not props["stroke_color"].get("mixed", false):
		picker_stroke.color = props["stroke_color"]["value"]
	if is_instance_valid(spin_stroke_width) and props.has("stroke_width") and not props["stroke_width"].get("mixed", false):
		spin_stroke_width.value = float(props["stroke_width"]["value"])
	if is_instance_valid(opt_stroke_align) and props.has("stroke_align") and not props["stroke_align"].get("mixed", false):
		opt_stroke_align.select(clampi(int(props["stroke_align"]["value"]), 0, 2))
	if props.has("visible") and not props["visible"].get("mixed", false):
		_current_item_visible = bool(props["visible"]["value"])
		if is_instance_valid(btn_toggle_visibility):
			btn_toggle_visibility.text = "👁" if _current_item_visible else "Ø"
	if is_instance_valid(spin_font_size) and props.has("font_size") and not props["font_size"].get("mixed", false):
		spin_font_size.value = float(props["font_size"]["value"])
	if is_instance_valid(spin_font_line_spacing) and props.has("line_spacing") and not props["line_spacing"].get("mixed", false):
		spin_font_line_spacing.value = float(props["line_spacing"]["value"])
	if is_instance_valid(spin_font_letter_spacing) and props.has("letter_spacing") and not props["letter_spacing"].get("mixed", false):
		spin_font_letter_spacing.value = float(props["letter_spacing"]["value"])
	if is_instance_valid(spin_font_columns) and props.has("columns") and not props["columns"].get("mixed", false):
		spin_font_columns.value = float(props["columns"]["value"])
	if is_instance_valid(spin_font_column_gap) and props.has("column_gap") and not props["column_gap"].get("mixed", false):
		spin_font_column_gap.value = float(props["column_gap"]["value"])
	if is_instance_valid(opt_font_family) and props.has("font_family") and not props["font_family"].get("mixed", false):
		var ff: String = str(props["font_family"]["value"])
		for i in range(opt_font_family.item_count):
			if opt_font_family.get_item_text(i).to_lower() == ff.to_lower():
				opt_font_family.selected = i
				break
	if is_instance_valid(opt_font_weight) and (props.has("font_weight") or props.has("font_italic")):
		var fw: int = int(props["font_weight"]["value"]) if props.has("font_weight") and not props["font_weight"].get("mixed", false) else 400
		var fi: bool = bool(props["font_italic"]["value"]) if props.has("font_italic") and not props["font_italic"].get("mixed", false) else false
		var target_w := "Regular"
		if fi:
			target_w = "Italic"
		elif fw >= 700:
			target_w = "Bold"
		elif fw >= 500:
			target_w = "Medium"
		for i in range(opt_font_weight.item_count):
			if opt_font_weight.get_item_text(i).to_lower() == target_w.to_lower():
				opt_font_weight.selected = i
				break
	if props.has("text_align") and not props["text_align"].get("mixed", false):
		_sync_text_align_buttons(str(props["text_align"]["value"]))
	if props.has("corner_radius") and not props["corner_radius"].get("mixed", false):
		var cr: float = float(props["corner_radius"]["value"])
		if is_instance_valid(spin_rect_corner_radius):
			spin_rect_corner_radius.value = cr
		if is_instance_valid(spin_star_corner_radius):
			spin_star_corner_radius.value = cr
	if props.has("shape_mode") and not props["shape_mode"].get("mixed", false):
		var smode: String = str(props["shape_mode"]["value"])
		var modes: Array[String] = ["whole", "arc", "pie", "chord", "donut"]
		var idx: int = modes.find(smode)
		if idx >= 0 and is_instance_valid(opt_circle_mode):
			opt_circle_mode.selected = idx
	if props.has("start_angle_deg") and not props["start_angle_deg"].get("mixed", false):
		if is_instance_valid(spin_circle_start_angle):
			spin_circle_start_angle.value = float(props["start_angle_deg"]["value"])
	if props.has("end_angle_deg") and not props["end_angle_deg"].get("mixed", false):
		if is_instance_valid(spin_circle_end_angle):
			spin_circle_end_angle.value = float(props["end_angle_deg"]["value"])
	if props.has("inner_radius_ratio") and not props["inner_radius_ratio"].get("mixed", false):
		var ratio_pct: float = float(props["inner_radius_ratio"]["value"]) * 100.0
		if is_instance_valid(spin_circle_inner_radius):
			spin_circle_inner_radius.value = ratio_pct
		if is_instance_valid(spin_star_inner_radius):
			spin_star_inner_radius.value = ratio_pct
	if props.has("points_count") and not props["points_count"].get("mixed", false):
		if is_instance_valid(spin_star_points):
			spin_star_points.value = float(props["points_count"]["value"])
	if props.has("model_path") and not props["model_path"].get("mixed", false):
		var mp: String = str(props["model_path"]["value"])
		if is_instance_valid(lbl_3d_path):
			var ic3 = get_node_or_null("/root/InspectorCore")
			var sel3: Array = ic3.selection() if ic3 and ic3.has_method("selection") else []
			lbl_3d_path.text = _model_source_text(sel3[0]) if sel3.size() == 1 and is_instance_valid(sel3[0]) and "model_path" in sel3[0] else (mp.get_file() if not mp.is_empty() else tr("Cubo (básico)"))
	if props.has("model_rotation_x") and not props["model_rotation_x"].get("mixed", false):
		if is_instance_valid(spin_3d_rot_x):
			spin_3d_rot_x.value = float(props["model_rotation_x"]["value"])
	if props.has("model_rotation_y") and not props["model_rotation_y"].get("mixed", false):
		if is_instance_valid(spin_3d_rot_y):
			spin_3d_rot_y.value = float(props["model_rotation_y"]["value"])
	if props.has("model_rotation_z") and not props["model_rotation_z"].get("mixed", false):
		if is_instance_valid(spin_3d_rot_z):
			spin_3d_rot_z.value = float(props["model_rotation_z"]["value"])
	if props.has("camera_distance") and not props["camera_distance"].get("mixed", false):
		if is_instance_valid(spin_3d_distance):
			spin_3d_distance.value = float(props["camera_distance"]["value"])
	if props.has("camera_fov") and not props["camera_fov"].get("mixed", false):
		if is_instance_valid(spin_3d_fov):
			spin_3d_fov.value = float(props["camera_fov"]["value"])
	if props.has("light_energy") and not props["light_energy"].get("mixed", false):
		if is_instance_valid(spin_3d_light_energy):
			spin_3d_light_energy.value = float(props["light_energy"]["value"])
	if props.has("light_preset"):
		_sync_3d_light_controls(String(props["light_preset"]["value"]), bool(props.get("model_shadows", {}).get("value", true)),
			float(props.get("ambient_energy", {}).get("value", 1.0)), props.get("light_color", {}).get("value", Color.WHITE),
			bool(props.get("camera_ortho", {}).get("value", false)))
	_syncing = false

func _update_from_inspector() -> void:
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("current_props"):
		_on_inspector_changed(ic.current_props())
		if ic.has_method("selection"):
			_on_selection_size_changed(ic.selection().size())

func set_density(dense: bool) -> void:
	_is_dense = dense
	# (el ancho lo fija el lateral: 280 en Modern y Pro; aquí solo el mínimo)
	custom_minimum_size = Vector2(240, 0)
	if is_instance_valid(content_container):
		# aire entre secciones (con la línea en medio): antes 10 px y la línea
		# quedaba pegada al final de la sección de arriba
		content_container.add_theme_constant_override("separation", SECTION_GAP - 6 if dense else SECTION_GAP)
		content_container.queue_redraw()

# ── GESTIÓN DEL POPOVER DE COLOR (PICKERCOLOR DE SMART) ──
func _ensure_color_popover() -> void:
	if is_instance_valid(_color_popover):
		return
	_color_popover = PanelContainer.new()
	_color_popover.top_level = true
	_color_popover.visible = false
	_color_popover.z_index = 250

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.98, 0.98, 0.99, 1.0) if _C_TEXT.v < 0.5 else Color(0.14, 0.14, 0.15, 1.0)
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(1)
	sb.border_color = _C_BORDER_INPUT
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_color_popover.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_color_popover.add_child(vbox)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_popover_header_title = Label.new()
	_color_popover_header_title.text = "Color"
	_color_popover_header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_popover_header_title.add_theme_font_size_override("font_size", 11)
	_color_popover_header_title.add_theme_color_override("font_color", _C_MUTED)
	header.add_child(_color_popover_header_title)

	var btn_close := _create_chip_button("✕", "Cerrar", Vector2(20, 20))
	btn_close.pressed.connect(func(): _color_popover.visible = false)
	header.add_child(btn_close)
	vbox.add_child(header)

	var scene := load("res://scenes/ui/pickr_color_tool.tscn")
	if scene:
		_pickr_instance = scene.instantiate() as GestorColor
		vbox.add_child(_pickr_instance)
		if _pickr_instance and _pickr_instance.has_signal("color_actualizado"):
			_pickr_instance.color_actualizado.connect(_on_popover_color_actualizado)

	add_child(_color_popover)

## REG-01: la muestra de color del panel de Trazo (el de Smart, incrustado)
## abre el selector COMPLETO del Inspector con destino «trazo» (sólido y
## degradados), no el sencillo de solo color plano.
var _extra_swatches: Array = []

func _hook_full_stroke_color() -> void:
	var full := find_child("FullStroke", true, false)
	if full == null:
		return
	for n in full.find_children("*", "ColorPickerButton", true, false):
		var cp := n as ColorPickerButton
		if cp.has_meta("inspector_stroke_hook"):
			continue
		cp.set_meta("inspector_stroke_hook", true)
		_extra_swatches.append(cp)
		cp.set_meta("text_color_popover", "inspector")   # que no lo enganche el sencillo
		# Si el selector sencillo ya lo había enganchado, se suelta.
		for c in cp.gui_input.get_connections():
			cp.gui_input.disconnect(c["callable"])
		cp.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
				cp.accept_event()
				_open_color_popover("stroke", cp))

var _opening_color_popover: bool = false

func _title_color_popover(target: String) -> void:
	if is_instance_valid(_color_popover_header_title):
		match target:
			"fill": _color_popover_header_title.text = tr("Relleno")
			"stroke": _color_popover_header_title.text = tr("Trazo")
			"canvas": _color_popover_header_title.text = tr("Color de lienzo")
			_: _color_popover_header_title.text = "Color"

## Un solo objetivo para todos: el selector abierto cambiaba uno y ColorCore
## pintaba el otro.
func _on_colorcore_target_modern(_f: Color, _s: Color, target: String) -> void:
	if _opening_color_popover or not (_active_color_target in ["fill", "stroke"]) or _active_color_target == target:
		return
	_active_color_target = target
	_title_color_popover(target)

func _on_external_gradient_active(_col: Color, _idx: int = 0) -> void:
	if _opening_color_popover or not is_visible_in_tree():
		return
	if is_instance_valid(_color_popover) and _color_popover.visible:
		return
	var target: String = _active_color_target if _active_color_target in ["fill", "stroke"] else "fill"
	var anchor: Control = picker_stroke if (target == "stroke" and is_instance_valid(picker_stroke)) else picker_fill
	if is_instance_valid(anchor):
		_open_color_popover(target, anchor, true)

func _on_colorcore_paint_changed_modern(paint: Dictionary) -> void:
	if _opening_color_popover or not is_visible_in_tree():
		return
	if String(paint.get("type", "solid")) == "solid":
		return
	if is_instance_valid(_color_popover) and _color_popover.visible:
		return
	var cc := get_node_or_null("/root/ColorCore")
	var t: String = String(cc.get("active_target")) if cc and "active_target" in cc else "fill"
	if t != "stroke":
		t = "fill"
	var anchor: Control = picker_stroke if (t == "stroke" and is_instance_valid(picker_stroke)) else picker_fill
	if is_instance_valid(anchor):
		_open_color_popover(t, anchor, true)

func _open_color_popover(target: String, anchor: Control, force_open: bool = false) -> void:
	if _opening_color_popover:
		return
	_opening_color_popover = true
	_ensure_color_popover()
	if not is_instance_valid(_color_popover):
		_opening_color_popover = false
		return
	if not force_open and _color_popover.visible and _active_color_target == target:
		_color_popover.visible = false
		_opening_color_popover = false
		return

	_active_color_target = target
	_title_color_popover(target)

	var cur_col: Color = Color.WHITE
	if target == "fill" and is_instance_valid(picker_fill):
		cur_col = picker_fill.color
	elif target == "stroke" and is_instance_valid(picker_stroke):
		cur_col = picker_stroke.color
	elif target == "canvas" and is_instance_valid(picker_canvas_bg):
		cur_col = picker_canvas_bg.color

	var cc = get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("set_target"):
		cc.set_target(target)

	var synced_grad := false
	if cc and target in ["fill", "stroke"] and cc.has_method("get_paint"):
		var p: Dictionary = cc.get_paint(target)
		if String(p.get("type", "solid")) != "solid" and is_instance_valid(_pickr_instance) and _pickr_instance.has_method("_on_colorcore_paint_changed"):
			_pickr_instance._on_colorcore_paint_changed(p)
			synced_grad = true
	if not synced_grad and is_instance_valid(_pickr_instance) and _pickr_instance.has_method("mostrar_color"):
		_pickr_instance.mostrar_color(cur_col)

	_color_popover.visible = true
	_color_popover.reset_size()

	var pop_w: float = _color_popover.size.x if _color_popover.size.x > 0 else 240.0
	var pos_x: float = global_position.x - pop_w - 10.0   # a 10 px del inspector, como los demás
	var pos_y: float = anchor.global_position.y - 20.0
	var vp_rect := get_viewport_rect()
	pos_y = clampf(pos_y, 40.0, maxf(40.0, vp_rect.size.y - _color_popover.size.y - 10.0))
	_color_popover.global_position = Vector2(clampf(pos_x, 4.0, maxf(4.0, vp_rect.size.x - pop_w - 4.0)), pos_y)
	_color_popover.global_position = AdaptiveUIManager.fit_floating(self, Rect2(_color_popover.global_position, _color_popover.size)).position
	# Al pasar a degradado el selector crece: antes se salía por debajo de la
	# pantalla (el «+» de la paleta y las muestras quedaban fuera).
	if not _color_popover.resized.is_connected(_keep_color_popover_on_screen):
		_color_popover.resized.connect(_keep_color_popover_on_screen)
	_opening_color_popover = false

func _keep_color_popover_on_screen() -> void:
	if not is_instance_valid(_color_popover) or not _color_popover.visible:
		return
	var vp := get_viewport_rect().size
	var p := _color_popover.global_position
	p.y = clampf(p.y, 40.0, maxf(40.0, vp.y - _color_popover.size.y - 10.0))
	p.x = clampf(p.x, 4.0, maxf(4.0, vp.x - _color_popover.size.x - 4.0))
	p = AdaptiveUIManager.fit_floating(self, Rect2(p, _color_popover.size)).position
	if p != _color_popover.global_position:
		_color_popover.global_position = p

func _on_popover_color_actualizado(col: Color) -> void:
	# En modo degradado, PickrColor ya aplica el color a la parada activa vía
	# gradient_editor -> ColorCore.set_paint; NO sobrescribir con color sólido.
	if is_instance_valid(_pickr_instance) and String(_pickr_instance.get("current_tab")) != "solid":
		if _active_color_target == "fill" and is_instance_valid(picker_fill):
			picker_fill.color = col
			if is_instance_valid(lbl_fill_hex):
				lbl_fill_hex.text = "#" + col.to_html(false).to_upper()
		elif _active_color_target == "stroke" and is_instance_valid(picker_stroke):
			picker_stroke.color = col
		return
	match _active_color_target:
		"fill":
			if is_instance_valid(picker_fill):
				picker_fill.color = col
				picker_fill.color_changed.emit(col)
			_on_fill_color_changed(col)
		"stroke":
			if is_instance_valid(picker_stroke):
				picker_stroke.color = col
				picker_stroke.color_changed.emit(col)
			_on_stroke_color_changed(col)
		"canvas":
			if is_instance_valid(picker_canvas_bg):
				picker_canvas_bg.color = col
				picker_canvas_bg.color_changed.emit(col)
			_on_canvas_bg_changed(col)

func _input(event: InputEvent) -> void:
	if is_instance_valid(_color_popover) and _color_popover.visible:
		if event is InputEventMouseButton and event.pressed:
			# La posición del PROPIO clic (no la del puntero del sistema, que
			# con lápiz o eventos sintéticos puede no coincidir y cerraba el
			# popover al pulsar dentro, p. ej. en «Lineal»).
			var mp: Vector2 = (event as InputEventMouseButton).position
			if not ProUIStyle.hit_deep(_color_popover, mp):
				var on_swatch: bool = false
				for b in [picker_fill, picker_stroke, picker_canvas_bg] + _extra_swatches:
					if is_instance_valid(b) and b.get_global_rect().has_point(mp):
						on_swatch = true
						break
				if not on_swatch:
					_color_popover.visible = false
