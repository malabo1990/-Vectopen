# =============================================================================
# RUTA: res://script_gdscript/ui/quick_access/quick_access_card.gd
# Tarjeta del ACCESO RÁPIDO (Smart, clic derecho en el lienzo): título del
# contexto, acciones en iconos compactos (nombre al pasar el ratón; teclas
# 1-9), valores con campos que se arrastran y color con iris y «Más opciones» (= Alt + clic
# derecho, el panel de siempre). Esc o clic fuera la cierran.
# Lógica en quick_access.gd. Letra de 10 px (Smart). (2026-12-13)
# =============================================================================
extends PanelContainer

signal closed

const QA = preload("res://script_gdscript/ui/quick_access/quick_access.gd")
const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")
const FONT_PX := 10
const COLS := 8          # iconos por fila (petición del usuario 2026-12-21)
const BTN := 26          # lado del botón de acción
const LABEL_W := 50      # etiqueta de un parámetro (mínimo; ver _measure_labels)
const LABEL_MAX := 96    # …y máximo: más largo se corta (el texto entero va en el tooltip)
const FIELD_W := 62      # campo numérico
const CARD_W := 278      # ancho mínimo: rótulo + 8 iconos (todas iguales)

var ctx: Dictionary = {}
var action_ids: Array = []
var on_more: Callable = Callable()    # abre el panel completo (Alt + clic derecho)
var on_panel_tab: Callable = Callable()   # abre el panel completo en una pestaña (int)
## Botones que abren el panel completo en su pestaña (tool_in_mouse.tscn):
## 1 Alineación · 2 Disposición / Transformación · 3 Color y relleno ·
## 4 Tipografía · 5 Trazos.
const PANEL_TABS := {"qa_panel_align": 1, "qa_panel_transform": 2, "qa_panel_fill": 3, "qa_panel_typography": 4, "qa_panel_stroke": 5}
var _vbox: VBoxContainer
var _title: Label
var _hint: Label
var _hint_default := ""
var _buttons: Array = []
# Vista en vivo de un valor (pasar el ratón): propiedad y valores de antes.
var _live_prop := ""
var _live_before := {}
# Ancho de los rótulos de la 1.ª y la 2.ª columna: en alemán o ruso no caben en
# LABEL_W y cada fila empujaba sus iconos a un sitio distinto (2026-12-29).
var _lw1 := float(LABEL_W)
var _lw2 := float(LABEL_W)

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
	var pop := _color_popover() if is_inside_tree() else null
	if pop:
		pop.hide_popover()   # su muestra se va con la tarjeta
	_end_preview()
	if not is_queued_for_deletion():
		closed.emit()
		queue_free()

