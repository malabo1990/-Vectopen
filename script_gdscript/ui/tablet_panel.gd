# =============================================================================
# RUTA: res://script_gdscript/ui/tablet_panel.gd
# Pestaña «Tableta» del panel Teclado y ratón: ajustes de la tableta gráfica
# (Wacom, Huion, XP-Pen…) sin el programa del fabricante. Los datos y la
# lógica están en el autoload TabletManager; aquí solo la interfaz:
#   · qué tableta hay y la marca;
#   · lápiz en vivo (presión del sistema → corregida, inclinación, goma);
#   · curva de presión con gráfica y zona de prueba para dibujar;
#   · botones laterales, punta de goma y (Windows) modo del controlador.
# (2026-12-13)
# =============================================================================
extends VBoxContainer

var _tm: Node
var _box: VBoxContainer
var _dev_label: Label
var _brand_opt: OptionButton
var _live: Label
var _bar_raw: ProgressBar
var _bar_map: ProgressBar
var _graph: Control
var _feel_opt: OptionButton
var _s_gamma: HSlider
var _s_thr: HSlider
var _s_full: HSlider
var _v_gamma: Label
var _v_thr: Label
var _v_full: Label
var _btn_opts: Dictionary = {}     # botón → OptionButton
var _btn_lamps: Dictionary = {}    # botón → Label
var _eraser_opt: OptionButton
var _driver_opt: OptionButton
var _pad: Control
var _strokes: Array = []           # [[Vector2, float]...]
var _syncing := false
var _warn: Label
var _hz_times: Array = []
var _stroke_raw: Array = []
## Tamaño de letra de todo el panel (Smart: 10 px, a petición del usuario).
var font_px: int = ProUIStyle.FONT_SIZE

func _ready() -> void:
	var th := Theme.new()
	th.default_font_size = font_px
	theme = th
	_tm = get_node_or_null("/root/TabletManager")
	_build()
	if _tm:
		_tm.pen_sample.connect(_on_sample)
		_tm.pen_button.connect(_on_button)
		_tm.settings_changed.connect(_sync)
		_tm.devices_changed.connect(_refresh_device)
	visibility_changed.connect(_on_visibility)
	_sync()
	if _tm:
		_tm.refresh_devices()

## Con el panel abierto, cada evento del lápiz llega suelto (como con el
## pincel): sin esto Godot junta los de cada fotograma (~60 Hz) y la zona de
## prueba y los Hz no reflejaban lo que da de verdad la tableta.
var _prev_accum = null

func _on_visibility() -> void:
	if is_visible_in_tree():
		if _tm:
			_tm.refresh_devices()
		if _prev_accum == null:
			_prev_accum = Input.use_accumulated_input
			Input.use_accumulated_input = false
	elif _prev_accum != null:
		Input.use_accumulated_input = bool(_prev_accum)
		_prev_accum = null

func _exit_tree() -> void:
	if _prev_accum != null:
		Input.use_accumulated_input = bool(_prev_accum)
		_prev_accum = null

