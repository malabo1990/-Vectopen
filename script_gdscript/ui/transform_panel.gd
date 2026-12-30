# ==========================================
# RUTA: res://script_gdscript/ui/transform_panel.gd
# Panel de transformación compacto y completo (estilo profesional).
# ==========================================
extends PanelContainer
class_name TransformPanel
## Rejilla 3×3 compacta:
##   [radio TL] [  Y  ] [radio TR]
##   [   X    ] [ ROT ] [   W    ]
##   [radio BL] [  H  ] [radio BR]
## + barra de herramientas rápidas (rotar ±90°, bloqueo de proporción 🔗, enlace de esquinas 🔗)
## + botón Reset.
##
## Características completas:
##  · Arrastre interactivo (scrubbing) en TODOS los campos: X, Y, W, H, Rotación y 4 Radios.
##  · Modificadores de teclado durante el arrastre:
##      - Shift: precisión fina (0.1× paso) / en rotación: snap a 15°.
##      - Ctrl / Cmd: incremento rápido (5.0× paso).
##  · Evaluación de expresiones matemáticas en los campos numéricos (+10, -5, *2, /2, etc.).
##  · Bloqueo de aspecto / proporción proporcional (🔗 Constrain Proportions) entre W y H.
##  · Sincronización de esquinas (🔗 Corner Radius Sync) para modificar las 4 esquinas a la vez.
##  · Entrada por teclado directa en los diales con doble clic o confirmación.
##  · Previsualización en vivo en el lienzo y un solo registro de Undo por arrastre.
##  · Sincronización en dos vías con InspectorCore y adaptación dinámica a ThemeManager.

# Paleta — se rellena desde ThemeManager (tokens de diseño). Fallback si no está disponible.
var _BG_PANEL := Color(1.0, 1.0, 1.0, 1.0)
var _BG_CARD := Color(1.0, 1.0, 1.0, 1.0)
var _BG_HOVER := Color("eceef2")
var _ACCENT := Color(0.35, 0.50, 0.68, 1.0) # tono de acento neutro y suave
var _TEXT := Color("1c1c1e")
var _MUTED := Color("6c6c70")
var _BORDER := Color("d1d1d6")

func _pull_theme() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm != null and "Slot" in tm:
		var S = tm.Slot
		_BG_PANEL = Color.TRANSPARENT
		_BG_CARD = tm.get_color(S.INPUT_BG)
		_BG_HOVER = tm.get_color(S.INPUT_HOVER)
		_ACCENT = tm.get_color(S.ACCENT)
		_TEXT = tm.get_color(S.PANEL_TEXT)
		_MUTED = tm.get_color(S.TEXT_MUTED)
		_BORDER = tm.get_color(S.INPUT_BORDER)
		return

	# Fallback si no está ThemeManager
	_BG_PANEL = Color.TRANSPARENT
	_BG_CARD = Color("#f1f1f5")
	_BG_HOVER = Color("#e5e5ea")
	_ACCENT = Color(0.35, 0.50, 0.68, 1.0)
	_TEXT = Color("#1c1c1e")
	_MUTED = Color("#6c6c70")
	_BORDER = Color(0.0, 0.0, 0.0, 0.08)

var _fields: Dictionary = {}          # prop -> Field
var _rot: Dial = null
var _corners: Dictionary = {}         # "corner_tl".. -> Dial
## Bloque Esquinas (cabecera + rejilla): solo se ve si la selección tiene
## esquinas (rectángulos). En un círculo o una estrella no hacen nada.
var _corners_block: Array[Control] = []
var _corners_container: HBoxContainer = null
var _sync_guard := false
var _has_selection := false

# Bloqueo de proporción y enlace de esquinas
var _aspect_locked := false
var _btn_lock_position: Button
var _aspect_ratio: float = 1.0        # width / height
var _btn_aspect: Button = null

var _corners_linked := false
## (Figma) un radio para las 4 esquinas; «⊞» las separa
var _radius_link := false
var _radius_all: Dial = null
var _btn_indep: Button = null
var _corners_grid: GridContainer = null
var _indep := false
var _radius_label: Label = null
var _radius_pad: Control = null
var _sub_labels: Array = []

## Etiqueta pequeña encima de un grupo de campos (Figma: «Position»…).
func _sub_label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", _MUTED)
	l.clip_text = true
	_sub_labels.append(l)
	return l
var _btn_link_corners: Button = null

var _config_window: PanelConfigWindowsElement = null
var _btn_presets: Button = null

var _drag_snap: Dictionary = {}       # prop -> {figura -> valor_previo}

## Evaluador de expresiones matemáticas para campos numéricos (+10, -5, *2, /2, fórmulas).
static func eval_math(text: String, current: float) -> float:
	var t := text.strip_edges()
	if t == "":
		return current
	if t.begins_with("+") or t.begins_with("-") or t.begins_with("*") or t.begins_with("/"):
		t = str(current) + t
	elif t.is_valid_float():
		return float(t)
	var expr := Expression.new()
	var err := expr.parse(t)
	if err == OK:
		# sin instancia base ni aviso: un texto con letras («abc», «x+1») no es
		# una fórmula y antes llenaba el depurador con «self can't be used»
		var res = expr.execute([], null, false)
		if not expr.has_execute_failed() and (res is float or res is int):
			return float(res)
	return current

