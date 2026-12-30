# =============================================================================
# VECTOPEN — PROFESSIONAL STUDIO
# RUTA: res://script_gdscript/ui/pro/pro_studio.gd
# Compact right-hand studio for Professional mode. Two tabbed studio groups
# (Color | Swatches | Stroke and Transform | Text | Effects) with 20px rows.
# Bound to InspectorCore and ColorCore. The whole UI is rebuilt on theme
# change so every control always matches the active theme.
# =============================================================================
class_name ProStudio
extends PanelContainer
const _StrokeWidthField = preload("res://script_gdscript/ui/components/stroke_width_field.gd")

signal closed()

const STUDIO_WIDTH := 280.0   # el mismo ancho que el inspector de Modern
const PICKER_HEIGHT := 150.0
const TEXT_ALIGN_MODES: Array[String] = ["left", "center", "right", "fill"]
const TEXT_VALIGN_MODES: Array[String] = ["top", "middle", "bottom"]
const FONT_FAMILIES: Array[String] = ["Inter", "Roboto", "Segoe UI", "Arial"]
const FONT_WEIGHTS: Array[int] = [300, 400, 500, 700]
const FONT_WEIGHT_NAMES: Array[String] = ["Light", "Regular", "Medium", "Bold"]

# ── Overlapping fill / stroke swatches ──
class StudioSwatch extends Button:
	var color: Color = Color.WHITE:
		set(val):
			color = val
			queue_redraw()
	var is_stroke_ring: bool = false

	func _init(initial_color: Color = Color.WHITE, ring: bool = false) -> void:
		color = initial_color
		is_stroke_ring = ring
		custom_minimum_size = Vector2(22, 22)
		size = custom_minimum_size
		focus_mode = Control.FOCUS_NONE
		flat = true

	func _draw() -> void:
		var r := Rect2(Vector2(1, 1), size - Vector2(2, 2))
		var edge := ProUIStyle.col("BORDER_STRONG")
		if is_stroke_ring:
			draw_rect(r, ProUIStyle.col("PANEL_BG"), true)
			draw_rect(r.grow(-3), color, false, 5.0)
			draw_rect(r, edge, false, 1.0)
		else:
			if color.a < 1.0:
				_draw_checker(r)
			draw_rect(r, color, true)
			draw_rect(r, edge, false, 1.0)

	func _draw_checker(r: Rect2) -> void:
		var s := 5.0
		var y := r.position.y
		var row := 0
		while y < r.end.y:
			var x := r.position.x
			var col_i := row
			while x < r.end.x:
				var c := Color(0.8, 0.8, 0.8) if col_i % 2 == 0 else Color(1, 1, 1)
				draw_rect(Rect2(x, y, minf(s, r.end.x - x), minf(s, r.end.y - y)), c, true)
				x += s
				col_i += 1
			y += s
			row += 1

# ── Rotation dial (kept as a subclass so tests and callers keep the type) ──
class RotationClockWidget extends RotationDial:
	func _init(size_px: float = 20.0) -> void:
		super._init(size_px)

	func update_theme(_bg: Color, _border: Color, _needle: Color, _tick: Color) -> void:
		queue_redraw()

# ── Structure ──
var _root: VBoxContainer
var _scroll: ScrollContainer
var _split: VSplitContainer
var _vbox: VBoxContainer
var _tabs_a: Array[Button] = []
var _tabs_b: Array[Button] = []
var _pages_a: Array[Control] = []
var _pages_b: Array[Control] = []
var _tab_a: int = 0
var _tab_b: int = 0

# Pages
var _sec_color: VBoxContainer
var _sec_swatches: VBoxContainer
var _sec_stroke: VBoxContainer
var _sec_transform: VBoxContainer
var _sec_typography: VBoxContainer
var _sec_effects: VBoxContainer

# Color
var _swatch_fill: StudioSwatch
var _swatch_stroke: StudioSwatch
var _btn_grad_solid: Button
var _btn_grad_linear: Button
var _btn_grad_radial: Button
var _btn_shape_circle: Button
var _btn_shape_triangle: Button
var _btn_shape_square: Button
var _btn_open_picker: Button
var _embedded_picker: Control = null
var _opt_color_model: OptionButton
var _is_hsl_mode: bool = false
var _slider_c1: HSlider
var _slider_c2: HSlider
var _slider_c3: HSlider
var _lbl_c1: Label
var _lbl_c2: Label
var _lbl_c3: Label
var _spin_c1: NumericField
var _spin_c2: NumericField
var _spin_c3: NumericField
var _slider_opacity: HSlider
var _lbl_opacity_val: Label
var _line_hex: LineEdit
var _palette_grid: GridContainer
var _grad_mode: String = "solid"
var _picker_shape: int = 2
var _active_color_target: String = "fill"

# Color popover (full picker)
var _color_popover: PanelContainer
var _color_popover_header_title: Label
var _color_popover_anchor: Control = null
var _pickr_instance: GestorColor
## Etiqueta «Relleno» / «Trazo» junto a las muestras (antes fija en Relleno).
var _lbl_color_target: Label

# Stroke
var _spin_stroke_w: Control
var _btn_stroke_solid: Button
var _btn_stroke_dash: Button
var _btn_cap_butt: Button
var _btn_cap_round: Button
var _btn_cap_square: Button
var _btn_align_center: Button
var _btn_align_inside: Button
var _btn_align_outside: Button
var _spin_dash_len: NumericField
var _spin_dash_gap: NumericField
var _row_dash_params: HBoxContainer
var _stroke_style: int = 0
var _stroke_cap: int = 0
var _stroke_align: int = 0

# Transform
var _ref_points: Array[Button] = []
var _active_ref_point: int = 4
var _spin_x: NumericField
var _spin_y: NumericField
var _spin_w: NumericField
var _spin_h: NumericField
var _btn_aspect_lock: Button
var _btn_obj_lock: Button
var _btn_presets: Button
var _btn_rot_ccw: Button
var _btn_rot_cw: Button
var _btn_transform_reset: Button
var _config_window: Control = null
var _is_aspect_locked: bool = false
var _spin_rot: NumericField
var _clock_rot: RotationClockWidget

# Text
var _tab_typo_general: Button
var _tab_typo_parrafo: Button
var _box_typo_general: VBoxContainer
var _box_typo_parrafo: VBoxContainer
var _typo_subtab: int = 0
var _opt_font_family: OptionButton
var _opt_font_weight: OptionButton
var _spin_font_size: NumericField
var _spin_tracking: NumericField
var _btn_style_bold: Button
var _btn_style_italic: Button
var _btn_case_upper: Button
var _btn_case_lower: Button
var _btn_case_title: Button
var _swatch_text_color: StudioSwatch
var _btn_text_align_left: Button
var _btn_text_align_center: Button
var _btn_text_align_right: Button
var _btn_text_align_justify: Button
var _btn_valign_top: Button
var _btn_valign_middle: Button
var _btn_valign_bottom: Button
var _spin_leading: NumericField
var _spin_indent_l: NumericField
var _spin_indent_r: NumericField
var _spin_indent_first: NumericField
var _para_space_fields := {}   # propiedad → campo (espacio antes / después)
var _text_align: int = 0
var _text_valign: int = 0
var _lbl_threading_status: Label
var _btn_unlink_threading: Button
var _btn_reflow_threading: Button

# Effects (only the types the shape renderer supports)
var _chk_drop_shadow: CheckBox
var _slider_shadow_blur: HSlider
var _slider_shadow_opacity: HSlider
var _chk_inner_shadow: CheckBox
var _slider_inner_blur: HSlider
var _chk_outline: CheckBox
var _slider_outline_width: HSlider
var _chk_color_overlay: CheckBox
var _slider_overlay_opacity: HSlider
var _effect_rows: Dictionary = {}

# Paneles de herramienta acoplados (Selector/Bézier/Pincel/Polígono/Texto).
# El dock es persistente: sobrevive a _rebuild() (cambio de tema).
var _tool_dock: ToolPanelDock = null
var _tool_group: Control = null

# State
var _sync_guard: bool = false
var _has_selection: bool = false

func _ready() -> void:
	custom_minimum_size = Vector2(STUDIO_WIDTH, 0)
	z_index = 50
	var tm0 := get_node_or_null("/root/ThemeManager")
	if tm0 and tm0.has_method("adopt"):
		tm0.adopt(self)   # UX-15: tema de Vectopen, no el de Godot por defecto
	_build_ui()
	_connect_cores()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_mode): _rebuild())
	var sc := get_tree().root.get_node_or_null("UIScaleService") if get_tree() else null
	if sc and sc.has_signal("icon_scale_changed"):
		sc.icon_scale_changed.connect(func(_s: float) -> void: _rebuild())

## Full rebuild: simplest way to guarantee no control keeps a stale theme color.
func _rebuild() -> void:
	if is_instance_valid(_color_popover):
		_color_popover.queue_free()
		_color_popover = null
		_pickr_instance = null
	if is_instance_valid(_config_window):
		_config_window.queue_free()
		_config_window = null
	if is_instance_valid(_root):
		# Keep the old tree inside the scene until it is freed: its widgets are
		# still connected to the theme_changed emission currently in progress.
		_root.visible = false
		# El dock de herramienta (con sus paneles) no se libera con el árbol viejo.
		if is_instance_valid(_tool_dock) and is_instance_valid(_tool_dock.get_parent()):
			_tool_dock.get_parent().remove_child(_tool_dock)
		_root.queue_free()
	# Las ventanas de pestañas flotantes llevan páginas del árbol viejo: se
	# cierran sin tocar lo guardado y se vuelven a abrir tras reconstruir.
	for t in _float_wins.keys():
		var w = _float_wins[t]["win"]
		if is_instance_valid(w):
			# Fuera del árbol YA: si no, la nueva no puede llamarse igual.
			if w.get_parent():
				w.get_parent().remove_child(w)
			w.queue_free()
	_float_wins.clear()
	_build_ui()
	_connect_cores()

func _build_ui() -> void:
	_setup_panel_style()
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 0)
	add_child(_root)

	_root.add_child(_build_tool_group())

	_build_color_page()
	_build_swatches_page()
	_build_stroke_page()
	_pages_a = [_sec_color, _sec_swatches, _sec_stroke]

	# Divisor vertical arrastrable estilo Affinity: ambas barras de pestañas
	# quedan siempre visibles y cada grupo hace scroll independiente (10" a 4K).
	_split = VSplitContainer.new()
	_split.name = "ProStudioSplit"
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.dragger_visibility = SplitContainer.DRAGGER_VISIBLE
	_split.add_theme_constant_override("separation", 5)
	var grab_sb := ProUIStyle.flat(ProUIStyle.col("BORDER"), 1)
	_split.add_theme_stylebox_override("split_bar_background", grab_sb)
	_root.add_child(_split)

	var grp_a := _tab_group(TAB_TITLES["a"], _pages_a, _tabs_a, _tab_a, _select_tab_a, "a")
	_split.add_child(grp_a)

	_build_transform_page()
	_build_typography_page()
	_build_effects_page()
	# Componentes COMPLETOS de Smart dentro del estudio (antes versiones
	# reducidas): tipografía entera en «Carácter», lista de efectos entera,
	# y Filtros / Vectorizar en la pestaña Efectos.
	_embed_full(_box_typo_general, "res://scenes/ui/panel_tooltext.tscn", "FullTypography")
	_embed_full(_sec_effects, "res://scenes/ui/panels/effects/effects.tscn", "FullEffects")
	_sec_effects.add_child(InspectorFxSections.create(InspectorFxSections.FILTERS, "SecFilters"))
	_sec_effects.add_child(InspectorFxSections.create(InspectorFxSections.VECTORIZE, "SecVectorize"))
	_sec_effects.add_child(InspectorFxSections.create(InspectorFxSections.MATERIAL, "SecMaterial"))
	_sec_effects.add_child(InspectorFxSections.create(InspectorFxSections.SHADER, "SecShader"))
	_sec_effects.add_child(InspectorFxSections.create(InspectorFxSections.SCRIPT, "SecScript"))
	# PATRONES (pattern_panel.gd), pestaña al lado de Efectos
	var pat := load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").new() as Control
	pat.name = "SecPatterns"
	pat.custom_minimum_size.x = 0.0   # 300 px es para la ventana: aquí manda la columna
	pat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pages_b = [_sec_transform, _sec_typography, _sec_effects, pat]
	var grp_b := _tab_group(TAB_TITLES["b"], _pages_b, _tabs_b, _tab_b, _select_tab_b, "b")
	_split.add_child(grp_b)
	_scroll = grp_b.get_meta("body") as ScrollContainer
	_restore_tab_layout.call_deferred()

