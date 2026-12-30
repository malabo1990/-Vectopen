# =============================================================================
# RUTA: res://autoloads/UserNotices.gd
# Avisos para el usuario: una tarjeta de Vectopen (mismo fondo, borde, esquinas
# y sombra que la tarjeta rápida, con los colores del tema) arriba en el
# centro, bajo la regla. Icono de línea, mensaje y botón de cerrar. Entra y
# sale con un fundido corto. Un aviso cada vez; los demás esperan en cola. Con
# el ratón encima no se va. El lector de pantalla lo anuncia.
#
# Muestra GlobalEvents.user_notice(level, message) y los errores de exportar /
# importar, que antes se emitían sin que nadie los enseñara.
# =============================================================================
extends CanvasLayer

const SHOW_SECONDS := {"info": 3.5, "success": 3.0, "warning": 6.0, "error": 9.0}
const LEVEL_NAME := {"info": "Información", "success": "Hecho", "warning": "Aviso", "error": "Error"}
const FONT_PX := 12
const ICON_PX := 22.0         # cuadro del icono
const MAX_TEXT_W := 440.0     # a partir de aquí el mensaje pasa a otra línea
const GAP_TOP := 10.0         # separación con la regla o el borde superior
const SLIDE := 6.0            # recorrido de la entrada y la salida
const MAX_QUEUE := 6

## Contenedor raíz (las pruebas lo buscan por nombre).
var _box: Control
## Últimos avisos mostrados [level, message] — para pruebas y depuración.
var history: Array = []
var _queue: Array = []
var _busy := false
var _current: Control = null
var _hide_timer: Timer = null

func _ready() -> void:
	layer = 120
	_box = Control.new()
	_box.name = "Notices"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_box)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm:
		tm.theme_changed.connect(func(_m: String) -> void: _paint(_current))
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		if ge.has_signal("user_notice"):
			ge.user_notice.connect(show_notice)
		if ge.has_signal("export_error"):
			ge.export_error.connect(_on_export_error)
		if ge.has_signal("import_error"):
			ge.import_error.connect(_on_import_error)

func _on_export_error(fmt = "", msg = "") -> void:
	show_notice("error", ("No se pudo exportar %s: %s" % [str(fmt), str(msg)]) if str(msg) != "" else "No se pudo exportar %s." % str(fmt),
		Callable(), "Exportar " + str(fmt).to_upper())

func _on_import_error(fmt = "", msg = "") -> void:
	show_notice("error", ("No se pudo importar %s: %s" % [str(fmt), str(msg)]) if str(msg) != "" else "No se pudo importar %s." % str(fmt),
		Callable(), "Importar " + str(fmt).to_upper())

## Muestra un aviso. level: "info" | "success" | "warning" | "error".
## `action` (opcional): el clic en el aviso la ejecuta (p. ej. «Enviar a
## técnico» abre el diálogo de contacto) en vez de solo cerrarlo.
## Todo aviso de ERROR (de cualquier función) entra en la lista de fallos
## del informe «Contactar / informar de un error». `feature` = qué función
## (si no se da, «Aviso de error»).
func show_notice(level: String, message: String, action: Callable = Callable(), feature: String = "") -> void:
	if level == "error" and not message.begins_with(tr("Se ha producido un error interno")):
		load("res://script_gdscript/system/bug_report.gd").capture_feature(
			feature if feature != "" else "Aviso de error", "aviso al usuario", message, {}, false)
	message = tr(message)   # los avisos fijos se escriben en español y se traducen aquí
	history.append([level, message])
	if history.size() > 50:
		history.pop_front()
	if _queue.size() >= MAX_QUEUE:
		_queue.pop_front()
	_queue.append([level, message, action])
	if not _busy:
		_next()

