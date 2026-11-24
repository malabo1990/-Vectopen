# =============================================================================
# RUTA: res://script_gdscript/ui/components/align_panel.gd
# PANEL ALINEAR Y DISTRIBUIR, común a Smart, Modern y Pro (como Illustrator /
# Affinity / Figma):
#   · Alinear a: Selección · Página · Objeto clave (el último seleccionado, que
#     no se mueve). Se recuerda.
#   · 6 botones de alinear (horizontal | vertical).
#   · Distribuir: huecos iguales o centros iguales, en horizontal y vertical.
#   · Espaciado fijo (px): separa con esa distancia exacta (también 2 objetos).
#   · Cada botón se desactiva si no se puede usar con la selección actual.
# Todo pasa por InspectorCore (un paso de deshacer por acción).
# Preferencia: user://vectopen_files.cfg [align] to.
# =============================================================================
extends VBoxContainer

const PREFS_PATH := "user://vectopen_files.cfg"
const _NumField = preload("res://script_gdscript/ui/pro/pro_num_field.gd")
const ICONS := "res://icon/UI/"

const ALIGN := [
	["left", "align_left_pro.svg", "Alinear a la izquierda"],
	["center_h", "align_center_h_pro.svg", "Centrar en horizontal"],
	["right", "align_right_pro.svg", "Alinear a la derecha"],
	["top", "align_top_pro.svg", "Alinear arriba"],
	["middle", "align_center_v_pro.svg", "Centrar en vertical"],
	["bottom", "align_bottom_pro.svg", "Alinear abajo"],
]
const DIST := [
	["gaps_h", "distribute_h_pro.svg", "Huecos iguales en horizontal (3 o más)"],
	["gaps_v", "distribute_v_pro.svg", "Huecos iguales en vertical (3 o más)"],
	["centers_h", "distribute_center_h_pro.svg", "Centros a la misma distancia en horizontal (3 o más)"],
	["centers_v", "distribute_center_v_pro.svg", "Centros a la misma distancia en vertical (3 o más)"],
]
const TO := [["selection", "Selección", "Alinear con la caja de toda la selección (con un solo objeto: su página)"],
	["page", "Página", "Alinear con la página de cada objeto"],
	["key", "Objeto clave", "Alinear con el ÚLTIMO objeto seleccionado, que no se mueve"]]

var _to_btns := {}
var _align_btns: Array = []
var _dist_btns := {}
var _space_btns := {}
var _gap: Control = null
var _hint: Label = null
var _titles: Array = []
var _bars: Array = []

func _init() -> void:
	name = "AlignPanel"
	add_theme_constant_override("separation", 6)

func _ready() -> void:
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.align_to = _load_to()
		if not ic.changed.is_connected(_on_props):
			ic.changed.connect(_on_props)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme):
		tm.theme_changed.connect(_on_theme)
	_restyle()
	_refresh_enabled()

func _on_theme(_m = null) -> void:
	_restyle()

func _on_props(_p = null) -> void:
	if is_visible_in_tree():
		_refresh_enabled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_refresh_enabled()

# ── construir ────────────────────────────────────────────────────────────────
func _title(text: String) -> Label:
	var l := Label.new()
	l.text = tr(text)
	l.add_theme_font_size_override("font_size", 10)
	_titles.append(l)
	return l

func _icon_button(file: String, tip: String) -> Button:
	var b := Button.new()
	b.flat = false   # plano no dibuja el fondo del activo ni el de pasar el ratón
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(30, 26)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = tr(tip)
	b.set_meta("icon_file", file)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = false
	return b

func _bar() -> HBoxContainer:
	var pc := PanelContainer.new()
	add_child(pc)
	_bars.append(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 1)
	pc.add_child(hb)
	return hb

