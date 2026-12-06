# =============================================================================
# RUTA: res://script_gdscript/ui/panel_mesh.gd
# PANEL «DEGRADADO DE MALLA» (herramienta de malla de la barra): crear / quitar
# la malla de la figura seleccionada, columnas y filas (se conservan forma y
# colores), estilos de color (Suave, Esquinas, Brillo) y el COLOR del punto
# elegido en el lienzo. Todo con deshacer.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const MF = preload("res://script_gdscript/shapes/mesh_fill.gd")
const Tool = preload("res://script_gdscript/tools/MeshFillTool.gd")
const PRESETS := [["soft", "Suave"], ["corners", "Esquinas"], ["glow", "Brillo"]]

var _title: Label
var _icon: TextureRect
var _hint: Label
var _labels: Array = []
var _cards: Array = []
var _heads: Array = []
var _actions: Array = []
var _preset_btns := {}
var _nf_cols: Control
var _nf_rows: Control
var _cp: ColorPickerButton
var _point_card: Control
var _btn_create: Button
var _btn_remove: Button
var _syncing := false
var _cp_before := Color()
var _point_hint: Label

func _ready() -> void:
	name = "mesh"
	custom_minimum_size = Vector2(290, 0)
	_build()
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		for sig in ["selection_changed", "object_style_changed"]:
			if ge.has_signal(sig):
				ge.connect(sig, func(_a = null) -> void: _sync_soon())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	visibility_changed.connect(func() -> void:
		if visible:
			sync())
	_apply_theme()
	sync()

