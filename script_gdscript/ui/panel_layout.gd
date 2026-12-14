# =============================================================================
# RUTA: res://script_gdscript/ui/panel_layout.gd
# PANEL «CONTENEDOR PRO» (Flexbox + CSS Grid avanzado, estilo Figma / Webflow):
#   · Plantillas rápidas (Barra, Tarjeta, Grid 2×, Bento, Chips)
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

const MODE_ITEMS := [
	["row", "→", "Fila", "Elementos en fila (Flex horizontal)"],
	["column", "↓", "Columna", "Elementos en columna (Flex vertical)"],
	["grid", "▦", "Rejilla", "Rejilla 2D de filas y columnas (CSS Grid)"],
	["wrap", "↩", "Salto", "Fila con salto automático (Flex wrap)"],
]
const DIST_ITEMS := [
	["normal", "Normal", "Usa la alineación de la matriz 3×3"],
	["space-between", "Entre", "space-between: reparte espacio entre elementos"],
	["space-around", "Alred.", "space-around: margen igual alrededor de cada elemento"],
	["space-evenly", "Unif.", "space-evenly: espacio idéntico en bordes y huecos"],
]
const ALIGN_SELF_ITEMS := [
	["auto", "Auto"], ["start", "Inicio"], ["center", "Centro"], ["end", "Fin"], ["stretch", "Estirar"]
]

var _title: Label
var _info: Label
var _labels: Array = []
var _sections: Array = []
var _cards: Array = []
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
var _col_quick_btns := {}
var _auto: CheckButton
var _fill: CheckButton
var _abs_btn: CheckButton
var _align_self_opt: OptionButton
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
	_apply_theme()
	sync()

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