func _setup_panel_style() -> void:
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"))
	sb.border_color = ProUIStyle.col("BORDER")
	sb.border_width_left = 1
	add_theme_stylebox_override("panel", sb)

# ── HERRAMIENTA (paneles de herramienta acoplados) ──
func _build_tool_group() -> Control:
	if not is_instance_valid(_tool_dock):
		_tool_dock = ToolPanelDock.new()
		_tool_dock.content_changed.connect(_sync_tool_group)
	var group := VBoxContainer.new()
	group.name = "ToolGroup"
	group.add_theme_constant_override("separation", 0)
	var strip := PanelContainer.new()
	var strip_sb := ProUIStyle.flat(ProUIStyle.col("TOOLBAR_BG"))
	strip_sb.border_color = ProUIStyle.col("BORDER")
	strip_sb.border_width_bottom = 1
	strip_sb.content_margin_left = 8
	strip.add_theme_stylebox_override("panel", strip_sb)
	group.add_child(strip)
	var title := Label.new()
	title.text = tr("Herramienta")
	title.custom_minimum_size = Vector2(0, 24)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	title.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	strip.add_child(title)
	var body := MarginContainer.new()
	body.add_theme_constant_override("margin_left", 4)
	body.add_theme_constant_override("margin_right", 4)
	body.add_theme_constant_override("margin_top", 4)
	body.add_theme_constant_override("margin_bottom", 6)
	group.add_child(body)
	body.add_child(_tool_dock)
	_tool_group = group
	_sync_tool_group()
	return group

func _sync_tool_group() -> void:
	if is_instance_valid(_tool_group) and is_instance_valid(_tool_dock):
		_tool_group.visible = _tool_dock.visible

## Modo Pro: acopla un panel de herramienta arriba del Studio.
func host_tool_panel(panel: Control) -> void:
	if not is_instance_valid(_tool_dock):
		return
	_tool_dock.host(panel)
	# Al abrir una herramienta, sus opciones quedan a la vista.
	if panel.visible and is_instance_valid(_scroll):
		_scroll.scroll_vertical = 0

## Devuelve los paneles acoplados a `target_parent` (la columna Herramientas).
func release_tool_panels(target_parent: Node) -> void:
	if is_instance_valid(_tool_dock):
		_tool_dock.release_all(target_parent)

# ── TABBED STUDIO GROUP ──
func _tab_group(titles: Array, pages: Array[Control], out_tabs: Array[Button], active: int, on_select: Callable, gid: String = "") -> Control:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 0)
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.size_flags_vertical = Control.SIZE_EXPAND_FILL
	group.custom_minimum_size = Vector2(0, 26)

	var strip := PanelContainer.new()
	var strip_sb := ProUIStyle.flat(ProUIStyle.col("TOOLBAR_BG"))
	strip_sb.border_color = ProUIStyle.col("BORDER")
	strip_sb.border_width_bottom = 1
	strip_sb.border_width_top = 1
	strip.add_theme_stylebox_override("panel", strip_sb)
	group.add_child(strip)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	strip.add_child(tabs)
	out_tabs.clear()
	for i in titles.size():
		var t := Button.new()
		t.text = tr(titles[i])
		t.focus_mode = Control.FOCUS_NONE
		t.custom_minimum_size = Vector2(0, 24)
		t.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		var idx: int = i
		# Como Affinity: pulsar la pestaña YA activa pliega / despliega el grupo
		# y cede el espacio vertical al otro grupo del VSplitContainer.
		t.pressed.connect(func():
			var bd: Control = group.get_meta("body") if group.has_meta("body") else null
			if bd and int(group.get_meta("active_tab", -1)) == idx:
				bd.visible = not bd.visible
				group.size_flags_vertical = Control.SIZE_EXPAND_FILL if bd.visible else Control.SIZE_SHRINK_BEGIN
				t.tooltip_text = tr("Pulsa para desplegar") if not bd.visible else tr("Pulsa la pestaña activa para plegar el grupo")
				return
			if bd:
				bd.visible = true
				group.size_flags_vertical = Control.SIZE_EXPAND_FILL
			group.set_meta("active_tab", idx)
			on_select.call(idx))
		if gid != "":
			# Arrastrar para reordenar; soltar fuera del lateral = flotar (UX-09).
			t.name = "Tab_" + String(titles[i])
			t.set_meta("pro_tab", [gid, String(titles[i])])
			t.tooltip_text = tr("Arrastra para reordenar · suéltala fuera para que flote")
			t.set_drag_forwarding(_tab_get_drag.bind(gid, String(titles[i])),
				_tab_can_drop.bind(gid, String(titles[i])), _tab_drop.bind(gid, String(titles[i])))
		tabs.add_child(t)
		out_tabs.append(t)
	if gid != "":
		_strips[gid] = tabs

	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER   # el contenido no ensancha el Studio
	preload("res://script_gdscript/ui/components/middle_drag_scroll.gd").attach(body_scroll)
	group.add_child(body_scroll)

	var body_margin := MarginContainer.new()
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", 8)
	body_margin.add_theme_constant_override("margin_right", 8)
	body_margin.add_theme_constant_override("margin_top", 6)
	body_margin.add_theme_constant_override("margin_bottom", 8)
	body_scroll.add_child(body_margin)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_child(stack)
	if gid != "":
		_stacks[gid] = stack
	for p in pages:
		stack.add_child(p)
	group.set_meta("body", body_scroll)
	group.set_meta("active_tab", active)
	if gid != "":
		_groups[gid] = group
	_apply_tab_state(out_tabs, pages, active)
	return group

func _apply_tab_state(tabs: Array[Button], pages: Array[Control], active: int) -> void:
	for i in tabs.size():
		var on := i == active
		var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG") if on else Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 10, 2)
		if on:
			sb.border_color = ProUIStyle.col("ACCENT")
			sb.border_width_top = 2
		var hover := sb.duplicate() as StyleBoxFlat
		if not on:
			hover.bg_color = ProUIStyle.col("BUTTON_HOVER")
		tabs[i].add_theme_stylebox_override("normal", sb)
		tabs[i].add_theme_stylebox_override("hover", hover)
		tabs[i].add_theme_stylebox_override("pressed", sb)
		tabs[i].add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var fc := ProUIStyle.col("PANEL_TEXT") if on else ProUIStyle.col("TEXT_SECONDARY")
		tabs[i].add_theme_color_override("font_color", fc)
		tabs[i].add_theme_color_override("font_hover_color", ProUIStyle.col("PANEL_TEXT"))
		tabs[i].add_theme_color_override("font_pressed_color", fc)
	for i in pages.size():
		if is_instance_valid(pages[i]):
			# Pestaña flotante: su página se ve en su ventana; su botón, no.
			if pages[i].has_meta("pro_floating"):
				pages[i].visible = true
				if i < tabs.size():
					tabs[i].visible = false
				continue
			if i < tabs.size():
				tabs[i].visible = true
			pages[i].visible = i == active

# ── PESTAÑAS REORDENABLES Y FLOTANTES (UX-09) ──────────────────────────────
## Como en Affinity: se arrastran para cambiar el orden (con marca de dónde
## caen) y, soltadas fuera del lateral, se abren en una ventana flotante con
## su página (el MISMO nodo: conserva estado). Doble clic en la cabecera de la
## ventana (o cerrarla) la vuelve a acoplar. El orden y las flotantes se
## guardan entre sesiones. Los índices de _select_tab_a/_b no cambian: son
## los de TAB_TITLES (el orden es solo visual).
const TABS_CFG := "user://vectopen_pro_tabs.cfg"
const TAB_TITLES := {"a": ["Color", "Muestras", "Trazo"], "b": ["Transformar", "Texto", "Efectos", "Patrones"]}
var _strips := {}          # gid → HBoxContainer de pestañas
var _stacks := {}          # gid → contenedor de páginas
var _float_wins := {}      # título → {"win": Window, "gid": String}
var _drag_tab := {}
var _drop_marker: ColorRect = null

func _tab_button(gid: String, title: String) -> Button:
	var strip: Node = _strips.get(gid)
	return strip.get_node_or_null("Tab_" + title) as Button if is_instance_valid(strip) else null

func _page_of(gid: String, title: String) -> Control:
	var i: int = (TAB_TITLES[gid] as Array).find(title)
	var pages: Array[Control] = _pages_a if gid == "a" else _pages_b
	return pages[i] if i >= 0 and i < pages.size() else null

## Orden visual de una tira de pestañas (títulos).
func tab_order(gid: String) -> Array:
	var out: Array = []
	var strip: Node = _strips.get(gid)
	if is_instance_valid(strip):
		for c in strip.get_children():
			if c.has_meta("pro_tab"):
				out.append(String(c.get_meta("pro_tab")[1]))
	return out

func _apply_order(gid: String, order: Array) -> void:
	var strip: Node = _strips.get(gid)
	if not is_instance_valid(strip):
		return
	var k := 0
	for title in order:
		var b := _tab_button(gid, String(title))
		if b:
			strip.move_child(b, k)
			k += 1

func _tab_get_drag(_at: Vector2, gid: String, title: String) -> Variant:
	var b := _tab_button(gid, title)
	if b == null:
		return null
	var prev := Label.new()
	prev.text = b.text
	prev.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	set_drag_preview(prev)
	_drag_tab = {"gid": gid, "title": title}
	return {"pro_tab": title, "gid": gid}

func _tab_can_drop(at: Vector2, data: Variant, gid: String, title: String) -> bool:
	var ok: bool = data is Dictionary and String(data.get("gid", "")) == gid and String(data.get("pro_tab", "")) != title
	if ok:
		var b := _tab_button(gid, title)
		_show_drop_marker(b, at.x < b.size.x * 0.5)
	return ok

func _tab_drop(at: Vector2, data: Variant, gid: String, title: String) -> void:
	_hide_drop_marker()
	var moving := String(data["pro_tab"])
	var order := tab_order(gid)
	order.erase(moving)
	var i := order.find(title)
	var b := _tab_button(gid, title)
	if b and at.x >= b.size.x * 0.5:
		i += 1
	order.insert(clampi(i, 0, order.size()), moving)
	_apply_order(gid, order)
	_save_tab_layout()

## Marca de inserción: una línea de acento a un lado de la pestaña destino.
func _show_drop_marker(b: Button, before: bool) -> void:
	if b == null:
		return
	if not is_instance_valid(_drop_marker):
		_drop_marker = ColorRect.new()
		_drop_marker.name = "TabDropMarker"
		_drop_marker.top_level = true
		_drop_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_drop_marker.z_index = 100
		add_child(_drop_marker)
	_drop_marker.color = ProUIStyle.col("ACCENT")
	var r := b.get_global_rect()
	_drop_marker.global_position = Vector2((r.position.x if before else r.end.x) - 1.0, r.position.y)
	_drop_marker.size = Vector2(2, r.size.y)
	_drop_marker.visible = true

func _hide_drop_marker() -> void:
	if is_instance_valid(_drop_marker):
		_drop_marker.visible = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_hide_drop_marker()
		if _drag_tab.is_empty():
			return
		var d := _drag_tab
		_drag_tab = {}
		var vp := get_viewport()
		if vp and not vp.gui_is_drag_successful():
			var mp := vp.get_mouse_position()
			if not get_global_rect().has_point(mp):
				float_tab(String(d["gid"]), String(d["title"]), Vector2i(mp))
	elif what == NOTIFICATION_VISIBILITY_CHANGED:
		# Las ventanas flotantes van con el lateral (fuera de Pro, ocultas).
		for t in _float_wins:
			var w = _float_wins[t]["win"]
			if is_instance_valid(w):
				w.visible = is_visible_in_tree()

