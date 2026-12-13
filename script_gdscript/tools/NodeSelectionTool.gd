# =============================================================================
# RUTA: res://scripts/NodeSelectionTool.gd
# Vectopen — Edición Avanzada de Nodos Bézier, Inserción y Modo Grab (G)
# Sincronizado exactamente con el ecosistema de Artboards y BezierRenderPath
# =============================================================================
class_name NodeSelectionTool
extends ToolBase

const NodeOps = preload("res://script_gdscript/tools/node_ops.gd")
const _BezierCAD = preload("res://script_gdscript/cad/bezier_cad.gd")
const _CadSolverNS = preload("res://script_gdscript/cad/parametric_solver.gd")
const _CadExprNS = preload("res://script_gdscript/cad/parametric_expr.gd")

# ── Estados Internos de la Herramienta ────────────────────────────────────────
enum EditMode { IDLE, DRAGGING_NODE, DRAGGING_HANDLE, DRAGGING_SEGMENT, GRAB_MODE, MARQUEE_SELECT }
var current_mode: EditMode = EditMode.IDLE

# ── Marquee / Lazo Selection ──────────────────────────────────────────────────
var marquee_start_local: Vector2 = Vector2.ZERO
var marquee_current_local: Vector2 = Vector2.ZERO
var marquee_start_canvas: Vector2 = Vector2.ZERO
var marquee_current_canvas: Vector2 = Vector2.ZERO

func get_class_name() -> String:
	return "NodeSelectionTool"

# ── Referencias del Ecosistema Vectopen ───────────────────────────────────────
var target_artboard: Node2D = null
## Curva que se edita. Para un trazo de pincel es un Path2D auxiliar (ver
## brush_node_proxy.gd): al cambiar a otra curva se suelta.
var edit_path: Path2D = null:
	set(v):
		if is_instance_valid(edit_path) and edit_path != v and edit_path.has_meta("proxy_for"):
			BrushNodes.release(edit_path)
		edit_path = v
const BrushNodes = preload("res://script_gdscript/tools/brush_node_proxy.gd")
## Trazo de pincel que se quiere editar al activar la herramienta (doble clic).
var pending_line: Line2D = null

## Lo que debe quedar SELECCIONADO: el trazo de pincel, no su auxiliar.
func _sel_target() -> Node2D:
	var l: Node2D = BrushNodes.line_of(edit_path)
	if l:
		return l
	return edit_path

func _view_px() -> float:
	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	var z: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	return 1.0 / maxf(z, 0.0001)

## Editar los nodos de un trazo de pincel.
func _edit_brush(line: Line2D) -> void:
	if not BrushNodes.is_editable(line) or not is_instance_valid(canvas):
		return
	edit_path = BrushNodes.make(line, canvas, _view_px())
	selected_nodes.clear()

## Trazo de pincel bajo el ratón (por su forma).
func _find_brush_at_global(gm: Vector2) -> Line2D:
	if not is_instance_valid(canvas):
		return null
	var SH = load("res://script_gdscript/utils/shape_hit.gd")
	var lines: Array = []
	var container := canvas.get_node_or_null("ArtboardsContainer")
	if container:
		for l in container.find_children("*", "Line2D", true, false):
			lines.append(l)
	for i in range(lines.size() - 1, -1, -1):
		var l: Line2D = lines[i]
		if BrushNodes.is_editable(l) and l.is_visible_in_tree() and SH.line_hit(l, gm, 4.0 * _view_px()):
			return l
	return null

# ── Selección y Hit-Testing ──────────────────────────────────────────────────
var selected_nodes: Array[int] = []
## PAREJA DE UNIÓN (0.2.6): nodo de OTRO elemento marcado con Mayús+clic
## (trazado abierto o cerrado, o una figura: se convierte al unir).
## {node, index, nodes (en el espacio del otro), closed} o {}.
var join_partner := {}
var selected_handle_type: String = "" # "", "in", "out"
var selected_handle_idx: int = -1

# ── Datos de Transformación Temporal (Espacio Local del Path para Evitar Saltos) ──
var transform_initial_mouse_local: Vector2 = Vector2.ZERO
var grab_axis: String = "" # "", "x", "y"
var grab_origin_mouse_local: Vector2 = Vector2.ZERO

# Estructuras de respaldo para transformaciones no destructivas
var snap_nodes_positions: Array[Vector2] = []
var snap_handles_in: Array[Vector2] = []
var snap_handles_out: Array[Vector2] = []

# Datos específicos para el arrastre/bombeo de segmentos directos
var seg_drag_idx: int = -1
var seg_drag_initial_pt: Vector2 = Vector2.ZERO
var hovered_segment_idx: int = -1
var hovered_segment_point: Vector2 = Vector2.ZERO
var hovered_segment_normal: Vector2 = Vector2.UP
var _pending_segment_press: bool = false
var _press_mouse_local: Vector2 = Vector2.ZERO

# ── Constantes de Precisión Visual ────────────────────────────────────────────
const NODE_RADIUS: float = 5.0
const HANDLE_RADIUS: float = 3.5
const NODE_DRAW_PX: float = 4.0   # medio lado del cuadrado del nodo, en px de pantalla
const CLICK_TOLERANCE: float = 10.0

const COLOR_NODE_FILL: Color = Color(1.0, 1.0, 1.0, 1.0)
const COLOR_NODE_STROKE: Color = Color(0.09, 0.37, 0.65, 1.0)
const COLOR_NODE_SELECTED: Color = Color(0.95, 0.20, 0.20, 1.0) # Rojo vivo pedido por el usuario
const COLOR_NODE_SELECTED_BORDER: Color = Color(0.45, 0.05, 0.05, 1.0)
const COLOR_TICK_BLUE: Color = Color(0.12, 0.55, 1.0, 1.0)
const COLOR_HANDLE_LINE: Color = Color(0.72, 0.46, 0.09, 0.5)   
const COLOR_GRAB_AXIS_X: Color = Color(0.94, 0.27, 0.27, 0.8)   
const COLOR_GRAB_AXIS_Y: Color = Color(0.13, 0.77, 0.37, 0.8)   

func activate() -> void:
	_refresh_artboard()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	current_mode = EditMode.IDLE
	grab_axis = ""

	# Auto-adquirir edit_path de SelectionManager si no está seteado
	if is_instance_valid(pending_line):
		_edit_brush(pending_line)
		pending_line = null
	if not is_instance_valid(edit_path):
		var sm = get_node_or_null("/root/SelectionManager")
		if is_instance_valid(sm) and sm.has_method("get_selected"):
			var sel = sm.get_selected()
			for obj in sel:
				if obj is Path2D and obj.curve is Curve2D:
					edit_path = obj
					break
				if BrushNodes.is_editable(obj):
					_edit_brush(obj)
					break

	# Fallback: buscar en ArtboardsContainer / Canvas si no hay selección activa
	if not is_instance_valid(edit_path):
		var candidates: Array = []
		if is_instance_valid(canvas):
			var container := canvas.get_node_or_null("ArtboardsContainer")
			if is_instance_valid(container):
				_collect_paths(container, candidates)
			_collect_paths(canvas, candidates)
		if candidates.size() > 0:
			edit_path = candidates[candidates.size() - 1]
			var sm = get_node_or_null("/root/SelectionManager")
			if is_instance_valid(sm) and sm.has_method("set_selection"):
				sm.set_selection([_sel_target()])

	# Mostrar todos los nodos sin seleccionarlos todos a la vez (pedido explícito por el usuario)
	# Si ya venía con un nodo específico preseleccionado (ej. por doble clic), conservarlo.
	if selected_nodes.size() > 1 or not is_instance_valid(edit_path):
		selected_nodes.clear()

	if is_inside_tree() and not _is_cad_panel_open():
		var ge = get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_signal("request_bezier_panel"):
			ge.emit_safe("request_bezier_panel")

	if is_instance_valid(canvas):
		canvas.queue_redraw()

func deactivate() -> void:
	if is_instance_valid(edit_path) and edit_path.has_meta("proxy_for"):
		edit_path = null   # suelta el auxiliar del trazo de pincel
	current_mode = EditMode.IDLE
	selected_nodes.clear()
	grab_axis = ""
	hovered_segment_idx = -1
	_pending_segment_press = false
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func _find_path_at_global(gm: Vector2) -> Path2D:
	if not is_instance_valid(canvas):
		return null
	var candidates: Array = []
	var container := canvas.get_node_or_null("ArtboardsContainer")
	if is_instance_valid(container):
		_collect_paths(container, candidates)
	_collect_paths(canvas, candidates)

	# 1. Prioridad: clic en el interior de polígono cerrado (de arriba a abajo en el árbol)
	for i in range(candidates.size() - 1, -1, -1):
		var p = candidates[i]
		if p is Path2D and p.curve is Curve2D and p.visible and p.is_visible_in_tree():
			var p_local: Vector2 = p.to_local(gm)
			var c: Curve2D = p.curve
			if c.point_count < 3:
				continue
			var is_closed: bool = p.closed if ("closed" in p) else (p.has_meta("is_closed") and bool(p.get_meta("is_closed")))
			if is_closed:
				var baked := c.get_baked_points()
				if baked.size() >= 3 and Geometry2D.is_point_in_polygon(p_local, baked):
					return p

	# 2. Clic cerca del contorno o puntos de la curva
	var found: Path2D = null
	var best_dist: float = 32.0
	for p in candidates:
		if p is Path2D and p.curve is Curve2D and p.visible and p.is_visible_in_tree():
			var p_local: Vector2 = p.to_local(gm)
			var c: Curve2D = p.curve
			if c.point_count == 0:
				continue
			var closest: Vector2 = c.get_closest_point(p_local)
			var dist_screen: float = p.to_global(closest).distance_to(gm)
			if dist_screen < best_dist:
				best_dist = dist_screen
				found = p
	return found

