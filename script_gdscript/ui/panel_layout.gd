# =============================================================================
# RUTA: res://script_gdscript/ui/panel_layout.gd
# PANEL «CONTENEDOR PRO» (Flexbox + CSS Grid avanzado, estilo Figma / Webflow):
#   · Compacto y con ICONOS (2026-12-22, petición del usuario: como Penpot):
#     sin títulos de sección; cada icono lleva su ayuda y su nombre accesible
#   · Plantillas rápidas (Barra, Tarjeta, Grid 2×, Bento, Chips) en un menú
#   · Modos: Fila (Flex H), Columna (Flex V), Rejilla (CSS Grid 2D), Salto (Wrap) + Invertir
#   · Matriz visual 3×3 interactiva (estilo Figma) + distribución (Entre/Alrededor/Uniforme) + Estirar
#   · Separación X / Y independiente + Margen uniforme o 4 lados (Arr/Der/Abj/Izq)
#   · Rejilla avanzada: Columnas (1..64) + pistas proporcionales (Igual / Auto / 1fr 2fr 1fr)
#   · Elemento seleccionado: reordenar (←/→), col_span, row_span, flex-grow, align-self,
#     posición absoluta, rellenar, margen y mín./máx.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
const Icons = preload("res://script_gdscript/ui/components/layout_icons.gd")

const MODE_ITEMS := [
	["row", "Fila", "Fila: elementos en horizontal"],
	["column", "Columna", "Columna: elementos en vertical"],
	["grid", "Rejilla", "Rejilla de filas y columnas"],
	["wrap", "Salto", "Fila con salto automático de línea"],
]
const DIST_ITEMS := [
	["normal", "Juntos: usa la alineación de la cuadrícula"],
	["space-between", "Repartir entre elementos"],
	["space-around", "Repartir alrededor de cada elemento"],
	["space-evenly", "Repartir por igual, bordes incluidos"],
]
const ALIGN_SELF_ITEMS := [
	["auto", "Auto"], ["start", "Inicio"], ["center", "Centro"], ["end", "Fin"], ["stretch", "Estirar"]
]

const FIELD_H := 28.0
const PAD_SIDES := ["layout_pad_left", "layout_pad_right", "layout_pad_top", "layout_pad_bottom"]

var _title: Label
var _info: Label
var _icon_toggles: Array = []
var _tracks: Array = []
var _pads_equal := false
var _self_btns := {}
var _presets_btn: MenuButton
var _toggles := {}      # prop → {valor: Button}
var _nums := {}         # prop → NF
var _rows := {}         # prop → [controles]
var _matrix_btns: Array = []  # 9 botones [{btn, h, v}]
var _dist_btns := {}          # key → Button
var _stretch_btn: Button
var _reverse_btn: Button
var _pad_ind_btn: Button
var _pad4_box: GridContainer
var _grid_extra_box: VBoxContainer
var _tracks_edit: LineEdit
var _track_preset_btns := {}
var _auto: Button
var _fill: Button
var _abs_btn: Button
var _item_card: VBoxContainer
var _item_flex_rows: Array = []
var _item_grid_rows: Array = []
var _look_card: VBoxContainer
var _colors := {}       # prop → ColorPickerButton
var _actions: Array = []
var _release: Button
var _syncing := false
var _live_orig := {}
var _auto_opened := false

var _scroll: ScrollContainer
var _content: Control

func _ready() -> void:
	name = "layout"
	custom_minimum_size = Vector2(260, 0)
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.changed.connect(func(_p) -> void:
			var g := container()
			if g != null and not visible:
				var ge := get_node_or_null("/root/GlobalEvents")
				if ge and ge.has_method("emit_safe"):
					ge.emit_safe("request_tool_panel", "layout")
				if not visible:
					visible = true
				_auto_opened = true
			elif g == null and visible and _auto_opened:
				visible = false
				_auto_opened = false
			_sync_soon())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)   # oculto: se re-estila al mostrarse
	elif tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	visibility_changed.connect(func() -> void:
		if visible:
			sync())
	if is_visible_in_tree():
		_apply_theme()
		sync()
	else:
		set_meta("_theme_dirty", true)   # oculto: se pinta al abrirse (ARRANQUE)

