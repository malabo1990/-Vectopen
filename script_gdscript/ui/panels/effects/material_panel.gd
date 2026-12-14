# =============================================================================
# RUTA: res://script_gdscript/ui/panels/effects/material_panel.gd
# ESTUDIO DE MATERIALES VECTORIALES PBR 2D (estilo Blender / Godot Principled):
#   · 12 presets con muestra de color (Oro, Plata, Cromo, Cobre, Acero cep.,
#     Carbono, Holográfico, Cristal, Mármol, Madera, Plástico, Neón vivo)
#   · 3 pestañas limpias de parámetros compartidos en vivo:
#     [Superficie] Color base, Mezcla, 7 Texturas procedurales, Escala
#     [PBR / Luz]  Metálico, Rugosidad, Especular, Rim 3D, Bisel, AO, Ángulo luz
#     [Efectos]    Vidrio, Color emisión, Emisión, Grano, Animación
# =============================================================================
extends PanelContainer

const VectorMat = preload("res://script_gdscript/shapes/vector_material.gd")
const FxUI = preload("res://script_gdscript/ui/panels/effects/fx_ui.gd")
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")

const PANEL_NAME := "Material"
const BUTTON_NAME := "ButtonMaterial"

## Orden de la biblioteca (22 plantillas en 5 familias: vector_material.gd).
var PRESET_ORDER: Array = VectorMat.library_order()
const THUMB_PX := 44
const TILE := Vector2(60, 64)

var _grid: GridContainer = null
var _mine_grid: GridContainer = null
var _mine_empty: Label = null
var _cat_btns := {}
var _category := ""
var _tiles := {}          # id -> Button (plantillas y propios)
var _sliders := {}
var _val_labels := {}
var _base_color_btn: ColorPickerButton = null
var _emiss_color_btn: ColorPickerButton = null
var _pattern_opt: OptionButton = null
var _tab_btns := {}
var _tab_pages := {}
var _active_tab := "surface"
var _status: Label = null
var _clear_btn: Button = null
var _dup_btn: Button = null
var _name_edit: LineEdit = null
var _editor_box: VBoxContainer = null
var _title_lbl: Label = null
var _sections: Array = []
var _labels: Array = []
var _buttons: Array = []
var _seg: Array = []
var _active_id := ""
var _syncing := false
# edición en curso (un paso de Ctrl+Z por ráfaga de cambios)
var _patch_id := ""
var _patch_before := {}
var _patch_users: Array = []
var _patch_timer: Timer = null

static func install(effects_panel: Control) -> Control:
	if effects_panel == null:
		return null
	var content := effects_panel.get_parent() as Container
	if content == null:
		return null
	var existing := content.get_node_or_null(PANEL_NAME) as Control
	if existing != null:
		return existing
	var header := content.get_parent().get_node_or_null("MarginContainer/HBoxContainer") as HBoxContainer if content.get_parent() else null
	var panel: Control = load("res://script_gdscript/ui/panels/effects/material_panel.gd").new()
	panel.name = PANEL_NAME
	panel.visible = false
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(280, 380)
	content.add_child(panel)

	if header != null and header.get_node_or_null(BUTTON_NAME) == null:
		var model := header.get_node_or_null("ButtonScript") as Button
		var btn: Button = (model.duplicate() as Button) if model else Button.new()
		btn.name = BUTTON_NAME
		btn.text = TranslationServer.translate("Material")
		btn.tooltip_text = TranslationServer.translate("Materiales vectoriales PBR 2D (oro, cromo, carbono, holográfico, cristal, madera…)")
		var spacer := header.get_node_or_null("Spacer")
		header.add_child(btn)
		if spacer:
			header.move_child(btn, spacer.get_index())
			(spacer as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.pressed.connect(func() -> void:
			for ch in content.get_children():
				if ch is CanvasItem:
					(ch as CanvasItem).visible = (ch == panel)
			header.set_meta("fx_ui_active", btn)
			FxUI.style_tabs(header, btn)
			panel.sync_selection())
		FxUI.style_window(content.owner as Control)
		FxUI.wire_tabs(header, header.get_node_or_null("ButtonEffects") as Button)
		FxUI.restyle_tabs(header)
		_fit_window.call_deferred(content.owner as Control, header)
	return panel

static func _fit_window(win: Control, header: Control) -> void:
	if not is_instance_valid(win) or not is_instance_valid(header):
		return
	var need := 0.0
	var root_c := win.get_child(0) as Control if win.get_child_count() > 0 else null
	if root_c:
		need = root_c.get_combined_minimum_size().x
	var extra := need - win.size.x
	if extra > 0.5:
		win.offset_left -= ceilf(extra)

func _ready() -> void:
	_build()
	_apply_theme()
	_switch_tab("surface")
	_patch_timer = Timer.new()
	_patch_timer.one_shot = true
	_patch_timer.wait_time = 0.6
	_patch_timer.timeout.connect(_commit_patch)
	add_child(_patch_timer)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)   # oculto: se re-estila al mostrarse
	elif tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m: String) -> void: _apply_theme())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p) -> void:
			if is_visible_in_tree():
				sync_selection())
	visibility_changed.connect(func() -> void:
		if visible:
			_apply_theme()
			sync_selection()
			_refresh_thumbs())