func is_tab_floating(title: String) -> bool:
	return _float_wins.has(title)

## Saca la pestaña `title` a una ventana flotante.
func float_tab(gid: String, title: String, at: Vector2i = Vector2i(-1, -1), wsize: Vector2i = Vector2i.ZERO) -> void:
	if _float_wins.has(title):
		return
	var page := _page_of(gid, title)
	if page == null:
		return
	var win := Window.new()
	win.name = "ProTab_" + title
	win.title = tr(title)
	win.wrap_controls = false
	win.min_size = Vector2i(240, 180)
	var h := int(clampf(page.get_combined_minimum_size().y + 60.0, 240.0, 720.0))
	if wsize == Vector2i.ZERO:
		var cf := ConfigFile.new()
		if cf.load(TABS_CFG) == OK:
			wsize = cf.get_value("size", title, Vector2i.ZERO)   # tamaño de la última vez
	win.size = wsize if wsize != Vector2i.ZERO else Vector2i(int(maxf(size.x, 260.0)), h)
	var vp := get_viewport().get_visible_rect().size
	if at == Vector2i(-1, -1):
		at = Vector2i(int(get_global_rect().position.x) - win.size.x - 16, int(get_global_rect().position.y) + 40)
	win.position = Vector2i(clampi(at.x, 0, maxi(0, int(vp.x) - win.size.x)), clampi(at.y, 0, maxi(0, int(vp.y) - win.size.y)))
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", ProUIStyle.flat(ProUIStyle.col("PANEL_BG")))
	win.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.add_child(box)
	var header := Button.new()
	header.name = "DockHeader"
	header.flat = true
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.text = "⇲  " + tr("Doble clic para acoplar")
	header.tooltip_text = tr("Doble clic: volver a acoplar en el lateral")
	header.focus_mode = Control.FOCUS_NONE
	header.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	header.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	header.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
			dock_tab.call_deferred(title))
	box.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	box.add_child(scroll)
	var margin := MarginContainer.new()
	margin.name = "PageHost"
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	scroll.add_child(margin)
	win.close_requested.connect(func() -> void: dock_tab(title))
	add_child(win)
	page.set_meta("pro_floating", true)
	page.reparent(margin, false)
	page.visible = true
	# el contenido se ajusta al ancho de la ventana: textos largos saltan de
	# línea (antes «Selecciona un objeto…» se salía por la derecha)
	_wrap_long_labels(page)
	_float_wins[title] = {"win": win, "gid": gid}
	# Si era la activa, se activa otra que siga acoplada.
	var cur := _tab_a if gid == "a" else _tab_b
	var titles: Array = TAB_TITLES[gid]
	if titles[cur] == title:
		for k in titles.size():
			if not _float_wins.has(String(titles[k])):
				cur = k
				break
	if gid == "a":
		_select_tab_a(cur)
	else:
		_select_tab_b(cur)
	win.visible = is_visible_in_tree()
	_save_tab_layout()

## Vuelve a acoplar la pestaña flotante `title` (mismo nodo de página).
func dock_tab(title: String) -> void:
	if not _float_wins.has(title):
		return
	var info: Dictionary = _float_wins[title]
	var gid := String(info["gid"])
	var win: Window = info["win"]
	var page := _page_of(gid, title)
	_float_wins.erase(title)
	if is_instance_valid(win):
		_save_float_size(title, win.size)
	if page and is_instance_valid(_stacks.get(gid)):
		page.remove_meta("pro_floating")
		page.reparent(_stacks[gid], false)
	if is_instance_valid(win):
		if win.get_parent():
			win.get_parent().remove_child(win)
		win.queue_free()
	var idx: int = (TAB_TITLES[gid] as Array).find(title)
	if gid == "a":
		_select_tab_a(idx)
	else:
		_select_tab_b(idx)
	_save_tab_layout()

func _save_float_size(title: String, sz: Vector2i) -> void:
	var cf := ConfigFile.new()
	cf.load(TABS_CFG)
	cf.set_value("size", title, sz)
	cf.save(TABS_CFG)

func _save_tab_layout() -> void:
	var cf := ConfigFile.new()
	cf.load(TABS_CFG)
	for gid in ["a", "b"]:
		cf.set_value("order", gid, tab_order(gid))
	var fl := {}
	for t in _float_wins:
		var w: Window = _float_wins[t]["win"]
		fl[t] = [String(_float_wins[t]["gid"]), w.position if is_instance_valid(w) else Vector2i(-1, -1), w.size if is_instance_valid(w) else Vector2i.ZERO]
	cf.set_value("float", "tabs", fl)
	cf.save(TABS_CFG)

func _restore_tab_layout() -> void:
	var cf := ConfigFile.new()
	if cf.load(TABS_CFG) != OK:
		return
	for gid in ["a", "b"]:
		var order: Array = cf.get_value("order", gid, [])
		if not order.is_empty():
			_apply_order(gid, order)
	var fl: Dictionary = cf.get_value("float", "tabs", {})
	for t in fl:
		var e: Array = fl[t]
		if e.size() >= 3 and not _float_wins.has(t):
			float_tab(String(e[0]), String(t), e[1], e[2])

var _groups := {}   # "a" / "b" → grupo de pestañas (plegable)

func _sync_group(gid: String, idx: int) -> void:
	var g: Control = _groups.get(gid)
	if is_instance_valid(g):
		g.set_meta("active_tab", idx)
		var bd: Control = g.get_meta("body") if g.has_meta("body") else null
		if bd:
			bd.visible = true

func _select_tab_a(idx: int) -> void:
	_tab_a = idx
	_sync_group("a", idx)
	_apply_tab_state(_tabs_a, _pages_a, idx)

func _select_tab_b(idx: int) -> void:
	_tab_b = idx
	_sync_group("b", idx)
	_apply_tab_state(_tabs_b, _pages_b, idx)

# ── PÁGINAS QUE NO APLICAN A LA SELECCIÓN (UX-12) ──
## Con algo seleccionado que no tiene texto, la pestaña Texto no ofrece
## controles que no harían nada (mayúsculas, alinear, reorganizar…); con un
## modelo 3D (sin relleno ni trazo), tampoco Color, Muestras ni Trazo. Sin
## selección todo sigue disponible (colores por defecto para lo nuevo).
func _gate_pages(props: Dictionary) -> void:
	var any := not props.is_empty()
	_gate(_sec_typography, not any or props.has("font_size"), tr("Selecciona un texto para editar la tipografía."))
	var paint := not any or props.has("fill_color") or props.has("stroke_width")
	_gate(_sec_color, paint, tr("Este objeto no tiene relleno ni trazo."))
	_gate(_sec_swatches, paint, tr("Este objeto no tiene relleno ni trazo."))
	_gate(_sec_stroke, not any or props.has("stroke_width"), tr("Este objeto no tiene trazo."))
	_sync_threading()

## Estado de la cadena de marcos de texto: «Romper enlace» solo si hay marco
## siguiente y «Reorganizar» solo dentro de una cadena (antes estaban siempre
## activos y el texto decía siempre «Marco independiente»).
func _sync_threading() -> void:
	if not is_instance_valid(_btn_unlink_threading):
		return
	var has_next := false
	var in_chain := false
	for n in _threading_targets():
		if not (n is Node2D) or not is_instance_valid(n):
			continue
		var nx := ParagraphThreading.get_next_frame(n)
		var pv := ParagraphThreading.get_prev_frame(n)
		has_next = has_next or is_instance_valid(nx)
		in_chain = in_chain or is_instance_valid(nx) or is_instance_valid(pv)
	_btn_unlink_threading.disabled = not has_next
	_btn_reflow_threading.disabled = not in_chain
	if is_instance_valid(_lbl_threading_status):
		_lbl_threading_status.text = tr("Marco enlazado en una cadena") if in_chain else tr("Marco independiente")

func _gate(page: Control, ok: bool, msg: String) -> void:
	if not is_instance_valid(page):
		return
	var note := page.get_node_or_null("GateNote") as Label
	if ok:
		if note == null or not note.visible:
			return
		note.visible = false
		for c in page.get_children():
			if c != note and c is CanvasItem and c.has_meta("gate_prev"):
				(c as CanvasItem).visible = bool(c.get_meta("gate_prev"))
				c.remove_meta("gate_prev")
		return
	if note == null:
		note = Label.new()
		note.name = "GateNote"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		note.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
		page.add_child(note)
		page.move_child(note, 0)
	note.text = msg
	if note.visible and page.get_children().all(func(c): return c == note or not (c is CanvasItem) or c.has_meta("gate_prev")):
		return
	note.visible = true
	for c in page.get_children():
		if c != note and c is CanvasItem and not c.has_meta("gate_prev"):
			c.set_meta("gate_prev", (c as CanvasItem).visible)
			(c as CanvasItem).visible = false

# ── ROW HELPERS ──
func _page() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	return v

func _hrow(sep: int = 4) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

func _row_label(text: String, width: float = 48.0) -> Label:
	var l := ProUIStyle.label(tr(text))
	l.custom_minimum_size.x = width
	return l

func _field(prefix: String, suffix: String, min_v: float, max_v: float, step: float, expand: bool = true) -> NumericField:
	var nf := NumericField.new(prefix, suffix, min_v, max_v, step)
	nf.custom_minimum_size = Vector2(0, ProUIStyle.ROW_H)
	if expand:
		nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return nf

func _slider(min_v: float, max_v: float, value: float, expand: bool = true) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.value = value
	if expand:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ProUIStyle.style_slider(s)
	return s

## Segmented group of toggle buttons; returns the buttons in order.
func _segmented(parent: Control, specs: Array, active: int, on_pick: Callable) -> Array[Button]:
	var out: Array[Button] = []
	var box := _hrow(1)
	parent.add_child(box)
	for i in specs.size():
		var spec: Array = specs[i]
		var b := ProUIStyle.toggle_button(spec[0], spec[1], tr(spec[2]))
		ProUIStyle.style_toggle(b, i == active)
		var idx: int = i
		b.pressed.connect(func(): on_pick.call(idx))
		box.add_child(b)
		out.append(b)
	return out

func _set_segment(buttons: Array, active: int) -> void:
	for i in buttons.size():
		ProUIStyle.style_toggle(buttons[i], i == active)

# ── 1. COLOR ──
func _build_color_page() -> void:
	_sec_color = _page()

	var row1 := _hrow(8)
	_sec_color.add_child(row1)
	var swatches_box := Control.new()
	swatches_box.custom_minimum_size = Vector2(36, 30)
	row1.add_child(swatches_box)
	_swatch_fill = StudioSwatch.new(Color(0.2, 0.4, 0.9, 1.0), false)
	_swatch_fill.tooltip_text = tr("Relleno")
	_swatch_fill.pressed.connect(func(): _set_color_target("fill"))
	swatches_box.add_child(_swatch_fill)
	_swatch_stroke = StudioSwatch.new(Color(0.1, 0.1, 0.1, 1.0), true)
	_swatch_stroke.tooltip_text = tr("Trazo")
	_swatch_stroke.position = Vector2(12, 8)
	_swatch_stroke.pressed.connect(func(): _set_color_target("stroke"))
	swatches_box.add_child(_swatch_stroke)

	var lbl_target := ProUIStyle.label(tr("Relleno") if _active_color_target == "fill" else tr("Trazo"), true, ProUIStyle.FONT_SIZE)
	_lbl_color_target = lbl_target
	lbl_target.name = "LblColorTarget"
	row1.add_child(lbl_target)

	var scene := load("res://scenes/ui/pickr_color_tool.tscn")
	if scene:
		_pickr_instance = scene.instantiate() as GestorColor
		_pickr_instance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pickr_instance.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_sec_color.add_child(_pickr_instance)
		if _pickr_instance and _pickr_instance.has_signal("color_actualizado"):
			_pickr_instance.color_actualizado.connect(func(c: Color):
				if not _sync_guard:
					_apply_selected_color(c)
			)
		var cur_col: Color = _swatch_fill.color if _active_color_target == "fill" else _swatch_stroke.color
		if _pickr_instance and _pickr_instance.has_method("mostrar_color"):
			_pickr_instance.mostrar_color(cur_col)

	_update_swatches_ui(_active_color_target)