# ══════════════════════════════ CONSTRUCCIÓN ═════════════════════════════════
## Diseño compacto (2026-12-13, petición del usuario): título; debajo una
## línea que dice el NOMBRE de la acción al pasar el ratón; acciones como
## iconos pequeños en fila; valores con campos numéricos que se ARRASTRAN y
## color con selector de anillo (iris) para cualquier color.
func _build() -> void:
	for c in get_children():
		c.queue_free()
	_buttons.clear()
	var bg := ProUIStyle.col("PANEL_BG")
	var border := ProUIStyle.col("BORDER")
	var sb := ProUIStyle.flat(bg, 10, border, 8, 7)
	sb.shadow_color = Color(0, 0, 0, 0.28 if ProUIStyle.is_dark() else 0.12)
	sb.shadow_size = 12
	add_theme_stylebox_override("panel", sb)
	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 5)
	_vbox.custom_minimum_size.x = CARD_W
	add_child(_vbox)
	# Cabecera en UNA línea: contexto · nombre (o la acción bajo el ratón) ·
	# deshacer / rehacer
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	_vbox.add_child(top)
	_title = Label.new()
	_title.name = "Title"
	var t := tr(String(QA.TITLES.get(ctx.get("kind", ""), "")))
	if int(ctx.get("count", 0)) > 1:
		t += " · %d" % int(ctx["count"])
	_title.text = t
	_title.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	top.add_child(_title)
	_hint = Label.new()
	_hint.name = "Hint"
	_hint_default = String(ctx.get("name", "")) if int(ctx.get("count", 0)) <= 1 else ""
	_hint.text = _hint_default
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	top.add_child(_hint)
	top.add_child(_history_button("undo", tr("Deshacer  ·  Ctrl+Z")))
	top.add_child(_history_button("redo", tr("Rehacer  ·  Ctrl+Mayús+Z")))
	# Acciones: una fila por tipo con su RÓTULO a la izquierda, en la misma
	# columna que «Opacidad», «Relleno»… (2026-12-22). Las teclas 1-9 siguen
	# el orden en que se ven.
	var groups: Array = QA.action_groups(action_ids)
	var kinds: Array = QA.values_for(ctx)
	var params: Array = QA.params_for(ctx, self)
	_measure_labels(groups, kinds, params)
	action_ids = []
	var rows := VBoxContainer.new()
	rows.name = "Actions"
	rows.add_theme_constant_override("separation", 1)
	_vbox.add_child(rows)
	for ri in groups.size():
		var row := HBoxContainer.new()
		row.name = "ActionsRow%d" % ri
		row.add_theme_constant_override("separation", 4)
		rows.add_child(row)
		var rl := Label.new()
		rl.name = "GroupLabel"
		rl.text = tr(String(QA.GROUP_TITLES.get(QA.group_of(String(groups[ri][0])), "")))
		rl.custom_minimum_size = Vector2(_lw1, BTN)
		rl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		rl.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
		row.add_child(rl)
		var grid := GridContainer.new()
		grid.columns = COLS
		grid.add_theme_constant_override("h_separation", 2)
		grid.add_theme_constant_override("v_separation", 2)
		row.add_child(grid)
		for id in groups[ri]:
			grid.add_child(_action_button(String(id), action_ids.size()))
			action_ids.append(String(id))
	# Texto: el panel TIPOGRAFÍA completo dentro de la tarjeta (fuente, peso,
	# estilo, tamaño, interlineado, espaciado, B/I/U, color, mayúsculas,
	# letras avanzadas) — el mismo que el de Alt + clic derecho.
	if String(ctx.get("kind", "")) == "text":
		var typo: Control = load("res://scenes/ui/panel_tooltext.tscn").instantiate()
		typo.name = "Typography"
		var empty := StyleBoxEmpty.new()
		typo.add_theme_stylebox_override("panel", empty)
		_vbox.add_child(typo)
		_sync_typography.call_deferred(typo)
	# Valores
	if not kinds.is_empty() or not params.is_empty():
		var sep := HSeparator.new()
		sep.add_theme_stylebox_override("separator", ProUIStyle.flat(border, 0))
		sep.add_theme_constant_override("separation", 1)
		_vbox.add_child(sep)
		_params_grid(params)
		for kind in kinds:
			_values_row(String(kind))
	# Más opciones
	var more := Button.new()
	more.name = "More"
	more.flat = true
	more.focus_mode = Control.FOCUS_NONE
	more.text = tr("Más opciones  ·  Alt + clic derecho")
	more.alignment = HORIZONTAL_ALIGNMENT_LEFT
	more.custom_minimum_size = Vector2(0, 16)
	more.add_theme_constant_override("h_separation", 0)
	more.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	more.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	more.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	more.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	more.add_theme_color_override("font_hover_color", ProUIStyle.col("ACCENT"))
	more.pressed.connect(func() -> void:
		var cb := on_more
		close()
		if cb.is_valid():
			cb.call())
	_vbox.add_child(more)

## Ancho de cada columna de rótulos según el idioma: el del más largo.
func _measure_labels(groups: Array, kinds: Array, params: Array) -> void:
	var first: Array = groups.map(func(g): return String(QA.GROUP_TITLES.get(QA.group_of(String(g[0])), "")))
	var second: Array = []
	for kind in kinds:
		match String(kind):
			"fill": first.append("Relleno")
			"canvas": first.append_array(["Lienzo", "Tema", "Color"])
			_: first.append("Trazo")
	var lists: Array = params.filter(func(p): return String(QA.spec(String(p))[1]) == "option")
	var nums: Array = params.filter(func(p): return String(QA.spec(String(p))[1]) != "option")
	for col in [[lists, lists.size() > 1 and _all_short(lists)], [nums, true]]:
		for i in col[0].size():
			(second if col[1] and i % 2 == 1 else first).append(QA.short_label(String(col[0][i])))
	_lw1 = _widest(first)
	_lw2 = _widest(second)

