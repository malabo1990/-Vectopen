# =============================================================================
# RUTA: res://script_gdscript/ui/panel_blend.gd
# PANEL «FUSIÓN» (Blend). Se abre solo al seleccionar una fusión y edita la
# seleccionada: modo (pasos fijos / por distancia), nº de pasos o distancia,
# orientar con la guía, invertir orden, expandir y soltar. Compacto, como el
# de Iluminación; los números se pueden ARRASTRAR (vista previa en vivo y un
# solo paso de deshacer al soltar). Pedido del usuario: «falta panel de blend
# para poder cambiar la configuración».
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const BlendScript = preload("res://script_gdscript/shapes/blend.gd")

var _title: Label
var _info: Label
var _labels: Array = []
var _sections: Array = []
var _cards: Array = []
var _mode_buttons := {}
var _steps: NF
var _spacing: NF
var _orient: CheckButton
var _rot_scale: CheckButton
var _ease: OptionButton
var _bend: NF
var _mid: NF
var _perc: CheckButton
var _off_x: NF
var _off_y: NF
var _end_scale: NF
var _end_rot: NF
var _end_op: NF
var _front_top: CheckButton
var _use_end_col: CheckButton
var _end_col: ColorPickerButton
var _side_col: ColorPickerButton
var _use_side_col: CheckButton
var _shadow_card: VBoxContainer
var _shadow_on: CheckButton
var _shadow_col: ColorPickerButton
var _sh_op: NF
var _sh_x: NF
var _sh_y: NF
var _sh_blur: NF
var _rows := {}
var _actions: Array = []
var _syncing := false
var _live_orig := {}   # prop → valor antes del arrastre
var _auto_opened := false

