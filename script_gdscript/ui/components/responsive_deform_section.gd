# =============================================================================
# RUTA: res://script_gdscript/ui/components/responsive_deform_section.gd
# SECCIÓN CONTEXTUAL COMPACTA PARA EL INSPECTOR (Smart, Modern y Pro):
# Muestra SOLO controles por objeto (sin duplicar Materiales ni CAD):
#   · Reglas Responsivas del objeto seleccionado (anclar Izq/Der/Arr/Abj, prioridad)
#   · Controles contextuales cuando el objeto tiene Envolvente o Topología
#     (preset, Malla ↔ Nodos, Simetría, Densidad)
# =============================================================================
extends VBoxContainer

const Resp = preload("res://script_gdscript/shapes/responsive_layout.gd")
const Env = preload("res://script_gdscript/shapes/envelope_warp.gd")
const Topo = preload("res://script_gdscript/shapes/topology_deform.gd")
const PathTxt = preload("res://script_gdscript/text/text_on_path.gd")
const AreaTxt = preload("res://script_gdscript/text/text_in_shape.gd")

var _resp_box: VBoxContainer = null
var _pins := {}
var _prio: OptionButton = null
var _topo_box: VBoxContainer = null
var _env_box: VBoxContainer = null
var _path_txt_box: VBoxContainer = null
var _pt_edit: LineEdit = null
var _pt_col: ColorPickerButton = null
var _pt_size: SpinBox = null
var _pt_track: SpinBox = null
var _pt_offset: HSlider = null
var _pt_shift: SpinBox = null
var _pt_flip: Button = null
var _area_txt_box: VBoxContainer = null
var _at_edit: LineEdit = null
var _at_col: ColorPickerButton = null
var _at_size: SpinBox = null
var _at_pad: SpinBox = null
var _at_align_btns := {}
var _syncing := false

func _ready() -> void:
	name = "ResponsiveDeformSection"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_build()
	_apply_theme()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m: String) -> void: _apply_theme())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p = null) -> void:
			var par := get_parent() as Control
			if par == null or par.is_visible_in_tree():
				sync())
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		for sig_s in ["selection_changed", "changed"]:
			if sm.has_signal(sig_s):
				sm.connect(sig_s, func(_a = null) -> void:
					var par := get_parent() as Control
					if par == null or par.is_visible_in_tree():
						sync())
	sync()

