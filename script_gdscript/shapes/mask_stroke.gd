# =============================================================================
# RUTA: res://script_gdscript/shapes/mask_stroke.gd
# BORDE DE LA MÁSCARA DE RECORTE, ENCIMA del contenido (como Illustrator).
# Godot recorta los hijos a todo lo que dibuja la máscara —borde incluido— y
# los pinta ENCIMA: el borde de la figura-máscara no se veía nunca. Ahora un
# nodo interno hermano («_MaskStroke_<id>», justo después de la máscara)
# vuelve a dibujar ese borde por encima del contenido recortado.
#   · Sigue a la máscara en tiempo real (mover, girar, cambiar el borde).
#   · No se guarda (nodo interno) ni sale en Capas; sí al exportar a imagen.
#   · Máscara de TRAZO (2026-12-23): lo que falta es el RELLENO; este nodo lo
#     pinta DETRÁS (color, degradado, patrón) y el contenido solo tapa la línea.
#   · «Relleno y trazo»: el contenido tapa también el borde; no hace falta nada.
# Lo llama nested_masks.refresh_under (tras cada paso del historial, al abrir
# y en las copias de exportación).
# =============================================================================
extends Node2D

const _OB = preload("res://script_gdscript/shapes/object_brush.gd")
const _MM = preload("res://script_gdscript/shapes/mask_mode.gd")
const _Pat = preload("res://script_gdscript/shapes/patterns.gd")
const _SG = preload("res://script_gdscript/shapes/stroke_geom.gd")
const PREFIX := "_MaskStroke_"

var mask: Node2D = null
var _sig := 0
var _text_polys_ref = null

## ¿`m` es una máscara de recorte con borde visible?
static func wants(m: Node) -> bool:
	if not (m is CanvasItem) or int((m as CanvasItem).clip_children) == CanvasItem.CLIP_CHILDREN_DISABLED:
		return false
	if String(m.name).begins_with("_"):
		return false
	if fill_behind(m):
		return true
	# máscara de TRAZO (o los dos): su línea también recorta; no se pinta encima
	var by := String(m.get_meta("mask_by", ""))
	if by == "stroke" or (by == "both" and (m is VectorShape or m is Path2D)):
		return false
	if _OB.is_linked(m):   # texto en trazado con «relleno»: su contorno, detrás
		return _OB.has_edge(m) and _MM.mode_of(m) == "fill"
	# TEXTO: su trazo (por tramos) lo dibuja su etiqueta
	var dl := _text_label(m)
	if dl:
		return dl.has_method("has_stroke") and dl.has_stroke()
	# El texto (WorldTextLabel) tiene «stroke_width» sin valor numérico:
	# float(null) rompía el recorte con texto como máscara.
	var sw = m.get("stroke_width") if "stroke_width" in m else null
	if not (sw is float or sw is int) or float(sw) <= 0.0:
		return false
	var c = m.get("stroke_color")
	return c is Color and (c as Color).a > 0.0

## Figura o trazado con máscara de TRAZO: ¿tiene relleno que enseñar detrás?
static func fill_behind(m: Node) -> bool:
	if not (m is VectorShape or m is Path2D) or String(m.get_meta("mask_by", "")) != "stroke" or int(m.clip_children) != CanvasItem.CLIP_CHILDREN_AND_DRAW:
		return false
	if m is Path2D and not bool(m.get("closed")):
		return false
	return _Pat.has_fill(m) or m.has_meta(&"fill_mesh") or (m.has_method("has_gradient_fill") and m.has_gradient_fill()) \
		or ("fill_color" in m and (m.get("fill_color") as Color).a > 0.0)

## Sitio del borde: justo DESPUÉS de la máscara (encima del contenido); el
## de un texto, justo ANTES (detrás de las letras, como su trazo normal).
static func _slot(m: Node, o: Node) -> int:
	if _text_label(m) or _OB.is_linked(m) or fill_behind(m):
		var i := m.get_index()
		return i - 1 if o.get_parent() == m.get_parent() and o.get_index() < i else i
	return mini(m.get_index() + 1, m.get_parent().get_child_count() - 1)

static func _text_label(m: Node) -> Node:
	if String(m.get_meta("shape_type", "")).begins_with("text"):
		var dl := m.get_node_or_null("DisplayLabel")
		if dl and dl.has_method("draw_mask_stroke_on"):
			return dl
	return null