# ══════════════════════════════ CONSTRUCCIÓN ═════════════════════════════════
func _build() -> void:
	_box = self
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	var intro := _text(_intro_text(), true)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# — Tableta —
	_section("TABLETA")
	_dev_label = _text("")
	_dev_label.name = "TabletDevice"
	_dev_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := _row("Marca")
	_brand_opt = OptionButton.new()
	_brand_opt.name = "TabletBrand"
	for i in _tm.BRANDS.size() if _tm else 0:
		_brand_opt.add_item(tr(String(_tm.BRAND_NAMES[_tm.BRANDS[i]])), i)
	_brand_opt.item_selected.connect(func(i: int) -> void:
		if _syncing: return
		_tm.brand = _tm.BRANDS[i]
		_tm.save_settings()
		_refresh_device())
	_fit(row, _brand_opt)

	# — En vivo —
	_section("LÁPIZ AHORA")
	_live = _text("Pasa el lápiz por la tableta.")
	_live.name = "TabletLive"
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	_box.add_child(brow)
	_bar_raw = _bar("Presión que da el sistema")
	brow.add_child(_bar_raw)
	_bar_map = _bar("Presión que usa Vectopen (corregida)")
	brow.add_child(_bar_map)

	# — Curva —
	_section("CURVA DE PRESIÓN")
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	_box.add_child(crow)
	_graph = Control.new()
	_graph.name = "TabletCurve"
	_graph.custom_minimum_size = Vector2(150, 150)
	_graph.tooltip_text = tr("Horizontal: fuerza del lápiz. Vertical: presión resultante.")
	_graph.draw.connect(_draw_graph)
	crow.add_child(_graph)
	var cv := VBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.add_theme_constant_override("separation", 4)
	crow.add_child(cv)
	var fr := HBoxContainer.new()
	cv.add_child(fr)
	fr.add_child(_mklabel("Tacto"))
	_feel_opt = OptionButton.new()
	_feel_opt.name = "TabletFeel"
	_feel_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _tm:
		for i in _tm.FEELS.size():
			_feel_opt.add_item(tr(String(_tm.FEELS[i][1])), i)
	_feel_opt.add_item(tr("Personalizado"), 99)
	_feel_opt.item_selected.connect(func(i: int) -> void:
		if _syncing or _tm == null: return
		var fid := _feel_opt.get_item_id(i)
		if fid < _tm.FEELS.size():
			_tm.set_feel(String(_tm.FEELS[fid][0])))
	fr.add_child(_feel_opt)
	var r1 := _slider(cv, "Dureza", 0.3, 3.0, 0.05, "Menos = suave (poca fuerza ya da trazo grueso). Más = firme (hay que apretar).")
	_s_gamma = r1[0]; _v_gamma = r1[1]
	_s_gamma.name = "TabletGamma"
	_s_gamma.value_changed.connect(func(v: float) -> void: _set_tm("gamma", v))
	var r2 := _slider(cv, "Ignorar roces", 0.0, 30.0, 1.0, "Por debajo de esta fuerza no cuenta como presión (para tabletas que marcan al rozar).")
	_s_thr = r2[0]; _v_thr = r2[1]
	_s_thr.name = "TabletThreshold"
	_s_thr.value_changed.connect(func(v: float) -> void: _set_tm("threshold", v / 100.0))
	var r3 := _slider(cv, "Máximo con", 40.0, 100.0, 1.0, "Con esta fuerza ya se llega a la presión máxima (para no tener que apretar tanto).")
	_s_full = r3[0]; _v_full = r3[1]
	_s_full.name = "TabletFullAt"
	_s_full.value_changed.connect(func(v: float) -> void: _set_tm("full_at", v / 100.0))

	var ph := HBoxContainer.new()
	_box.add_child(ph)
	var pl := _mklabel("Prueba aquí con el lápiz:")
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(pl)
	var clr := Button.new()
	clr.text = tr("Borrar prueba")
	clr.focus_mode = Control.FOCUS_NONE
	clr.pressed.connect(func() -> void:
		_strokes.clear()
		_pad.queue_redraw())
	ph.add_child(clr)
	_pad = Control.new()
	_pad.name = "TabletPad"
	_pad.custom_minimum_size = Vector2(0, 110)
	_pad.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_pad.clip_contents = true
	_pad.gui_input.connect(_pad_input)
	_pad.draw.connect(_draw_pad)
	_box.add_child(_pad)
	_warn = _text("")
	_warn.name = "TabletWarn"
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn.visible = false
	_warn.set_meta("warn", true)

	# — Botones —
	_section("BOTONES DEL LÁPIZ")
	_text("Pulsa un botón del lápiz para ver cuál es; luego elige qué hace.", true)
	var names := {MOUSE_BUTTON_RIGHT: "Botón lateral A", MOUSE_BUTTON_MIDDLE: "Botón lateral B"}
	for bi in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		var br := _row(String(names[bi]))
		var lamp := Label.new()
		lamp.text = "●"
		lamp.tooltip_text = tr("Se ilumina al pulsar este botón")
		lamp.modulate.a = 0.25
		br.add_child(lamp)
		_btn_lamps[bi] = lamp
		var o := OptionButton.new()
		o.name = "TabletButton%d" % bi
		if _tm:
			for i in _tm.BUTTON_ACTIONS.size():
				o.add_item(tr(String(_tm.BUTTON_ACTIONS[i][1])), i)
		var b_idx: int = bi
		o.item_selected.connect(func(i: int) -> void:
			if _syncing or _tm == null: return
			_tm.button_actions[b_idx] = String(_tm.BUTTON_ACTIONS[i][0])
			_tm.save_settings())
		_fit(br, o)
		_btn_opts[bi] = o
	var er := _row("Punta de goma")
	_eraser_opt = OptionButton.new()
	_eraser_opt.name = "TabletEraser"
	_eraser_opt.add_item(tr("Borrar"), 0)
	_eraser_opt.add_item(tr("Ignorar (como la punta normal)"), 1)
	_eraser_opt.item_selected.connect(func(i: int) -> void:
		if _syncing or _tm == null: return
		_tm.eraser_mode = "erase" if i == 0 else "ignore"
		_tm.save_settings())
	_fit(er, _eraser_opt)

	# — Windows: controlador —
	if _tm and _tm.drivers().size() > 1:
		_section("SISTEMA")
		var dr := _row("Modo de tableta")
		_driver_opt = OptionButton.new()
		_driver_opt.name = "TabletDriver"
		_driver_opt.tooltip_text = tr("Wintab: el clásico de Wacom/Huion/XP-Pen. Windows Ink: el de Windows. Si la presión no funciona, prueba el otro.")
		_driver_opt.add_item(tr("Automático"))
		_driver_opt.set_item_metadata(0, "")
		for d in _tm.drivers():
			_driver_opt.add_item({"wintab": "Wintab", "winink": "Windows Ink"}.get(d, d))
			_driver_opt.set_item_metadata(_driver_opt.item_count - 1, d)
		_driver_opt.item_selected.connect(func(i: int) -> void:
			if _syncing: return
			_tm.set_driver(String(_driver_opt.get_item_metadata(i))))
		_fit(dr, _driver_opt)

	# Informe para mejorar el soporte de más modelos: abre el diálogo de
	# contacto con los datos de la tableta (se revisan antes de enviar).
	var rep := Button.new()
	rep.name = "TabletReport"
	rep.text = tr("Informar de un problema con la tableta…")
	rep.tooltip_text = tr("Prepara un informe con la marca, el modelo, el sistema y cómo responde el lápiz. Lo ves entero antes de enviarlo; nada se envía solo.")
	rep.focus_mode = Control.FOCUS_NONE
	rep.pressed.connect(func() -> void:
		var eh := get_node_or_null("/root/ErrorHandler")
		if eh and eh.has_method("open_contact"):
			eh.open_contact("tablet"))
	_box.add_child(rep)
	var reset := Button.new()
	reset.name = "TabletReset"
	reset.text = tr("Restablecer ajustes de tableta")
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		if _tm: _tm.reset_defaults())
	_box.add_child(reset)
	_restyle()

