# =============================================================================
# RUTA: res://script_gdscript/ui/panel_smart_fill.gd
# PANEL «RELLENO INTELIGENTE» (0.3.3): con qué se pinta (color, degradado,
# patrón o textura, varios colores), qué huecos se saltan y las acciones sobre
# toda la página. Se abre con su herramienta. Los ajustes se recuerdan.
# Se construye la PRIMERA vez que se abre (no cuesta nada al arrancar).
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const Settings = preload("res://script_gdscript/shapes/paths/path_settings.gd")
const ToolScript = preload("res://script_gdscript/tools/smart_fill_tool.gd")
const PatternMenu = preload("res://script_gdscript/ui/panels/patterns/pattern_menu.gd")

## [clave, nombre corto, dibujo, ayuda]
const KINDS := [["color", "Color", "paint_solid", "Color"], ["gradient", "Degradado", "paint_linear", "Degradado"],
	["pattern", "Patrón", "pattern", "Patrón o textura"], ["palette", "Varios", "palette", "Varios colores"]]
const MODES := [["auto", "Automático"], ["exact", "Exacto (sin huecos)"], ["small", "Pequeño"], ["medium", "Mediano"],
	["large", "Grande"], ["custom", "A medida"]]
const GRADS := [["linear", "Lineal"], ["radial", "Radial"], ["conic", "Cónico"], ["reflected", "Reflejado"]]
const HARMONIES := [["analogous", "Análogos"], ["complementary", "Complementarios"], ["triadic", "Triádicos"],
	["tetradic", "Cuatro colores"], ["monochromatic", "Monocromáticos"]]

var _title: Label
var _icon: TextureRect
var _info: Label
var _body: VBoxContainer
var _labels: Array = []
var _actions: Array = []
var _pickers: Array = []
var _kinds := {}
var _rows := {}            # clave → [etiqueta, control]
var _swatches: HBoxContainer
var _built := false
var _syncing := false
var _pending := false

func _ready() -> void:
	name = "smartfill"
	custom_minimum_size = Vector2(290, 0)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)
	var cc := get_node_or_null("/root/ColorCore")
	if cc:
		cc.changed.connect(func(_f, _s, _t) -> void: _soon())
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		hm.history_changed.connect(func(_a, _b, _c, _d) -> void: _soon())
	visibility_changed.connect(func() -> void:
		if visible:
			sync())
	if is_visible_in_tree():
		sync()

func _tool() -> Node:
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	var t = cv.get("current_tool") if cv else null
	return t if t is ToolScript else null

