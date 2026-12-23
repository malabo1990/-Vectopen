# =============================================================================
# TABULADORES — lista de paradas del párrafo (Smart, Modern y Pro).
# RUTA: res://script_gdscript/ui/components/tab_stops_editor.gd
# Una fila por parada: tipo, posición, relleno y quitar. El valor es el texto
# que entiende el motor: «posición:tipo:relleno;…» (TabStop::parse_list).
# =============================================================================
extends VBoxContainer

signal changed(value: String)

const KINDS := [["left", "Izquierda"], ["center", "Centro"], ["right", "Derecha"], ["decimal", "Decimal"]]
const LEADERS := [["", "Sin relleno"], [".", "Puntos ...."], ["-", "Guiones ----"], ["_", "Línea ____"], ["·", "Puntos medios ····"]]
const MAX_STOPS := 64

var _value := "\n"   # imposible: obliga a pintar la primera vez
var _rows: VBoxContainer
var _title: Label
var _add: Button
var _clear: Button

func _init() -> void:
	add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	add_child(head)
	_title = Label.new()
	_title.text = "Tabuladores"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.add_theme_font_size_override("font_size", 11)
	head.add_child(_title)
	_clear = _button("Quitar todos", "Quitar todos los tabuladores")
	_clear.name = "ClearTabs"
	_clear.pressed.connect(func() -> void: _emit([]))
	head.add_child(_clear)
	_add = _button("Añadir", "Añadir un tabulador")
	_add.name = "AddTab"
	_add.pressed.connect(_on_add)
	head.add_child(_add)
	_rows = VBoxContainer.new()
	_rows.name = "Stops"
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)

func _ready() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm:
		tm.theme_changed.connect(func(_m: String) -> void: _paint())
	_paint()

func _button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	return b

## Texto → [[posición, tipo, relleno], …] en orden.
static func parse(v: String) -> Array:
	var out: Array = []
	for p in v.split(";", false):
		var t := p.split(":")
		if t.size() >= 1 and t[0].strip_edges().is_valid_float() and t[0].to_float() > 0.0:
			out.append([t[0].to_float(), t[1] if t.size() > 1 else "left", t[2] if t.size() > 2 else ""])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out

static func join(stops: Array) -> String:
	var parts := PackedStringArray()
	for s: Array in stops:
		var pos := String.num(s[0], 1).trim_suffix(".0")
		parts.append("%s:%s:%s" % [pos, s[1], s[2]] if s[2] != "" else "%s:%s" % [pos, s[1]])
	return ";".join(parts)

func set_stops(v: String) -> void:
	if v == _value:
		return
	var before := parse(_value).size()
	_value = v
	var stops := parse(v)
	if stops.size() == before and _rows.get_child_count() == before:
		for i in before:   # misma cantidad: se actualizan los campos (sin perder el foco)
			_fill(_rows.get_child(i), stops[i])
	else:
		for c in _rows.get_children():
			_rows.remove_child(c)
			c.queue_free()
		for i in stops.size():
			var r := _row(i)
			_rows.add_child(r)
			_fill(r, stops[i])
	_paint()

func _row(i: int) -> Control:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 4)
	var n := i + 1
	r.add_child(_option("Kind", KINDS, 84, "Tipo del tabulador %d", n))
	var f := NumericField.new("", " px", 1.0, 20000.0, 1.0)
	f.name = "Pos"
	f.custom_minimum_size = Vector2(60, 24)
	f.tooltip_text = tr("Posición del tabulador %d") % n
	f.value_changed.connect(func(_v: float) -> void:
		if not f.has_meta("dragging"):
			_collect())
	f.drag_started.connect(func() -> void: f.set_meta("dragging", true))
	f.drag_ended.connect(func() -> void:
		f.remove_meta("dragging")
		_collect())
	r.add_child(f)
	r.add_child(_option("Leader", LEADERS, 70, "Relleno del tabulador %d", n))
	var x := _button("", tr("Quitar el tabulador %d") % n)
	x.name = "Remove"
	x.custom_minimum_size = Vector2(24, 24)
	x.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.set("accessibility_name", x.tooltip_text)
	x.pressed.connect(func() -> void:
		var s := parse(_value)
		if r.get_index() < s.size():
			s.remove_at(r.get_index())
			_emit(s))
	r.add_child(x)
	return r

func _option(id: String, items: Array, width: int, tip: String, n: int) -> OptionButton:
	var o := OptionButton.new()
	o.name = id
	o.fit_to_longest_item = false
	o.clip_text = true
	o.custom_minimum_size = Vector2(width, 24)
	if id == "Leader":
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.tooltip_text = tr(tip) % n
	o.set("accessibility_name", o.tooltip_text)
	for it in items:
		o.add_item(tr(String(it[1])))
		o.set_item_metadata(o.item_count - 1, it[0])
	o.item_selected.connect(func(_i: int) -> void: _collect())
	return o

func _fill(r: Node, s: Array) -> void:
	for p in [["Kind", s[1]], ["Leader", s[2]]]:
		var o := r.get_node(p[0]) as OptionButton
		for i in o.item_count:
			if String(o.get_item_metadata(i)) == String(p[1]):
				o.select(i)
	var f = r.get_node("Pos")
	if not f.get("_is_editing"):
		f.set_value_silent(float(s[0]))

func _collect() -> void:
	var s: Array = []
	for r in _rows.get_children():
		var k := r.get_node("Kind") as OptionButton
		var l := r.get_node("Leader") as OptionButton
		s.append([float(r.get_node("Pos").value), String(k.get_selected_metadata()), String(l.get_selected_metadata())])
	s.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_emit(s)

func _on_add() -> void:
	var s := parse(_value)
	if s.size() >= MAX_STOPS:
		return
	s.append([(float(s[-1][0]) if not s.is_empty() else 0.0) + 100.0, "left", ""])
	_emit(s)

func _emit(s: Array) -> void:
	var v := join(s)
	set_stops(v)
	changed.emit(v)

func _paint() -> void:
	if not is_inside_tree():
		return
	_title.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	_clear.visible = _rows.get_child_count() > 1
	for b in [_add, _clear]:
		ProUIStyle.style_toggle(b, false)
		b.add_theme_font_size_override("font_size", 11)
		b.add_theme_stylebox_override("normal", ProUIStyle.flat(ProUIStyle.col("INPUT_BG"), 4, ProUIStyle.col("INPUT_BORDER"), 8, 2))
		b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 4, ProUIStyle.col("INPUT_BORDER"), 8, 2))
	for r in _rows.get_children():
		for id in ["Kind", "Leader"]:
			ProUIStyle.style_option(r.get_node(id))
		var x := r.get_node("Remove") as Button
		ProUIStyle.style_toggle(x, false)
		x.icon = ProUIStyle.icon("res://icon/UI/close.svg", ProUIStyle.col("TEXT_SECONDARY"), 12)