func _build() -> void:
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	_scroll.add_child(m)
	_content = m
	m.minimum_size_changed.connect(_fit_height)
	resized.connect(_fit_height)
	get_viewport().size_changed.connect(_fit_height)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	m.add_child(vb)

	_title = Label.new()
	_title.text = tr("Contenedor · Flex & Grid")
	vb.add_child(_title)
	_info = Label.new()
	_info.name = "Info"
	_info.add_theme_font_size_override("font_size", 10)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_info)

	# ── 1. Plantillas rápidas (1 clic) ───────────────────────────────────────
	var pcard := _card(vb, tr("PLANTILLAS RÁPIDAS"))
	var prow := HBoxContainer.new()
	prow.name = "LayoutPresets"
	prow.add_theme_constant_override("separation", 3)
	pcard.add_child(prow)
	for ps in [
		["Navbar", "Barra", {"mode": "row", "align": "space-between", "cross": "center", "gap": 16.0, "pad_individual": true, "pad_top": 10.0, "pad_bottom": 10.0, "pad_left": 18.0, "pad_right": 18.0}],
		["Card", "Tarjeta", {"mode": "column", "align": "start", "cross": "stretch", "gap": 12.0, "pad_individual": false, "padding": 16.0}],
		["Grid2", "Grid 2×", {"mode": "grid", "columns": 2, "grid_tracks": "equal", "gap": 12.0, "row_gap": 12.0, "cross": "stretch", "pad_individual": false, "padding": 14.0}],
		["Bento", "Bento", {"mode": "grid", "columns": 3, "grid_tracks": "1fr 2fr 1fr", "gap": 10.0, "row_gap": 10.0, "cross": "stretch", "pad_individual": false, "padding": 12.0}],
		["Chips", "Chips", {"mode": "wrap", "wrap_width": 320.0, "gap": 8.0, "row_gap": 8.0, "align": "start", "cross": "center", "pad_individual": false, "padding": 10.0}],
	]:
		var b := Button.new()
		b.name = "Preset_" + String(ps[0])
		b.text = tr(String(ps[1]))
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 22)
		b.add_theme_font_size_override("font_size", 10)
		var preset_id := String(ps[0])
		var patch: Dictionary = ps[2]
		b.pressed.connect(func() -> void: _apply_preset(preset_id, patch))
		prow.add_child(b)
		_actions.append(b)

	# ── 2. Tipo (Flex / Grid / Wrap) + Invertir ──────────────────────────────
	var tbox := _card(vb, tr("DIRECCIÓN Y MODO"))
	tbox.add_child(_toggle_row("layout_mode", MODE_ITEMS, true))
	var rev_row := HBoxContainer.new()
	rev_row.add_theme_constant_override("separation", 4)
	_reverse_btn = Button.new()
	_reverse_btn.name = "Layout_reverse"
	_reverse_btn.text = "⇄ " + tr("Invertir orden")
	_reverse_btn.tooltip_text = tr("Invierte el orden visual (flex-direction: reverse)")
	_reverse_btn.toggle_mode = true
	_reverse_btn.focus_mode = Control.FOCUS_NONE
	_reverse_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reverse_btn.custom_minimum_size = Vector2(0, 22)
	_reverse_btn.add_theme_font_size_override("font_size", 10)
	_reverse_btn.toggled.connect(func(on: bool) -> void: _commit("layout_reverse", on))
	rev_row.add_child(_reverse_btn)
	tbox.add_child(rev_row)

	# ── 3. Alineación Visual 3×3 (estilo Figma) + Distribución ───────────────
	var abox := _card(vb, tr("ALINEACIÓN Y DISTRIBUCIÓN"))
	var ah := HBoxContainer.new()
	ah.add_theme_constant_override("separation", 8)
	abox.add_child(ah)

	# Matriz visual 3×3 (izquierda)
	var mat_frame := PanelContainer.new()
	mat_frame.name = "AlignMatrix"
	mat_frame.custom_minimum_size = Vector2(78, 78)
	_cards.append(mat_frame)
	var mgrid := GridContainer.new()
	mgrid.columns = 3
	mgrid.add_theme_constant_override("h_separation", 2)
	mgrid.add_theme_constant_override("v_separation", 2)
	mat_frame.add_child(mgrid)
	var hv_vals := ["start", "center", "end"]
	for vy in 3:
		for hx in 3:
			var mb := Button.new()
			mb.name = "AlignCell_%d_%d" % [hx, vy]
			mb.text = "•"
			mb.toggle_mode = true
			mb.focus_mode = Control.FOCUS_NONE
			mb.custom_minimum_size = Vector2(22, 22)
			mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mb.size_flags_vertical = Control.SIZE_EXPAND_FILL
			mb.add_theme_font_size_override("font_size", 11)
			var h_val: String = hv_vals[hx]
			var v_val: String = hv_vals[vy]
			mb.tooltip_text = "%s / %s" % [h_val, v_val]
			mb.pressed.connect(func() -> void: _on_matrix_click(h_val, v_val))
			mgrid.add_child(mb)
			_matrix_btns.append({"btn": mb, "h": h_val, "v": v_val})
	ah.add_child(mat_frame)

	# Distribución + Estirar (derecha de la matriz)
	var dist_col := VBoxContainer.new()
	dist_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dist_col.add_theme_constant_override("separation", 3)
	var dgrid := GridContainer.new()
	dgrid.columns = 2
	dgrid.add_theme_constant_override("h_separation", 3)
	dgrid.add_theme_constant_override("v_separation", 3)
	for dit in DIST_ITEMS:
		var db := Button.new()
		var dk := String(dit[0])
		db.name = "Dist_" + dk
		db.text = tr(String(dit[1]))
		db.tooltip_text = tr(String(dit[2]))
		db.toggle_mode = true
		db.focus_mode = Control.FOCUS_NONE
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.custom_minimum_size = Vector2(0, 23)
		db.add_theme_font_size_override("font_size", 10)
		db.pressed.connect(func() -> void: _on_dist_click(dk))
		dgrid.add_child(db)
		_dist_btns[dk] = db
	dist_col.add_child(dgrid)

	_stretch_btn = Button.new()
	_stretch_btn.name = "Cross_stretch"
	_stretch_btn.text = "⇕ " + tr("Estirar (stretch)")
	_stretch_btn.tooltip_text = tr("Estira los elementos en el eje cruzado / celda")
	_stretch_btn.toggle_mode = true
	_stretch_btn.focus_mode = Control.FOCUS_NONE
	_stretch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stretch_btn.custom_minimum_size = Vector2(0, 23)
	_stretch_btn.add_theme_font_size_override("font_size", 10)
	_stretch_btn.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			_commit("layout_cross", "stretch" if on else "start"))
	dist_col.add_child(_stretch_btn)
	ah.add_child(dist_col)

	# ── 4. Espaciado & Rejilla avanzada ──────────────────────────────────────
	var sbox := _card(vb, tr("ESPACIADO Y REJILLA"))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 4)
	sbox.add_child(g)
	_num(g, "layout_gap", "Separación", 0, 2000, 1, " px")
	_num(g, "layout_row_gap", "Sep. filas", 0, 2000, 1, " px")
	_num(g, "layout_padding", "Margen", 0, 2000, 1, " px")
	_num(g, "layout_columns", "Columnas", 1, 64, 1, "")
	_num(g, "layout_wrap_width", "Ancho línea", 10, 20000, 5, " px")

	# Toggle 4 lados de padding (como Figma)
	_pad_ind_btn = Button.new()
	_pad_ind_btn.name = "PadIndividual"
	_pad_ind_btn.text = "⊞ " + tr("Márgenes por lado (Arr/Der/Abj/Izq)")
	_pad_ind_btn.toggle_mode = true
	_pad_ind_btn.focus_mode = Control.FOCUS_NONE
	_pad_ind_btn.custom_minimum_size = Vector2(0, 22)
	_pad_ind_btn.add_theme_font_size_override("font_size", 10)
	_pad_ind_btn.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			_commit("layout_pad_individual", on))
	sbox.add_child(_pad_ind_btn)

	_pad4_box = GridContainer.new()
	_pad4_box.name = "Pad4Box"
	_pad4_box.columns = 2
	_pad4_box.visible = false
	_pad4_box.add_theme_constant_override("h_separation", 6)
	_pad4_box.add_theme_constant_override("v_separation", 4)
	_num(_pad4_box, "layout_pad_top", "Arriba", 0, 2000, 1, " px")
	_num(_pad4_box, "layout_pad_right", "Derecha", 0, 2000, 1, " px")
	_num(_pad4_box, "layout_pad_bottom", "Abajo", 0, 2000, 1, " px")
	_num(_pad4_box, "layout_pad_left", "Izquierda", 0, 2000, 1, " px")
	sbox.add_child(_pad4_box)

	# Controles extra de CSS Grid (columnas rápidas + proporción fr)
	_grid_extra_box = VBoxContainer.new()
	_grid_extra_box.name = "GridExtraBox"
	_grid_extra_box.visible = false
	_grid_extra_box.add_theme_constant_override("separation", 4)
	var cq_row := HBoxContainer.new()
	cq_row.add_theme_constant_override("separation", 3)
	var cql := Label.new()
	cql.text = tr("Cols:")
	cql.add_theme_font_size_override("font_size", 10)
	_labels.append(cql)
	cq_row.add_child(cql)
	for cn in [2, 3, 4, 6]:
		var cb := Button.new()
		cb.name = "GridCols_%d" % cn
		cb.text = "%d" % cn
		cb.toggle_mode = true
		cb.focus_mode = Control.FOCUS_NONE
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.custom_minimum_size = Vector2(0, 22)
		cb.add_theme_font_size_override("font_size", 10)
		var cval: int = cn
		cb.pressed.connect(func() -> void: _commit("layout_columns", float(cval)))
		cq_row.add_child(cb)
		_col_quick_btns[cval] = cb
	_grid_extra_box.add_child(cq_row)

	var tr_row := HBoxContainer.new()
	tr_row.add_theme_constant_override("separation", 3)
	for ts in [["equal", "Igual"], ["auto", "Auto"], ["1fr 2fr 1fr", "1:2:1"], ["2fr 1fr", "2:1"]]:
		var tb := Button.new()
		tb.name = "Track_" + String(ts[0]).replace(" ", "_")
		tb.text = tr(String(ts[1]))
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 22)
		tb.add_theme_font_size_override("font_size", 10)
		var tspec := String(ts[0])
		tb.pressed.connect(func() -> void: _commit("layout_grid_tracks", tspec))
		tr_row.add_child(tb)
		_track_preset_btns[tspec] = tb
	_grid_extra_box.add_child(tr_row)

	var te_row := HBoxContainer.new()
	te_row.add_theme_constant_override("separation", 4)
	var tel := Label.new()
	tel.text = tr("Pistas")
	tel.add_theme_font_size_override("font_size", 10)
	_labels.append(tel)
	_tracks_edit = LineEdit.new()
	_tracks_edit.name = "GridTracksEdit"
	_tracks_edit.placeholder_text = "equal · auto · 1fr 2fr 1fr"
	_tracks_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tracks_edit.custom_minimum_size = Vector2(0, 24)
	_tracks_edit.add_theme_font_size_override("font_size", 10)
	_tracks_edit.text_submitted.connect(func(t: String) -> void: _commit("layout_grid_tracks", t.strip_edges()))
	te_row.add_child(tel)
	te_row.add_child(_tracks_edit)
	_grid_extra_box.add_child(te_row)
	sbox.add_child(_grid_extra_box)

	# ── 5. Apariencia (fondo del contenedor) ─────────────────────────────────
	_look_card = _card(vb, tr("APARIENCIA"))
	var lg := GridContainer.new()
	lg.columns = 2
	lg.add_theme_constant_override("h_separation", 6)
	lg.add_theme_constant_override("v_separation", 4)
	_look_card.add_child(lg)
	for spec in [["fill_color", "Relleno"], ["stroke_color", "Trazo"]]:
		var cl := Label.new()
		cl.text = tr(String(spec[1]))
		cl.add_theme_font_size_override("font_size", 11)
		lg.add_child(cl)
		_labels.append(cl)
		var cp := ColorPickerButton.new()
		cp.name = "Layout_" + String(spec[0])
		cp.edit_alpha = true
		cp.custom_minimum_size = Vector2(80, 22)
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key := String(spec[0])
		cp.color_changed.connect(func(c: Color) -> void:
			if not _syncing:
				var ic2 := get_node_or_null("/root/InspectorCore")
				if ic2: ic2.apply(key, c))
		lg.add_child(cp)
		_colors[key] = cp
	_num(lg, "stroke_width", "Grosor", 0, 500, 0.5, " px")
	_num(lg, "corner_radius", "Redondeo", 0, 2000, 1, " px")

	# ── 6. Elemento seleccionado dentro del contenedor (Flex & Grid item) ───
	_item_card = _card(vb, tr("ELEMENTO SELECCIONADO"))
	var ord_row := HBoxContainer.new()
	ord_row.add_theme_constant_override("separation", 4)
	var b_prev := Button.new()
	b_prev.name = "ItemMoveBack"
	b_prev.text = "← " + tr("Atrás")
	b_prev.focus_mode = Control.FOCUS_NONE
	b_prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_prev.custom_minimum_size = Vector2(0, 22)
	b_prev.add_theme_font_size_override("font_size", 10)
	b_prev.pressed.connect(func() -> void: _reorder_selected(-1))
	var b_next := Button.new()
	b_next.name = "ItemMoveFwd"
	b_next.text = tr("Adelante") + " →"
	b_next.focus_mode = Control.FOCUS_NONE
	b_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_next.custom_minimum_size = Vector2(0, 22)
	b_next.add_theme_font_size_override("font_size", 10)
	b_next.pressed.connect(func() -> void: _reorder_selected(1))
	ord_row.add_child(b_prev)
	ord_row.add_child(b_next)
	_actions.append(b_prev)
	_actions.append(b_next)
	_item_card.add_child(ord_row)

	var ig := GridContainer.new()
	ig.columns = 2
	ig.add_theme_constant_override("h_separation", 6)
	ig.add_theme_constant_override("v_separation", 4)
	_item_card.add_child(ig)
	_num(ig, "layout_item_col_span", "Ocupar cols", 1, 12, 1, "")
	_num(ig, "layout_item_row_span", "Ocupar filas", 1, 12, 1, "")
	_item_grid_rows.append_array(_rows["layout_item_col_span"])
	_item_grid_rows.append_array(_rows["layout_item_row_span"])

	_num(ig, "layout_item_grow", "Peso (grow)", 0, 12, 1, "")
	_item_flex_rows.append_array(_rows["layout_item_grow"])

	var fl := Label.new()
	fl.text = tr("Rellenar")
	fl.tooltip_text = tr("Ocupa el espacio que sobra")
	fl.add_theme_font_size_override("font_size", 11)
	ig.add_child(fl)
	_labels.append(fl)
	_fill = CheckButton.new()
	_fill.name = "Layout_item_fill"
	_fill.focus_mode = Control.FOCUS_NONE
	_fill.toggled.connect(func(on: bool) -> void: _commit("layout_item_fill", on))
	ig.add_child(_fill)

	var asl := Label.new()
	asl.text = tr("Alinear este")
	asl.add_theme_font_size_override("font_size", 11)
	ig.add_child(asl)
	_labels.append(asl)
	_align_self_opt = OptionButton.new()
	_align_self_opt.name = "Layout_item_align_self"
	_align_self_opt.focus_mode = Control.FOCUS_NONE
	_align_self_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_align_self_opt.custom_minimum_size = Vector2(0, 22)
	_align_self_opt.add_theme_font_size_override("font_size", 10)
	for asi in ALIGN_SELF_ITEMS:
		_align_self_opt.add_item(tr(String(asi[1])))
		_align_self_opt.set_item_metadata(_align_self_opt.item_count - 1, String(asi[0]))
	_align_self_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing:
			_commit("layout_item_align_self", String(_align_self_opt.get_item_metadata(idx))))
	ig.add_child(_align_self_opt)

	var abl := Label.new()
	abl.text = tr("Pos. absoluta")
	abl.tooltip_text = tr("Flota libremente encima sin alterar el flujo Flex/Grid")
	abl.add_theme_font_size_override("font_size", 11)
	ig.add_child(abl)
	_labels.append(abl)
	_abs_btn = CheckButton.new()
	_abs_btn.name = "Layout_item_absolute"
	_abs_btn.focus_mode = Control.FOCUS_NONE
	_abs_btn.toggled.connect(func(on: bool) -> void: _commit("layout_item_absolute", on))
	ig.add_child(_abs_btn)

	_num(ig, "layout_item_margin", "Margen ext.", 0, 2000, 1, " px")
	_num(ig, "layout_item_min", "Mínimo", 0, 20000, 1, " px")
	_num(ig, "layout_item_max", "Máximo", 0, 20000, 1, " px")

	# ── 7. Opciones y Quitar contenedor ──────────────────────────────────────
	var obox := _card(vb, tr("OPCIONES"))
	var row := HBoxContainer.new()
	obox.add_child(row)
	var al := Label.new()
	al.text = tr("Tamaño automático")
	al.tooltip_text = tr("El contenedor crece o encoge con su contenido")
	al.add_theme_font_size_override("font_size", 11)
	al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(al)
	_labels.append(al)
	_auto = CheckButton.new()
	_auto.name = "Layout_auto"
	_auto.focus_mode = Control.FOCUS_NONE
	_auto.toggled.connect(func(on: bool) -> void: _commit("layout_auto", on))
	row.add_child(_auto)
	_release = Button.new()
	_release.name = "Release"
	_release.text = "⊟ " + tr("Quitar contenedor")
	_release.tooltip_text = tr("Deja los elementos sueltos, donde están")
	_release.focus_mode = Control.FOCUS_NONE
	_release.custom_minimum_size = Vector2(0, 24)
	_release.add_theme_font_size_override("font_size", 11)
	_release.pressed.connect(_on_release)
	obox.add_child(_release)

