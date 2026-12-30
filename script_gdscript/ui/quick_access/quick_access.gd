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
const _RepeatRef = preload("res://script_gdscript/shapes/repeat.gd")
const _ArtRef = preload("res://script_gdscript/shapes/art_object.gd")
const _AttachedText = preload("res://script_gdscript/text/attached_text_editor.gd")
const ICON_DIR := "res://icon/UI/menu/"

## Nombre corto (cabe en la tarjeta) e icono de cada acción. Son CLAVES de
## translations/vectopen.csv: un paréntesis como «(capa)» distingue dos sentidos
## de la misma palabra («Exterior» era «Outdoor» en inglés) y no se ve: la
## columna «es» trae el texto corto.
const LABELS := {
	"copy": "Copiar", "cut": "Cortar", "paste": "Pegar", "duplicate": "Duplicar", "delete": "Eliminar",
	"bring_to_front": "Al frente", "send_backward": "Atrás (capa)", "send_to_back": "Al fondo",
	"flip_h": "Voltear H", "flip_v": "Voltear V", "rotate_cw": "Girar 90°",
	"group": "Agrupar", "ungroup": "Desagrupar", "to_bezier": "A Bézier",
	"invert_fill_stroke": "Invertir (relleno y trazo)", "outline_stroke": "Contornear",
	"make_blend_3d": "3D falso", "make_blend": "Fusión", "expand_blend": "Expandir fusión", "release_blend": "Quitar fusión",
	"offset_path": "Desplazar trazado…", "trim_paths": "Recortar trazados", "smart_fill": "Relleno inteligente", "smooth_options": "Suavizar trazado…",
	"make_repeat": "Repetir", "expand_repeat": "Expandir repetición", "release_repeat": "Quitar repetición",
	"art_panel": "Arte procedural…", "art_random": "Otra semilla al azar", "expand_art": "Convertir en trazados", "art_to_image": "Convertir en imagen",
	"text_to_curves": "A curvas", "align_text_left": "Texto izq.", "align_text_center": "Centrar texto",
	"align_text_right": "Texto der.", "universal_text_on_path": "Texto en trazado", "text_on_path": "Texto en trazado",
	"text_in_shape": "Texto dentro de la forma", "edit_attached_text": "Editar texto  ·  doble clic",
	"release_text_on_path": "Separar texto del trazado", "release_text_in_shape": "Quitar texto de la forma",
	"release_universal_text_on_path": "Quitar texto del trazado",
	"make_mask": "Máscara", "release_mask": "Quitar máscara", "recolor": "Recolorear",
	"make_layout": "Contenedor", "release_layout": "Quitar contenedor",
	"align_left": "Alinear izq.", "align_center_h": "Centrar H", "align_right": "Alinear der.",
	"align_top": "Arriba", "align_middle": "Centrar V", "align_bottom": "Abajo",
	"dist_h": "Repartir H", "dist_v": "Repartir V", "boolean_union": "Unir", "boolean_subtract": "Restar", "boolean_intersect": "Intersecar", "boolean_exclude": "Excluir",
	"boolean_flatten": "Aplanar", "boolean_release": "Separar booleano",
	"toggle_rulers": "Mostrar u ocultar reglas  ·  Ctrl+R", "toggle_guides": "Mostrar u ocultar guías", "clear_guides": "Limpiar guías",
	"ruler_settings": "Configurar reglas…",
	"make_symbol": "Símbolo", "undo": "Deshacer", "edit_shape": "Editar forma",
	"qa_stroke_solid": "Sólido", "qa_stroke_dashed": "Discontinuo", "qa_stroke_dotted": "Punteado",
	"qa_align_inside": "Interior (trazo)", "qa_align_center": "Centrado", "qa_align_outside": "Exterior (trazo)",
	"qa_corner_reset": "Esquinas rectas",
	"qa_node_sharp": "Esquina", "qa_node_smooth": "Suave (nodo)", "qa_node_symmetric": "Simétrico",
	"qa_node_retract": "Retraer", "qa_node_delete": "Borrar nodo", "qa_node_split": "Cortar aquí",
	"qa_node_join": "Unir", "qa_seg_add": "Añadir nodo", "qa_seg_line": "Tramo recto",
	"qa_seg_curve": "Tramo curvo", "qa_seg_split": "Cortar aquí", "qa_handle_retract": "Quitar tirador",
	"qa_path_close": "Cerrar", "qa_path_open": "Abrir", "qa_nodes_all": "Todos los nodos",
	"qa_tool_move": "Terminar",
	"qa_select_all": "Seleccionar todo", "qa_fit": "Ver página", "qa_tool_rectangle": "Rectángulo",
	"qa_tool_ellipse": "Elipse", "qa_tool_text": "Texto", "qa_tool_brush": "Pincel",
	"qa_tool_pen": "Bézier (pluma de nodos)", "qa_tool_star": "Estrella", "qa_tool_pentagon": "Polígono",
	"qa_brush_pencil": "Lápiz", "qa_brush_pen": "Pluma (tinta)", "qa_brush_marker": "Marcador",
	"qa_brush_airbrush": "Aerógrafo", "qa_brush_calligraphy": "Caligráfico", "qa_brush_eraser": "Goma",
	"qa_stroke_double": "Doble", "qa_text_italic": "Cursiva", "redo": "Rehacer",
	"qa_panel_typography": "Panel Tipografía", "qa_panel_stroke": "Panel Trazos",
	"qa_panel_align": "Panel Alinear", "qa_panel_transform": "Panel Disposición", "qa_panel_fill": "Panel Color y relleno",
	"qa_corner_round": "Esquina redonda", "qa_corner_inverted": "Redondeado inverso", "qa_corner_chamfer": "Chaflán",
	"qa_corner_notch": "Muesca", "qa_corner_zigzag": "Zigzag", "qa_corner_sawtooth": "Dientes de sierra",
	"toggle_lock": "Bloquear", "toggle_visibility": "Ocultar", "rotate_ccw": "Girar −90°", "bring_forward": "Adelante (capa)",
}
const ICONS := {
	"release_blend": "res://icon/UI/menu/release_layout.svg", "release_repeat": "res://icon/UI/menu/release_layout.svg", "expand_repeat": "res://icon/UI/menu/expand_blend.svg",
	"art_panel": "res://icon/UI/pattern.svg", "art_random": "res://icon/UI/menu/art_random.svg", "expand_art": "res://icon/UI/menu/expand_blend.svg", "art_to_image": "res://icon/UI/media-image.svg",
	"qa_select_all": "res://icon/UI/frame-select.svg", "qa_fit": "res://icon/UI/zoom-in.svg",
	"qa_tool_rectangle": "res://icon/UI/square.svg", "qa_tool_ellipse": "res://icon/UI/quick/ellipse.svg",
	"edit_attached_text": "res://icon/UI/text-square.svg", "qa_tool_text": "res://icon/UI/text-square.svg", "qa_tool_brush": "res://icon/UI/draw.svg",
	"qa_tool_pen": "res://icon/UI/design_nodoblack.svg", "undo": "res://icon/UI/quick/undo.svg",
	"redo": "res://icon/UI/quick/redo.svg", "qa_tool_star": "res://icon/UI/quick/star.svg",
	"qa_tool_pentagon": "res://icon/UI/quick/polygon.svg",
	# Iconos de pincel: Lucide (ISC, icon/UI/quick/LICENSE-lucide.txt)
	"qa_brush_pencil": "res://icon/UI/quick/brush_pencil.svg", "qa_brush_pen": "res://icon/UI/quick/brush_pen.svg",
	"qa_brush_marker": "res://icon/UI/quick/brush_marker.svg", "qa_brush_airbrush": "res://icon/UI/quick/brush_airbrush.svg",
	"qa_brush_calligraphy": "res://icon/UI/quick/brush_calligraphy.svg", "qa_brush_eraser": "res://icon/UI/quick/brush_eraser.svg",
	"qa_stroke_double": "res://icon/UI/quick/stroke_double.svg",
	"qa_panel_typography": "res://icon/UI/txt_size.svg", "qa_panel_stroke": "res://icon/UI/stroke-width-tool.svg", "qa_text_italic": "res://icon/UI/txt_italic.svg",
	"boolean_union": "res://icon/UI/boolean_union.svg", "boolean_subtract": "res://icon/UI/boolean_subtract.svg",
	"boolean_intersect": "res://icon/UI/boolean_intersect.svg", "boolean_exclude": "res://icon/UI/boolean_exclude.svg",
	"boolean_flatten": "res://icon/UI/boolean_flatten.svg", "boolean_release": "res://icon/UI/boolean_release.svg",
	"toggle_rulers": "res://icon/UI/ruler-combine.svg", "toggle_guides": "res://icon/UI/eye.svg",
	"clear_guides": "res://icon/UI/eraser.svg", "ruler_settings": "res://icon/UI/settings.svg",
	"qa_node_sharp": "res://icon/UI/nodes/node_cusp.svg", "qa_node_smooth": "res://icon/UI/nodes/node_smooth.svg",
	"qa_node_symmetric": "res://icon/UI/nodes/node_symmetric.svg", "qa_node_retract": "res://icon/UI/nodes/node_retract.svg",
	"qa_handle_retract": "res://icon/UI/nodes/node_retract.svg", "qa_node_delete": "res://icon/UI/nodes/node_delete.svg",
	"qa_node_split": "res://icon/UI/nodes/node_split.svg", "qa_seg_split": "res://icon/UI/nodes/node_split.svg",
	"qa_node_join": "res://icon/UI/nodes/node_join.svg", "qa_seg_line": "res://icon/UI/nodes/node_join_line.svg",
	"qa_seg_curve": "res://icon/UI/stroke_curve.svg", "qa_seg_add": "res://icon/UI/pen.svg",
	"qa_path_close": "res://icon/UI/nodes/node_close.svg", "qa_path_open": "res://icon/UI/nodes/node_split.svg",
	"qa_nodes_all": "res://icon/UI/frame-select.svg",
	"qa_stroke_solid": "res://icon/UI/style_solid.svg", "qa_stroke_dashed": "res://icon/UI/style_dashed.svg",
	"qa_stroke_dotted": "res://icon/UI/style_dotted.svg", "qa_align_inside": "res://icon/UI/line_interior.svg",
	"qa_align_center": "res://icon/UI/line_medio.svg", "qa_align_outside": "res://icon/UI/line_exterior.svg",
	"qa_corner_reset": "res://icon/UI/cap_square.svg", "qa_tool_move": "res://icon/UI/pointer_square.svg",
	"qa_panel_align": "res://icon/UI/align_grid_center_all.svg", "qa_panel_transform": "res://icon/UI/settings.svg",
	"qa_panel_fill": "res://icon/UI/palette.svg",
}
## Tipos de esquina del rectángulo (VectorRectangle.CORNER_STYLES): un botón
## con el DIBUJO de cada uno (como el panel de esquinas).
const CORNER_STYLE_IDS := ["qa_corner_round", "qa_corner_inverted", "qa_corner_chamfer", "qa_corner_notch", "qa_corner_zigzag", "qa_corner_sawtooth"]
static var _corner_icons := {}