func _collect_paths(node: Node, out: Array) -> void:
	# Una TABLA no se edita por nodos: sus líneas y fondos se generan de sus
	# datos (antes salían los tiradores Bézier de la rejilla).
	if node.has_meta("table"):
		return
	if node is Path2D and node.curve is Curve2D:
		out.append(node)
	for child in node.get_children():
		_collect_paths(child, out)

# ── Entrada de Eventos y Atajos de Teclado (Key Style) ───────────────────

func _get_event_gm(event: InputEvent) -> Vector2:
	if is_instance_valid(canvas) and ("position" in event):
		return canvas.get_canvas_transform().affine_inverse() * event.position
	elif is_instance_valid(canvas):
		return canvas.get_global_mouse_position()
	return Vector2.ZERO

## El trazado que se editaba ya no está (p. ej. se deshizo su creación):
## soltarlo para no seguir dibujando ni tocando un nodo fuera de la escena.
var _path_seen_in_tree: Path2D = null

func _drop_stale_path() -> void:
	if edit_path == null:
		return
	if not is_instance_valid(edit_path):
		edit_path = null
		selected_nodes.clear()
		return
	if edit_path.is_inside_tree():
		_path_seen_in_tree = edit_path
	elif _path_seen_in_tree == edit_path:
		# estaba en la escena y ya no (se deshizo su creación)
		edit_path = null
		_path_seen_in_tree = null
		selected_nodes.clear()

func handle_input(event: InputEvent) -> bool:
	_drop_stale_path()
	# Solo el ratón sobre un panel se ignora; el teclado (Esc, Supr, flechas…)
	# funciona esté donde esté el puntero.
	if event is InputEventMouse and "is_mouse_over_ui" in GlobalUI and GlobalUI.is_mouse_over_ui:
		return false

	var event_gm := _get_event_gm(event)

	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var hit_path := _find_path_at_global(event_gm)
				if not is_instance_valid(hit_path):
					var hit_line := _find_brush_at_global(event_gm)
					if hit_line:
						_edit_brush(hit_line)
						hit_path = edit_path
				if is_instance_valid(hit_path):
					edit_path = hit_path
					selected_nodes.clear()
					var sm := get_node_or_null("/root/SelectionManager")
					if is_instance_valid(sm) and sm.has_method("set_selection"):
						sm.set_selection([_sel_target()])
					if is_instance_valid(canvas):
						canvas.queue_redraw()
					var hit_local_mouse := edit_path.to_local(event_gm)
					return _on_press(hit_local_mouse)
				else:
					current_mode = EditMode.MARQUEE_SELECT
					marquee_start_canvas = canvas.to_local(event_gm)
					marquee_current_canvas = marquee_start_canvas
					canvas.queue_redraw()
					return true
			else:
				if current_mode == EditMode.MARQUEE_SELECT:
					current_mode = EditMode.IDLE
					var m_min := Vector2(minf(marquee_start_canvas.x, marquee_current_canvas.x), minf(marquee_start_canvas.y, marquee_current_canvas.y))
					var m_sz := Vector2(absf(marquee_current_canvas.x - marquee_start_canvas.x), absf(marquee_current_canvas.y - marquee_start_canvas.y))
					var m_rect := Rect2(m_min, m_sz)
					if m_rect.size.length() > 5.0:
						var candidates: Array = []
						var container := canvas.get_node_or_null("ArtboardsContainer")
						if is_instance_valid(container):
							_collect_paths(container, candidates)
						_collect_paths(canvas, candidates)
						for p in candidates:
							if p is Path2D and p.curve is Curve2D and p.visible:
								var c_curve: Curve2D = p.curve
								var any_inside := false
								var hit_indices: Array[int] = []
								for i in range(c_curve.point_count):
									var pt_canvas = canvas.to_local(p.to_global(c_curve.get_point_position(i)))
									if m_rect.has_point(pt_canvas):
										any_inside = true
										hit_indices.append(i)
								if any_inside:
									edit_path = p
									selected_nodes = hit_indices
									var sm := get_node_or_null("/root/SelectionManager")
									if is_instance_valid(sm) and sm.has_method("set_selection"):
										sm.set_selection([_sel_target()])
									break
					else:
						# Clic simple en espacio vacío: saltar a MoveTool
						if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
							canvas.switch_tool("select")
							return true
					canvas.queue_redraw()
					return true
		elif event is InputEventMouseMotion:
			if current_mode == EditMode.MARQUEE_SELECT:
				marquee_current_canvas = canvas.to_local(event_gm)
				canvas.queue_redraw()
				return true
		return false

	# Ratón transformado al espacio local del Path de edición para un delta puro y libre de saltos
	var path_local_mouse := edit_path.to_local(event_gm)

	# 1. Procesamiento del Modo Grab (G) mediante teclado
	if current_mode == EditMode.GRAB_MODE:
		if event is InputEventKey and event.pressed:
			match event.keycode:
				KEY_X:
					grab_axis = "" if grab_axis == "x" else "x"
					_apply_grab_logic(path_local_mouse)
					canvas.queue_redraw()
					return true
				KEY_Y:
					grab_axis = "" if grab_axis == "y" else "y"
					_apply_grab_logic(path_local_mouse)
					canvas.queue_redraw()
					return true
				KEY_ENTER, KEY_KP_ENTER:
					current_mode = EditMode.IDLE
					grab_axis = ""
					_tx_commit("Mover nodos")
					canvas.queue_redraw()
					return true
				KEY_ESCAPE:
					_tx_cancel()
					_cancel_grab_logic()
					current_mode = EditMode.IDLE
					grab_axis = ""
					canvas.queue_redraw()
					return true
		elif event is InputEventMouseMotion:
			_apply_grab_logic(path_local_mouse)
			return true
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			current_mode = EditMode.IDLE
			grab_axis = ""
			_tx_commit("Mover nodos")
			canvas.queue_redraw()
			return true

	# 2. Atajos estándar fuera de Grab Mode
	if event is InputEventKey and event.pressed:
		if VectopenInput.is_delete_event(event) and not selected_nodes.is_empty():
			delete_selected_nodes(not event.ctrl_pressed)
			return true
		# Atajos de Inkscape: Mayús+J unir · Alt+J unir con línea · Mayús+B dividir
		if event.keycode == KEY_J and (event.shift_pressed or event.alt_pressed) and not event.ctrl_pressed:
			join_selected("line" if event.alt_pressed else "merge")
			return true
		if event.keycode == KEY_B and event.shift_pressed and not event.ctrl_pressed:
			split_curve_at_selected()
			return true
		if event.keycode == KEY_G and not selected_nodes.is_empty():
			_start_grab_mode(path_local_mouse)
			return true
		if event.keycode == KEY_A:
			_toggle_select_all()
			return true
		if event.keycode == KEY_ESCAPE:
			var sm := get_node_or_null("/root/SelectionManager")
			if is_instance_valid(sm) and is_instance_valid(edit_path) and sm.has_method("set_selection"):
				sm.set_selection([_sel_target()])
			if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
				canvas.switch_tool("select")
				return true

	# 3. Ratón convencional: Clics y Doble Clic
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.double_click:
			_tx_begin()
			var dc := _on_double_click(path_local_mouse)
			_tx_commit("Añadir nodo")
			return dc
		elif event.pressed:
			_tx_begin()
			return _on_press(path_local_mouse)
		else:
			var rel := _on_release(path_local_mouse)
			_tx_commit("Editar nodos")
			return rel

	if event is InputEventMouseMotion:
		return _on_motion(path_local_mouse)

	return false

# ── Lógica de Hit-Testing y Selección ─────────────────────────────────────────

## Mayús+clic sobre un nodo o tirador es para la herramienta (añadir / quitar
## de la selección), no para el gesto de grosor de trazo del lienzo.
func wants_shift_press(global_pos: Vector2) -> bool:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return false
	if selected_nodes.size() == 1 and not _partner_at(global_pos).is_empty():
		return true
	var curve: Curve2D = edit_path.curve
	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var tol: float = CLICK_TOLERANCE / maxf(zoom * edit_path.global_scale.x, 0.0001)
	var lp := edit_path.to_local(global_pos)
	for i in curve.point_count:
		var p := curve.get_point_position(i)
		if lp.distance_to(p) <= tol:
			return true
		if curve.get_point_in(i) != Vector2.ZERO and lp.distance_to(p + curve.get_point_in(i)) <= tol:
			return true
		if curve.get_point_out(i) != Vector2.ZERO and lp.distance_to(p + curve.get_point_out(i)) <= tol:
			return true
	return false

