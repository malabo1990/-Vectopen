# =============================================================================
# RUTA: res://script_gdscript/ui/panel_light.gd
# PANEL «ILUMINACIÓN» (herramienta Luz ☀ de la barra): tipo de luz (botones
# del registro VectorLight.TYPE_INFO: puntual, foco, direccional, ambiente…
# los tipos futuros salen solos) y todos sus parámetros, y la SOMBRA.
#   · Con una luz seleccionada: edita ESA luz (InspectorCore: en vivo y con
#     deshacer).
#   · Sin luz seleccionada: ajusta la PRÓXIMA luz (LightTool.settings).
# Las filas que no aplican al tipo (alcance en «ambiente», apertura fuera del
# foco…) se ocultan.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const FxIcons = preload("res://script_gdscript/ui/panels/effects/fx_icons.gd")
const LightScript = preload("res://script_gdscript/shapes/vector_light.gd")
const LightToolScript = preload("res://script_gdscript/tools/LightTool.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")

## clave → [etiqueta, tipo, min, max, paso, sufijo, escala, condición de tipo]
const ROWS := [
	["color", "Color", "color"],
	["energy", "Intensidad", "num", 0, 1600, 5, "%", 100.0],
	["radius", "Alcance", "num", 4, 20000, 5, " px", 1.0, "radius"],
	["angle", "Dirección", "num", -180, 180, 1, "°", 1.0, "angle"],
	["height", "Altura", "num", 0, 100, 1, "%", 100.0, "shadows"],
	["cone", "Apertura", "num", 5, 170, 1, "°", 1.0, "cone"],
	["length", "Longitud de la luz", "num", 1, 20000, 5, " px", 1.0, "length"],
	["pattern", "Patrón", "option", LightScript.PATTERNS, null, null, null, null, "pattern"],
	["falloff", "Borde duro", "num", 0, 100, 1, "%", 100.0, "radius"],
	["mode", "Mezcla", "option", [["add", "Sumar (aclara)"], ["mix", "Mezclar"], ["sub", "Restar (oscurece)"]]],
	["page_only", "Solo su página", "check"],
	["group_only", "Solo su grupo", "check", null, null, null, null, null, "in_group"],
	["targets_only", "Solo objetos elegidos", "check"],
]
const SHADOW_ROWS := [
	["shadows", "Proyectar sombras", "check"],
	["shadow_color", "Color de sombra", "color"],
	["shadow_length", "Longitud", "num", 0, 5000, 5, " px", 1.0],
	["shadow_soft", "Difuminado", "num", 0, 100, 1, "%", 100.0],
	["shadow_fade", "Desvanecer", "num", 0, 100, 1, "%", 100.0],
]
## Glifo de cada tipo en su botón.
const TYPE_GLYPH := {"point": "●", "spot": "◣", "directional": "➚", "ambient": "◌", "line": "━", "gobo": "▦"}

var _title: Label
var _hint: Label
var _type_buttons := {}
var _ctrls := {}
var _rows := {}           # clave → fila (para ocultar)
var _labels: Array = []
var _sections: Array = []
var _syncing := false
var _cards: Array = []
var _reset: Button
var _targets_label: Label
var _pick_btn: Button
## Luz a la que se le están eligiendo objetos (modo «Elegir en el lienzo»).
var _pick_light: Node = null

func _on_pick_targets() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	var sm := get_node_or_null("/root/SelectionManager")
	if _pick_light == null:
		var l := selected_light()
		if l == null:
			return
		_pick_light = l
		if sm and sm.has_method("clear"):
			sm.clear()
		_sync_from(_pick_light.params())
		return
	# «Listo»: los seleccionados (sin luces) pasan a ser los objetos elegidos
	var l: Node = _pick_light
	_pick_light = null
	if not is_instance_valid(l):
		sync()
		return
	var ids: Array = []
	for n in (ic.selection() if ic else []):
		if is_instance_valid(n) and String(n.get_meta("shape_type", "")) != "light":
			ids.append(LightScript.uid_of(n))
	var before: Dictionary = {"targets": l.lamp_targets.duplicate(), "targets_only": l.lamp_targets_only}
	var after: Dictionary = {"targets": ids, "targets_only": not ids.is_empty()}
	var apply_t := func(d: Dictionary) -> void:
		if is_instance_valid(l):
			l.lamp_targets = d["targets"]
			l.lamp_targets_only = d["targets_only"]
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		hm.register_action("Luz · objetos elegidos")
		hm.add_do(apply_t.bind(after))
		hm.add_undo(apply_t.bind(before))
		hm.commit()
	apply_t.call(after)
	if sm and sm.has_method("select"):
		sm.select(l)
	sync()