func _widest(labels: Array) -> float:
	var font := get_theme_default_font()
	var w := float(LABEL_W)
	for t in labels:
		if font:
			w = maxf(w, ceilf(font.get_string_size(tr(String(t)), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x) + 2.0)
	return minf(w, LABEL_MAX)

## Deshacer / rehacer (en todas las tarjetas). La tarjeta sigue abierta y
## sus valores se releen; si el objeto ya no existe, se cierra.
func _history_button(id: String, tip: String) -> Button:
	var b := Button.new()
	b.name = "H_" + id
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(22, 20)
	b.tooltip_text = tip
	b.accessibility_name = tip
	b.icon = ProUIStyle.icon(QA.icon_path(id), ProUIStyle.col("TEXT_SECONDARY"), 14)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var surface := ProUIStyle.col("PANEL_SURFACE")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(Color(0, 0, 0, 0), 5))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(surface.lerp(ProUIStyle.col("PANEL_TEXT"), 0.10), 5))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("ACCENT").lerp(surface, 0.6), 5))
	var hm := get_node_or_null("/root/HistoryManager")
	b.mouse_entered.connect(func() -> void: _show_hint(tip, true))
	b.mouse_exited.connect(func() -> void: _show_hint(_hint_default, false))
	b.pressed.connect(func() -> void:
		_end_preview()
		CMA.execute(id, self)
		var tg = ctx.get("target")
		if tg != null and not is_instance_valid(tg):
			close()
		else:
			_rebuild.call_deferred())
	return b

func _show_hint(text: String, accent: bool) -> void:
	if not is_instance_valid(_hint):
		return
	_hint.text = text
	_hint.add_theme_color_override("font_color", ProUIStyle.col("ACCENT") if accent else ProUIStyle.col("TEXT_SECONDARY"))

func _action_button(id: String, i: int) -> Button:
	var b := Button.new()
	b.name = "A_" + id
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(BTN, BTN)
	var lbl := tr(QA.label(id))
	var key := ("  ·  %d" % (i + 1)) if i < 9 else ""
	b.tooltip_text = lbl + key
	b.accessibility_name = lbl
	b.set_meta("qa_label", lbl)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = false
	var ip := QA.icon_path(id)
	var drawn: Texture2D = QA.icon_texture(id)
	if drawn != null:
		b.icon = drawn   # dibujo del tipo de esquina (blanco, teñido aquí)
		var tint := ProUIStyle.col("PANEL_TEXT")
		for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(k, tint)
	elif ip != "":
		b.icon = ProUIStyle.icon(ip, ProUIStyle.col("PANEL_TEXT"), 16)
	else:
		# Sin icono: abreviatura (nunca un botón vacío)
		b.text = lbl.substr(0, 3)
	var surface := ProUIStyle.col("PANEL_SURFACE")
	var text := ProUIStyle.col("PANEL_TEXT")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 0))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(surface.lerp(text, 0.10), 6, Color(0, 0, 0, 0), 0, 0))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("ACCENT").lerp(surface, 0.6), 6, Color(0, 0, 0, 0), 0, 0))
	b.add_theme_color_override("font_color", text)
	b.mouse_entered.connect(func() -> void: _show_hint(lbl + key, true))
	b.mouse_exited.connect(func() -> void: _show_hint(_hint_default, false))
	b.pressed.connect(trigger.bind(i))
	_buttons.append(b)
	return b

## Fila de color: etiqueta + muestra (iris) + recientes.
func _values_row(kind: String) -> void:
	var row := HBoxContainer.new()
	row.name = "V_" + kind
	row.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.custom_minimum_size = Vector2(_lw1, 0)
	l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	l.text = tr("Relleno") if kind == "fill" else tr("Trazo")
	row.add_child(l)
	_vbox.add_child(row)
	if kind == "canvas":
		l.text = tr("Lienzo")
		_color_row(row, "canvas_color")
		_theme_rows()
		return
	if kind == "stroke_full":
		# Trazo de la figura en UNA fila: color (iris) · grosor · tipo
		_color_row(row, "stroke_color", 0)
		var nf := _num("stroke_width", 0.0, 500.0, 0.5, "px")
		nf.custom_minimum_size = Vector2(54, 22)
		row.add_child(nf)
		var ob := _option("stroke_style", QA.spec("stroke_style")[2])
		ob.custom_minimum_size = Vector2(76, 22)
		row.add_child(ob)
		return
	_color_row(row, "fill_color" if kind == "fill" else "stroke_color")