func _on_press(path_local_mouse: Vector2) -> bool:
	var curve: Curve2D = edit_path.curve
	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var effective_scale: float = maxf(zoom * edit_path.global_scale.x, 0.0001)
	var tolerance: float = CLICK_TOLERANCE / effective_scale

	# Opción A: Probar Tiradores de TODOS los nodos con tiradores
	for idx in range(curve.point_count):
		var p_local = curve.get_point_position(idx)
		
		var h_in_local = p_local + curve.get_point_in(idx)
		var h_out_local = p_local + curve.get_point_out(idx)

		if curve.get_point_in(idx) != Vector2.ZERO and path_local_mouse.distance_to(h_in_local) <= tolerance:
			current_mode = EditMode.DRAGGING_HANDLE
			selected_handle_type = "in"
			selected_handle_idx = idx
			if idx not in selected_nodes:
				selected_nodes = [idx]
			transform_initial_mouse_local = path_local_mouse
			_save_snapshot()
			canvas.queue_redraw()
			return true
		if curve.get_point_out(idx) != Vector2.ZERO and path_local_mouse.distance_to(h_out_local) <= tolerance:
			current_mode = EditMode.DRAGGING_HANDLE
			selected_handle_type = "out"
			selected_handle_idx = idx
			if idx not in selected_nodes:
				selected_nodes = [idx]
			transform_initial_mouse_local = path_local_mouse
			_save_snapshot()
			canvas.queue_redraw()
			return true

	# Opción B: Probar Anclajes principales de los nodos
	for i in range(curve.point_count):
		var node_local = curve.get_point_position(i)
		if path_local_mouse.distance_to(node_local) <= tolerance:
			if Input.is_key_pressed(KEY_ALT):
				# Alt + arrastrar desde un nodo: extraer tiradores (curvar nodo inicial/final/intermedio)
				selected_nodes = [i]
				current_mode = EditMode.DRAGGING_HANDLE
				selected_handle_type = "out"
				selected_handle_idx = i
				transform_initial_mouse_local = path_local_mouse
				_save_snapshot()
				canvas.queue_redraw()
				return true

			if Input.is_key_pressed(KEY_SHIFT):
				if i in selected_nodes: selected_nodes.erase(i)
				else: selected_nodes.append(i)
			else:
				if not i in selected_nodes:
					selected_nodes = [i]
			
			current_mode = EditMode.DRAGGING_NODE
			transform_initial_mouse_local = path_local_mouse
			_save_snapshot()
			if is_inside_tree() and not _is_cad_panel_open():
				var ge = get_node_or_null("/root/GlobalEvents")
				if ge and ge.has_signal("request_bezier_panel"):
					ge.emit_safe("request_bezier_panel")
			elif is_inside_tree():
				_notify_cad_panel_sync()
			canvas.queue_redraw()
			return true

	# Opción C: Combar o insertar sobre segmento (incluye el último tramo de cierre en formas cerradas)
	var hit := _closest_segment_hit(curve, _is_closed(), path_local_mouse, tolerance * 1.5)
	if not hit.is_empty() and float(hit["dist"]) <= tolerance * 1.5:
		_pending_segment_press = true
		_press_mouse_local = path_local_mouse
		seg_drag_idx = int(hit["index"])
		seg_drag_initial_pt = hit["point"]
		transform_initial_mouse_local = path_local_mouse
		_save_snapshot()
		return true

	# Opción D.0: Clic dentro del polígono relleno del edit_path actual
	var is_edit_closed: bool = edit_path.closed if ("closed" in edit_path) else (edit_path.has_meta("is_closed") and bool(edit_path.get_meta("is_closed")))
	if is_edit_closed and curve.point_count >= 3:
		var baked := curve.get_baked_points()
		if baked.size() >= 3 and Geometry2D.is_point_in_polygon(path_local_mouse, baked):
			if selected_nodes.is_empty():
				for j in range(curve.point_count):
					selected_nodes.append(j)
			canvas.queue_redraw()
			return true

	# Opción D.1: Mayús+clic en un nodo de OTRO elemento con un nodo propio
	# seleccionado = marcarlo como PAREJA para «Unir» (sin convertir a mano)
	var mouse_global := edit_path.to_global(path_local_mouse)
	if Input.is_key_pressed(KEY_SHIFT) and selected_nodes.size() == 1:
		var cand := _partner_at(mouse_global)
		if not cand.is_empty():
			join_partner = cand
			if is_inside_tree() and not _is_cad_panel_open():
				var ge2 = get_node_or_null("/root/GlobalEvents")
				if ge2 and ge2.has_signal("request_bezier_panel"):
					ge2.emit_safe("request_bezier_panel")
			canvas.queue_redraw()
			return true
	join_partner = {}

	# Opción D: Si se pulsó sobre OTRO path, cambiar a ese path
	var other_path := _find_path_at_global(mouse_global)
	if is_instance_valid(other_path) and other_path != edit_path:
		edit_path = other_path
		selected_nodes.clear()
		var sm := get_node_or_null("/root/SelectionManager")
		if is_instance_valid(sm) and sm.has_method("set_selection"):
			sm.set_selection([_sel_target()])
		var new_local_mouse := edit_path.to_local(mouse_global)
		return _on_press(new_local_mouse)

	# Opción E: Clic en espacio vacío -> Iniciar selección por lazo/caja (Marquee)
	current_mode = EditMode.MARQUEE_SELECT
	marquee_start_local = path_local_mouse
	marquee_current_local = path_local_mouse
	marquee_start_canvas = canvas.to_local(edit_path.to_global(path_local_mouse)) if is_instance_valid(canvas) else path_local_mouse
	marquee_current_canvas = marquee_start_canvas
	if not Input.is_key_pressed(KEY_SHIFT):
		selected_nodes.clear()
	canvas.queue_redraw()
	return true

func _on_release(path_local_mouse: Vector2) -> bool:
	if current_mode == EditMode.MARQUEE_SELECT:
		marquee_current_local = path_local_mouse
		var min_x := minf(marquee_start_local.x, marquee_current_local.x)
		var min_y := minf(marquee_start_local.y, marquee_current_local.y)
		var max_x := maxf(marquee_start_local.x, marquee_current_local.x)
		var max_y := maxf(marquee_start_local.y, marquee_current_local.y)
		var rect := Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
		if rect.size.length() > 3.0:
			var found_in_current := false
			if is_instance_valid(edit_path) and edit_path.curve:
				var curve: Curve2D = edit_path.curve
				for i in range(curve.point_count):
					var pt := curve.get_point_position(i)
					if rect.has_point(pt):
						if not (i in selected_nodes):
							selected_nodes.append(i)
						found_in_current = true
			if not found_in_current:
				var m_min := Vector2(minf(marquee_start_canvas.x, marquee_current_canvas.x), minf(marquee_start_canvas.y, marquee_current_canvas.y))
				var m_sz := Vector2(absf(marquee_current_canvas.x - marquee_start_canvas.x), absf(marquee_current_canvas.y - marquee_start_canvas.y))
				var m_rect := Rect2(m_min, m_sz)
				var candidates: Array = []
				var container := canvas.get_node_or_null("ArtboardsContainer") if is_instance_valid(canvas) else null
				if is_instance_valid(container):
					_collect_paths(container, candidates)
				if is_instance_valid(canvas):
					_collect_paths(canvas, candidates)
				for p in candidates:
					if p is Path2D and p.curve is Curve2D and p.visible:
						var c_curve: Curve2D = p.curve
						var hit_indices: Array[int] = []
						for i in range(c_curve.point_count):
							var pt_canvas = canvas.to_local(p.to_global(c_curve.get_point_position(i)))
							if m_rect.has_point(pt_canvas):
								hit_indices.append(i)
						if not hit_indices.is_empty():
							edit_path = p
							selected_nodes = hit_indices
							var sm := get_node_or_null("/root/SelectionManager")
							if is_instance_valid(sm) and sm.has_method("set_selection"):
								sm.set_selection([_sel_target()])
							break
		else:
			# Clic simple en espacio vacío: saltar a MoveTool con el objeto seleccionado (comportamiento estándar de editores)
			current_mode = EditMode.IDLE
			selected_nodes.clear()
			var sm := get_node_or_null("/root/SelectionManager")
			if is_instance_valid(sm) and is_instance_valid(edit_path) and sm.has_method("set_selection"):
				sm.set_selection([_sel_target()])
			if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
				canvas.switch_tool("select")
			return true

		current_mode = EditMode.IDLE
		if is_instance_valid(canvas):
			canvas.queue_redraw()
		return true

	if _pending_segment_press:
		_pending_segment_press = false
		if is_instance_valid(edit_path) and (edit_path.curve is Curve2D):
			var curve: Curve2D = edit_path.curve
			var ins_idx := _insert_node_at(curve, seg_drag_idx, _closest_t(curve, seg_drag_idx, seg_drag_initial_pt))
			selected_nodes = [ins_idx]
			_sync()
			current_mode = EditMode.IDLE
			seg_drag_idx = -1
			return true

	current_mode = EditMode.IDLE
	selected_handle_type = ""
	selected_handle_idx = -1
	seg_drag_idx = -1
	return true

# ── OPCIÓN 1: Doble Clic para Inserción Inteligente de Nodos ─────────────────

func _on_double_click(path_local_mouse: Vector2) -> bool:
	var curve: Curve2D = edit_path.curve
	var closest_path_local = curve.get_closest_point(path_local_mouse)

	if path_local_mouse.distance_to(closest_path_local) <= CLICK_TOLERANCE * 2.0:
		var seg_idx = _find_segment_index_by_point(closest_path_local)
		if seg_idx != -1:
			var ni := _insert_node_at(curve, seg_idx, _closest_t(curve, seg_idx, closest_path_local))
			selected_nodes = [ni]
			_sync()
			return true
	return false

