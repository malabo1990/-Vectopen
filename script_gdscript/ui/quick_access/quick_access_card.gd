# =============================================================================
# RUTA: res://script_gdscript/ui/quick_access/quick_access_card.gd
# Tarjeta del ACCESO RÁPIDO (Smart, clic derecho en el lienzo): título del
# contexto, acciones grandes (con número: teclas 1-9), valores rápidos
# (colores, opacidad, tamaño de letra) y «Más opciones» (= Alt + clic
# derecho, el panel de siempre). Esc o clic fuera la cierran.
# Lógica en quick_access.gd. Letra de 10 px (Smart). (2026-12-13)
# =============================================================================
extends PanelContainer

signal closed

const QA = preload("res://script_gdscript/ui/quick_access/quick_access.gd")
const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")
const FONT_PX := 10
const COLS := 4

var ctx: Dictionary = {}
var action_ids: Array = []
var on_more: Callable = Callable()    # abre el panel completo (Alt + clic derecho)
var _vbox: VBoxContainer
var _title: Label
var _buttons: Array = []
# Vista en vivo de un valor (pasar el ratón): propiedad y valores de antes.
var _live_prop := ""
var _live_before := {}

func _init() -> void:
	name = "QuickAccessCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	var th := Theme.new()
	th.default_font_size = FONT_PX
	theme = th

## Monta la tarjeta para `context` y la coloca junto a `screen_pos`.
func open(context: Dictionary, screen_pos: Vector2) -> void:
	ctx = context
	action_ids = QA.actions_for(ctx, self)
	_build()
	visible = true
	reset_size()
	await get_tree().process_frame
	reset_size()
	var vp := get_viewport_rect().size
	var p := screen_pos + Vector2(12, 8)
	if p.x + size.x > vp.x - 8.0:
		p.x = screen_pos.x - size.x - 12.0
	if p.y + size.y > vp.y - 8.0:
		p.y = vp.y - size.y - 8.0
	global_position = Vector2(maxf(8.0, p.x), maxf(8.0, p.y))

func close() -> void:
	_end_preview()
	if not is_queued_for_deletion():
		closed.emit()
		queue_free()

# ══════════════════════════════ CONSTRUCCIÓN ═════════════════════════════════
func _build() -> void:
	for c in get_children():
		c.queue_free()
	_buttons.clear()
	var bg := ProUIStyle.col("PANEL_BG")
	var border := ProUIStyle.col("BORDER")
	var sb := ProUIStyle.flat(bg, 10, border, 8, 8)
	sb.shadow_color = Color(0, 0, 0, 0.28 if ProUIStyle.is_dark() else 0.12)
	sb.shadow_size = 12
	add_theme_stylebox_override("panel", sb)
	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 6)
	add_child(_vbox)
	# Título: contexto · nombre
	_title = Label.new()
	_title.name = "Title"
	var t := tr(String(QA.TITLES.get(ctx.get("kind", ""), "")))
	if int(ctx.get("count", 0)) > 1:
		t += " · %d" % int(ctx["count"])
	elif String(ctx.get("name", "")) != "":
		t += " · " + String(ctx["name"])
	_title.text = t
	_title.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	_vbox.add_child(_title)
	# Acciones
	var grid := GridContainer.new()
	grid.name = "Actions"
	grid.columns = COLS
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	_vbox.add_child(grid)
	for i in action_ids.size():
		grid.add_child(_action_button(String(action_ids[i]), i))
	# Valores rápidos
	for kind in QA.values_for(ctx):
		_values_row(String(kind))
	# Más opciones
	var more := Button.new()
	more.name = "More"
	more.flat = true
	more.focus_mode = Control.FOCUS_NONE
	more.text = tr("Más opciones (Alt + clic derecho)")
	more.alignment = HORIZONTAL_ALIGNMENT_LEFT
	more.add_theme_color_override("font_color", ProUIStyle.col("ACCENT"))
	more.pressed.connect(func() -> void:
		var cb := on_more
		close()
		if cb.is_valid():
			cb.call())
	_vbox.add_child(more)

func _action_button(id: String, i: int) -> Button:
	var b := Button.new()
	b.name = "A_" + id
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(66, 44)
	b.text = tr(QA.label(id))
	b.tooltip_text = tr(QA.label(id)) + ("  (%d)" % (i + 1) if i < 9 else "")
	b.clip_text = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	var ip := QA.icon_path(id)
	if ip != "":
		b.icon = ProUIStyle.icon(ip, ProUIStyle.col("PANEL_TEXT"), 16)
	var surface := ProUIStyle.col("PANEL_SURFACE")
	var text := ProUIStyle.col("PANEL_TEXT")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(surface, 6, Color(0, 0, 0, 0), 2, 4))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(surface.lerp(text, 0.10), 6, ProUIStyle.col("ACCENT"), 2, 4))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("ACCENT").lerp(surface, 0.7), 6, ProUIStyle.col("ACCENT"), 2, 4))
	b.add_theme_color_override("font_color", text)
	b.pressed.connect(trigger.bind(i))
	_buttons.append(b)
	return b

