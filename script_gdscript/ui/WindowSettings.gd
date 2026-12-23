extends BoxContainer
## Configuración ▸ Ventana: pensado para usarse SIN teclado (tableta):
##  · Tamaño de la interfaz: botones grandes − / + , la lista de tamaños y Auto.
##  · Modo de ventana: Ventana · Pantalla completa · Sin bordes (uno a elegir).
##  · Tamaño de ventana: tamaños listos y «Escritorio».
##  · Maximizar al iniciar (sí / no).
## Antes eran interruptores sueltos; varios («Escala de interfaz», «Tamaño de
## ventana», «Ancho × Alto»…) no hacían nada.

const CONFIG_PATH := "user://vectopen_window.cfg"
const UIScale = preload("res://script_gdscript/system/ui_scale.gd")
const TOUCH_H := 34.0
const MODES := [["windowed", "Ventana"], ["fullscreen", "Pantalla completa"], ["borderless", "Sin bordes"]]
const SIZES := [[Vector2i(1280, 720), "1280 × 720"], [Vector2i(1600, 900), "1600 × 900"], [Vector2i(1920, 1080), "1920 × 1080"], [Vector2i.ZERO, "Escritorio"]]

var _mode := "windowed"
var _maximize := false
var _size_idx := -1
var _scale_opt: OptionButton
var _icon_opt: OptionButton
var _cursor_opt: OptionButton
var _layout_btns: Dictionary = {}
var _smart_side_btns: Dictionary = {}
var _smart_pos_btns: Dictionary = {}
var _smart_drag_check: CheckButton
var _mode_btns: Dictionary = {}
var _size_btns: Array = []
var _max_check: CheckButton
var _perf_btns: Dictionary = {}
const PERF := [["auto", "Automático"], ["light", "Ligero"], ["normal", "Normal"]]

func _ready() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	add_theme_constant_override("separation", 8)
	_load_config()
	_build()
	_apply_loaded_mode()
	visibility_changed.connect(_restyle)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _restyle.call_deferred())

# ── construcción ─────────────────────────────────────────────────────────────
func _section(title: String) -> void:
	var l := Label.new()
	l.text = tr(title)
	l.name = "Sec_" + title.replace(" ", "_")
	add_child(l)

func _row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 4)
	add_child(r)
	return r