# ── 2. SWATCHES ──
func _build_swatches_page() -> void:
	_sec_swatches = _page()
	_palette_grid = GridContainer.new()
	_palette_grid.columns = 10
	_palette_grid.add_theme_constant_override("h_separation", 3)
	_palette_grid.add_theme_constant_override("v_separation", 3)
	_sec_swatches.add_child(_palette_grid)
	var colors: Array[Color] = []
	for i in 10:
		var v := float(i) / 9.0
		colors.append(Color(v, v, v))
	for hex in ["#e02020", "#fa6400", "#f7b500", "#6dd400", "#20c997", "#0091ff", "#3d5afe", "#6236ff", "#b620e0", "#e91e63",
			"#ff8a80", "#ffcc80", "#fff59d", "#c5e1a5", "#80cbc4", "#81d4fa", "#9fa8da", "#b39ddb", "#ce93d8", "#f48fb1"]:
		colors.append(Color(hex))
	for c in colors:
		var b := Button.new()
		b.custom_minimum_size = Vector2(22, 18)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "#" + c.to_html(false).to_upper()
		var sb := ProUIStyle.flat(c, 2, ProUIStyle.col("BORDER"))
		b.add_theme_stylebox_override("normal", sb)
		var hov := ProUIStyle.flat(c, 2, ProUIStyle.col("ACCENT"))
		b.add_theme_stylebox_override("hover", hov)
		b.add_theme_stylebox_override("pressed", hov)
		var cc := c
		b.pressed.connect(func(): _apply_selected_color(cc))
		_palette_grid.add_child(b)

# ── 3. STROKE ──
func _build_stroke_page() -> void:
	_sec_stroke = _page()

	var row_w := _hrow(4)
	_sec_stroke.add_child(row_w)
	row_w.add_child(_row_label("Ancho"))
	# USR-39: campo común (antes un paso de deshacer por píxel arrastrado).
	_spin_stroke_w = _StrokeWidthField.new("≡")
	_spin_stroke_w.set_value_no_signal(1.0)
	row_w.add_child(_spin_stroke_w)
	var style := _segmented(row_w, [
		["", "res://icon/UI/style_solid.svg", "Trazo sólido"],
		["", "res://icon/UI/style_dashed.svg", "Trazo discontinuo"],
	], _stroke_style, _set_stroke_style)
	_btn_stroke_solid = style[0]
	_btn_stroke_dash = style[1]

	_row_dash_params = _hrow(4)
	_row_dash_params.visible = _stroke_style == 1
	_sec_stroke.add_child(_row_dash_params)
	_row_dash_params.add_child(_row_label("Guion"))
	_spin_dash_len = _field("", "", 1.0, 50.0, 1.0)
	_spin_dash_len.value = 6.0
	_spin_dash_len.tooltip_text = tr("Longitud del guion")
	_spin_dash_len.value_changed.connect(_on_dash_params_changed)
	_row_dash_params.add_child(_spin_dash_len)
	_spin_dash_gap = _field("", "", 1.0, 50.0, 1.0)
	_spin_dash_gap.value = 4.0
	_spin_dash_gap.tooltip_text = tr("Espacio entre guiones")
	_spin_dash_gap.value_changed.connect(_on_dash_params_changed)
	_row_dash_params.add_child(_spin_dash_gap)

	var row_cap := _hrow(4)
	_sec_stroke.add_child(row_cap)
	row_cap.add_child(_row_label("Remate"))
	var caps := _segmented(row_cap, [
		["", "res://icon/UI/cap_butt.svg", "Remate plano"],
		["", "res://icon/UI/cap_round.svg", "Remate redondo"],
		["", "res://icon/UI/cap_square.svg", "Remate cuadrado"],
	], _stroke_cap, _set_stroke_cap)
	_btn_cap_butt = caps[0]
	_btn_cap_round = caps[1]
	_btn_cap_square = caps[2]

	var row_align := _hrow(4)
	_sec_stroke.add_child(row_align)
	row_align.add_child(_row_label("Alinear"))
	var aligns := _segmented(row_align, [
		["", "res://icon/UI/line_medio.svg", "Trazo centrado"],
		["", "res://icon/UI/line_interior.svg", "Trazo interior"],
		["", "res://icon/UI/line_exterior.svg", "Trazo exterior"],
	], _stroke_align, _set_stroke_align)
	_btn_align_center = aligns[0]
	_btn_align_inside = aligns[1]
	_btn_align_outside = aligns[2]
	# Puntas, remates, estilo y perfil: el mismo desplegable que Smart (UX-06).
	_sec_stroke.add_child(InspectorExtraProps.create(["stroke_details"], "StrokeDetails"))
	# Unión del trazo (UX-08): el mismo componente en los tres modos.
	_sec_stroke.add_child(StrokeJoinRow.new(48.0))
	_sec_stroke.add_child(StrokeBehindRow.new(48.0))   # UX-18