func _build() -> void:
	_resp_box = VBoxContainer.new()
	_resp_box.visible = false
	_resp_box.add_theme_constant_override("separation", 4)
	var title := Label.new()
	title.text = tr("COMPOSICIÓN RESPONSIVA")
	title.add_theme_font_size_override("font_size", 10)
	_resp_box.add_child(title)

	var pin_row := HBoxContainer.new()
	pin_row.add_theme_constant_override("separation", 4)
	for spec in [["pin_left", "Izq"], ["pin_right", "Der"], ["pin_top", "Arr"], ["pin_bottom", "Abj"]]:
		var b := Button.new()
		b.text = tr(String(spec[1]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 22)
		b.add_theme_font_size_override("font_size", 10)
		var key := String(spec[0])
		b.toggled.connect(func(on: bool) -> void: _set_rule_prop(key, on))
		pin_row.add_child(b)
		_pins[key] = b
	_resp_box.add_child(pin_row)

	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	var plbl := Label.new()
	plbl.text = tr("Prioridad")
	plbl.add_theme_font_size_override("font_size", 11)
	_prio = OptionButton.new()
	_prio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prio.custom_minimum_size = Vector2(0, 24)
	_prio.focus_mode = Control.FOCUS_NONE
	_prio.add_theme_font_size_override("font_size", 11)
	for it in [["primary", "Primaria"], ["secondary", "Secundaria"], ["decorative", "Decorativa (oculta móvil)"]]:
		_prio.add_item(tr(String(it[1])))
		_prio.set_item_metadata(_prio.item_count - 1, String(it[0]))
	_prio.item_selected.connect(func(idx: int) -> void:
		_set_rule_prop("priority", String(_prio.get_item_metadata(idx))))
	prow.add_child(plbl)
	prow.add_child(_prio)
	_resp_box.add_child(prow)
	add_child(_resp_box)

	# Controles contextuales de Envolvente (solo visibles si el objeto tiene envolvente)
	_env_box = VBoxContainer.new()
	_env_box.visible = false
	_env_box.add_theme_constant_override("separation", 4)
	var elbl := Label.new()
	elbl.text = tr("ENVOLVENTE EN LIENZO")
	elbl.add_theme_font_size_override("font_size", 10)
	_env_box.add_child(elbl)
	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 4)
	for ep in [["flag", "Bandera"], ["arch_upper", "Arco"], ["perspective", "Persp."]]:
		var eb := Button.new()
		eb.text = tr(String(ep[1]))
		eb.focus_mode = Control.FOCUS_NONE
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eb.custom_minimum_size = Vector2(0, 22)
		eb.add_theme_font_size_override("font_size", 10)
		var pk := String(ep[0])
		eb.pressed.connect(func() -> void:
			var Tfx = load("res://script_gdscript/text/text_shape_fx.gd")
			for n in _sel():
				if n is Node2D:
					Env.attach(n as Node2D, pk, 0.4)
					if Tfx != null and Tfx.has_shape(n):
						Tfx.sync(n as Node2D)
					(n as Node2D).queue_redraw())
		erow.add_child(eb)
	_env_box.add_child(erow)
	add_child(_env_box)

	# Controles contextuales de Topología (solo visibles si el objeto tiene deformación topológica)
	_topo_box = VBoxContainer.new()
	_topo_box.visible = false
	_topo_box.add_theme_constant_override("separation", 4)
	var tlbl := Label.new()
	tlbl.text = tr("DEFORMACIÓN POR TOPOLOGÍA")
	tlbl.add_theme_font_size_override("font_size", 10)
	_topo_box.add_child(tlbl)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 4)
	var b_mode := Button.new()
	b_mode.text = tr("Malla ↔ Nodos")
	b_mode.focus_mode = Control.FOCUS_NONE
	b_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_mode.custom_minimum_size = Vector2(0, 22)
	b_mode.add_theme_font_size_override("font_size", 10)
	b_mode.pressed.connect(func() -> void: ContextMenuActions.execute("topology_toggle_mode", self))
	var b_sym := Button.new()
	b_sym.text = tr("Simetría")
	b_sym.focus_mode = Control.FOCUS_NONE
	b_sym.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_sym.custom_minimum_size = Vector2(0, 22)
	b_sym.add_theme_font_size_override("font_size", 10)
	b_sym.pressed.connect(func() -> void: ContextMenuActions.execute("topology_toggle_symmetry", self))
	trow.add_child(b_mode)
	trow.add_child(b_sym)
	_topo_box.add_child(trow)
	add_child(_topo_box)

	# Controles contextuales claros de «Texto en trazado (Path)»
	_path_txt_box = VBoxContainer.new()
	_path_txt_box.name = "PathTextBox"
	_path_txt_box.visible = false
	_path_txt_box.add_theme_constant_override("separation", 5)
	var ptl := Label.new()
	ptl.text = tr("TEXTO EN TRAZADO (PATH)")
	ptl.add_theme_font_size_override("font_size", 10)
	_path_txt_box.add_child(ptl)
	var pthint := Label.new()
	pthint.text = tr("Cian: deslizar inicio · Ámbar: altura / voltear lado (se adapta al deformar).")
	pthint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pthint.add_theme_font_size_override("font_size", 10)
	pthint.modulate = Color(0.68, 0.72, 0.78, 1.0)
	_path_txt_box.add_child(pthint)

	var pt_top := HBoxContainer.new()
	pt_top.add_theme_constant_override("separation", 4)
	_pt_edit = LineEdit.new()
	_pt_edit.placeholder_text = tr("Escribe el texto sobre la curva…")
	_pt_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_edit.custom_minimum_size = Vector2(0, 26)
	_pt_edit.add_theme_font_size_override("font_size", 11)
	_pt_edit.text_changed.connect(func(t: String) -> void: _set_path_txt("text", t))
	_pt_col = ColorPickerButton.new()
	_pt_col.custom_minimum_size = Vector2(28, 26)
	_pt_col.focus_mode = Control.FOCUS_NONE
	_pt_col.tooltip_text = tr("Color del texto")
	_pt_col.color_changed.connect(func(c: Color) -> void: _set_path_txt("color", "#" + c.to_html(true)))
	pt_top.add_child(_pt_edit)
	pt_top.add_child(_pt_col)
	_path_txt_box.add_child(pt_top)

	var pt_row1 := HBoxContainer.new()
	pt_row1.add_theme_constant_override("separation", 4)
	var l_sz := Label.new()
	l_sz.text = tr("Tam.")
	l_sz.add_theme_font_size_override("font_size", 10)
	_pt_size = SpinBox.new()
	_pt_size.min_value = 6
	_pt_size.max_value = 180
	_pt_size.step = 1
	_pt_size.custom_minimum_size = Vector2(56, 22)
	_pt_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_size.value_changed.connect(func(v: float) -> void: _set_path_txt("font_size", int(v)))
	var l_sh := Label.new()
	l_sh.text = tr("Altura")
	l_sh.add_theme_font_size_override("font_size", 10)
	_pt_shift = SpinBox.new()
	_pt_shift.min_value = -80
	_pt_shift.max_value = 80
	_pt_shift.step = 1
	_pt_shift.custom_minimum_size = Vector2(56, 22)
	_pt_shift.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_shift.value_changed.connect(func(v: float) -> void: _set_path_txt("baseline_shift", v))
	pt_row1.add_child(l_sz)
	pt_row1.add_child(_pt_size)
	pt_row1.add_child(l_sh)
	pt_row1.add_child(_pt_shift)
	_path_txt_box.add_child(pt_row1)

	var pt_row1b := HBoxContainer.new()
	pt_row1b.add_theme_constant_override("separation", 4)
	var l_tr := Label.new()
	l_tr.text = tr("Espacio")
	l_tr.add_theme_font_size_override("font_size", 10)
	_pt_track = SpinBox.new()
	_pt_track.min_value = -20
	_pt_track.max_value = 60
	_pt_track.step = 0.5
	_pt_track.custom_minimum_size = Vector2(56, 22)
	_pt_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_track.value_changed.connect(func(v: float) -> void: _set_path_txt("tracking", v))
	pt_row1b.add_child(l_tr)
	pt_row1b.add_child(_pt_track)
	_path_txt_box.add_child(pt_row1b)

	var pt_row2 := HBoxContainer.new()
	pt_row2.add_theme_constant_override("separation", 6)
	var l_off := Label.new()
	l_off.text = tr("Posición")
	l_off.add_theme_font_size_override("font_size", 10)
	_pt_offset = HSlider.new()
	_pt_offset.min_value = 0.0
	_pt_offset.max_value = 0.95
	_pt_offset.step = 0.01
	_pt_offset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_offset.value_changed.connect(func(v: float) -> void:
		if _syncing:
			return
		for n in _sel():
			if n is Node2D and PathTxt.is_path_text(n):
				var pp := PathTxt.params(n)
				pp["start_offset"] = v
				pp["align"] = "left"
				n.set_meta(PathTxt.META, pp)
				PathTxt.sync(n as Node2D))
	pt_row2.add_child(l_off)
	pt_row2.add_child(_pt_offset)
	_path_txt_box.add_child(pt_row2)

	var pt_row3 := HBoxContainer.new()
	pt_row3.add_theme_constant_override("separation", 4)
	_pt_flip = Button.new()
	_pt_flip.text = tr("Voltear lado ↕")
	_pt_flip.toggle_mode = true
	_pt_flip.focus_mode = Control.FOCUS_NONE
	_pt_flip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pt_flip.custom_minimum_size = Vector2(0, 24)
	_pt_flip.add_theme_font_size_override("font_size", 10)
	_pt_flip.toggled.connect(func(on: bool) -> void: _set_path_txt("flip", on))
	var pt_del := Button.new()
	pt_del.text = tr("Quitar")
	pt_del.focus_mode = Control.FOCUS_NONE
	pt_del.custom_minimum_size = Vector2(58, 24)
	pt_del.add_theme_font_size_override("font_size", 10)
	pt_del.pressed.connect(func() -> void:
		ContextMenuActions.execute("release_universal_text_on_path", self)
		sync())
	pt_row3.add_child(_pt_flip)
	pt_row3.add_child(pt_del)
	_path_txt_box.add_child(pt_row3)
	add_child(_path_txt_box)

	# Controles contextuales de «Texto dentro de forma (Polígono / Paramétrico)»
	_area_txt_box = VBoxContainer.new()
	_area_txt_box.name = "AreaTextBox"
	_area_txt_box.visible = false
	_area_txt_box.add_theme_constant_override("separation", 5)
	var atl := Label.new()
	atl.text = tr("TEXTO EN FORMA (ADAPTATIVO)")
	atl.add_theme_font_size_override("font_size", 10)
	_area_txt_box.add_child(atl)
	var athint := Label.new()
	athint.text = tr("Se redistribuye en vivo al deformar o cambiar lados/ondas de la forma.")
	athint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	athint.add_theme_font_size_override("font_size", 10)
	athint.modulate = Color(0.68, 0.72, 0.78, 1.0)
	_area_txt_box.add_child(athint)
	var at_top := HBoxContainer.new()
	at_top.add_theme_constant_override("separation", 4)
	_at_edit = LineEdit.new()
	_at_edit.placeholder_text = tr("Texto interior…")
	_at_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_at_edit.custom_minimum_size = Vector2(0, 26)
	_at_edit.add_theme_font_size_override("font_size", 11)
	_at_edit.text_changed.connect(func(t: String) -> void: _set_area_txt("text", t))
	_at_col = ColorPickerButton.new()
	_at_col.custom_minimum_size = Vector2(28, 26)
	_at_col.focus_mode = Control.FOCUS_NONE
	_at_col.tooltip_text = tr("Color del texto")
	_at_col.color_changed.connect(func(c: Color) -> void: _set_area_txt("color", "#" + c.to_html(true)))
	at_top.add_child(_at_edit)
	at_top.add_child(_at_col)
	_area_txt_box.add_child(at_top)
	var at_row := HBoxContainer.new()
	at_row.add_theme_constant_override("separation", 4)
	var al_sz := Label.new()
	al_sz.text = tr("Tam.")
	al_sz.add_theme_font_size_override("font_size", 10)
	_at_size = SpinBox.new()
	_at_size.min_value = 6
	_at_size.max_value = 120
	_at_size.step = 1
	_at_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_at_size.value_changed.connect(func(v: float) -> void: _set_area_txt("font_size", int(v)))
	var al_pd := Label.new()
	al_pd.text = tr("Margen")
	al_pd.add_theme_font_size_override("font_size", 10)
	_at_pad = SpinBox.new()
	_at_pad.min_value = 0
	_at_pad.max_value = 80
	_at_pad.step = 1
	_at_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_at_pad.value_changed.connect(func(v: float) -> void: _set_area_txt("padding", v))
	at_row.add_child(al_sz)
	at_row.add_child(_at_size)
	at_row.add_child(al_pd)
	at_row.add_child(_at_pad)
	_area_txt_box.add_child(at_row)
	var at_row2 := HBoxContainer.new()
	at_row2.add_theme_constant_override("separation", 4)
	for aspec in [["left", "Izq"], ["center", "Centro"], ["right", "Der"]]:
		var ab := Button.new()
		ab.text = tr(String(aspec[1]))
		ab.toggle_mode = true
		ab.focus_mode = Control.FOCUS_NONE
		ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ab.custom_minimum_size = Vector2(0, 22)
		ab.add_theme_font_size_override("font_size", 10)
		var ak := String(aspec[0])
		ab.pressed.connect(func() -> void:
			_set_area_txt("align", ak)
			sync())
		at_row2.add_child(ab)
		_at_align_btns[ak] = ab
	var at_del := Button.new()
	at_del.text = tr("Quitar")
	at_del.focus_mode = Control.FOCUS_NONE
	at_del.custom_minimum_size = Vector2(54, 22)
	at_del.add_theme_font_size_override("font_size", 10)
	at_del.pressed.connect(func() -> void:
		ContextMenuActions.execute("release_text_in_shape", self)
		sync())
	at_row2.add_child(at_del)
	_area_txt_box.add_child(at_row2)
	add_child(_area_txt_box)

