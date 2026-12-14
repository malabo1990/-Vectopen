# =============================================================================
# VECTOPEN — CAMPO NUMÉRICO PROFESIONAL (estilo Figma / Illustrator)
# RUTA: res://script_gdscript/ui/pro/pro_num_field.gd
# [icono o letra][valor][unidad] en una sola caja de 24 px:
#   · arrastrar sobre el icono O sobre el número ajusta el valor: en
#     horizontal (derecha = más) o en vertical (arriba = más), según hacia
#     dónde se mueva primero (Mayús / Ctrl ×10, Alt ×0,1) → `scrub_changed` en vivo
#     y `scrub_ended` al soltar; un clic sin arrastrar entra a escribir.
#     Se mide con la posición ABSOLUTA, sin capturar ni ocultar el ratón:
#     con un lápiz de tableta (modo absoluto) la captura hacía saltar o
#     congelaba el valor;
#   · el texto acepta expresiones ("12*2", "24+6") y se confirma con Intro o
#     al perder el foco; Flecha arriba/abajo = ±paso (Shift ×10);
#   · `set_mixed(true)` muestra "Mixto" cuando la selección no coincide.
# API compatible con SpinBoxValue: value / min_value / max_value / step /
# suffix / set_value_no_signal / value_changed.
# =============================================================================
class_name ProNumField
extends PanelContainer

signal value_changed(value: float)
signal scrub_changed(value: float)
signal scrub_ended(value: float)

const H := 24

var min_value: float = 0.0
var max_value: float = 100.0
var step: float = 1.0
## Paso adaptado al valor (grosores): ver NumericField.adaptive_step.
var adaptive_step: bool = false
const _NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
var suffix: String = "":
	set(v):
		suffix = v
		if is_instance_valid(_suffix):
			_suffix.text = v
			_suffix.visible = v != ""
var value: float = 0.0:
	set(v):
		var nv := _clamp(v)
		var changed := not is_equal_approx(nv, value)
		value = nv
		_mixed = false
		_refresh_text()
		if changed:
			value_changed.emit(value)

## Opcional: convierte un texto con unidad («2pt», «0.5 mm») al valor del
## campo; devuelve null si no lo entiende (sigue el análisis normal).
var unit_parser: Callable = Callable()
var _icon_path: String = ""
var _glyph: String = ""
var _lead: Control = null
var _edit: LineEdit = null
var _suffix: Label = null
var _mixed := false
var _placeholder := "Mixto"
var _hover := false
var _scrub := {"active": false, "x": 0.0, "v0": 0.0, "moved": false}

## `icon_path` (SVG de 16 px) o `glyph` (letra corta, p.ej. "W") a la izquierda.
func _init(icon_path: String = "", glyph: String = "", tip: String = "") -> void:
	_icon_path = icon_path
	_glyph = glyph
	tooltip_text = tip
	custom_minimum_size = Vector2(0, H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# La caja entera recibe el ratón (arrastre); el LineEdit solo mientras
	# se escribe (si no, el clic le daría el foco antes de poder arrastrar).
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	if _icon_path != "":
		var tr_ := TextureRect.new()
		tr_.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		tr_.custom_minimum_size = Vector2(20, H - 2)
		_lead = tr_
	else:
		var l := Label.new()
		l.text = _glyph
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(18 if _glyph.length() <= 1 else 26, H - 2)
		l.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		_lead = l
	_lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Sin icono ni letra: un margen pequeño en vez de 18 px vacíos
	if _icon_path == "" and _glyph == "":
		_lead.custom_minimum_size.x = 6
	row.add_child(_lead)
	_edit = LineEdit.new()
	_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit.custom_minimum_size = Vector2(24, H - 2)
	_edit.flat = true
	# Valor CENTRADO en su caja (2026-12-14: antes pegado a la izquierda)
	_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Por defecto LineEdit reserva 4 caracteres: en filas de 3 campos
	# estrechas (192 px) desbordaba el panel.
	_edit.add_theme_constant_override("minimum_character_width", 2)
	_edit.select_all_on_focus = true
	_edit.caret_blink = true
	_edit.context_menu_enabled = false
	_edit.tooltip_text = tip
	_edit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edit.text_submitted.connect(func(_t: String) -> void: _commit_text(); _edit.release_focus())
	_edit.focus_exited.connect(func() -> void:
		_edit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_commit_text())
	_edit.focus_entered.connect(_restyle)
	_edit.gui_input.connect(_on_edit_input)
	row.add_child(_edit)
	_suffix = Label.new()
	_suffix.text = suffix
	_suffix.visible = suffix != ""
	_suffix.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_suffix.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	_suffix.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_suffix)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(4, 0)
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)
	mouse_entered.connect(func() -> void: _hover = true; _restyle())
	mouse_exited.connect(func() -> void: _hover = false; _restyle())

