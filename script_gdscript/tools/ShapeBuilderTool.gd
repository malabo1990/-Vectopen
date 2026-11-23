# =============================================================================
# VECTOPEN — CONSTRUCTOR DE FORMAS (SHAPE BUILDER)
# RUTA: res://script_gdscript/tools/ShapeBuilderTool.gd
# Como el de Illustrator / Affinity / Inkscape:
#   · las figuras SELECCIONADAS se dividen en regiones (cada zona donde se
#     solapan, y cada parte suelta, es una región);
#   · arrastrar (o clic) por regiones las UNE en una figura con el estilo de la
#     región donde empieza el gesto, y esas regiones se RECORTAN de las
#     figuras originales (lo demás de cada figura sigue siendo suyo);
#   · Alt + arrastrar / clic BORRA esas regiones de las figuras;
#   · arrastrar desde un hueco = recuadro que marca las regiones que toca;
#   · conserva piezas sueltas y agujeros (poly_set.gd); un paso de deshacer.
# =============================================================================
class_name ShapeBuilderTool
extends ToolBase

const _GeomCore = preload("res://script_gdscript/shapes/VectorGeometryCore.gd")
const VectorPathScript = preload("res://script_gdscript/shapes/VectorPath.gd")
const PS = preload("res://script_gdscript/shapes/poly_set.gd")
const _StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")

## Propiedades de estilo que heredan las figuras resultantes.
const STYLE_PROPS := ["fill_color", "stroke_color", "stroke_width", "stroke_align", "stroke_style",
	"fill_gradient", "fill_gradient_type", "fill_gradient_angle", "fill_gradient_p0", "fill_gradient_p1",
	"effects", "blend_mode"]

var participant_shapes: Array[CanvasItem] = []
## {id, pieces, sources (índices en participant_shapes), top, aabb, fill (polígonos sin agujeros)}
var _atomic_regions: Array[Dictionary] = []
var _hovered_region_id: int = -1
var _selected_region_ids: Array[int] = []

var _is_mouse_down: bool = false
var _is_alt_pressed: bool = false
var _is_ctrl_pressed: bool = false
var _last_mouse_pos: Vector2 = Vector2.ZERO

var _drag_trail: PackedVector2Array = []
var _is_marquee: bool = false
var _marquee_start: Vector2 = Vector2.ZERO
var _marquee_current: Vector2 = Vector2.ZERO

func get_class_name() -> String:
	return "ShapeBuilderTool"

func activate() -> void:
	super.activate()
	_update_cursor()
	_gather_participant_shapes()
	_recalculate_regions()
	if participant_shapes.size() >= 2:
		_select_shapes(participant_shapes)
	if participant_shapes.size() < 2:
		_notice(tr("Constructor de formas: selecciona 2 o más figuras que se solapen y vuelve a elegir la herramienta."))
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func deactivate() -> void:
	super.deactivate()
	_atomic_regions.clear()
	_selected_region_ids.clear()
	_drag_trail.clear()
	_hovered_region_id = -1
	_is_mouse_down = false
	_is_marquee = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if is_instance_valid(canvas):
		canvas.queue_redraw()

func _notice(msg: String) -> void:
	var un := get_node_or_null("/root/UserNotices") if is_inside_tree() else null
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)

func _update_cursor() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_FORBIDDEN if _is_alt_pressed else Input.CURSOR_CROSS)

# ── participantes y regiones ─────────────────────────────────────────────────
## Solo la SELECCIÓN (antes, sin selección cogía todas las figuras de la
## página: con muchas era lentísimo y mezclaba cosas que no tocaban).
func _gather_participant_shapes() -> void:
	participant_shapes.clear()
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	var sel: Array = sm.get_selected() if is_instance_valid(sm) and sm.has_method("get_selected") else []
	# Mover borra la selección al dejar la herramienta: la de justo antes
	if sel.is_empty() and is_instance_valid(canvas) and "selection_before_tool_change" in canvas:
		sel = canvas.selection_before_tool_change
	for s in sel:
		if is_instance_valid(s) and s is Node2D and not _shape_pieces(s).is_empty():
			participant_shapes.append(s)
	_sort_by_draw_order()