# ── construcción ─────────────────────────────────────────────────────────────
func _build() -> void:
	_built = true
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, TPS.PAD)
	add_child(m)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	m.add_child(_body)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	_body.add_child(head)
	_icon = TextureRect.new()
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	head.add_child(_icon)
	_title = Label.new()
	_title.text = "Relleno inteligente"
	head.add_child(_title)
	_info = Label.new()
	_info.name = "Info"
	_info.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	TPS.hint(_info)
	_body.add_child(_info)
	var row := HBoxContainer.new()
	row.name = "Kinds"
	row.add_theme_constant_override("separation", 2)
	_body.add_child(row)
	for k in KINDS:
		var b := Button.new()
		b.name = "Kind_" + String(k[0])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.text = String(k[1])
		b.tooltip_text = String(k[3])
		b.accessibility_name = String(k[3])
		b.add_theme_font_size_override("font_size", 11)
		TPS.tile(b)
		b.clip_text = false   # cada una, lo que pida su nombre («Degradado» no cabía en un cuarto)
		b.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		b.pressed.connect(_put.bind("fill_kind", k[0]))
		row.add_child(b)
		_kinds[k[0]] = b
	var g := _fields("Paint")
	_picker(g, "base", "Color")
	_picker(g, "fill_from", "Desde")
	_picker(g, "fill_to", "Hasta")
	_option(g, "fill_grad", "Tipo", GRADS)
	_number(g, "fill_angle", "Ángulo", 0, 360, "°")
	var pl := _label(g, "Patrón")
	var pb := PatternMenu.button(String(Settings.value("fill_pattern")), func(id: String) -> void: _put("fill_pattern", id))
	pb.name = "SF_fill_pattern"
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.custom_minimum_size.x = 110
	g.add_child(pb)
	_rows["fill_pattern"] = [pl, pb]
	_number(g, "fill_scale", "Tamaño", 10, 500, " %")
	_option(g, "fill_harmony", "Armonía", HARMONIES)
	var sl := _label(g, "Colores")
	_swatches = HBoxContainer.new()
	_swatches.name = "Swatches"
	_swatches.add_theme_constant_override("separation", 3)
	g.add_child(_swatches)
	_rows["swatches"] = [sl, _swatches]
	var h := _fields("Zones")
	_option(h, "fill_mode", "Huecos", MODES)
	_rows["fill_mode"][1].tooltip_text = "Hasta qué hueco entre líneas se considera cerrado. El dibujo no se toca."
	_number(h, "fill_gap", "Hueco máximo", 0, 200, " px")
	_switch(h, "fill_screen", "Medir en la pantalla", "El hueco se mide como se ve: al acercar el zoom se saltan huecos más pequeños")
	_switch(h, "fill_show", "Ver las zonas", "Tiñe las zonas sin pintar y marca los huecos que se saltan")
	var acts := HBoxContainer.new()
	acts.name = "Actions"
	acts.add_theme_constant_override("separation", TPS.ROW_GAP)
	_body.add_child(acts)
	_action(acts, "FillAll", "Rellenar todas", "Pinta todas las zonas que faltan en la página", func() -> void:
		var t := _tool()
		if t:
			t.fill_all())
	_action(acts, "CloseGaps", "Cerrar huecos", "Alarga las líneas del dibujo hasta juntarlas en los huecos marcados", func() -> void:
		var t := _tool()
		var pm := get_node_or_null("/root/PluginManager")
		if t and pm:
			pm.api.close_gaps({"map": t.map()}))

## Filas de «nombre · control», sin título: los nombres ya lo dicen todo.
func _fields(id: String) -> GridContainer:
	var grid := GridContainer.new()
	grid.name = id
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", TPS.ROW_GAP)
	_body.add_child(grid)
	return grid

