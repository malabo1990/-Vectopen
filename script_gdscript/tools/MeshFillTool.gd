# =============================================================================
# RUTA: res://script_gdscript/tools/MeshFillTool.gd
# HERRAMIENTA «DEGRADADO DE MALLA» (barra ▸ icono de malla): con una figura
# seleccionada, clic dentro = crea la malla; los puntos de la rejilla se ven
# sobre la figura: clic = elegir un punto (su color se cambia en el panel),
# arrastrar = moverlo (el color se curva con él). Un paso de deshacer por
# arrastre. Doble clic en un punto = elegir su color al momento.
# =============================================================================
extends ToolBase

const MF = preload("res://script_gdscript/shapes/mesh_fill.gd")

## Ajustes compartidos con el panel.
static var cols := 3
static var rows := 3
static var preset := "soft"
## Punto elegido (índice en la rejilla) o -1.
static var selected := -1

var _drag := false
var _before := {}
const HIT_PX := 9.0

func activate() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	# Mover borra la selección al dejarla: se recupera la de antes (la
	# figura que el usuario había elegido para la malla)
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm and sm.has_method("get_selected") and (sm.get_selected() as Array).is_empty() and is_instance_valid(canvas):
		var prev: Array = canvas.get("selection_before_tool_change") if "selection_before_tool_change" in canvas else []
		if prev.size() == 1 and is_instance_valid(prev[0]) and _usable(prev[0]):
			_select(prev[0])
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("request_tool_panel"):
		ge.emit_safe("request_tool_panel", "mesh")
	var ge2 = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge2 and ge2.has_signal("selection_changed") and not ge2.selection_changed.is_connected(_on_sel):
		ge2.selection_changed.connect(_on_sel)
	_redraw()

func deactivate() -> void:
	_drag = false
	var ge2 = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge2 and ge2.has_signal("selection_changed") and ge2.selection_changed.is_connected(_on_sel):
		ge2.selection_changed.disconnect(_on_sel)
	_redraw()

func _on_sel(_a = null) -> void:
	selected = -1
	_redraw()

## Redibuja la capa de la herramienta (rejilla y puntos).
func _redraw() -> void:
	if is_instance_valid(canvas):
		canvas.queue_redraw()
		var ov = canvas.get("_tool_overlay")
		if is_instance_valid(ov):
			ov.queue_redraw()

static func _usable(n) -> bool:
	return (n is VectorShape and not n.has_method("is_extruded")) or (n is VectorPath and bool(n.closed))

func _select(n: Node) -> void:
	var sm = get_node_or_null("/root/SelectionManager")
	if sm == null:
		return
	if sm.has_method("set_selection"):
		sm.set_selection([n])
	elif sm.has_method("select"):
		sm.select(n)

## La figura (rellenable) más alta bajo el punto global `gm`, o null.
func _pick(gm: Vector2) -> Node2D:
	var mgr := ArtboardManager.find(get_tree()) if is_inside_tree() else null
	var abs_list: Array = mgr.all_artboards() if mgr else []
	for ab in abs_list:
		if not is_instance_valid(ab) or not (ab as Node2D).visible:
			continue
		var cands: Array = (ab as Node).find_children("*", "", true, false)
		for i in range(cands.size() - 1, -1, -1):
			var n = cands[i]
			if not (n is Node2D) or not _usable(n) or not (n as CanvasItem).is_visible_in_tree():
				continue
			var ring: PackedVector2Array = VectorPath.closed_points((n as VectorPath).curve) if n is VectorPath else n.get_effect_points()
			if ring.size() >= 3 and Geometry2D.is_point_in_polygon((n as Node2D).to_local(gm), ring):
				return n
	return null

## La figura con la que se trabaja: la seleccionada (una).
static func target(tree: SceneTree) -> Node2D:
	var sm = tree.root.get_node_or_null("SelectionManager")
	if sm == null or not sm.has_method("get_selected"):
		return null
	var sel: Array = sm.get_selected()
	if sel.size() != 1 or not is_instance_valid(sel[0]):
		return null
	var n = sel[0]
	if n is VectorShape and not n.has_method("is_extruded"):
		return n
	if n is VectorPath and bool(n.closed):
		return n
	return null

## Caja local del relleno de la figura.
static func fill_bounds(n: Node2D) -> Rect2:
	var pts := PackedVector2Array()
	if n is VectorPath:
		pts = VectorPath.closed_points((n as VectorPath).curve)
	elif n.has_method("get_effect_points"):
		pts = n.get_effect_points()
	if pts.is_empty():
		return Rect2(-50, -50, 100, 100)
	var bb := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		bb = bb.expand(q)
	return bb

## Crea la malla en `n` (con deshacer).
static func create_on(n: Node2D, tree: SceneTree) -> void:
	var base: Color = n.get("fill_color") if "fill_color" in n else Color(0.3, 0.5, 0.9)
	if base.a <= 0.0:
		base = Color(0.3, 0.5, 0.9)
	var d := MF.make(fill_bounds(n), base, cols, rows, preset)
	commit(n, MF.of(n), d, "Degradado de malla", tree)
	selected = -1