# ─────────────────────────────────── campo numérico con arrastre (scrub) estilo Figma
## Paso de arrastre según el zoom y formato con los decimales necesarios.
class _ZoomStep:
	static func factor(n: Node) -> float:
		var vp := n.get_viewport() if n and n.is_inside_tree() else null
		var z: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
		return clampf(2.0 / maxf(z, 0.0001), 0.00001, 1.0)
	static func fmt(v: float, base: int) -> String:
		var dec := base
		if absf(v) > 0.0 and absf(v) < 1.0:
			dec = maxi(base, clampi(int(-floor(log(absf(v)) / log(10.0))) + 2, 2, 4))
		var t := ("%." + str(dec) + "f") % v
		return t.rstrip("0").rstrip(".") if t.contains(".") else t   # 40,5 sin decimales no es «4»

class Field extends PanelContainer:
	signal value_changed(v: float)
	signal drag_started()
	signal drag_ended()
	signal submitted(v: float)

	var value: float = 0.0
	var step: float = 0.5             # unidades por px de arrastre base
	var min_value: float = -999999.0
	var max_value: float = 999999.0
	var decimals: int = 2
	var enabled: bool = true

	var _le: LineEdit
	var _label_node: Label
	var _dragging := false
	var _drag_active := false
	var _drag_px := 0.0
	var _editing := false

	var _card_col: Color
	var _border_col: Color
	var _accent_col: Color
	var _text_col: Color
	var _muted_col: Color

	func _init(lbl: String, text_col: Color, muted: Color, card: Color, border: Color, accent: Color = Color(0.35, 0.50, 0.68, 1.0)) -> void:
		_card_col = card; _border_col = border; _accent_col = accent
		_text_col = text_col; _muted_col = muted
		custom_minimum_size = Vector2(0, 26)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_HSIZE
		_apply_panel_style(false)

		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(box)

		_label_node = Label.new()
		_label_node.text = lbl
		_label_node.custom_minimum_size = Vector2(16, 0)
		_label_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label_node.add_theme_color_override("font_color", muted)
		_label_node.add_theme_font_size_override("font_size", 10)
		box.add_child(_label_node)

		_le = LineEdit.new()
		_le.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_le.add_theme_color_override("font_color", text_col)
		_le.add_theme_font_size_override("font_size", 11)
		# Narrow minimum so three fields fit a compact panel row; the field
		# still expands to the space available.
		_le.add_theme_constant_override("minimum_character_width", 2)
		_le.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		_le.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		_le.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_le.text_submitted.connect(func(_t): _exit_edit(true))
		_le.focus_exited.connect(func(): _exit_edit(true))
		box.add_child(_le)
		_refresh_text()

	func _apply_panel_style(highlight: bool) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = _card_col
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(1)
		sb.border_color = _accent_col if highlight else _border_col
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		add_theme_stylebox_override("panel", sb)

	func set_value_silent(v: float) -> void:
		value = v
		_refresh_text()

	func set_disabled_text(t: String) -> void:
		enabled = false
		if is_instance_valid(_le):
			_le.text = t

	func _refresh_text() -> void:
		if _editing or not is_instance_valid(_le):
			return
		if is_equal_approx(value, roundf(value)):
			_le.text = "%d" % int(roundf(value))
		else:
			_le.text = _ZoomStep.fmt(value, decimals)

	func type_value(v: float) -> void:
		_editing = true
		_le.text = str(v)
		_exit_edit(true)

	func displayed_text() -> String:
		return _le.text if is_instance_valid(_le) else ""

	func _enter_edit() -> void:
		_editing = true
		_le.mouse_filter = Control.MOUSE_FILTER_STOP
		_le.grab_focus()
		_le.select_all()

	func _exit_edit(commit: bool) -> void:
		if not _editing:
			return
		_editing = false
		_le.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if commit:
			var eval_res := TransformPanel.eval_math(_le.text, value)
			value = clampf(eval_res, min_value, max_value)
			submitted.emit(value)
			value_changed.emit(value)
		_refresh_text()

	func _gui_input(e: InputEvent) -> void:
		if not enabled or _editing:
			return
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				_dragging = true
				_drag_px = 0.0
				_drag_active = false
				drag_started.emit()
				_apply_panel_style(true)
			else:
				_dragging = false
				_apply_panel_style(false)
				if absf(_drag_px) < 3.0 and not _drag_active:
					_enter_edit()
				_drag_active = false
				drag_ended.emit()
		elif e is InputEventMouseMotion and _dragging:
			var mm := e as InputEventMouseMotion
			var dx: float = mm.relative.x
			_drag_px += dx
			# Con mucho zoom, 1 px de arrastre ≈ 1 px de pantalla (antes 0,5
			# unidades: con zoom extremo el valor saltaba de golpe).
			var current_step: float = step * _ZoomStep.factor(self)
			if Input.is_key_pressed(KEY_SHIFT):
				current_step *= 0.1
			elif Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META):
				current_step *= 5.0

			if absf(_drag_px) >= 3.0:
				_drag_active = true

			if absf(dx) > 0.0:
				value = clampf(value + dx * current_step, min_value, max_value)
				_refresh_text()
				value_changed.emit(value)