func _build() -> void:
	# Alinear a
	var head := HBoxContainer.new()
	head.add_child(_title("ALINEAR A"))
	add_child(head)
	var to_bar := _bar()
	var grp := ButtonGroup.new()
	for t in TO:
		var b := Button.new()
		b.name = "AlignTo_" + t[0]
		b.text = tr(t[1])
		b.tooltip_text = tr(t[2])
		b.toggle_mode = true
		b.button_group = grp
		b.flat = false   # plano no dibuja el fondo del activo ni el de pasar el ratón
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 11)
		var key: String = t[0]
		b.toggled.connect(func(on: bool) -> void:
			if on:
				_set_to(key))
		to_bar.add_child(b)
		_to_btns[key] = b
	# Alinear
	var al_bar := _bar()
	for i in ALIGN.size():
		var a: Array = ALIGN[i]
		var b := _icon_button(a[1], a[2])
		b.name = "Align_" + a[0]
		var mode: String = a[0]
		b.pressed.connect(func() -> void: _align(mode))
		al_bar.add_child(b)
		_align_btns.append(b)
		if i == 2:
			var sep := VSeparator.new()
			sep.custom_minimum_size = Vector2(6, 0)
			al_bar.add_child(sep)
	# Distribuir
	add_child(_title("DISTRIBUIR"))
	var di_bar := _bar()
	for d in DIST:
		var b := _icon_button(d[1], d[2])
		b.name = "Dist_" + d[0]
		var key2: String = d[0]
		b.pressed.connect(func() -> void: _distribute(key2))
		di_bar.add_child(b)
		_dist_btns[key2] = b
	# Espaciado fijo
	var sp := HBoxContainer.new()
	sp.add_theme_constant_override("separation", 4)
	add_child(sp)
	var lab := _title("Espacio")
	lab.add_theme_font_size_override("font_size", 11)
	sp.add_child(lab)
	_gap = _NumField.new("", "", tr("Separación exacta entre objetos, en px"))
	_gap.name = "AlignGap"
	_gap.min_value = 0.0
	_gap.max_value = 10000.0
	_gap.step = 1.0
	_gap.suffix = "px"
	_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gap.set_value_no_signal(20.0)
	sp.add_child(_gap)
	for s in [["h", "spacing_h_pro.svg", "Separar en horizontal con este espacio (2 o más)"],
			["v", "spacing_v_pro.svg", "Separar en vertical con este espacio (2 o más)"]]:
		var b := _icon_button(s[1], s[2])
		b.name = "Space_" + s[0]
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		var ax: String = s[0]
		b.pressed.connect(func() -> void: _space(ax))
		sp.add_child(b)
		_space_btns[ax] = b
	_hint = Label.new()
	_hint.name = "AlignHint"
	_hint.add_theme_font_size_override("font_size", 10)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hint)
	var cur := _load_to()
	if _to_btns.has(cur):
		_to_btns[cur].set_pressed_no_signal(true)

# ── acciones ─────────────────────────────────────────────────────────────────
func _ic() -> Node:
	return get_node_or_null("/root/InspectorCore")

func _align(mode: String) -> void:
	var ic := _ic()
	if ic:
		ic.align(mode)

func _distribute(key: String) -> void:
	var ic := _ic()
	if ic == null:
		return
	var parts := key.split("_")
	ic.distribute(parts[1], parts[0])

func _space(axis: String) -> void:
	var ic := _ic()
	if ic:
		ic.distribute(axis, "gaps", float(_gap.value))

func _set_to(key: String) -> void:
	var ic := _ic()
	if ic:
		ic.align_to = key
	var cfg := ConfigFile.new()
	cfg.load(PREFS_PATH)
	cfg.set_value("align", "to", key)
	cfg.save(PREFS_PATH)
	_refresh_enabled()

static func _load_to() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) == OK:
		var v := String(cfg.get_value("align", "to", "selection"))
		if v in ["selection", "page", "key"]:
			return v
	return "selection"