## Cambia la malla con un paso de deshacer ({} = quitarla).
static func commit(n: Node2D, before: Dictionary, after: Dictionary, label: String, tree: SceneTree) -> void:
	var b := MF.copy(before) if not before.is_empty() else {}
	var a := MF.copy(after) if not after.is_empty() else {}
	MF.set_mesh(n, a)
	var hm = tree.root.get_node_or_null("HistoryManager")
	if hm:
		hm.register_action(label)
		hm.add_do(func() -> void:
			if is_instance_valid(n):
				MF.set_mesh(n, MF.copy(a) if not a.is_empty() else {}))
		hm.add_undo(func() -> void:
			if is_instance_valid(n):
				MF.set_mesh(n, MF.copy(b) if not b.is_empty() else {}))
		hm.commit()
	var ge = tree.root.get_node_or_null("GlobalEvents")
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")

func _hit(n: Node2D, gm: Vector2) -> int:
	var d := MF.of(n)
	if d.is_empty():
		return -1
	var k := 1.0 / maxf(canvas.get_canvas_transform().get_scale().x, 0.0001)
	var best := -1
	var bd := HIT_PX * k
	var pts: PackedVector2Array = d["pts"]
	for i in pts.size():
		var dist := n.to_global(pts[i]).distance_to(gm)
		if dist <= bd:
			bd = dist
			best = i
	return best

func handle_input(event: InputEvent) -> bool:
	var gui = get_node_or_null("/root/GlobalUI")
	if event is InputEventMouse and gui and "is_mouse_over_ui" in gui and gui.is_mouse_over_ui:
		return false
	var n := target(canvas.get_tree())
	var gm: Vector2 = canvas.get_global_mouse_position()
	if event is InputEventMouse:
		gm = canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	# clic sobre OTRA figura (o sin selección): elegirla
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if n == null or (_hit(n, gm) < 0 and not Geometry2D.is_point_in_polygon(n.to_local(gm), VectorPath.closed_points((n as VectorPath).curve) if n is VectorPath else n.get_effect_points())):
			var p := _pick(gm)
			if p and p != n:
				_select(p)
				selected = -1
				n = p
				if MF.has(n):
					_notify_panel()
					_redraw()
					return true
	if n == null:
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not MF.has(n):
				create_on(n, canvas.get_tree())
				_notify_panel()
				_redraw()
				return true
			var h := _hit(n, gm)
			if h >= 0 and (event as InputEventMouseButton).double_click:
				# doble clic en un punto: su color al momento
				selected = h
				_notify_panel()
				var pnl = get_tree().root.find_child("mesh", true, false)
				if pnl and pnl.has_method("open_point_color"):
					pnl.open_point_color()
				_redraw()
				return true
			if h >= 0:
				selected = h
				_drag = true
				_before = MF.copy(MF.of(n))
				_notify_panel()
				_redraw()
				return true
			return false
		elif _drag:
			_drag = false
			var after := MF.copy(MF.of(n))
			if after["pts"] != _before["pts"]:
				MF.set_mesh(n, _before)
				commit(n, _before, after, "Mover punto de malla", canvas.get_tree())
			_redraw()
			return true
	if event is InputEventMouseMotion:
		if _drag and selected >= 0:
			var d := MF.copy(MF.of(n))
			var pts: PackedVector2Array = d["pts"]
			if selected < pts.size():
				pts[selected] = n.to_local(gm)
				d["pts"] = pts
				MF.set_mesh(n, d)
			_redraw()
			return true
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if _hit(n, gm) >= 0 else Input.CURSOR_CROSS)
	return false

func _notify_panel() -> void:
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")
	# el inspector (muestra de relleno) enseña el color del punto elegido
	var ic = get_node_or_null("/root/InspectorCore") if is_inside_tree() else null
	if ic and ic.has_method("_sync_selection"):
		ic.call_deferred("_sync_selection")

## Rejilla (curvas) y puntos sobre la figura.
func draw_preview(c: Node2D) -> void:
	var n := target(c.get_tree())
	if n == null or not MF.has(n):
		return
	var d := MF.of(n)
	var vp := c.get_viewport()
	var k := 1.0 / maxf(vp.get_canvas_transform().get_scale().x if vp else 1.0, 0.0001)
	var cn := int(d["cols"])
	var rn := int(d["rows"])
	var line := Color(1, 1, 1, 0.85)
	var shadow := Color(0, 0, 0, 0.35)
	var steps := 10
	var to_c := func(p: Vector2) -> Vector2: return c.to_local(n.to_global(p))
	for j in rn:
		var pl := PackedVector2Array()
		for s in (cn - 1) * steps + 1:
			pl.append(to_c.call(MF.eval(d, float(s) / steps, j)[0]))
		c.draw_polyline(pl, shadow, 2.4 * k, true)
		c.draw_polyline(pl, line, 1.0 * k, true)
	for i in cn:
		var pl := PackedVector2Array()
		for s in (rn - 1) * steps + 1:
			pl.append(to_c.call(MF.eval(d, i, float(s) / steps)[0]))
		c.draw_polyline(pl, shadow, 2.4 * k, true)
		c.draw_polyline(pl, line, 1.0 * k, true)
	var pts: PackedVector2Array = d["pts"]
	var cs: PackedColorArray = d["colors"]
	for i in pts.size():
		var p: Vector2 = to_c.call(pts[i])
		var r := (6.0 if i == selected else 4.5) * k
		c.draw_circle(p, r + 1.5 * k, Color(0.15, 0.45, 1.0) if i == selected else Color.WHITE)
		c.draw_circle(p, r, cs[i])
		c.draw_arc(p, r + 1.5 * k, 0, TAU, 20, Color(0, 0, 0, 0.45), 1.0 * k, true)