# ─────────────────────────────────────────────────────── dial / campo rotación y esquinas (Figma style)
class Dial extends PanelContainer:
	signal value_changed(v: float)
	signal drag_started()
	signal drag_ended()
	signal submitted(v: float)

	enum Kind { ROTATION, RADIUS }
	var kind: int = Kind.ROTATION
	var value: float = 0.0
	var max_value: float = 360.0
	var label: String = ""
	var step: float = 0.5
	var suffix: String = ""

	var _dragging := false
	var _drag_active := false
	var _drag_px := 0.0
	var _editing := false
	var _le: LineEdit = null
	var _label_node: Label = null

	var _accent := Color(0.35, 0.50, 0.68, 1.0)
	var _muted := Color("6c6c70")
	var _card := Color("#f1f1f5")
	var _border := Color(0, 0, 0, 0.08)
	var _text_col := Color("1c1c1e")

	func tint(accent: Color, muted: Color, card: Color, border: Color, text_c: Color = Color("1c1c1e")) -> void:
		_accent = accent; _muted = muted; _card = card; _border = border; _text_col = text_c
		_apply_style(false)
		if is_instance_valid(_label_node): _label_node.add_theme_color_override("font_color", _muted)
		if is_instance_valid(_le): _le.add_theme_color_override("font_color", _text_col)

	func _init(k: int, lbl: String, mx: float) -> void:
		kind = k
		label = lbl
		max_value = mx
		suffix = "°" if k == Kind.ROTATION else ""
		step = 1.0 if k == Kind.ROTATION else 0.5
		custom_minimum_size = Vector2(0, 26)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_HSIZE
		_apply_style(false)

		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(box)

		_label_node = Label.new()
		_label_node.text = label
		_label_node.custom_minimum_size = Vector2(16, 0)
		_label_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label_node.add_theme_color_override("font_color", _muted)
		_label_node.add_theme_font_size_override("font_size", 10)
		box.add_child(_label_node)

		_le = LineEdit.new()
		_le.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_le.add_theme_color_override("font_color", _text_col)
		_le.add_theme_font_size_override("font_size", 11)
		# Narrow minimum so three fields fit a compact panel row; the field
		# still expands to the space available.
		_le.add_theme_constant_override("minimum_character_width", 2)
		_le.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		_le.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		_le.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_le.text_submitted.connect(func(_t): _exit_edit(true))
		_le.focus_exited.connect(func(): _exit_edit(true))
		box.add_child(_le)
		_refresh_text()

	func _apply_style(highlight: bool) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = _card
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(1)
		sb.border_color = _accent if highlight else _border
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		add_theme_stylebox_override("panel", sb)

	func set_value_silent(v: float) -> void:
		value = fposmod(v, 360.0) if kind == Kind.ROTATION else clampf(v, 0.0, max_value)
		_refresh_text()

	func displayed_text() -> String:
		return _le.text if is_instance_valid(_le) else ""

	func type_value(v: float) -> void:
		_editing = true
		if is_instance_valid(_le):
			_le.text = str(v)
		_exit_edit(true)

	func _refresh_text() -> void:
		if _editing or not is_instance_valid(_le):
			return
		if is_equal_approx(value, roundf(value)):
			_le.text = ("%d" % int(roundf(value))) + suffix
		else:
			_le.text = _ZoomStep.fmt(value, 1) + suffix

	func _enter_edit() -> void:
		_editing = true
		if is_equal_approx(value, roundf(value)):
			_le.text = "%d" % int(roundf(value))
		else:
			_le.text = _ZoomStep.fmt(value, 1)
		_le.mouse_filter = Control.MOUSE_FILTER_STOP
		_le.grab_focus()
		_le.select_all()

	func _exit_edit(commit: bool) -> void:
		if not _editing:
			return
		_editing = false
		_le.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if commit:
			var t := _le.text.trim_suffix(suffix).strip_edges()
			var eval_v := TransformPanel.eval_math(t, value)
			if kind == Kind.ROTATION:
				value = fposmod(eval_v, 360.0)
			else:
				value = clampf(eval_v, 0.0, max_value)
			submitted.emit(value)
			value_changed.emit(value)
		_refresh_text()

	func _gui_input(e: InputEvent) -> void:
		if _editing:
			return
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				_dragging = true
				_drag_px = 0.0
				_drag_active = false
				drag_started.emit()
				_apply_style(true)
			else:
				_dragging = false
				_apply_style(false)
				if absf(_drag_px) < 3.0 and not _drag_active:
					_enter_edit()
				_drag_active = false
				drag_ended.emit()
		elif e is InputEventMouseMotion and _dragging:
			var mm := e as InputEventMouseMotion
			var dx: float = mm.relative.x
			_drag_px += dx
			# Con mucho zoom, 1 px de arrastre ≈ 1 px de pantalla (antes 0,5
			# unidades: con zoom extremo el valor saltaba de golpe).
			var current_step: float = step * _ZoomStep.factor(self)
			if Input.is_key_pressed(KEY_SHIFT):
				current_step *= 0.1
			elif Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META):
				current_step *= 5.0

			if absf(_drag_px) >= 3.0:
				_drag_active = true

			if absf(dx) > 0.0:
				var new_val := value + dx * current_step
				if kind == Kind.ROTATION:
					if Input.is_key_pressed(KEY_SHIFT):
						new_val = roundf(new_val / 15.0) * 15.0
					value = fposmod(new_val, 360.0)
				else:
					value = clampf(new_val, 0.0, max_value)
				_refresh_text()
				value_changed.emit(value)