# ── 4. TRANSFORM ──
func _build_transform_page() -> void:
	_sec_transform = _page()
	# Cabecera compacta con acciones rápidas (paridad con Smart + estilo Pro)
	var quick_row := _hrow(3)
	quick_row.name = "TransformQuickRow"
	_sec_transform.add_child(quick_row)
	var lbl_geo := ProUIStyle.label(tr("GEOMETRÍA"), true, 10)
	lbl_geo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_row.add_child(lbl_geo)

	_btn_transform_reset = ProUIStyle.action_button("↺", "", tr("Restablecer rotación y esquinas"))
	_btn_transform_reset.name = "BtnTransformReset"
	_btn_transform_reset.custom_minimum_size = Vector2(22, ProUIStyle.ROW_H)
	_btn_transform_reset.pressed.connect(_on_transform_reset)
	quick_row.add_child(_btn_transform_reset)

	_btn_rot_ccw = ProUIStyle.action_button("↺90", "", tr("Rotar -90°"))
	_btn_rot_ccw.name = "BtnRotCCW"
	_btn_rot_ccw.custom_minimum_size = Vector2(30, ProUIStyle.ROW_H)
	_btn_rot_ccw.pressed.connect(func(): _rotate_by(-90.0))
	quick_row.add_child(_btn_rot_ccw)

	_btn_rot_cw = ProUIStyle.action_button("↻90", "", tr("Rotar +90°"))
	_btn_rot_cw.name = "BtnRotCW"
	_btn_rot_cw.custom_minimum_size = Vector2(30, ProUIStyle.ROW_H)
	_btn_rot_cw.pressed.connect(func(): _rotate_by(90.0))
	quick_row.add_child(_btn_rot_cw)

	quick_row.add_child(ProUIStyle.vsep())

	_btn_presets = ProUIStyle.toggle_button("", "res://icon/UI/preset_menu.svg", tr("Medidas y formatos de polígonos, formas y artboards…"))
	_btn_presets.name = "BtnProPresets"
	_btn_presets.custom_minimum_size = Vector2(24, ProUIStyle.ROW_H)
	ProUIStyle.style_toggle(_btn_presets, false)
	_btn_presets.pressed.connect(_toggle_presets_window)
	quick_row.add_child(_btn_presets)

	var main_row := _hrow(8)
	_sec_transform.add_child(main_row)

	var matrix_grid := GridContainer.new()
	matrix_grid.columns = 3
	matrix_grid.add_theme_constant_override("h_separation", 2)
	matrix_grid.add_theme_constant_override("v_separation", 2)
	matrix_grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	matrix_grid.tooltip_text = tr("Punto de origen")
	main_row.add_child(matrix_grid)
	_ref_points.clear()
	for i in range(9):
		var btn_pt := Button.new()
		btn_pt.custom_minimum_size = Vector2(18, 18)   # diana cómoda (antes 12 px)
		btn_pt.focus_mode = Control.FOCUS_NONE
		_style_ref_point_button(btn_pt, i == _active_ref_point)
		var idx := i
		btn_pt.pressed.connect(func(): _set_active_ref_point(idx))
		matrix_grid.add_child(btn_pt)
		_ref_points.append(btn_pt)

	var fields := VBoxContainer.new()
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_theme_constant_override("separation", 4)
	main_row.add_child(fields)

	var row_xy := _hrow(4)
	fields.add_child(row_xy)
	_spin_x = _field("X", "", -99999.0, 99999.0, 1.0)
	_spin_x.value_changed.connect(_on_x_changed)
	row_xy.add_child(_spin_x)
	_spin_y = _field("Y", "", -99999.0, 99999.0, 1.0)
	_spin_y.value_changed.connect(_on_y_changed)
	row_xy.add_child(_spin_y)
	_btn_obj_lock = ProUIStyle.toggle_button("", "res://icon/UI/menu/toggle_lock.svg", tr("Bloquear o desbloquear objeto"))
	_btn_obj_lock.name = "BtnObjectLock"
	ProUIStyle.style_toggle(_btn_obj_lock, false)
	_btn_obj_lock.pressed.connect(_toggle_object_lock)
	row_xy.add_child(_btn_obj_lock)

	var row_wh := _hrow(4)
	fields.add_child(row_wh)
	_spin_w = _field("W", "", 1.0, 99999.0, 1.0)
	_spin_w.value = 100.0
	_spin_w.value_changed.connect(_on_w_changed)
	_bind_live.call_deferred()
	row_wh.add_child(_spin_w)
	_spin_h = _field("H", "", 1.0, 99999.0, 1.0)
	_spin_h.value = 100.0
	_spin_h.value_changed.connect(_on_h_changed)
	row_wh.add_child(_spin_h)
	_btn_aspect_lock = ProUIStyle.toggle_button("", "res://icon/UI/lock.svg", tr("Mantener proporción"))
	ProUIStyle.style_toggle(_btn_aspect_lock, _is_aspect_locked)
	_btn_aspect_lock.pressed.connect(_toggle_aspect_lock)
	row_wh.add_child(_btn_aspect_lock)

	var row_r := _hrow(4)
	fields.add_child(row_r)
	_spin_rot = _field("R", "°", -360.0, 360.0, 0.5)
	_spin_rot.value_changed.connect(func(v: float):
		if not _sync_guard:
			_clock_rot.angle_degrees = v
			_on_rotation_changed(v)
	)
	row_r.add_child(_spin_rot)
	_clock_rot = RotationClockWidget.new(20.0)
	_clock_rot.tooltip_text = tr("Rotación (Shift: pasos de 15°)")
	_clock_rot.angle_changed.connect(func(deg: float):
		if not _sync_guard:
			_spin_rot.set_value_silent(deg)
			_on_rotation_changed(deg)
	)
	row_r.add_child(_clock_rot)
	var pad2 := Control.new()
	pad2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_r.add_child(pad2)
	# En Pro, Alinear y distribuir vive en el popover de ProTopBar (como Affinity),
	# sin duplicarlo aquí en Transformar.
	var sep_page := ProUIStyle.hline()
	_sec_transform.add_child(sep_page)
	var page := PageSection.new(true, true)
	page.name = "ProPageSection"
	_sec_transform.add_child(page)
	_style_pro_page_section(page)
	sep_page.visible = page.visible
	page.visibility_changed.connect(func():
		if is_instance_valid(sep_page):
			sep_page.visible = page.visible
	)
	var sep_extra := ProUIStyle.hline()
	_sec_transform.add_child(sep_extra)
	var extra: Control = InspectorExtraProps.create(["name", "opacity", "visible",
		"corner_radius", "corner_tl", "corner_tr", "corner_br", "corner_bl", "corner_style", "corner_style_tl", "corner_style_tr", "corner_style_br", "corner_style_bl",
		"sides", "is_regular", "poly_angle", "poly_aspect",
		"points_count", "inner_radius_ratio", "inner_corner_radius", "star_angle",
		"shape_mode", "start_angle_deg", "end_angle_deg", "drop_curvature",
		"columns", "column_gap", "text_orientation", "text_direction", "text_language", "ot_liga", "ot_dlig", "ot_smcp", "ot_onum", "ot_tnum", "ot_frac", "ot_zero", "ot_ss01", "ot_swsh",
		"extrude_depth", "extrude_bevel", "extrude_material",
		"model_rotation_x", "model_rotation_y", "model_rotation_z", "camera_distance", "camera_fov",
		"camera_ortho", "light_preset", "light_energy", "light_rotation_x", "light_rotation_y",
		"light_color", "ambient_energy", "model_shadows",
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
	_sec_transform.add_child(extra)
	sep_extra.visible = extra.visible
	extra.visibility_changed.connect(func():
		if is_instance_valid(sep_extra):
			sep_extra.visible = extra.visible
	)
	var resp_pro: Control = preload("res://script_gdscript/ui/components/responsive_deform_section.gd").new()
	_sec_transform.add_child(resp_pro)

# ── 5. TEXT ──
func _build_typography_page() -> void:
	_sec_typography = _page()
	var sub := _segmented(_sec_typography, [
		["Carácter", "", "Carácter"],
		["Párrafo", "", "Párrafo"],
	], _typo_subtab, _switch_typography_subtab)
	_tab_typo_general = sub[0]
	_tab_typo_parrafo = sub[1]
	for b in sub:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub[0].get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_box_typo_general = VBoxContainer.new()
	_box_typo_general.add_theme_constant_override("separation", 5)
	_sec_typography.add_child(_box_typo_general)

	# Fila 1: Familia tipográfica y peso
	var row_font := _hrow(4)
	_box_typo_general.add_child(row_font)
	_opt_font_family = OptionButton.new()
	for f in FONT_FAMILIES:
		_opt_font_family.add_item(f)
	_opt_font_family.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ProUIStyle.style_option(_opt_font_family)
	_opt_font_family.item_selected.connect(func(i: int):
		if not _sync_guard:
			_apply_inspector_prop("font_family", FONT_FAMILIES[i])
	)
	row_font.add_child(_opt_font_family)
	_opt_font_weight = OptionButton.new()
	for w in FONT_WEIGHT_NAMES:
		_opt_font_weight.add_item(w)
	_opt_font_weight.select(1)
	_opt_font_weight.custom_minimum_size.x = 82
	ProUIStyle.style_option(_opt_font_weight)
	_opt_font_weight.item_selected.connect(func(i: int):
		if not _sync_guard:
			_apply_inspector_prop("font_weight", FONT_WEIGHTS[i])
	)
	row_font.add_child(_opt_font_weight)

	# Fila 2: Tamaño y espaciado entre letras (Tracking)
	var row_size := _hrow(4)
	_box_typo_general.add_child(row_size)
	_spin_font_size = _field("", " pt", 4.0, 500.0, 1.0)
	_spin_font_size.value = 16.0
	_spin_font_size.tooltip_text = tr("Tamaño de fuente")
	_spin_font_size.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("font_size", v)
	)
	row_size.add_child(_spin_font_size)
	_spin_tracking = _field("VA ", "", -100.0, 500.0, 1.0)
	_spin_tracking.value = 0.0
	_spin_tracking.tooltip_text = tr("Espaciado entre letras")
	_spin_tracking.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("letter_spacing", v)
	)
	row_size.add_child(_spin_tracking)

	# Fila 3: Estilos rápidos (B, I) y Transformación de texto (AA, aa, Aa)
	var row_styles := _hrow(4)
	_box_typo_general.add_child(row_styles)
	_btn_style_bold = ProUIStyle.toggle_button("B", "", tr("Negrita"))
	_btn_style_bold.custom_minimum_size = Vector2(24, ProUIStyle.ROW_H)
	_btn_style_bold.pressed.connect(_toggle_style_bold)
	ProUIStyle.style_toggle(_btn_style_bold, false)
	row_styles.add_child(_btn_style_bold)

	_btn_style_italic = ProUIStyle.toggle_button("I", "", tr("Cursiva"))
	_btn_style_italic.custom_minimum_size = Vector2(24, ProUIStyle.ROW_H)
	_btn_style_italic.pressed.connect(_toggle_style_italic)
	ProUIStyle.style_toggle(_btn_style_italic, false)
	row_styles.add_child(_btn_style_italic)

	var case_sep := VSeparator.new()
	row_styles.add_child(case_sep)

	_btn_case_upper = ProUIStyle.action_button("AA", "", tr("MAYÚSCULAS"))
	_btn_case_upper.custom_minimum_size = Vector2(26, ProUIStyle.ROW_H)
	_btn_case_upper.pressed.connect(func(): _apply_case_transform("upper"))
	row_styles.add_child(_btn_case_upper)

	_btn_case_lower = ProUIStyle.action_button("aa", "", tr("minúsculas"))
	_btn_case_lower.custom_minimum_size = Vector2(26, ProUIStyle.ROW_H)
	_btn_case_lower.pressed.connect(func(): _apply_case_transform("lower"))
	row_styles.add_child(_btn_case_lower)

	_btn_case_title = ProUIStyle.action_button("Aa", "", tr("Tipo Título"))
	_btn_case_title.custom_minimum_size = Vector2(26, ProUIStyle.ROW_H)
	_btn_case_title.pressed.connect(func(): _apply_case_transform("title"))
	row_styles.add_child(_btn_case_title)

	# Fila 4: Color de texto con swatch interactivo
	var row_color := _hrow(4)
	_box_typo_general.add_child(row_color)
	row_color.add_child(_row_label("Color", 44.0))
	_swatch_text_color = StudioSwatch.new(Color.WHITE, false)
	_swatch_text_color.custom_minimum_size = Vector2(28, 20)
	_swatch_text_color.tooltip_text = tr("Color de texto — Clic para abrir paleta")
	_swatch_text_color.pressed.connect(func():
		_set_color_target("fill")
		_select_tab_a(0)
	)
	row_color.add_child(_swatch_text_color)
	var lbl_col_hint := ProUIStyle.label(tr("Color del texto (Relleno)"), false, ProUIStyle.FONT_SIZE_SMALL)
	lbl_col_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_color.add_child(lbl_col_hint)

	# ── Párrafo ──
	_box_typo_parrafo = VBoxContainer.new()
	_box_typo_parrafo.add_theme_constant_override("separation", 5)
	_sec_typography.add_child(_box_typo_parrafo)

	# Fila 1 Párrafo: Alineación horizontal
	var row_align := _hrow(4)
	_box_typo_parrafo.add_child(row_align)
	row_align.add_child(_row_label("Alinear", 44.0))
	var aligns := _segmented(row_align, [
		["", "res://icon/UI/align-left.svg", "Alinear a la izquierda"],
		["", "res://icon/UI/align-center.svg", "Centrar"],
		["", "res://icon/UI/align-right.svg", "Alinear a la derecha"],
		["", "res://icon/UI/align-justify.svg", "Justificar"],
	], _text_align, _set_text_alignment)
	_btn_text_align_left = aligns[0]
	_btn_text_align_center = aligns[1]
	_btn_text_align_right = aligns[2]
	_btn_text_align_justify = aligns[3]

	# Fila 2 Párrafo: Alineación vertical
	var row_valign := _hrow(4)
	_box_typo_parrafo.add_child(row_valign)
	row_valign.add_child(_row_label("V-Align", 44.0))
	var valigns := _segmented(row_valign, [
		["Arriba", "", "Alinear arriba"],
		["Centro", "", "Alinear al centro vertical"],
		["Abajo", "", "Alinear abajo"],
	], _text_valign, _set_text_valign)
	_btn_valign_top = valigns[0]
	_btn_valign_middle = valigns[1]
	_btn_valign_bottom = valigns[2]

	# Fila 3 Párrafo: Interlineado (Leading)
	var row_lead := _hrow(4)
	_box_typo_parrafo.add_child(row_lead)
	row_lead.add_child(_row_label("Interlín.", 44.0))
	_spin_leading = _field("", " px", 0.0, 300.0, 1.0)
	_spin_leading.tooltip_text = tr("Interlineado")
	_spin_leading.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("line_spacing", v)
	)
	row_lead.add_child(_spin_leading)

	# Fila 3b Párrafo: Sangrías (Publisher: izquierda / derecha / primera línea)
	var row_indent := _hrow(4)
	_box_typo_parrafo.add_child(row_indent)
	row_indent.add_child(_row_label("Sangría", 44.0))
	_spin_indent_l = _field("Iz ", " px", 0.0, 500.0, 1.0)
	_spin_indent_l.tooltip_text = tr("Sangría izquierda")
	_spin_indent_l.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("indent_left", v)
	)
	row_indent.add_child(_spin_indent_l)
	_spin_indent_r = _field("De ", " px", 0.0, 500.0, 1.0)
	_spin_indent_r.tooltip_text = tr("Sangría derecha")
	_spin_indent_r.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("indent_right", v)
	)
	row_indent.add_child(_spin_indent_r)
	_spin_indent_first = _field("1ª ", " px", -500.0, 500.0, 1.0)
	_spin_indent_first.tooltip_text = tr("Sangría de primera línea (negativa = francesa)")
	_spin_indent_first.value_changed.connect(func(v: float):
		if not _sync_guard:
			_apply_inspector_prop("indent_first", v)
	)
	row_indent.add_child(_spin_indent_first)

	var row_space := _hrow(4)
	_box_typo_parrafo.add_child(row_space)
	row_space.add_child(_row_label("Espacio", 44.0))
	for spec: Array in [["space_before", "¶↑ ", "Espacio antes del párrafo"], ["space_after", "¶↓ ", "Espacio después del párrafo"]]:
		var fld := _field(String(spec[1]), " px", 0.0, 1000.0, 1.0)
		fld.tooltip_text = tr(String(spec[2]))
		fld.value_changed.connect(func(v: float) -> void:
			if not _sync_guard:
				_apply_inspector_prop(String(spec[0]), v))
		row_space.add_child(fld)
		_para_space_fields[spec[0]] = fld

	_box_typo_parrafo.add_child(InspectorExtraProps.create(["list_type", "list_start", "list_indent", "drop_cap", "drop_cap_chars", "drop_cap_gap", "tab_stops"], "ListProps"))

	# Fila 4 Párrafo: Encadenamiento de marcos de texto (Text Threading)
	var sep_flow := HSeparator.new()
	_box_typo_parrafo.add_child(sep_flow)
	var lbl_thread_hdr := ProUIStyle.label(tr("Flujo de texto (Threading)"), true, ProUIStyle.FONT_SIZE_SMALL)
	_box_typo_parrafo.add_child(lbl_thread_hdr)

	_lbl_threading_status = ProUIStyle.label(tr("Marco independiente"), false, ProUIStyle.FONT_SIZE_SMALL)
	_lbl_threading_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box_typo_parrafo.add_child(_lbl_threading_status)

	var row_thread_btns := _hrow(4)
	_box_typo_parrafo.add_child(row_thread_btns)
	_btn_unlink_threading = ProUIStyle.action_button(tr("Romper enlace"), "", tr("Desvincular marco siguiente de la cadena"))
	_btn_unlink_threading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_unlink_threading.pressed.connect(_on_unlink_threading_pressed)
	row_thread_btns.add_child(_btn_unlink_threading)

	_btn_reflow_threading = ProUIStyle.action_button(tr("Reorganizar"), "", tr("Recalcular flujo de texto en la cadena"))
	_btn_reflow_threading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_reflow_threading.pressed.connect(_on_reflow_threading_pressed)
	row_thread_btns.add_child(_btn_reflow_threading)

	_switch_typography_subtab(_typo_subtab)

# ── 6. EFFECTS ──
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

## Sustituye las filas reducidas de `section` por el componente completo de
## Smart. Las filas viejas se ocultan (el estudio aún las sincroniza).
func _embed_full(section: Control, scene_path: String, node_name: String) -> void:
	if not is_instance_valid(section):
		return
	_hide_legacy(section, section.get_children())
	SmartEmbed.embed(scene_path, section, node_name, SmartEmbed.TITLE_PATHS.get(scene_path, []))