func _ready() -> void:
	_refresh_text()
	apply_theme()

func set_value_no_signal(v: float) -> void:
	if is_scrubbing():
		return   # la sincronización externa no pisa el valor que se arrastra
	_mixed = false
	_set_raw(_clamp(v))

## Sin valor común: campo vacío con `placeholder` ("Mixto" o "—" sin selección).
func set_mixed(mixed: bool, placeholder: String = "Mixto") -> void:
	if is_scrubbing():
		return
	_mixed = mixed
	_placeholder = placeholder
	_refresh_text()

func is_mixed() -> bool:
	return _mixed

func line_edit() -> LineEdit:
	return _edit

func _set_raw(v: float) -> void:
	# Asigna sin pasar por el setter (no emite).
	set_block_signals(true)
	value = v
	set_block_signals(false)
	_refresh_text()

func _clamp(v: float) -> float:
	var out := clampf(v, min_value, max_value)
	if adaptive_step:
		return snappedf(out, 0.0001)
	if step > 0.0:
		out = snappedf(out, step)
	return out

func _fmt(v: float) -> String:
	if step >= 1.0 and is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	if adaptive_step or absf(v) < 1.0:
		var t := String.num(v, _NF.adapt_decimals(v))
		if t.contains("."):
			t = t.rstrip("0").trim_suffix(".")
		return t
	return String.num(v, 2).trim_suffix("0").trim_suffix("0").trim_suffix(".")

func _refresh_text() -> void:
	if not is_instance_valid(_edit) or _edit.has_focus():
		return
	# Solo si cambia: reasignar el MISMO texto re-maquetaba el LineEdit y
	# recolocaba el inspector entero en cada clic.
	var want_text := "" if _mixed else _fmt(value)
	var want_ph := tr(_placeholder) if _mixed else ""
	if _edit.placeholder_text != want_ph:
		_edit.placeholder_text = want_ph
	if _edit.text != want_text:
		_edit.text = want_text

func _commit_text() -> void:
	if not is_instance_valid(_edit):
		return
	var t := _edit.text.strip_edges().replace(",", ".")
	if t == "":
		_refresh_text()
		_restyle()
		return
	var parsed := value
	var by_unit: Variant = unit_parser.call(t) if unit_parser.is_valid() else null
	if by_unit != null:
		parsed = float(by_unit)
	elif t.is_valid_float():
		parsed = t.to_float()
	else:
		var ex := Expression.new()
		if ex.parse(t) == OK:
			var r = ex.execute([], null, false)   # sin aviso si no es una fórmula
			if not ex.has_execute_failed() and (r is float or r is int):
				parsed = float(r)
	_mixed = false
	value = parsed
	_edit.text = _fmt(value)
	_restyle()

func _on_edit_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and (ev.keycode == KEY_UP or ev.keycode == KEY_DOWN):
		var mul := 10.0 if ev.shift_pressed else 1.0
		var st := _NF.adapt_step(value - (0.0 if ev.keycode == KEY_UP else _NF.adapt_step(value) * 0.5)) if adaptive_step else step
		var d := st * mul * (1.0 if ev.keycode == KEY_UP else -1.0)
		value = value + d
		_edit.text = _fmt(value)
		_edit.caret_column = _edit.text.length()
		_edit.accept_event()