# ───────────────────────────────────────────────────────────── ciclo de vida
func _ready() -> void:
	custom_minimum_size = Vector2(0, 0)
	_pull_theme()
	_init_config_window()
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed") and not ic.changed.is_connected(_on_props):
		ic.changed.connect(_on_props)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy") and not has_meta("_lazy_theme"):
		set_meta("_lazy_theme", true)
		tm.connect_lazy(self, _on_theme_changed.bind(""))   # oculto: al mostrarse
	elif tm and not tm.has_method("connect_lazy") and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
		tm.theme_changed.connect(_on_theme_changed)
	_refresh()

func _init_config_window() -> void:
	_config_window = get_node_or_null("Panel_config_windows_element") as PanelConfigWindowsElement
	if _config_window == null:
		var scene := load("res://scenes/ui/panel_config_windows_element.tscn") as PackedScene
		if scene:
			_config_window = scene.instantiate() as PanelConfigWindowsElement
			_config_window.name = "Panel_config_windows_element"
			add_child(_config_window)
	if _config_window:
		_config_window.visible = false
		if not _config_window.size_applied.is_connected(_on_preset_size_applied):
			_config_window.size_applied.connect(_on_preset_size_applied)
		if not _config_window.closed.is_connected(_on_preset_window_closed):
			_config_window.closed.connect(_on_preset_window_closed)

func _on_theme_changed(_mode: String) -> void:
	_pull_theme()
	for c in get_children():
		if c != _config_window:
			c.queue_free()
	_build()
	_refresh()

