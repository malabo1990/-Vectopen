# =============================================================================
# RUTA: res://script_gdscript/ui/quick_access/quick_access.gd
# ACCESO RÁPIDO (solo UI Smart): clic derecho en el lienzo → tarjeta junto al
# cursor con las acciones del CONTEXTO que hay bajo el ratón. Alt + clic
# derecho abre el panel flotante de siempre (tool_in_Mouse).
#
# Aquí: el DETECTOR DE CONTEXTO (qué hay bajo el ratón), las acciones de cada
# contexto y su ejecución. Las acciones reutilizan ContextMenuActions (el
# mismo catálogo que los menús Moderno y Pro); las propias van con «qa_».
# La interfaz está en quick_access_card.gd.
#
# Fase 1 (2026-12-13): página, fuera de la página, figura, texto, imagen,
# grupo, pincel y varios seleccionados. Fases siguientes: trazo frente a
# relleno, nodos/segmentos/tiradores, tiradores especiales, aprendizaje.
# =============================================================================
class_name QuickAccess
extends RefCounted

const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")
const _BlendRef = preload("res://script_gdscript/shapes/blend.gd")
const ICON_DIR := "res://icon/UI/menu/"

## Nombre corto (cabe en la tarjeta) e icono de cada acción.
const LABELS := {
	"copy": "Copiar", "cut": "Cortar", "paste": "Pegar", "duplicate": "Duplicar", "delete": "Eliminar",
	"bring_to_front": "Al frente", "send_backward": "Atrás", "send_to_back": "Al fondo",
	"flip_h": "Voltear H", "flip_v": "Voltear V", "rotate_cw": "Girar 90°",
	"group": "Agrupar", "ungroup": "Desagrupar", "to_bezier": "A Bézier",
	"invert_fill_stroke": "Invertir", "outline_stroke": "Contornear",
	"make_blend_3d": "3D falso", "make_blend": "Fusión", "expand_blend": "Expandir fusión",
	"text_to_curves": "A curvas", "align_text_left": "Texto izq.", "align_text_center": "Centrar texto",
	"align_text_right": "Texto der.", "universal_text_on_path": "En trazado",
	"make_mask": "Máscara", "release_mask": "Quitar máscara", "recolor": "Recolorear",
	"make_layout": "Contenedor", "release_layout": "Quitar contenedor",
	"align_left": "Alinear izq.", "align_center_h": "Centrar H", "align_right": "Alinear der.",
	"align_top": "Arriba", "align_middle": "Centrar V", "align_bottom": "Abajo",
	"dist_h": "Repartir H", "dist_v": "Repartir V", "boolean_union": "Unir",
	"make_symbol": "Símbolo", "undo": "Deshacer", "edit_shape": "Editar forma",
	"qa_stroke_solid": "Sólido", "qa_stroke_dashed": "Discontinuo", "qa_stroke_dotted": "Punteado",
	"qa_align_inside": "Interior", "qa_align_center": "Centrado", "qa_align_outside": "Exterior",
	"qa_corner_reset": "Esquinas rectas",
	"qa_node_sharp": "Esquina", "qa_node_smooth": "Suave", "qa_node_symmetric": "Simétrico",
	"qa_node_retract": "Retraer", "qa_node_delete": "Borrar nodo", "qa_node_split": "Cortar aquí",
	"qa_node_join": "Unir", "qa_seg_add": "Añadir nodo", "qa_seg_line": "Tramo recto",
	"qa_seg_curve": "Tramo curvo", "qa_seg_split": "Cortar aquí", "qa_handle_retract": "Quitar tirador",
	"qa_path_close": "Cerrar", "qa_path_open": "Abrir", "qa_nodes_all": "Todos los nodos",
	"qa_tool_move": "Terminar",
	"qa_select_all": "Seleccionar todo", "qa_fit": "Ver página", "qa_tool_rectangle": "Rectángulo",
	"qa_tool_ellipse": "Elipse", "qa_tool_text": "Texto", "qa_tool_brush": "Pincel",
	"qa_tool_pen": "Pluma",
}
const ICONS := {
	"qa_select_all": "res://icon/UI/frame-select.svg", "qa_fit": "res://icon/UI/zoom-in.svg",
	"qa_tool_rectangle": "res://icon/UI/square.svg", "qa_tool_ellipse": "res://icon/UI/pointer_circle.svg",
	"qa_tool_text": "res://icon/UI/text-square.svg", "qa_tool_brush": "res://icon/UI/draw.svg",
	"qa_tool_pen": "res://icon/UI/pen.svg", "undo": "res://icon/UI/menu/back_2d.svg",
	"boolean_union": "res://icon/UI/boolean_union.svg",
	"qa_node_sharp": "res://icon/UI/nodes/node_cusp.svg", "qa_node_smooth": "res://icon/UI/nodes/node_smooth.svg",
	"qa_node_symmetric": "res://icon/UI/nodes/node_symmetric.svg", "qa_node_retract": "res://icon/UI/nodes/node_retract.svg",
	"qa_handle_retract": "res://icon/UI/nodes/node_retract.svg", "qa_node_delete": "res://icon/UI/nodes/node_delete.svg",
	"qa_node_split": "res://icon/UI/nodes/node_split.svg", "qa_seg_split": "res://icon/UI/nodes/node_split.svg",
	"qa_node_join": "res://icon/UI/nodes/node_join.svg", "qa_seg_line": "res://icon/UI/nodes/node_join_line.svg",
	"qa_seg_curve": "res://icon/UI/stroke_curve.svg", "qa_seg_add": "res://icon/UI/pen.svg",
	"qa_path_close": "res://icon/UI/nodes/node_close.svg", "qa_path_open": "res://icon/UI/nodes/node_split.svg",
	"qa_nodes_all": "res://icon/UI/frame-select.svg",
}
## Título de cada contexto.
const TITLES := {
	"page": "Página", "outside": "Lienzo", "shape": "Figura", "text": "Texto", "image": "Imagen",
	"group": "Grupo", "blend": "Fusión 3D", "brush": "Trazo de pincel", "multi": "Varios objetos",
	"stroke": "Trazo", "corner": "Esquina",
	"node": "Nodo", "segment": "Tramo", "handle": "Tirador", "path": "Trazado",
}
## Acciones «qa_» que son un valor de propiedad: [prop, valor].
const PROP_ACTIONS := {
	"qa_stroke_solid": ["stroke_style", 0], "qa_stroke_dashed": ["stroke_style", 1],
	"qa_stroke_dotted": ["stroke_style", 2], "qa_align_center": ["stroke_align", 0],
	"qa_align_inside": ["stroke_align", 1], "qa_align_outside": ["stroke_align", 2],
	"qa_corner_reset": ["corner_radius", 0.0],
}
const CORNER_TOL_PX := 16.0   # distancia en pantalla para «estoy en la esquina»
const STROKE_TOL_PX := 7.0    # mínimo para «estoy en el borde»