# ── Arrastre y Manipulación en Tiempo Real (Delta Homogéneo) ──────────────────

func _on_motion(path_local_mouse: Vector2) -> bool:
	if _pending_segment_press:
		if path_local_mouse.distance_to(_press_mouse_local) > 3.0:
			_pending_segment_press = false
			current_mode = EditMode.DRAGGING_SEGMENT
		else:
			return true

	if current_mode == EditMode.IDLE:
		_update_segment_hover(path_local_mouse)
		return false

	if current_mode == EditMode.MARQUEE_SELECT:
		marquee_current_local = path_local_mouse
		if is_instance_valid(canvas) and is_instance_valid(edit_path):
			marquee_current_canvas = canvas.to_local(edit_path.to_global(path_local_mouse))
			canvas.queue_redraw()
		return true

	var curve: Curve2D = edit_path.curve
	# Delta puro en espacio local del Path2D: Sin multiplicadores erróneos de matriz
	var path_delta: Vector2 = path_local_mouse - transform_initial_mouse_local

	match current_mode:
		EditMode.DRAGGING_NODE:
			for i in range(selected_nodes.size()):
				var idx = selected_nodes[i]
				curve.set_point_position(idx, snap_nodes_positions[idx] + path_delta)
			_solve_bezier_cad_live()

		EditMode.DRAGGING_HANDLE:
			var idx = selected_handle_idx
			var initial_handle = snap_handles_in[idx] if selected_handle_type == "in" else snap_handles_out[idx]
			var current_handle_pos = initial_handle + path_delta

			if selected_handle_type == "in":
				curve.set_point_in(idx, current_handle_pos)
				if not Input.is_key_pressed(KEY_SHIFT):
					curve.set_point_out(idx, -current_handle_pos)
			else:
				curve.set_point_out(idx, current_handle_pos)
				if not Input.is_key_pressed(KEY_SHIFT):
					curve.set_point_in(idx, -current_handle_pos)

		EditMode.DRAGGING_SEGMENT:
			var idx_a = seg_drag_idx
			var idx_b = (seg_drag_idx + 1) % curve.point_count
			
			var p_a = curve.get_point_position(idx_a)
			var p_b = curve.get_point_position(idx_b)
			
			var base_out = snap_handles_out[idx_a]
			var base_in = snap_handles_in[idx_b]
			
			var len_total = p_a.distance_to(p_b)
			var t = 0.5 
			if len_total > 0.1:
				t = p_a.distance_to(seg_drag_initial_pt) / len_total
				t = clampf(t, 0.1, 0.9)
			
			var weight_a = (1.0 - t) * 0.75
			var weight_b = t * 0.75
			
			curve.set_point_out(idx_a, base_out + (path_delta * weight_a))
			curve.set_point_in(idx_b, base_in + (path_delta * weight_b))

	_sync()
	return true

# ── OPCIÓN 2: Modo Grab (G) con Restricciones de Sistema (Key Style) ──────

func _start_grab_mode(path_local_mouse: Vector2) -> void:
	current_mode = EditMode.GRAB_MODE
	grab_axis = ""
	grab_origin_mouse_local = path_local_mouse
	_save_snapshot()
	_tx_begin()
	canvas.queue_redraw()

func _apply_grab_logic(path_local_mouse: Vector2) -> void:
	var curve: Curve2D = edit_path.curve
	var path_delta: Vector2 = path_local_mouse - grab_origin_mouse_local

	if grab_axis == "x": path_delta.y = 0
	if grab_axis == "y": path_delta.x = 0

	for i in range(selected_nodes.size()):
		var idx = selected_nodes[i]
		curve.set_point_position(idx, snap_nodes_positions[idx] + path_delta)
	_solve_bezier_cad_live()

	_sync()

func _cancel_grab_logic() -> void:
	var curve: Curve2D = edit_path.curve
	for i in range(curve.point_count):
		curve.set_point_position(i, snap_nodes_positions[i])
		curve.set_point_in(i, snap_handles_in[i])
		curve.set_point_out(i, snap_handles_out[i])
	_sync()

# ── Helpers Geométricos y Sincronización Estricta ─────────────────────────────

func _save_snapshot() -> void:
	var curve: Curve2D = edit_path.curve
	snap_nodes_positions.resize(curve.point_count)
	snap_handles_in.resize(curve.point_count)
	snap_handles_out.resize(curve.point_count)
	
	# Usar mapeo indexado por posición absoluta en el array para evitar desalineaciones con múltiples nodos
	for idx in range(curve.point_count):
		snap_nodes_positions[idx] = curve.get_point_position(idx)
		snap_handles_in[idx] = curve.get_point_in(idx)
		snap_handles_out[idx] = curve.get_point_out(idx)

# ── Insertar un nodo SIN deformar la curva (De Casteljau) ────────────────────
# Antes se añadía con tiradores inventados (15 % de la cuerda) y sin tocar los
# vecinos: la línea cambiaba de forma. Ahora el tramo se parte en dos curvas
# que, juntas, son exactamente la original (como Illustrator / Affinity).

## [P0, C1, C2, P3] del tramo i (el último de un trazado cerrado vuelve al 0).
func _seg_ctrl(curve: Curve2D, i: int) -> Array:
	var j := (i + 1) % curve.point_count
	var p0 := curve.get_point_position(i)
	var p3 := curve.get_point_position(j)
	return [p0, p0 + curve.get_point_out(i), p3 + curve.get_point_in(j), p3]

static func _bez(c: Array, t: float) -> Vector2:
	var u := 1.0 - t
	return c[0] * u * u * u + c[1] * 3.0 * u * u * t + c[2] * 3.0 * u * t * t + c[3] * t * t * t

## t del punto del tramo i más cercano a `p` (muestreo + refinado).
func _closest_t(curve: Curve2D, i: int, p: Vector2) -> float:
	var c := _seg_ctrl(curve, i)
	var best_t := 0.0
	var best_d := INF
	for k in 65:
		var t := float(k) / 64.0
		var d := p.distance_squared_to(_bez(c, t))
		if d < best_d:
			best_d = d
			best_t = t
	var lo := maxf(best_t - 1.0 / 64.0, 0.0)
	var hi := minf(best_t + 1.0 / 64.0, 1.0)
	for _it in 30:
		var m1 := lerpf(lo, hi, 1.0 / 3.0)
		var m2 := lerpf(lo, hi, 2.0 / 3.0)
		if p.distance_squared_to(_bez(c, m1)) < p.distance_squared_to(_bez(c, m2)):
			hi = m2
		else:
			lo = m1
	return (lo + hi) * 0.5

## Parte el tramo i en t: nuevo nodo en i+1 con tiradores exactos y los de
## los vecinos acortados. Devuelve el índice del nodo nuevo.
func _insert_node_at(curve: Curve2D, i: int, t: float) -> int:
	t = clampf(t, 0.001, 0.999)
	var j := (i + 1) % curve.point_count
	var c := _seg_ctrl(curve, i)
	var q0: Vector2 = (c[0] as Vector2).lerp(c[1], t)
	var q1: Vector2 = (c[1] as Vector2).lerp(c[2], t)
	var q2: Vector2 = (c[2] as Vector2).lerp(c[3], t)
	var r0 := q0.lerp(q1, t)
	var r1 := q1.lerp(q2, t)
	var sp := r0.lerp(r1, t)
	curve.set_point_out(i, q0 - c[0])
	curve.set_point_in(j, q2 - c[3])
	curve.add_point(sp, r0 - sp, r1 - sp, i + 1)
	return i + 1

## Punto más cercano sobre TODOS los tramos de `curve`, incluyendo el tramo de
## cierre (último nodo → nodo 0) cuando `is_closed == true`. Godot's Curve2D es
## siempre abierto internamente, así que `curve.get_closest_point` y `curve.sample`
## ignoran el tramo final de cierre.
func _closest_segment_hit(curve: Curve2D, is_closed: bool, path_local_pt: Vector2, max_dist: float = INF) -> Dictionary:
	if curve == null or curve.point_count < 2:
		return {}
	var num_segs: int = curve.point_count if is_closed else curve.point_count - 1
	var best_idx: int = -1
	var best_t: float = 0.5
	var best_pt: Vector2 = Vector2.ZERO
	var min_d2: float = max_dist * max_dist if max_dist < INF else INF
	var pad: float = max_dist if max_dist < INF else 0.0
	for i in range(num_segs):
		var c := _seg_ctrl(curve, i)
		# Rechazo rápido O(1) por envolvente convexa (AABB de los 4 puntos de control)
		if max_dist < INF:
			var p0: Vector2 = c[0]
			var p1: Vector2 = c[1]
			var p2: Vector2 = c[2]
			var p3: Vector2 = c[3]
			var min_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x)) - pad
			var max_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x)) + pad
			if path_local_pt.x < min_x or path_local_pt.x > max_x:
				continue
			var min_y := minf(minf(p0.y, p1.y), minf(p2.y, p3.y)) - pad
			var max_y := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y)) + pad
			if path_local_pt.y < min_y or path_local_pt.y > max_y:
				continue
		for step in range(13):
			var t_val := float(step) / 12.0
			var pt := _bez(c, t_val)
			var d2 := path_local_pt.distance_squared_to(pt)
			if d2 < min_d2:
				min_d2 = d2
				best_idx = i
				best_t = t_val
				best_pt = pt
	if best_idx < 0:
		return {}
	# Refinado por búsqueda ternaria sobre el tramo ganador
	var c_best := _seg_ctrl(curve, best_idx)
	var lo := maxf(best_t - 1.0 / 12.0, 0.0)
	var hi := minf(best_t + 1.0 / 12.0, 1.0)
	for _it in range(12):
		var m1 := lerpf(lo, hi, 1.0 / 3.0)
		var m2 := lerpf(lo, hi, 2.0 / 3.0)
		if path_local_pt.distance_squared_to(_bez(c_best, m1)) < path_local_pt.distance_squared_to(_bez(c_best, m2)):
			hi = m2
		else:
			lo = m1
	best_t = (lo + hi) * 0.5
	best_pt = _bez(c_best, best_t)
	return {"index": best_idx, "t": best_t, "point": best_pt, "dist": path_local_pt.distance_to(best_pt)}