func _build() -> void:
	custom_minimum_size = Vector2(0, 0)
	var sb := StyleBoxEmpty.new()
	add_theme_stylebox_override("panel", sb)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	# Cabecera con título y herramientas rápidas compactas
	var header_box := HBoxContainer.new()
	header_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	header_box.add_theme_constant_override("separation", 4)
	root.add_child(header_box)

	var hdr := Label.new()
	var ht := tr("LAYOUT")
	hdr.text = (ht.substr(0, 1) + ht.substr(1).to_lower()) if ht == ht.to_upper() else ht
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Un título traducido largo se recorta con «…» en vez de ensanchar el panel.
	hdr.clip_text = true
	hdr.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hdr.add_theme_color_override("font_color", _TEXT)
	hdr.add_theme_font_size_override("font_size", 11)
	var fv := FontVariation.new()
	fv.base_font = ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() and ThemeDB.get_project_theme().default_font else ThemeDB.fallback_font
	fv.variation_embolden = 0.45
	hdr.add_theme_font_override("font", fv)
	hdr.set_meta("tp_header", true)
	header_box.add_child(hdr)

	# Micro-icono Restablecer transformación (sustituye el botón voluminoso inferior)
	var btn_reset := _make_icon_button("↺", "Restablecer transformación (Reset X, Y, Rotación, Esquinas)")
	btn_reset.pressed.connect(_on_reset)
	header_box.add_child(btn_reset)

	var btn_rot_ccw := _make_icon_button("↺90", "Rotar -90° antihorario")
	btn_rot_ccw.pressed.connect(rotate_ccw)
	header_box.add_child(btn_rot_ccw)

	var btn_rot_cw := _make_icon_button("↻90", "Rotar +90° horario")
	btn_rot_cw.pressed.connect(rotate_cw)
	header_box.add_child(btn_rot_cw)

	_btn_presets = _make_icon_button("📐", "Configuración de tamaño de página o elementos (Papel, Dispositivos, Red social, Logo, Icono)")
	var preset_tex := _icon_blanco("res://icon/UI/preset_menu.svg")
	if preset_tex:
		_btn_presets.icon = preset_tex
		_btn_presets.text = ""
		_btn_presets.expand_icon = true
	_btn_presets.pressed.connect(_toggle_presets_window)
	_update_toggle_button(_btn_presets, is_instance_valid(_config_window) and _config_window.visible)
	header_box.add_child(_btn_presets)

	# ── Fila 1: X [ 0 ] | Y [ 0 ] ── (con su etiqueta encima, como Figma)
	root.add_child(_sub_label(tr("Posición")))
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	root.add_child(row1)
	row1.add_child(_make_field("pos_x", "X"))
	row1.add_child(_make_field("pos_y", "Y"))
	# Position lock: locks the object on the canvas (same lock as the layers panel)
	_btn_lock_position = _make_icon_button("", "Bloquear objeto (no se podrá mover ni seleccionar en el lienzo)")
	_btn_lock_position.custom_minimum_size = Vector2(26, 26)
	_btn_lock_position.icon = _icon_blanco("res://icon/UI/menu/toggle_lock.svg")
	_btn_lock_position.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_btn_lock_position.pressed.connect(func(): ContextMenuActions.execute("toggle_lock", self))
	row1.add_child(_btn_lock_position)

	# ── Fila 2: W [ 0 ] | H [ 0 ] (con icono de cadena para bloquear proporción entre W y H) ──
	root.add_child(_sub_label(tr("Dimensiones")))
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	root.add_child(row2)
	row2.add_child(_make_field("width", "W"))
	row2.add_child(_make_field("height", "H"))

	_btn_aspect = _make_icon_button("", "Bloquear proporciones (W / H)")
	_btn_aspect.custom_minimum_size = Vector2(26, 26)
	_btn_aspect.icon = _icon_blanco("res://icon/UI/menu/link.svg")
	_btn_aspect.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_btn_aspect.pressed.connect(_toggle_aspect_lock)
	_update_toggle_button(_btn_aspect, _aspect_locked)
	row2.add_child(_btn_aspect)

	# ── Fila 3 (como Figma): rotación · radio de las 4 esquinas · «⊞» separar.
	# La rejilla TL TR / BL BR solo aparece con «⊞» (o si ya son distintas).
	var lab_row := HBoxContainer.new()
	lab_row.add_theme_constant_override("separation", 6)
	root.add_child(lab_row)
	var l_rot := _sub_label(tr("Rotación"))
	l_rot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab_row.add_child(l_rot)
	_radius_label = _sub_label(tr("Radio de esquina"))
	_radius_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab_row.add_child(_radius_label)
	var lab_pad := Control.new()
	lab_pad.custom_minimum_size = Vector2(26, 0)
	lab_row.add_child(lab_pad)
	_radius_pad = lab_pad
	var row_rot := HBoxContainer.new()
	row_rot.add_theme_constant_override("separation", 6)
	root.add_child(row_rot)
	_rot = _make_dial(Dial.Kind.ROTATION, "∠", 360.0)
	_rot.tooltip_text = tr("Rotación")
	row_rot.add_child(_rot)
	_radius_all = Dial.new(Dial.Kind.RADIUS, "◜", 400.0)
	_radius_all.name = "RadiusAll"
	_radius_all.tooltip_text = tr("Radio de las esquinas (las 4)")
	_radius_all.tint(_ACCENT, _MUTED, _BG_CARD, _BORDER, _TEXT)
	_radius_all.drag_started.connect(func():
		_radius_link = true
		_snap_prop("corner_tl"))
	_radius_all.value_changed.connect(func(v):
		_radius_link = true
		_preview("corner_tl", v))
	_radius_all.drag_ended.connect(func():
		_radius_link = true
		_commit_prop("corner_tl")
		_radius_link = false)
	_radius_all.submitted.connect(func(v):
		_radius_link = true
		_on_dial_submitted(v, "corner_tl")
		_radius_link = false)
	row_rot.add_child(_radius_all)
	_btn_indep = _make_icon_button("⊞", tr("Esquinas por separado"))
	_btn_indep.name = "CornersIndependent"
	_btn_indep.custom_minimum_size = Vector2(26, 26)
	_btn_indep.add_theme_font_size_override("font_size", 13)
	_btn_indep.pressed.connect(func():
		_indep = not _indep
		_update_toggle_button(_btn_indep, _indep)
		if is_instance_valid(_corners_grid):
			_corners_grid.visible = _indep)
	row_rot.add_child(_btn_indep)
	_corners_block = [_radius_all, _btn_indep, _radius_label, _radius_pad]
	_btn_link_corners = null

	_corners_grid = GridContainer.new()
	_corners_grid.name = "CornersGrid"
	_corners_grid.columns = 2
	_corners_grid.add_theme_constant_override("h_separation", 6)
	_corners_grid.add_theme_constant_override("v_separation", 6)
	_corners_grid.visible = false
	root.add_child(_corners_grid)
	_corners_container = null
	for spec in [["corner_tl", "TL"], ["corner_tr", "TR"], ["corner_bl", "BL"], ["corner_br", "BR"]]:
		var d := _make_dial(Dial.Kind.RADIUS, spec[1], 400.0)
		d.tooltip_text = tr("Radio de esquina %s") % spec[1]
		_corners[spec[0]] = d
		_corners_grid.add_child(d)
	var resp_smart: Control = preload("res://script_gdscript/ui/components/responsive_deform_section.gd").new()
	root.add_child(resp_smart)

func _make_icon_button(txt: String, tooltip: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.tooltip_text = tooltip
	b.custom_minimum_size = Vector2(26, 26)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 10)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm != null and tm.has_method("style_button"):
		tm.style_button(b, false, 4)
	else:
		var sb := StyleBoxFlat.new()
		sb.bg_color = _BG_CARD
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(1)
		sb.border_color = _BORDER
		sb.set_content_margin_all(2)
		b.add_theme_stylebox_override("normal", sb)
		var sb_h := sb.duplicate() as StyleBoxFlat
		sb_h.bg_color = _BG_HOVER
		b.add_theme_stylebox_override("hover", sb_h)
		b.add_theme_color_override("font_color", _MUTED)
		b.add_theme_color_override("font_hover_color", _TEXT)
	return b