static func outline(m: Node) -> PackedVector2Array:
	if m is VectorPath:
		return VectorPath.closed_points((m as VectorPath).curve)
	if m.has_method("get_effect_points"):
		return m.get_effect_points()
	return PackedVector2Array()

## Pone o quita el borde de cada máscara bajo `root`.
static func refresh_under(root: Node) -> void:
	if root == null:
		return
	refresh_nodes(root.find_children("*", "CanvasItem", true, false))

static func refresh_nodes(nodes: Array) -> void:
	var MF = load("res://script_gdscript/shapes/mask_fill.gd")
	for m in nodes:
		if not is_instance_valid(m) or String(m.name) == MF.NAME:
			continue
		if MF.wants(m) or m.has_node(MF.NAME):
			MF.sync_for(m)
		if String(m.name).begins_with(PREFIX):
			var ms = m.get("mask")
			if not is_instance_valid(ms) or not wants(ms) or ms.get_parent() != m.get_parent():
				m.queue_free()
			continue
		if not wants(m) or m.get_parent() == null:
			continue
		var nm := PREFIX + str(m.get_instance_id())
		if m.get_parent().get_node_or_null(nm) == null:
			var o = load("res://script_gdscript/shapes/mask_stroke.gd").new()
			o.name = nm
			o.mask = m
			o.set_meta(&"_vectopen_internal", true)
			m.get_parent().add_child(o)
			m.get_parent().move_child(o, _slot(m, o))
			o.sync()

func _process(_d: float) -> void:
	if not is_instance_valid(mask) or not wants(mask) or mask.get_parent() != get_parent():
		queue_free()
		return
	sync()

## Sigue a la máscara: posición, visibilidad, capa de dibujo y borde.
func sync() -> void:
	if not is_instance_valid(mask):
		return
	transform = mask.transform
	visible = mask.visible
	visibility_layer = mask.visibility_layer
	z_index = mask.z_index
	light_mask = mask.light_mask
	if get_parent() == mask.get_parent():
		var want := _slot(mask, self)
		if get_index() != want:
			get_parent().move_child(self, want)
	if _OB.is_linked(mask):
		var r = mask.get_node_or_null("StrokeRender")
		if r:
			var ls := hash([r.geom_builds, mask.modulate, mask.get_meta("stroke_pattern", {})])
			if ls != _sig:
				_sig = ls
				modulate = mask.modulate
				queue_redraw()
		return
	var tdl := _text_label(mask)
	if tdl:
		var sp: Array = tdl._get_stroke_polys()
		var ts := hash([tdl._stroke_sig(), tdl.get_transform(), tdl.get_theme_font_size("font_size"), mask.modulate])
		if ts != _sig or not is_same(sp, _text_polys_ref):
			_text_polys_ref = sp
			_sig = ts
			modulate = mask.modulate
			queue_redraw()
		return
	var g = mask.get("fill_gradient")
	var sg = mask.get("stroke_gradient")
	var s := hash([fill_behind(mask), outline(mask), _STYLE.map(func(k): return mask.get(k)), mask.modulate, mask.get_meta(_Pat.META_FILL, {}), mask.get_meta(_Pat.meta_for("stroke"), {}),
		mask.get_meta(&"fill_mesh", 0), mask.get_meta(&"effects", []), [g.offsets, g.colors] if g is Gradient else 0, [sg.offsets, sg.colors] if sg is Gradient else 0, _Pat.view_scale(self)])
	if s != _sig:
		_sig = s
		modulate = mask.modulate
		queue_redraw()

func _draw() -> void:
	if not is_instance_valid(mask):
		return
	if _OB.is_linked(mask):
		var r = mask.get_node_or_null("StrokeRender")
		if r:
			r.paint_edges(self)
		return
	var tdl := _text_label(mask)
	if tdl:
		tdl.draw_mask_stroke_on(self)
		return
	if fill_behind(mask):
		_paint_fill()
	else:
		_paint_stroke()

const _STYLE := ["stroke_width", "stroke_color", "stroke_align", "stroke_style", "stroke_join", "stroke_miter_limit", "stroke_dash_len", "stroke_dash_gap",
	"stroke_dash_offset", "stroke_dash_pattern", "stroke_profile", "stroke_bias", "stroke_cap_start", "stroke_cap_end", "fill_color",
	"fill_gradient_type", "fill_gradient_angle", "fill_gradient_p0", "fill_gradient_p1", "stroke_gradient_type", "stroke_gradient_angle"]