func _find_segment_index_by_point(path_local_pt: Vector2) -> int:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return -1
	var hit := _closest_segment_hit(edit_path.curve, _is_closed(), path_local_pt)
	return int(hit.get("index", -1))

func _update_segment_hover(path_local_mouse: Vector2) -> void:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		if hovered_segment_idx != -1:
			hovered_segment_idx = -1
			if is_instance_valid(canvas):
				canvas.queue_redraw()
		return

	var curve: Curve2D = edit_path.curve
	if curve.point_count < 2:
		if hovered_segment_idx != -1:
			hovered_segment_idx = -1
			if is_instance_valid(canvas):
				canvas.queue_redraw()
		return

	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var effective_scale: float = maxf(zoom * edit_path.global_scale.x, 0.0001)
	var tolerance: float = (CLICK_TOLERANCE * 1.5) / effective_scale

	var hit := _closest_segment_hit(curve, _is_closed(), path_local_mouse, tolerance * 1.2)
	if not hit.is_empty() and float(hit["dist"]) <= tolerance * 1.2:
		var best_idx: int = int(hit["index"])
		var best_t: float = float(hit["t"])
		var closest_path_local: Vector2 = hit["point"]
		var c_seg := _seg_ctrl(curve, best_idx)
		var p_prev: Vector2 = _bez(c_seg, maxf(best_t - 0.05, 0.0))
		var p_next: Vector2 = _bez(c_seg, minf(best_t + 0.05, 1.0))
		var tangent: Vector2 = (p_next - p_prev).normalized()
		if tangent.length_squared() < 0.001:
			tangent = Vector2.RIGHT
		var normal: Vector2 = tangent.orthogonal().normalized()

		if hovered_segment_idx != best_idx or hovered_segment_point.distance_to(closest_path_local) > 0.5:
			hovered_segment_idx = best_idx
			hovered_segment_point = closest_path_local
			hovered_segment_normal = normal
			if is_instance_valid(canvas):
				canvas.queue_redraw()
		return

	if hovered_segment_idx != -1:
		hovered_segment_idx = -1
		if is_instance_valid(canvas):
			canvas.queue_redraw()

func _get_segment_highlight_color() -> Color:
	if is_instance_valid(edit_path):
		var col := Color.BLACK
		if "stroke_color" in edit_path and edit_path.stroke_color is Color:
			col = edit_path.stroke_color
		elif "fill_color" in edit_path and edit_path.fill_color is Color:
			col = edit_path.fill_color
		elif edit_path.has_meta("stroke_color"):
			col = edit_path.get_meta("stroke_color")
		elif edit_path.has_meta("fill_color"):
			col = edit_path.get_meta("fill_color")
		# Si el color del trazado o relleno es rojizo, usar azul celeste para contraste
		if col.r > 0.6 and col.g < 0.35 and col.b < 0.35:
			return Color(0.12, 0.55, 1.0, 1.0)
	return Color(0.95, 0.20, 0.20, 1.0)

func _toggle_select_all() -> void:
	var curve: Curve2D = edit_path.curve
	if selected_nodes.size() == curve.point_count:
		selected_nodes.clear()
	else:
		selected_nodes.clear()
		for i in range(curve.point_count):
			selected_nodes.append(i)
	canvas.queue_redraw()

# ── Deshacer / rehacer de la edición de nodos ────────────────────────────────
# Cada gesto (arrastrar nodo / tirador / tramo, añadir, borrar, G, modo de
# nodo, cerrar, dividir) es UN paso de historial. Antes no se guardaba nada.
var _tx_path: Path2D = null
var _tx_before: Dictionary = {}

static func _path_state(p: Path2D) -> Dictionary:
	var c: Curve2D = p.curve
	var pts: Array = []
	for i in c.point_count:
		pts.append([c.get_point_position(i), c.get_point_in(i), c.get_point_out(i)])
	var st := {"pts": pts, "closed": p.get("closed") if "closed" in p else null,
		"meta_closed": p.get_meta("is_closed") if p.has_meta("is_closed") else null}
	# Trazo de pincel: sus puntos reales (el auxiliar desaparece al salir).
	var line := BrushNodes.line_of(p)
	if line:
		st["line"] = line
		st["line_pts"] = line.points
		st["line_nodes"] = line.get_meta(BrushNodes.META_NODES) if line.has_meta(BrushNodes.META_NODES) else null
	return st

## Restaura la curva EN SU SITIO (mismo Curve2D: la figura sigue conectada).
static func _apply_path_state(p: Path2D, st: Dictionary) -> void:
	var line = st.get("line", null)
	if line is Line2D and is_instance_valid(line):
		if is_instance_valid(p) and p.curve is Curve2D:
			var c0: Curve2D = p.curve
			c0.clear_points()
			for e in st["pts"]:
				c0.add_point(e[0], e[1], e[2])
		line.points = st["line_pts"]
		if st.get("line_nodes") != null:
			line.set_meta(BrushNodes.META_NODES, st["line_nodes"])
		return
	if not is_instance_valid(p) or not (p.curve is Curve2D):
		return
	var c: Curve2D = p.curve
	c.clear_points()
	for e in st["pts"]:
		c.add_point(e[0], e[1], e[2])
	if st["closed"] != null and "closed" in p:
		p.set("closed", st["closed"])
	if st["meta_closed"] != null:
		p.set_meta("is_closed", st["meta_closed"])
	elif p.has_meta("is_closed"):
		p.remove_meta("is_closed")
	p.queue_redraw()

## Firma comparable de un estado (sin la referencia al trazo).
static func _state_key(st: Dictionary) -> String:
	var d := st.duplicate()
	d.erase("line")
	return var_to_str(d)

func _tx_begin() -> void:
	if is_instance_valid(edit_path) and edit_path.curve is Curve2D:
		_tx_path = edit_path
		_tx_before = _path_state(edit_path)
	else:
		_tx_path = null

func _tx_cancel() -> void:
	_tx_path = null
	_tx_before = {}

## Guarda el paso si la curva cambió. `extra`: figura nueva creada (dividir).
func _tx_commit(action_name: String, extra: Node = null, added: Array = [], removed: Array = []) -> void:
	var p := _tx_path
	var before := _tx_before
	_tx_cancel()
	if not is_instance_valid(p) or not (p.curve is Curve2D):
		return
	var after := _path_state(p)
	if _state_key(after) == _state_key(before) and extra == null and added.is_empty() and removed.is_empty():
		return
	var hm := get_node_or_null("/root/HistoryManager")
	if hm == null or not hm.has_method("register_action"):
		return
	var me: WeakRef = weakref(self)
	# Referencias DÉBILES: la curva auxiliar del pincel (y `extra`) se liberan
	# al salir del modo nodos; capturarlas directamente daba «Lambda capture
	# was freed» en el depurador al deshacer después.
	var pw: WeakRef = weakref(p)
	var xw: WeakRef = weakref(extra) if is_instance_valid(extra) else weakref(null)
	var extra_parent: Node = extra.get_parent() if is_instance_valid(extra) else null
	var epw: WeakRef = weakref(extra_parent)
	var extra_idx: int = extra.get_index() if is_instance_valid(extra) else -1
	var fix_sel := func(st: Dictionary) -> void:
		var t = me.get_ref()
		var pp = pw.get_ref()
		if t and pp and is_instance_valid(t.edit_path) and t.edit_path == pp:
			var n: int = (st["pts"] as Array).size()
			t.selected_nodes = t.selected_nodes.filter(func(i): return i < n)
			if is_instance_valid(t.canvas):
				t.canvas.queue_redraw()
	# trazados añadidos (trozos al dividir) y quitados (el otro al combinar):
	# {nodo débil, padre débil, índice}
	var adds: Array = []
	for a in added:
		if is_instance_valid(a) and a.get_parent():
			adds.append([weakref(a), weakref(a.get_parent()), a.get_index()])
	var rems: Array = []
	for r in removed:
		if is_instance_valid(r):
			rems.append([r, r.get_meta("_ns_parent"), int(r.get_meta("_ns_index"))])
			r.remove_meta("_ns_parent")
			r.remove_meta("_ns_index")
	hm.register_action(action_name)
	hm.add_do(func() -> void:
		_apply_path_state(pw.get_ref(), after)
		var ex = xw.get_ref()
		var ep = epw.get_ref()
		if ex and ep and ex.get_parent() == null:
			ep.add_child(ex)
			ep.move_child(ex, mini(extra_idx, ep.get_child_count() - 1))
		for a in adds:
			var an = a[0].get_ref()
			var ap = a[1].get_ref()
			if an and ap and an.get_parent() == null:
				ap.add_child(an)
				ap.move_child(an, mini(int(a[2]), ap.get_child_count() - 1))
		for r in rems:
			if is_instance_valid(r[0]) and r[0].get_parent() != null:
				r[0].get_parent().remove_child(r[0])
		fix_sel.call(after))
	hm.add_undo(func() -> void:
		_apply_path_state(pw.get_ref(), before)
		var ex = xw.get_ref()
		if ex and ex.get_parent() != null:
			ex.get_parent().remove_child(ex)
		for a in adds:
			var an = a[0].get_ref()
			if an and an.get_parent() != null:
				an.get_parent().remove_child(an)
		for i in range(rems.size() - 1, -1, -1):
			var r: Array = rems[i]
			if is_instance_valid(r[0]) and r[0].get_parent() == null and is_instance_valid(r[1]):
				r[1].add_child(r[0])
				r[1].move_child(r[0], mini(int(r[2]), r[1].get_child_count() - 1))
		fix_sel.call(before))
	hm.commit()