func _next() -> void:
	if _queue.is_empty() or not is_instance_valid(_box):
		_busy = false
		return
	_busy = true
	var item: Array = _queue.pop_front()
	_present(String(item[0]), tr(String(item[1])))
	if item.size() > 2 and (item[2] as Callable).is_valid() and is_instance_valid(_current):
		_current.set_meta("action", item[2])
		_current.tooltip_text = tr("Clic para enviar el informe al técnico")
		_current.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

# ── tarjeta ──────────────────────────────────────────────────────────────────
func _present(level: String, message: String) -> void:
	var card := PanelContainer.new()
	card.name = "Notice"
	card.set_meta("level", level if SHOW_SECONDS.has(level) else "info")
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var mark := Control.new()
	mark.name = "Mark"
	mark.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(_draw_mark.bind(mark, card))
	row.add_child(mark)

	var lbl := Label.new()
	lbl.name = "Message"
	lbl.text = message
	lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl.add_theme_font_size_override("font_size", FONT_PX)
	lbl.set("accessibility_name", "%s: %s" % [tr(LEVEL_NAME[card.get_meta("level")]), message])
	lbl.set("accessibility_live", 2 if level in ["error", "warning"] else 1)   # urgente / sin interrumpir
	row.add_child(lbl)

	var x := Button.new()
	x.name = "Close"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(22, 22)
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.tooltip_text = tr("Cerrar")
	x.set("accessibility_name", tr("Cerrar"))
	x.pressed.connect(_dismiss_by_id.bind(card.get_instance_id()))
	row.add_child(x)

	_box.add_child(card)
	_current = card
	_paint(card)
	card.gui_input.connect(_on_card_input)

	# Una línea si cabe; si no, varias (alto calculado ya, sin esperar un cuadro).
	var font := lbl.get_theme_font("font")
	var one := font.get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x + 2.0
	if one > MAX_TEXT_W:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(MAX_TEXT_W,
			font.get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, MAX_TEXT_W, FONT_PX).y)

	_smooth()
	var top := _top()
	var sz := card.get_combined_minimum_size()
	card.offset_left = -roundf(sz.x / 2.0)
	card.offset_right = card.offset_left + sz.x
	card.offset_top = top - SLIDE
	card.offset_bottom = card.offset_top + sz.y
	card.modulate.a = 0.0
	var tw := card.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.16)
	tw.tween_property(card, "position:y", top, 0.2)

	_hide_timer = Timer.new()
	_hide_timer.one_shot = true
	_hide_timer.wait_time = SHOW_SECONDS[card.get_meta("level")]
	_hide_timer.timeout.connect(_dismiss_by_id.bind(card.get_instance_id()))
	card.add_child(_hide_timer)
	_hide_timer.start()
	# con el ratón encima, el tiempo se para
	var t := _hide_timer
	card.mouse_entered.connect(func() -> void: t.paused = true)
	card.mouse_exited.connect(func() -> void: t.paused = card.get_global_rect().has_point(card.get_global_mouse_position()))
	x.mouse_exited.connect(func() -> void: t.paused = card.get_global_rect().has_point(card.get_global_mouse_position()))

## En reposo la app baja a 10 fotogramas por segundo: se despierta para que el
## fundido no vaya a saltos (vuelve sola al reposo a los 3 s).
func _smooth() -> void:
	var pm := get_node_or_null("/root/PerformanceManager")
	if pm:
		pm.mark_activity()

## Bajo la regla horizontal si se ve; si no, junto al borde superior.
func _top() -> float:
	var regla := get_tree().get_first_node_in_group(&"regla_lienzo")
	if regla:
		var h := regla.get("regla_horizontal") as Control
		if is_instance_valid(h) and h.is_visible_in_tree():
			return maxf(0.0, h.get_global_rect().end.y) + GAP_TOP
	return GAP_TOP