## Fuera de la página: TEMA de la interfaz y su COLOR (acento) para cambiar
## rápido (2026-12-14). Igual que en Configuración › Tema y colores.
const ACCENTS := [Color("0a84ff"), Color("5e5ce6"), Color("bf5af2"), Color("ff375f"),
	Color("ff9f0a"), Color("30d158"), Color("64d2ff")]
func _theme_rows() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var row := HBoxContainer.new()
	row.name = "V_theme"
	row.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.custom_minimum_size = Vector2(_lw1, 0)
	l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	l.text = tr("Tema")
	row.add_child(l)
	var ob := OptionButton.new()
	ob.name = "O_theme_mode"
	ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.fit_to_longest_item = false
	ob.clip_text = true
	var i := 0
	for m in tm.THEME_LABELS:
		ob.add_item(tr(String(tm.THEME_LABELS[m])), i)
		ob.set_item_metadata(i, m)
		if m == tm.current_mode:
			ob.select(i)
		i += 1
	ProUIStyle.style_option(ob)
	ob.item_selected.connect(func(idx: int) -> void:
		tm.set_mode(String(ob.get_item_metadata(idx)))
		_rebuild.call_deferred())
	row.add_child(ob)
	_vbox.add_child(row)
	# Color del tema (acento): muestras + volver al del tema
	var row2 := HBoxContainer.new()
	row2.name = "V_accent"
	row2.add_theme_constant_override("separation", 4)
	var l2 := Label.new()
	l2.custom_minimum_size = Vector2(_lw1, 0)
	l2.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	l2.text = tr("Color")
	row2.add_child(l2)
	var cur: Color = tm.get_color(tm.Slot.ACCENT)
	for k in ACCENTS.size():
		var c: Color = ACCENTS[k]
		# mismas muestras cuadradas de 14 px que las del Lienzo
		var b := Button.new()
		b.name = "Accent_%d" % k
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(14, 14)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.tooltip_text = tr("Color del tema")
		var sel_border: Color = ProUIStyle.col("PANEL_TEXT") if c.is_equal_approx(cur) else ProUIStyle.col("BORDER")
		b.add_theme_stylebox_override("normal", ProUIStyle.flat(c, 4, sel_border))
		b.add_theme_stylebox_override("hover", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
		b.add_theme_stylebox_override("pressed", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(func() -> void:
			tm.set_custom_color(tm.Slot.ACCENT, c)
			_rebuild.call_deferred())
		row2.add_child(b)
	var rb := Button.new()
	rb.name = "AccentReset"
	rb.focus_mode = Control.FOCUS_NONE
	rb.flat = true
	rb.text = "↺"
	rb.tooltip_text = tr("Color original del tema")
	rb.pressed.connect(func() -> void:
		tm.reset_custom_color(tm.Slot.ACCENT)
		_rebuild.call_deferred())
	row2.add_child(rb)
	_vbox.add_child(row2)

## Parámetros del objeto en rejilla de 2 columnas: [etiqueta][campo] ×2.
func _params_grid(params: Array) -> void:
	if params.is_empty():
		return
	# Las LISTAS (tipografía, peso, flechas…) van a ancho completo, una por
	# fila (en media columna los nombres salían cortados: «Robot», «Regula»).
	var lists: Array = params.filter(func(p): return String(QA.spec(String(p))[1]) == "option")
	var nums: Array = params.filter(func(p): return String(QA.spec(String(p))[1]) != "option")
	if not lists.is_empty():
		var lg := GridContainer.new()
		lg.name = "Lists"
		lg.columns = 2 if lists.size() > 1 and _all_short(lists) else 1
		lg.add_theme_constant_override("h_separation", 6)
		lg.add_theme_constant_override("v_separation", 3)
		_vbox.add_child(lg)
		for i in lists.size():
			lg.add_child(_param_cell(String(lists[i]), _lw2 if lg.columns == 2 and i % 2 == 1 else _lw1))
	params = nums
	if params.is_empty():
		return
	var grid := GridContainer.new()
	grid.name = "Params"
	grid.columns = 2 if params.size() > 1 else 1
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 3)
	_vbox.add_child(grid)
	for i in params.size():
		grid.add_child(_param_cell(String(params[i]), _lw2 if i % 2 == 1 else _lw1))

## ¿Todas las listas tienen opciones cortas (caben en media columna)?
func _all_short(lists: Array) -> bool:
	for p in lists:
		if String(p) in ["font_family", "font_weight", "stroke_pointer_start", "stroke_pointer_end"]:
			return false
	return true

func _param_cell(prop: String, label_w: float) -> Control:
	var sp := QA.spec(prop)
	var cell := HBoxContainer.new()
	cell.name = "V_corner_this" if prop.begins_with("corner_") and prop.length() == 9 else "V_" + prop
	cell.add_theme_constant_override("separation", 3)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var l := Label.new()
	l.text = tr(QA.short_label(prop))
	l.tooltip_text = tr(String(sp[0]))
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.custom_minimum_size = Vector2(label_w, 0)
	l.clip_text = true
	l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	cell.add_child(l)
	if String(sp[1]) == "option":
		var items: Array = sp[2]
		if prop == "font_family":
			var cur = _current(prop)
			items = QA.font_items(self, String(cur) if cur != null else "")
		cell.add_child(_option(prop, items))
	else:
		cell.add_child(_num(prop, float(sp[2]), float(sp[3]), float(sp[4]), String(sp[5]).strip_edges(), float(sp[6])))
	return cell

## Lista de opciones (forma de la elipse, modo…): al elegir se aplica (un paso
## de deshacer) y la tarjeta se rehace (cambian los parámetros visibles).
func _option(prop: String, items: Array) -> OptionButton:
	var ob := OptionButton.new()
	ob.name = "O_" + prop
	ob.focus_mode = Control.FOCUS_NONE
	ob.fit_to_longest_item = false
	ob.custom_minimum_size = Vector2(FIELD_W, 22)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.clip_text = true
	var cur = _current(prop)
	for i in items.size():
		# texto corto en la tarjeta («Tarta / sector» → «Tarta»)
		var full := tr(String(items[i][1]))
		ob.add_item(full.get_slice(" / ", 0).get_slice(" (", 0).replace("Elipse completa", "Completa"), i)
		ob.set_item_metadata(i, items[i][0])
		if cur != null and str(items[i][0]) == str(cur):
			ob.select(i)
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 5, ProUIStyle.col("BORDER"), 6, 2)
	for k in ["normal", "hover", "pressed", "focus"]:
		ob.add_theme_stylebox_override(k, sb)
	ob.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	ob.add_theme_font_size_override("font_size", FONT_PX)
	ob.item_selected.connect(func(i: int) -> void:
		_end_preview()
		if prop in QA.CUSTOM_PROPS:
			QA.apply_custom(prop, ob.get_item_metadata(i), _targets(), self)
		else:
			QA.apply_value(prop, ob.get_item_metadata(i), self)
		_rebuild.call_deferred())
	return ob