func _sync() -> void:
	if is_instance_valid(edit_path):
		edit_path.queue_redraw()
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func _refresh_artboard() -> void:
	if not is_instance_valid(canvas): return
	var container := canvas.get_node_or_null("ArtboardsContainer")
	if container and container.get_child_count() > 0:
		target_artboard = container.get_child(0)

# ── Operaciones Profesionales sobre Nodos y Curvas (Affinity / Illustrator) ───

## ¿Es el auxiliar de un trazo de pincel? (unir con otro / dividir no aplican)
func _is_brush_proxy() -> bool:
	return is_instance_valid(edit_path) and BrushNodes.line_of(edit_path) != null

func _is_closed() -> bool:
	if not is_instance_valid(edit_path):
		return false
	if "closed" in edit_path:
		return bool(edit_path.closed)
	return edit_path.has_meta("is_closed") and bool(edit_path.get_meta("is_closed"))

func _set_closed(on: bool) -> void:
	if "closed" in edit_path:
		edit_path.closed = on
	if edit_path.has_meta("is_closed"):
		edit_path.set_meta("is_closed", on)

## Cambia los nodos EN EL MISMO Curve2D (la figura y el pincel siguen conectados).
func _set_nodes(nodes: Array) -> void:
	var c: Curve2D = edit_path.curve
	c.clear_points()
	for nd in nodes:
		c.add_point(nd[0], nd[1], nd[2])

func _notice(msg: String) -> void:
	var un := get_node_or_null("/root/UserNotices")
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)

## Borra los nodos seleccionados. keep_shape (por defecto): los vecinos ajustan
## sus tiradores para que la curva siga igual (Ctrl+Supr: borrar sin ajustar).
func delete_selected_nodes(keep_shape: bool = true) -> void:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return
	var curve: Curve2D = edit_path.curve
	if curve.point_count == 0 or selected_nodes.is_empty():
		return
	_save_snapshot()
	_tx_begin()
	var closed := _is_closed()
	var nodes := NodeOps.nodes_of(curve)
	var out: Array
	if keep_shape:
		out = NodeOps.delete_keep_shape(nodes, closed, selected_nodes)
	else:
		var dels := selected_nodes.duplicate()
		out = []
		for k in nodes.size():
			if not dels.has(k):
				out.append(nodes[k])
	_set_nodes(out)
	selected_nodes.clear()
	if curve.point_count < 3 and closed:
		_set_closed(false)
	_tx_commit("Borrar nodos")
	if curve.point_count == 0:
		edit_path = null
	_sync()

## Cerrar / abrir el trazado (casilla «Cerrado»).
func join_or_close_path() -> void:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return
	if edit_path.curve.point_count < 2:
		return
	_save_snapshot()
	_tx_begin()
	_set_closed(not _is_closed())
	_tx_commit("Cerrar / abrir trazado")
	_sync()

## Qué haría «Unir» con la selección actual (para el panel):
## "close" (los dos extremos de este trazado) · "other" (un extremo con el
## extremo libre más cercano de otro trazado) · "neighbors" (dos nodos vecinos)
## · "" (nada que unir).
func join_kind() -> String:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return ""
	var n: int = edit_path.curve.point_count
	var closed := _is_closed()
	var sel := selected_nodes.duplicate()
	if sel.size() == 1 and _partner_ok():
		return "partner"
	if sel.size() == 2:
		var a: int = sel[0]
		var b: int = sel[1]
		if not closed and ((a == 0 and b == n - 1) or (b == 0 and a == n - 1)) and n >= 2:
			return "close"
		if NodeOps.are_neighbors(n, closed, a, b):
			return "neighbors"
		return ""
	if sel.size() == 1 and not closed and (sel[0] == 0 or sel[0] == n - 1):
		if not _is_brush_proxy() and not _join_candidate().is_empty():
			return "other"
		return ""
	if sel.is_empty() and not closed and n >= 3:
		return "close"
	return ""

## Extremo libre más cercano de OTRO trazado abierto (mismo contenedor):
## {path, end: "start"/"end", dist (px de lienzo)} o {}.
func _join_candidate() -> Dictionary:
	if selected_nodes.size() != 1 or not is_instance_valid(edit_path):
		return {}
	var c: Curve2D = edit_path.curve
	var i: int = selected_nodes[0]
	var gp: Vector2 = edit_path.to_global(c.get_point_position(i))
	var parent := edit_path.get_parent()
	if parent == null:
		return {}
	var best := {}
	var best_d := INF
	for o in parent.get_children():
		if o == edit_path or not (o is Path2D) or not o.visible or o.curve == null or o.curve.point_count < 2:
			continue
		if o.name == BrushNodes.PROXY_NAME or ("closed" in o and o.closed):
			continue
		for e in [["start", 0], ["end", o.curve.point_count - 1]]:
			var d: float = gp.distance_to(o.to_global(o.curve.get_point_position(int(e[1]))))
			if d < best_d:
				best_d = d
				best = {"path": o, "end": e[0], "dist": d}
	return best

## Nodo de OTRO elemento bajo el cursor (≤ 10 px de pantalla): trazados
## (abiertos o cerrados) y figuras del mismo contenedor.
func _partner_at(gm: Vector2) -> Dictionary:
	if not is_instance_valid(edit_path) or edit_path.get_parent() == null:
		return {}
	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var tol: float = 10.0 / maxf(zoom, 0.0001)
	var API = load("res://script_gdscript/api/vectopen_api.gd")
	var best := {}
	var best_d := tol
	for o in edit_path.get_parent().get_children():
		if o == edit_path or not (o is Node2D) or not o.visible:
			continue
		var nodes: Array = []
		var closed := false
		if o is Path2D and o.curve != null and o.curve.point_count >= 2:
			if o.name == BrushNodes.PROXY_NAME:
				continue
			nodes = NodeOps.nodes_of(o.curve)
			closed = bool(o.closed) if "closed" in o else (o.has_meta("is_closed") and bool(o.get_meta("is_closed")))
		elif o is VectorShape:
			var sc: Dictionary = API.shape_curve(o)
			if sc.is_empty():
				continue
			nodes = NodeOps.nodes_of(sc["curve"])
			closed = bool(sc["closed"])
		else:
			continue
		for k in nodes.size():
			var d: float = gm.distance_to((o as Node2D).to_global(nodes[k][0]))
			if d <= best_d:
				best_d = d
				best = {"node": o, "index": k, "nodes": nodes, "closed": closed}
	return best

func _partner_ok() -> bool:
	return not join_partner.is_empty() and is_instance_valid(join_partner.get("node")) \
		and (join_partner["node"] as Node).get_parent() == edit_path.get_parent()

