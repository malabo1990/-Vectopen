# =============================================================================
# RUTA: res://script_gdscript/ui/components/fill_stroke_swatches.gd
# RELLENO / TRAZO como en Pro (y en Affinity / Illustrator): dos muestras
# superpuestas — relleno (lleno) y trazo (anillo) —; clic en una = el color
# que eliges va ahí. ⇄ intercambia relleno y trazo. Habla con ColorCore.
# Lo usa el selector de color de Smart (pedido del usuario: «solo podía
# añadir color al relleno, falta para trazos como en Pro»).
# =============================================================================
extends HBoxContainer


class Swatch extends Button:
	var color := Color.WHITE:
		set(v):
			color = v
			queue_redraw()
	var ring := false
	var active := false:
		set(v):
			active = v
			queue_redraw()
	func _init(r: bool) -> void:
		ring = r
		custom_minimum_size = Vector2(24, 24)
		size = custom_minimum_size
		focus_mode = Control.FOCUS_NONE
		flat = true
	func _draw() -> void:
		var r := Rect2(Vector2(1, 1), size - Vector2(2, 2))
		var edge := ProUIStyle.col("ICON_PRIMARY") if active else ProUIStyle.col("BORDER_STRONG")
		if ring:
			draw_rect(r, ProUIStyle.col("PANEL_BG"), true)
			draw_rect(r.grow(-3.5), color, false, 5.0)
		else:
			if color.a < 1.0:
				for y in range(int(r.position.y), int(r.end.y), 5):
					for x in range(int(r.position.x), int(r.end.x), 5):
						draw_rect(Rect2(x, y, 5, 5).intersection(r), Color(0.8, 0.8, 0.8) if (int((x + y) / 5.0)) % 2 == 0 else Color.WHITE, true)
			draw_rect(r, color, true)
		draw_rect(r, edge, false, 2.0 if active else 1.0)

var fill_sw: Swatch
var stroke_sw: Swatch
var _label: Label
var _swap: Button

func _ready() -> void:
	name = "FillStrokeSwatches"
	add_theme_constant_override("separation", 8)
	var box := Control.new()
	box.custom_minimum_size = Vector2(40, 34)
	add_child(box)
	fill_sw = Swatch.new(false)
	fill_sw.name = "Fill"
	fill_sw.tooltip_text = tr("Relleno: el color elegido va al relleno")
	box.add_child(fill_sw)
	stroke_sw = Swatch.new(true)
	stroke_sw.name = "Stroke"
	stroke_sw.position = Vector2(14, 10)
	stroke_sw.tooltip_text = tr("Trazo: el color elegido va al trazo")
	box.add_child(stroke_sw)
	fill_sw.pressed.connect(func() -> void: _target("fill"))
	stroke_sw.pressed.connect(func() -> void: _target("stroke"))
	_label = Label.new()
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_label)
	_swap = Button.new()
	_swap.name = "Swap"
	_swap.text = "⇄"
	_swap.tooltip_text = tr("Intercambiar relleno y trazo")
	_swap.flat = true
	_swap.focus_mode = Control.FOCUS_NONE
	_swap.pressed.connect(_do_swap)
	add_child(_swap)
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_signal("changed"):
		cc.changed.connect(func(f: Color, s: Color, t: String) -> void: _sync(f, s, t))
		_sync(cc.fill_color, cc.stroke_color, cc.active_target)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _restyle())
	_restyle()

func _restyle() -> void:
	_label.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	_label.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	_swap.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	_swap.add_theme_color_override("font_hover_color", ProUIStyle.col("PANEL_TEXT"))
	fill_sw.queue_redraw()
	stroke_sw.queue_redraw()

func _sync(f: Color, s: Color, t: String) -> void:
	fill_sw.color = f
	stroke_sw.color = s
	fill_sw.active = t == "fill"
	stroke_sw.active = t == "stroke"
	# la activa, encima (como en Illustrator)
	if t == "fill":
		fill_sw.get_parent().move_child(fill_sw, -1)
	else:
		stroke_sw.get_parent().move_child(stroke_sw, -1)
	_label.text = tr("Relleno") if t == "fill" else tr("Trazo")

func _target(t: String) -> void:
	var cc := get_node_or_null("/root/ColorCore")
	if cc and cc.has_method("set_target"):
		cc.set_target(t)

func _do_swap() -> void:
	var cc := get_node_or_null("/root/ColorCore")
	if cc == null:
		return
	var f: Color = cc.fill_color
	var s: Color = cc.stroke_color
	cc.set_color(s, "fill")
	cc.set_color(f, "stroke")