## El panel de tipografía se sincroniza con la selección al abrirse.
func _sync_typography(typo: Control) -> void:
	var bc := typo.get_node_or_null("BoxContainer")
	var ic := _ic()
	if bc and bc.has_method("_sincronizar") and ic and ic.has_method("current_props"):
		bc._sincronizar(ic.current_props())
	reset_size()
	_keep_inside()

## Rehace la tarjeta en el mismo sitio (tras cambiar una opción).
func _rebuild() -> void:
	var p := global_position
	_build()
	reset_size()
	global_position = p
	_keep_inside.call_deferred()

## A qué se aplican los valores: la página tocada (tarjeta «Página») o la
## selección.
func _targets() -> Array:
	var t = ctx.get("target")
	if String(ctx.get("kind", "")) == "page" and t is Node2D and is_instance_valid(t):
		return [t]
	return CMA.selection(self)

## Valor actual de `prop` (primer objetivo que lo tenga).
func _current(prop: String):
	if prop == "canvas_color":
		return QA.canvas_color()
	var ic := _ic()
	if ic == null:
		return null
	for n in _targets():
		var v = QA.read_prop(ic, n, prop)
		if v != null:
			return v
	return null

## Campo numérico que se arrastra (ProNumField): al arrastrar se ve en vivo y
## al soltar queda (un paso de deshacer). Escribir + Intro también. `scale`:
## lo que se muestra = valor × scale (opacidad en %).
func _num(prop: String, lo: float, hi: float, stp: float, unit: String, scale := 1.0) -> ProNumField:
	var nf := ProNumField.new("", "", tr("Arrastra o escribe"))
	nf.name = "N_" + prop
	nf.min_value = lo
	nf.max_value = hi
	nf.step = stp
	nf.suffix = unit
	nf.custom_minimum_size = Vector2(FIELD_W, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nf.set_meta("qa_prop", prop)
	nf.set_meta("qa_scale", scale)
	var cur = _current(prop)
	nf.set_value_no_signal(float(cur) * scale if cur != null else lo)
	nf._lead.visible = false
	nf.ready.connect(_small_field.bind(nf), CONNECT_ONE_SHOT)
	nf.scrub_changed.connect(func(v: float) -> void: preview(prop, v / scale))
	nf.value_changed.connect(func(v: float) -> void: commit(prop, v / scale, false))
	return nf

## Letra de 10 px en el campo (apply_theme pone la del inspector).
func _small_field(nf: ProNumField) -> void:
	nf.line_edit().add_theme_font_size_override("font_size", FONT_PX)
	nf._suffix.add_theme_font_size_override("font_size", FONT_PX)

## Color: muestra del color actual (abre/cierra el iris), recientes y el
## selector de anillo con cuadro de saturación/brillo y opacidad.
func _color_row(row: HBoxContainer, prop: String, recents := 6) -> void:
	var cur = _current(prop)
	var cur_c: Color = cur if cur is Color else Color.WHITE
	var main := _swatch(cur_c, prop, Vector2(26, 18))
	main.name = "Current"
	main.tooltip_text = tr("Elegir cualquier color")
	# la muestra principal NO aplica: abre el iris
	for cn in main.pressed.get_connections():
		main.pressed.disconnect(cn["callable"])
	for cn in main.mouse_entered.get_connections():
		main.mouse_entered.disconnect(cn["callable"])
	row.add_child(main)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(2, 0)
	row.add_child(gap)
	for c in (QA.swatches(self, recents, cur) if recents > 0 else []):
		row.add_child(_swatch(c, prop, Vector2(14, 14)))
	var iris := Panel.new()
	iris.name = "Iris_" + prop
	iris.set_script(load("res://script_gdscript/ui/hsl_colorpickr.gd"))
	iris.custom_minimum_size = Vector2(0, 150)
	iris.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	iris.visible = false
	_vbox.add_child(iris)
	_vbox.move_child(iris, row.get_index() + 1)
	iris.set_color.call_deferred(cur_c)
	iris.color_changed.connect(func(c: Color) -> void:
		if not iris.visible:
			return
		preview(prop, c)
		(main.get_theme_stylebox("normal") as StyleBoxFlat).bg_color = c)
	iris.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed and _live_prop == prop:
			commit(prop, iris._final_color(), false))
	main.pressed.connect(func() -> void:
		iris.visible = not iris.visible
		main.add_theme_stylebox_override("normal", ProUIStyle.flat((main.get_theme_stylebox("normal") as StyleBoxFlat).bg_color, 4, ProUIStyle.col("ACCENT") if iris.visible else ProUIStyle.col("BORDER")))
		reset_size()
		_keep_inside.call_deferred())