## De abajo arriba en el orden de dibujo: la región toma el estilo del de más arriba.
func _sort_by_draw_order() -> void:
	participant_shapes.sort_custom(func(a, b) -> bool: return b.is_greater_than(a))

## Área de la figura en coordenadas globales (contorno + subtrazados, par-impar).
func _shape_pieces(shape: Node) -> Array:
	if not (shape is CanvasItem):
		return []
	var rings: Array = []
	for g in _GeomCore.get_evaluated_geometry(shape):
		var t := PackedVector2Array()
		for pt in g:
			t.append(shape.global_transform * pt)
		if t.size() >= 3:
			rings.append(t)
	return PS.of_rings_evenodd(rings)

func _recalculate_regions() -> void:
	_atomic_regions.clear()
	_selected_region_ids.clear()
	_hovered_region_id = -1
	if participant_shapes.size() < 2:
		return
	var regions: Array = []      # {pieces, sources}
	for i in participant_shapes.size():
		var s = participant_shapes[i]
		if not is_instance_valid(s):
			continue
		var cur := _shape_pieces(s)
		if cur.is_empty():
			continue
		var nxt: Array = []
		for r in regions:
			var inter := PS.intersect(r["pieces"], cur)
			if PS.total_area(inter) >= PS.MIN_AREA:
				nxt.append({"pieces": inter, "sources": (r["sources"] as Array) + [i]})
			var diff := PS.subtract(r["pieces"], cur)
			if PS.total_area(diff) >= PS.MIN_AREA:
				nxt.append({"pieces": diff, "sources": r["sources"]})
			cur = PS.subtract(cur, r["pieces"])
		if PS.total_area(cur) >= PS.MIN_AREA:
			nxt.append({"pieces": cur, "sources": [i]})
		regions = nxt
	# cada pieza suelta es su propia región (se marca por separado)
	var id := 0
	for r in regions:
		for pc in r["pieces"]:
			var srcs: Array = r["sources"]
			_atomic_regions.append({
				"id": id, "pieces": [pc], "sources": srcs,
				"top": int(srcs.max()), "aabb": _aabb(pc["o"]),
				"fill": _StrokeGeom.evenodd_fill(PS.rings([pc])),
				"polygon": pc["o"],   # compatibilidad: contorno de la región
			})
			id += 1