## Contornos de la figura tal como se ve (con efectos de forma y agujeros).
func _rings() -> Array:
	if mask.has_method("has_shape_fx") and mask.has_shape_fx():
		return load("res://script_gdscript/shapes/path_fx.gd").effective_geometry(mask)
	var out: Array = [outline(mask)]
	if mask is VectorPath:
		for c in mask.subpaths:
			if c and c.point_count >= 2:
				out.append(VectorPath.closed_points(c))
	return out.filter(func(r) -> bool: return (r as PackedVector2Array).size() >= 2)

## Las funciones de patrones y malla leen los datos del propio nodo.
func _borrow(keys: Array) -> void:
	for k in keys:
		if mask.has_meta(k):
			set_meta(k, mask.get_meta(k))
		elif has_meta(k):
			remove_meta(k)

## Relleno de la máscara (de trazo): color, degradado, malla o patrón.
func _paint_fill() -> void:
	_borrow([_Pat.META_FILL, &"fill_mesh"])
	var rings := _rings()
	if rings.is_empty():
		return
	if has_meta(&"fill_mesh") and load("res://script_gdscript/shapes/mesh_fill.gd").draw(self, rings):
		return
	var polys: Array = []
	if rings.size() > 1:
		polys = load("res://script_gdscript/shapes/layer_fx.gd")._dilate(rings, 0.0)
	else:
		polys = load("res://script_gdscript/shapes/flat_fill.gd").triangulable_polys(rings[0])
	if _Pat.has_fill(self) and _Pat.draw_fill(self, polys):
		return
	for p in polys:
		if mask.has_method("has_gradient_fill") and mask.has_gradient_fill():
			draw_colored_polygon(p, Color.WHITE, mask._gradient_uvs(p), mask._ensure_grad_tex())
		else:
			draw_colored_polygon(p, mask.get("fill_color"))

## Borde de la máscara (de relleno) con su estilo entero: alineación, uniones,
## discontinuo, ancho variable, degradado y patrón. Antes era una línea lisa y
## en las esquinas de un rectángulo asomaba el contenido (2026-12-23).
func _paint_stroke() -> void:
	_borrow([_Pat.meta_for("stroke")])
	var w := float(mask.get("stroke_width"))
	var closed: bool = not (mask is Path2D) or bool(mask.get("closed"))
	var wc: Array = _SG.render_width(self, w, mask.get("stroke_color"))
	var align := int(mask.get("stroke_align")) if "stroke_align" in mask else 0
	var style := int(mask.get("stroke_style"))
	var prof: PackedVector2Array = mask.get("stroke_profile")
	if mask.has_method("_style_and_profile"):
		var sp: Array = mask._style_and_profile()
		style = int(sp[0])
		prof = sp[1]
	for r in _rings():
		var ring: PackedVector2Array = r
		if closed and align in [1, 2]:
			var off := Geometry2D.offset_polygon(ring, w * (-0.5 if align == 1 else 0.5), Geometry2D.JOIN_MITER)
			if off.is_empty():
				continue
			ring = off[0]
		if closed and not ring[0].is_equal_approx(ring[-1]):
			ring = ring.duplicate()
			ring.append(ring[0])
		var m := _SG.build(ring, closed, style, float(wc[0]), int(mask.get("stroke_cap_start")) if "stroke_cap_start" in mask else 0,
			int(mask.get("stroke_cap_end")) if "stroke_cap_end" in mask else 0, prof, maxf(mask.stroke_dash_len, 2.0), maxf(mask.stroke_dash_gap, 2.0),
			mask.stroke_join, mask.stroke_miter_limit, mask.stroke_dash_offset, mask.stroke_dash_pattern, mask.stroke_bias)
		if (m["indices"] as PackedInt32Array).is_empty() or _Pat.draw_stroke_mesh(self, m["indices"], m["points"]):
			continue
		var cols := PackedColorArray([wc[1]])
		if mask.has_method("has_gradient_stroke") and mask.has_gradient_stroke():
			load("res://script_gdscript/shapes/stroke_paint.gd").refine(m, mask.stroke_gradient, mask.stroke_gradient_type, mask.stroke_gradient_angle)
			cols = mask.stroke_colors_for(m["points"])
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), m["indices"], m["points"], cols)