func container() -> Node2D:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return null
	var sel: Array = ic.selection()
	if sel.size() == 1 and is_instance_valid(sel[0]):
		if AL.is_layout(sel[0]):
			return sel[0]
		var par = sel[0].get_parent()
		if AL.is_layout(par) and not sel[0].has_meta(AL.BG_META):
			return par
	return null

func item() -> Node2D:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return null
	var sel: Array = ic.selection()
	if sel.size() == 1 and is_instance_valid(sel[0]) and not AL.is_layout(sel[0]) \
			and AL.is_layout(sel[0].get_parent()) and not sel[0].has_meta(AL.BG_META):
		return sel[0]
	return null

const PRESETS := [
	["Navbar", "Barra", {"mode": "row", "align": "space-between", "cross": "center", "gap": 16.0, "pad_individual": true, "pad_top": 10.0, "pad_bottom": 10.0, "pad_left": 18.0, "pad_right": 18.0}],
	["Card", "Tarjeta", {"mode": "column", "align": "start", "cross": "stretch", "gap": 12.0, "pad_individual": false, "padding": 16.0}],
	["Grid2", "Grid 2×", {"mode": "grid", "columns": 2, "grid_tracks": "equal", "gap": 12.0, "row_gap": 12.0, "cross": "stretch", "pad_individual": false, "padding": 14.0}],
	["Bento", "Bento", {"mode": "grid", "columns": 3, "grid_tracks": "1fr 2fr 1fr", "gap": 10.0, "row_gap": 10.0, "cross": "stretch", "pad_individual": false, "padding": 12.0}],
	["Chips", "Chips", {"mode": "wrap", "wrap_width": 320.0, "gap": 8.0, "row_gap": 8.0, "align": "start", "cross": "center", "pad_individual": false, "padding": 10.0}],
]