func _aabb(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r

func _region_at(p: Vector2) -> int:
	for reg in _atomic_regions:
		if (reg["aabb"] as Rect2).grow(0.5).has_point(p) and PS.contains(reg["pieces"][0], p):
			return int(reg["id"])
	return -1

func _region(id: int) -> Dictionary:
	for reg in _atomic_regions:
		if int(reg["id"]) == id:
			return reg
	return {}

# ── entrada ──────────────────────────────────────────────────────────────────
## Posición del PROPIO evento en coordenadas del mundo (la del cursor del
## sistema puede ir un paso por detrás con tableta o eventos encadenados).
func _event_world(event: InputEvent) -> Vector2:
	if is_instance_valid(canvas) and event is InputEventMouse:
		return canvas.get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	return event.position if event is InputEventMouse else Vector2.ZERO

func handle_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var old_alt := _is_alt_pressed
		_is_alt_pressed = event.alt_pressed
		_is_ctrl_pressed = event.ctrl_pressed
		if old_alt != _is_alt_pressed:
			_update_cursor()
			if is_instance_valid(canvas):
				canvas.queue_redraw()
		if event.pressed and event.keycode == KEY_ESCAPE:
			_cancel()
			return true
		return false

	if event is InputEventMouseMotion:
		_is_alt_pressed = event.alt_pressed
		_is_ctrl_pressed = event.ctrl_pressed
		_update_cursor()
		var mouse_pos: Vector2 = _event_world(event)
		if _is_mouse_down:
			if _is_marquee:
				_marquee_current = mouse_pos
			else:
				# el tramo DESDE la posición anterior (antes se pisaba antes de
				# comprobarlo: al arrastrar deprisa se saltaban regiones)
				_mark_segment(_last_mouse_pos, mouse_pos)
				_drag_trail.append(mouse_pos)
		else:
			_hovered_region_id = _region_at(mouse_pos)
		_last_mouse_pos = mouse_pos
		if is_instance_valid(canvas):
			canvas.queue_redraw()
		return true

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_is_alt_pressed = event.alt_pressed
		_update_cursor()
		var mouse_pos: Vector2 = _event_world(event)
		_last_mouse_pos = mouse_pos
		if event.pressed:
			_is_mouse_down = true
			_drag_trail.clear()
			_selected_region_ids.clear()
			_hovered_region_id = _region_at(mouse_pos)
			if _hovered_region_id != -1:
				_is_marquee = false
				_drag_trail.append(mouse_pos)
				_selected_region_ids = [_hovered_region_id]
			else:
				_is_marquee = true
				_marquee_start = mouse_pos
				_marquee_current = mouse_pos
		else:
			_is_mouse_down = false
			if _is_marquee:
				_is_marquee = false
				_mark_rect(Rect2(_marquee_start, _marquee_current - _marquee_start).abs())
			if not _selected_region_ids.is_empty():
				if _is_alt_pressed:
					_commit_subtracted_regions()
				else:
					_commit_merged_shape()
			_drag_trail.clear()
			_selected_region_ids.clear()
		if is_instance_valid(canvas):
			canvas.queue_redraw()
		return true
	return false

## Marca las regiones que cruza el tramo p1 → p2 (muestreado cada 2 px de pantalla).
func _mark_segment(p1: Vector2, p2: Vector2) -> void:
	var z: float = 1.0
	if is_instance_valid(canvas) and canvas.get_viewport():
		z = canvas.get_viewport().get_canvas_transform().get_scale().x
	var step := 2.0 / maxf(z, 0.0001)
	var n := maxi(1, int(ceil(p1.distance_to(p2) / step)))
	for k in range(n + 1):
		var id := _region_at(p1.lerp(p2, float(k) / n))
		if id != -1 and not _selected_region_ids.has(id):
			_selected_region_ids.append(id)

## Recuadro: las regiones que toca.
func _mark_rect(rect: Rect2) -> void:
	if rect.size.x < 3.0 and rect.size.y < 3.0:
		return
	var box := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	for reg in _atomic_regions:
		if not (reg["aabb"] as Rect2).intersects(rect):
			continue
		if PS.total_area(PS.intersect_poly(reg["pieces"], box)) >= PS.MIN_AREA:
			_selected_region_ids.append(int(reg["id"]))

# ── vista previa ─────────────────────────────────────────────────────────────
func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c):
		return
	var inv := c.get_global_transform().affine_inverse()
	for reg in _atomic_regions:
		var id: int = int(reg["id"])
		var hot: bool = _selected_region_ids.has(id) or _hovered_region_id == id
		var fill_col: Color
		var border_col: Color
		if hot:
			fill_col = Color(1.0, 0.2, 0.2, 0.38) if _is_alt_pressed else Color(0.15, 0.65, 1.0, 0.40)
			border_col = Color(1.0, 0.15, 0.15, 0.95) if _is_alt_pressed else Color(0.10, 0.75, 1.0, 0.95)
		else:
			fill_col = Color(0.2, 0.4, 0.8, 0.05)
			border_col = Color(0.3, 0.5, 0.8, 0.35)
		for poly in reg["fill"]:
			var lp: PackedVector2Array = inv * PackedVector2Array(poly)
			if lp.size() >= 3:
				c.draw_colored_polygon(lp, fill_col)
				if hot:
					_draw_hatching(c, poly, Color(1.0, 0.35, 0.35, 0.65) if _is_alt_pressed else Color(0.30, 0.85, 1.0, 0.70))
		for ring in PS.rings(reg["pieces"]):
			var lr: PackedVector2Array = inv * PackedVector2Array(ring)
			lr.append(lr[0])
			c.draw_polyline(lr, border_col, 2.0 if hot else 1.2, true)
	if _drag_trail.size() >= 2 and not _is_marquee:
		var tl: PackedVector2Array = inv * _drag_trail
		c.draw_polyline(tl, Color(1.0, 0.3, 0.3, 0.9) if _is_alt_pressed else Color(0.2, 0.8, 1.0, 0.9), 3.0, true)
	if _is_marquee:
		var a: Vector2 = inv * _marquee_start
		var b: Vector2 = inv * _marquee_current
		var r := Rect2(a, b - a).abs()
		c.draw_rect(r, Color(0.2, 0.6, 1.0, 0.15), true)
		c.draw_rect(r, Color(0.2, 0.6, 1.0, 0.85), false, 1.5)
	if _is_mouse_down or _hovered_region_id != -1:
		_draw_mode_badge(c, inv * _last_mouse_pos)