## Qué se puede usar con la selección actual, y una frase que lo explica.
func _refresh_enabled() -> void:
	if not is_instance_valid(_hint):
		return   # aún sin construir (aviso de visibilidad antes de _ready)
	var ic := _ic()
	var n: int = ic.selection().size() if ic and ic.has_method("selection") else 0
	var to: String = String(ic.align_to) if ic else "selection"
	var can_align := n >= 1 and not (to == "key" and n < 2)
	for b in _align_btns:
		b.disabled = not can_align
	for k in _dist_btns:
		_dist_btns[k].disabled = n < 3
	for k in _space_btns:
		_space_btns[k].disabled = n < 2
	if n == 0:
		_hint.text = tr("Selecciona objetos para alinearlos.")
	elif n == 1:
		_hint.text = tr("Un objeto: se alinea con su página.") if to != "key" else tr("El objeto clave necesita 2 o más objetos.")
	elif n == 2:
		_hint.text = tr("Distribuir necesita 3 o más; con 2 usa el espacio fijo.")
	else:
		_hint.text = ""
	_hint.visible = _hint.text != ""

# ── tema ─────────────────────────────────────────────────────────────────────
func _restyle() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var S = tm.Slot
	var txt: Color = tm.get_color(S.PANEL_TEXT)
	var muted: Color = tm.get_color(S.TEXT_SECONDARY)
	var dis: Color = tm.get_color(S.TEXT_DISABLED)
	var bar_bg: Color = tm.get_color(S.INPUT_BG)
	var hov: Color = tm.get_color(S.BUTTON_HOVER)
	var acc: Color = tm.get_color(S.ACCENT)
	for l in _titles:
		if is_instance_valid(l):
			l.add_theme_color_override("font_color", muted)
	if is_instance_valid(_hint):
		_hint.add_theme_color_override("font_color", muted)
	for pc in _bars:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bar_bg
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(2)
		pc.add_theme_stylebox_override("panel", sb)
	var sb_h := StyleBoxFlat.new()
	sb_h.bg_color = hov
	sb_h.set_corner_radius_all(5)
	var sb_on := StyleBoxFlat.new()
	sb_on.bg_color = acc
	# texto sobre el acento: blanco o negro, el que mejor contraste (con el acento claro del tema oscuro, el blanco no
	# llegaba a 4,5:1)
	var on_txt := Color.WHITE if _contrast(Color.WHITE, acc) >= _contrast(Color.BLACK, acc) else Color.BLACK
	sb_on.set_corner_radius_all(5)
	var empty := StyleBoxEmpty.new()
	var all_btns: Array = _align_btns + _dist_btns.values() + _space_btns.values()
	for b in all_btns:
		var f := String(b.get_meta("icon_file", ""))
		if f != "" and ResourceLoader.exists(ICONS + f):
			var tex: Texture2D = load(ICONS + f)
			b.icon = tm.make_white_icon(tex, 16) if tm.has_method("make_white_icon") else tex
		b.add_theme_color_override("icon_normal_color", txt)
		b.add_theme_color_override("icon_hover_color", txt)
		b.add_theme_color_override("icon_pressed_color", txt)
		b.add_theme_color_override("icon_disabled_color", dis)
		b.add_theme_stylebox_override("hover", sb_h)
		b.add_theme_stylebox_override("pressed", sb_h)
		b.add_theme_stylebox_override("normal", empty)
		b.add_theme_stylebox_override("disabled", empty)
		b.add_theme_stylebox_override("focus", empty)
	for k in _to_btns:
		var b: Button = _to_btns[k]
		b.add_theme_color_override("font_color", txt)
		b.add_theme_color_override("font_pressed_color", on_txt)
		b.add_theme_color_override("font_hover_pressed_color", on_txt)
		b.add_theme_stylebox_override("normal", empty)
		b.add_theme_stylebox_override("hover", sb_h)
		b.add_theme_stylebox_override("pressed", sb_on)
		b.add_theme_stylebox_override("hover_pressed", sb_on)
		b.add_theme_stylebox_override("focus", empty)
	if _gap and _gap.has_method("apply_theme"):
		_gap.apply_theme()

static func _lum(c: Color) -> float:
	return 0.2126 * pow(c.r, 2.2) + 0.7152 * pow(c.g, 2.2) + 0.0722 * pow(c.b, 2.2)

static func _contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)