func _apply_theme() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(self)
	TPS.apply_frame(self)
	if is_instance_valid(_title_lbl):
		TPS.style_title(_title_lbl)
	if is_instance_valid(_status):
		TPS.style_muted(_status)
	if is_instance_valid(_mine_empty):
		TPS.style_muted(_mine_empty)
	for sl in _sections:
		TPS.style_section_label(sl)
	for l in _labels:
		if is_instance_valid(l):
			TPS.style_text(l)
	for b in _buttons:
		if is_instance_valid(b):
			TPS.style_action(b)
	for tk in _tab_btns.keys():
		TPS.style_toggle(_tab_btns[tk] as Button, tk == _active_tab)
	for ck in _cat_btns.keys():
		TPS.style_toggle(_cat_btns[ck] as Button, ck == _category)
	_style_tiles()

func set_compact(on: bool) -> void:
	if is_instance_valid(_title_lbl):
		_title_lbl.visible = not on
	if on:
		custom_minimum_size = Vector2(0, 0)
		if get_child_count() > 0 and get_child(0) is ScrollContainer:
			var sc := get_child(0) as ScrollContainer
			if sc.get_child_count() > 0:
				var inner := sc.get_child(0)
				sc.remove_child(inner)
				add_child(inner)
			sc.visible = false
			sc.custom_minimum_size = Vector2(0, 0)

func _swatch_icon(hex: String) -> ImageTexture:
	var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	var col := Color.from_string(hex, Color.WHITE)
	img.fill(col)
	for x in 12:
		img.set_pixel(x, 0, col.darkened(0.35))
		img.set_pixel(x, 11, col.darkened(0.35))
		img.set_pixel(0, x, col.darkened(0.35))
		img.set_pixel(11, x, col.darkened(0.35))
	return ImageTexture.create_from_image(img)