func _build() -> void:
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 12)
	_scroll.add_child(m)
	_content = m
	m.minimum_size_changed.connect(_fit_height)
	resized.connect(_fit_height)
	get_viewport().size_changed.connect(_fit_height)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	m.add_child(vb)

	# ── Cabecera: título · resumen · plantillas · quitar ─────────────────────
	var head := _hrow(vb)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)
	_title = Label.new()
	_title.text = tr("Contenedor")
	names.add_child(_title)
	_info = Label.new()
	_info.name = "Info"
	_info.add_theme_font_size_override("font_size", 10)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(_info)
	_presets_btn = MenuButton.new()
	_presets_btn.flat = false
	_setup_icon(_presets_btn, "LayoutPresets", "presets", "Plantillas rápidas")
	_presets_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	for i in PRESETS.size():
		_presets_btn.get_popup().add_item(tr(String(PRESETS[i][1])), i)
	_presets_btn.get_popup().id_pressed.connect(func(id: int) -> void: _apply_preset(String(PRESETS[id][0]), PRESETS[id][2]))
	head.add_child(_presets_btn)
	_actions.append(_presets_btn)
	_release = _icon_btn("Release", "release", "Quitar contenedor: deja los elementos sueltos, donde están", false)
	_release.size_flags_horizontal = Control.SIZE_SHRINK_END
	_release.pressed.connect(_on_release)
	head.add_child(_release)

	_build_item(vb)

	# ── Dirección · invertir · tamaño automático ─────────────────────────────
	var dirs := _hrow(vb)
	dirs.add_theme_constant_override("separation", 8)
	var dir := _track(dirs, 4.0)
	var bmap := {}
	for it in MODE_ITEMS:
		var val := String(it[0])
		var b := _icon_btn("mode_" + val, val, String(it[2]))
		b.pressed.connect(func() -> void: _commit("layout_mode", val))
		dir.add_child(b)
		bmap[val] = b
	_toggles["layout_mode"] = bmap
	dir = _track(dirs, 2.0)
	_reverse_btn = _icon_btn("Layout_reverse", "reverse", "Invertir orden")
	_reverse_btn.toggled.connect(func(on: bool) -> void: _commit("layout_reverse", on))
	dir.add_child(_reverse_btn)
	_auto = _icon_btn("Layout_auto", "auto", "Tamaño automático: el contenedor crece o encoge con su contenido")
	_auto.toggled.connect(func(on: bool) -> void: _commit("layout_auto", on))
	dir.add_child(_auto)

	# ── Alineación 3×3 · reparto · separación ────────────────────────────────
	var ah := _hrow(vb)
	ah.add_theme_constant_override("separation", 8)
	var mtrack := _track(ah, 0.0)
	var mgrid := GridContainer.new()
	mgrid.name = "AlignMatrix"
	mgrid.columns = 3
	mgrid.add_theme_constant_override("h_separation", 1)
	mgrid.add_theme_constant_override("v_separation", 1)
	var hv_vals := ["start", "center", "end"]
	var h_names := ["Izquierda", "Centro", "Derecha"]
	var v_names := ["Arriba", "Centro", "Abajo"]
	for vy in 3:
		for hx in 3:
			var mb := Button.new()
			mb.name = "AlignCell_%d_%d" % [hx, vy]
			mb.toggle_mode = true
			mb.focus_mode = Control.FOCUS_NONE
			mb.custom_minimum_size = Vector2(26, 19)
			Icons.attach(mb, "dot")
			var h_val: String = hv_vals[hx]
			var v_val: String = hv_vals[vy]
			_describe(mb, "%s: %s · %s" % [tr("Alinear"), tr(h_names[hx]), tr(v_names[vy])])
			mb.pressed.connect(func() -> void: _on_matrix_click(h_val, v_val))
			mgrid.add_child(mb)
			_matrix_btns.append({"btn": mb, "h": h_val, "v": v_val})
	mtrack.add_child(mgrid)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	ah.add_child(right)
	var drow := _track(right, 1.0)
	for dit in DIST_ITEMS:
		var dk := String(dit[0])
		var db := _icon_btn("Dist_" + dk, "dist_" + dk.trim_prefix("space-"), String(dit[1]))
		db.pressed.connect(func() -> void: _on_dist_click(dk))
		drow.add_child(db)
		_dist_btns[dk] = db
	_stretch_btn = _icon_btn("Cross_stretch", "stretch", "Estirar los elementos a todo el alto o ancho")
	_stretch_btn.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			_commit("layout_cross", "stretch" if on else "start"))
	drow.add_child(_stretch_btn)
	var gaps := _hrow(right)
	_num(gaps, "layout_gap", "gap", "Separación entre elementos", 0, 2000, 1)
	_num(gaps, "layout_row_gap", "row_gap", "Separación entre filas", 0, 2000, 1)

	# ── Margen: uno para todos o los cuatro lados ────────────────────────────
	var prow := _hrow(vb)
	_num(prow, "layout_padding", "pad", "Margen interior, los cuatro lados", 0, 2000, 1)
	_pad4_box = GridContainer.new()
	_pad4_box.name = "Pad4Box"
	_pad4_box.columns = 2
	_pad4_box.visible = false
	_pad4_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pad4_box.add_theme_constant_override("h_separation", 6)
	_pad4_box.add_theme_constant_override("v_separation", 6)
	_num(_pad4_box, "layout_pad_left", "pad_left", "Margen izquierdo", 0, 2000, 1)
	_num(_pad4_box, "layout_pad_right", "pad_right", "Margen derecho", 0, 2000, 1)
	_num(_pad4_box, "layout_pad_top", "pad_top", "Margen de arriba", 0, 2000, 1)
	_num(_pad4_box, "layout_pad_bottom", "pad_bottom", "Margen de abajo", 0, 2000, 1)
	prow.add_child(_pad4_box)
	_pad_ind_btn = _icon_btn("PadIndividual", "pad_sides", "Márgenes por lado: arriba, derecha, abajo, izquierda")
	_pad_ind_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_pad_ind_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_pad_ind_btn.custom_minimum_size = Vector2(FIELD_H, FIELD_H)
	_pad_ind_btn.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			_commit("layout_pad_individual", on))
	prow.add_child(_pad_ind_btn)

	# ── Salto: ancho de línea · Rejilla: columnas y proporciones ─────────────
	_num(vb, "layout_wrap_width", "wrap_width", "Ancho de línea antes de saltar", 10, 20000, 5)
	_grid_extra_box = VBoxContainer.new()
	_grid_extra_box.name = "GridExtraBox"
	_grid_extra_box.visible = false
	_grid_extra_box.add_theme_constant_override("separation", 6)
	var crow := _hrow(_grid_extra_box)
	_num(crow, "layout_columns", "columns", "Número de columnas", 1, 64, 1)
	_tracks_edit = LineEdit.new()
	_tracks_edit.name = "GridTracksEdit"
	_tracks_edit.placeholder_text = "1fr 2fr 1fr"
	_tracks_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tracks_edit.custom_minimum_size = Vector2(0, FIELD_H)
	_tracks_edit.add_theme_font_size_override("font_size", 10)
	_describe(_tracks_edit, tr("Proporción de las columnas: equal, auto o 1fr 2fr 1fr"))
	_tracks_edit.text_submitted.connect(func(t: String) -> void: _commit("layout_grid_tracks", t.strip_edges()))
	crow.add_child(_tracks_edit)
	var tr_row := _track(_grid_extra_box, 1.0)
	for ts in [["equal", "Igual"], ["auto", "Auto"], ["1fr 2fr 1fr", "1:2:1"], ["2fr 1fr", "2:1"]]:
		var tb := Button.new()
		tb.name = "Track_" + String(ts[0]).replace(" ", "_")
		tb.text = tr(String(ts[1]))
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 24)
		tb.add_theme_font_size_override("font_size", 10)
		var tspec := String(ts[0])
		tb.pressed.connect(func() -> void: _commit("layout_grid_tracks", tspec))
		tr_row.add_child(tb)
		_track_preset_btns[tspec] = tb
	vb.add_child(_grid_extra_box)

	# ── Fondo: relleno · trazo · grosor · redondeo en UNA fila ───────────────
	_look_card = _card(vb, "APARIENCIA")
	var lg := _hrow(_look_card)
	for spec in [["fill_color", "Relleno"], ["stroke_color", "Trazo"]]:
		var cp := ColorPickerButton.new()
		cp.name = "Layout_" + String(spec[0])
		cp.edit_alpha = true
		cp.custom_minimum_size = Vector2(FIELD_H + 4, FIELD_H)
		_describe(cp, tr(String(spec[1])))
		var key := String(spec[0])
		cp.color_changed.connect(func(c: Color) -> void:
			if not _syncing:
				var ic2 := get_node_or_null("/root/InspectorCore")
				if ic2: ic2.apply(key, c))
		# Transparente de partida: el selector se abre OPACO, para que el color
		# elegido se vea (antes se aplicaba con opacidad 0 y no aparecía).
		cp.get_popup().about_to_popup.connect(func() -> void:
			if cp.color.a < 0.01:
				cp.get_picker().color = Color(cp.color, 1.0))
		lg.add_child(cp)
		_colors[key] = cp
	_num(lg, "stroke_width", "stroke_width", "Grosor del trazo", 0, 500, 0.5)
	_num(lg, "corner_radius", "radius", "Redondeo de las esquinas", 0, 2000, 1)