func _button(text: String, tip: String = "") -> Button:
	var b := Button.new()
	b.text = tr(text)
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(TOUCH_H, TOUCH_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b

func _build() -> void:
	# Tamaño de la interfaz
	_section("Tamaño de la interfaz")
	var svc := UIScale.service(get_tree())
	var r := _row()
	var minus := _button("−", "Interfaz más pequeña")
	minus.name = "UIScaleMinus"
	minus.size_flags_horizontal = Control.SIZE_FILL
	minus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	minus.add_theme_font_size_override("font_size", 18)
	minus.pressed.connect(func() -> void:
		if svc:
			svc.step(-1))
	r.add_child(minus)
	_scale_opt = OptionButton.new()
	_scale_opt.name = "UIScaleList"
	_scale_opt.focus_mode = Control.FOCUS_NONE
	_scale_opt.custom_minimum_size = Vector2(0, TOUCH_H)
	_scale_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scale_opt.item_selected.connect(func(idx: int) -> void:
		if svc:
			svc.set_scale(0.0 if idx == 0 else float(UIScale.STEPS[idx - 1])))
	r.add_child(_scale_opt)
	var plus := _button("+", "Interfaz más grande")
	plus.name = "UIScalePlus"
	plus.size_flags_horizontal = Control.SIZE_FILL
	plus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	plus.add_theme_font_size_override("font_size", 18)
	plus.pressed.connect(func() -> void:
		if svc:
			svc.step(1))
	r.add_child(plus)
	var auto := _button("Auto", "Tamaño automático según la pantalla")
	auto.name = "UIScaleAuto"
	auto.size_flags_horizontal = Control.SIZE_FILL
	auto.custom_minimum_size = Vector2(TOUCH_H * 1.8, TOUCH_H)
	auto.pressed.connect(func() -> void:
		if svc:
			svc.set_scale(0.0))
	r.add_child(auto)
	_fill_scale_list()
	if svc and svc.has_signal("changed"):
		svc.changed.connect(func(_s: float) -> void: _fill_scale_list())

	# Tamaño de iconos (independiente del tamaño global de la interfaz)
	_section("Tamaño de iconos")
	var ri := _row()
	var iminus := _button("−", "Iconos más pequeños")
	iminus.name = "IconScaleMinus"
	iminus.size_flags_horizontal = Control.SIZE_FILL
	iminus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	iminus.add_theme_font_size_override("font_size", 18)
	iminus.pressed.connect(func() -> void:
		if svc:
			svc.step_icon(-1))
	ri.add_child(iminus)
	_icon_opt = OptionButton.new()
	_icon_opt.name = "IconScaleList"
	_icon_opt.focus_mode = Control.FOCUS_NONE
	_icon_opt.custom_minimum_size = Vector2(0, TOUCH_H)
	_icon_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_icon_opt.item_selected.connect(func(idx: int) -> void:
		if svc:
			svc.set_icon_scale(0.0 if idx == 0 else float(UIScale.ICON_STEPS[idx - 1])))
	ri.add_child(_icon_opt)
	var iplus := _button("+", "Iconos más grandes")
	iplus.name = "IconScalePlus"
	iplus.size_flags_horizontal = Control.SIZE_FILL
	iplus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	iplus.add_theme_font_size_override("font_size", 18)
	iplus.pressed.connect(func() -> void:
		if svc:
			svc.step_icon(1))
	ri.add_child(iplus)
	var iauto := _button("Auto", "Tamaño automático de iconos según la pantalla")
	iauto.name = "IconScaleAuto"
	iauto.size_flags_horizontal = Control.SIZE_FILL
	iauto.custom_minimum_size = Vector2(TOUCH_H * 1.8, TOUCH_H)
	iauto.pressed.connect(func() -> void:
		if svc:
			svc.set_icon_scale(0.0))
	ri.add_child(iauto)
	_fill_icon_list()
	if svc and svc.has_signal("icon_scale_changed"):
		svc.icon_scale_changed.connect(func(_s: float) -> void: _fill_icon_list())

	_section("Tamaño del cursor")
	var sc_cur := get_node_or_null("/root/SmartCursor")
	var rc := _row()
	var cminus := _button("−", "Cursor más pequeño")
	cminus.name = "CursorScaleMinus"
	cminus.size_flags_horizontal = Control.SIZE_FILL
	cminus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	cminus.add_theme_font_size_override("font_size", 18)
	cminus.pressed.connect(func() -> void:
		if sc_cur and sc_cur.has_method("step_cursor_scale"):
			sc_cur.step_cursor_scale(-1))
	rc.add_child(cminus)
	_cursor_opt = OptionButton.new()
	_cursor_opt.name = "CursorScaleList"
	_cursor_opt.focus_mode = Control.FOCUS_NONE
	_cursor_opt.custom_minimum_size = Vector2(0, TOUCH_H)
	_cursor_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cursor_opt.item_selected.connect(func(idx: int) -> void:
		if sc_cur and sc_cur.has_method("set_cursor_scale"):
			var steps: Array = sc_cur.CURSOR_SCALE_STEPS
			if idx >= 0 and idx < steps.size():
				sc_cur.set_cursor_scale(float(steps[idx])))
	rc.add_child(_cursor_opt)
	var cplus := _button("+", "Cursor más grande")
	cplus.name = "CursorScalePlus"
	cplus.size_flags_horizontal = Control.SIZE_FILL
	cplus.custom_minimum_size = Vector2(TOUCH_H * 1.4, TOUCH_H)
	cplus.add_theme_font_size_override("font_size", 18)
	cplus.pressed.connect(func() -> void:
		if sc_cur and sc_cur.has_method("step_cursor_scale"):
			sc_cur.step_cursor_scale(1))
	rc.add_child(cplus)
	var creset := _button("Normal", "Restablecer cursor al 100 %")
	creset.name = "CursorScaleReset"
	creset.size_flags_horizontal = Control.SIZE_FILL
	creset.custom_minimum_size = Vector2(TOUCH_H * 1.8, TOUCH_H)
	creset.pressed.connect(func() -> void:
		if sc_cur and sc_cur.has_method("set_cursor_scale"):
			sc_cur.set_cursor_scale(1.0))
	rc.add_child(creset)
	_fill_cursor_list()
	if sc_cur and sc_cur.has_signal("modern_cursor_changed"):
		sc_cur.modern_cursor_changed.connect(func() -> void: _fill_cursor_list())
	add_child(HSeparator.new())

	# Disposición de paneles (Izquierda / Derecha para Pro y Modern)
	var gui := get_node_or_null("/root/GlobalUI")
	_section("Panel de herramientas y Capas (Pro y Modern)")
	var rl := _row()
	for spec in [[false, "Izquierda"], [true, "Derecha"]]:
		var b := _button(String(spec[1]), "Coloca Herramientas y Capas a la izquierda o a la derecha (el inspector pasa al lado contrario)")
		b.name = "LayoutMirror_" + ("right" if bool(spec[0]) else "left")
		b.toggle_mode = true
		var is_mir: bool = bool(spec[0])
		b.pressed.connect(func() -> void:
			if gui and gui.has_method("set_layout_mirrored"):
				gui.set_layout_mirrored(is_mir)
			_restyle())
		rl.add_child(b)
		_layout_btns[is_mir] = b

	# Panel Capas en Smart (solo Izquierda / Derecha)
	_section("Panel Capas en Smart")
	var rss := _row()
	for spec in [["left", "Izquierda"], ["right", "Derecha"]]:
		var b := _button(String(spec[1]), "Coloca el panel de Capas y herramientas de Smart a la izquierda o a la derecha")
		b.name = "SmartPanelSide_" + String(spec[0])
		b.toggle_mode = true
		var side_key: String = String(spec[0])
		b.pressed.connect(func() -> void:
			if gui and gui.has_method("set_smart_panel_side"):
				gui.set_smart_panel_side(side_key)
			_restyle())
		rss.add_child(b)
		_smart_side_btns[side_key] = b

	# Barra superior Smart (Color, Efectos, Patrones, Vista previa) — Izquierda / Centro / Derecha (logo al lado contrario)
	_section("Barra Smart (Color, Efectos, Patrones, Vista previa)")
	var rsp := _row()
	for spec in [["left", "Izquierda"], ["center", "Centro"], ["right", "Derecha"]]:
		var b := _button(String(spec[1]), "Coloca la barra superior de Smart a la izquierda, en el centro o a la derecha (el logo pasa al lado contrario)")
		b.name = "SmartBarPos_" + String(spec[0])
		b.toggle_mode = true
		var pos_key: String = String(spec[0])
		b.pressed.connect(func() -> void:
			if gui and gui.has_method("set_smart_bar_position"):
				gui.set_smart_bar_position(pos_key)
			_restyle())
		rsp.add_child(b)
		_smart_pos_btns[pos_key] = b

	# Arrastrar panel Capas en Smart
	var rsd := _row()
	var lsd := Label.new()
	lsd.text = tr("Permitir arrastrar panel Capas en Smart")
	lsd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rsd.add_child(lsd)
	_smart_drag_check = CheckButton.new()
	_smart_drag_check.name = "SmartLayersDragToggle"
	_smart_drag_check.focus_mode = Control.FOCUS_NONE
	_smart_drag_check.button_pressed = is_instance_valid(gui) and gui.has_method("is_smart_layers_draggable") and gui.is_smart_layers_draggable()
	_smart_drag_check.toggled.connect(func(on: bool) -> void:
		if gui and gui.has_method("set_smart_layers_draggable"):
			gui.set_smart_layers_draggable(on))
	rsd.add_child(_smart_drag_check)

	if gui and gui.has_signal("layout_prefs_changed"):
		gui.layout_prefs_changed.connect(func() -> void: _restyle())
	add_child(HSeparator.new())

	# Modo de ventana
	_section("Modo de ventana")
	var rm := _row()
	for m in MODES:
		var b := _button(String(m[1]))
		b.name = "Mode_" + String(m[0])
		b.toggle_mode = true
		var key: String = m[0]
		b.pressed.connect(func() -> void: _pick_window_mode(key))
		rm.add_child(b)
		_mode_btns[key] = b

	# Tamaño de ventana
	_section("Tamaño de ventana")
	var rs := _row()
	for i in SIZES.size():
		var b := _button(String(SIZES[i][1]))
		b.name = "Size_%d" % i
		b.toggle_mode = true
		var idx := i
		b.pressed.connect(func() -> void: _pick_window_size(idx))
		rs.add_child(b)
		_size_btns.append(b)
	add_child(HSeparator.new())

	# Maximizar al iniciar
	var rx := _row()
	var lx := Label.new()
	lx.text = tr("Maximizar al iniciar")
	lx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rx.add_child(lx)
	_max_check = CheckButton.new()
	_max_check.name = "MaximizeOnStart"
	_max_check.focus_mode = Control.FOCUS_NONE
	_max_check.button_pressed = _maximize
	_max_check.toggled.connect(func(on: bool) -> void:
		_maximize = on
		ProjectSettings.set_setting("display/window/size/mode", 2 if on else 0)
		_save_config())
	rx.add_child(_max_check)
	_build_performance()
	_restyle()

## Rendimiento: modo ligero para ordenadores antiguos.
func _build_performance() -> void:
	var pm := get_node_or_null("/root/PerformanceManager")
	if pm == null or not pm.has_method("set_quality_choice"):
		return
	add_child(HSeparator.new())
	_section("Rendimiento")
	var tip := "Ligero: para ordenadores antiguos. 30 imágenes por segundo, sin suavizado de bordes, sombras de luz más simples y, mientras arrastras o haces zoom, los filtros se quitan y vuelven al soltar. Lo que exportas no cambia."
	var rp := _row()
	for m in PERF:
		var key: String = m[0]
		var b := _button(String(m[1]), tip)
		b.name = "Perf_" + key
		b.toggle_mode = true
		b.pressed.connect(func() -> void:
			pm.set_quality_choice(key)
			_restyle())
		rp.add_child(b)
		_perf_btns[key] = b
	var info := Label.new()
	info.name = "PerfInfo"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	add_child(info)

func _perf_info_text(pm: Node) -> String:
	var auto_is := tr("ligero") if pm.is_low_end() else tr("normal")
	var now := tr("Ahora: modo ligero.") if pm.light_mode else tr("Ahora: modo normal.")
	return tr("Automático elige %s en este equipo (%s).") % [auto_is, String(pm.gpu_name)] + " " + now

func _fill_scale_list() -> void:
	if _scale_opt == null:
		return
	var svc := UIScale.service(get_tree())
	_scale_opt.clear()
	var auto_pct := int(round(svc.auto_scale() * 100.0)) if svc else 100
	_scale_opt.add_item(tr("Automático (%d %%)") % auto_pct, 0)
	for i in UIScale.STEPS.size():
		_scale_opt.add_item("%d %%" % int(round(float(UIScale.STEPS[i]) * 100.0)), i + 1)
	var sel := 0
	if svc and not svc.is_auto():
		for i in UIScale.STEPS.size():
			if absf(float(UIScale.STEPS[i]) - float(svc.user_scale)) < 0.01:
				sel = i + 1
	_scale_opt.select(sel)

func _fill_icon_list() -> void:
	if _icon_opt == null:
		return
	var svc := UIScale.service(get_tree())
	_icon_opt.clear()
	var auto_pct := int(round(svc.auto_icon_scale() * 100.0)) if svc else 100
	_icon_opt.add_item(tr("Automático (%d %%)") % auto_pct, 0)
	var names := ["Pequeño", "Normal", "Mediano", "Grande"]
	for i in UIScale.ICON_STEPS.size():
		var pct := int(round(float(UIScale.ICON_STEPS[i]) * 100.0))
		var lbl := tr(names[i]) if i < names.size() else ""
		_icon_opt.add_item("%d %% · %s" % [pct, lbl] if lbl != "" else "%d %%" % pct, i + 1)
	var sel := 0
	if svc and not svc.is_icon_auto():
		for i in UIScale.ICON_STEPS.size():
			if absf(float(UIScale.ICON_STEPS[i]) - float(svc.user_icon_scale)) < 0.01:
				sel = i + 1
	_icon_opt.select(sel)

func _fill_cursor_list() -> void:
	if _cursor_opt == null:
		return
	var sc_cur := get_node_or_null("/root/SmartCursor")
	_cursor_opt.clear()
	var steps: Array = sc_cur.CURSOR_SCALE_STEPS if (sc_cur and "CURSOR_SCALE_STEPS" in sc_cur) else [0.75, 1.0, 1.35, 1.85, 2.5, 3.0]
	var labels: Array = sc_cur.CURSOR_SCALE_LABELS if (sc_cur and "CURSOR_SCALE_LABELS" in sc_cur) else ["Pequeño", "Normal", "Grande", "Muy grande", "Extra grande", "Máximo"]
	var cur_val: float = float(sc_cur.cursor_scale) if (sc_cur and "cursor_scale" in sc_cur) else 1.0
	var sel := 1
	var best_d := 999.0
	for i in steps.size():
		var pct := int(round(float(steps[i]) * 100.0))
		var lbl := tr(String(labels[i])) if i < labels.size() else ""
		_cursor_opt.add_item("%d %% · %s" % [pct, lbl] if lbl != "" else "%d %%" % pct, i)
		var d := absf(float(steps[i]) - cur_val)
		if d < best_d:
			best_d = d
			sel = i
	_cursor_opt.select(sel)

## Estilo: el botón elegido de cada grupo se marca (como pestañas).
func _restyle() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var S = tm.Slot
	var boxes := {
		"norm": _box(tm.get_color(S.BUTTON_BG), tm.get_color(S.BORDER)),
		"hov": _box(tm.get_color(S.BUTTON_HOVER), tm.get_color(S.BORDER)),
		"act": _box(tm.get_color(S.SURFACE_RAISED), tm.get_color(S.ACCENT), 2),
	}
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var text_sec: Color = tm.get_color(S.TEXT_SECONDARY)
	for k in _mode_btns:
		_style_choice(_mode_btns[k], k == _mode, boxes, text_col, text_sec)
	var gui := get_node_or_null("/root/GlobalUI")
	var mir: bool = is_instance_valid(gui) and gui.has_method("is_layout_mirrored") and gui.is_layout_mirrored()
	for k in _layout_btns:
		_style_choice(_layout_btns[k], bool(k) == mir, boxes, text_col, text_sec)
	var sside: String = gui.get_smart_panel_side() if (is_instance_valid(gui) and gui.has_method("get_smart_panel_side")) else "right"
	for k in _smart_side_btns:
		_style_choice(_smart_side_btns[k], String(k) == sside, boxes, text_col, text_sec)
	var spos: String = gui.get_smart_bar_position() if (is_instance_valid(gui) and gui.has_method("get_smart_bar_position")) else "right"
	for k in _smart_pos_btns:
		_style_choice(_smart_pos_btns[k], String(k) == spos, boxes, text_col, text_sec)
	if is_instance_valid(_smart_drag_check):
		_smart_drag_check.set_pressed_no_signal(is_instance_valid(gui) and gui.has_method("is_smart_layers_draggable") and gui.is_smart_layers_draggable())
	for i in _size_btns.size():
		_style_choice(_size_btns[i], i == _size_idx, boxes, text_col, text_sec)
	var pm := get_node_or_null("/root/PerformanceManager")
	if pm and not _perf_btns.is_empty():
		for k in _perf_btns:
			_style_choice(_perf_btns[k], k == String(pm.quality_choice), boxes, text_col, text_sec)
		var info := find_child("PerfInfo", false, false) as Label
		if info:
			info.text = _perf_info_text(pm)
			info.add_theme_color_override("font_color", text_sec)
	for n in ["UIScaleMinus", "UIScalePlus", "UIScaleAuto", "IconScaleMinus", "IconScalePlus", "IconScaleAuto", "CursorScaleMinus", "CursorScalePlus", "CursorScaleReset"]:
		var b := find_child(n, true, false) as Button
		if b:
			_style_choice(b, false, boxes, text_col, text_col)
			b.add_theme_font_size_override("font_size", 16 if not (n.ends_with("Auto") or n.ends_with("Reset")) else 12)
	if _scale_opt:
		_scale_opt.add_theme_font_size_override("font_size", 12)
	if _icon_opt:
		_icon_opt.add_theme_font_size_override("font_size", 12)
	if _cursor_opt:
		_cursor_opt.add_theme_font_size_override("font_size", 12)

func _box(bg: Color, border: Color, bw: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	return sb

## Opción de un grupo (como las pestañas de arriba): la elegida con borde de
## acento y texto principal; las demás, texto secundario.
func _style_choice(b: Button, on: bool, boxes: Dictionary, text_col: Color, text_sec: Color) -> void:
	b.set_pressed_no_signal(on)
	b.add_theme_stylebox_override("normal", boxes["act"] if on else boxes["norm"])
	b.add_theme_stylebox_override("hover", boxes["act"] if on else boxes["hov"])
	b.add_theme_stylebox_override("pressed", boxes["act"])
	b.add_theme_stylebox_override("hover_pressed", boxes["act"])
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, text_col if (on or c != "font_color") else text_sec)
	b.add_theme_font_size_override("font_size", 12)

# ── acciones ─────────────────────────────────────────────────────────────────
func _pick_window_mode(key: String) -> void:
	_mode = key
	match key:
		"fullscreen": DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		"borderless": DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_: DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	_restyle()
	# La pantalla completa no se guarda: es solo para esta sesión (F11 la
	# quita). Así Vectopen siempre vuelve a abrirse en ventana, con su botón
	# de cerrar; un editor encerrado en pantalla completa es difícil de cerrar.
	if key == "windowed":
		_save_config()

func _pick_window_size(idx: int) -> void:
	_size_idx = idx
	_mode = "windowed"
	var sz: Vector2i = SIZES[idx][0]
	var screen := DisplayServer.window_get_current_screen()
	var rect := DisplayServer.screen_get_usable_rect(screen)
	if sz == Vector2i.ZERO:
		sz = rect.size
	sz = Vector2i(mini(sz.x, rect.size.x), mini(sz.y, rect.size.y))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(sz)
	@warning_ignore("integer_division")
	DisplayServer.window_set_position(rect.position + (rect.size - sz) / 2)
	_restyle()
	_save_config()

# ── guardar / cargar ─────────────────────────────────────────────────────────
func _load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	_maximize = bool(cfg.get_value("window", "maximize", false))
	if bool(cfg.get_value("window", "fullscreen", false)):
		_mode = "fullscreen"
	elif bool(cfg.get_value("window", "borderless", false)):
		_mode = "borderless"
	else:
		_mode = "windowed"
	_size_idx = int(cfg.get_value("window", "size_preset", -1))

func _save_config() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CONFIG_PATH)
	cfg.set_value("window", "maximize", _maximize)
	cfg.set_value("window", "windowed", _mode == "windowed")
	cfg.set_value("window", "fullscreen", _mode == "fullscreen")
	cfg.set_value("window", "borderless", _mode == "borderless")
	cfg.set_value("window", "size_preset", _size_idx)
	cfg.save(CONFIG_PATH)

func _apply_loaded_mode() -> void:
	# Versiones anteriores guardaban la pantalla completa y Vectopen arrancaba
	# sin barra de título ni botón de cerrar. Ahora siempre arranca en ventana
	# maximizada; la pantalla completa se pide en la sesión (F11 o este panel).
	if _mode != "windowed":
		_mode = "windowed"
		_save_config()
		if DisplayServer.get_name() != "headless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	var cur := DisplayServer.window_get_mode()
	if cur == DisplayServer.WINDOW_MODE_FULLSCREEN:
		_mode = "fullscreen"
	elif cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		_mode = "borderless"