## style_button() ya pone icon_normal_color = ICON_PRIMARY en el botón (línea
## arriba, vía tm.style_button) — pero ese color multiplica sobre la textura
## del icono, y preset_menu.svg trae dos colores fijos (#2C2D30 casi negro +
## #0A84FF, que además no coincide con NINGÚN accent real de los 5 presets de
## ThemeManager — es un azul de export genérico, no del tema). El resultado
## sin esto: el trazo casi negro se apaga según el preset y los puntos
## quedan con un azul desteñido impredecible. Blanquear los píxeles antes de
## crear la textura deja que icon_normal_color sí tiña de forma predecible,
## igual que el resto de iconos del panel — se pierde el acento de color de
## los dos puntos, pero se gana que el icono se vea bien en los 5 presets.
static var _icon_cache: Dictionary = {}
static func _icon_blanco(path: String) -> Texture2D:
	if _icon_cache.has(path):
		return _icon_cache[path]
	var src: Texture2D = load(path)
	var tex: Texture2D = src
	if src:
		var img := src.get_image()
		if img:
			img.convert(Image.FORMAT_RGBA8)
			for y in img.get_height():
				for x in img.get_width():
					var a := img.get_pixel(x, y).a
					if a > 0.0:
						img.set_pixel(x, y, Color(1, 1, 1, a))
			tex = ImageTexture.create_from_image(img)
	_icon_cache[path] = tex
	return tex

func _update_toggle_button(b: Button, active: bool) -> void:
	if b == null:
		return
	var tm := get_node_or_null("/root/ThemeManager")
	if tm != null and tm.has_method("style_button"):
		tm.style_button(b, active, 4)
		return
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(2)
	sb.set_border_width_all(1)
	if active:
		sb.bg_color = tm.get_color(tm.Slot.ACCENT_SOFT) if (tm != null and "Slot" in tm) else Color(0.85, 0.90, 1.0, 1.0)
		sb.border_color = _ACCENT
		b.add_theme_color_override("font_color", _ACCENT)
	else:
		sb.bg_color = _BG_CARD
		sb.border_color = _BORDER
		b.add_theme_color_override("font_color", _MUTED)
	b.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate() as StyleBoxFlat
	if not active:
		sb_h.bg_color = _BG_HOVER
	b.add_theme_stylebox_override("hover", sb_h)

func _toggle_aspect_lock() -> void:
	_aspect_locked = not _aspect_locked
	if _aspect_locked:
		var w: float = float(_fields["width"].value)
		var h: float = maxf(1.0, float(_fields["height"].value))
		_aspect_ratio = w / h
	_update_toggle_button(_btn_aspect, _aspect_locked)

func _toggle_link_corners() -> void:
	_corners_linked = not _corners_linked
	if is_instance_valid(_btn_link_corners):
		_update_toggle_button(_btn_link_corners, _corners_linked)
	if is_instance_valid(_corners_container):
		_corners_container.visible = not _corners_linked

func _toggle_presets_window() -> void:
	if not is_instance_valid(_config_window):
		_init_config_window()
	if not is_instance_valid(_config_window):
		return
	_config_window.visible = !_config_window.visible
	if _config_window.visible:
		_position_config_window()
	if _btn_presets:
		_update_toggle_button(_btn_presets, _config_window.visible)

func _position_config_window() -> void:
	if not is_instance_valid(_config_window):
		return
	_config_window.top_level = true
	_config_window.z_index = 30
	# UX-22: con su tamaño REAL y siempre entero dentro de la ventana (antes
	# ancho fijo de 340 y sin límite por abajo: podía salirse de la pantalla).
	var vp_rect := get_viewport_rect()
	var safe := Rect2(vp_rect.position + Vector2(28, 28), vp_rect.size - Vector2(36, 36))
	var win: Vector2 = _config_window.get_combined_minimum_size().max(_config_window.size)
	# Junto a la TARJETA entera que contiene este bloque (el inspector
	# flotante de Smart), no junto al bloque «Diseño»: éste es más estrecho y
	# la ventana acababa encima del inspector.
	var host := _host_rect(vp_rect)
	var room_left := host.position.x - safe.position.x
	var room_right := safe.end.x - host.end.x
	var x: float
	if room_right >= win.x + 8.0 and (room_right >= room_left or room_left < win.x + 8.0):
		x = host.end.x + 8.0                               # a la derecha
	elif room_left >= win.x + 8.0:
		x = host.position.x - win.x - 8.0                  # a la izquierda
	else:
		x = host.end.x + 8.0 if room_right >= room_left else host.position.x - win.x - 8.0
	x = clampf(x, safe.position.x, maxf(safe.position.x, safe.end.x - win.x))
	var y := clampf(host.position.y, safe.position.y, maxf(safe.position.y, safe.end.y - win.y))
	_config_window.global_position = AdaptiveUIManager.fit_floating(self, Rect2(Vector2(x, y), win)).position

## Rectángulo global de la tarjeta flotante que contiene este panel: sube por
## los padres mientras no ocupen casi toda la ventana (capas a pantalla
## completa, raíz de la interfaz).
func _host_rect(vp_rect: Rect2) -> Rect2:
	var r := get_global_rect()
	var n := get_parent()
	while n is Control:
		var c := n as Control
		var gr := c.get_global_rect()
		if gr.size.x > vp_rect.size.x * 0.6 or gr.size.y > vp_rect.size.y * 0.95:
			break
		if c.is_visible_in_tree() and gr.size.x > 0.0:
			r = r.merge(gr)
		n = n.get_parent()
	return r

func _on_preset_size_applied(_w: float, _h: float, _name: String) -> void:
	_refresh()

func _on_preset_window_closed() -> void:
	if _btn_presets:
		_update_toggle_button(_btn_presets, false)