func _ready() -> void:
	name = "light"
	custom_minimum_size = Vector2(290, 0)
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.changed.connect(func(_p) -> void:
			# al SELECCIONAR una luz, su panel se abre (también en Smart)
			if selected_light() != null and not visible:
				var ge := get_node_or_null("/root/GlobalEvents")
				if ge and ge.has_method("emit_safe"):
					ge.emit_safe("request_tool_panel", "light")
				if not visible:
					visible = true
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

## Margen que el panel deja siempre libre hasta el borde inferior.
const BOTTOM_GAP := 16.0
var _scroll: ScrollContainer
var _content: VBoxContainer
var _type_title: Label
var _shadow_body: Control
var _shadow_fold: Button

func _build() -> void:
	# Compacto: cabecera de una línea, tipos en UNA fila de iconos, filas de
	# 22 px, Sombra plegable y altura limitada (con desplazamiento interior)
	# para no llegar nunca al borde inferior de la ventana.
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	m.add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	_title = Label.new()
	_title.text = tr("Iluminación")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_reset = Button.new()
	_reset.name = "Reset"
	_reset.text = "↺"
	_reset.tooltip_text = tr("Restablecer: valores de fábrica (luz seleccionada o próxima luz)")
	_reset.focus_mode = Control.FOCUS_NONE
	_reset.custom_minimum_size = Vector2(26, 22)
	_reset.add_theme_font_size_override("font_size", 13)
	_reset.pressed.connect(reset_to_defaults)
	head.add_child(_reset)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 10)
	outer.add_child(_hint)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	_scroll.add_child(vb)
	_content = vb
	# tarjeta Tipo: una fila de iconos
	var tbox := _card(vb, tr("TIPO DE LUZ"))
	_type_title = _sections[-1]
	var types := HBoxContainer.new()
	types.name = "Types"
	types.add_theme_constant_override("separation", 4)
	tbox.add_child(types)
	for t in LightScript.TYPES:
		var b := Button.new()
		b.name = "Type_" + t
		b.text = TYPE_GLYPH.get(t, "•")
		b.tooltip_text = tr(String(LightScript.TYPE_INFO[t]["label"]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(func() -> void: _put("type", t))
		types.add_child(b)
		_type_buttons[t] = b
	var lbox := _card(vb, tr("LUZ"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	lbox.add_child(grid)
	for spec in ROWS:
		_add_row(grid, spec)
	# OBJETOS ELEGIDOS: elegirlos en el lienzo (Mayús: varios) y «Listo»
	var trow := HBoxContainer.new()
	trow.name = "TargetsRow"
	trow.add_theme_constant_override("separation", 6)
	lbox.add_child(trow)
	_targets_label = Label.new()
	_targets_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_targets_label.add_theme_font_size_override("font_size", 10)
	_targets_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels.append(_targets_label)
	trow.add_child(_targets_label)
	_pick_btn = Button.new()
	_pick_btn.name = "PickTargets"
	_pick_btn.focus_mode = Control.FOCUS_NONE
	_pick_btn.custom_minimum_size = Vector2(0, 22)
	_pick_btn.add_theme_font_size_override("font_size", 11)
	_pick_btn.tooltip_text = tr("Elige en el lienzo los objetos que alumbra esta luz (Mayús: varios) y pulsa «Listo». Los demás no se iluminan ni dan sombra con ella.")
	_pick_btn.pressed.connect(_on_pick_targets)
	trow.add_child(_pick_btn)
	_rows["__targets"] = [trow]
	# tarjeta Sombra (plegable desde su título)
	var sbox := _card(vb, tr("SOMBRA"))
	var stitle: Label = _sections[-1]
	_shadow_fold = Button.new()
	_shadow_fold.name = "ShadowFold"
	_shadow_fold.flat = true
	_shadow_fold.focus_mode = Control.FOCUS_NONE
	_shadow_fold.text = "▾"
	_shadow_fold.tooltip_text = tr("Plegar / desplegar")
	_shadow_fold.custom_minimum_size = Vector2(20, 16)
	var srow := HBoxContainer.new()
	stitle.reparent(srow)
	stitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(_shadow_fold)
	sbox.add_child(srow)
	sbox.move_child(srow, 0)
	var sg := GridContainer.new()
	sg.name = "Shadow"
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 8)
	sg.add_theme_constant_override("v_separation", 4)
	sbox.add_child(sg)
	_shadow_body = sg
	_shadow_fold.pressed.connect(func() -> void:
		sg.visible = not sg.visible
		_shadow_fold.text = "▾" if sg.visible else "▸"
		_fit.call_deferred())
	for spec in SHADOW_ROWS:
		_add_row(sg, spec)
	_rows["__shadow_title"] = [sbox.get_parent().get_parent()]
	get_viewport().size_changed.connect(func() -> void: _fit.call_deferred())
	vb.minimum_size_changed.connect(func() -> void: _fit.call_deferred())
	visibility_changed.connect(func() -> void:
		if visible:
			_fit.call_deferred())

## Altura: la del contenido, pero sin pasar del borde inferior (BOTTOM_GAP);
## lo que no cabe se desplaza dentro del panel.
func _fit() -> void:
	if not is_inside_tree() or _scroll == null or _content == null:
		return
	var want := _content.get_combined_minimum_size().y
	# Acoplado DENTRO de otro panel que ya se desplaza (inspector Modern /
	# Pro): todo el contenido a la vista, sin una segunda barra dentro (el
	# botón central y la rueda movían la de fuera y no la de dentro).
	var outer: Node = get_parent()
	while outer and not (outer is ScrollContainer):
		outer = outer.get_parent()
	if outer:
		_scroll.custom_minimum_size.y = want
		size.y = 0.0
		reset_size()
		return
	var top := global_position.y
	var head_h := _scroll.global_position.y - top
	var avail := get_viewport_rect().size.y - top - head_h - BOTTOM_GAP - 8.0
	_scroll.custom_minimum_size.y = clampf(want, 80.0, maxf(avail, 80.0))
	size.y = 0.0   # que se ajuste al mínimo
	reset_size()

## Tarjeta con título (devuelve su caja interior).
func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.name = "Card_" + title.replace(" ", "_")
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

## «Restablecer»: valores de fábrica (manteniendo el tipo).
func reset_to_defaults() -> void:
	var l := selected_light()
	var d: Dictionary = LightScript.DEFAULTS
	if l:
		var ic := get_node_or_null("/root/InspectorCore")
		var hm := get_node_or_null("/root/HistoryManager")
		var before: Dictionary = l.params()
		var after := before.duplicate()
		after.merge(d, true)
		var apply_p := func(p: Dictionary) -> void:
			if is_instance_valid(l):
				l.set_params(p)
		if hm:
			hm.register_action("Luz · restablecer")
			hm.add_do(apply_p.bind(after))
			hm.add_undo(apply_p.bind(before))
			hm.commit()
		apply_p.call(after)
		if ic and ic.has_method("_sync_selection"):
			ic.call_deferred("_sync_selection")
	else:
		var t := String(LightToolScript.settings.get("type", "point"))
		LightToolScript.settings = d.duplicate()
		LightToolScript.settings["type"] = t
	sync()

func _add_row(grid: GridContainer, spec: Array) -> void:
	var key: String = spec[0]
	var l := Label.new()
	l.text = tr(String(spec[1]))
	l.add_theme_font_size_override("font_size", 11)
	grid.add_child(l)
	_labels.append(l)
	var c: Control
	match String(spec[2]):
		"num":
			var nf := NF.new("", String(spec[6]), float(spec[3]), float(spec[4]), float(spec[5]))
			nf.decimals = 0
			nf.custom_minimum_size = Vector2(76, 22)
			var k_scale: float = spec[7]
			# Arrastrar el número: vista previa en cada movimiento (sin
			# historial: antes cada píxel era un paso de deshacer con todos sus
			# procesos → 50-160 ms por fotograma) y UN paso al soltar.
			nf.value_changed.connect(func(v: float) -> void:
				if nf.get("_is_dragging"):
					_preview(key, v / k_scale)
				else:
					_put(key, v / k_scale))
			nf.drag_ended.connect(func() -> void: _put(key, nf.value / k_scale))
			# tiempo real mientras se escribe (la sombra y la luz siguen al número)
			nf.live_typing = true
			nf.live_value.connect(func(v: float) -> void: _preview(key, v / k_scale))
			c = nf
		"color":
			var cp := ColorPickerButton.new()
			cp.custom_minimum_size = Vector2(76, 22)
			cp.edit_alpha = key == "shadow_color"
			# rueda de color: vista previa mientras se elige, un paso al cerrar
			cp.color_changed.connect(func(col: Color) -> void: _preview(key, col))
			cp.popup_closed.connect(func() -> void: _put(key, cp.color))
			c = cp
		"check":
			var cb := CheckButton.new()
			cb.focus_mode = Control.FOCUS_NONE
			cb.toggled.connect(func(on: bool) -> void: _put(key, on))
			c = cb
		"option":
			var ob := OptionButton.new()
			ob.focus_mode = Control.FOCUS_NONE
			for it in spec[3]:
				ob.add_item(tr(String(it[1])))
				ob.set_item_metadata(ob.item_count - 1, it[0])
			ob.item_selected.connect(func(i: int) -> void: _put(key, ob.get_item_metadata(i)))
			c = ob
	c.name = "Light_" + key
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(c)
	_ctrls[key] = c
	_rows[key] = [l, c]

## Luz seleccionada (una sola) o null.
func selected_light() -> Node:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return null
	var sel: Array = ic.selection()
	if sel.size() == 1 and is_instance_valid(sel[0]) and String(sel[0].get_meta("shape_type", "")) == "light":
		return sel[0]
	return null

## Vista previa sin historial (se escribe un número): se guarda el valor de
## antes para que el paso de deshacer vaya desde él.
var _live_orig := {}

func _preview(key: String, value) -> void:
	var l := selected_light()
	if l == null or _syncing:
		return
	var prop := "lamp_" + key
	if not _live_orig.has(key) or _live_orig[key][0] != l.get_instance_id():
		_live_orig[key] = [l.get_instance_id(), l.get(prop)]
	l.set(prop, value)

func _put(key: String, value) -> void:
	if _syncing:
		return
	# patrón «Imagen…»: primero elegir la imagen (cancelar = sin cambios)
	if key == "pattern" and str(value) == "image":
		_pick_gobo_image()
		return
	var l := selected_light()
	if l and _live_orig.has(key):
		if _live_orig[key][0] == l.get_instance_id():
			l.set("lamp_" + key, _live_orig[key][1])   # el historial parte de aquí
		_live_orig.erase(key)
	if l and l.get("lamp_" + key) == value:
		return   # nada cambió (p. ej. cerrar la rueda sin tocar): sin paso de deshacer
	if l:
		var ic := get_node_or_null("/root/InspectorCore")
		ic.apply("lamp_" + key, value)
	else:
		LightToolScript.settings[key] = value
	if key == "type":
		_sync_from(_current())

## Imagen propia del gobo: su brillo hace de máscara.
func _pick_gobo_image() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.title = tr("Imagen para el gobo (blanco = pasa la luz)")
	fd.add_filter("*.png, *.jpg, *.jpeg, *.webp", tr("Imágenes"))
	fd.file_selected.connect(func(path: String) -> void:
		_put("gobo_path", path)
		_put_raw("pattern", "image")
		fd.queue_free())
	fd.canceled.connect(func() -> void:
		fd.queue_free()
		_sync_from(_current()))
	add_child(fd)
	fd.popup_centered(Vector2i(800, 600))

## Como _put, sin el atajo del diálogo de imagen.
func _put_raw(key: String, value) -> void:
	var l := selected_light()
	if l:
		var ic := get_node_or_null("/root/InspectorCore")
		ic.apply("lamp_" + key, value)
	else:
		LightToolScript.settings[key] = value

## Valores mostrados: los de la luz elegida o los de la próxima luz.
func _current() -> Dictionary:
	var l := selected_light()
	return l.params() if l else LightToolScript.settings.duplicate()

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
	_sync_from(_current())

func _sync_from(p: Dictionary) -> void:
	_syncing = true
	var l := selected_light()
	if is_instance_valid(_pick_light):
		l = _pick_light
		p = _pick_light.params()
	_hint.text = tr("Editando la luz seleccionada.") if l else tr("Clic en el lienzo para colocar una luz; arrastra para darle alcance y dirección.")
	if is_instance_valid(_pick_light):
		_hint.text = tr("Selecciona en el lienzo los objetos que alumbra esta luz (Mayús: varios) y pulsa «Listo».")
	var t := String(p.get("type", "point"))
	for k in _type_buttons:
		(_type_buttons[k] as Button).set_pressed_no_signal(k == t)
	if _type_title:
		_type_title.text = "%s · %s" % [tr("TIPO DE LUZ"), tr(String(LightScript.TYPE_INFO.get(t, {}).get("label", ""))).to_upper()]
	var info: Dictionary = LightScript.TYPE_INFO.get(t, {})
	for spec in ROWS + SHADOW_ROWS:
		var key: String = spec[0]
		var c: Control = _ctrls[key]
		var v = p.get(key)
		match String(spec[2]):
			"num":
				if v != null:
					(c as NF).set_value_silent(float(v) * float(spec[7]))
			"color":
				if v is Color:
					(c as ColorPickerButton).color = v
			"check":
				(c as CheckButton).set_pressed_no_signal(v == true)
			"option":
				var ob := c as OptionButton
				for i in ob.item_count:
					if str(ob.get_item_metadata(i)) == str(v):
						ob.select(i)
		# filas que no aplican al tipo
		var cond: String = String(spec[8]) if spec.size() > 8 else ""
		var row_visible := cond == "" or bool(info.get(cond, false))
		if cond == "in_group":
			# «Solo su grupo»: solo si la luz elegida está dentro de un grupo
			row_visible = l != null and l.has_method("light_group") and l.light_group() != null
		for n in _rows[key]:
			(n as Control).visible = row_visible
	# objetos elegidos
	var nt: int = (p.get("targets", []) as Array).size()
	var picking := is_instance_valid(_pick_light)
	for n in _rows["__targets"]:
		(n as Control).visible = l != null
	if _pick_btn:
		var ic2 := get_node_or_null("/root/InspectorCore")
		var nsel := 0
		if picking and ic2:
			for n2 in ic2.selection():
				if is_instance_valid(n2) and String(n2.get_meta("shape_type", "")) != "light":
					nsel += 1
		_pick_btn.text = (tr("Listo (%d)") % nsel) if picking else tr("Elegir en el lienzo")
		_targets_label.text = tr("Ninguno elegido: alumbra toda la página") if nt == 0 else (tr("%d objetos elegidos") % nt)
	var sh := bool(info.get("shadows", false))
	for key in ["shadows", "shadow_color", "shadow_length", "shadow_soft", "shadow_fade"]:
		for n in _rows[key]:
			(n as Control).visible = sh
	for n in _rows["__shadow_title"]:
		(n as Control).visible = sh
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_hint)
	for l in _labels:
		TPS.style_text(l)
	for l in _sections:
		TPS.style_section_label(l)
	for k in _type_buttons:
		var b := _type_buttons[k] as Button
		TPS.style_toggle(b, b.button_pressed)
		var tex := FxIcons.icon("light_" + String(k), ProUIStyle.col("ICON_PRIMARY"), TPS.icon_px(17))
		if tex:
			b.icon = tex
			b.text = ""
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.expand_icon = false
	for pc in _cards:
		TPS.style_card(pc)
	if _reset:
		TPS.style_action(_reset)