func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.name = "Card_" + title
	parent.add_child(pc)
	_cards.append(pc)
	var inner := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		inner.add_theme_constant_override(k, 6)
	pc.add_child(inner)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	inner.add_child(v)
	var l := Label.new()
	l.text = title
	v.add_child(l)
	_sections.append(l)
	return v

func _toggle_row(prop: String, items_spec: Array, with_text: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Row_" + prop
	row.add_theme_constant_override("separation", 3)
	var bmap := {}
	for it in items_spec:
		var b := Button.new()
		var val := String(it[0])
		b.name = "%s_%s" % [prop.trim_prefix("layout_"), val]
		b.text = ("%s %s" % [it[1], tr(String(it[2]))]) if with_text else String(it[1])
		b.tooltip_text = tr(String(it[3] if it.size() > 3 else it[2]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 10 if with_text else 12)
		b.pressed.connect(func() -> void: _commit(prop, val))
		row.add_child(b)
		bmap[val] = b
	_toggles[prop] = bmap
	return row

func _num(grid: GridContainer, prop: String, text: String, lo: float, hi: float, step: float, suffix: String) -> void:
	var l := Label.new()
	l.text = tr(text)
	l.add_theme_font_size_override("font_size", 11)
	grid.add_child(l)
	_labels.append(l)
	var nf := NF.new("", suffix, lo, hi, step)
	nf.name = "Layout_" + prop.trim_prefix("layout_")
	nf.decimals = 1 if prop == "stroke_width" else 0
	nf.custom_minimum_size = Vector2(82, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nf.value_changed.connect(func(v: float) -> void:
		if nf.get("_is_dragging"):
			_preview(prop, v)
		else:
			_commit(prop, v))
	nf.drag_ended.connect(func() -> void: _commit(prop, nf.value))
	nf.live_typing = true
	nf.live_value.connect(func(v: float) -> void: _preview(prop, v))
	grid.add_child(nf)
	_nums[prop] = nf
	_rows[prop] = [l, nf]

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
		b.text = "▪" if on else "·"

	# Sincronizar distribución
	var dist_key := align_v if align_v in ["space-between", "space-around", "space-evenly"] else "normal"
	for dk in _dist_btns:
		(_dist_btns[dk] as Button).set_pressed_no_signal(dk == dist_key)

	var it := item()
	var item_pc := _item_card.get_parent().get_parent() as Control
	item_pc.visible = it != null
	if it != null and item_pc.get_parent() != null:
		# Mostrar controles del ELEMENTO arriba del todo (justo debajo de Info)
		# para que al clicar un hijo no haya que hacer scroll.
		item_pc.get_parent().move_child(item_pc, 2)
	_look_card.get_parent().get_parent().visible = it == null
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
		for i in _align_self_opt.item_count:
			if String(_align_self_opt.get_item_metadata(i)) == as_v:
				_align_self_opt.select(i)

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
		var cols_i := int(round(float(AL.read_prop(g, "layout_columns"))))
		for cn in _col_quick_btns:
			(_col_quick_btns[cn] as Button).set_pressed_no_signal(cn == cols_i)
		var tr_s := String(AL.read_prop(g, "layout_grid_tracks"))
		if _tracks_edit.text != tr_s:
			_tracks_edit.text = tr_s
		for tspec in _track_preset_btns:
			(_track_preset_btns[tspec] as Button).set_pressed_no_signal(tspec == tr_s)

	_auto.set_pressed_no_signal(bool(AL.read_prop(g, "layout_auto")))
	var names := {"row": tr("Flex Fila"), "column": tr("Flex Columna"), "grid": tr("Grid %d cols") % int(AL.read_prop(g, "layout_columns")), "wrap": tr("Flex Salto")}
	var extra_s := ""
	if mode == "grid":
		var gt := String(AL.read_prop(g, "layout_grid_tracks"))
		if gt != "equal":
			extra_s = " · " + gt
	_info.text = tr("%d elementos · %s%s") % [AL.items(g).size(), names.get(mode, mode), extra_s]
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_info)
	for l in _labels:
		TPS.style_text(l)
	for l in _sections:
		TPS.style_section_label(l)
	for prop in _toggles:
		for v in _toggles[prop]:
			TPS.style_toggle(_toggles[prop][v], (_toggles[prop][v] as Button).button_pressed)
	for entry in _matrix_btns:
		var b: Button = entry["btn"]
		TPS.style_toggle(b, b.button_pressed)
	for dk in _dist_btns:
		var db: Button = _dist_btns[dk]
		TPS.style_toggle(db, db.button_pressed)
	if is_instance_valid(_stretch_btn):
		TPS.style_toggle(_stretch_btn, _stretch_btn.button_pressed)
	if is_instance_valid(_reverse_btn):
		TPS.style_toggle(_reverse_btn, _reverse_btn.button_pressed)
	if is_instance_valid(_pad_ind_btn):
		TPS.style_toggle(_pad_ind_btn, _pad_ind_btn.button_pressed)
	for cn in _col_quick_btns:
		TPS.style_toggle(_col_quick_btns[cn], (_col_quick_btns[cn] as Button).button_pressed)
	for ts in _track_preset_btns:
		TPS.style_toggle(_track_preset_btns[ts], (_track_preset_btns[ts] as Button).button_pressed)
	for pc in _cards:
		TPS.style_card(pc)
	for a in _actions:
		TPS.style_action(a)
	if _release:
		TPS.style_action(_release)