func _draw_hatching(c: Node2D, global_poly: PackedVector2Array, col: Color) -> void:
	var inv := c.get_global_transform().affine_inverse()
	var bb := _aabb(global_poly)
	var step := 12.0
	var d := bb.position.x - bb.size.y
	while d < bb.end.x + bb.size.y:
		var seg := PackedVector2Array([Vector2(d, bb.position.y), Vector2(d + bb.size.y, bb.end.y)])
		for s in Geometry2D.intersect_polyline_with_polygon(seg, global_poly):
			if s.size() >= 2:
				c.draw_line(inv * s[0], inv * s[1], col, 1.2)
		d += step

func _draw_mode_badge(c: Node2D, local_pos: Vector2) -> void:
	var p := local_pos + Vector2(16, 16)
	var col := Color(0.9, 0.2, 0.2, 0.9) if _is_alt_pressed else Color(0.1, 0.6, 1.0, 0.9)
	c.draw_circle(p, 7.0, col)
	c.draw_circle(p, 7.0, Color.WHITE, false, 1.0)
	c.draw_line(p + Vector2(-3.5, 0), p + Vector2(3.5, 0), Color.WHITE, 1.8)
	if not _is_alt_pressed:
		c.draw_line(p + Vector2(0, -3.5), p + Vector2(0, 3.5), Color.WHITE, 1.8)

# ── aplicar ──────────────────────────────────────────────────────────────────
func _selected_union() -> Array:
	var pieces: Array = []
	for id in _selected_region_ids:
		var reg := _region(id)
		if not reg.is_empty():
			pieces.append_array(reg["pieces"])
	return PS.union(pieces)

## Índices de las figuras que tienen alguna región marcada.
func _involved() -> Array:
	var out: Array = []
	for id in _selected_region_ids:
		var reg := _region(id)
		for s in reg.get("sources", []):
			if not out.has(s):
				out.append(s)
	out.sort()
	return out

## Trazado con las piezas (coordenadas globales) dentro de `parent`, con el
## estilo de `style_src`.
func _make_path(pieces: Array, parent: Node, style_src: Node, nm: String) -> VectorPath:
	var np: VectorPath = VectorPathScript.new() as VectorPath
	np.name = NameUtils.unique_child_name(parent, nm)
	np.closed = true
	var inv: Transform2D = (parent as CanvasItem).global_transform.affine_inverse() if parent is CanvasItem else Transform2D.IDENTITY
	var curves: Array[Curve2D] = []
	for ring in PS.rings(pieces):
		var cv := Curve2D.new()
		for p in ring:
			cv.add_point(inv * p)
		curves.append(cv)
	np.curve = curves[0]
	if curves.size() > 1:
		np.subpaths = curves.slice(1)
	if is_instance_valid(style_src):
		for k in STYLE_PROPS:
			if k in style_src and k in np:
				np.set(k, style_src.get(k))
		np.modulate = style_src.modulate
		if style_src.has_meta("blend_mode"):
			np.set_meta("blend_mode", style_src.get_meta("blend_mode"))
		if not ("fill_color" in style_src):
			np.fill_color = Color(0.5, 0.5, 0.5)
	return np

## Aplica el cambio como UN paso de deshacer: quita `removed` y pone `added`
## ({node, parent, index}).
func _apply_change(action_name: String, removed: Array, added: Array) -> void:
	var do_fn := func() -> void:
		for r in removed:
			if is_instance_valid(r["node"]) and r["node"].get_parent() == r["parent"]:
				r["parent"].remove_child(r["node"])
		for a in added:
			if is_instance_valid(a["node"]) and a["node"].get_parent() == null:
				a["parent"].add_child(a["node"])
				a["parent"].move_child(a["node"], clampi(a["index"], 0, a["parent"].get_child_count() - 1))
	var undo_fn := func() -> void:
		for a in added:
			if is_instance_valid(a["node"]) and a["node"].get_parent() == a["parent"]:
				a["parent"].remove_child(a["node"])
		for i in range(removed.size() - 1, -1, -1):
			var r: Dictionary = removed[i]
			if is_instance_valid(r["node"]) and r["node"].get_parent() == null:
				r["parent"].add_child(r["node"])
				r["parent"].move_child(r["node"], clampi(r["index"], 0, r["parent"].get_child_count() - 1))
	do_fn.call()
	var hm = get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if is_instance_valid(hm) and hm.has_method("register_action"):
		hm.register_action(action_name)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()