func _section(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	parent.add_child(l)
	_sections.append(l)
	return l

func _build() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var margin := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k, 8)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	margin.add_child(vb)

	_title_lbl = Label.new()
	_title_lbl.text = tr("Materiales")
	vb.add_child(_title_lbl)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 11)
	vb.add_child(_status)

	# ── BIBLIOTECA: plantillas con miniatura (como Blender / Cinema 4D) ──────
	_section(vb, tr("Biblioteca"))
	var cats := HFlowContainer.new()
	cats.add_theme_constant_override("h_separation", 3)
	cats.add_theme_constant_override("v_separation", 3)
	vb.add_child(cats)
	var all_cats: Array = [["", "Todo"]]
	for c in VectorMat.CATEGORIES:
		all_cats.append([String(c[0]), String(c[1])])
	for cdef in all_cats:
		var cb := Button.new()
		cb.text = tr(String(cdef[1]))
		cb.toggle_mode = true
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(0, 22)
		cb.add_theme_font_size_override("font_size", 10)
		var ck := String(cdef[0])
		cb.pressed.connect(func() -> void: _set_category(ck))
		cats.add_child(cb)
		_cat_btns[ck] = cb

	_grid = GridContainer.new()
	_grid.name = "Library"
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(_grid)
	for pid in PRESET_ORDER:
		var data: Dictionary = VectorMat.PRESETS[pid]
		var t := _tile(String(pid), tr(String(data.get("name", pid))), data)
		t.name = "Preset_" + String(pid)
		_grid.add_child(t)

	# ── MIS MATERIALES (del documento) + crear nuevo paramétrico ─────────────
	_section(vb, tr("Mis materiales"))
	_mine_grid = GridContainer.new()
	_mine_grid.name = "Mine"
	_mine_grid.columns = 4
	_mine_grid.add_theme_constant_override("h_separation", 4)
	_mine_grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(_mine_grid)
	_mine_empty = Label.new()
	_mine_empty.text = tr("Pulsa «+ Nuevo» o edita una plantilla: se guarda aquí como material propio.")
	_mine_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mine_empty.add_theme_font_size_override("font_size", 10)
	vb.add_child(_mine_empty)

	# ── EDITOR PARAMÉTRICO ───────────────────────────────────────────────────
	_editor_box = VBoxContainer.new()
	_editor_box.add_theme_constant_override("separation", 5)
	vb.add_child(_editor_box)
	_section(_editor_box, tr("Editar material"))
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 4)
	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(0, 24)
	_name_edit.placeholder_text = tr("Nombre del material")
	_name_edit.add_theme_font_size_override("font_size", 11)
	_name_edit.text_submitted.connect(func(t: String) -> void: _rename(t))
	_name_edit.focus_exited.connect(func() -> void: _rename(_name_edit.text))
	_dup_btn = Button.new()
	_dup_btn.text = tr("Duplicar")
	_dup_btn.tooltip_text = tr("Crea un material propio a partir de este y lo aplica a la selección")
	_dup_btn.focus_mode = Control.FOCUS_NONE
	_dup_btn.custom_minimum_size = Vector2(0, 24)
	_dup_btn.pressed.connect(func() -> void: _new_material(true))
	_buttons.append(_dup_btn)
	nrow.add_child(_name_edit)
	nrow.add_child(_dup_btn)
	_editor_box.add_child(nrow)

	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 4)
	for ts in [["surface", "Superficie"], ["pbr", "Reflejo"], ["fx", "Luz y efectos"]]:
		var tb := Button.new()
		tb.text = tr(String(ts[1]))
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 23)
		tb.add_theme_font_size_override("font_size", 10)
		var tk := String(ts[0])
		tb.pressed.connect(func() -> void: _switch_tab(tk))
		trow.add_child(tb)
		_tab_btns[tk] = tb
	_editor_box.add_child(trow)

	# Superficie: color, textura procedural, escala
	var p_surf := _make_page(_editor_box, "surface")
	_base_color_btn = _color_row(p_surf, "Color base", "base_tint")
	_add_slider(p_surf, "tint_mix", "Mezcla color", 0.0, 1.0, 0.05)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	var pl := Label.new()
	pl.text = tr("Textura")
	pl.custom_minimum_size = Vector2(88, 0)
	pl.add_theme_font_size_override("font_size", 11)
	_labels.append(pl)
	_pattern_opt = OptionButton.new()
	_pattern_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pattern_opt.custom_minimum_size = Vector2(0, 23)
	_pattern_opt.focus_mode = Control.FOCUS_NONE
	_pattern_opt.add_theme_font_size_override("font_size", 10)
	for pn in VectorMat.PATTERN_NAMES:
		_pattern_opt.add_item(tr(pn))
	_pattern_opt.item_selected.connect(func(idx: int) -> void:
		_on_patch({"pattern_type": idx})
		_commit_patch())
	prow.add_child(pl)
	prow.add_child(_pattern_opt)
	p_surf.add_child(prow)
	_add_slider(p_surf, "pattern_scale", "Escala textura", 0.25, 3.5, 0.05)
	_add_slider(p_surf, "grain_amount", "Grano", 0.0, 1.0, 0.05)

	# Reflejo (Principled BSDF)
	var p_pbr := _make_page(_editor_box, "pbr")
	_add_slider(p_pbr, "metallic", "Metálico", 0.0, 1.0, 0.05)
	_add_slider(p_pbr, "roughness", "Rugosidad", 0.04, 1.0, 0.04)
	_add_slider(p_pbr, "spec_intensity", "Especular", 0.0, 2.2, 0.05)
	_add_slider(p_pbr, "fresnel_rim", "Brillo de borde", 0.0, 1.4, 0.05)
	_add_slider(p_pbr, "glass_amount", "Vidrio", 0.0, 1.0, 0.05)

	# Luz y efectos
	var p_fx := _make_page(_editor_box, "fx")
	_add_slider(p_fx, "light_angle", "Ángulo luz", -3.14, 3.14, 0.1)
	_add_slider(p_fx, "bevel_strength", "Relieve", 0.0, 1.0, 0.05)
	_add_slider(p_fx, "ao_strength", "Sombra interna", 0.0, 1.0, 0.05)
	_emiss_color_btn = _color_row(p_fx, "Color emisión", "emission_color")
	_add_slider(p_fx, "emission_strength", "Emisión", 0.0, 2.0, 0.05)
	_add_slider(p_fx, "anim_speed", "Animación", 0.0, 4.0, 0.1)

	_clear_btn = Button.new()
	_clear_btn.text = tr("Quitar material")
	_clear_btn.focus_mode = Control.FOCUS_NONE
	_clear_btn.custom_minimum_size = Vector2(0, 26)
	_clear_btn.pressed.connect(_on_clear)
	_buttons.append(_clear_btn)
	vb.add_child(_clear_btn)
	_set_category("")