func _ready() -> void:
	name = "blend"
	custom_minimum_size = Vector2(290, 0)
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.changed.connect(func(_p) -> void:
			var g := blend()
			if g != null and not visible:
				var ge := get_node_or_null("/root/GlobalEvents")
				if ge and ge.has_method("emit_safe"):
					ge.emit_safe("request_tool_panel", "blend")
				if not visible:
					visible = true
				_auto_opened = true
			elif g == null and visible and _auto_opened:
				visible = false   # se abrió por la selección: se cierra con ella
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

## La fusión seleccionada (o la que contiene lo seleccionado), o null.
func blend() -> Node2D:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return null
	var sel: Array = ic.selection()
	if sel.size() != 1 or not is_instance_valid(sel[0]):
		return null
	return BlendScript.blend_of(sel[0])

func _build() -> void:
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	m.add_child(vb)
	_title = Label.new()
	_title.text = tr("Fusión")
	vb.add_child(_title)
	_info = Label.new()
	_info.name = "Info"
	_info.add_theme_font_size_override("font_size", 10)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_info)
	# Presets rápidos (1 clic para principiantes) + Pasos
	var pcard := _card(vb, tr("ESTILOS RÁPIDOS"))
	var prow := HBoxContainer.new()
	prow.name = "PresetRow"
	prow.add_theme_constant_override("separation", 4)
	pcard.add_child(prow)
	for ps in [
		["3D", "3D Sombra", {"steps": 18, "offset_x": 36.0, "offset_y": 36.0, "end_scale": 100.0, "end_rotation": 0.0, "bend": 0.0, "front_on_top": true, "use_end_color": true}],
		["Tunnel", "Túnel", {"steps": 16, "offset_x": 0.0, "offset_y": 0.0, "end_scale": 35.0, "end_rotation": 25.0, "bend": 0.0, "front_on_top": true}],
		["Arc", "Arco", {"steps": 12, "bend": 45.0, "mid_scale": 120.0, "ease": "smooth"}],
		["Fan", "Abanico", {"steps": 10, "offset_x": 90.0, "offset_y": -30.0, "end_scale": 75.0, "end_rotation": 60.0, "bend": 25.0}],
	]:
		var pb := Button.new()
		pb.name = "Preset_" + String(ps[0])
		pb.text = tr(String(ps[1]))
		pb.focus_mode = Control.FOCUS_NONE
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.custom_minimum_size = Vector2(0, 22)
		pb.add_theme_font_size_override("font_size", 10)
		var patch: Dictionary = ps[2]
		pb.pressed.connect(func() -> void: _apply_quick_preset(patch))
		prow.add_child(pb)
		_actions.append(pb)
	var hint_c := Label.new()
	hint_c.text = tr("Lienzo: blanco = destino/extremos · ámbar = curva · cian = escala · −/+ = pasos")
	hint_c.add_theme_font_size_override("font_size", 9)
	hint_c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pcard.add_child(hint_c)
	_labels.append(hint_c)

	# Pasos
	var sbox := _card(vb, tr("PASOS Y FORMA"))
	var modes := HBoxContainer.new()
	modes.name = "Modes"
	modes.add_theme_constant_override("separation", 4)
	sbox.add_child(modes)
	for it in [["steps", "Pasos fijos", "Un número fijo de pasos entre cada par de objetos"],
			["distance", "Por distancia", "Un paso cada cierta distancia"]]:
		var b := Button.new()
		b.name = "Mode_" + String(it[0])
		b.text = tr(String(it[1]))
		b.tooltip_text = tr(String(it[2]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 11)
		var mode_id := String(it[0])
		b.pressed.connect(func() -> void: _commit("blend_step_mode", mode_id))
		modes.add_child(b)
		_mode_buttons[mode_id] = b
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	sbox.add_child(grid)
	_steps = _num(grid, "blend_steps", "Pasos", 0, 500, 1, "")
	_spacing = _num(grid, "blend_spacing", "Distancia", 0.5, 5000, 1, " px")
	var ol := Label.new()
	ol.text = tr("Orientar con la guía")
	ol.add_theme_font_size_override("font_size", 11)
	grid.add_child(ol)
	_labels.append(ol)
	_orient = CheckButton.new()
	_orient.name = "Blend_orient"
	_orient.focus_mode = Control.FOCUS_NONE
	_orient.tooltip_text = tr("Con una guía: cada paso gira siguiendo la dirección del trazado")
	_orient.toggled.connect(func(on: bool) -> void: _commit("blend_orient", on))
	grid.add_child(_orient)
	_rows["blend_orient"] = [ol, _orient]
	var rl := Label.new()
	rl.text = tr("Girar y escalar")
	rl.add_theme_font_size_override("font_size", 11)
	grid.add_child(rl)
	_labels.append(rl)
	_rot_scale = CheckButton.new()
	_rot_scale.name = "Blend_rot_scale"
	_rot_scale.focus_mode = Control.FOCUS_NONE
	_rot_scale.tooltip_text = tr("Interpola el giro y la escala de los objetos (un objeto girado no se encoge a mitad de camino)")
	_rot_scale.toggled.connect(func(on: bool) -> void: _commit("blend_rot_scale", on))
	grid.add_child(_rot_scale)
	_rows["blend_rot_scale"] = [rl, _rot_scale]
	# INTERPOLACIÓN (0.3): aceleración, curvatura, escala en el centro, color
	var el := Label.new()
	el.text = tr("Aceleración")
	el.add_theme_font_size_override("font_size", 11)
	grid.add_child(el)
	_labels.append(el)
	_ease = OptionButton.new()
	_ease.name = "Blend_ease"
	_ease.focus_mode = Control.FOCUS_NONE
	_ease.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ease.tooltip_text = tr("Cómo se reparten los pasos: igual, más juntos al principio, al final o en los dos extremos")
	for it in [["linear", "Lineal"], ["in", "Entrada (se acelera)"], ["out", "Salida (se frena)"], ["inout", "Entrada y salida"], ["smooth", "Suave"]]:
		_ease.add_item(tr(String(it[1])))
		_ease.set_item_metadata(_ease.item_count - 1, it[0])
	_ease.item_selected.connect(func(i: int) -> void: _commit("blend_ease", String(_ease.get_item_metadata(i))))
	grid.add_child(_ease)
	_bend = _num(grid, "blend_bend", "Curvatura", -100, 100, 1, " %")
	_bend.tooltip_text = tr("Curva el recorrido de los pasos (sin dibujar una guía); negativo, hacia el otro lado")
	_mid = _num(grid, "blend_mid_scale", "Escala en el centro", 5, 500, 1, " %")
	_mid.tooltip_text = tr("Tamaño de los pasos del medio: más de 100 % los hincha, menos los adelgaza")
	var cl := Label.new()
	cl.text = tr("Color perceptual")
	cl.add_theme_font_size_override("font_size", 11)
	grid.add_child(cl)
	_labels.append(cl)
	_perc = CheckButton.new()
	_perc.name = "Blend_color_space"
	_perc.focus_mode = Control.FOCUS_NONE
	_perc.tooltip_text = tr("Mezcla los colores como los ve el ojo (OKLab): de rojo a verde pasa por amarillo, no por marrón")
	_perc.toggled.connect(func(on: bool) -> void: _commit("blend_color_space", "perceptual" if on else "rgb"))
	grid.add_child(_perc)
	# Controles de Interpolación / 3D Falso (1 solo objeto)
	_off_x = _num(grid, "blend_offset_x", "Despl. X", -2000, 2000, 1, " px")
	_off_y = _num(grid, "blend_offset_y", "Despl. Y", -2000, 2000, 1, " px")
	_end_scale = _num(grid, "blend_end_scale", "Escala final", 5, 500, 1, " %")
	_end_rot = _num(grid, "blend_end_rotation", "Rotación", -720, 720, 1, " °")
	_end_op = _num(grid, "blend_end_opacity", "Opacidad final", 0, 100, 1, " %")
	var fl := Label.new()
	fl.text = tr("Original delante")
	fl.add_theme_font_size_override("font_size", 11)
	grid.add_child(fl)
	_labels.append(fl)
	_front_top = CheckButton.new()
	_front_top.name = "Blend_front_on_top"
	_front_top.focus_mode = Control.FOCUS_NONE
	_front_top.toggled.connect(func(on: bool) -> void: _commit("blend_front_on_top", on))
	grid.add_child(_front_top)
	_rows["blend_front_on_top"] = [fl, _front_top]
	var ecl := Label.new()
	ecl.text = tr("Color final 3D")
	ecl.tooltip_text = tr("Color del fondo del volumen: el lateral se funde hacia él")
	ecl.add_theme_font_size_override("font_size", 11)
	grid.add_child(ecl)
	_labels.append(ecl)
	var ec_row := HBoxContainer.new()
	ec_row.add_theme_constant_override("separation", 4)
	_use_end_col = CheckButton.new()
	_use_end_col.name = "Blend_use_end_color"
	_use_end_col.focus_mode = Control.FOCUS_NONE
	_use_end_col.toggled.connect(func(on: bool) -> void: _commit("blend_use_end_color", on))
	ec_row.add_child(_use_end_col)
	_end_col = ColorPickerButton.new()
	_end_col.name = "Blend_end_color"
	_end_col.custom_minimum_size = Vector2(44, 22)
	_end_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_col.focus_mode = Control.FOCUS_NONE
	_end_col.color_changed.connect(func(c: Color) -> void: _commit("blend_end_color", c))
	ec_row.add_child(_end_col)
	grid.add_child(ec_row)
	_rows["blend_end_color"] = [ecl, ec_row]
	# COLOR DEL VOLUMEN (2026-12-13): color propio del lateral de la
	# extrusión (antes el lateral salía siempre del color de la cara).
	var scl := Label.new()
	scl.text = tr("Color del volumen")
	scl.tooltip_text = tr("Color del lateral de la extrusión (si no, el de la cara)")
	scl.add_theme_font_size_override("font_size", 11)
	grid.add_child(scl)
	_labels.append(scl)
	var sc_row := HBoxContainer.new()
	sc_row.add_theme_constant_override("separation", 4)
	_use_side_col = CheckButton.new()
	_use_side_col.name = "Blend_use_side_color"
	_use_side_col.focus_mode = Control.FOCUS_NONE
	_use_side_col.toggled.connect(func(on: bool) -> void: _commit("blend_use_side_color", on))
	sc_row.add_child(_use_side_col)
	_side_col = ColorPickerButton.new()
	_side_col.name = "Blend_side_color"
	_side_col.custom_minimum_size = Vector2(44, 22)
	_side_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_col.focus_mode = Control.FOCUS_NONE
	_side_col.color_changed.connect(func(c: Color) -> void:
		if not _use_side_col.button_pressed:
			_use_side_col.set_pressed_no_signal(true)
			_commit("blend_use_side_color", true)   # elegir color = activarlo
		_commit("blend_side_color", c))
	sc_row.add_child(_side_col)
	grid.add_child(sc_row)
	_rows["blend_side_color"] = [scl, sc_row]
	# Sombra proyectada del 3D falso (2026-12-11)
	_shadow_card = _card(vb, tr("SOMBRA"))
	var sgrid := GridContainer.new()
	sgrid.columns = 2
	sgrid.add_theme_constant_override("h_separation", 6)
	sgrid.add_theme_constant_override("v_separation", 4)
	_shadow_card.add_child(sgrid)
	var shl := Label.new()
	shl.text = tr("Sombra")
	shl.add_theme_font_size_override("font_size", 11)
	sgrid.add_child(shl)
	_labels.append(shl)
	var sh_row := HBoxContainer.new()
	sh_row.add_theme_constant_override("separation", 4)
	_shadow_on = CheckButton.new()
	_shadow_on.name = "Blend_shadow"
	_shadow_on.focus_mode = Control.FOCUS_NONE
	_shadow_on.tooltip_text = tr("Sombra de todo el volumen 3D sobre el fondo")
	_shadow_on.toggled.connect(func(on: bool) -> void: _commit("blend_shadow", on))
	sh_row.add_child(_shadow_on)
	_shadow_col = ColorPickerButton.new()
	_shadow_col.name = "Blend_shadow_color"
	_shadow_col.custom_minimum_size = Vector2(44, 22)
	_shadow_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shadow_col.focus_mode = Control.FOCUS_NONE
	_shadow_col.edit_alpha = false
	_shadow_col.tooltip_text = tr("Color de la sombra")
	_shadow_col.color_changed.connect(func(c: Color) -> void: _preview("blend_shadow_color", c))
	_shadow_col.popup_closed.connect(func() -> void: _commit("blend_shadow_color", _shadow_col.color))
	sh_row.add_child(_shadow_col)
	sgrid.add_child(sh_row)
	_sh_op = _num(sgrid, "blend_shadow_opacity", "Opacidad", 0, 100, 1, " %")
	_sh_x = _num(sgrid, "blend_shadow_x", "Despl. X", -500, 500, 1, " px")
	_sh_y = _num(sgrid, "blend_shadow_y", "Despl. Y", -500, 500, 1, " px")
	_sh_blur = _num(sgrid, "blend_shadow_blur", "Desenfoque", 0, 200, 1, " px")
	# Acciones
	var abox := _card(vb, tr("ACCIONES"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	abox.add_child(row)
	for it in [["Reverse", "⇄ " + tr("Invertir"), "Invertir el orden de la cadena (C → B → A)"],
			["Expand", "⊞ " + tr("Expandir"), "Convertir los pasos en figuras normales"],
			["Release", "⊟ " + tr("Soltar"), "Quitar la fusión: deja los objetos sueltos"]]:
		var b := Button.new()
		b.name = String(it[0])
		b.text = String(it[1])
		b.tooltip_text = tr(String(it[2]))
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 24)
		b.add_theme_font_size_override("font_size", 11)
		var id := String(it[0])
		b.pressed.connect(func() -> void: _action(id))
		TPS.fit_text(b)
		row.add_child(b)
		_actions.append(b)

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

func _num(grid: GridContainer, prop: String, text: String, lo: float, hi: float, step: float, suffix: String) -> NF:
	var l := Label.new()
	l.text = tr(text)
	l.add_theme_font_size_override("font_size", 11)
	grid.add_child(l)
	_labels.append(l)
	var nf := NF.new("", suffix, lo, hi, step)
	nf.name = "Blend_" + prop.trim_prefix("blend_")
	nf.decimals = 0
	nf.custom_minimum_size = Vector2(90, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# arrastrar = vista previa en vivo; al soltar, un paso de deshacer
	nf.value_changed.connect(func(v: float) -> void:
		if nf.get("_is_dragging"):
			_preview(prop, v)
		else:
			_commit(prop, v))
	nf.drag_ended.connect(func() -> void: _commit(prop, nf.value))
	nf.live_typing = true
	nf.live_value.connect(func(v: float) -> void: _preview(prop, v))
	grid.add_child(nf)
	_rows[prop] = [l, nf]
	return nf

func _preview(prop: String, value) -> void:
	var g := blend()
	if g == null or _syncing:
		return
	if not _live_orig.has(prop):
		_live_orig[prop] = BlendScript.read_prop(g, prop)
	BlendScript.write_prop(g, prop, value)   # sin historial (se rehace al momento)
	_info.text = _summary(g)

func _commit(prop: String, value) -> void:
	if _syncing:
		return
	var g := blend()
	if g == null:
		return
	if _live_orig.has(prop):
		BlendScript.write_prop(g, prop, _live_orig[prop])   # el deshacer parte de aquí
		_live_orig.erase(prop)
	if BlendScript.read_prop(g, prop) == value or (value is float and is_equal_approx(float(BlendScript.read_prop(g, prop)), value)):
		BlendScript.rebuild(g)
		sync()
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.apply(prop, value)
	sync()

func _apply_quick_preset(patch: Dictionary) -> void:
	var g := blend()
	if g == null:
		return
	var next := patch.duplicate(true)
	next["mode"] = "steps"
	if not BlendScript.is_single_blend(g):
		for k in ["offset_x", "offset_y", "end_scale", "end_rotation", "front_on_top", "use_end_color"]:
			next.erase(k)
	BlendScript.set_params(g, next)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("refresh"):
		ic.refresh()
	sync()

func _action(id: String) -> void:
	var g := blend()
	var pm := get_node_or_null("/root/PluginManager")
	if g == null or pm == null or pm.api == null:
		return
	match id:
		"Reverse":
			pm.api.reverse_blend(g)
		"Expand":
			pm.api.expand_blend(g)
			pm.api.select([g])   # ya es un grupo normal: el panel se cierra
		"Release":
			var loose: Array = BlendScript.keys(g)
			pm.api.release_blend(g)
			pm.api.select(loose)   # quedan seleccionados los objetos sueltos
	sync()

func _summary(g: Node2D) -> String:
	var k: Array = BlendScript.keys(g)
	var n := 0
	for c in g.get_children():
		if c.has_meta(&"_vol_tint"):
			n += (c.get_meta(&"_vol_tint")["steps"] as Array).size()
		elif c.has_method("step_count"):
			n += c.step_count()
		elif c.has_meta(BlendScript.STEP_META) and not c.has_meta(&"_blend_shadow"):
			n += 1
	var guide := tr(" · con guía") if BlendScript.spine_of(g) != null else ""
	return (tr("%d objetos · %d pasos%s") if k.size() != 1 else tr("%d objeto · %d pasos%s")) % [k.size(), n, guide]

## Rendimiento (clic / soltar sobre figuras): sincronizar SOLO si el panel se
## ve, y como mucho UNA vez por fotograma. Antes cada cambio de selección
## reconstruía los cuatro paneles nuevos aunque estuvieran ocultos (~170 ms
## por clic). Oculto, se sincroniza al mostrarse (visibility_changed).
var _sync_pending := false

func _sync_soon() -> void:
	if _sync_pending or not is_visible_in_tree():
		return
	_sync_pending = true
	(func() -> void:
		_sync_pending = false
		if is_inside_tree() and is_visible_in_tree():
			sync()).call_deferred()

func sync() -> void:
	if not is_inside_tree():
		return
	var g := blend()
	_syncing = true
	for b in _actions:
		(b as Button).disabled = g == null
	if g == null:
		_info.text = tr("Selecciona una fusión (clic derecho ▸ «Crear fusión» con dos o más figuras).")
		_syncing = false
		_apply_theme()
		return
	var mode := String(BlendScript.read_prop(g, "blend_step_mode"))
	for k in _mode_buttons:
		(_mode_buttons[k] as Button).set_pressed_no_signal(k == mode)
	_steps.set_value_silent(float(BlendScript.read_prop(g, "blend_steps")))
	_spacing.set_value_silent(float(BlendScript.read_prop(g, "blend_spacing")))
	_orient.set_pressed_no_signal(bool(BlendScript.read_prop(g, "blend_orient")))
	_rot_scale.set_pressed_no_signal(BlendScript.read_prop(g, "blend_rot_scale") == true)
	var em := String(BlendScript.read_prop(g, "blend_ease"))
	for i in _ease.item_count:
		if String(_ease.get_item_metadata(i)) == em:
			_ease.select(i)
	_bend.set_value_silent(float(BlendScript.read_prop(g, "blend_bend")))
	_mid.set_value_silent(float(BlendScript.read_prop(g, "blend_mid_scale")))
	_perc.set_pressed_no_signal(String(BlendScript.read_prop(g, "blend_color_space")) != "rgb")
	var is_single := BlendScript.is_single_blend(g)
	_off_x.set_value_silent(float(BlendScript.read_prop(g, "blend_offset_x")))
	_off_y.set_value_silent(float(BlendScript.read_prop(g, "blend_offset_y")))
	_end_scale.set_value_silent(float(BlendScript.read_prop(g, "blend_end_scale")))
	_end_rot.set_value_silent(float(BlendScript.read_prop(g, "blend_end_rotation")))
	_end_op.set_value_silent(float(BlendScript.read_prop(g, "blend_end_opacity")))
	_front_top.set_pressed_no_signal(bool(BlendScript.read_prop(g, "blend_front_on_top")))
	_use_end_col.set_pressed_no_signal(bool(BlendScript.read_prop(g, "blend_use_end_color")))
	var ec_v = BlendScript.read_prop(g, "blend_end_color")
	if ec_v is Color:
		_end_col.color = ec_v
	_use_side_col.set_pressed_no_signal(bool(BlendScript.read_prop(g, "blend_use_side_color")))
	var sd_v = BlendScript.read_prop(g, "blend_side_color")
	if sd_v is Color:
		_side_col.color = sd_v
	_shadow_on.set_pressed_no_signal(bool(BlendScript.read_prop(g, "blend_shadow")))
	var sc_v = BlendScript.read_prop(g, "blend_shadow_color")
	if sc_v is Color:
		_shadow_col.color = sc_v
	_sh_op.set_value_silent(float(BlendScript.read_prop(g, "blend_shadow_opacity")))
	_sh_x.set_value_silent(float(BlendScript.read_prop(g, "blend_shadow_x")))
	_sh_y.set_value_silent(float(BlendScript.read_prop(g, "blend_shadow_y")))
	_sh_blur.set_value_silent(float(BlendScript.read_prop(g, "blend_shadow_blur")))
	(_shadow_card.get_parent().get_parent() as Control).visible = is_single
	var sh_on := _shadow_on.button_pressed
	for sk2 in ["blend_shadow_opacity", "blend_shadow_x", "blend_shadow_y", "blend_shadow_blur"]:
		for n2 in _rows[sk2]:
			(n2 as Control).modulate.a = 1.0 if sh_on else 0.45
	_shadow_col.disabled = not sh_on
	for sk in ["blend_offset_x", "blend_offset_y", "blend_end_scale", "blend_end_rotation", "blend_end_opacity", "blend_front_on_top", "blend_end_color", "blend_side_color"]:
		for n in _rows[sk]:
			(n as Control).visible = is_single
	for n in _rows["blend_mid_scale"]:
		(n as Control).visible = not is_single
	for n in _rows["blend_steps"]:
		(n as Control).visible = mode == "steps"
	for n in _rows["blend_spacing"]:
		(n as Control).visible = mode == "distance"
	for n in _rows["blend_orient"]:
		(n as Control).visible = BlendScript.spine_of(g) != null
	_info.text = _summary(g)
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
	for k in _mode_buttons:
		TPS.style_toggle(_mode_buttons[k], (_mode_buttons[k] as Button).button_pressed)
	for pc in _cards:
		TPS.style_card(pc)
	for b in _actions:
		TPS.style_action(b)