## Colores del tema (también si se cambia de tema con el aviso a la vista).
func _paint(card: Control) -> void:
	if not is_instance_valid(card):
		return
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 10, ProUIStyle.col("BORDER"), 8, 7)
	sb.shadow_color = Color(0, 0, 0, 0.28 if ProUIStyle.is_dark() else 0.12)
	sb.shadow_size = 12
	card.add_theme_stylebox_override("panel", sb)
	(card.find_child("Message", true, false) as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	var x := card.find_child("Close", true, false) as Button
	x.icon = ProUIStyle.icon("res://icon/UI/close.svg", ProUIStyle.col("TEXT_SECONDARY"), 12)
	var none := Color(0, 0, 0, 0)
	x.add_theme_stylebox_override("normal", ProUIStyle.flat(none, 5))
	x.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 5))
	x.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 5))
	(card.find_child("Mark", true, false) as Control).queue_redraw()

## Color del nivel, llevado hacia el del texto hasta que contrasta (≥ 4,5).
func accent(level: String) -> Color:
	var c: Color
	match level:
		"success": c = Color("#2fa866")
		"warning": c = ProUIStyle.col("WARNING")
		"error": c = Color("#e5484d")
		_: c = ProUIStyle.interactive()
	var bg := ProUIStyle.col("PANEL_BG")
	for i in 10:
		if _contrast(c, bg) >= 4.5:
			break
		c = c.lerp(ProUIStyle.col("PANEL_TEXT"), 0.15)
	return c

static func _contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance()
	var lb := b.srgb_to_linear().get_luminance()
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## Icono de línea fina, como los de la app; cada nivel tiene su forma (no
## depende solo del color).
func _draw_mark(m: Control, card: Control) -> void:
	var level := String(card.get_meta("level"))
	var c := accent(level)
	var o := m.size / 2.0
	const W := 1.5
	m.draw_style_box(ProUIStyle.flat(Color(c, 0.12), 6), Rect2(Vector2.ZERO, m.size))
	match level:
		"success":
			m.draw_polyline(PackedVector2Array([o + Vector2(-4.5, 0.5), o + Vector2(-1.5, 3.5), o + Vector2(4.5, -3.5)]), c, W, true)
		"warning":
			m.draw_polyline(PackedVector2Array([o + Vector2(0, -6), o + Vector2(6.5, 5), o + Vector2(-6.5, 5), o + Vector2(0, -6), o + Vector2(0.6, -5)]), c, W, true)
			m.draw_line(o + Vector2(0, -2), o + Vector2(0, 1.5), c, W, true)
			m.draw_circle(o + Vector2(0, 3.3), 0.9, c, true, -1.0, true)
		"error":
			m.draw_arc(o, 6.5, 0.0, TAU, 32, c, W, true)
			m.draw_line(o + Vector2(-2.3, -2.3), o + Vector2(2.3, 2.3), c, W, true)
			m.draw_line(o + Vector2(2.3, -2.3), o + Vector2(-2.3, 2.3), c, W, true)
		_:
			m.draw_arc(o, 6.5, 0.0, TAU, 32, c, W, true)
			m.draw_circle(o + Vector2(0, -2.8), 0.9, c, true, -1.0, true)
			m.draw_line(o + Vector2(0, -0.5), o + Vector2(0, 3.3), c, W, true)

func _on_card_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and is_instance_valid(_current):
		if _current.has_meta("action") and not _current.has_meta(&"closing"):
			(_current.get_meta("action") as Callable).call_deferred()
		_dismiss_by_id(_current.get_instance_id())

func _dismiss_by_id(cid: int) -> void:
	var card := instance_from_id(cid) as Control
	if card == null or card.is_queued_for_deletion() or card.has_meta(&"closing"):
		return
	card.set_meta(&"closing", true)
	_smooth()
	var tw := card.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(card, "modulate:a", 0.0, 0.14)
	tw.tween_property(card, "position:y", card.position.y - SLIDE, 0.14)
	tw.chain().tween_callback(_finish_by_id.bind(cid))

func _finish_by_id(cid: int) -> void:
	var card := instance_from_id(cid) as Node
	if card:
		card.queue_free()
	if _current != null and (not is_instance_valid(_current) or _current.get_instance_id() == cid):
		_current = null
	_next()