func _color_row(parent: Control, label: String, key: String) -> ColorPickerButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = tr(label)
	l.custom_minimum_size = Vector2(88, 0)
	l.add_theme_font_size_override("font_size", 11)
	_labels.append(l)
	var cb := ColorPickerButton.new()
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.custom_minimum_size = Vector2(0, 22)
	cb.focus_mode = Control.FOCUS_NONE
	cb.color_changed.connect(func(c: Color) -> void: _on_patch({key: "#" + c.to_html(false)}))
	cb.popup_closed.connect(_commit_patch)
	row.add_child(l)
	row.add_child(cb)
	parent.add_child(row)
	return cb

## Ficha de material: miniatura (esfera) + nombre debajo.
func _tile(id: String, label: String, data: Dictionary) -> Button:
	var b := Button.new()
	b.custom_minimum_size = TILE
	b.focus_mode = Control.FOCUS_NONE
	b.text = label
	b.tooltip_text = label
	b.clip_text = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.expand_icon = false
	b.add_theme_font_size_override("font_size", 9)
	var th := VectorMat.cached_thumb(data, THUMB_PX)
	b.icon = th if th else _swatch_icon(String(data.get("base_tint", "#cccccc")))
	b.set_meta("mat_id", id)
	b.pressed.connect(func() -> void: _apply_material(id))
	_tiles[id] = b
	return b

func _style_tiles() -> void:
	for id in _tiles.keys():
		var b: Button = _tiles[id]
		if not is_instance_valid(b):
			continue
		var on := String(id) == _active_id
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var bg := ProUIStyle.col("BUTTON_HOVER") if st in ["hover", "hover_pressed"] else Color(0, 0, 0, 0)
			var sb := ProUIStyle.flat(bg, 6, ProUIStyle.col("BORDER_STRONG") if on else Color(0, 0, 0, 0), 2, 3)
			sb.set_border_width_all(2 if on else 0)
			b.add_theme_stylebox_override(st, sb)
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT" if on else "TEXT_SECONDARY"))
		# la miniatura es la imagen real: sin teñir con el color de iconos
		for ik in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
			b.add_theme_color_override(ik, Color.WHITE)

func _set_category(key: String) -> void:
	_category = key
	var allowed: Array = []
	for c in VectorMat.CATEGORIES:
		if key == "" or String(c[0]) == key:
			allowed.append_array(c[2] as Array)
	for pid in PRESET_ORDER:
		var t: Button = _tiles.get(pid)
		if is_instance_valid(t):
			t.visible = allowed.has(pid)
	for ck in _cat_btns.keys():
		(_cat_btns[ck] as Button).set_pressed_no_signal(ck == key)
		TPS.style_toggle(_cat_btns[ck] as Button, ck == key)

## Miniaturas reales del shader, horneadas una vez (luego son imágenes).
func _refresh_thumbs() -> void:
	var datas: Array = []
	var doc_r := _doc_root()
	var lib := VectorMat.get_library(doc_r) if doc_r else {}
	for id in _tiles.keys():
		datas.append(_data_for(String(id), lib))
	await VectorMat.bake_thumbs(get_tree(), datas, THUMB_PX)
	if not is_inside_tree():
		return
	for id2 in _tiles.keys():
		var b: Button = _tiles[id2]
		if is_instance_valid(b):
			var th := VectorMat.cached_thumb(_data_for(String(id2), lib), THUMB_PX)
			if th:
				b.icon = th