func _sel() -> Array:
	return ContextMenuActions.selection(self)

func _set_rule_prop(key: String, val: Variant) -> void:
	if _syncing:
		return
	for n in _sel():
		if n is Node2D:
			Resp.set_rule(n as Node2D, {key: val})

func _set_path_txt(key: String, val: Variant) -> void:
	if _syncing:
		return
	for n in _sel():
		if n is Node2D and PathTxt.is_path_text(n):
			var p := PathTxt.params(n)
			p[key] = val
			n.set_meta(PathTxt.META, p)
			PathTxt.sync(n as Node2D)

func _set_area_txt(key: String, val: Variant) -> void:
	if _syncing:
		return
	for n in _sel():
		if n is Node2D and AreaTxt.is_area_text(n):
			var p := AreaTxt.params(n)
			p[key] = val
			n.set_meta(AreaTxt.META, p)
			AreaTxt.sync(n as Node2D)

func sync() -> void:
	var sel := _sel()
	if sel.is_empty() or not (sel[0] is Node2D):
		visible = false
		return
	var nd := sel[0] as Node2D
	var has_env := Env.is_enveloped(nd)
	var has_topo := Topo.is_deformed(nd)
	var has_resp := nd.has_meta("responsive_rule")
	var has_ptxt := PathTxt.is_path_text(nd)
	var has_atxt := AreaTxt.is_area_text(nd)
	# Mantener el Inspector limpio: esta sección solo aparece contextualmente
	# cuando el objeto tiene Envolvente, Topología, Texto en Trazado/Forma o reglas responsivas activas.
	if not has_env and not has_topo and not has_resp and not has_ptxt and not has_atxt:
		visible = false
		return
	visible = true
	_syncing = true
	_resp_box.visible = has_resp
	if has_resp:
		var rule := Resp.get_rule(nd)
		for k in _pins.keys():
			(_pins[k] as Button).set_pressed_no_signal(bool(rule.get(k, false)))
		var pr := String(rule.get("priority", "primary"))
		for i in _prio.item_count:
			if String(_prio.get_item_metadata(i)) == pr:
				_prio.select(i)
	_env_box.visible = has_env
	_topo_box.visible = has_topo
	_path_txt_box.visible = has_ptxt
	if has_ptxt:
		var pp := PathTxt.params(nd)
		if _pt_edit.text != String(pp.get("text", "")):
			_pt_edit.text = String(pp.get("text", ""))
		var pcr = pp.get("color", "#111827")
		_pt_col.color = pcr if pcr is Color else Color.from_string(String(pcr), Color(0.07, 0.09, 0.15, 1.0))
		_pt_size.set_value_no_signal(float(pp.get("font_size", 22)))
		_pt_track.set_value_no_signal(float(pp.get("tracking", 0.0)))
		_pt_shift.set_value_no_signal(float(pp.get("baseline_shift", 0.0)))
		_pt_offset.set_value_no_signal(float(pp.get("start_offset", 0.0)))
		_pt_flip.set_pressed_no_signal(bool(pp.get("flip", false)))
	_area_txt_box.visible = has_atxt
	if has_atxt:
		var ap := AreaTxt.params(nd)
		if _at_edit.text != String(ap.get("text", "")):
			_at_edit.text = String(ap.get("text", ""))
		var acr = ap.get("color", "#111827")
		_at_col.color = acr if acr is Color else Color.from_string(String(acr), Color(0.07, 0.09, 0.15, 1.0))
		_at_size.set_value_no_signal(float(ap.get("font_size", 18)))
		_at_pad.set_value_no_signal(float(ap.get("padding", 10.0)))
		var aal := String(ap.get("align", "left"))
		for ak in _at_align_btns.keys():
			(_at_align_btns[ak] as Button).set_pressed_no_signal(ak == aal)
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(self)
	var txt_col: Color = ProUIStyle.col("PANEL_TEXT")
	var sub_col: Color = ProUIStyle.col("TEXT_SECONDARY")
	for c in find_children("*", "Label", true, false):
		var l := c as Label
		if l.modulate.a < 0.99 or l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			l.modulate = Color.WHITE
			l.add_theme_color_override("font_color", sub_col)
		else:
			l.add_theme_color_override("font_color", txt_col)
	const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
	for b in find_children("*", "Button", true, false):
		var btn := b as Button
		if btn is OptionButton:
			continue
		if btn.toggle_mode:
			TPS.style_toggle(btn, btn.button_pressed)
		else:
			TPS.style_action(btn)
