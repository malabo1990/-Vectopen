# =============================================================================
# RUTA: res://script_gdscript/ui/panel_repeat.gd
# PANEL «REPETIR» (0.3.3). Se abre solo al seleccionar una repetición y edita
# la seleccionada: modo (cuadrícula, radial, espejo, trazado, disperso), las
# medidas de ese modo, la progresión del primero al último y la variación al
# azar. Los campos salen de repeat.gd (FIELDS): solo se ven los del modo
# actual. Arrastrar un número = vista previa y un paso de deshacer al soltar.
# Se construye la PRIMERA vez que se abre (no cuesta nada al arrancar).
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const RepeatScript = preload("res://script_gdscript/shapes/repeat.gd")

## Interruptores: [clave, etiqueta, modos].
const SWITCHES := [
	["flip_cols", "Voltear columnas alternas", ["grid"]], ["flip_rows", "Voltear filas alternas", ["grid"]],
	["orient", "Girar las copias", ["radial", "path"]], ["corners", "Adaptar a las esquinas", ["path"]],
]
const PROGRESS := ["end_scale", "end_rotation", "end_opacity"]
const RANDOM := ["jitter_pos", "jitter_rot", "jitter_scale", "seed"]

var _title: Label
var _info: Label
var _body: VBoxContainer
var _labels: Array = []
var _sections: Array = []
var _cards: Array = []
var _actions: Array = []
var _modes := {}
var _nf := {}        # clave → [etiqueta, campo]
var _sw := {}        # clave → [etiqueta, interruptor]
var _by: OptionButton
var _by_label: Label
var _built := false
var _syncing := false
var _live_orig := {}
var _auto_opened := false
var _sync_pending := false

func _ready() -> void:
	name = "repeat"
	custom_minimum_size = Vector2(290, 0)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic:
		ic.changed.connect(_on_inspector)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)
	visibility_changed.connect(func() -> void:
		if visible:
			sync())
	if is_visible_in_tree():
		sync()

func _on_inspector(_p = null) -> void:
	var g := current()
	if g != null and not visible:
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_method("emit_safe"):
			ge.emit_safe("request_tool_panel", "repeat")
		if not visible:
			visible = true
		_auto_opened = true
	elif g == null and visible and _auto_opened:
		visible = false   # se abrió por la selección: se cierra con ella
		_auto_opened = false
	_sync_soon()

## La repetición seleccionada (o la que contiene lo seleccionado), o null.
func current() -> Node2D:
	var ic := get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic else []
	return RepeatScript.repeat_of(sel[0]) if sel.size() == 1 and is_instance_valid(sel[0]) else null

# ── construcción ────────────────────────────────────────────────────────────
func _build() -> void:
	_built = true
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	m.add_child(_body)
	_title = Label.new()
	_title.text = tr("Repetir")
	_body.add_child(_title)
	_info = Label.new()
	_info.name = "Info"
	_info.add_theme_font_size_override("font_size", 10)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_info)
	var row := HBoxContainer.new()
	row.name = "Modes"
	row.add_theme_constant_override("separation", 4)
	_body.add_child(row)
	for id in RepeatScript.MODES:
		var b := Button.new()
		b.name = "Mode_" + id
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = tr(String(RepeatScript.MODE_LABELS[id]))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(0, 30)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _commit("mode", id))
		row.add_child(b)
		_modes[id] = b
	var grid := _card(tr("Disposición"))
	_by_label = _label(grid, "Repartir")
	_by = OptionButton.new()
	_by.name = "Repeat_path_mode"
	_by.focus_mode = Control.FOCUS_NONE
	_by.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for it in [["count", "Número de copias"], ["distance", "Cada cierta distancia"]]:
		_by.add_item(tr(String(it[1])))
		_by.set_item_metadata(_by.item_count - 1, it[0])
	_by.item_selected.connect(func(i: int) -> void: _commit("path_mode", _by.get_item_metadata(i)))
	grid.add_child(_by)
	for k in RepeatScript.FIELDS:
		if not (k in PROGRESS or k in RANDOM):
			_num(grid, k)
	for s in SWITCHES:
		_switch(grid, String(s[0]), String(s[1]))
	var pg := _card(tr("Del primero al último"))
	for k in PROGRESS:
		_num(pg, k)
	var rg := _card(tr("Variación al azar"))
	for k in RANDOM:
		_num(rg, k)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 4)
	_body.add_child(acts)
	for it in [["Shuffle", "Otra semilla", "Otra distribución con los mismos ajustes"],
			["Expand", "Expandir", "Convertir las copias en objetos normales"],
			["Release", "Soltar", "Quitar la repetición: deja el original suelto"]]:
		var b := Button.new()
		b.name = String(it[0])
		b.text = tr(String(it[1]))
		b.tooltip_text = tr(String(it[2]))
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 24)
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(_action.bind(String(it[0])))
		acts.add_child(b)
		_actions.append(b)