# ══════════════════════════════ CONTEXTO ═════════════════════════════════════
## Qué hay bajo el ratón (posición GLOBAL del lienzo). Devuelve
## {kind, target, count, name}. Si el objeto bajo el ratón no estaba
## seleccionado, lo selecciona (como cualquier editor: el menú actúa sobre lo
## que se toca). Clic en una zona vacía deja la selección como está.
static func resolve(canvas: Node, gm: Vector2) -> Dictionary:
	var mt = CMA.move_tool(canvas)
	var sel: Array = CMA.selection(canvas)
	var hit: Node2D = mt._shape_at(gm) if mt and mt.has_method("_shape_at") else null
	var sm := canvas.get_node_or_null("/root/SelectionManager")
	# Varios seleccionados y el clic cae en uno de ellos (o dentro de su caja)
	if sel.size() > 1 and (sel.has(hit) or (hit == null and _sel_bounds(sel, mt).has_point(gm))):
		return {"kind": "multi", "target": null, "count": sel.size(), "name": ""}
	if hit:
		if not sel.has(hit) and sm and sm.has_method("select"):
			sm.select(hit)
		var kind := CMA.selected_kind(canvas)
		if _BlendRef.blend_of(hit) != null:
			kind = "blend"
		var out := {"kind": kind, "target": hit, "count": 1, "name": String(hit.name)}
		# Dentro de una figura: ¿esquina, borde (trazo) o relleno?
		if kind == "shape":
			var zoom: float = canvas.get_viewport().get_canvas_transform().get_scale().x if canvas.get_viewport() else 1.0
			var sub := part_at(hit, gm, maxf(zoom, 0.0001))
			if not sub.is_empty():
				out["kind"] = sub["kind"]
				if sub.has("corner"):
					out["corner"] = sub["corner"]
		return out
	var ab := _artboard_at(canvas, gm)
	if ab:
		return {"kind": "page", "target": ab, "count": 0, "name": String(ab.get("artboard_name") if "artboard_name" in ab else ab.name)}
	return {"kind": "outside", "target": null, "count": 0, "name": ""}