func _build_effects_page() -> void:
	_sec_effects = _page()
	_effect_rows.clear()
	var ds := _effect_row("drop_shadow", "Sombra paralela", "Desenfoque", 0, 60, 6)
	_chk_drop_shadow = ds[0]
	_slider_shadow_blur = ds[1]
	_slider_shadow_opacity = _effect_extra_slider("drop_shadow", "Opacidad", 0, 100, 40)
	var ins := _effect_row("inner_shadow", "Sombra interior", "Desenfoque", 0, 50, 4)
	_chk_inner_shadow = ins[0]
	_slider_inner_blur = ins[1]
	var ol := _effect_row("outline", "Contorno", "Grosor", 0, 30, 2)
	_chk_outline = ol[0]
	_slider_outline_width = ol[1]
	var co := _effect_row("color_overlay", "Superposición de color", "Opacidad", 0, 100, 50)
	_chk_color_overlay = co[0]
	_slider_overlay_opacity = co[1]

## Checkbox header + parameter slider row shown while the effect is enabled.
func _effect_row(fx_type: String, title: String, param: String, min_v: float, max_v: float, def: float) -> Array:
	var chk := CheckBox.new()
	chk.text = tr(title)
	ProUIStyle.style_check(chk)
	_sec_effects.add_child(chk)
	var params := VBoxContainer.new()
	params.add_theme_constant_override("separation", 3)
	params.visible = false
	_sec_effects.add_child(params)
	var row := _hrow(4)
	params.add_child(row)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 16
	row.add_child(spacer)
	row.add_child(_row_label(param, 64))
	var s := _slider(min_v, max_v, def)
	row.add_child(s)
	chk.toggled.connect(func(on: bool):
		params.visible = on
		if not _sync_guard:
			_commit_effects()
	)
	s.value_changed.connect(func(_v: float):
		if not _sync_guard:
			_commit_effects()
	)
	_effect_rows[fx_type] = {"check": chk, "params": params, "slider": s}
	return [chk, s]

func _effect_extra_slider(fx_type: String, param: String, min_v: float, max_v: float, def: float) -> HSlider:
	var params: VBoxContainer = _effect_rows[fx_type]["params"]
	var row := _hrow(4)
	params.add_child(row)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 16
	row.add_child(spacer)
	row.add_child(_row_label(param, 64))
	var s := _slider(min_v, max_v, def)
	row.add_child(s)
	s.value_changed.connect(func(_v: float):
		if not _sync_guard:
			_commit_effects()
	)
	return s

const CANONICAL_FX_NAMES := {
	"drop_shadow": "Drop Shadow",
	"inner_shadow": "Inner Shadow",
	"outline": "Outline",
	"color_overlay": "Color Overlay",
	"blur": "Blur",
	"gradient_overlay": "Gradient Overlay",
	"inner_glow": "Inner Glow",
	"3d": "3D",
	"threed": "3D",
}

## Writes the effect list back through InspectorCore, preserving any effect
## types this panel doesn't edit.
func _commit_effects() -> void:
	if _sync_guard:
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null or not ic.has_method("apply"):
		return
	var current: Array = []
	var props: Dictionary = ic.current_props() if ic.has_method("current_props") else {}
	if props.has("effects") and not props["effects"].get("mixed", false) and props["effects"]["value"] is Array:
		current = (props["effects"]["value"] as Array).duplicate(true)
	var managed := _effect_rows.keys()
	var out: Array = []
	for fx in current:
		if fx is Dictionary and not managed.has(_fx_type(fx)):
			out.append(fx)
	for t in managed:
		var row: Dictionary = _effect_rows[t]
		if not (row["check"] as CheckBox).button_pressed:
			continue
		var prev := {}
		for fx in current:
			if fx is Dictionary and _fx_type(fx) == t:
				prev = fx.duplicate(true)
		var v: float = (row["slider"] as HSlider).value
		prev["type"] = CANONICAL_FX_NAMES.get(t, t.capitalize())
		prev["enabled"] = true
		match t:
			"drop_shadow":
				prev["blur"] = v
				prev["offset_x"] = prev.get("offset_x", 4.0)
				prev["offset_y"] = prev.get("offset_y", 4.0)
				var alpha: float = _slider_shadow_opacity.value / 100.0 if is_instance_valid(_slider_shadow_opacity) else 0.4
				prev["color"] = Color(0, 0, 0, alpha)
			"inner_shadow":
				prev["blur"] = v
				prev["offset_x"] = prev.get("offset_x", 2.0)
				prev["offset_y"] = prev.get("offset_y", 2.0)
				prev["color"] = prev.get("color", Color(0, 0, 0, 0.5))
			"outline":
				prev["width"] = v
				prev["color"] = prev.get("color", Color(0, 0, 0, 1))
			"color_overlay":
				var c: Color = prev.get("color", Color(0.2, 0.4, 0.9)) if prev.get("color") is Color else Color(0.2, 0.4, 0.9)
				c.a = v / 100.0
				prev["color"] = c
		out.append(prev)
	ic.apply("effects", out)

func _fx_type(fx: Dictionary) -> String:
	return String(fx.get("type", "")).to_lower().replace(" ", "_")

func _sync_effects(effects: Array) -> void:
	var prev_guard := _sync_guard
	_sync_guard = true
	for t in _effect_rows.keys():
		var row: Dictionary = _effect_rows[t]
		var found: Dictionary = {}
		for fx in effects:
			if fx is Dictionary and _fx_type(fx) == t and bool(fx.get("enabled", true)):
				found = fx
		var on := not found.is_empty()
		(row["check"] as CheckBox).set_pressed_no_signal(on)
		(row["params"] as Control).visible = on
		if not on:
			continue
		var s: HSlider = row["slider"]
		match t:
			"drop_shadow":
				s.set_value_no_signal(float(found.get("blur", 6.0)))
				if found.get("color") is Color and is_instance_valid(_slider_shadow_opacity):
					_slider_shadow_opacity.set_value_no_signal((found["color"] as Color).a * 100.0)
			"inner_shadow":
				s.set_value_no_signal(float(found.get("blur", 4.0)))
			"outline":
				s.set_value_no_signal(float(found.get("width", 2.0)))
			"color_overlay":
				if found.get("color") is Color:
					s.set_value_no_signal((found["color"] as Color).a * 100.0)
	_sync_guard = prev_guard

# ── CORE WIRING ──
func _connect_cores() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		if not ic.changed.is_connected(_on_inspector_changed):
			ic.changed.connect(_on_inspector_changed)
		if ic.has_method("current_props"):
			_on_inspector_changed(ic.current_props())
	var cc := get_node_or_null("/root/ColorCore")
	if cc:
		if cc.has_signal("changed") and not cc.changed.is_connected(_on_color_core_changed):
			cc.changed.connect(_on_color_core_changed)
		_on_color_core_changed(cc.fill_color, cc.stroke_color, cc.active_target)

func _set_color_target(target: String) -> void:
	_active_color_target = target
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("set_target"):
		cc.set_target(target)
	_update_swatches_ui(target)
	var active_c: Color = _swatch_fill.color if target == "fill" else _swatch_stroke.color
	_push_to_picker(active_c)
	_update_color_sliders(active_c)

func _update_swatches_ui(target: String) -> void:
	if is_instance_valid(_lbl_color_target):
		_lbl_color_target.text = tr("Relleno") if target == "fill" else tr("Trazo")
	if not is_instance_valid(_swatch_fill) or not is_instance_valid(_swatch_stroke):
		return
	# The active target is drawn on top, like in desktop vector editors.
	var parent := _swatch_fill.get_parent()
	if parent == null:
		return
	if target == "fill":
		parent.move_child(_swatch_fill, parent.get_child_count() - 1)
	else:
		parent.move_child(_swatch_stroke, parent.get_child_count() - 1)

func _toggle_color_mode(hsl: bool) -> void:
	_is_hsl_mode = hsl
	if is_instance_valid(_opt_color_model) and _opt_color_model.selected != (1 if hsl else 0):
		_opt_color_model.select(1 if hsl else 0)
	var labels: Array = ["H", "S", "L"] if hsl else ["R", "G", "B"]
	var maxes: Array = [360.0, 100.0, 100.0] if hsl else [255.0, 255.0, 255.0]
	var lbls := [_lbl_c1, _lbl_c2, _lbl_c3]
	var sliders := [_slider_c1, _slider_c2, _slider_c3]
	var spins := [_spin_c1, _spin_c2, _spin_c3]
	for i in 3:
		lbls[i].text = labels[i]
		sliders[i].max_value = maxes[i]
		spins[i].max_value = maxes[i]
	_update_color_sliders(_get_active_color())

func _get_active_color() -> Color:
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("active_color"):
		return cc.active_color()
	return _swatch_fill.color if is_instance_valid(_swatch_fill) else Color.WHITE

func _update_color_sliders(c: Color) -> void:
	if not is_instance_valid(_slider_c1):
		return
	_sync_guard = true
	var vals: Array = [c.h * 360.0, c.s * 100.0, c.v * 100.0] if _is_hsl_mode else [c.r * 255.0, c.g * 255.0, c.b * 255.0]
	var sliders := [_slider_c1, _slider_c2, _slider_c3]
	var spins := [_spin_c1, _spin_c2, _spin_c3]
	for i in 3:
		sliders[i].value = vals[i]
		spins[i].value = roundf(vals[i])
	_slider_opacity.value = c.a * 100.0
	_lbl_opacity_val.text = str(roundi(c.a * 100.0)) + "%"
	_line_hex.text = c.to_html(false).to_upper()
	_sync_guard = false

func _on_channel_changed(channel_idx: int, val: float) -> void:
	if _sync_guard:
		return
	var cur := _get_active_color()
	var vals := [_slider_c1.value, _slider_c2.value, _slider_c3.value]
	vals[channel_idx] = val
	var new_col: Color
	if _is_hsl_mode:
		new_col = Color.from_hsv(vals[0] / 360.0, vals[1] / 100.0, vals[2] / 100.0, cur.a)
	else:
		new_col = Color(vals[0] / 255.0, vals[1] / 255.0, vals[2] / 255.0, cur.a)
	_apply_selected_color(new_col)

func _on_opacity_slider_changed(val: float) -> void:
	if _sync_guard:
		return
	_lbl_opacity_val.text = str(roundi(val)) + "%"
	var cur := _get_active_color()
	cur.a = val / 100.0
	_apply_selected_color(cur)

func _on_hex_submitted(new_text: String) -> void:
	var clean := new_text.strip_edges().lstrip("#")
	if clean.is_valid_html_color():
		var col := Color.html(clean)
		col.a = _get_active_color().a if clean.length() <= 6 else col.a
		_apply_selected_color(col)

func _apply_selected_color(c: Color) -> void:
	if _active_color_target == "fill" and is_instance_valid(_swatch_fill):
		_swatch_fill.color = c
	elif _active_color_target == "stroke" and is_instance_valid(_swatch_stroke):
		_swatch_stroke.color = c
	var cc := get_node_or_null("/root/ColorCore")
	if cc:
		if cc.has_method("set_color"):
			cc.set_color(c, _active_color_target)
		elif cc.has_method("apply_color"):
			cc.apply_color(c)
	_update_color_sliders(c)
	_push_to_picker(c)

func _push_to_picker(c: Color) -> void:
	if is_instance_valid(_embedded_picker) and _embedded_picker.has_method("set_color") and not _sync_guard:
		_sync_guard = true
		_embedded_picker.set_color(c)
		_sync_guard = false

func _on_color_core_changed(fill: Color, stroke: Color, target: String) -> void:
	_active_color_target = target
	if is_instance_valid(_swatch_fill):
		_swatch_fill.color = fill
	if is_instance_valid(_swatch_stroke):
		_swatch_stroke.color = stroke
	_update_swatches_ui(target)
	var active_c := fill if target == "fill" else stroke
	_update_color_sliders(active_c)
	_push_to_picker(active_c)

func _set_gradient_mode(mode: String) -> void:
	_grad_mode = mode
	if is_instance_valid(_btn_grad_solid):
		_set_segment([_btn_grad_solid, _btn_grad_linear, _btn_grad_radial], ["solid", "linear", "radial"].find(mode))
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("set_fill_mode"):
		cc.set_fill_mode(mode)