## Icono dibujado (no de archivo) de una acción; null si usa icon_path().
static func icon_texture(id: String) -> Texture2D:
	if not id in CORNER_STYLE_IDS:
		return null
	if not _corner_icons.has(id):
		var PP = load("res://script_gdscript/ui/panel_polygon.gd")
		# en BLANCO (conserva el alfa): la tarjeta lo tiñe con el color del
		# texto del tema, como los demás iconos (claro y oscuro)
		var img: Image = (PP._corner_icon(id.trim_prefix("qa_corner_")) as Texture2D).get_image()
		img.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				img.set_pixel(x, y, Color(1, 1, 1, c.a))
		_corner_icons[id] = ImageTexture.create_from_image(img)
	return _corner_icons[id]
## Título de cada contexto.
const TITLES := {
	"page": "Página", "outside": "Lienzo", "shape": "Figura", "text": "Texto", "image": "Imagen",
	"group": "Grupo", "repeat": "Repetición", "art": "Arte procedural", "blend": "Fusión 3D", "brush": "Trazo de pincel", "path_text": "Texto en trazado", "multi": "Varios objetos",
	"stroke": "Trazo", "corner": "Esquina",
	"node": "Nodo", "segment": "Tramo", "handle": "Tirador", "path": "Trazado",
}
## Tipos de pincel (estilos de la herramienta Pincel): elegir uno cambia a
## esa herramienta con ese estilo, listo para dibujar.
const BRUSH_ACTIONS := ["qa_brush_pencil", "qa_brush_pen", "qa_brush_marker", "qa_brush_calligraphy", "qa_brush_airbrush", "qa_brush_eraser"]
## Acciones «qa_» que son un valor de propiedad: [prop, valor].
const PROP_ACTIONS := {
	"qa_stroke_solid": ["stroke_style", 0], "qa_stroke_dashed": ["stroke_style", 1],
	"qa_stroke_dotted": ["stroke_style", 2], "qa_stroke_double": ["stroke_style", 4], "qa_align_center": ["stroke_align", 0],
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
	if mt == null:
		# Otra herramienta (Bézier, pincel…): el objeto SELECCIONADO bajo el
		# ratón (p.ej. el trazo recién dibujado); antes salía siempre «Página».
		hit = _selected_under(sel, gm)
		if hit == null and sel.is_empty() and "selection_before_tool_change" in canvas:
			hit = _selected_under(canvas.selection_before_tool_change, gm)
	var sm := canvas.get_node_or_null("/root/SelectionManager")
	# Varios seleccionados y el clic cae en uno de ellos (o dentro de su caja)
	if sel.size() > 1 and (sel.has(hit) or (hit == null and _sel_bounds(sel, mt).has_point(gm))):
		return {"kind": "multi", "target": null, "count": sel.size(), "name": ""}
	if hit:
		if not sel.has(hit) and sm and sm.has_method("select"):
			sm.select(hit)
			var page := _artboard_at(canvas, gm)   # como el clic normal: la página se suelta
			if page and page.get("is_selected") == true:
				page.is_selected = false
		var kind := CMA.selected_kind(canvas)
		if _BlendRef.blend_of(hit) != null:
			kind = "blend"
		elif _RepeatRef.is_repeat(hit):
			kind = "repeat"
		elif _ArtRef.is_art(hit):
			kind = "art"
		elif _AttachedText.kind_of(hit) == "linked":
			kind = "path_text"
		var out := {"kind": kind, "target": hit, "count": 1, "name": String(hit.name).replace(" (en trazado)", "") if kind == "path_text" else String(hit.name)}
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
	if nt.has_method("_drop_stale_path"):
		nt._drop_stale_path()
	var pv = nt.edit_path
	var p: Path2D = pv if is_instance_valid(pv) else null
	if p == null or not (p.curve is Curve2D):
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

static func _selected_under(sel: Array, gm: Vector2) -> Node2D:
	for i in range(sel.size() - 1, -1, -1):
		var n = sel[i]
		if not (n is Node2D) or not is_instance_valid(n):
			continue
		var r := _outline_rect(n)
		if r.grow(6.0).has_point(gm):
			return n
	return null

## Caja global por el contorno real (sirve para cualquier objeto).
static func _outline_rect(n: Node2D) -> Rect2:
	var to_g: Transform2D = n.get_global_transform() * n.transform.affine_inverse()
	var r := Rect2()
	var first := true
	for ring in _BlendRef.rings(n):
		for pt in (ring as PackedVector2Array):
			var g: Vector2 = to_g * pt
			if first:
				r = Rect2(g, Vector2.ZERO)
				first = false
			else:
				r = r.expand(g)
	if first and n.has_method("get_global_rect"):
		return n.get_global_rect()
	return r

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
	# Orden = filas de la tarjeta (action_groups): editar · alinear · crear ·
	# pinceles · estilo · disposición · convertir · paneles (2026-12-21:
	# 8 iconos por fila, más acciones y cada panel en su sitio).
	match String(ctx.get("kind", "")):
		"page":
			ids = ["paste", "qa_select_all", "qa_fit", "qa_tool_rectangle", "qa_tool_ellipse", "qa_tool_pentagon",
				"qa_tool_star", "qa_tool_text", "qa_tool_pen"] + BRUSH_ACTIONS + RULER_ACTIONS
		"outside":
			ids = ["paste", "qa_select_all", "qa_fit"] + RULER_ACTIONS
		"shape":
			ids = ["duplicate", "copy", "cut", "delete", "toggle_lock",
				"flip_h", "flip_v", "rotate_cw", "bring_to_front", "bring_forward", "send_backward", "send_to_back",
				"to_bezier", "invert_fill_stroke"]
			if CMA.can_outline_stroke(host):
				ids.append("outline_stroke")
			if CMA.can_make_blend_3d(host):
				ids.append("make_blend_3d")
			ids += ["make_symbol", "qa_panel_stroke", "qa_panel_transform", "qa_panel_align"]
		"text":
			ids = ["align_text_left", "align_text_center", "align_text_right",
				"duplicate", "copy", "cut", "delete", "toggle_lock",
				"flip_h", "rotate_cw", "bring_to_front", "send_backward", "send_to_back",
				"text_to_curves", "make_blend_3d",
				"qa_panel_transform", "qa_panel_align"]
		"image":
			ids = ["duplicate", "copy", "cut", "delete", "toggle_lock",
				"flip_h", "flip_v", "rotate_cw", "rotate_ccw", "bring_to_front", "send_backward", "send_to_back",
				"qa_panel_transform", "qa_panel_align"]
		"group":
			ids = ["duplicate", "copy", "cut", "delete", "toggle_lock",
				"ungroup", "flip_h", "flip_v", "rotate_cw", "bring_to_front", "send_backward", "send_to_back", "recolor"]
			if CMA.is_layout_selected(host):
				ids.append("release_layout")
			elif CMA.can_make_layout(host):
				ids.append("make_layout")
			ids += ["qa_panel_transform", "qa_panel_align"]
		"blend":
			ids = ["duplicate", "copy", "delete", "flip_h", "bring_to_front", "send_backward", "release_blend", "expand_blend"]
		"repeat":
			ids = ["duplicate", "copy", "delete", "flip_h", "bring_to_front", "send_backward", "release_repeat", "expand_repeat"]
		"art":
			ids = ["art_random", "art_panel", "expand_art", "art_to_image", "duplicate", "copy", "delete", "toggle_lock", "bring_to_front", "send_backward", "send_to_back"]
		"stroke":
			ids = ["qa_stroke_solid", "qa_stroke_dashed", "qa_stroke_dotted", "qa_stroke_double",
				"qa_align_inside", "qa_align_center", "qa_align_outside", "outline_stroke", "invert_fill_stroke", "qa_panel_stroke"]
		"corner":
			ids = []
			if ctx.get("target") is VectorRectangle:
				ids += CORNER_STYLE_IDS
			ids += ["qa_corner_reset", "edit_shape", "to_bezier", "duplicate", "delete", "qa_panel_transform"]
		"brush":
			ids = ["duplicate", "copy", "delete", "flip_h", "bring_to_front", "send_backward",
				"text_to_curves", "universal_text_on_path", "qa_panel_stroke"]
		"path_text":
			ids = ["edit_attached_text", "release_text_on_path", "duplicate", "copy", "delete",
				"bring_to_front", "send_backward", "text_to_curves", "qa_panel_typography"]
			if CMA.can_make_blend_3d(host):
				ids.append("make_blend_3d")
		"multi":
			ids = ["align_left", "align_center_h", "align_right", "align_top", "align_middle", "align_bottom", "dist_h", "dist_v",
				"duplicate", "copy", "cut", "delete", "toggle_lock",
				"group", "bring_to_front", "send_to_back",
				"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude", "make_mask"]
			if not CMA.blend_parts(host).is_empty():
				ids.append("make_blend")
			# un texto con un Bézier, un pincel o una figura
			if not CMA.text_on_path_pair(host).is_empty():
				ids.append("text_on_path")
			if not CMA.text_in_shape_pair(host).is_empty():
				ids.append("text_in_shape")
	if String(ctx.get("kind", "")) in ["shape", "text", "image", "group", "brush", "multi"] and not CMA.repeat_parts(host).is_empty():
		ids.append("make_repeat")
	if String(ctx.get("kind", "")) in ["shape", "brush", "stroke", "multi"]:
		ids += ["offset_path", "trim_paths", "smart_fill"]
		if CMA.can_smooth(host):
			ids.append("smooth_options")
	# Una figura booleana sola: aplanar o volver a sus piezas
	var bc := host.get_node_or_null("/root/BooleanCore")
	if bc and is_instance_valid(ctx.get("target")) and bc.is_boolean(ctx["target"]):
		ids += ["boolean_flatten", "boolean_release"]
	# Figura o trazo con texto encima o dentro: editarlo o quitarlo
	var ak := _AttachedText.kind_of(ctx.get("target"))
	if ak in ["path", "area"]:
		ids.erase("universal_text_on_path")
		ids += ["edit_attached_text", "release_text_in_shape" if ak == "area" else "release_universal_text_on_path"]
	elif _AttachedText.linked_to(ctx.get("target")) != null:   # su guía
		ids.erase("universal_text_on_path")
		ids += ["edit_attached_text", "release_text_on_path"]
	elif String(ctx.get("kind", "")) in ["shape", "stroke"]:
		ids.append("universal_text_on_path")
	if "clear_guides" in ids and not CMA.has_guides(host):
		ids.erase("clear_guides")
	return ids.filter(func(id): return String(id).begins_with("qa_") or CMA.is_enabled(String(id), host))

## Nada que ya esté en la propia tarjeta (2026-12-22, petición del usuario):
## ni el panel de color si hay fila de color, ni el de tipografía si va dentro.
const RULER_ACTIONS := ["toggle_rulers", "toggle_guides", "clear_guides", "ruler_settings"]
const _TEXT_IDS := ["text_on_path", "universal_text_on_path", "text_in_shape", "edit_attached_text", "release_text_on_path",
	"release_text_in_shape", "release_universal_text_on_path"]
const _COMBINE_IDS := ["boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude",
	"boolean_flatten", "boolean_release", "make_blend", "make_mask"]
## Rótulo de cada fila de la tarjeta.
const GROUP_TITLES := {"edit": "Editar", "align": "Alinear", "create": "Crear", "brush": "Pincel", "style": "Estilo",
	"arrange": "Ordenar", "combine": "Combinar", "text": "Texto", "rulers": "Reglas", "more": "Más", "nodes": "Nodos", "path": "Trazado"}
const _PATH_IDS := ["to_bezier", "outline_stroke", "offset_path", "trim_paths", "smooth_options", "smart_fill"]

const _EDIT_IDS := ["copy", "cut", "paste", "duplicate", "delete", "qa_select_all", "qa_fit", "toggle_lock", "toggle_visibility"]
const _ARRANGE_IDS := ["flip_h", "flip_v", "rotate_cw", "rotate_ccw", "bring_to_front", "bring_forward",
	"send_backward", "send_to_back", "group", "ungroup"]

## Fila de la tarjeta a la que va cada acción.
static func group_of(s: String) -> String:
	if s in _EDIT_IDS:
		return "edit"
	if s in RULER_ACTIONS:
		return "rulers"
	if s in _TEXT_IDS:
		return "text"
	if s in _COMBINE_IDS:
		return "combine"
	if s in _PATH_IDS:
		return "path"
	if s.begins_with("qa_node") or s.begins_with("qa_seg_") or s.begins_with("qa_handle_") or s.begins_with("qa_path_") or s == "qa_tool_move":
		return "nodes"
	if (s.begins_with("align_") and not s.begins_with("align_text_")) or s.begins_with("dist_"):
		return "align"
	if s.begins_with("qa_tool_"):
		return "create"
	if s in BRUSH_ACTIONS:
		return "brush"
	if s.begins_with("qa_stroke_") or s in ["qa_align_inside", "qa_align_center", "qa_align_outside", "qa_text_italic"] \
			or s.begins_with("align_text_") or s.begins_with("qa_corner_"):
		return "style"
	if s in _ARRANGE_IDS or s == "make_repeat":   # en «Más» quedaba sola en otra fila
		return "arrange"
	return "more"

## Reparte las acciones en FILAS por tipo, para que la tarjeta se lea limpia
## (petición del usuario 2026-12-21: «alineación en una línea y crear figuras
## en otra»): alinear/distribuir · crear figuras y texto · pinceles · resto.
## Conserva el orden de cada fila; la tarjeta las separa con una línea fina.
static func action_groups(ids: Array) -> Array:
	var order: Array = []
	var by_group := {}
	for id in ids:
		var s := String(id)
		var g := group_of(s)
		if not by_group.has(g):
			by_group[g] = []
			order.append(g)
		(by_group[g] as Array).append(s)
	var out: Array = []
	for g in order:
		out.append(by_group[g])
	return out

## Fila de valores rápidos del contexto: "fill" (colores), "opacity",
## "font_size", "stroke" (color de pincel) o "".
## Filas de COLOR de la tarjeta ("fill" / "stroke").
static func values_for(ctx: Dictionary) -> Array:
	match String(ctx.get("kind", "")):
		"shape":
			return ["fill", "stroke_full"]   # relleno + trazo (color, grosor, tipo)
		"group":
			# un contenedor tiene fondo propio; un grupo normal no
			var t = ctx.get("target")
			return ["fill", "stroke_full"] if t is Node2D and t.has_meta("layout") else []
		"multi":
			return ["fill"]
		"outside":
			return ["canvas"]   # color del lienzo (fuera de la página)
		"path_text":
			return ["fill"]   # color de las letras
		"brush", "stroke":
			return ["stroke"]
	return []

## Parámetros que se pueden ajustar en este contexto, SEGÚN EL OBJETO
## (lados de un polígono, puntas y radio interior de una estrella, ángulos
## de un arco, pasos de una fusión, luz…). Solo los que el objeto tiene
## (InspectorCore._read != null). (2026-12-13: antes solo había opacidad y
## el usuario veía figuras «sin nada que cambiar».)
static func params_for(ctx: Dictionary, host: Node) -> Array:
	var ic := host.get_node_or_null("/root/InspectorCore")
	var t = ctx.get("target")
	if ic == null:
		return []
	var cands: Array = []
	match String(ctx.get("kind", "")):
		"shape":
			cands = ["width", "height", "sides", "points_count", "inner_radius_ratio", "corner_radius",
				"poly_angle", "star_angle", "shape_mode", "start_angle_deg", "end_angle_deg",
				"drop_curvature", "lamp_energy", "lamp_radius", "lamp_cone", "lamp_angle",
				"layout_gap", "layout_padding", "table_font_size", "table_row_h",
				"extrude_depth", "camera_fov", "opacity"]
			# Trazados Bézier: tipos de trazo (unión; extremos y flechas si es abierto)
			if t is Path2D:
				cands += ["stroke_join"]
				if _is_open(t):
					cands += ["stroke_caps", "stroke_pointer_start", "stroke_pointer_end"]
		"text":
			cands = ["opacity"]   # la tipografía completa va en el panel incrustado
		"path_text":
			cands = ["path_text_size", "path_text_spacing", "path_text_shift", "font_weight", "path_text_align", "path_text_valign", "path_text_overflow", "opacity"]
		"page":
			cands = ["page_format", "width", "height"]
		"image":
			cands = ["width", "height", "opacity"]
		"group":
			cands = ["layout_gap", "layout_padding", "opacity"]
		"blend":
			cands = ["blend_steps", "blend_spacing", "opacity"]
		"repeat":
			cands = ["repeat_mode"]
			var rp := _RepeatRef.params(t)
			for k in _RepeatRef.FIELDS:   # las medidas del modo (el resto, en su panel)
				if String(rp["mode"]) in _RepeatRef.FIELDS[k][5] and _RepeatRef.FIELDS[k][5] != _RepeatRef.MODES \
						and not (k in ["count", "spacing"] and String(rp["mode"]) == "path" and (k == "spacing") != (String(rp["path_mode"]) == "distance")):
					cands.append("repeat_" + k)
			cands.append("opacity")
		"art":   # lo que cambia algo en ese generador (los colores, en su panel)
			var ap := _ArtRef.params(t)
			for c in _ArtRef.Engine_.controls(String(ap["type"]), ap):
				if not c.has("options"):
					cands.append("art_" + String(c["key"]))
			cands.append("opacity")
		"brush":
			cands = ["brush_style", "brush_geo", "brush_texture", "stroke_width", "opacity", "brush_nib_angle"]
		"stroke":
			cands = ["stroke_width"]
			if t is Node2D and int(_rd(ic, t, "stroke_style", 0)) in [1, 2]:
				cands += ["stroke_dash_len", "stroke_dash_gap"]
			cands += ["stroke_join"]
			# extremos y flechas: solo en trazos ABIERTOS (líneas, curvas)
			if _is_open(t):
				cands += ["stroke_caps", "stroke_pointer_start", "stroke_pointer_end"]
		"corner":
			cands = ["corner_radius", "inner_corner_radius"]
			if String(ctx.get("corner", "")) != "":
				cands.append("corner_" + String(ctx["corner"]))
		"multi":
			cands = ["opacity"]
	var out: Array = []
	for prop in cands:
		if spec(prop).is_empty():
			continue
		if not (t is Node2D):
			out.append(prop)   # varios: se aplica a toda la selección
			continue
		if _rd(ic, t, prop, null) == null:
			continue
		# Ancho/alto: no en polígonos ni trazados Bézier (petición del usuario:
		# se cambian con lados/radio o con los nodos)
		if prop in ["width", "height"] and (t is VectorPolygon or t is Path2D or t is Line2D):
			continue
		# Solo lo que tiene sentido para la forma actual de la elipse
		if prop in ["start_angle_deg", "end_angle_deg"] and String(_rd(ic, t, "shape_mode", "whole")) == "whole":
			continue
		if prop == "inner_radius_ratio" and "shape_mode" in t and String(_rd(ic, t, "shape_mode", "")) != "donut":
			continue
		if prop == "blend_spacing" and String(_rd(ic, t, "blend_step_mode", "steps")) != "distance":
			continue
		out.append(prop)
	return out

static func _rd(ic: Node, t, prop: String, dflt):
	var v = read_prop(ic, t, prop)
	return dflt if v == null else v

## Lee una propiedad (incluye las virtuales de la tarjeta).
static func read_prop(ic: Node, t, prop: String):
	if prop == "stroke_caps":
		return ic._read(t, "stroke_cap_end")
	if prop == "brush_style":
		return String(t.get_meta("brush_style", "pen")) if t is Line2D else null
	if prop == "page_format":
		return "custom" if "artboard_size" in t else null
	return ic._read(t, prop)

static func _is_open(t) -> bool:
	if t is Line2D:
		return true
	if t is Path2D:
		return not ("closed" in t and bool(t.closed))
	return false

## Tipografías para la lista: la actual, las del documento, las incluidas y
## unas cuantas comunes del sistema (la lista completa está en «Más opciones»).
static func font_items(host: Node, current: String) -> Array:
	var fc := host.get_node_or_null("/root/FontCore")
	var names: Array = []
	if current != "":
		names.append(current)
	var ic := host.get_node_or_null("/root/InspectorCore")
	var canvas := host.get_tree().get_first_node_in_group("_vectopen_canvas")
	if ic and canvas:
		for n in canvas.find_children("*", "Node2D", true, false):
			if ic._is_text(n):
				names.append(String(n.get_meta("font_family", "Inter")))
	if fc and fc.has_method("list_families"):
		var all: PackedStringArray = fc.list_families()
		for f in all:
			if fc.is_bundled(f):
				names.append(f)
		for f in ["Inter", "Roboto", "Open Sans", "Noto Sans", "Noto Serif", "DejaVu Sans", "DejaVu Serif",
				"Liberation Serif", "Liberation Mono", "Arial", "Georgia", "Times New Roman", "Courier New"]:
			if all.has(f):
				names.append(f)
	var out: Array = []
	for nm in names:
		if nm != "" and not out.has([nm, nm]):
			out.append([nm, nm])
	return out

## Descripción de un parámetro: [etiqueta, "num"|"option", …] (la misma
## tabla que el inspector, más los propios de la tarjeta).
const _EXTRA_SPECS := {
	"width": ["Ancho", "num", 0.5, 20000, 1, " px", 1.0],
	"height": ["Alto", "num", 0.5, 20000, 1, " px", 1.0],
	"font_size": ["Tamaño", "num", 1, 999, 1, " pt", 1.0],
	"letter_spacing": ["Letras", "num", -100, 500, 0.5, " px", 1.0],
	"line_spacing": ["Líneas", "num", -200, 500, 0.5, " px", 1.0],
	"stroke_width": ["Grosor", "num", 0, 500, 0.5, " px", 1.0],
	"stroke_dash_len": ["Guion", "num", 0.5, 500, 0.5, " px", 1.0],
	"stroke_dash_gap": ["Hueco", "num", 0, 500, 0.5, " px", 1.0],
	"font_family": ["Tipografía", "option", []],   # lista dinámica: font_items()
	"font_weight": ["Peso", "option", [[100, "Fina"], [300, "Light (letra)"], [400, "Regular"], [500, "Medium"], [600, "Semibold"], [700, "Bold"], [800, "Extrabold"], [900, "Black"]]],
	"stroke_style": ["Tipo de trazo", "option", [[0, "Sólido"], [1, "Guiones"], [2, "Puntos"], [4, "Doble"]]],
	"stroke_join": ["Unión", "option", [[0, "Inglete"], [1, "Redonda"], [2, "Bisel"]]],
	"stroke_caps": ["Extremos", "option", [[0, "Plano"], [1, "Redondo"], [2, "Cuadrado"]]],
	"stroke_pointer_start": ["Inicio", "option", [[0, "Ninguna"], [1, "Flecha"], [2, "Triángulo"], [5, "Afilada"], [3, "Círculo"], [4, "Cuadrado"], [6, "Rombo"], [7, "Barra"], [8, "Anillo"]]],
	"stroke_pointer_end": ["Fin", "option", [[0, "Ninguna"], [1, "Flecha"], [2, "Triángulo"], [5, "Afilada"], [3, "Círculo"], [4, "Cuadrado"], [6, "Rombo"], [7, "Barra"], [8, "Anillo"]]],
	"brush_style": ["Estilo de pincel", "option", [["pencil", "Lápiz"], ["pen", "Pluma (tinta)"], ["marker", "Marcador"], ["calligraphy", "Caligráfico"], ["airbrush", "Aerógrafo"]]],
	"page_format": ["Formato", "option", [["custom", "Personalizado"], ["794x1123", "A4 vertical"], ["1123x794", "A4 horizontal"], ["816x1056", "Carta"], ["1080x1080", "Cuadrado 1080"], ["1920x1080", "Pantalla 1920×1080"], ["1080x1920", "Vertical 1080×1920"], ["1200x628", "Banner 1200×628"]]],
	"brush_geo": ["Forma", "option", [["none", "Normal"], ["wave", "Ondulado"], ["zigzag", "Zigzag"], ["rough", "Rugoso"]]],
	"brush_texture": ["Textura", "option", [["none", "Ninguna"], ["canvas", "Lienzo"], ["paper", "Papel"], ["stripes", "Rayas"], ["dots", "Puntos"]]],
}
## Etiquetas cortas para la tarjeta (la del inspector va en el tooltip).
const _SHORT := {
	"inner_radius_ratio": "Interior", "inner_corner_radius": "Valles", "corner_radius": "Radio",
	"start_angle_deg": "Inicio", "end_angle_deg": "Fin", "lamp_energy": "Intens.",
	"lamp_radius": "Alcance", "lamp_cone": "Apertura", "lamp_angle": "Direc.",
	"layout_padding": "Margen", "table_font_size": "Letra", "table_row_h": "Fila",
	"extrude_depth": "Fondo (3D)", "camera_fov": "Visión", "drop_curvature": "Curva",
	"corner_tl": "Esta", "corner_tr": "Esta", "corner_br": "Esta", "corner_bl": "Esta",
	"path_text_align": "Lugar", "path_text_overflow": "Si no cabe", "path_text_size": "Tamaño", "path_text_shift": "Distancia", "path_text_valign": "Posición",
	"opacity": "Opacidad", "font_family": "Letra", "brush_nib_angle": "Plumilla",
	"brush_style": "Estilo", "page_format": "Formato",
}
static var _specs_cache: Dictionary = {}

static func spec(prop: String) -> Array:
	if _EXTRA_SPECS.has(prop):
		return _EXTRA_SPECS[prop]
	if prop == "repeat_mode":
		return ["Repetir", "option", _RepeatRef.MODES.map(func(m) -> Array: return [m, _RepeatRef.MODE_LABELS[m]])]
	if _RepeatRef.handles(prop) and _RepeatRef.FIELDS.has(prop.trim_prefix("repeat_")):
		var f: Array = _RepeatRef.FIELDS[prop.trim_prefix("repeat_")]
		return [f[0], "num", f[1], f[2], f[3], f[4], 1.0]
	if _ArtRef.handles(prop):
		var a: Array = _ArtRef.Engine_.PARAMS[prop.trim_prefix("art_")]
		return [a[0], "num", a[1], a[2], a[3], a[4], 1.0]
	if _specs_cache.is_empty():
		var sc = load("res://script_gdscript/ui/components/inspector_extra_props.gd")
		_specs_cache = sc.SPECS if sc else {"_": []}
	var sp = _specs_cache.get(prop, [])
	return sp if sp is Array and sp.size() >= 2 and String(sp[1]) in ["num", "option"] else []

static func short_label(prop: String) -> String:
	if _SHORT.has(prop):
		return String(_SHORT[prop])
	var sp := spec(prop)
	return String(sp[0]) if not sp.is_empty() else prop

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
	if id.begins_with("qa_brush_"):
		brush_style(id.trim_prefix("qa_brush_"), host)
		return
	if id in CORNER_STYLE_IDS:
		# en una esquina concreta solo esa; si no, las cuatro
		var c := String(ctx.get("corner", ""))
		apply_value("corner_style_" + c if c in ["tl", "tr", "br", "bl"] else "corner_style", id.trim_prefix("qa_corner_"), host)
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
		"qa_tool_rectangle", "qa_tool_ellipse", "qa_tool_text", "qa_tool_brush", "qa_tool_pen", "qa_tool_move", "qa_tool_star", "qa_tool_pentagon":
			if canvas and canvas.has_method("switch_tool"):
				# la «pluma» de nodos de la barra es la herramienta Bézier
				canvas.switch_tool("bezier" if id == "qa_tool_pen" else id.trim_prefix("qa_tool_"))
		"qa_text_italic":
			var ic := host.get_node_or_null("/root/InspectorCore")
			var sel := CMA.selection(host)
			if ic and not sel.is_empty():
				apply_value("font_italic", not bool(_rd(ic, sel[0], "font_italic", false)), host)
		_:
			CMA.execute(id, host)

## Cambia a la herramienta Pincel con el estilo `style` (lápiz, pluma, goma…)
## y lo marca en el panel del pincel.
static func brush_style(style: String, host: Node) -> void:
	var canvas := host.get_tree().get_first_node_in_group("_vectopen_canvas")
	if canvas == null or not canvas.has_method("switch_tool"):
		return
	canvas.switch_tool("brush")
	var t = canvas.get_current_tool()
	if t and t.has_method("apply_brush_style"):
		t.apply_brush_style(style)
	for pnl in host.get_tree().get_nodes_in_group("brush_panel"):
		if pnl.has_method("_update_active_style_button"):
			pnl._update_active_style_button(style)

## Propiedades de la tarjeta que no son del inspector (con su deshacer).
const CUSTOM_PROPS := ["brush_style", "page_format"]

static func apply_custom(prop: String, value, targets: Array, host: Node) -> void:
	var hm := host.get_node_or_null("/root/HistoryManager")
	var ic := host.get_node_or_null("/root/InspectorCore")
	match prop:
		"brush_style":
			# Estilo de un trazo de pincel YA dibujado (lápiz, tinta, marcador…)
			var before := {}
			for t in targets:
				if t is Line2D:
					before[t] = String(t.get_meta("brush_style", "pen"))
			if before.is_empty():
				return
			var setter := func(vals: Dictionary) -> void:
				for l in vals:
					if is_instance_valid(l):
						l.set_meta("brush_style", vals[l])
						var r = load("res://script_gdscript/shapes/brush_stroke_render.gd").of(l)
						if r:
							r.queue_redraw()
						l.queue_redraw()
			var after := {}
			for l in before:
				after[l] = String(value)
			setter.call(after)   # (el historial registra; no ejecuta el «do»)
			if hm:
				hm.register_action("Estilo de pincel")
				hm.add_do(setter.bind(after))
				hm.add_undo(setter.bind(before))
				hm.commit()
		"page_format":
			var v := String(value)
			if v == "custom" or not v.contains("x") or ic == null:
				return
			var w := float(v.get_slice("x", 0))
			var h := float(v.get_slice("x", 1))
			var pb := {"width": {}, "height": {}}
			for t in targets:
				if t is Node2D and "artboard_size" in t:
					pb["width"][t] = ic._read(t, "width")
					pb["height"][t] = ic._read(t, "height")
					ic._write(t, "width", w)
					ic._write(t, "height", h)
			ic.commit_live_multi(pb, "Formato de página")

## Color del lienzo (lo de fuera de la página): color de fondo de la ventana.
const CANVAS_CFG := "user://vectopen_canvas.cfg"

static func canvas_color() -> Color:
	return RenderingServer.get_default_clear_color()

static func set_canvas_color(c: Color, save := true) -> void:
	_paint_canvas(c)
	if save:
		var cf := ConfigFile.new()
		cf.load(CANVAS_CFG)
		cf.set_value("canvas", "color", c)
		cf.save(CANVAS_CFG)

## Al arrancar: el color de lienzo guardado (si el usuario eligió uno).
static func apply_saved_canvas_color() -> void:
	var cf := ConfigFile.new()
	if cf.load(CANVAS_CFG) == OK and cf.has_section_key("canvas", "color"):
		_paint_canvas(cf.get_value("canvas", "color"))

## El nombre de cada página se aclara u oscurece según el fondo.
static func _paint_canvas(c: Color) -> void:
	RenderingServer.set_default_clear_color(c)
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(&"canvas_color_changed", &"_on_theme_title")

## Valor rápido: propiedad del inspector sobre la selección (un paso de
## deshacer, como cambiarlo en el inspector).
static func apply_value(prop: String, value, host: Node) -> void:
	var ic := host.get_node_or_null("/root/InspectorCore")
	if prop == "stroke_caps" and ic and ic.has_method("apply_multi"):
		ic.apply_multi({"stroke_cap_start": value, "stroke_cap_end": value}, "Extremos del trazo")
		return
	if ic and ic.has_method("apply"):
		ic.apply(prop, value)

## Diferencia mínima para que dos muestras no parezcan la misma.
const SWATCH_DIFF := 0.14

## ¿Se verían iguales? (arrastrar en el selector dejaba tres naranjas seguidos)
static func same_color(a: Color, b: Color) -> bool:
	if absf(a.a - b.a) > 0.1:
		return false
	return a.a < 0.02 or Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length() < SWATCH_DIFF

## Colores para la fila rápida: recientes y, si faltan, los del documento.
## Sin repetidos ni el color actual (`current`), que ya está en su muestra.
static func swatches(host: Node, n := 8, current = null) -> Array:
	var cands: Array = []
	var cc := host.get_node_or_null("/root/ColorCore")
	if cc:
		cands.append_array(cc.recents)
		if cc.has_method("get_document_palette"):
			cands.append_array(cc.get_document_palette())
	cands.append_array([Color.BLACK, Color.WHITE, Color("#e5484d"), Color("#f5a524"), Color("#30a46c"), Color("#3e63dd"), Color("#8e4ec6"), Color("#ffffff00")])
	var out: Array = []
	for c in cands:
		if out.size() >= n:
			break
		if not (current is Color and same_color(c, current)) and not out.any(func(o): return same_color(o, c)):
			out.append(c)
	return out