# ═════════════════════════ FASE 3: HERRAMIENTA DE NODOS ══════════════════════
## Herramienta de nodos activa (o null).
static func node_tool(host: Node) -> Object:
	var canvas := host.get_tree().get_first_node_in_group("_vectopen_canvas")
	var t = canvas.get_current_tool() if canvas and canvas.has_method("get_current_tool") else null
	if t and t.has_method("get_class_name") and t.get_class_name() == "NodeSelectionTool":
		return t
	return null

## Contexto con la herramienta de nodos: tirador, nodo, tramo o el trazado.
## Selecciona el nodo tocado (como un clic). {} si no hay trazado en edición.
static func resolve_nodes(nt: Object, gm: Vector2) -> Dictionary:
	var p: Path2D = nt.edit_path
	if not is_instance_valid(p) or not (p.curve is Curve2D):
		var hit: Path2D = nt._find_path_at_global(gm)
		if not is_instance_valid(hit):
			return {}
		nt.edit_path = hit
		nt.selected_nodes.clear()
		p = hit
		var sm := (nt as Node).get_node_or_null("/root/SelectionManager")
		if sm and sm.has_method("set_selection"):
			sm.set_selection([nt._sel_target()])
	var c: Curve2D = p.curve
	var lm := p.to_local(gm)
	var vp := (nt as Node).get_viewport()
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var tol: float = float(nt.CLICK_TOLERANCE) / maxf(zoom * p.global_scale.x, 0.0001)
	var base := {"target": p, "name": String(p.name), "count": 1}
	for i in c.point_count:
		var pos := c.get_point_position(i)
		for h in ["in", "out"]:
			var hv: Vector2 = c.get_point_in(i) if h == "in" else c.get_point_out(i)
			if hv != Vector2.ZERO and (i in nt.selected_nodes) and lm.distance_to(pos + hv) <= tol:
				return base.merged({"kind": "handle", "index": i, "handle": h})
	for i in c.point_count:
		if lm.distance_to(c.get_point_position(i)) <= tol:
			if not (i in nt.selected_nodes):
				nt.selected_nodes.assign([i])
			nt.canvas.queue_redraw()
			return base.merged({"kind": "node", "index": i, "count": nt.selected_nodes.size()})
	var seg: Dictionary = nt._closest_segment_hit(c, nt._is_closed(), lm, tol)
	if not seg.is_empty():
		return base.merged({"kind": "segment", "index": int(seg["index"]), "t": float(seg["t"])})
	return base.merged({"kind": "path"})

static func _node_actions(ctx: Dictionary, nt: Object) -> Array:
	var closed: bool = nt._is_closed()
	var c: Curve2D = nt.edit_path.curve
	match String(ctx["kind"]):
		"node":
			var ids := ["qa_node_sharp", "qa_node_smooth", "qa_node_symmetric", "qa_node_retract", "qa_node_delete"]
			var i := int(ctx["index"])
			if closed or (i > 0 and i < c.point_count - 1):
				ids.append("qa_node_split")
			if nt.join_kind() != "":
				ids.append("qa_node_join")
			return ids
		"segment":
			return ["qa_seg_add", "qa_seg_line", "qa_seg_curve", "qa_seg_split"]
		"handle":
			return ["qa_handle_retract", "qa_node_symmetric", "qa_node_smooth", "qa_node_sharp"]
		"path":
			return ["qa_path_open" if closed else "qa_path_close", "qa_nodes_all", "qa_tool_move"]
	return []