func _card(title: String) -> GridContainer:
	var pc := PanelContainer.new()
	_body.add_child(pc)
	_cards.append(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pc.add_child(v)
	var l := Label.new()
	l.text = title
	v.add_child(l)
	_sections.append(l)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	return grid

func _label(grid: GridContainer, text: String) -> Label:
	var l := Label.new()
	l.text = tr(text)
	l.add_theme_font_size_override("font_size", 11)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(l)
	_labels.append(l)
	return l

func _num(grid: GridContainer, k: String) -> void:
	var f: Array = RepeatScript.FIELDS[k]
	var l := _label(grid, String(f[0]))
	var nf := NF.new("", String(f[4]), float(f[1]), float(f[2]), float(f[3]))
	nf.name = "Repeat_" + k
	nf.decimals = 1
	nf.custom_minimum_size = Vector2(110, 22)
	nf.value_changed.connect(func(v: float) -> void:
		if nf.get("_is_dragging"):
			_preview(k, v)
		else:
			_commit(k, v))
	nf.drag_ended.connect(func() -> void: _commit(k, nf.value))
	nf.live_typing = true
	nf.live_value.connect(func(v: float) -> void: _preview(k, v))
	grid.add_child(nf)
	_nf[k] = [l, nf]

func _switch(grid: GridContainer, k: String, text: String) -> void:
	var l := _label(grid, text)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cb := CheckButton.new()
	cb.name = "Repeat_" + k
	cb.focus_mode = Control.FOCUS_NONE
	cb.size_flags_horizontal = Control.SIZE_SHRINK_END
	cb.toggled.connect(func(on: bool) -> void: _commit(k, on))
	grid.add_child(cb)
	_sw[k] = [l, cb]

# ── iconos de los modos: dibujados con el propio motor ───────────────────────
static var _icons := {}
static func mode_icon(mode: String, color: Color, px := 18) -> Texture2D:
	var key := "%s|%s|%d" % [mode, color.to_html(), px]
	if _icons.has(key):
		return _icons[key]
	var c := "#" + color.to_html(false)
	var body := ""
	match mode:
		"grid":
			for y in 3:
				for x in 3:
					body += '<rect x="%d" y="%d" width="4" height="4" rx="1"/>' % [2 + x * 5.5, 2 + y * 5.5]
		"radial":
			for i in 8:
				var q := Vector2(9, 9) + Vector2.UP.rotated(TAU * i / 8.0) * 6.6
				body += '<circle cx="%.2f" cy="%.2f" r="1.9"/>' % [q.x, q.y]
		"mirror":
			body = '<path d="M7 4 L7 14 L1.5 14 Z"/><path d="M11 4 L11 14 L16.5 14 Z" opacity="0.55"/><rect x="8.5" y="1.5" width="1" height="15"/>'
		"path":
			body = '<path d="M2 14 C6 0 12 18 16 4" fill="none" stroke="%s" stroke-width="1"/>' % c
			for q in [Vector2(2.4, 13.4), Vector2(6.3, 8.2), Vector2(11.4, 9.6), Vector2(15.6, 4.4)]:
				body += '<circle cx="%.2f" cy="%.2f" r="2"/>' % [q.x, q.y]
		"scatter":
			for q in [Vector3(4, 4, 2), Vector3(10.5, 3, 1.5), Vector3(15, 7.5, 1.9), Vector3(8.5, 9, 2.1), Vector3(3, 12, 1.6), Vector3(13, 14, 2.1), Vector3(7.5, 15.3, 1.4)]:
				body += '<circle cx="%.2f" cy="%.2f" r="%.2f"/>' % [q.x, q.y, q.z]
	var img := Image.new()
	img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18" fill="%s">%s</svg>' % [c, body], px / 18.0)
	_icons[key] = ImageTexture.create_from_image(img)
	return _icons[key]

# ── cambios ─────────────────────────────────────────────────────────────────
func _preview(k: String, value) -> void:
	var g := current()
	if g == null or _syncing:
		return
	if not _live_orig.has(k):
		_live_orig[k] = RepeatScript.read_prop(g, "repeat_" + k)
	RepeatScript.write_prop(g, "repeat_" + k, value)
	_info.text = _summary(g)

func _commit(k: String, value) -> void:
	var g := current()
	if _syncing or g == null:
		return
	var prop := "repeat_" + k
	if _live_orig.has(k):
		RepeatScript.write_prop(g, prop, _live_orig[k])   # el deshacer parte de aquí
		_live_orig.erase(k)
	var now = RepeatScript.read_prop(g, prop)
	if not (now == value or (value is float and is_equal_approx(float(now), value))):
		var ic := get_node_or_null("/root/InspectorCore")
		# desde un original (dentro del grupo) el cambio es de su repetición
		if ic and ic.selection() == [g]:
			ic.apply(prop, value)
		else:
			RepeatScript.set_params(g, {k: RepeatScript.clean(k, value)})
	sync()

func _action(id: String) -> void:
	var g := current()
	var pm := get_node_or_null("/root/PluginManager")
	if g == null or pm == null or pm.api == null:
		return
	match id:
		"Shuffle":
			pm.api.repeat_set(g, {"seed": (int(RepeatScript.params(g)["seed"]) + 1) % 100000})
		"Expand":
			pm.api.expand_repeat(g)
			pm.api.select([g])
		"Release":
			pm.api.select(pm.api.release_repeat(g))
	sync()

func _summary(g: Node2D) -> String:
	var n := RepeatScript.sources(g).size()
	var total := RepeatScript.copies(g).size() + n
	var s := tr("%d objetos en total") % total
	if String(RepeatScript.params(g)["mode"]) == "path" and RepeatScript.guide_of(g) == null:
		s = tr("Falta el trazado: selecciona el objeto y una línea, y elige «Repetir».")
	return s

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
	if not _built:
		_build()
	var g := current()
	_syncing = true
	for b in _actions + _modes.values():
		(b as Button).disabled = g == null
	if g == null:
		_info.text = tr("Selecciona un objeto y elige «Repetir» en el clic derecho.")
	else:
		var p := RepeatScript.params(g)
		var mode := String(p["mode"])
		for id in _modes:
			(_modes[id] as Button).set_pressed_no_signal(id == mode)
		var by_dist := String(p["path_mode"]) == "distance"
		_by.select(1 if by_dist else 0)
		_by.visible = mode == "path"
		_by_label.visible = _by.visible
		var guided := RepeatScript.guide_of(g) != null
		for k in _nf:
			var on: bool = mode in RepeatScript.FIELDS[k][5]
			if mode == "path" and k in ["count", "spacing"]:
				on = (k == "spacing") == by_dist
			if mode == "scatter" and guided and k in ["area_w", "area_h"]:
				on = false   # la zona es la figura guía
			_nf[k][0].visible = on
			_nf[k][1].visible = on
			_nf[k][1].set_value_silent(float(p[k]))
		for s in SWITCHES:
			for n in _sw[s[0]]:
				(n as Control).visible = mode in s[2]
			(_sw[s[0]][1] as CheckButton).set_pressed_no_signal(bool(p[s[0]]))
		(_actions[0] as Button).visible = mode == "scatter" or RANDOM.any(func(k) -> bool: return k != "seed" and float(p[k]) > 0.0)
		_info.text = _summary(g)
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	if not _built:
		return
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_info)
	for l in _labels:
		TPS.style_text(l)
	for l in _sections:
		TPS.style_section_label(l)
	for id in _modes:
		TPS.style_toggle(_modes[id], (_modes[id] as Button).button_pressed)
		(_modes[id] as Button).icon = mode_icon(id, ProUIStyle.col("PANEL_TEXT"), TPS.icon_px(18))
	for pc in _cards:
		TPS.style_card(pc)
	for b in _actions:
		TPS.style_action(b)