## UNIR. mode "merge": los extremos pasan a ser un nodo · "line": se conectan
## con un tramo recto nuevo.
func join_selected(mode: String = "merge") -> void:
	var kind := join_kind()
	if kind == "":
		_notice(tr("Para unir: selecciona los dos extremos de un trazado, dos nodos vecinos, o un extremo (se une al extremo libre más cercano de otro trazado)."))
		return
	_save_snapshot()
	_tx_begin()
	var nodes := NodeOps.nodes_of(edit_path.curve)
	var removed: Array = []
	var name_tx := tr("Unir nodos") if mode == "merge" else tr("Unir con línea")
	match kind:
		"close":
			_set_nodes(NodeOps.close_ends(nodes, mode))
			_set_closed(true)
			selected_nodes = [0]
		"neighbors":
			if mode == "line":
				_tx_cancel()
				_notice(tr("«Unir con línea» une extremos; para dos nodos vecinos usa «Unir»."))
				return
			var a: int = selected_nodes[0]
			var b: int = selected_nodes[1]
			var n := nodes.size()
			_set_nodes(NodeOps.merge_neighbors(nodes, _is_closed(), a, b))
			var keep_i: int = n - 2 if (a + b == n - 1 and mini(a, b) == 0 and n > 2) else mini(a, b)
			selected_nodes.clear()
			selected_nodes.append(keep_i)
		"partner":
			var i: int = selected_nodes[0]
			var my_nodes: Array = nodes
			var my_end := "start"
			if _is_closed():
				my_nodes = NodeOps.open_at(nodes, i)
			elif i == nodes.size() - 1:
				my_end = "end"
			elif i != 0:
				_tx_cancel()
				_notice(tr("Para unir con otro elemento, elige un extremo de este trazado (o un nodo de un trazado cerrado)."))
				return
			var P: Node2D = join_partner["node"]
			var xfp: Transform2D = edit_path.global_transform.affine_inverse() * P.global_transform
			var pn: Array = []
			for nd in join_partner["nodes"]:
				pn.append([xfp * (nd[0] as Vector2), xfp.basis_xform(nd[1]), xfp.basis_xform(nd[2])])
			var pj: int = join_partner["index"]
			var o_end := "start"
			if bool(join_partner["closed"]):
				pn = NodeOps.open_at(pn, pj)
			elif pj == pn.size() - 1:
				o_end = "end"
			elif pj != 0:
				_tx_cancel()
				_notice(tr("En un trazado abierto, la pareja tiene que ser uno de sus extremos."))
				return
			var joined_p := NodeOps.combine(my_nodes, my_end, pn, o_end, mode)
			_set_nodes(joined_p)
			_set_closed(false)
			P.set_meta("_ns_parent", P.get_parent())
			P.set_meta("_ns_index", P.get_index())
			P.get_parent().remove_child(P)
			removed.append(P)
			var at_j: int = my_nodes.size() - 1
			selected_nodes.clear()
			selected_nodes.append(at_j)
			if mode == "line":
				selected_nodes.append(at_j + 1)
			join_partner = {}
		"other":
			var cand := _join_candidate()
			var other: Path2D = cand["path"]
			# los nodos del otro, pasados al espacio de este trazado
			var xf: Transform2D = edit_path.global_transform.affine_inverse() * other.global_transform
			var onodes: Array = []
			for nd in NodeOps.nodes_of(other.curve):
				onodes.append([xf * (nd[0] as Vector2), xf.basis_xform(nd[1]), xf.basis_xform(nd[2])])
			var my_end := "start" if selected_nodes[0] == 0 else "end"
			var joined := NodeOps.combine(nodes, my_end, onodes, String(cand["end"]), mode)
			_set_nodes(joined)
			other.set_meta("_ns_parent", other.get_parent())
			other.set_meta("_ns_index", other.get_index())
			other.get_parent().remove_child(other)
			removed.append(other)
			var join_at := (nodes.size() - 1)
			selected_nodes.clear()
			selected_nodes.append(join_at)
			if mode == "line":
				selected_nodes.append(join_at + 1)
	_tx_commit(name_tx, null, [], removed)
	_sync()

## DIVIDIR por cada nodo seleccionado (o, sin selección, por el tramo bajo el
## ratón: se añade ahí un nodo). Los trozos copian TODO el estilo del trazado.
func split_curve_at_selected() -> void:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return
	var curve: Curve2D = edit_path.curve
	if curve.point_count < 2:
		return
	_save_snapshot()
	_tx_begin()
	var closed := _is_closed()
	if hovered_segment_idx != -1 and hovered_segment_idx < (curve.point_count if closed else curve.point_count - 1) and selected_nodes.is_empty():
		var ins_idx := _insert_node_at(curve, hovered_segment_idx, _closest_t(curve, hovered_segment_idx, hovered_segment_point))
		selected_nodes = [ins_idx]
		hovered_segment_idx = -1
	if selected_nodes.is_empty():
		_tx_cancel()
		_notice(tr("Para dividir: selecciona uno o varios nodos."))
		return
	if _is_brush_proxy() and not closed:
		_tx_cancel()
		_notice(tr("Los trazos de pincel no se pueden dividir; conviértelos antes en trazado."))
		return
	var pieces := NodeOps.split(NodeOps.nodes_of(curve), closed, selected_nodes)
	if pieces.size() <= 1 and not closed:
		_tx_cancel()
		_notice(tr("Elige un nodo intermedio (no un extremo) para dividir."))
		return
	_set_nodes(pieces[0])
	_set_closed(false)
	var added: Array = []
	var parent := edit_path.get_parent()
	for k in range(1, pieces.size()):
		var np: Node = edit_path.duplicate()
		np.name = NameUtils.unique_child_name(parent, String(edit_path.name))
		var cv := NodeOps.curve_of(pieces[k])
		np.curve = cv
		if "closed" in np:
			np.closed = false
		if "subpaths" in np:
			var no_subs: Array[Curve2D] = []
			np.subpaths = no_subs
		parent.add_child(np)
		parent.move_child(np, edit_path.get_index() + k)
		np.global_transform = edit_path.global_transform
		added.append(np)
	selected_nodes = [edit_path.curve.point_count - 1]
	_tx_commit(tr("Dividir trazado"), null, added)
	_sync()

func set_selected_nodes_mode(mode: String) -> void:
	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return
	var curve: Curve2D = edit_path.curve
	if curve.point_count == 0 or selected_nodes.is_empty():
		return

	_save_snapshot()
	_tx_begin()
	var n_pts = curve.point_count
	var is_closed: bool = edit_path.closed if ("closed" in edit_path) else (edit_path.has_meta("is_closed") and bool(edit_path.get_meta("is_closed")))

	for idx in selected_nodes:
		if idx < 0 or idx >= n_pts:
			continue

		var pos = curve.get_point_position(idx)
		var h_in = curve.get_point_in(idx)
		var h_out = curve.get_point_out(idx)

		var is_first: bool = (idx == 0) and not is_closed
		var is_last: bool = (idx == n_pts - 1) and not is_closed

		var prev_idx = (idx - 1 + n_pts) % n_pts
		var next_idx = (idx + 1) % n_pts
		var prev_pos = curve.get_point_position(prev_idx)
		var next_pos = curve.get_point_position(next_idx)

		var dir := Vector2.ZERO
		var base_len := 25.0

		if is_first:
			dir = (next_pos - pos).normalized()
			base_len = maxf((next_pos - pos).length() * 0.25, 10.0)
		elif is_last:
			dir = (pos - prev_pos).normalized()
			base_len = maxf((pos - prev_pos).length() * 0.25, 10.0)
		else:
			dir = (next_pos - prev_pos).normalized()
			base_len = maxf(((next_pos - pos).length() + (pos - prev_pos).length()) * 0.25, 10.0)

		if dir == Vector2.ZERO:
			dir = Vector2.RIGHT

		match mode:
			"sharp":
				# Cúspide: tangentes independientes
				if is_first:
					var default_t = (next_pos - pos) * 0.2
					if default_t == Vector2.ZERO: default_t = Vector2(20, 0)
					curve.set_point_out(idx, default_t)
					curve.set_point_in(idx, -default_t)
				elif is_last:
					var default_t = (pos - prev_pos) * 0.2
					if default_t == Vector2.ZERO: default_t = Vector2(20, 0)
					curve.set_point_in(idx, -default_t)
					curve.set_point_out(idx, default_t)
				else:
					if h_in == Vector2.ZERO and h_out == Vector2.ZERO:
						var default_t = (next_pos - prev_pos) * 0.15
						if default_t == Vector2.ZERO: default_t = Vector2(20, 0)
						curve.set_point_in(idx, -default_t)
						curve.set_point_out(idx, default_t)
			"smooth":
				# Suave: tiradores en dirección opuesta (colineales), manteniendo magnitudes individuales
				var smooth_dir := dir
				if h_out != Vector2.ZERO and h_in != Vector2.ZERO:
					smooth_dir = (h_out - h_in).normalized()
				elif h_out != Vector2.ZERO:
					smooth_dir = h_out.normalized()
				elif h_in != Vector2.ZERO:
					smooth_dir = -h_in.normalized()

				var len_out = h_out.length() if h_out != Vector2.ZERO else base_len
				var len_in = h_in.length() if h_in != Vector2.ZERO else base_len
				curve.set_point_out(idx, smooth_dir * len_out)
				curve.set_point_in(idx, -smooth_dir * len_in)
			"symmetric":
				# Simétrico: tiradores opuestos y de idéntica longitud
				var sym_dir := dir
				var avg_len := base_len
				if h_out != Vector2.ZERO and h_in != Vector2.ZERO:
					sym_dir = (h_out - h_in).normalized()
					avg_len = (h_out.length() + h_in.length()) * 0.5
				elif h_out != Vector2.ZERO:
					sym_dir = h_out.normalized()
					avg_len = h_out.length()
				elif h_in != Vector2.ZERO:
					sym_dir = -h_in.normalized()
					avg_len = h_in.length()

				curve.set_point_out(idx, sym_dir * avg_len)
				curve.set_point_in(idx, -sym_dir * avg_len)
			"retract":
				# Retirar tiradores: convierte a vértice recto
				curve.set_point_in(idx, Vector2.ZERO)
				curve.set_point_out(idx, Vector2.ZERO)

	_tx_commit("Tipo de nodo")
	_sync()

# ── Renderizado Overlays en Pantalla ──────────────────────────────────────────