## Operaciones de nodos de la tarjeta (todas con un paso de deshacer).
static func _run_node(id: String, ctx: Dictionary, nt: Object) -> void:
	var c: Curve2D = nt.edit_path.curve
	var i := int(ctx.get("index", -1))
	match id:
		"qa_node_sharp", "qa_node_smooth", "qa_node_symmetric", "qa_node_retract":
			nt.set_selected_nodes_mode(id.trim_prefix("qa_node_"))
		"qa_node_delete":
			nt.delete_selected_nodes(true)
		"qa_node_split":
			nt.selected_nodes.assign([i])
			nt.split_curve_at_selected()
		"qa_node_join":
			nt.join_selected("merge")
		"qa_nodes_all":
			var all: Array[int] = []
			for k in c.point_count:
				all.append(k)
			nt.selected_nodes = all
			nt.canvas.queue_redraw()
		"qa_path_close", "qa_path_open":
			nt.join_or_close_path()
		"qa_seg_split":
			nt.selected_nodes.clear()
			nt.hovered_segment_idx = i
			nt.hovered_segment_point = nt._bez(nt._seg_ctrl(c, i), float(ctx["t"]))
			nt.split_curve_at_selected()
		"qa_seg_add", "qa_seg_line", "qa_seg_curve", "qa_handle_retract":
			nt._save_snapshot()
			nt._tx_begin()
			var j := (i + 1) % c.point_count
			var act := ""
			match id:
				"qa_seg_add":
					var k: int = nt._insert_node_at(c, i, float(ctx["t"]))
					nt.selected_nodes.assign([k])
					act = "Añadir nodo"
				"qa_seg_line":
					c.set_point_out(i, Vector2.ZERO)
					c.set_point_in(j, Vector2.ZERO)
					act = "Tramo recto"
				"qa_seg_curve":
					var d := c.get_point_position(j) - c.get_point_position(i)
					var nrm := d.orthogonal() * 0.15
					if c.get_point_out(i) == Vector2.ZERO:
						c.set_point_out(i, d / 3.0 + nrm)
					if c.get_point_in(j) == Vector2.ZERO:
						c.set_point_in(j, -d / 3.0 + nrm)
					act = "Tramo curvo"
				"qa_handle_retract":
					if String(ctx["handle"]) == "in":
						c.set_point_in(i, Vector2.ZERO)
					else:
						c.set_point_out(i, Vector2.ZERO)
					act = "Quitar tirador"
			nt._tx_commit(act)
			nt._sync()
	if is_instance_valid(nt.canvas):
		nt.canvas.queue_redraw()

## Parte de la figura bajo el ratón: {"kind": "corner", "corner": "tl"|…|""}
## si está junto a una esquina (figuras con radio de esquina), {"kind":
## "stroke"} si está sobre el borde, o {} (relleno).
static func part_at(n: Node2D, gm: Vector2, zoom: float) -> Dictionary:
	var rr: Array = _BlendRef.rings(n)
	if rr.is_empty():
		return {}
	var to_g: Transform2D = n.get_global_transform() * n.transform.affine_inverse()
	# Esquinas
	if "corner_radius" in n:
		var corners := {}
		if n is VectorRectangle:
			var hs: Vector2 = (n as VectorRectangle).size * 0.5
			var gx := n.get_global_transform()
			corners = {"tl": gx * Vector2(-hs.x, -hs.y), "tr": gx * Vector2(hs.x, -hs.y),
				"br": gx * hs, "bl": gx * Vector2(-hs.x, hs.y)}
		else:
			var ring: PackedVector2Array = rr[0]
			var m := ring.size()
			for i in m:
				var a: Vector2 = ring[(i - 1 + m) % m]
				var b: Vector2 = ring[i]
				var c: Vector2 = ring[(i + 1) % m]
				if (b - a).length() < 0.001 or (c - b).length() < 0.001:
					continue
				if absf((b - a).angle_to(c - b)) > deg_to_rad(25.0):
					corners["v%d" % i] = to_g * b
		var best := ""
		var best_d := CORNER_TOL_PX / zoom
		for k in corners:
			var d: float = (corners[k] as Vector2).distance_to(gm)
			if d < best_d:
				best_d = d
				best = k
		if best != "":
			return {"kind": "corner", "corner": best if not best.begins_with("v") else ""}
	# Borde
	if "stroke_width" in n:
		var sx := n.get_global_transform().get_scale()
		var half := float(n.get("stroke_width")) * 0.5 * (absf(sx.x) + absf(sx.y)) * 0.5
		var tol := maxf(half + 3.0 / zoom, STROKE_TOL_PX / zoom)
		for ring in rr:
			var pts: PackedVector2Array = ring
			for i in pts.size():
				var a: Vector2 = to_g * pts[i]
				var b: Vector2 = to_g * pts[(i + 1) % pts.size()]
				if Geometry2D.get_closest_point_to_segment(gm, a, b).distance_to(gm) <= tol:
					return {"kind": "stroke"}
	return {}

