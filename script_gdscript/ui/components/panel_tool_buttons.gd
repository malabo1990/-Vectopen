# =============================================================================
# RUTA: res://script_gdscript/ui/components/panel_tool_buttons.gd
# BOTONES DE HERRAMIENTA dentro de un panel (Cuchillo y Tijeras en «Bézier y
# nodos», Borrador vectorial en «Pincel»): activan la herramienta y se ven
# marcados mientras está activa (Esc → Mover los desmarca). Pedido del
# usuario: «corte debe estar en panel de bezier, y borrador en brush» (antes
# estaban sueltos en la barra de herramientas).
# =============================================================================
extends HBoxContainer

const TPS := preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const FxIcons = preload("res://script_gdscript/ui/panels/effects/fx_icons.gd")

## herramienta (switch_tool) → nombre de clase de la herramienta activa
const CLASS_OF := {"knife": "KnifeTool", "scissors": "ScissorsTool", "trim": "TrimTool", "vector_eraser": "VectorEraserTool"}

var buttons := {}   # herramienta → Button

## Fila con un botón por [herramienta, icono, texto, ayuda].
static func row(specs: Array) -> HBoxContainer:
	var r = load("res://script_gdscript/ui/components/panel_tool_buttons.gd").new()
	r.name = "ToolButtons"
	r.add_theme_constant_override("separation", 4)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sp in specs:
		r._add(String(sp[0]), String(sp[1]), String(sp[2]), String(sp[3]))
	return r

func _add(tool_id: String, icon_key: String, text: String, tip: String) -> void:
	var b := Button.new()
	b.name = "Tool_" + tool_id
	b.text = tr(text)
	b.tooltip_text = tr(tip)
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 26)
	b.add_theme_constant_override("h_separation", 3)
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.set_meta("fx_icon_key", icon_key)
	b.pressed.connect(func() -> void: _on_pressed(tool_id))
	add_child(b)
	buttons[tool_id] = b

func _ready() -> void:
	recolor()
	# Estado: la herramienta puede cambiar por teclado (Esc, V…) sin pasar por
	# aquí; una comprobación barata 4 veces por segundo mientras se vea.
	var t := Timer.new()
	t.wait_time = 0.25
	t.autostart = true
	t.timeout.connect(func() -> void:
		if is_visible_in_tree():
			sync())
	add_child(t)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: recolor())

func _canvas() -> Node:
	return get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null

func _on_pressed(tool_id: String) -> void:
	var c := _canvas()
	if c == null:
		return
	var active := _active_class() == String(CLASS_OF.get(tool_id, ""))
	# Volver a pulsar la activa: de vuelta a Mover
	c.switch_tool("move" if active else tool_id)
	sync()

func _active_class() -> String:
	var c := _canvas()
	var t = c.current_tool if c and "current_tool" in c else null
	return String(t.get_class_name()) if t and t.has_method("get_class_name") else ""

## Marca el botón de la herramienta activa.
func sync() -> void:
	var cls := _active_class()
	for id in buttons:
		var b: Button = buttons[id]
		var on := cls == String(CLASS_OF.get(id, ""))
		if b.button_pressed != on:
			b.set_pressed_no_signal(on)

func recolor() -> void:
	var col: Color = ProUIStyle.col("ICON_PRIMARY")
	for id in buttons:
		var b: Button = buttons[id]
		var tex := FxIcons.icon(String(b.get_meta("fx_icon_key", "")), col, 16)
		if tex:
			b.icon = tex
		TPS.style_tool(b)