## Elemento seleccionado dentro del contenedor.
func _build_item(vb: Control) -> void:
	_item_card = _card(vb, "ELEMENTO SELECCIONADO")
	var r0 := _hrow(_item_card)
	r0.add_theme_constant_override("separation", 8)
	var r1 := _track(r0, 1.0)
	var b_prev := _icon_btn("ItemMoveBack", "prev", "Mover atrás en el orden", false)
	b_prev.pressed.connect(func() -> void: _reorder_selected(-1))
	var b_next := _icon_btn("ItemMoveFwd", "next", "Mover adelante en el orden", false)
	b_next.pressed.connect(func() -> void: _reorder_selected(1))
	for b in [b_prev, b_next]:
		r1.add_child(b)
		_actions.append(b)
	r1 = _track(r0, 1.0)
	_fill = _icon_btn("Layout_item_fill", "fill", "Rellenar: ocupa el espacio que sobra")
	_fill.toggled.connect(func(on: bool) -> void: _commit("layout_item_fill", on))
	r1.add_child(_fill)
	_abs_btn = _icon_btn("Layout_item_absolute", "absolute", "Posición absoluta: flota encima sin mover a los demás")
	_abs_btn.toggled.connect(func(on: bool) -> void: _commit("layout_item_absolute", on))
	r1.add_child(_abs_btn)
	var r2 := _track(_item_card, 1.0)
	r2.name = "Layout_item_align_self"
	for asi in ALIGN_SELF_ITEMS:
		var sv := String(asi[0])
		var sb := _icon_btn("self_" + sv, "self_" + sv, "%s: %s" % [tr("Alinear este"), tr(String(asi[1]))])
		sb.pressed.connect(func() -> void: _commit("layout_item_align_self", sv))
		r2.add_child(sb)
		_self_btns[sv] = sb
	var ig := GridContainer.new()
	ig.columns = 2
	ig.add_theme_constant_override("h_separation", 6)
	ig.add_theme_constant_override("v_separation", 4)
	_item_card.add_child(ig)
	_num(ig, "layout_item_col_span", "col_span", "Columnas que ocupa", 1, 12, 1)
	_num(ig, "layout_item_row_span", "row_span", "Filas que ocupa", 1, 12, 1)
	_item_grid_rows.append_array(_rows["layout_item_col_span"])
	_item_grid_rows.append_array(_rows["layout_item_row_span"])
	_num(ig, "layout_item_grow", "grow", "Peso al repartir el espacio (grow)", 0, 12, 1)
	_item_flex_rows.append_array(_rows["layout_item_grow"])
	_num(ig, "layout_item_margin", "margin", "Margen exterior", 0, 2000, 1)
	_num(ig, "layout_item_min", "min", "Tamaño mínimo", 0, 20000, 1)
	_num(ig, "layout_item_max", "max", "Tamaño máximo", 0, 20000, 1)