func _set_picker_shape(shape_idx: int) -> void:
	_picker_shape = shape_idx
	_set_segment([_btn_shape_circle, _btn_shape_triangle, _btn_shape_square], shape_idx)
	if is_instance_valid(_embedded_picker) and "current_mode" in _embedded_picker:
		_embedded_picker.current_mode = shape_idx

# ── TRANSFORM ──
func _set_active_ref_point(idx: int) -> void:
	_active_ref_point = idx
	for i in range(_ref_points.size()):
		_style_ref_point_button(_ref_points[i], i == idx)

func _style_ref_point_button(btn: Button, active: bool) -> void:
	# punto activo monocromo (sin azul, UI_DESIGN regla 5)
	var on := ProUIStyle.col("ICON_PRIMARY")
	var sb := ProUIStyle.flat(on if active else ProUIStyle.col("INPUT_BG"), 2,
		on if active else ProUIStyle.col("BORDER_STRONG"))
	btn.add_theme_stylebox_override("normal", sb)
	var hov := sb.duplicate() as StyleBoxFlat
	hov.border_color = on
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

func _toggle_aspect_lock() -> void:
	_is_aspect_locked = not _is_aspect_locked
	ProUIStyle.style_toggle(_btn_aspect_lock, _is_aspect_locked)

func _on_x_changed(val: float) -> void:
	if _sync_guard: return
	_apply_inspector_prop("pos_x", val)

func _on_y_changed(val: float) -> void:
	if _sync_guard: return
	_apply_inspector_prop("pos_y", val)

func _on_w_changed(val: float) -> void:
	if _sync_guard: return
	_apply_extent("width", val)

func _on_h_changed(val: float) -> void:
	if _sync_guard: return
	_apply_extent("height", val)

## Width/height edit; with the proportion lock on, both change in one undo step.
func _apply_extent(prop: String, val: float) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	if _live_snap.has(prop):
		# arrastrando: proporción de la foto inicial, escritura en vivo
		var nw := val if prop == "width" else -1.0
		var nh := val if prop == "height" else -1.0
		if _is_aspect_locked and _live_ratio > 0.0:
			if prop == "width":
				nh = val * _live_ratio
			else:
				nw = val / _live_ratio
		var vals := {}
		if nw > 0.0: vals["width"] = maxf(0.0001, nw)
		if nh > 0.0: vals["height"] = maxf(0.0001, nh)
		_live_set(vals)
		return
	if not _is_aspect_locked or not ic.has_method("apply_multi"):
		ic.apply(prop, val)
		return
	var props: Dictionary = ic.current_props()
	if not props.has("width") or not props.has("height") or props["width"]["mixed"] or props["height"]["mixed"]:
		ic.apply(prop, val)
		return
	var w: float = props["width"]["value"]
	var h: float = props["height"]["value"]
	if w <= 0.0 or h <= 0.0:
		ic.apply(prop, val)
		return
	var ratio := h / w
	var nw := val if prop == "width" else val / ratio
	var nh := val if prop == "height" else val * ratio
	ic.apply_multi({"width": nw, "height": nh}, "Escalar proporcional")

func _on_rotation_changed(val: float) -> void:
	if _sync_guard: return
	_apply_inspector_prop("rotation", val)

func _rotate_by(delta_deg: float) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var props: Dictionary = ic.current_props()
	if not props.has("rotation"):
		return
	var cur: float = float(props["rotation"].get("value", 0.0))
	ic.apply("rotation", fposmod(cur + delta_deg, 360.0))

func _on_transform_reset() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var props: Dictionary = ic.current_props()
	var reset_map := {}
	if props.has("rotation"):
		reset_map["rotation"] = 0.0
	for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
		if props.has(p):
			reset_map[p] = 0.0
	if reset_map.is_empty():
		return
	if ic.has_method("apply_multi"):
		ic.apply_multi(reset_map, tr("Restablecer transformación"))
	else:
		for k in reset_map:
			ic.apply(k, reset_map[k])

func _toggle_object_lock() -> void:
	ContextMenuActions.execute("toggle_lock", self)
	_sync_object_lock_state()

func _sync_object_lock_state() -> void:
	if not is_instance_valid(_btn_obj_lock):
		return
	var locked := false
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("get_selected"):
		for n in sm.get_selected():
			if is_instance_valid(n) and ("locked" in n) and bool(n.get("locked")):
				locked = true
				break
	ProUIStyle.style_toggle(_btn_obj_lock, locked)

func _ensure_presets_window() -> void:
	if is_instance_valid(_config_window):
		return
	var scene := load("res://scenes/ui/panel_config_windows_element.tscn") as PackedScene
	if scene == null:
		return
	_config_window = scene.instantiate() as Control
	_config_window.name = "Panel_config_windows_element"
	add_child(_config_window)
	_config_window.visible = false
	if "target_mode" in _config_window:
		_config_window.target_mode = 0   # Auto: polígono/forma seleccionada o artboard activo
	if _config_window.has_signal("closed"):
		_config_window.closed.connect(func():
			if is_instance_valid(_btn_presets):
				ProUIStyle.style_toggle(_btn_presets, false)
		)
	_config_window.visibility_changed.connect(func():
		if is_instance_valid(_btn_presets) and is_instance_valid(_config_window):
			ProUIStyle.style_toggle(_btn_presets, _config_window.visible)
	)

func _toggle_presets_window() -> void:
	_ensure_presets_window()
	if not is_instance_valid(_config_window):
		return
	_config_window.visible = not _config_window.visible
	if _config_window.visible:
		_position_presets_window()
	if is_instance_valid(_btn_presets):
		ProUIStyle.style_toggle(_btn_presets, _config_window.visible)

func _position_presets_window() -> void:
	if not is_instance_valid(_config_window):
		return
	_config_window.top_level = true
	_config_window.z_index = 240
	var vp_rect := get_viewport_rect()
	var safe := Rect2(vp_rect.position + Vector2(12, 36), vp_rect.size - Vector2(24, 60))
	var win := _config_window.get_combined_minimum_size().max(_config_window.size)
	var x := global_position.x - win.x - 8.0
	if x < safe.position.x:
		x = global_position.x + size.x + 8.0
	x = clampf(x, safe.position.x, maxf(safe.position.x, safe.end.x - win.x))
	var y := clampf(global_position.y, safe.position.y, maxf(safe.position.y, safe.end.y - win.y))
	# a 10 px de las reglas y del estudio (antes tapaba la regla horizontal)
	_config_window.global_position = AdaptiveUIManager.fit_floating(self, Rect2(Vector2(x, y), win)).position

## Adapta visualmente PageSection al estilo plano Pro sin tocar el componente compartido con Modern.
func _style_pro_page_section(page: PageSection) -> void:
	if not is_instance_valid(page):
		return
	var normal_sb := ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 3, ProUIStyle.col("INPUT_BORDER"), 6, 2)
	var hover_sb := ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 3, ProUIStyle.col("BORDER_STRONG"), 6, 2)
	var pressed_sb := ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 3, ProUIStyle.col("BORDER_STRONG"), 6, 2)
	for btn in [page.btn_rotate, page.btn_sizes]:
		if not is_instance_valid(btn):
			continue
		btn.custom_minimum_size.y = ProUIStyle.ROW_H
		btn.add_theme_stylebox_override("normal", normal_sb)
		btn.add_theme_stylebox_override("hover", hover_sb)
		btn.add_theme_stylebox_override("pressed", pressed_sb)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
		btn.add_theme_color_override("font_hover_color", ProUIStyle.col("PANEL_TEXT"))
	if is_instance_valid(page.swatch):
		var sw_sb := ProUIStyle.flat(Color(0, 0, 0, 0), 3, ProUIStyle.col("BORDER_STRONG"), 2, 2)
		page.swatch.custom_minimum_size = Vector2(26, ProUIStyle.ROW_H)
		page.swatch.add_theme_stylebox_override("normal", sw_sb)
		page.swatch.add_theme_stylebox_override("hover", sw_sb)
		page.swatch.add_theme_stylebox_override("pressed", sw_sb)
		page.swatch.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

# ── STROKE ──
func _set_stroke_style(style_idx: int) -> void:
	_stroke_style = style_idx
	_set_segment([_btn_stroke_solid, _btn_stroke_dash], style_idx)
	_row_dash_params.visible = style_idx == 1
	if not _sync_guard:
		_apply_inspector_prop("stroke_style", style_idx)

func _set_stroke_cap(cap_idx: int) -> void:
	_stroke_cap = cap_idx
	_set_segment([_btn_cap_butt, _btn_cap_round, _btn_cap_square], cap_idx)
	if _sync_guard:
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply_multi"):
		ic.apply_multi({"stroke_cap_start": cap_idx, "stroke_cap_end": cap_idx}, "Remate de trazo")

func _set_stroke_align(align_idx: int) -> void:
	_stroke_align = align_idx
	_set_segment([_btn_align_center, _btn_align_inside, _btn_align_outside], align_idx)
	if not _sync_guard:
		_apply_inspector_prop("stroke_align", align_idx)

func _on_dash_params_changed(_v: float) -> void:
	if _sync_guard: return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply_multi"):
		ic.apply_multi({"stroke_dash_len": _spin_dash_len.value, "stroke_dash_gap": _spin_dash_gap.value}, "Guiones de trazo")

# ── TEXT ──
func _switch_typography_subtab(idx: int) -> void:
	_typo_subtab = idx
	_set_segment([_tab_typo_general, _tab_typo_parrafo], idx)
	# Con la página bloqueada (sin texto seleccionado) solo se recuerda qué
	# sub-pestaña mostrar al desbloquear; no se vuelve a enseñar nada.
	var note := _sec_typography.get_node_or_null("GateNote") as Control if is_instance_valid(_sec_typography) else null
	var gated := note != null and note.visible
	for pair in [[_box_typo_general, idx == 0], [_box_typo_parrafo, idx == 1]]:
		var box = pair[0]
		if not is_instance_valid(box):
			continue
		if gated:
			box.set_meta("gate_prev", bool(pair[1]))
			box.visible = false
		else:
			box.visible = bool(pair[1])

func _set_text_alignment(align_idx: int) -> void:
	_text_align = align_idx
	_set_segment([_btn_text_align_left, _btn_text_align_center, _btn_text_align_right, _btn_text_align_justify], align_idx)
	if not _sync_guard:
		_apply_inspector_prop("text_align", TEXT_ALIGN_MODES[align_idx])

func _set_text_valign(valign_idx: int) -> void:
	_text_valign = valign_idx
	_set_segment([_btn_valign_top, _btn_valign_middle, _btn_valign_bottom], valign_idx)
	if not _sync_guard:
		_apply_inspector_prop("text_valign", TEXT_VALIGN_MODES[valign_idx])

func _toggle_style_bold() -> void:
	var to_bold := true
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("current_props"):
		var props: Dictionary = ic.current_props()
		if props.has("font_weight") and not bool(props["font_weight"].get("mixed", false)):
			to_bold = int(props["font_weight"].get("value", 400)) < 700
	if not _sync_guard:
		_apply_inspector_prop("font_weight", 700 if to_bold else 400)
	ProUIStyle.style_toggle(_btn_style_bold, to_bold)

func _toggle_style_italic() -> void:
	var to_italic := true
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("current_props"):
		var props: Dictionary = ic.current_props()
		if props.has("font_italic") and not bool(props["font_italic"].get("mixed", false)):
			to_italic = not bool(props["font_italic"].get("value", false))
	if not _sync_guard:
		_apply_inspector_prop("font_italic", to_italic)
	ProUIStyle.style_toggle(_btn_style_italic, to_italic)

func _apply_case_transform(mode: String) -> void:
	# Solo lo SELECCIONADO si se está editando (antes, siempre el texto entero).
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply_case"):
		ic.apply_case(mode)

func _threading_targets() -> Array:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("get_selected"):
		return sm.get_selected()
	return []

func _on_unlink_threading_pressed() -> void:
	for node in _threading_targets():
		ParagraphThreading.unlink_next(node)

