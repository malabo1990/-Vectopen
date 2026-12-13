# =============================================================================
# RUTA: res://script_gdscript/tools/BlendTool.gd
# HERRAMIENTA FUSIÓN (Blend), como la de Illustrator: clic en el objeto A y
# clic en el B → se crea la fusión entre los dos (pasos y ajustes en el panel
# Fusión, que se abre con ella). Mayús + clic añade más objetos a la cadena
# (A → B → C…) y se crea con Intro o con un clic en vacío. Esc cancela.
# Los objetos deben estar en la misma capa (como la fusión del menú).
# =============================================================================
extends ToolBase

const CoreScript = preload("res://script_gdscript/tools/move/move_tool_core.gd")

var picked: Array = []          # objetos elegidos, en orden
var _hover: Node2D = null
var _picker: Node = null        # ayudante con la detección de Mover

func get_class_name() -> String:
	return "BlendTool"

func activate() -> void:
	super.activate()
	picked.clear()
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	_notice(tr("Fusión: clic en A y B para fusionar (Mayús+clic: cadena; Alt+clic en 1 objeto: 3D Falso / Interpolación)."))

func deactivate() -> void:
	super.deactivate()
	picked.clear()
	_hover = null
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func _notice(msg: String) -> void:
	var un := get_node_or_null("/root/UserNotices") if is_inside_tree() else null
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)

func _shape_at(gm: Vector2) -> Node2D:
	if not is_instance_valid(_picker):
		_picker = CoreScript.new()
		_picker.name = "_BlendPicker"
		add_child(_picker)
	_picker.canvas = canvas
	var hit: Node2D = _picker._shape_at(gm)
	# no las propias piezas de una fusión ni las luces
	if hit and (hit.has_meta("_blend_step") or String(hit.get_meta("shape_type", "")) == "light"):
		return null
	return hit

func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouse and "is_mouse_over_ui" in GlobalUI and GlobalUI.is_mouse_over_ui:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if picked.is_empty() and is_instance_valid(canvas) and canvas.has_method("switch_tool"):
				canvas.switch_tool("move")
			picked.clear()
			canvas.queue_redraw()
			return true
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and picked.size() >= 2:
			_create()
			return true
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position if event is InputEventMouse else Vector2.ZERO
	if event is InputEventMouseMotion:
		var h := _shape_at(gm)
		if h != _hover:
			_hover = h
			canvas.queue_redraw()
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var hit := _shape_at(gm)
		if hit == null:
			if picked.size() >= 2:
				_create()
			return true
		if (event.alt_pressed or event.double_click) and picked.is_empty():
			_create_single(hit)
			return true
		if picked.has(hit):
			return true
		if not picked.is_empty() and hit.get_parent() != (picked[0] as Node).get_parent():
			_notice(tr("Para fusionar, los objetos deben estar en la misma capa."))
			return true
		picked.append(hit)
		canvas.queue_redraw()
		var shift: bool = event.shift_pressed or Input.is_key_pressed(KEY_SHIFT)
		if picked.size() >= 2 and not shift:
			_create()
		return true
	return false

func _create_single(obj: Node2D) -> void:
	if not is_instance_valid(obj):
		return
	var BlendScript = preload("res://script_gdscript/shapes/blend.gd")
	var g: Node2D = BlendScript.make_transform(obj)
	if g == null:
		return
	if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
		canvas.switch_tool("move")
	var pm := get_node_or_null("/root/PluginManager")
	if pm and pm.api:
		pm.api.select([g])
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_method("emit_safe"):
		ge.emit_safe("request_tool_panel", "blend")

func _create() -> void:
	var pm := get_node_or_null("/root/PluginManager")
	var api = pm.api if pm else null
	var objs := picked.filter(func(n) -> bool: return is_instance_valid(n))
	picked.clear()
	if api == null or objs.size() < 2:
		return
	var g: Node2D = api.make_blend(objs[0], objs[1]) if objs.size() == 2 else api.make_blend_chain(objs)
	if g == null:
		return
	if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
		canvas.switch_tool("move")
	api.select([g])
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_method("emit_safe"):
		ge.emit_safe("request_tool_panel", "blend")

func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c):
		return
	var inv := c.get_global_transform().affine_inverse()
	var z: float = maxf(c.get_viewport().get_canvas_transform().get_scale().x, 0.0001) if c.get_viewport() else 1.0
	var lw := 2.0 / z
	var col := Color(0.15, 0.6, 1.0, 0.95)
	var prev_c := Vector2.INF
	for i in picked.size():
		var n: Node2D = picked[i]
		if not is_instance_valid(n):
			continue
		var r := _grect(n)
		var lr := Rect2(inv * r.position, r.size)
		c.draw_rect(lr.grow(4.0 / z), col, false, lw)
		var cc := lr.get_center()
		c.draw_circle(cc, 9.0 / z, col)
		c.draw_string(ThemeDB.fallback_font, cc + Vector2(-4, 5) / z, str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, int(12.0 / z), Color.WHITE)
		if prev_c != Vector2.INF:
			c.draw_dashed_line(prev_c, cc, col, lw, 8.0 / z)
		prev_c = cc
	if is_instance_valid(_hover) and not picked.has(_hover):
		var hr := _grect(_hover)
		c.draw_rect(Rect2(inv * hr.position, hr.size).grow(4.0 / z), Color(col, 0.5), false, lw)

static func _grect(n: Node2D) -> Rect2:
	var pts := PackedVector2Array()
	if n.has_method("get_effect_points"):
		pts = n.get_effect_points()
	elif n is Path2D and (n as Path2D).curve:
		pts = (n as Path2D).curve.get_baked_points()
	elif n is Line2D:
		pts = (n as Line2D).points
	if pts.is_empty():
		return Rect2(n.global_position - Vector2(20, 20), Vector2(40, 40))
	var xf := n.global_transform
	var r := Rect2(xf * pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(xf * p)
	return r