func _swatch(c: Color, prop: String, sz := Vector2(14, 14)) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = sz
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = ("#" + c.to_html(c.a < 1.0)) if c.a > 0.0 else tr("Sin color")
	var border := ProUIStyle.col("BORDER")
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(c, 4, border))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(c, 4, ProUIStyle.col("ACCENT")))
	_live_hooks(b, prop, c)
	return b

## Pasar el ratón = se ve en vivo; salir = vuelve; clic = se queda (un paso
## de deshacer).
func _live_hooks(b: Button, prop: String, value) -> void:
	b.set_meta("qa_prop", prop)
	b.set_meta("qa_value", value)
	b.mouse_entered.connect(func() -> void: preview(prop, value))
	b.mouse_exited.connect(func() -> void: _end_preview())
	b.pressed.connect(func() -> void: commit(prop, value))

## Tras crecer (iris abierto), que la tarjeta siga dentro de la ventana.
func _keep_inside() -> void:
	var vp := get_viewport_rect().size
	var p := global_position
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - size.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - size.y - 8.0))
	global_position = p

# ══════════════════════════════ VISTA EN VIVO ════════════════════════════════
func _ic() -> Node:
	return get_node_or_null("/root/InspectorCore")

func preview(prop: String, value) -> void:
	if prop == "canvas_color":
		if _live_prop != prop:
			_end_preview()
			_live_prop = prop
			_live_before = {"_": QA.canvas_color()}
		QA.set_canvas_color(value, false)
		return
	var ic := _ic()
	if ic == null:
		return
	if _live_prop != prop:
		_end_preview()
		_live_prop = prop
		_live_before = {}
		for n in _targets():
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
	if _live_prop == "canvas_color":
		QA.set_canvas_color(_live_before["_"], false)
		_live_prop = ""
		_live_before = {}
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
func commit(prop: String, value, close_after := true) -> void:
	if prop == "canvas_color":
		_live_prop = ""
		_live_before = {}
		QA.set_canvas_color(value, true)
		if close_after:
			close()
		return
	var ic := _ic()
	# Sin vista previa (número escrito): se toma el «antes» igual, para que
	# valga también con la página como objetivo y sea un paso de deshacer.
	if ic and _live_prop != prop:
		preview(prop, value)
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
	if close_after:
		close()