# ══════════════════════════════ AYUDANTES ════════════════════════════════════
## Qué hace falta en ESTE sistema (honesto: en macOS la presión de Huion y
## XP-Pen depende de su driver).
func _intro_text() -> String:
	var t := tr("Ajustes iguales para cualquier marca (Wacom, Huion, XP-Pen…): Vectopen lee el lápiz del sistema y aplica aquí la curva y los botones. La curva de cada pincel se suma encima.")
	match OS.get_name():
		"Linux":
			t += " " + tr("En Linux no hace falta ningún programa: el sistema ya trae el driver.")
		"Windows":
			t += " " + tr("En Windows, el modo Windows Ink funciona casi siempre sin el programa de la marca.")
		"macOS":
			t += " " + tr("En macOS, Huion y XP-Pen necesitan su driver para la presión.")
	return t

func _section(t: String) -> void:
	var l := Label.new()
	l.text = tr(t)
	l.set_meta("section", true)
	l.add_theme_font_size_override("font_size", maxi(font_px - 1, 9))
	_box.add_child(l)

func _mklabel(t: String) -> Label:
	var l := Label.new()
	l.text = tr(t)
	l.add_theme_font_size_override("font_size", font_px)
	return l

func _text(t: String, muted := false) -> Label:
	var l := _mklabel(t)
	if muted:
		l.set_meta("muted", true)
	_box.add_child(l)
	return l

func _row(label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	var l := _mklabel(label)
	l.custom_minimum_size = Vector2(140, 0)
	r.add_child(l)
	_box.add_child(r)
	return r

func _fit(row: HBoxContainer, c: Control) -> void:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.focus_mode = Control.FOCUS_NONE
	row.add_child(c)

func _bar(tip: String) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 100.0
	b.show_percentage = false
	b.custom_minimum_size = Vector2(60, 10)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = tr(tip)
	return b

func _slider(parent: Control, label: String, lo: float, hi: float, step: float, tip: String) -> Array:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 6)
	parent.add_child(r)
	var l := _mklabel(label)
	l.custom_minimum_size = Vector2(90, 0)
	l.tooltip_text = tr(tip)
	r.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	s.tooltip_text = tr(tip)
	r.add_child(s)
	var v := _mklabel("")
	v.custom_minimum_size = Vector2(40, 0)
	r.add_child(v)
	return [s, v]