func _build() -> void:
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	m.add_child(outer)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	outer.add_child(head)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(16, 16)
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_icon)
	_title = Label.new()
	_title.text = tr("Degradado de malla")
	head.add_child(_title)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 10)
	outer.add_child(_hint)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	outer.add_child(acts)
	_btn_create = _action(acts, "Crear malla", "Crea una malla de color sobre la figura seleccionada", _create)
	_btn_create.name = "CreateMesh"
	_btn_remove = _action(acts, "Quitar malla", "Quita la malla: vuelve el relleno de antes", _remove)
	_btn_remove.name = "RemoveMesh"
	# rejilla
	var grid_card := _card(outer, "Rejilla")
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 4)
	grid_card.add_child(g)
	_nf_cols = _num(g, "Columnas", "cols")
	_nf_rows = _num(g, "Filas", "rows")
	var pl := Label.new()
	pl.text = tr("Estilo de color")
	pl.add_theme_font_size_override("font_size", 11)
	_labels.append(pl)
	grid_card.add_child(pl)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 4)
	grid_card.add_child(prow)
	for pr in PRESETS:
		var b := Button.new()
		b.name = "Preset_" + String(pr[0])
		b.text = tr(String(pr[1]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 24
		b.add_theme_font_size_override("font_size", 11)
		var key: String = pr[0]
		b.pressed.connect(func() -> void: _apply_preset(key))
		prow.add_child(b)
		_preset_btns[key] = b
	# punto elegido
	_point_card = _card(outer, "Color del punto")
	_point_hint = Label.new()
	_point_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_point_hint.add_theme_font_size_override("font_size", 10)
	_point_card.add_child(_point_hint)
	var pr2 := HBoxContainer.new()
	pr2.add_theme_constant_override("separation", 8)
	_point_card.add_child(pr2)
	var cl := Label.new()
	cl.text = tr("Color")
	cl.custom_minimum_size.x = 112
	cl.add_theme_font_size_override("font_size", 11)
	_labels.append(cl)
	pr2.add_child(cl)
	_cp = ColorPickerButton.new()
	_cp.name = "PointColor"
	_cp.custom_minimum_size = Vector2(90, 22)
	_cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cp.edit_alpha = true
	_cp.pressed.connect(func() -> void: _cp_before = _cp.color)
	_cp.color_changed.connect(_on_point_color_live)
	_cp.popup_closed.connect(_on_point_color_done)
	pr2.add_child(_cp)

func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.name = "Card_" + title.replace(" ", "_")
	parent.add_child(pc)
	_cards.append(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	pc.add_child(v)
	var l := Label.new()
	l.text = tr(title)
	l.add_theme_font_size_override("font_size", TPS.SECTION_FONT)
	v.add_child(l)
	_heads.append(l)
	return v

func _action(parent: Control, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = tr(text)
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 28
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	parent.add_child(b)
	_actions.append(b)
	return b

func _num(g: GridContainer, label: String, key: String) -> Control:
	var l := Label.new()
	l.text = tr(label)
	l.custom_minimum_size.x = 112
	l.add_theme_font_size_override("font_size", 11)
	g.add_child(l)
	_labels.append(l)
	var nf := NF.new("", "", 2.0, 12.0, 1.0)
	nf.name = "Num_" + key
	nf.decimals = 0
	nf.custom_minimum_size = Vector2(90, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nf.value_changed.connect(func(v: float) -> void:
		if not nf.get("_is_dragging"):
			_set_grid(key, int(roundf(v))))
	nf.drag_ended.connect(func() -> void: _set_grid(key, int(roundf(nf.value))))
	g.add_child(nf)
	return nf

# ── acciones ─────────────────────────────────────────────────────────────────
func _target() -> Node2D:
	return Tool.target(get_tree())

func _create() -> void:
	var n := _target()
	if n == null:
		return
	Tool.create_on(n, get_tree())
	# la herramienta de malla para editar los puntos en el lienzo
	var c := get_tree().get_first_node_in_group("_vectopen_canvas")
	if c and c.has_method("switch_tool"):
		c.switch_tool("mesh")
	sync()

func _remove() -> void:
	var n := _target()
	if n == null or not MF.has(n):
		return
	Tool.commit(n, MF.of(n), {}, "Quitar degradado de malla", get_tree())
	Tool.selected = -1
	sync()

func _set_grid(key: String, v: int) -> void:
	if _syncing:
		return
	if key == "cols":
		Tool.cols = v
	else:
		Tool.rows = v
	var n := _target()
	if n and MF.has(n):
		var d := MF.of(n)
		if int(d["cols"]) != Tool.cols or int(d["rows"]) != Tool.rows:
			Tool.commit(n, d, MF.resample(d, Tool.cols, Tool.rows), "Rejilla de malla", get_tree())
			Tool.selected = -1
	_redraw_canvas()

func _apply_preset(key: String) -> void:
	Tool.preset = key
	var n := _target()
	if n and MF.has(n):
		var d := MF.copy(MF.of(n))
		var base: Color = n.get("fill_color") if "fill_color" in n else Color(0.3, 0.5, 0.9)
		if base.a <= 0.0:
			base = Color(0.3, 0.5, 0.9)
		var cs := PackedColorArray()
		var cn := int(d["cols"])
		var rn := int(d["rows"])
		for j in rn:
			for i in cn:
				cs.append(MF.preset_color(base, float(i) / (cn - 1), float(j) / (rn - 1), key))
		d["colors"] = cs
		Tool.commit(n, MF.of(n), d, "Estilo de malla", get_tree())
	sync()

func _on_point_color_live(col: Color) -> void:
	var n := _target()
	if _syncing or n == null or not MF.has(n) or Tool.selected < 0:
		return
	var d := MF.copy(MF.of(n))
	var cs: PackedColorArray = d["colors"]
	if Tool.selected < cs.size():
		cs[Tool.selected] = col
		d["colors"] = cs
		MF.set_mesh(n, d)
		_redraw_canvas()

func _on_point_color_done() -> void:
	var n := _target()
	if n == null or not MF.has(n) or Tool.selected < 0:
		return
	var after := MF.copy(MF.of(n))
	var before := MF.copy(after)
	var cs: PackedColorArray = before["colors"]
	if Tool.selected < cs.size() and cs[Tool.selected] != _cp_before:
		cs[Tool.selected] = _cp_before
		before["colors"] = cs
		Tool.commit(n, before, after, "Color de punto de malla", get_tree())

func _redraw_canvas() -> void:
	var c := get_tree().get_first_node_in_group("_vectopen_canvas")
	if c:
		c.queue_redraw()
		var ov = c.get("_tool_overlay")
		if is_instance_valid(ov):
			ov.queue_redraw()

# ── sincronizar ──────────────────────────────────────────────────────────────
var _pending := false

func _sync_soon() -> void:
	if _pending or not is_visible_in_tree():
		return
	_pending = true
	(func() -> void:
		_pending = false
		if is_inside_tree() and is_visible_in_tree():
			sync()).call_deferred()

func sync() -> void:
	if not is_inside_tree():
		return
	_syncing = true
	var n := _target()
	var has := n != null and MF.has(n)
	if n == null:
		_hint.text = tr("Selecciona una figura (o un trazado cerrado) para darle un degradado de malla.")
	elif not has:
		_hint.text = tr("Pulsa «Crear malla» o haz clic dentro de la figura con esta herramienta.")
	else:
		_hint.text = tr("Clic en un punto para elegirlo (su color, abajo); arrástralo para curvar el color.")
	_btn_create.disabled = n == null or has
	_btn_remove.disabled = not has
	var d := MF.of(n) if has else {}
	(_nf_cols as NF).set_value_silent(float(d.get("cols", Tool.cols)))
	(_nf_rows as NF).set_value_silent(float(d.get("rows", Tool.rows)))
	for k in _preset_btns:
		(_preset_btns[k] as Button).set_pressed_no_signal(k == Tool.preset)
	var sel_ok: bool = has and Tool.selected >= 0 and Tool.selected < (d["colors"] as PackedColorArray).size()
	_point_card.get_parent().visible = has
	_cp.disabled = not sel_ok
	_point_hint.text = tr("También sirve el color de relleno del inspector o la ventana de color.") if sel_ok else tr("Haz clic en un punto de la malla (doble clic = elegir su color al momento).")
	if sel_ok:
		_cp.color = (d["colors"] as PackedColorArray)[Tool.selected]
	_syncing = false
	_apply_theme()

## Abre el selector de color del punto elegido (doble clic en el lienzo).
func open_point_color() -> void:
	sync()
	if _cp.disabled:
		return
	_cp_before = _cp.color
	var pp := _cp.get_popup()
	pp.reset_size()
	var at := _cp.get_screen_position() + Vector2(0, _cp.size.y + 4)
	var scr := DisplayServer.screen_get_size()
	at.x = clampf(at.x, 4.0, scr.x - pp.size.x - 4.0)
	at.y = clampf(at.y, 4.0, scr.y - pp.size.y - 4.0)
	pp.position = Vector2i(at)
	pp.popup()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_hint)
	if _icon:
		_icon.texture = ProUIStyle.icon("res://icon/UI/menu/mesh_gradient.svg", ProUIStyle.col("ICON_PRIMARY"), TPS.icon_px(16))
	for l in _labels:
		TPS.style_text(l)
	if _point_hint:
		TPS.style_muted(_point_hint)
	if _cp:
		# ventana del selector con fondo opaco (sin él se veía el panel detrás)
		var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 8, ProUIStyle.col("BORDER"), 8, 8)
		sb.set_border_width_all(1)
		_cp.get_popup().add_theme_stylebox_override("panel", sb)
	for l in _heads:
		TPS.style_section_label(l)
	for pc in _cards:
		TPS.style_card(pc)
	for b in _actions:
		TPS.style_action(b)
	for k in _preset_btns:
		var b: Button = _preset_btns[k]
		TPS.style_toggle(b, b.button_pressed)