# ══════════════════════════════ USO ══════════════════════════════════════════
## Ejecuta la acción número `i` (0 = primera) y cierra.
func trigger(i: int) -> void:
	if i < 0 or i >= action_ids.size():
		return
	var id := String(action_ids[i])
	if PANEL_TABS.has(id):
		var cb := on_panel_tab
		close()
		if cb.is_valid():
			cb.call(int(PANEL_TABS[id]))
		return
	var c := ctx
	var host := get_parent()
	visible = false
	QA.run(id, c, host if host else self)
	close()

## ¿Se está escribiendo en un campo de la tarjeta? (las cifras no disparan acciones)
func _typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit and is_ancestor_of(f)

## ¿El punto cae en la tarjeta o en algo suyo que sobresale (la lista de
## fuentes del panel Tipografía, menús que se abren al lado…)? Antes solo se
## miraba el rectángulo de la tarjeta: el primer clic en la lista de fuentes
## (Google, Sistema…) cerraba la tarjeta y no se podía usar (2026-12-14).
func _contains_point(p: Vector2) -> bool:
	if get_global_rect().has_point(p):
		return true
	# el selector de color de la app (color del texto / del trazo) vive en su
	# propia capa, fuera de la tarjeta: pulsar o arrastrar en él la cerraba,
	# y con ella su muestra → el arrastre se cortaba (2026-12-21)
	var pop := _color_popover()
	if pop and ProUIStyle.hit_deep(pop, p):
		return true
	return _child_has_point(self, p)

## El selector de color compartido, si está abierto para algo de esta tarjeta.
func _color_popover() -> Control:
	var pop := get_tree().root.get_node_or_null("TextColorPopoverLayer/TextColorPopover") as Control
	if pop == null or not pop.is_visible_in_tree() or not pop.has_method("current_target"):
		return null
	var tg = pop.current_target()
	return pop if is_instance_valid(tg) and is_ancestor_of(tg) else null

func _child_has_point(n: Node, p: Vector2) -> bool:
	for c in n.get_children():
		if c is Control:
			var cc := c as Control
			if not cc.visible:
				continue
			if cc.mouse_filter != Control.MOUSE_FILTER_IGNORE and cc.get_global_rect().has_point(p):
				return true
		if c is CanvasItem and not (c as CanvasItem).visible:
			continue
		if _child_has_point(c, p):
			return true
	return false

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif k >= KEY_1 and k <= KEY_9 and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed) and not _typing():
			trigger(k - KEY_1)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		# Clic fuera: se cierra y el clic sigue su camino (otro clic derecho
		# en otro sitio abre la tarjeta de ESE sitio).
		if not _contains_point(event.position):
			close()
