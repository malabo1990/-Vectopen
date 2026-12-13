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
	"make_symbol": "Símbolo", "undo": "Deshacer",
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
}
## Título de cada contexto.
const TITLES := {
	"page": "Página", "outside": "Lienzo", "shape": "Figura", "text": "Texto", "image": "Imagen",
	"group": "Grupo", "blend": "Fusión 3D", "brush": "Trazo de pincel", "multi": "Varios objetos",
}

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
		return {"kind": kind, "target": hit, "count": 1, "name": String(hit.name)}
	var ab := _artboard_at(canvas, gm)
	if ab:
		return {"kind": "page", "target": ab, "count": 0, "name": String(ab.get("artboard_name") if "artboard_name" in ab else ab.name)}
	return {"kind": "outside", "target": null, "count": 0, "name": ""}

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
			return ["stroke", "opacity"]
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
		"qa_tool_rectangle", "qa_tool_ellipse", "qa_tool_text", "qa_tool_brush", "qa_tool_pen":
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