func _set_tm(prop: String, v: float) -> void:
	if _syncing or _tm == null:
		return
	_tm.set(prop, v)
	_tm.save_settings()

# ══════════════════════════════ ESTADO ═══════════════════════════════════════
func _sync() -> void:
	if _tm == null:
		return
	_syncing = true
	_brand_opt.select(maxi(0, _tm.BRANDS.find(_tm.brand)))
	_s_gamma.value = _tm.gamma
	_s_thr.value = _tm.threshold * 100.0
	_s_full.value = _tm.full_at * 100.0
	_v_gamma.text = "%.2f" % _tm.gamma
	_v_thr.text = "%d %%" % roundi(_tm.threshold * 100.0)
	_v_full.text = "%d %%" % roundi(_tm.full_at * 100.0)
	var fid: String = _tm.feel_id()
	var sel := _feel_opt.item_count - 1
	for i in _tm.FEELS.size():
		if String(_tm.FEELS[i][0]) == fid:
			sel = i
	_feel_opt.select(sel)
	for bi in _btn_opts:
		var act := String(_tm.button_actions.get(bi, "default"))
		var k := 0
		for i in _tm.BUTTON_ACTIONS.size():
			if String(_tm.BUTTON_ACTIONS[i][0]) == act:
				k = i
		(_btn_opts[bi] as OptionButton).select(k)
	_eraser_opt.select(0 if _tm.eraser_mode == "erase" else 1)
	if _driver_opt:
		for i in _driver_opt.item_count:
			if String(_driver_opt.get_item_metadata(i)) == _tm.win_driver:
				_driver_opt.select(i)
	_syncing = false
	_graph.queue_redraw()
	_pad.queue_redraw()

func _refresh_device() -> void:
	if _tm == null:
		return
	var devs: Array = _tm.devices
	var parts: Array = []
	for d in devs:
		var nm := String(d["name"])
		var br := String(d["brand"])
		if nm.to_lower().begins_with("opentabletdriver"):
			nm = tr("OpenTabletDriver (programa externo; Vectopen no lo necesita)")
		elif br != "" and not nm.to_lower().contains(br.to_lower()):
			nm = br + " " + nm
		parts.append(nm)
	if not parts.is_empty():
		_dev_label.text = tr("Conectada: %s") % " · ".join(parts)
	elif _tm.pen_seen:
		_dev_label.text = tr("Lápiz funcionando.")
	elif OS.get_name() == "Linux":
		_dev_label.text = tr("No se ve ninguna tableta conectada. Conéctala y pasa el lápiz por encima.")
	else:
		_dev_label.text = tr("Pasa el lápiz por la tableta para comprobar que funciona.")

func _on_sample(raw: float, mapped: float, tilt: Vector2, eraser: bool) -> void:
	if not is_visible_in_tree():
		return
	_bar_raw.value = raw * 100.0
	_bar_map.value = mapped * 100.0
	var t := tr("Presión %d %% → %d %%") % [roundi(raw * 100.0), roundi(mapped * 100.0)]
	if tilt != Vector2.ZERO:
		t += " · " + tr("inclinación %d°, %d°") % [roundi(tilt.x * 90.0), roundi(tilt.y * 90.0)]
	if eraser:
		t += " · " + tr("goma")
	var now := Time.get_ticks_msec()
	_hz_times.append(now)
	while not _hz_times.is_empty() and now - int(_hz_times[0]) > 1000:
		_hz_times.pop_front()
	if _hz_times.size() > 5:
		t += " · %d Hz" % _hz_times.size()
	_live.text = t
	_graph.queue_redraw()
	if not _tm.pen_seen or _dev_label.text == "":
		_refresh_device()

func _on_button(idx: int, pressed: bool) -> void:
	if _btn_lamps.has(idx):
		(_btn_lamps[idx] as Label).modulate.a = 1.0 if pressed else 0.25

