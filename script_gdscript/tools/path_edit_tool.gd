# =============================================================================
# RUTA: res://script_gdscript/tools/path_edit_tool.gd
# HERRAMIENTAS DE EDICIÓN DE TRAZADOS (como en Illustrator), una por modo:
#   · "knife"    CUCHILLO: arrastra una línea a mano alzada → parte lo que cruza;
#   · "scissors" TIJERAS: clic sobre un contorno → lo corta en ese punto;
#   · "eraser"   BORRADOR vectorial: arrastra con grosor ([ y ] lo cambian).
# Actúa sobre la selección; sin selección, sobre todo lo de la página activa.
# Un paso de deshacer por gesto. Esc: cancelar / volver a Mover.
# =============================================================================
extends ToolBase

const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")

var mode := "knife"
var eraser_width := 24.0           # en px de pantalla (se pasa a mundo con el zoom)
var _pts := PackedVector2Array()   # gesto en coordenadas globales
var _drag := false
var _hover_pt := Vector2.INF

func _init(m: String = "knife") -> void:
	mode = m

func get_class_name() -> String:
	return {"knife": "KnifeTool", "scissors": "ScissorsTool", "eraser": "VectorEraserTool"}.get(mode, "KnifeTool")

func activate() -> void:
	super.activate()
	_pts = PackedVector2Array()
	_drag = false
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	var msgs := {
		"knife": tr("Cuchillo: arrastra una línea por encima de las figuras para partirlas."),
		"scissors": tr("Tijeras: haz clic sobre el contorno de una figura o un trazado para cortarlo ahí."),
		"trim": tr("Recortar: haz clic en un tramo para quitarlo, o arrastra por encima de varios."),
		"smartfill": tr("Relleno inteligente: haz clic dentro de una zona cerrada, o arrastra por varias. Con Alt se quita."),
		"eraser": tr("Borrador: arrastra por encima de las figuras para borrar esa zona ([ y ] cambian el grosor)."),
	}
	var msg: String = String(msgs.get(mode, ""))
	var un := get_node_or_null("/root/UserNotices") if is_inside_tree() else null
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)

func deactivate() -> void:
	super.deactivate()
	_pts = PackedVector2Array()
	_drag = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func _zoom() -> float:
	return maxf(canvas.get_viewport().get_canvas_transform().get_scale().x, 0.0001) if is_instance_valid(canvas) else 1.0

func _api():
	var pm := get_node_or_null("/root/PluginManager")
	return pm.api if pm else null

## Objetos sobre los que actúa: la selección editable, o todos los de la página.
func targets() -> Array:
	var sm := get_node_or_null("/root/SelectionManager")
	var sel: Array = (sm.get_selected() as Array).filter(func(n) -> bool: return PathCut.editable(n)) if sm else []
	if not sel.is_empty():
		return sel
	var api = _api()
	var ab: Node = api.artboard() if api else null
	var out: Array = []
	if ab:
		_collect(ab, out)
	return out

func _collect(n: Node, out: Array) -> void:
	for c in n.get_children():
		if not (c is CanvasItem) or not (c as CanvasItem).visible or bool(c.get_meta("locked", false)):
			continue
		if PathCut.editable(c):
			out.append(c)
		elif String(c.get_meta("shape_type", "")) == "group":
			_collect(c, out)

func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouse and "is_mouse_over_ui" in GlobalUI and GlobalUI.is_mouse_over_ui and not _drag:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _drag:
				_drag = false
				_pts = PackedVector2Array()
			elif is_instance_valid(canvas) and canvas.has_method("switch_tool"):
				canvas.switch_tool("move")
			canvas.queue_redraw()
			return true
		if mode == "eraser" and event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			eraser_width = clampf(eraser_width * (1.25 if event.keycode == KEY_BRACKETRIGHT else 0.8), 2.0, 400.0)
			canvas.queue_redraw()
			return true
		return false
	if not (event is InputEventMouse):
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if mode == "scissors":
				_cut_at(gm)
				return true
			_drag = true
			_pts = PackedVector2Array([gm])
			return true
		elif _drag:
			_drag = false
			if mode == "knife" and _pts.size() >= 2:
				_finish_knife()
			elif mode == "eraser" and _pts.size() >= 1:
				_finish_eraser()
			_pts = PackedVector2Array()
			canvas.queue_redraw()
			return true
	if event is InputEventMouseMotion:
		if _drag:
			if _pts.is_empty() or _pts[_pts.size() - 1].distance_to(gm) * _zoom() >= 2.0:
				_pts.append(gm)
				canvas.queue_redraw()
			return true
		if mode == "scissors":
			_hover_pt = _nearest_outline(gm)
			canvas.queue_redraw()
		elif mode == "eraser":
			_hover_pt = gm
			canvas.queue_redraw()
	return false

func _select(nodes: Array) -> void:
	var api = _api()
	if api and not nodes.is_empty():
		api.select(nodes)

func _finish_knife() -> void:
	var api = _api()
	if api:
		_select(api.knife(targets(), _pts))

func _finish_eraser() -> void:
	var api = _api()
	if api:
		api.erase_vector(targets(), _pts, eraser_width / _zoom())

func _cut_at(gm: Vector2) -> void:
	var api = _api()
	if api == null:
		return
	var tol := 8.0 / _zoom()
	var list := targets()
	list.reverse()   # el de encima primero
	for n in list:
		if not PathCut.scissor_pieces(n, gm, tol).is_empty():
			_select(api.scissors(n, gm, tol))
			return

func _nearest_outline(gm: Vector2) -> Vector2:
	var tol := 8.0 / _zoom()
	var best := Vector2.INF
	var bd := tol
	for n in targets():
		if not PathCut.global_bounds(n).grow(tol).has_point(gm):
			continue
		var closed := PathCut.is_closed(n)
		for ring in PathCut.global_polys(n):
			var m: int = ring.size()
			for i in (m if closed else m - 1):
				var q := Geometry2D.get_closest_point_to_segment(gm, ring[i], ring[(i + 1) % m])
				if q.distance_to(gm) <= bd:
					bd = q.distance_to(gm)
					best = q
	return best

func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c):
		return
	var inv := c.get_global_transform().affine_inverse()
	var z := _zoom()
	var red := Color(0.92, 0.2, 0.25, 0.95)
	match mode:
		"knife":
			if _pts.size() >= 2:
				c.draw_polyline(inv * _pts, red, 1.6 / z, true)
		"eraser":
			var w := eraser_width / z
			if _pts.size() >= 2:
				c.draw_polyline(inv * _pts, Color(red, 0.35), w, true)
			var at := (_pts[_pts.size() - 1] if not _pts.is_empty() else _hover_pt)
			if at != Vector2.INF:
				c.draw_arc(inv * at, w * 0.5, 0.0, TAU, 40, red, 1.2 / z, true)
		"scissors":
			if _hover_pt != Vector2.INF:
				c.draw_circle(inv * _hover_pt, 4.0 / z, red)
				c.draw_arc(inv * _hover_pt, 7.0 / z, 0.0, TAU, 24, Color.WHITE, 1.2 / z, true)