func draw_preview(c: Node2D) -> void:
	_drop_stale_path()
	if not is_instance_valid(c):
		return

	var vp := c.get_viewport()
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var inv: float = 1.0 / clampf(zoom, 0.0002, 100000.0)

	var base_h_radius: float = canvas.get_meta("bezier_handle_radius") if (is_instance_valid(canvas) and canvas.has_meta("bezier_handle_radius")) else HANDLE_RADIUS
	# Todo en píxeles de PANTALLA (× inv): mismo tamaño a cualquier zoom, como
	# el recuadro de selección. Antes los mínimos estaban en unidades del
	# dibujo (p. ej. 3,5) y con mucho zoom los nodos se veían enormes.
	var r_node: float = NODE_DRAW_PX * inv
	var r_handle: float = base_h_radius * inv
	var thickness: float = 1.0 * inv

	var force_all_handles: bool = bool(canvas.get_meta("bezier_show_all_handles")) if (is_instance_valid(canvas) and canvas.has_meta("bezier_show_all_handles")) else true

	# Marquee / Lazo selection box (visible siempre, incluso sin edit_path previo)
	if current_mode == EditMode.MARQUEE_SELECT:
		var m_min := Vector2(minf(marquee_start_canvas.x, marquee_current_canvas.x), minf(marquee_start_canvas.y, marquee_current_canvas.y))
		var m_sz := Vector2(absf(marquee_current_canvas.x - marquee_start_canvas.x), absf(marquee_current_canvas.y - marquee_start_canvas.y))
		var m_rect := Rect2(m_min, m_sz)
		c.draw_rect(m_rect, Color(0.12, 0.52, 0.95, 0.15), true)
		c.draw_rect(m_rect, Color(0.12, 0.52, 0.95, 0.9), false, thickness)

	if not is_instance_valid(edit_path) or not (edit_path.curve is Curve2D):
		return

	var curve: Curve2D = edit_path.curve

	# Pareja de unión: anillo naranja y línea discontinua hasta el nodo propio
	if _partner_ok() and selected_nodes.size() == 1:
		var P: Node2D = join_partner["node"]
		var pp: Vector2 = c.to_local(P.to_global(join_partner["nodes"][int(join_partner["index"])][0]))
		var mine: Vector2 = c.to_local(edit_path.to_global(curve.get_point_position(selected_nodes[0])))
		var orange := Color(1.0, 0.55, 0.1)
		c.draw_dashed_line(mine, pp, Color(orange, 0.8), thickness * 1.5, 6.0 * inv)
		c.draw_arc(pp, r_node * 2.2, 0, TAU, 24, orange, thickness * 2.0, true)
		c.draw_circle(pp, r_node * 1.1, orange)

	# Dibujar líneas guía por teclado (Grab mode)
	if current_mode == EditMode.GRAB_MODE and grab_axis != "":
		var origin_canvas = c.to_local(edit_path.to_global(grab_origin_mouse_local))
		if grab_axis == "x":
			c.draw_line(Vector2(-10000, origin_canvas.y), Vector2(10000, origin_canvas.y), COLOR_GRAB_AXIS_X, thickness * 1.5)
		elif grab_axis == "y":
			c.draw_line(Vector2(origin_canvas.x, -10000), Vector2(origin_canvas.x, 10000), COLOR_GRAB_AXIS_Y, thickness * 1.5)

	# ── Resaltado de Segmento y Marca Azul Perpendicular (Tick Mark) ────────────
	if hovered_segment_idx >= 0 and is_instance_valid(edit_path) and (edit_path.curve is Curve2D):
		var is_closed: bool = edit_path.closed if ("closed" in edit_path) else (edit_path.has_meta("is_closed") and bool(edit_path.get_meta("is_closed")))
		var num_segs: int = curve.point_count if is_closed else curve.point_count - 1
		if hovered_segment_idx < num_segs:
			var hi_col: Color = _get_segment_highlight_color()
			var seg_pts: PackedVector2Array = PackedVector2Array()
			# Puntos según lo largo que se ve en pantalla (con mucho zoom, 24
			# puntos dejaban la línea quebrada y fuera del trazo).
			var a0 := edit_path.to_global(curve.get_point_position(hovered_segment_idx))
			var a1 := edit_path.to_global(curve.get_point_position((hovered_segment_idx + 1) % curve.point_count))
			var screen_len: float = (a1.distance_to(a0) + (curve.get_point_out(hovered_segment_idx).length() + curve.get_point_in((hovered_segment_idx + 1) % curve.point_count).length()) * edit_path.global_scale.x) * zoom
			var c_hi := _seg_ctrl(curve, hovered_segment_idx)
			var num_samples := clampi(int(screen_len / 3.0), 24, 2000)
			for s in range(num_samples + 1):
				var t_val := float(s) / float(num_samples)
				var pt_loc := _bez(c_hi, t_val)
				seg_pts.append(c.to_local(edit_path.to_global(pt_loc)))
			if seg_pts.size() >= 2:
				c.draw_polyline(seg_pts, hi_col, 1.5 * inv, true)

			# Marca perpendicular azul en la coordenada exacta del cursor sobre la curva
			var tick_canvas := c.to_local(edit_path.to_global(hovered_segment_point))
			var norm_world := edit_path.to_global(hovered_segment_point + hovered_segment_normal) - edit_path.to_global(hovered_segment_point)
			var norm_screen := norm_world.normalized()
			# Marca corta y fina (como Affinity): 10 px, 1,25 px, halo blanco suave.
			var tick_half_len: float = 5.0 * inv
			var p_t1 := tick_canvas - norm_screen * tick_half_len
			var p_t2 := tick_canvas + norm_screen * tick_half_len
			c.draw_line(p_t1, p_t2, Color(1.0, 1.0, 1.0, 0.85), 3.0 * inv, true)
			c.draw_line(p_t1, p_t2, COLOR_TICK_BLUE, 1.25 * inv, true)

	# Nodos y Tiradores
	for i in range(curve.point_count):
		var p_local = curve.get_point_position(i)
		var p_canvas = c.to_local(edit_path.to_global(p_local))
		var is_selected = i in selected_nodes

		var h_in = curve.get_point_in(i)
		var h_out = curve.get_point_out(i)

		# Mostrar handles si el nodo está seleccionado O si force_all_handles está activo y la curva tiene tiradores
		var show_handles = is_selected or (force_all_handles and (h_in != Vector2.ZERO or h_out != Vector2.ZERO))

		if show_handles:
			var h_line_col = Color(0.12, 0.52, 0.95, 0.85) if is_selected else Color(0.12, 0.52, 0.95, 0.45)
			var h_stroke_col = Color(0.08, 0.44, 0.88, 1.0) if is_selected else Color(0.12, 0.52, 0.95, 0.7)

			if h_in != Vector2.ZERO:
				var h_in_canvas = c.to_local(edit_path.to_global(p_local + h_in))
				c.draw_line(p_canvas, h_in_canvas, h_line_col, thickness, true)
				c.draw_circle(h_in_canvas, r_handle, Color.WHITE)
				c.draw_arc(h_in_canvas, r_handle, 0.0, TAU, 20, h_stroke_col, thickness, true)

			if h_out != Vector2.ZERO:
				var h_out_canvas = c.to_local(edit_path.to_global(p_local + h_out))
				c.draw_line(p_canvas, h_out_canvas, h_line_col, thickness, true)
				c.draw_circle(h_out_canvas, r_handle, Color.WHITE)
				c.draw_arc(h_out_canvas, r_handle, 0.0, TAU, 20, h_stroke_col, thickness, true)

		# Dibujar puntos de anclaje (cuadrados estilo Illustrator/Figma) con halo de alto contraste
		var node_box = Rect2(p_canvas - Vector2(r_node, r_node), Vector2(r_node * 2.0, r_node * 2.0))
		c.draw_rect(node_box.grow(1.0 * inv), Color(1.0, 1.0, 1.0, 0.7), false, thickness)
		if is_selected:
			# Relleno rojo vivo para máxima visibilidad (pedido explícito por el usuario)
			c.draw_rect(node_box, COLOR_NODE_SELECTED, true)
			c.draw_rect(node_box, COLOR_NODE_SELECTED_BORDER, false, thickness)
		else:
			c.draw_rect(node_box, COLOR_NODE_FILL, true)
			c.draw_rect(node_box, COLOR_NODE_STROKE, false, thickness)
	# Cotas y badges CAD en vivo sobre los segmentos del trazado Bézier
	_BezierCAD.draw_overlay(c, edit_path, zoom)

func _solve_bezier_cad_live() -> void:
	if not is_instance_valid(edit_path) or not _BezierCAD.has_constraints(edit_path):
		return
	var doc_vars := {}
	var p := edit_path.get_parent()
	if is_instance_valid(p) and p.has_meta(_CadSolverNS.DOC_META):
		var sys: Dictionary = p.get_meta(_CadSolverNS.DOC_META)
		doc_vars = _CadExprNS.resolve_variables(sys.get("variables", {}) as Dictionary)
	var pin_idx := selected_nodes[0] if not selected_nodes.is_empty() else -1
	_BezierCAD.solve_path(edit_path, pin_idx, doc_vars)

func _is_cad_panel_open() -> bool:
	if not is_inside_tree():
		return false
	var cp := get_tree().root.find_child("cad", true, false) as Control
	return is_instance_valid(cp) and cp.is_visible_in_tree()

func _notify_cad_panel_sync() -> void:
	if not is_inside_tree():
		return
	var cp := get_tree().root.find_child("cad", true, false) as Control
	if is_instance_valid(cp) and cp.has_method("sync"):
		cp.sync()