func _on_reflow_threading_pressed() -> void:
	var heads: Array = []
	for node in _threading_targets():
		var head := ParagraphThreading.get_chain_head(node)
		if is_instance_valid(head) and head not in heads:
			heads.append(head)
	for head in heads:
		ParagraphThreading.reflow_chain(head)

func _apply_inspector_prop(prop: String, val: Variant) -> void:
	if _live_snap.has(prop):
		_live_set({prop: val})
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(prop, val)

# ── SYNC FROM INSPECTORCORE ──
func _prop(props: Dictionary, key: String) -> Variant:
	if props.has(key) and not props[key].get("mixed", false):
		return props[key]["value"]
	return null

func _ic_apply(props: Dictionary) -> void:
	if not is_instance_valid(_spin_x):
		return
	_gate_pages(props)
	_sync_guard = true
	_has_selection = not props.is_empty() and props.has("pos_x")
	for btn in [_btn_obj_lock, _btn_rot_ccw, _btn_rot_cw, _btn_transform_reset]:
		if is_instance_valid(btn):
			btn.disabled = not _has_selection
	_sync_object_lock_state()
	var v: Variant
	v = _prop(props, "pos_x")
	if v != null: _spin_x.value = v
	v = _prop(props, "pos_y")
	if v != null: _spin_y.value = v
	v = _prop(props, "width")
	if v != null: _spin_w.value = v
	v = _prop(props, "height")
	if v != null: _spin_h.value = v
	v = _prop(props, "rotation")
	if v != null:
		_spin_rot.value = v
		_clock_rot.angle_degrees = v
	v = _prop(props, "stroke_width")
	if v != null: _spin_stroke_w.set_value_no_signal(float(v))
	v = _prop(props, "stroke_style")
	if v != null: _set_stroke_style(int(v))
	v = _prop(props, "stroke_cap_start")
	if v != null: _set_stroke_cap(clampi(int(v), 0, 2))
	v = _prop(props, "stroke_align")
	if v != null: _set_stroke_align(clampi(int(v), 0, 2))
	v = _prop(props, "stroke_dash_len")
	if v != null: _spin_dash_len.value = v
	v = _prop(props, "stroke_dash_gap")
	if v != null: _spin_dash_gap.value = v
	v = _prop(props, "fill_color")
	if v is Color and is_instance_valid(_swatch_fill): _swatch_fill.color = v
	v = _prop(props, "stroke_color")
	if v is Color and is_instance_valid(_swatch_stroke): _swatch_stroke.color = v
	var active_c: Color = _swatch_fill.color if _active_color_target == "fill" else _swatch_stroke.color
	_update_color_sliders(active_c)
	_push_to_picker(active_c)
	v = _prop(props, "font_size")
	if v != null: _spin_font_size.value = v
	v = _prop(props, "letter_spacing")
	if v != null: _spin_tracking.value = v
	v = _prop(props, "line_spacing")
	if v != null: _spin_leading.value = v
	v = _prop(props, "indent_left")
	if v != null and is_instance_valid(_spin_indent_l): _spin_indent_l.value = v
	v = _prop(props, "indent_right")
	if v != null and is_instance_valid(_spin_indent_r): _spin_indent_r.value = v
	v = _prop(props, "indent_first")
	if v != null and is_instance_valid(_spin_indent_first): _spin_indent_first.value = v
	for sp_prop: String in _para_space_fields:
		v = _prop(props, sp_prop)
		if v != null and is_instance_valid(_para_space_fields[sp_prop]): _para_space_fields[sp_prop].value = v
	v = _prop(props, "font_family")
	if v != null:
		var fi := FONT_FAMILIES.find(String(v))
		if fi >= 0: _opt_font_family.select(fi)
	v = _prop(props, "font_weight")
	if v != null:
		var wi := FONT_WEIGHTS.find(int(v))
		if wi >= 0: _opt_font_weight.select(wi)
	v = _prop(props, "text_align")
	if v != null:
		var ai := TEXT_ALIGN_MODES.find(String(v))
		if ai >= 0: _set_text_alignment(ai)
	v = _prop(props, "effects")
	_sync_effects(v if v is Array else [])
	_sync_guard = false

# ── FULL COLOR PICKER POPOVER ──
func _ensure_color_popover() -> void:
	if is_instance_valid(_color_popover):
		return
	_color_popover = PanelContainer.new()
	_color_popover.top_level = true
	_color_popover.visible = false
	_color_popover.z_index = 250
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 6, ProUIStyle.col("BORDER_STRONG"), 8, 8)
	sb.shadow_color = Color(0, 0, 0, 0.35 if ProUIStyle.is_dark() else 0.14)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 4)
	_color_popover.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_color_popover.add_child(vbox)
	var header := _hrow(4)
	_color_popover_header_title = ProUIStyle.label(tr("Selector de color"))
	_color_popover_header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_color_popover_header_title)
	var btn_close := ProUIStyle.action_button("✕", "", tr("Cerrar"))
	btn_close.pressed.connect(func(): _color_popover.visible = false)
	header.add_child(btn_close)
	vbox.add_child(header)

	var scene := load("res://scenes/ui/pickr_color_tool.tscn")
	if scene:
		_pickr_instance = scene.instantiate() as GestorColor
		vbox.add_child(_pickr_instance)
		if _pickr_instance and _pickr_instance.has_signal("color_actualizado"):
			_pickr_instance.color_actualizado.connect(func(col: Color): _apply_selected_color(col))
	add_child(_color_popover)

func _open_color_popover(target: String, anchor: Control) -> void:
	_ensure_color_popover()
	if not is_instance_valid(_color_popover):
		return
	if _color_popover.visible and _active_color_target == target and _color_popover_anchor == anchor:
		_color_popover.visible = false
		return
	_active_color_target = target
	_color_popover_anchor = anchor
	if is_instance_valid(_color_popover_header_title):
		match target:
			"fill": _color_popover_header_title.text = tr("Relleno")
			"stroke": _color_popover_header_title.text = tr("Trazo")
			_: _color_popover_header_title.text = tr("Selector de color")
	var cc := get_node_or_null("/root/ColorCore")
	var cur_col: Color = (cc.fill_color if target == "fill" else cc.stroke_color) if cc else (_swatch_fill.color if target == "fill" else _swatch_stroke.color)
	if cc and cc.has_method("set_target"):
		cc.set_target(target)
	if is_instance_valid(_pickr_instance) and _pickr_instance.has_method("mostrar_color"):
		_pickr_instance.mostrar_color(cur_col)
	_color_popover.visible = true
	_color_popover.reset_size()
	var pop_w: float = _color_popover.size.x if _color_popover.size.x > 0 else 240.0
	var vp_rect := get_viewport_rect()
	var pos_x: float
	var pos_y: float
	if is_instance_valid(anchor) and not is_ancestor_of(anchor):
		# Anclado a un botón externo (p.ej. ProContextBar): abrir justo debajo
		pos_x = clampf(anchor.global_position.x, 8.0, maxf(8.0, vp_rect.size.x - pop_w - 8.0))
		pos_y = anchor.global_position.y + anchor.size.y + 4.0
	else:
		pos_x = global_position.x - pop_w - 8.0
		if pos_x < 8.0:
			pos_x = global_position.x + size.x + 8.0
		pos_x = clampf(pos_x, 8.0, maxf(8.0, vp_rect.size.x - pop_w - 8.0))
		pos_y = anchor.global_position.y - 20.0
	pos_y = clampf(pos_y, 36.0, maxf(36.0, vp_rect.size.y - _color_popover.size.y - 10.0))
	_color_popover.global_position = Vector2(pos_x, pos_y)

func _input(event: InputEvent) -> void:
	if is_instance_valid(_config_window) and _config_window.is_visible_in_tree():
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_config_window.visible = false
			if is_instance_valid(_btn_presets):
				ProUIStyle.style_toggle(_btn_presets, false)
			if get_viewport():
				get_viewport().set_input_as_handled()
			return
	if not (is_instance_valid(_color_popover) and _color_popover.is_visible_in_tree()):   # VAL-67
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_color_popover.visible = false
		if get_viewport():
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		var mp := get_global_mouse_position()
		for c in [_color_popover, _swatch_fill, _swatch_stroke, _btn_open_picker, _color_popover_anchor]:
			if is_instance_valid(c) and ProUIStyle.hit_deep(c, mp):
				return
		_color_popover.visible = false


## Etiquetas largas sin salto de línea: lo activan, para que quepan en una
## ventana flotante estrecha.
static func _wrap_long_labels(page: Control) -> void:
	for l in page.find_children("*", "Label", true, false):
		var lb := l as Label
		if lb.autowrap_mode == TextServer.AUTOWRAP_OFF and not lb.clip_text and lb.get_minimum_size().x > 180.0 \
				and not (lb.get_parent() is HBoxContainer or lb.get_parent() is GridContainer):
			lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lb.custom_minimum_size.x = 0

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


# ── Arrastre EN VIVO de los campos de Transformar (rendimiento) ─────────────
# Antes cada movimiento hacía apply completo (escritura + deshacer + aviso
# pesado de estilo, ~3-8 ms). Ahora, como en el lienzo: foto al empezar,
# UNA escritura por fotograma con el último valor y aviso ligero; al soltar,
# un solo paso de deshacer.
var _live_snap := {}          # prop -> {figura: valor de antes}
var _live_pending := {}       # prop -> último valor pedido
var _live_queued := false
var _live_ratio := 0.0        # alto / ancho de la foto (candado de proporción)

func _bind_live() -> void:
	var specs := [[_spin_x, ["pos_x"], "Mover"], [_spin_y, ["pos_y"], "Mover"],
		[_spin_w, ["width", "height"], "Escalar"], [_spin_h, ["width", "height"], "Escalar"],
		[_spin_rot, ["rotation"], "Rotar"]]
	for sp in specs:
		var nf = sp[0]
		if not (nf is NumericField) or nf.drag_started.is_connected(_live_begin):
			continue
		var props: Array = sp[1]
		var label: String = sp[2]
		nf.drag_started.connect(_live_begin.bind(props))
		nf.drag_ended.connect(_live_end.bind(label))

func _live_begin(props: Array) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null or not ic.has_method("commit_live_multi"):
		return
	_live_snap.clear()
	_live_pending.clear()
	_live_ratio = 0.0
	var sel: Array = ic.selection()
	if sel.is_empty():
		return
	for p in props:
		var d := {}
		for sh in sel:
			d[sh] = ic._read(sh, p)
		_live_snap[p] = d
	if _live_snap.has("width") and _live_snap.has("height"):
		var w0 = _live_snap["width"].get(sel[0])
		var h0 = _live_snap["height"].get(sel[0])
		if (w0 is float or w0 is int) and (h0 is float or h0 is int) and float(w0) > 0.0:
			_live_ratio = float(h0) / float(w0)
		if ic.has_method("snapshot_live_geom"):
			ic.snapshot_live_geom(sel)

func _live_set(vals: Dictionary) -> void:
	for k in vals:
		_live_pending[k] = vals[k]
	if not _live_queued:
		_live_queued = true
		_live_flush.call_deferred()

func _live_flush() -> void:
	_live_queued = false
	if _live_pending.is_empty():
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		_live_pending.clear()
		return
	for p in _live_pending:
		for sh in ic.selection():
			ic._write(sh, p, _live_pending[p])
	# el campo compañero (H/W con candado) se pone a mano; los demás paneles
	# se sincronizan al soltar (aviso completo del paso de deshacer)
	_sync_guard = true
	if _live_pending.has("width") and is_instance_valid(_spin_w):
		_spin_w.set_value_silent(float(_live_pending["width"]))
	if _live_pending.has("height") and is_instance_valid(_spin_h):
		_spin_h.set_value_silent(float(_live_pending["height"]))
	_sync_guard = false
	_live_pending.clear()
	ic.post_write_live(false)

func _live_end(label: String) -> void:
	if _live_snap.is_empty():
		return
	_live_flush()   # último valor antes del paso de deshacer
	var ic := get_node_or_null("/root/InspectorCore")
	var snap := _live_snap.duplicate()
	_live_snap.clear()
	if ic and ic.has_method("commit_live_multi"):
		ic.commit_live_multi(snap, tr(label))