func _make_field(prop: String, lbl: String) -> Control:
	var f := Field.new(lbl, _TEXT, _MUTED, _BG_CARD, _BORDER, _ACCENT)
	if prop == "width" or prop == "height":
		f.min_value = 0.0001   # antes 1: con zoom extremo no se podían escribir tamaños pequeños
	f.drag_started.connect(func(): _snap_prop(prop))
	f.value_changed.connect(func(v): _preview(prop, v))
	f.drag_ended.connect(func(): _commit_prop(prop))
	f.submitted.connect(func(v): _on_field_submitted(v, prop))
	_fields[prop] = f
	return f

func _make_dial(kind: int, lbl: String, mx: float) -> Dial:
	var d := Dial.new(kind, lbl, mx)
	d.tint(_ACCENT, _MUTED, _BG_CARD, _BORDER, _TEXT)
	var prop := _prop_for_dial(kind, lbl)
	d.drag_started.connect(func(): _snap_prop(prop))
	d.value_changed.connect(func(v): _preview(prop, v))
	d.drag_ended.connect(func(): _commit_prop(prop))
	d.submitted.connect(func(v): _on_dial_submitted(v, prop))
	return d

func _prop_for_dial(kind: int, lbl: String) -> String:
	if kind == Dial.Kind.ROTATION:
		return "rotation"
	var m := {"⌜": "corner_tl", "TL": "corner_tl", "TR": "corner_tr", "BR": "corner_br", "BL": "corner_bl"}
	return String(m.get(lbl, ""))

# ────────────────────────────────────────────────────────── captura y preview
func _snap_prop(prop: String) -> void:
	_drag_snap.clear()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null or prop == "":
		return
	var props_to_snap := [prop]
	if _aspect_locked and (prop == "width" or prop == "height"):
		props_to_snap = ["width", "height"]
	elif (_corners_linked or _radius_link) and prop.begins_with("corner_"):
		props_to_snap = ["corner_tl", "corner_tr", "corner_br", "corner_bl"]

	for p in props_to_snap:
		_drag_snap[p] = {}
		for shape in ic.selection():
			_drag_snap[p][shape] = ic._read(shape, p)
	if ("width" in props_to_snap or "height" in props_to_snap) and ic.has_method("snapshot_live_geom"):
		ic.snapshot_live_geom(ic.selection())

## Arrastrando (hay foto inicial): como mucho UNA escritura por fotograma con
## el último valor y el aviso ligero (post_write_live), igual que al arrastrar
## en el lienzo. Sin arrastre (rueda, teclado): inmediato, como siempre.
var _pv_pending: Array = []
var _pv_queued := false

func _preview(prop: String, v: float) -> void:
	if _sync_guard or not _has_selection or prop == "":
		return
	if _drag_snap.is_empty():
		_do_preview(prop, v, false)
		return
	_pv_pending = [prop, v]
	if not _pv_queued:
		_pv_queued = true
		_flush_preview.call_deferred()

func _flush_preview() -> void:
	_pv_queued = false
	if _pv_pending.is_empty():
		return
	var pv := _pv_pending
	_pv_pending = []
	if is_instance_valid(self) and not _drag_snap.is_empty():
		_do_preview(String(pv[0]), float(pv[1]), true)

func _do_preview(prop: String, v: float, live: bool) -> void:
	if _sync_guard or not _has_selection or prop == "":
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var shapes: Array = ic.selection()
	if shapes.is_empty():
		return

	if _aspect_locked and (prop == "width" or prop == "height"):
		var w_val := v
		var h_val := v
		if prop == "width":
			w_val = maxf(1.0, v)
			h_val = maxf(1.0, w_val / maxf(_aspect_ratio, 0.0001))
			_fields["height"].set_value_silent(h_val)
		else:
			h_val = maxf(1.0, v)
			w_val = maxf(1.0, h_val * _aspect_ratio)
			_fields["width"].set_value_silent(w_val)

		for s in shapes:
			ic._write(s, "width", w_val)
			ic._write(s, "height", h_val)
	elif (_corners_linked or _radius_link) and prop.begins_with("corner_"):
		for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
			for s in shapes:
				ic._write(s, p, v)
			if _corners.has(p):
				_corners[p].set_value_silent(v)
	else:
		var p_snaps: Dictionary = _drag_snap.get(prop, {})
		var first_val: float = float(p_snaps.get(shapes[0], v)) if not p_snaps.is_empty() else v
		var delta := v - first_val
		for s in shapes:
			if p_snaps.has(s) and (p_snaps[s] is float or p_snaps[s] is int):
				var target_v := float(p_snaps[s]) + delta
				if prop == "width" or prop == "height":
					target_v = maxf(1.0, target_v)
				ic._write(s, prop, target_v)
			else:
				ic._write(s, prop, v)

	if live:
		# sin sincronizar los demás paneles (~3-5 ms por fotograma): este campo
		# ya muestra su valor y el compañero (H con candado) se puso arriba;
		# al soltar, el paso de deshacer hace el aviso completo
		ic.post_write_live(false)
	else:
		ic._post_write()