static func _sel_bounds(sel: Array, mt = null) -> Rect2:
	var r := Rect2()
	var first := true
	for n in sel:
		if not (n is Node2D):
			continue
		var b := global_rect(n, mt)
		if b.size == Vector2.ZERO:
			continue
		r = b if first else r.merge(b)
		first = false
	return r

## Caja global de un objeto (la misma que usa la herramienta de mover).
static func global_rect(n: Node2D, mt = null) -> Rect2:
	if mt and mt.has_method("_global_rect"):
		return mt._global_rect(n)
	if n.has_method("get_global_rect"):
		return n.get_global_rect()
	return Rect2(n.global_position, Vector2.ZERO)

static func _artboard_at(canvas: Node, gm: Vector2) -> Node2D:
	var mgr := ArtboardManager.find(canvas.get_tree())
	if mgr == null:
		return null
	for ab in mgr.all_artboards():
		if not is_instance_valid(ab):
			continue
		var sz: Vector2 = ab.get("artboard_size") if "artboard_size" in ab else Vector2.ZERO
		var r := (ab as Node2D).get_global_transform() * Rect2(Vector2.ZERO, sz)
		if r.has_point(gm):
			return ab
	return null

# ══════════════════════════════ ACCIONES ═════════════════════════════════════
## Acciones (ids) del contexto, en orden de importancia; solo las que se
## pueden usar ahora mismo.
static func actions_for(ctx: Dictionary, host: Node) -> Array:
	var ids: Array = []
	if String(ctx.get("kind", "")) in ["node", "segment", "handle", "path"]:
		var nt := node_tool(host)
		return _node_actions(ctx, nt) if nt and is_instance_valid(nt.edit_path) else []
	match String(ctx.get("kind", "")):
		"page":
			ids = ["paste", "qa_select_all", "qa_tool_rectangle", "qa_tool_ellipse", "qa_tool_text", "qa_tool_brush", "qa_tool_pen", "qa_fit"]
		"outside":
			ids = ["paste", "qa_select_all", "qa_fit", "undo"]
		"shape":
			ids = ["duplicate", "delete", "to_bezier", "invert_fill_stroke", "flip_h", "rotate_cw", "bring_to_front", "send_backward"]
			if CMA.can_make_blend_3d(host):
				ids.append("make_blend_3d")
			if CMA.can_outline_stroke(host):
				ids.append("outline_stroke")
		"text":
			ids = ["align_text_left", "align_text_center", "align_text_right", "text_to_curves", "duplicate", "delete", "make_blend_3d", "universal_text_on_path"]
		"image":
			ids = ["duplicate", "delete", "flip_h", "flip_v", "rotate_cw", "bring_to_front", "send_backward", "copy"]
		"group":
			ids = ["ungroup", "duplicate", "delete", "flip_h", "flip_v", "recolor", "bring_to_front", "send_backward"]
			if CMA.is_layout_selected(host):
				ids.append("release_layout")
			elif CMA.can_make_layout(host):
				ids.append("make_layout")
		"blend":
			ids = ["duplicate", "delete", "expand_blend", "flip_h", "bring_to_front", "send_backward", "copy"]
		"stroke":
			ids = ["qa_stroke_solid", "qa_stroke_dashed", "qa_stroke_dotted", "outline_stroke",
				"qa_align_inside", "qa_align_center", "qa_align_outside", "invert_fill_stroke"]
		"corner":
			ids = ["qa_corner_reset", "edit_shape", "to_bezier", "duplicate", "delete"]
		"brush":
			ids = ["duplicate", "delete", "text_to_curves", "flip_h", "flip_v", "bring_to_front", "send_backward", "universal_text_on_path"]
		"multi":
			ids = ["align_left", "align_center_h", "align_right", "align_top", "align_middle", "align_bottom", "dist_h", "dist_v", "group", "boolean_union"]
			if not CMA.blend_parts(host).is_empty():
				ids.append("make_blend")
			ids.append_array(["duplicate", "delete"])
	return ids.filter(func(id): return String(id).begins_with("qa_") or CMA.is_enabled(String(id), host))

