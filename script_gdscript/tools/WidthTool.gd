# =============================================================================
# RUTA: res://script_gdscript/tools/WidthTool.gd
# HERRAMIENTA DE ANCHO (Mayús+W), como la de Illustrator / Affinity, para
# trazados Bézier, figuras (rectángulo, elipse, polígono, estrella…) y
# trazos de pincel. Ver width_engine.gd.
#   · pasar el ratón por un trazo: se ven sus puntos de ancho
#   · arrastrar en cualquier punto del trazo: ancho ahí
#   · Alt + arrastrar: solo ese lado (asimétrico)
#   · arrastrar el rombo de un punto: moverlo a lo largo del trazo
#   · doble clic en un punto: quitarlo · Esc: cancelar el arrastre
# =============================================================================
extends ToolBase

const WE = preload("res://script_gdscript/tools/width_engine.gd")

var engine = null
var _mouse := Vector2.INF

func activate() -> void:
	super.activate()
	if engine == null and is_instance_valid(canvas):
		engine = WE.new(canvas)
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)

func deactivate() -> void:
	if engine and engine.active:
		engine.end()
	if engine:
		engine.hover = {}
	super.deactivate()

func get_class_name() -> String:
	return "WidthTool"

func _gm(pos: Vector2) -> Vector2:
	return canvas.get_canvas_transform().affine_inverse() * pos

func _sel() -> Array:
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	return sm.get_selected() if sm and sm.has_method("get_selected") else []

func handle_input(event: InputEvent) -> bool:
	if engine == null:
		if not is_instance_valid(canvas):
			return false
		engine = WE.new(canvas)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and engine.active:
		engine.cancel()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var gm := _gm(event.position)
		if event.pressed:
			if event.double_click:
				return engine.begin(gm, false, _sel(), false, true)
			if engine.begin(gm, event.alt_pressed, _sel()):
				Input.set_default_cursor_shape(Input.CURSOR_HSIZE if engine.mode == "width" else Input.CURSOR_MOVE)
				_redraw()
				return true
			return false
		elif engine.active:
			engine.end()
			Input.set_default_cursor_shape(Input.CURSOR_CROSS)
			_redraw()
			return true
	elif event is InputEventMouseMotion:
		_mouse = _gm(event.position)
		if engine.active:
			engine.update(_mouse)
			_redraw()
			return true
		var on: bool = engine.update_hover(_mouse, _sel())
		engine.hint = TranslationServer.translate("Arrastra: ancho aquí · Alt: un lado · doble clic en un punto: quitar") if on else ""
		_redraw()
	return false

func _redraw() -> void:
	if is_instance_valid(canvas):
		var ov = canvas.get("_tool_overlay")
		if is_instance_valid(ov):
			ov.queue_redraw()

func draw_preview(c: Node2D) -> void:
	if engine:
		engine.draw(c, _mouse)