# ── piezas ───────────────────────────────────────────────────────────────────
func _hrow(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(h)
	return h

## Barra segmentada: botones juntos sobre una pista redondeada.
func _track(parent: Node, ratio: float) -> HBoxContainer:
	var pc := PanelContainer.new()
	if ratio > 0.0:
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pc.size_flags_stretch_ratio = ratio
	parent.add_child(pc)
	_tracks.append(pc)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 1)
	pc.add_child(h)
	return h

## Ayuda al pasar el ratón y nombre para el lector de pantalla.
func _describe(c: Control, text: String) -> void:
	c.tooltip_text = text
	c.accessibility_name = text

func _setup_icon(b: Button, nm: String, icon_id: String, tip: String) -> void:
	b.name = nm
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(26, 24)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_describe(b, tr(tip))
	Icons.attach(b, icon_id)

func _icon_btn(nm: String, icon_id: String, tip: String, toggle := true) -> Button:
	var b := Button.new()
	b.toggle_mode = toggle
	_setup_icon(b, nm, icon_id, tip)
	if toggle:
		_icon_toggles.append(b)
	return b

## Bloque que se muestra u oculta entero (sin título: lo dicen los iconos).
func _card(parent: Control, nm: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = "Card_" + tr(nm)
	v.add_theme_constant_override("separation", 6)
	parent.add_child(v)
	return v

## Número con su icono delante.
func _num(parent: Node, prop: String, icon_id: String, text: String, lo: float, hi: float, step: float) -> void:
	var nf := NF.new("", "", lo, hi, step)
	nf.name = "Layout_" + prop.trim_prefix("layout_")
	nf.decimals = 1 if prop == "stroke_width" else 0
	nf.lead_space = 18.0
	nf.corner_radius = 6
	nf.ctrl_fast = not (prop in PAD_SIDES)
	Icons.attach_left(nf, icon_id)
	nf.custom_minimum_size = Vector2(66, FIELD_H)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_describe(nf, tr(text))
	nf.value_changed.connect(func(v: float) -> void:
		if nf.get("_is_dragging"):
			_preview(prop, v)
		else:
			_commit(prop, v))
	nf.drag_ended.connect(func() -> void: _commit(prop, nf.value))
	nf.live_typing = true
	nf.live_value.connect(func(v: float) -> void: _preview(prop, v))
	parent.add_child(nf)
	_nums[prop] = nf
	_rows[prop] = [nf]

func _on_matrix_click(h_val: String, v_val: String) -> void:
	if _syncing:
		return
	var g := container()
	if g == null:
		return
	var mode := String(AL.read_prop(g, "layout_mode"))
	var main_v := v_val if mode == "column" else h_val
	var cross_v := h_val if mode == "column" else v_val
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		# Un clic en la cuadrícula = UN paso de Ctrl+Z (antes eran dos: el
		# primer Ctrl+Z dejaba la alineación a medias). Revisión 2026-12-11.
		var hm := get_node_or_null("/root/HistoryManager")
		var depth0 := _undo_depth(hm)
		ic.apply("layout_align", main_v)
		var name1: String = hm.get_undo_name() if hm else ""
		var depth1 := _undo_depth(hm)
		ic.apply("layout_cross", cross_v)
		if hm and depth0 >= 0 and depth1 == depth0 + 1 and _undo_depth(hm) == depth1 + 1:
			hm.merge_last_two(name1, tr("Contenedor · alinear"))
	sync()

## Pasos en la pila de deshacer (-1 si no se puede leer).
static func _undo_depth(hm: Node) -> int:
	if hm == null or not ("_undo_redo" in hm) or hm._undo_redo == null or not ("undo_stack" in hm._undo_redo):
		return -1
	return (hm._undo_redo.undo_stack as Array).size()

func _on_dist_click(dk: String) -> void:
	if _syncing:
		return
	var g := container()
	if g == null:
		return
	_commit("layout_align", "start" if dk == "normal" else dk)

func _apply_preset(preset_id: String, patch: Dictionary) -> void:
	var g := container()
	if g == null:
		return
	var before: Dictionary = (g.get_meta(AL.META, {}) as Dictionary).duplicate(true)
	var after := AL.params(g).duplicate(true)
	after.merge(patch, true)
	if patch.has("wrap_width"):
		after["size_w"] = 0.0   # la plantilla trae su propio ancho
	# Bento cambia el primer elemento: guardarlo para deshacer (antes se
	# quedaba ocupando dos columnas tras Ctrl+Z).
	var its0 := AL.items(g)
	var first: Node2D = its0[0] if not its0.is_empty() else null
	var first_had := first != null and first.has_meta(AL.ITEM_META)
	var first_before: Dictionary = (first.get_meta(AL.ITEM_META) as Dictionary).duplicate(true) if first_had else {}
	AL._commit("Contenedor · plantilla " + preset_id, func() -> void:
		if is_instance_valid(g):
			g.set_meta(AL.META, after.duplicate(true))
			if preset_id == "Bento":
				var its := AL.items(g)
				if its.size() >= 2:
					var ip0 := AL.item_params(its[0])
					ip0["col_span"] = 2
					its[0].set_meta(AL.ITEM_META, ip0)
			AL.apply(g),
		func() -> void:
			if is_instance_valid(g):
				g.set_meta(AL.META, before.duplicate(true))
				if is_instance_valid(first):
					if first_had:
						first.set_meta(AL.ITEM_META, first_before.duplicate(true))
					elif first.has_meta(AL.ITEM_META):
						first.remove_meta(AL.ITEM_META)
				AL.apply(g))
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("refresh"):
		ic.refresh()
	sync()

func _reorder_selected(delta: int) -> void:
	var it := item()
	if it != null and AL.reorder_item(it, delta):
		var ic := get_node_or_null("/root/InspectorCore")
		if ic and ic.has_method("refresh"):
			ic.refresh()
		sync()

func _target(prop: String) -> Node2D:
	return item() if prop.begins_with("layout_item_") else container()

func _read(n: Node, prop: String) -> Variant:
	if AL.bg_prop(prop):
		var ic := get_node_or_null("/root/InspectorCore")
		return ic._read(n, prop) if ic else null
	return AL.read_prop(n, prop)

func _preview(prop: String, value) -> void:
	var g := _target(prop)
	if g == null or _syncing:
		return
	if prop in PAD_SIDES:
		# Ctrl mientras se arrastra: los cuatro lados iguales
		_pads_equal = Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
		for q in PAD_SIDES:
			if not _live_orig.has(q):
				_live_orig[q] = _read(g, q)
			AL.write_prop(g, q, value if q == prop or _pads_equal else _live_orig[q])
		return
	if not _live_orig.has(prop):
		_live_orig[prop] = _read(g, prop)
	if AL.bg_prop(prop):
		get_node_or_null("/root/InspectorCore")._write(g, prop, value)
	else:
		AL.write_prop(g, prop, value)

func _commit(prop: String, value) -> void:
	if _syncing:
		return
	var g := _target(prop)
	if g == null:
		return
	if prop in PAD_SIDES and _live_orig.has(prop):
		for q in PAD_SIDES:
			AL.write_prop(g, q, _live_orig[q])
			_live_orig.erase(q)
		if _pads_equal:
			_pads_equal = false
			var icp := get_node_or_null("/root/InspectorCore")
			if icp:
				icp.apply_multi({PAD_SIDES[0]: value, PAD_SIDES[1]: value, PAD_SIDES[2]: value, PAD_SIDES[3]: value}, "Contenedor · márgenes iguales")
			sync()
			return
	if _live_orig.has(prop):
		if AL.bg_prop(prop):
			get_node_or_null("/root/InspectorCore")._write(g, prop, _live_orig[prop])
		else:
			AL.write_prop(g, prop, _live_orig[prop])
		_live_orig.erase(prop)
	var cur = _read(g, prop)
	if cur == value or (cur is float and value is float and is_equal_approx(cur, value)):
		AL.apply(container())
		sync()
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.apply(prop, value)
	sync()

func _on_release() -> void:
	var g := container()
	var pm := get_node_or_null("/root/PluginManager")
	if g == null or pm == null or pm.api == null:
		return
	var kids: Array = AL.all_items(g)
	pm.api.release_layout(g)
	pm.api.select(kids.filter(func(k) -> bool: return is_instance_valid(k)))
	sync()

var _sync_pending := false

func _sync_soon() -> void:
	if _sync_pending or not is_visible_in_tree():
		return
	_sync_pending = true
	(func() -> void:
		_sync_pending = false
		if is_inside_tree() and is_visible_in_tree():
			sync()).call_deferred()

func _fit_height() -> void:
	if not is_instance_valid(_scroll) or not is_inside_tree():
		return
	var want: float = _content.get_combined_minimum_size().y
	var room: float = get_viewport_rect().size.y - global_position.y - 16.0
	_scroll.custom_minimum_size.y = clampf(want, 60.0, maxf(room, 60.0))
	_scroll.custom_minimum_size.x = _content.get_combined_minimum_size().x
	if size.y > _scroll.custom_minimum_size.y + 4.0:
		size.y = 0.0

func sync() -> void:
	if not is_inside_tree():
		return
	_fit_height.call_deferred()
	var g := container()
	_syncing = true
	_release.disabled = g == null
	if g == null:
		_info.text = tr("Selecciona un contenedor (clic derecho ▸ «Convertir en contenedor» con uno o más objetos).")
		_syncing = false
		_apply_theme()
		return
	for prop in _toggles:
		var cur := String(AL.read_prop(g, prop))
		for v in _toggles[prop]:
			(_toggles[prop][v] as Button).set_pressed_no_signal(v == cur)

	var mode := String(AL.read_prop(g, "layout_mode"))
	var align_v := String(AL.read_prop(g, "layout_align"))
	var cross_v := String(AL.read_prop(g, "layout_cross"))
	_reverse_btn.set_pressed_no_signal(bool(AL.read_prop(g, "layout_reverse")))
	_stretch_btn.set_pressed_no_signal(cross_v == "stretch")

	# Sincronizar matriz visual 3×3
	var active_h := cross_v if mode == "column" else align_v
	var active_v := align_v if mode == "column" else cross_v
	if active_h in ["space-between", "space-around", "space-evenly"]:
		active_h = "center"
	if active_v in ["space-between", "space-around", "space-evenly"]:
		active_v = "center"
	if active_h == "stretch":
		active_h = "center"
	if active_v == "stretch":
		active_v = "center"
	for entry in _matrix_btns:
		var on: bool = String(entry["h"]) == active_h and String(entry["v"]) == active_v
		var b: Button = entry["btn"]
		b.set_pressed_no_signal(on)

	# Sincronizar distribución
	var dist_key := align_v if align_v in ["space-between", "space-around", "space-evenly"] else "normal"
	for dk in _dist_btns:
		(_dist_btns[dk] as Button).set_pressed_no_signal(dk == dist_key)

	var it := item()
	_item_card.visible = it != null
	_look_card.visible = it == null
	# En columna, el reparto y la separación se entienden girados
	var vert := mode == "column"
	for b in _dist_btns.values() + [_stretch_btn] + [_nums["layout_gap"]] + _self_btns.values():
		Icons.set_turn(b, vert)
	for n in _item_grid_rows:
		(n as Control).visible = mode == "grid"
	for n in _item_flex_rows:
		(n as Control).visible = mode != "grid"

	for prop in _nums:
		var src: Node = it if String(prop).begins_with("layout_item_") else g
		if src == null:
			continue
		var v = _read(src, prop)
		if v != null:
			(_nums[prop] as NF).set_value_silent(float(v))
	for prop in _colors:
		var cv = _read(g, prop)
		if cv is Color:
			(_colors[prop] as ColorPickerButton).color = cv
	if it:
		_fill.set_pressed_no_signal(AL.read_prop(it, "layout_item_fill") == true)
		_abs_btn.set_pressed_no_signal(AL.read_prop(it, "layout_item_absolute") == true)
		var as_v := String(AL.read_prop(it, "layout_item_align_self"))
		for sv in _self_btns:
			(_self_btns[sv] as Button).set_pressed_no_signal(sv == as_v)

	var pad_ind := bool(AL.read_prop(g, "layout_pad_individual"))
	_pad_ind_btn.set_pressed_no_signal(pad_ind)
	_pad4_box.visible = pad_ind
	for n in _rows["layout_padding"]:
		(n as Control).visible = not pad_ind
	for n in _rows["layout_row_gap"]:
		(n as Control).visible = mode == "grid" or mode == "wrap"
	for n in _rows["layout_columns"]:
		(n as Control).visible = mode == "grid"
	for n in _rows["layout_wrap_width"]:
		(n as Control).visible = mode == "wrap"
	_grid_extra_box.visible = mode == "grid"

	if mode == "grid":
		var tr_s := String(AL.read_prop(g, "layout_grid_tracks"))
		if _tracks_edit.text != tr_s:
			_tracks_edit.text = tr_s
		for tspec in _track_preset_btns:
			(_track_preset_btns[tspec] as Button).set_pressed_no_signal(tspec == tr_s)

	_auto.set_pressed_no_signal(bool(AL.read_prop(g, "layout_auto")))
	var names := {"row": tr("Fila"), "column": tr("Columna"), "grid": tr("Rejilla de %d") % int(AL.read_prop(g, "layout_columns")), "wrap": tr("Salto")}
	var extra_s := ""
	if mode == "grid":
		var gt := String(AL.read_prop(g, "layout_grid_tracks"))
		if gt != "equal":
			extra_s = " · " + gt
	_info.text = tr("%d elementos · %s%s") % [AL.items(g).size(), names.get(mode, mode), extra_s]
	if it:
		_info.text = "%s · %s" % [String(it.name), _info.text]
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_info)
	for b in _icon_toggles:
		TPS.style_toggle(b, (b as Button).button_pressed)
	for entry in _matrix_btns:
		var b: Button = entry["btn"]
		TPS.style_toggle(b, b.button_pressed)
	for ts in _track_preset_btns:
		TPS.style_toggle(_track_preset_btns[ts], (_track_preset_btns[ts] as Button).button_pressed)
	for pc in _tracks:
		(pc as PanelContainer).add_theme_stylebox_override("panel", ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 7, ProUIStyle.col("INPUT_BORDER"), 2, 2))
	# plantillas, quitar y orden: planos, solo se marcan al pasar el ratón
	for a in _actions + [_release]:
		TPS.style_toggle(a, false)
	# muestras de color: la misma píldora que los números, sin marco pesado
	for prop in _colors:
		var cp: ColorPickerButton = _colors[prop]
		for st in ["normal", "hover", "pressed", "focus"]:
			var sw := ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 6, ProUIStyle.col("BORDER_STRONG" if st == "hover" else "INPUT_BORDER"), 4, 4)
			cp.add_theme_stylebox_override(st, sw)
	for st in ["normal", "focus"]:
		_tracks_edit.add_theme_stylebox_override(st, ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 6, ProUIStyle.col("ACCENT" if st == "focus" else "INPUT_BORDER"), 8, 1))