func _label(grid: GridContainer, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 96
	grid.add_child(l)
	_labels.append(l)
	return l

func _option(grid: GridContainer, key: String, text: String, items: Array) -> void:
	var l := _label(grid, text)
	var ob := OptionButton.new()
	ob.name = "SF_" + key
	ob.accessibility_name = text
	ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.custom_minimum_size.x = 130
	ob.fit_to_longest_item = false
	ob.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for it in items:
		ob.add_item(String(it[1]))
		ob.set_item_metadata(ob.item_count - 1, it[0])
	ob.item_selected.connect(func(i: int) -> void: _put(key, ob.get_item_metadata(i)))
	grid.add_child(ob)
	_rows[key] = [l, ob]

func _number(grid: GridContainer, key: String, text: String, lo: float, hi: float, unit: String) -> void:
	var l := _label(grid, text)
	var nf := NF.new("", unit, lo, hi, 1.0)
	nf.name = "SF_" + key
	nf.decimals = 1
	nf.custom_minimum_size = Vector2(110, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nf.live_typing = true
	for sig in ["value_changed", "live_value"]:
		nf.connect(sig, func(v: float) -> void: _put(key, v, false))
	grid.add_child(nf)
	_rows[key] = [l, nf]

func _switch(grid: GridContainer, key: String, text: String, tip: String) -> void:
	var l := _label(grid, text)
	var cb := CheckButton.new()
	cb.name = "SF_" + key
	cb.accessibility_name = text
	cb.tooltip_text = tip
	cb.focus_mode = Control.FOCUS_NONE
	cb.size_flags_horizontal = Control.SIZE_SHRINK_END
	cb.toggled.connect(func(on: bool) -> void: _put(key, on))
	grid.add_child(cb)
	_rows[key] = [l, cb]

func _picker(grid: GridContainer, key: String, text: String) -> void:
	var l := _label(grid, text)
	var cp := ColorPickerButton.new()
	cp.name = "SF_" + key
	cp.accessibility_name = text
	cp.custom_minimum_size = Vector2(110, 22)
	cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cp.color_changed.connect(func(c: Color) -> void:
		if _syncing:
			return
		if key == "base":
			var cc := get_node_or_null("/root/ColorCore")
			if cc:
				cc.set_color(c, "fill")
		else:
			_put(key, c, false))
	grid.add_child(cp)
	_pickers.append(cp)
	_rows[key] = [l, cp]

func _action(parent: Control, id: String, text: String, tip: String, cb: Callable) -> void:
	var b := Button.new()
	b.name = id
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = TPS.ROW_H
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	parent.add_child(b)
	_actions.append(b)

# ── cambios ──────────────────────────────────────────────────────────────────
func _put(key: String, v: Variant, whole: bool = true) -> void:
	if _syncing:
		return
	Settings.store(key, v)
	var t := _tool()
	if t:
		t.refresh()
	if whole:
		sync()
	else:
		_soon()

func _soon() -> void:
	if _pending or not is_visible_in_tree():
		return
	_pending = true
	(func() -> void:
		_pending = false
		if is_inside_tree() and is_visible_in_tree():
			sync()).call_deferred()

func _summary() -> String:
	var t := _tool()
	if t == null:
		return tr("Elige el cubo y haz clic dentro de una zona cerrada por líneas.")
	if not t.map_changed.is_connected(_soon):
		t.map_changed.connect(_soon)
	if t.is_preparing():
		return tr("Preparando el dibujo…")
	var map: Dictionary = t.map()
	if map.is_empty():
		return ""
	var zones: Array = ToolScript.S.Map.visible_faces(map)
	if zones.is_empty():
		return tr("No hay zonas cerradas en esta página.")
	var done := zones.filter(func(i: int) -> bool: return ToolScript.S.fill_on(map, i) != null).size()
	return tr("Zonas: %d · pintadas: %d · huecos que se saltan: %d") % [zones.size(), done, (map["links"] as Array).size()]

func sync() -> void:
	if not is_inside_tree():
		return
	if not _built:
		_build()
	_syncing = true
	var kind := String(Settings.value("fill_kind"))
	for k in _kinds:
		(_kinds[k] as Button).set_pressed_no_signal(k == kind)
	var shown := {"base": kind in ["color", "palette"], "fill_from": kind == "gradient", "fill_to": kind == "gradient",
		"fill_grad": kind == "gradient", "fill_angle": kind == "gradient" and String(Settings.value("fill_grad")) != "radial",
		"fill_pattern": kind == "pattern", "fill_scale": kind == "pattern", "fill_harmony": kind == "palette", "swatches": kind == "palette",
		"fill_gap": String(Settings.value("fill_mode")) == "custom", "fill_screen": not String(Settings.value("fill_mode")) in ["auto", "exact"]}
	for k in shown:
		for n in _rows[k]:
			(n as Control).visible = shown[k]
	var cc := get_node_or_null("/root/ColorCore")
	for k in _rows:
		var n: Control = _rows[k][1]
		if n is ColorPickerButton:
			var c: Color = (cc.fill_color if cc else Color.WHITE) if k == "base" else Settings.value(k)
			if not (n as ColorPickerButton).color.is_equal_approx(c):
				(n as ColorPickerButton).color = c
		elif n is OptionButton:
			for i in (n as OptionButton).item_count:
				if (n as OptionButton).get_item_metadata(i) == Settings.value(k):
					(n as OptionButton).select(i)
		elif n is CheckButton:
			(n as CheckButton).set_pressed_no_signal(bool(Settings.value(k)))
		elif n.has_method("set_value_silent"):
			n.set_value_silent(float(Settings.value(k)))
	if kind == "palette":
		_show_swatches()
	var tall := get_combined_minimum_size().y
	_info.text = _summary()
	var can_act := _tool() != null
	for b in _actions:
		(b as Button).disabled = not can_act
	if can_act and not _tool().is_preparing():
		(_actions[1] as Button).disabled = (_tool().map().get("links", []) as Array).is_empty()
	_syncing = false
	_apply_theme()
	if size.y > get_combined_minimum_size().y or tall != get_combined_minimum_size().y:
		TPS.shrink(self)

func _show_swatches() -> void:
	var list: Array = ToolScript.palette()
	while _swatches.get_child_count() > list.size():
		var last := _swatches.get_child(_swatches.get_child_count() - 1)
		_swatches.remove_child(last)
		last.queue_free()
	while _swatches.get_child_count() < list.size():
		var p := Panel.new()
		p.custom_minimum_size = Vector2(18, 18)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_swatches.add_child(p)
	for i in list.size():
		var sb := ProUIStyle.flat(list[i], 4, ProUIStyle.col("BORDER"))
		sb.set_border_width_all(1)
		(_swatches.get_child(i) as Panel).add_theme_stylebox_override("panel", sb)

func _apply_theme() -> void:
	if not _built:
		return
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_info)
	_icon.texture = ProUIStyle.icon("res://icon/UI/fill-color.svg", ProUIStyle.col("ICON_PRIMARY"), TPS.icon_px(16))
	for l in _labels:
		TPS.style_text(l)
	for k in KINDS:
		var b: Button = _kinds[k[0]]
		TPS.style_toggle(b, b.button_pressed)
		b.icon = _kind_icon(String(k[2]), ProUIStyle.col("PANEL_TEXT"), TPS.icon_px(18))
	for cp in _pickers:
		var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 8, ProUIStyle.col("BORDER"), 8, 8)
		sb.set_border_width_all(1)
		(cp as ColorPickerButton).get_popup().add_theme_stylebox_override("panel", sb)
	for b in _actions:
		TPS.style_action(b)