## UNIR: las regiones marcadas pasan a ser UNA figura (estilo de la región donde
## empezó el gesto) y se recortan de las figuras de las que salían.
func _commit_merged_shape() -> void:
	if _selected_region_ids.is_empty():
		return
	var union := _selected_union()
	if PS.total_area(union) < PS.MIN_AREA:
		return
	var first := _region(_selected_region_ids[0])
	var style_src: Node = participant_shapes[int(first["top"])]
	var removed: Array = []
	var added: Array = []
	var keep: Array = []
	var top_parent: Node = style_src.get_parent()
	var top_index := style_src.get_index()
	var involved := _involved()
	for i in involved:
		var s = participant_shapes[i]
		var rest := PS.subtract(_shape_pieces(s), union)
		var par: Node = s.get_parent()
		var idx: int = s.get_index()
		removed.append({"node": s, "parent": par, "index": idx})
		if PS.total_area(rest) >= PS.MIN_AREA:
			var np := _make_path(rest, par, s, String(s.name))
			added.append({"node": np, "parent": par, "index": idx})
			keep.append(np)
		if par == top_parent:
			top_index = maxi(top_index, idx)
	var merged := _make_path(union, top_parent, style_src, String(style_src.name) + " (unión)")
	added.append({"node": merged, "parent": top_parent, "index": top_index + 1})
	_apply_change(tr("Constructor de formas · unir"), removed, added)
	_after_change(involved, keep + [merged])

## BORRAR (Alt): las regiones marcadas desaparecen de sus figuras.
func _commit_subtracted_regions() -> void:
	if _selected_region_ids.is_empty():
		return
	var cut := _selected_union()
	if PS.total_area(cut) < PS.MIN_AREA:
		return
	var removed: Array = []
	var added: Array = []
	var keep: Array = []
	var involved := _involved()
	for i in involved:
		var s = participant_shapes[i]
		var rest := PS.subtract(_shape_pieces(s), cut)
		var par: Node = s.get_parent()
		var idx: int = s.get_index()
		removed.append({"node": s, "parent": par, "index": idx})
		if PS.total_area(rest) >= PS.MIN_AREA:
			var np := _make_path(rest, par, s, String(s.name))
			added.append({"node": np, "parent": par, "index": idx})
			keep.append(np)
	_apply_change(tr("Constructor de formas · borrar"), removed, added)
	_after_change(involved, keep)

## Tras unir / borrar: los participantes son las figuras nuevas y las que no se
## tocaron; se recalculan las regiones para seguir construyendo.
func _after_change(involved: Array, new_shapes: Array) -> void:
	var next: Array[CanvasItem] = []
	for i in participant_shapes.size():
		if not involved.has(i) and is_instance_valid(participant_shapes[i]):
			next.append(participant_shapes[i])
	for n in new_shapes:
		next.append(n)
	participant_shapes = next
	_sort_by_draw_order()
	_select_shapes(participant_shapes)
	_sync_layers_system()
	_recalculate_regions()

func _sync_layers_system() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	var ls = tree.get_first_node_in_group("layers_system") if tree else null
	if ls == null and tree and tree.current_scene:
		ls = tree.current_scene.find_child("LayersSystem", true, false)
	if is_instance_valid(ls) and ls.has_method("sincronizar_arbol_completo"):
		ls.sincronizar_arbol_completo()

func _select_shapes(shapes: Array) -> void:
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if is_instance_valid(sm) and sm.has_method("set_selection"):
		sm.set_selection(shapes)

func _cancel() -> void:
	_atomic_regions.clear()
	_selected_region_ids.clear()
	_drag_trail.clear()
	_hovered_region_id = -1
	if is_instance_valid(canvas) and canvas.has_method("switch_tool"):
		canvas.switch_tool("move")