## Fila de valores rápidos del contexto: "fill" (colores), "opacity",
## "font_size", "stroke" (color de pincel) o "".
static func values_for(ctx: Dictionary) -> Array:
	match String(ctx.get("kind", "")):
		"shape":
			return ["fill", "opacity"]
		"text":
			return ["font_size", "fill"]
		"image", "group", "blend":
			return ["opacity"]
		"brush":
			return ["stroke_width", "stroke"]
		"stroke":
			return ["stroke_width", "stroke"]
		"corner":
			return ["corner_radius", "corner_this"] if ctx.has("corner") and String(ctx["corner"]) != "" else ["corner_radius"]
	return []

static func label(id: String) -> String:
	return String(LABELS.get(id, id.capitalize()))

static func icon_path(id: String) -> String:
	if ICONS.has(id):
		return ICONS[id]
	var p: String = ICON_DIR + id + ".svg"
	return p if ResourceLoader.exists(p) else ""

## Ejecuta la acción `id` del contexto `ctx`.
static func run(id: String, ctx: Dictionary, host: Node) -> void:
	var canvas := host.get_tree().get_first_node_in_group("_vectopen_canvas")
	if PROP_ACTIONS.has(id):
		apply_value(String(PROP_ACTIONS[id][0]), PROP_ACTIONS[id][1], host)
		return
	if id.begins_with("qa_node_") or id.begins_with("qa_seg_") or id.begins_with("qa_handle_") or id.begins_with("qa_path_") or id == "qa_nodes_all":
		var nt := node_tool(host)
		if nt and is_instance_valid(nt.edit_path):
			_run_node(id, ctx, nt)
		return
	match id:
		"qa_select_all":
			var mt = CMA.move_tool(host)
			if mt and mt.has_method("select_all"):
				mt.select_all()
		"qa_fit":
			var ab = ctx.get("target")
			if not (ab is Node2D):
				var mgr := ArtboardManager.find(host.get_tree())
				ab = mgr.get_active_artboard() if mgr else null
			if canvas and is_instance_valid(ab) and canvas.has_method("frame_artboard"):
				canvas.frame_artboard(ab)
		"qa_tool_rectangle", "qa_tool_ellipse", "qa_tool_text", "qa_tool_brush", "qa_tool_pen", "qa_tool_move":
			if canvas and canvas.has_method("switch_tool"):
				canvas.switch_tool(id.trim_prefix("qa_tool_"))
		_:
			CMA.execute(id, host)

## Valor rápido: propiedad del inspector sobre la selección (un paso de
## deshacer, como cambiarlo en el inspector).
static func apply_value(prop: String, value, host: Node) -> void:
	var ic := host.get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply(prop, value)

## Colores para la fila rápida: recientes y, si faltan, los del documento.
static func swatches(host: Node, n := 8) -> Array:
	var out: Array = []
	var cc := host.get_node_or_null("/root/ColorCore")
	if cc:
		for c in cc.recents:
			if out.size() < n and not out.any(func(o): return (o as Color).is_equal_approx(c)):
				out.append(c)
		if out.size() < n and cc.has_method("get_document_palette"):
			for c in cc.get_document_palette():
				if out.size() < n and not out.any(func(o): return (o as Color).is_equal_approx(c)):
					out.append(c)
	for c in [Color.BLACK, Color.WHITE, Color("#e5484d"), Color("#f5a524"), Color("#30a46c"), Color("#3e63dd"), Color("#8e4ec6"), Color("#ffffff00")]:
		if out.size() < n and not out.any(func(o): return (o as Color).is_equal_approx(c)):
			out.append(c)
	return out