func _commit_prop(prop: String) -> void:
	if _sync_guard or prop == "" or _drag_snap.is_empty():
		return
	# el último valor del arrastre, antes de crear el paso de deshacer
	if not _pv_pending.is_empty():
		_flush_preview()
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		_drag_snap.clear()
		return

	if _aspect_locked and (prop == "width" or prop == "height"):
		var multi := {}
		if _drag_snap.has("width"): multi["width"] = _drag_snap["width"]
		if _drag_snap.has("height"): multi["height"] = _drag_snap["height"]
		if ic.has_method("commit_live_multi"):
			ic.commit_live_multi(multi, "Inspector · size")
		else:
			for p in multi: ic.commit_live(p, multi[p])
	elif (_corners_linked or _radius_link) and prop.begins_with("corner_"):
		var multi := {}
		for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
			if _drag_snap.has(p): multi[p] = _drag_snap[p]
		if ic.has_method("commit_live_multi"):
			ic.commit_live_multi(multi, "Inspector · corners")
		else:
			for p in multi: ic.commit_live(p, multi[p])
	else:
		var snaps: Dictionary = _drag_snap.get(prop, {})
		if not snaps.is_empty():
			ic.commit_live(prop, snaps)
	_drag_snap.clear()

func _on_field_submitted(v: float, prop: String) -> void:
	if _sync_guard:
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return

	if _aspect_locked and (prop == "width" or prop == "height"):
		if prop == "width":
			var new_w := maxf(1.0, v)
			var new_h := maxf(1.0, new_w / maxf(_aspect_ratio, 0.0001))
			if ic.has_method("apply_multi"):
				ic.apply_multi({"width": new_w, "height": new_h}, "Inspector · size")
			else:
				ic.apply("width", new_w)
				ic.apply("height", new_h)
		else:
			var new_h := maxf(1.0, v)
			var new_w := maxf(1.0, new_h * _aspect_ratio)
			if ic.has_method("apply_multi"):
				ic.apply_multi({"width": new_w, "height": new_h}, "Inspector · size")
			else:
				ic.apply("height", new_h)
				ic.apply("width", new_w)
	else:
		ic.apply(prop, v)

func _on_dial_submitted(v: float, prop: String) -> void:
	if _sync_guard or prop == "":
		return
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	if (_corners_linked or _radius_link) and prop.begins_with("corner_"):
		if ic.has_method("apply_multi"):
			var multi := {}
			for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
				multi[p] = v
			ic.apply_multi(multi, "Inspector · corners")
		else:
			for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
				ic.apply(p, v)
	else:
		ic.apply(prop, v)

# ────────────────────────────────────────────────────────── acciones rápidas
func rotate_cw() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var props: Dictionary = ic.current_props()
	var cur: float = float(props.get("rotation", {}).get("value", 0.0))
	ic.apply("rotation", fposmod(cur + 90.0, 360.0))

func rotate_ccw() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var props: Dictionary = ic.current_props()
	var cur: float = float(props.get("rotation", {}).get("value", 0.0))
	ic.apply("rotation", fposmod(cur - 90.0, 360.0))

func _on_reset() -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	ic.apply("rotation", 0.0)
	for p in ["corner_tl", "corner_tr", "corner_br", "corner_bl"]:
		ic.apply(p, 0.0)

# ─────────────────────────────────────────────────── sincronía con selección
func _on_props(props: Dictionary) -> void:
	if not is_inside_tree():
		return
	_refresh(props)

func _refresh(props: Dictionary = {}) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	if props.is_empty():
		props = ic.current_props()
	_has_selection = not props.is_empty()
	_sync_guard = true
	for prop in _fields:
		var f: Field = _fields[prop]
		if props.has(prop) and not props[prop]["mixed"]:
			f.enabled = true
			f.set_value_silent(float(props[prop]["value"]))
		elif props.has(prop):
			f.set_disabled_text("—")
		else:
			f.set_disabled_text("")
	if props.has("rotation") and not props["rotation"]["mixed"]:
		_rot.set_value_silent(fposmod(float(props["rotation"]["value"]), 360.0))
	for prop in _corners:
		if props.has(prop) and not props[prop]["mixed"]:
			_corners[prop].set_value_silent(float(props[prop]["value"]))
	var has_corners := props.has("corner_tl")
	for c in _corners_block:
		if is_instance_valid(c):
			c.visible = has_corners
	# radio único: el valor si las 4 son iguales; si no, «—» y la rejilla a la vista
	var same := true
	var r0 := 0.0
	if has_corners:
		r0 = float(props["corner_tl"]["value"])
		for p in ["corner_tr", "corner_br", "corner_bl"]:
			if not props.has(p) or bool(props[p]["mixed"]) or absf(float(props[p]["value"]) - r0) > 0.001:
				same = false
		if bool(props["corner_tl"]["mixed"]):
			same = false
	if is_instance_valid(_radius_all) and has_corners:
		if same:
			_radius_all.set_value_silent(r0)
		elif _radius_all.has_method("set_disabled_text"):
			_radius_all.set_disabled_text("—")
	if not same and not _indep:
		_indep = true
		if is_instance_valid(_btn_indep):
			_update_toggle_button(_btn_indep, true)
	if is_instance_valid(_corners_grid):
		_corners_grid.visible = has_corners and _indep

	if props.has("width") and props.has("height") and not _aspect_locked:
		var w: float = float(props["width"].get("value", 100.0))
		var h: float = maxf(1.0, float(props["height"].get("value", 100.0)))
		_aspect_ratio = w / h

	_sync_guard = false