func _values_row(kind: String) -> void:
	var row := HBoxContainer.new()
	row.name = "V_" + kind
	row.add_theme_constant_override("separation", 3)
	var l := Label.new()
	l.custom_minimum_size = Vector2(54, 0)
	l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	row.add_child(l)
	match kind:
		"fill", "stroke":
			l.text = tr("Relleno") if kind == "fill" else tr("Color")
			var prop := "fill_color" if kind == "fill" else "stroke_color"
			for c in QA.swatches(self):
				row.add_child(_swatch(c, prop))
		"opacity":
			l.text = tr("Opacidad")
			for v in [25, 50, 75, 100]:
				row.add_child(_chip("%d %%" % v, "opacity", v / 100.0))
		"font_size":
			l.text = tr("Tamaño")
			for v in [12, 18, 24, 36, 48, 72]:
				row.add_child(_chip(str(v), "font_size", v))
		"stroke_width":
			l.text = tr("Grosor")
			for v in [0.0, 1.0, 2.0, 4.0, 8.0, 16.0]:
				row.add_child(_chip(tr("Sin") if v == 0.0 else str(int(v)), "stroke_width", v))
		"corner_radius":
			l.text = tr("Radio")
			for v in [0.0, 4.0, 8.0, 16.0, 32.0, 64.0]:
				row.add_child(_chip(str(int(v)), "corner_radius", v))
		"corner_this":
			l.text = tr("Esta esquina")
			var prop := "corner_" + String(ctx.get("corner", "tl"))
			for v in [0.0, 8.0, 16.0, 32.0, 64.0]:
				row.add_child(_chip(str(int(v)), prop, v))
	_vbox.add_child(row)

func _swatch(c: Color, prop: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(18, 18)
	b.tooltip_text = ("#" + c.to_html(c.a < 1.0)) if c.a > 0.0 else tr("Sin color")
	var border := ProUIStyle.col("BORDER")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(c, 4, border))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
	_live_hooks(b, prop, c)
	return b

func _chip(text: String, prop: String, value) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.text = text
	b.custom_minimum_size = Vector2(0, 18)
	var surface := ProUIStyle.col("PANEL_SURFACE")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(surface, 4, ProUIStyle.col("BORDER"), 5, 1))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(surface, 4, ProUIStyle.col("ACCENT"), 5, 1))
	b.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	_live_hooks(b, prop, value)
	return b

## Pasar el ratón = se ve en vivo; salir = vuelve; clic = se queda (un paso
## de deshacer).
func _live_hooks(b: Button, prop: String, value) -> void:
	b.set_meta("qa_prop", prop)
	b.set_meta("qa_value", value)
	b.mouse_entered.connect(func() -> void: preview(prop, value))
	b.mouse_exited.connect(func() -> void: _end_preview())
	b.pressed.connect(func() -> void: commit(prop, value))

# ══════════════════════════════ VISTA EN VIVO ════════════════════════════════
func _ic() -> Node:
	return get_node_or_null("/root/InspectorCore")

func preview(prop: String, value) -> void:
	var ic := _ic()
	if ic == null:
		return
	if _live_prop != prop:
		_end_preview()
		_live_prop = prop
		_live_before = {}
		for n in CMA.selection(self):
			var v = ic._read(n, prop)
			if v != null:
				_live_before[n] = v
	for n in _live_before:
		if is_instance_valid(n):
			ic._write(n, prop, value)
	ic.post_write_live(false, false)

func _end_preview() -> void:
	if _live_prop == "":
		return
	var ic := _ic()
	if ic:
		for n in _live_before:
			if is_instance_valid(n):
				ic._write(n, _live_prop, _live_before[n])
		ic.post_write_live(false, false)
	_live_prop = ""
	_live_before = {}

## Deja el valor y lo registra como UN paso de deshacer.
func commit(prop: String, value) -> void:
	var ic := _ic()
	if ic and _live_prop == prop and not _live_before.is_empty():
		for n in _live_before:
			if is_instance_valid(n):
				ic._write(n, prop, value)
		ic.commit_live(prop, _live_before)
		_live_prop = ""
		_live_before = {}
	else:
		_end_preview()
		QA.apply_value(prop, value, self)
	close()

# ══════════════════════════════ USO ══════════════════════════════════════════
## Ejecuta la acción número `i` (0 = primera) y cierra.
func trigger(i: int) -> void:
	if i < 0 or i >= action_ids.size():
		return
	var id := String(action_ids[i])
	var c := ctx
	var host := get_parent()
	visible = false
	QA.run(id, c, host if host else self)
	close()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif k >= KEY_1 and k <= KEY_9 and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
			trigger(k - KEY_1)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		# Clic fuera: se cierra y el clic sigue su camino (otro clic derecho
		# en otro sitio abre la tarjeta de ESE sitio).
		if not get_global_rect().has_point(event.position):
			close()