# ══════════════════════════════ DIBUJO ═══════════════════════════════════════
func _draw_graph() -> void:
	var sz := _graph.size
	var text := ProUIStyle.col("PANEL_TEXT")
	var accent := ProUIStyle.col("ACCENT")
	var border := ProUIStyle.col("BORDER")
	_graph.draw_rect(Rect2(Vector2.ZERO, sz), ProUIStyle.col("PANEL_SURFACE"))
	_graph.draw_rect(Rect2(Vector2.ZERO, sz), border, false, 1.0)
	for i in range(1, 4):
		var f := float(i) / 4.0
		_graph.draw_line(Vector2(sz.x * f, 0), Vector2(sz.x * f, sz.y), Color(border, 0.5))
		_graph.draw_line(Vector2(0, sz.y * f), Vector2(sz.x, sz.y * f), Color(border, 0.5))
	_graph.draw_line(Vector2(0, sz.y), Vector2(sz.x, 0), Color(text, 0.2), 1.0)
	if _tm == null:
		return
	var pts := PackedVector2Array()
	for i in 65:
		var x := float(i) / 64.0
		pts.append(Vector2(x * sz.x, (1.0 - _tm.map_pressure(maxf(x, 0.0001))) * sz.y))
	_graph.draw_polyline(pts, accent, 2.0, true)
	if _tm.last_raw > 0.0:
		var p := Vector2(_tm.last_raw * sz.x, (1.0 - _tm.last_mapped) * sz.y)
		_graph.draw_circle(p, 4.0, text)

func _pad_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
		_strokes.append([[ev.position, _last_p()]])
		_stroke_raw.clear()
		_pad.accept_event()
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed:
		_check_pressure()
	elif ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) and not _strokes.is_empty():
		var p: float = ev.pressure if ev.pressure > 0.0 else 1.0
		_stroke_raw.append(ev.pressure)
		(_strokes[-1] as Array).append([ev.position, p])
		_pad.queue_redraw()
		_pad.accept_event()

## Tras un trazo de prueba: si la presión solo fue 0 o 100 % (o no llegó),
## avisar con el consejo de este sistema (Wintab/Windows Ink, driver…).
func _check_pressure() -> void:
	if _stroke_raw.size() < 12:
		return
	var mid := 0
	for v in _stroke_raw:
		if float(v) > 0.001 and float(v) < 0.997:
			mid += 1
	var bad := mid < 3
	_warn.visible = bad
	if bad:
		_warn.text = tr("No llega presión variable (solo 0 o 100 %%). Si has dibujado con el lápiz: %s") % (_tm.pressure_help() if _tm else "")
		_warn.add_theme_color_override("font_color", Color("#e5484d"))

func _last_p() -> float:
	return _tm.last_mapped if _tm and _tm.last_mapped > 0.0 else 1.0

func _draw_pad() -> void:
	var sz := _pad.size
	_pad.draw_rect(Rect2(Vector2.ZERO, sz), ProUIStyle.col("PANEL_SURFACE"))
	_pad.draw_rect(Rect2(Vector2.ZERO, sz), ProUIStyle.col("BORDER"), false, 1.0)
	var ink := ProUIStyle.col("PANEL_TEXT")
	for s in _strokes:
		for i in range(1, (s as Array).size()):
			var a: Array = s[i - 1]
			var b: Array = s[i]
			var w := 1.0 + 13.0 * float(b[1])
			_pad.draw_line(a[0], b[0], ink, w, true)
			_pad.draw_circle(b[0], w * 0.5, ink)

func _restyle() -> void:
	var text := ProUIStyle.col("PANEL_TEXT")
	var sec := ProUIStyle.col("TEXT_SECONDARY")
	for n in find_children("*", "", true, false):
		if n is Label and (n as Label).has_meta("warn"):
			(n as Label).add_theme_color_override("font_color", Color("#e5484d"))
		elif n is Label:
			var l := n as Label
			l.add_theme_color_override("font_color", sec if (l.has_meta("section") or l.has_meta("muted")) else text)
		elif n is OptionButton:
			ProUIStyle.style_option(n)
			(n as OptionButton).add_theme_font_size_override("font_size", font_px)
			var pop := (n as OptionButton).get_popup()
			pop.add_theme_font_size_override("font_size", font_px)
		elif n is Button:
			(n as Button).add_theme_font_size_override("font_size", font_px)
		elif n is HSlider:
			ProUIStyle.style_slider(n)
	for lamp in _btn_lamps.values():
		(lamp as Label).add_theme_color_override("font_color", ProUIStyle.col("ACCENT"))
	if _graph:
		_graph.queue_redraw()
	if _pad:
		_pad.queue_redraw()
