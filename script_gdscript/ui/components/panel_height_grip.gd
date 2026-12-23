# =============================================================================
# RUTA: res://script_gdscript/ui/components/panel_height_grip.gd
# TIRADOR DE ALTURA de un panel: una pastilla en el borde libre (arriba si el
# panel está pegado abajo, como en Smart; abajo si cuelga de arriba, como en
# Modern y Pro). Arrastrar cambia la altura, doble clic alterna entre la de
# siempre y casi toda la ventana, y con el teclado valen las flechas. La
# altura se recuerda.
# =============================================================================
extends Control

const CFG := "user://panel_heights.cfg"
const HIT := 14.0      # alto de la zona que se puede agarrar
const TOP_ROOM := 56.0 # lo que queda siempre libre del lienzo

var panel: Control
var key := ""
var default_h := 370.0
var _bar: Control
var _hover := false
var _drag := false
var _from := 0.0
var _from_h := 0.0

static func attach(p: Control, cfg_key: String, default_height: float) -> Control:
	var g: Control = load("res://script_gdscript/ui/components/panel_height_grip.gd").new()
	g.name = "HeightGrip"
	g.panel = p
	g.key = cfg_key
	g.default_h = default_height
	p.add_child.call_deferred(g)   # el panel aún se está montando
	return g

func _ready() -> void:
	# El propio nodo ocupa todo el panel (es un contenedor) y deja pasar el
	# ratón: solo la franja del borde lo recoge.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar = Control.new()
	_bar.name = "Bar"
	_bar.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	_bar.focus_mode = Control.FOCUS_ACCESSIBILITY
	_bar.tooltip_text = tr("Arrastra para cambiar la altura. Doble clic: ampliar o volver")
	_bar.accessibility_name = tr("Altura del panel")
	add_child(_bar)
	_bar.gui_input.connect(_on_input)
	_bar.draw.connect(_on_draw)
	_bar.mouse_entered.connect(func() -> void: _set_hover(true))
	_bar.mouse_exited.connect(func() -> void: _set_hover(false))
	_bar.focus_entered.connect(_bar.queue_redraw)
	_bar.focus_exited.connect(_bar.queue_redraw)
	resized.connect(_place)
	panel.visibility_changed.connect(func() -> void:
		if panel.is_visible_in_tree():
			_restore.call_deferred())
	get_viewport().size_changed.connect(func() -> void:
		if panel.is_visible_in_tree():
			_restore.call_deferred())
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK and cfg.has_section_key("height", key):
		panel.set_meta("user_height", float(cfg.get_value("height", key)))
	_place()
	_restore.call_deferred()

## Pegado abajo: se agarra por arriba.
func on_top() -> bool:
	return panel.anchor_top > 0.5

func _place() -> void:
	if _bar == null:
		return
	var r := Rect2(-global_position + panel.global_position, panel.size)
	_bar.size = Vector2(maxf(80.0, r.size.x * 0.5), HIT)
	_bar.position = Vector2(r.get_center().x - _bar.size.x * 0.5,
			r.position.y - HIT + 7.0 if on_top() else r.end.y - 7.0)

func _limits() -> Vector2:
	var low := panel.get_combined_minimum_size().y
	var vp := panel.get_viewport_rect().size.y
	var room := vp - TOP_ROOM if on_top() else vp - panel.global_position.y - 12.0
	room = maxf(120.0, room)
	return Vector2(minf(low, room), room)

## El mínimo del contenido solo limita al arrastrar (`keep`). Al recuperar la
## altura guardada NO: recién abierto, los textos con salto de línea aún no
## tienen ancho y piden un alto enorme (el panel se quedaba en 1600 px, fuera
## de la ventana). El propio contenedor ya respeta su mínimo real.
func set_height(h: float, keep := true) -> void:
	var lim := _limits()
	var v := roundf(clampf(h, lim.x if keep else 120.0, lim.y))
	if on_top():
		panel.offset_top = panel.offset_bottom - v
	else:
		panel.offset_bottom = panel.offset_top + v
		# al volver a Smart se restaura su sitio con la altura nueva
		if panel.has_meta("smart_layout"):
			var l: Array = panel.get_meta("smart_layout")
			l[5] = float(l[7]) - v
	if keep:
		panel.set_meta("user_height", v)
	_place.call_deferred()

func _restore() -> void:
	if is_instance_valid(panel) and panel.has_meta("user_height"):
		set_height(float(panel.get_meta("user_height")), false)
	_place()

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("height", key, float(panel.get_meta("user_height", panel.size.y)))
	cfg.save(CFG)

func _set_hover(on: bool) -> void:
	_hover = on
	_bar.queue_redraw()

func _on_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and e.double_click:
			_drag = false
			toggle_max()
		elif e.pressed:
			_drag = true
			_from = _global_y(e)
			_from_h = panel.size.y
		elif _drag:
			_drag = false
			_save()
		_bar.queue_redraw()
		_bar.accept_event()
	elif e is InputEventMouseMotion and _drag:
		var d := _global_y(e) - _from
		set_height(_from_h - d if on_top() else _from_h + d)
		_bar.accept_event()
	elif e is InputEventKey and e.pressed and e.keycode in [KEY_UP, KEY_DOWN]:
		var up: bool = e.keycode == KEY_UP
		set_height(panel.size.y + (24.0 if up == on_top() else -24.0))
		_save()
		_bar.accept_event()

func _global_y(e: InputEventMouse) -> float:
	return (_bar.get_global_transform() * e.position).y

func toggle_max() -> void:
	var top := _limits().y
	set_height(default_h if panel.size.y > top - 8.0 else top)
	_save()

func _on_draw() -> void:
	var live := _hover or _drag or _bar.has_focus()
	var w := 56.0 if live else 40.0
	var c := ProUIStyle.col("ACCENT") if live else ProUIStyle.col("TEXT_SECONDARY")
	if not live:
		c.a *= 0.55
	var y := 8.0 if on_top() else 2.0
	_bar.draw_style_box(ProUIStyle.flat(c, 2), Rect2((_bar.size.x - w) * 0.5, y, w, 4.0))