static var _icons := {}
static func _kind_icon(id: String, color: Color, px: int) -> Texture2D:
	var key := "%s|%s|%d" % [id, color.to_html(), px]
	if _icons.has(key):
		return _icons[key]
	var c := "#" + color.to_html(false)
	var frame := '<rect x="2.6" y="2.6" width="12.8" height="12.8" rx="2.6" fill="none" stroke="%s" stroke-width="1.3"/>' % c
	var body := ""
	match id:
		"paint_solid":
			body = '<rect x="2" y="2" width="14" height="14" rx="3"/>'
		"paint_linear":
			body = '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s" stop-opacity="0"/></linearGradient></defs>' % [c, c]
			body += '<rect x="2.6" y="2.6" width="12.8" height="12.8" rx="2.6" fill="url(#g)"/>' + frame
		"pattern":
			body = frame
			for y in 3:
				for x in 3:
					body += '<circle cx="%.1f" cy="%.1f" r="1.1"/>' % [5.4 + x * 3.6, 5.4 + y * 3.6]
		"palette":
			for i in 4:
				body += '<rect x="%.1f" y="%.1f" width="6.4" height="6.4" rx="1.6" opacity="%.2f"/>' % [2.0 + (i % 2) * 7.6, 2.0 + floorf(i / 2.0) * 7.6, [1.0, 0.65, 0.4, 0.8][i]]
	var img := Image.new()
	img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18" fill="%s">%s</svg>' % [c, body], px / 18.0)
	_icons[key] = ImageTexture.create_from_image(img)
	return _icons[key]