## Entra a escribir: el LineEdit pasa a recibir el ratón y se selecciona todo.
func begin_edit() -> void:
	_edit.mouse_filter = Control.MOUSE_FILTER_STOP
	_edit.grab_focus()
	_edit.select_all()

func is_scrubbing() -> bool:
	return bool(_scrub["active"]) and bool(_scrub["moved"])

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_scrub = {"active": true, "v0": value, "moved": false, "axis": -1,
				"start": ev.global_position, "mul": 1.0}
		elif _scrub["active"]:
			var moved: bool = _scrub["moved"]
			_scrub["active"] = false
			if moved:
				scrub_ended.emit(value)
				value_changed.emit(value)
			else:
				begin_edit()
		accept_event()
	elif ev is InputEventMouseMotion and _scrub["active"]:
		var d: Vector2 = ev.global_position - (_scrub["start"] as Vector2)
		if not _scrub["moved"]:
			if d.length() < 3.0:
				return
			_scrub["moved"] = true
			# eje dominante del primer movimiento: horizontal o vertical
			_scrub["axis"] = 0 if absf(d.x) >= absf(d.y) else 1
		# Mayús = RÁPIDO ×10 (como Photoshop; antes Mayús frenaba ×0,1 y el
		# grosor «iba lento»), Ctrl también ×10, Alt = fino ×0,1.
		var mul := 1.0
		if Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META):
			mul = 10.0
		elif Input.is_key_pressed(KEY_ALT):
			mul = 0.1
		# Cambiar de tecla a mitad del arrastre NO hace saltar el valor: se
		# toma el valor actual como nuevo punto de partida.
		if float(_scrub.get("mul", 1.0)) != mul:
			_scrub["mul"] = mul
			_scrub["v0"] = value
			_scrub["start"] = ev.global_position
			d = Vector2.ZERO
		var acc: float = d.x if int(_scrub["axis"]) == 0 else -d.y
		var stp := maxf(step, 0.01)
		var nv := _clamp(float(_scrub["v0"]) + roundf(acc / 2.0) * stp * mul)
		if adaptive_step:
			# proporcional: ×10 sería demasiado (2 → 500 px en 60 px); ×3 rápido
			var mul_a := 2.0 if mul > 1.0 else mul
			nv = _clamp(maxf(float(_scrub["v0"]), 0.005) * pow(1.03, acc * mul_a))
		if not is_equal_approx(nv, value) or _mixed:
			_mixed = false
			_set_raw(nv)
			scrub_changed.emit(nv)
		accept_event()

## Si la caja desaparece a mitad de arrastre, terminar el arrastre.
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if _scrub.get("active", false):
			_scrub["active"] = false

## Colores del ThemeManager (claro / oscuro).
func apply_theme() -> void:
	var text := ProUIStyle.col("PANEL_TEXT")
	var muted := ProUIStyle.col("TEXT_SECONDARY")
	if _lead is TextureRect:
		(_lead as TextureRect).texture = ProUIStyle.icon(_icon_path, muted, 16)
	elif _lead is Label:
		(_lead as Label).add_theme_color_override("font_color", muted)
	_edit.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 1)
	_edit.add_theme_color_override("font_color", text)
	_edit.add_theme_color_override("caret_color", text)
	_edit.add_theme_color_override("font_placeholder_color", muted)
	_edit.add_theme_color_override("selection_color", Color(ProUIStyle.col("ACCENT"), 0.35))
	var empty := StyleBoxEmpty.new()
	for k in ["normal", "focus", "read_only"]:
		_edit.add_theme_stylebox_override(k, empty)
	_suffix.add_theme_color_override("font_color", muted)
	_restyle()

func _restyle() -> void:
	if not is_instance_valid(_edit):
		return
	var focused := _edit.has_focus()
	var border := ProUIStyle.col("ACCENT") if focused else (ProUIStyle.col("BORDER_STRONG") if _hover else ProUIStyle.col("INPUT_BORDER"))
	var sb := ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 4, border, 0, 0)
	add_theme_stylebox_override("panel", sb)