func _data_for(id: String, lib: Dictionary) -> Dictionary:
	if lib.has(id) and lib[id] is Dictionary and not VectorMat.is_template(id):
		return lib[id]
	return VectorMat.PRESETS.get(id, lib.get(id, {}))

func _make_page(parent: Control, key: String) -> VBoxContainer:
	var p := VBoxContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_constant_override("separation", 5)
	p.visible = false
	parent.add_child(p)
	_tab_pages[key] = p
	return p

func _switch_tab(key: String) -> void:
	_active_tab = key
	for tk in _tab_pages.keys():
		(_tab_pages[tk] as Control).visible = (tk == key)
	for tbk in _tab_btns.keys():
		var b: Button = _tab_btns[tbk]
		b.set_pressed_no_signal(tbk == key)
		TPS.style_toggle(b, tbk == key)

func _add_slider(parent: Control, key: String, label: String, mn: float, mx: float, st: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl := Label.new()
	lbl.text = tr(label)
	lbl.custom_minimum_size = Vector2(88, 0)
	lbl.add_theme_font_size_override("font_size", 11)
	_labels.append(lbl)
	var sl := HSlider.new()
	sl.min_value = mn
	sl.max_value = mx
	sl.step = st
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.focus_mode = Control.FOCUS_NONE
	var vl := Label.new()
	vl.text = "0.0"
	vl.custom_minimum_size = Vector2(30, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.add_theme_font_size_override("font_size", 10)
	_labels.append(vl)
	sl.value_changed.connect(func(v: float) -> void:
		vl.text = "%.2f" % v
		_on_patch({key: v}))
	sl.drag_ended.connect(func(_changed: bool) -> void: _commit_patch())
	row.add_child(lbl)
	row.add_child(sl)
	row.add_child(vl)
	parent.add_child(row)
	_sliders[key] = sl
	_val_labels[key] = vl

func _doc_root() -> Node:
	return ContextMenuActions._doc_root_for(self)

## Aplicar un material (plantilla o propio) a la selección: un paso de Ctrl+Z.
func _apply_material(mat_id: String) -> void:
	_commit_patch()
	var sel := ContextMenuActions.selection(self)
	if sel.is_empty():
		_status.text = tr("Selecciona primero uno o más objetos.")
		return
	var doc_r := _doc_root()
	var before := _material_ids(sel)
	var n_ok := 0
	for n in sel:
		if n is CanvasItem and VectorMat.assign(n as CanvasItem, mat_id, doc_r):
			n_ok += 1
	_active_id = mat_id
	_record_material_undo(tr("Aplicar material"), sel, before, doc_r)
	var lib := VectorMat.get_library(doc_r)
	_status.text = tr("«%s» aplicado a %d objeto(s).") % [String(_data_for(mat_id, lib).get("name", mat_id)), n_ok]
	sync_selection()

## Compatibilidad (pruebas y menú): aplicar una plantilla.
func _apply_preset(preset_id: String) -> void:
	_apply_material(preset_id)

## «+ Nuevo» / «Duplicar»: material PROPIO del documento, editable sin tocar
## las plantillas; se aplica a la selección.
func _new_material(from_active: bool) -> String:
	_commit_patch()
	var doc_r := _doc_root()
	if doc_r == null:
		return ""
	var lib := VectorMat.get_library(doc_r)
	var base: Dictionary = _data_for(_active_id, lib) if (from_active and _active_id != "") else VectorMat.PRESETS["plastic"]
	var nm := (String(base.get("name", "Material")) + " " + tr("(copia)")) if (from_active and _active_id != "") else tr("Material %d") % (VectorMat.custom_ids(doc_r).size() + 1)
	var lib_before := lib.duplicate(true)
	var id := VectorMat.create_custom(doc_r, base, nm)
	var sel := ContextMenuActions.selection(self)
	var before := _material_ids(sel)
	for n in sel:
		if n is CanvasItem:
			VectorMat.assign(n as CanvasItem, id, doc_r)
	_active_id = id
	_record_material_undo(tr("Nuevo material"), sel, before, doc_r, lib_before)
	_rebuild_mine()
	sync_selection()
	return id

func _rename(t: String) -> void:
	var doc_r := _doc_root()
	var nm := t.strip_edges()
	if doc_r == null or _active_id == "" or VectorMat.is_template(_active_id) or nm.is_empty():
		return
	var lib := VectorMat.get_library(doc_r)
	if lib.has(_active_id) and String(lib[_active_id].get("name", "")) != nm:
		_on_patch({"name": nm})
		_commit_patch()

## Cambiar un parámetro. Si el activo es una PLANTILLA, primero se crea una
## copia propia (así «Oro» no cambia en todo el documento). Solo se tocan los
## objetos que usan el material (se buscan una vez por ráfaga).
func _on_patch(patch: Dictionary) -> void:
	if _syncing or _active_id.is_empty():
		return
	var doc_r := _doc_root()
	if doc_r == null:
		return
	if VectorMat.is_template(_active_id):
		_new_material(true)
		if VectorMat.is_template(_active_id):
			return
	var lib := VectorMat.get_library(doc_r)
	if not lib.has(_active_id):
		return
	if _patch_id != _active_id:
		_commit_patch()
		_patch_id = _active_id
		_patch_before = (lib[_active_id] as Dictionary).duplicate(true)
		_patch_users = VectorMat.users(doc_r, _active_id)
	VectorMat.patch_fast(doc_r, _active_id, patch, _patch_users)
	if is_instance_valid(_patch_timer) and _patch_timer.is_inside_tree():
		_patch_timer.start()

## Cierra la ráfaga de cambios: UN paso de Ctrl+Z y miniatura al día.
func _commit_patch() -> void:
	if _patch_id == "":
		return
	var id := _patch_id
	var before := _patch_before
	var users := _patch_users.duplicate()
	_patch_id = ""
	_patch_before = {}
	_patch_users = []
	if is_instance_valid(_patch_timer):
		_patch_timer.stop()
	var doc_r := _doc_root()
	if doc_r == null:
		return
	var lib := VectorMat.get_library(doc_r)
	if not lib.has(id):
		return
	var after: Dictionary = (lib[id] as Dictionary).duplicate(true)
	if after == before:
		return
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		var panel_ref: WeakRef = weakref(self)
		var put := func(data: Dictionary) -> void:
			var l2 := VectorMat.get_library(doc_r)
			l2[id] = data.duplicate(true)
			VectorMat.patch_fast(doc_r, id, {}, users)
			var pnl = panel_ref.get_ref()
			if pnl and pnl.is_inside_tree():
				pnl.sync_selection()
				pnl._rebuild_mine()
		hm.register_action(tr("Editar material"))
		hm.add_do(func() -> void: put.call(after))
		hm.add_undo(func() -> void: put.call(before))
		hm.commit()
	_rebuild_mine()

func _on_clear() -> void:
	_commit_patch()
	var sel := ContextMenuActions.selection(self)
	var doc_r := _doc_root()
	var before := _material_ids(sel)
	for n in sel:
		if n is CanvasItem:
			VectorMat.clear(n as CanvasItem)
	_active_id = ""
	_record_material_undo(tr("Quitar material"), sel, before, doc_r)
	_status.text = tr("Material retirado.")
	sync_selection()

## Fichas de «Mis materiales» (+ Nuevo al final).
func _rebuild_mine() -> void:
	if not is_instance_valid(_mine_grid):
		return
	for c in _mine_grid.get_children():
		if c.has_meta("mat_id"):
			_tiles.erase(String(c.get_meta("mat_id")))
		c.queue_free()
	var doc_r := _doc_root()
	var ids: Array = VectorMat.custom_ids(doc_r) if doc_r else []
	var lib := VectorMat.get_library(doc_r) if doc_r else {}
	for id in ids:
		var t := _tile(String(id), String(lib[id].get("name", id)), lib[id])
		t.name = "Mine_" + String(id)
		_mine_grid.add_child(t)
	var nb := Button.new()
	nb.name = "NewMaterial"
	nb.text = tr("Nuevo")
	nb.tooltip_text = tr("Crear un material nuevo y editarlo con sus parámetros")
	nb.custom_minimum_size = TILE
	nb.focus_mode = Control.FOCUS_NONE
	nb.add_theme_font_size_override("font_size", 9)
	nb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	nb.icon = ProUIStyle.icon("res://icon/UI/hexagon-plus.svg", ProUIStyle.col("ICON_PRIMARY"), THUMB_PX - 16)
	nb.pressed.connect(func() -> void: _new_material(false))
	TPS.style_action(nb)
	_mine_grid.add_child(nb)
	if is_instance_valid(_mine_empty):
		_mine_empty.visible = ids.is_empty()
	_style_tiles()
	if is_visible_in_tree():
		_refresh_thumbs()

## Material de cada objeto ("" = ninguno), para deshacer.
func _material_ids(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		out.append(String(n.get_meta(VectorMat.NODE_META, "")) if is_instance_valid(n) else "")
	return out

static func _set_materials(nodes: Array, ids: Array, doc_r: Node) -> void:
	for i in nodes.size():
		var n = nodes[i]
		if not (is_instance_valid(n) and n is CanvasItem):
			continue
		if String(ids[i]) == "":
			VectorMat.clear(n as CanvasItem)
		else:
			VectorMat.assign(n as CanvasItem, String(ids[i]), doc_r)

## Aplicar / quitar un material = UN paso de Ctrl+Z (antes no se podía
## deshacer).
func _record_material_undo(action_name: String, nodes: Array, before: Array, doc_r: Node, lib_before = null) -> void:
	var after := _material_ids(nodes)
	if after == before and lib_before == null:
		return
	# material nuevo: la biblioteca del documento también vuelve atrás
	var lib_after: Dictionary = VectorMat.get_library(doc_r).duplicate(true) if lib_before != null else {}
	var hm := get_node_or_null("/root/HistoryManager")
	if hm == null:
		return
	var list := nodes.duplicate()
	var panel_ref: WeakRef = weakref(self)
	var refresh := func() -> void:
		var pnl = panel_ref.get_ref()
		if pnl and pnl.is_inside_tree():
			pnl.sync_selection()
	hm.register_action(action_name)
	hm.add_do(func() -> void:
		if lib_before != null and is_instance_valid(doc_r):
			doc_r.set_meta(VectorMat.DOC_META, lib_after.duplicate(true))
		_set_materials(list, after, doc_r)
		refresh.call())
	hm.add_undo(func() -> void:
		if lib_before != null and is_instance_valid(doc_r):
			doc_r.set_meta(VectorMat.DOC_META, (lib_before as Dictionary).duplicate(true))
		_set_materials(list, before, doc_r)
		refresh.call())
	hm.commit()

func sync_selection() -> void:
	if not is_inside_tree():
		return
	var sel := ContextMenuActions.selection(self)
	var found_id := ""
	for n in sel:
		if is_instance_valid(n) and n.has_meta(VectorMat.NODE_META):
			found_id = String(n.get_meta(VectorMat.NODE_META))
			break
	_active_id = found_id
	_clear_btn.disabled = found_id.is_empty()
	var doc_r := _doc_root()
	if is_instance_valid(_mine_grid) and _mine_grid.get_child_count() == 0:
		_rebuild_mine()
	_style_tiles()
	_editor_box.visible = not found_id.is_empty()
	if found_id.is_empty() or doc_r == null:
		_status.text = tr("Elige un material para la selección (figuras, Bézier, pincel o texto).") if not sel.is_empty() \
			else tr("Selecciona objetos y elige un material.")
		return
	var lib := VectorMat.get_library(doc_r)
	var data: Dictionary = _data_for(found_id, lib)
	var is_tpl := VectorMat.is_template(found_id)
	_status.text = (tr("Plantilla «%s»: al cambiarla se crea una copia propia.") % String(data.get("name", found_id))) if is_tpl \
		else tr("«%s» · material propio del documento") % String(data.get("name", found_id))
	_syncing = true
	_name_edit.text = String(data.get("name", found_id))
	_name_edit.editable = not is_tpl
	for k in _sliders.keys():
		var sl: HSlider = _sliders[k]
		var fv := float(data.get(k, sl.min_value))
		sl.set_value_no_signal(fv)
		if _val_labels.has(k):
			(_val_labels[k] as Label).text = "%.2f" % fv
	if is_instance_valid(_base_color_btn):
		_base_color_btn.color = Color.from_string(String(data.get("base_tint", "#ffffff")), Color.WHITE)
	if is_instance_valid(_emiss_color_btn):
		_emiss_color_btn.color = Color.from_string(String(data.get("emission_color", "#22d3ee")), Color(0.2, 0.85, 1.0))
	if is_instance_valid(_pattern_opt):
		_pattern_opt.select(clampi(int(data.get("pattern_type", 0)), 0, VectorMat.PATTERN_NAMES.size() - 1))
	_syncing = false
