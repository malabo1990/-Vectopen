# =============================================================================
# RUTA: res://script_gdscript/shapes/object_brush.gd
# PINCEL DE OBJETO (VGSE fase 2): estampa una o varias figuras a lo largo de
# un trazo, repartidas por LONGITUD DE ARCO (no por el parámetro de la
# curva), con tamaño según la presión (medio grosor del eje), giro con el
# trazo, separación, dispersión y, con varias figuras, alternándolas.
#
# · Fuente: Array de objetos; cada objeto = Array de piezas
#   {"pts": PackedVector2Array (normalizados: centro 0,0, lado mayor 1),
#    "col": Color}. Se crea con from_shapes() a partir de la selección.
# · build(): malla {points, indices, colors} lista para el render del pincel.
# · Aleatorio con SEMILLA guardada en el trazo: el mismo trazo se ve igual
#   al recargar, deshacer o exportar.
# =============================================================================
extends RefCounted

const GeomCore = preload("res://script_gdscript/shapes/VectorGeometryCore.gd")

## Parámetros por defecto (se guardan en el trazo, meta «brush_obj»).
const DEFAULTS := {
	"spacing": 1.1,     # separación entre estampas, en tamaños de estampa
	"rotate": true,     # girar con la dirección del trazo
	"scatter": 0.0,     # desplazamiento lateral aleatorio (en tamaños)
	"size_jitter": 0.0, # variación aleatoria del tamaño (0..1)
	"angle_jitter": 0.0,# variación aleatoria del giro (grados)
	"multi": "sequence",# con varias figuras: "sequence" | "random"
	"seed": 1,
	"mode": "stamp",    # "stamp" (copias rígidas) | "pattern" (se doblan con la curva)
	"repeat": true,     # patrón: repetir a lo largo; false = UNA copia a su tamaño (texto en trazado)
	"align": 0.0,       # una copia: 0 inicio · 0,5 centro · 1 final del trazado
	"offset": 0.0,      # una copia: desplazamiento a lo largo (en longitudes del trazado)
	"flip": false,      # patrón: al otro lado de la curva (texto por debajo)
	"baseline": false,  # patrón: la figura APOYADA en la curva (texto en trazado), no centrada
	# Patrón con piezas propias (como el pincel de motivo de Illustrator): nº
	# de figura (0..) para el inicio, el final y las esquinas del trazo; −1 =
	# ninguna. El lateral repite las demás figuras.
	"start_piece": -1,
	"end_piece": -1,
	"corner_piece": -1,
	"corner_angle": 45.0, # grados de giro a partir de los que hay esquina
	# "rigid": patrón: cada letra/pieza rígida, solo girada con la curva (sin
	# deformarse). Si no se indica: sí en una sola copia (texto en trazado).
	# Una copia (texto en trazado), opcionales:
	#   "start_at" / "end_at": tramo del trazado que ocupa (0..1; 0 y 1 = entero)
	#   "shift": distancia entre el texto y el trazado, en unidades del lienzo
	#   "tracking": espacio extra entre letras, en altos del texto
	#   "valign": "baseline" (encima, apoyado) | "top" (debajo, colgando) | "center"
	#   "reverse": recorre el trazado al revés (al otro lado, se lee bien girado)
	#   "overflow": texto más largo que su tramo: "fit" (letras más pequeñas, lo
	#      justo para que quepa) | "hide" (se ocultan las que sobran)
	#   ("flip" refleja las letras: modo espejo)
}

## Figuras de serie (si aún no se ha elegido ninguna de la selección).
static func preset(name: String) -> Array:
	match name:
		"dot":
			return [[{"pts": _circle(0.5, 24), "col": Color(0.15, 0.15, 0.18)}]]
		"leaf":
			var p := PackedVector2Array()
			for i in 33:
				var t := float(i) / 32.0 * TAU
				p.append(Vector2(cos(t) * 0.5, sin(t) * 0.22 * (1.0 - 0.35 * cos(t))))
			return [[{"pts": p, "col": Color(0.24, 0.55, 0.27)}]]
	# estrella de 5 puntas
	var s := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + float(i) * PI / 5.0
		var r := 0.5 if i % 2 == 0 else 0.2
		s.append(Vector2(cos(a), sin(a)) * r)
	return [[{"pts": s, "col": Color(0.95, 0.7, 0.15)}]]

static func _circle(r: float, n: int) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		var t := float(i) / float(n) * TAU
		p.append(Vector2(cos(t), sin(t)) * r)
	return p

## Fuente a partir de objetos del lienzo (en espacio global): figuras,
## trazados Bézier (abiertos: su trazo), trazos de pincel (su forma real) y
## grupos (sus figuras). `combine`: todo junto como UN objeto (conserva la
## colocación); si no, cada objeto seleccionado es una estampa distinta.
static func from_shapes(shapes: Array, combine: bool = true) -> Array:
	var objs: Array = []
	for sh in shapes:
		var pieces: Array = []
		_collect(sh, pieces)
		if not pieces.is_empty():
			objs.append(pieces)
	if objs.is_empty():
		return []
	if combine:
		var all: Array = []
		for o in objs:
			all.append_array(o)
		objs = [all]
	var out: Array = []
	for o in objs:
		out.append(_normalize(o))
	return out

## Piezas {pts (global), col} de un objeto y, si es un grupo, de sus hijos.
static func _collect(node, pieces: Array, include_hidden: bool = false) -> void:
	if not is_instance_valid(node) or not (node is CanvasItem) or (not include_hidden and not (node as CanvasItem).visible):
		return
	var xf: Transform2D = (node as CanvasItem).get_global_transform()
	if node is Line2D:
		_collect_brush_stroke(node as Line2D, xf, pieces)
		return
	if String((node as Node).get_meta("shape_type", "")).begins_with("text"):
		if _collect_text(node, xf, pieces):
			return
	var polys: Array = GeomCore.get_evaluated_geometry(node)
	var closed: bool = not ("closed" in node) or bool(node.closed)
	var fill := Color(0, 0, 0, 0)
	if "fill_color" in node:
		fill = node.fill_color
	elif "color" in node and node is Polygon2D:
		fill = node.color
	var sw: float = float(node.stroke_width) if "stroke_width" in node else 0.0
	var sc: Color = node.stroke_color if "stroke_color" in node else Color(0, 0, 0, 0)
	for poly in polys:
		if poly.size() < 2:
			continue
		var g := PackedVector2Array()
		for q in poly:
			g.append(xf * q)
		var scale := maxf(xf.get_scale().x, 0.0001)
		if closed and g.size() >= 3 and fill.a > 0.01:
			pieces.append({"pts": g, "col": fill})
		if sw > 0.001 and sc.a > 0.01:
			for ring in _stroke_rings(g, sw * scale * 0.5, closed):
				pieces.append({"pts": ring, "col": sc})
		elif not closed and fill.a <= 0.01:
			# trazado abierto sin borde visible: al menos una línea fina
			for ring in _stroke_rings(g, 1.0 * scale, false):
				pieces.append({"pts": ring, "col": Color(0.15, 0.15, 0.18)})
	# Grupo (o figura con hijos): también sus figuras
	for c in (node as Node).get_children():
		if c is CanvasItem and not String(c.name).begins_with("_") and not (c.get_script() and String(c.get_script().resource_path).ends_with("brush_stroke_render.gd")):
			_collect(c, pieces)

## Texto (VGSE fase 3, texto como pincel): el contorno de cada letra con
## su color, con los huecos (la «o», la «a») respetados.
static func _collect_text(node: Node, xf: Transform2D, pieces: Array) -> bool:
	var TC = load("res://script_gdscript/text/text_core.gd")
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	var vrt = node.get_node_or_null("VectorRichText")
	if vrt == null:
		vrt = TC.ensure_vrt(node)
	if vrt == null or not vrt.has_method("get_glyph_outlines"):
		return false
	var to_node: Transform2D = (vrt as CanvasItem).get_transform() if vrt is CanvasItem else Transform2D.IDENTITY
	var any := false
	var gi := -1
	for o in vrt.get_glyph_outlines():
		gi += 1
		var rings: Array = []
		for sd in o.get("subs", []):
			var c := Curve2D.new()
			var an: PackedVector2Array = sd["anchors"]
			for i in an.size():
				c.add_point(to_node * an[i], to_node.basis_xform(sd["ins"][i]), to_node.basis_xform(sd["outs"][i]))
			if an.size() >= 2:
				c.add_point(to_node * an[0], to_node.basis_xform(sd["ins"][0]), Vector2.ZERO)
			var ring := c.tessellate(5, 3.0)
			if ring.size() >= 3:
				rings.append(xf * ring)
		# Contorno de las letras, debajo del relleno (antes no se veía en curva)
		var sw := float(o.get("stroke_width", 0.0))
		var sc: Color = o.get("stroke_color", Color(0, 0, 0, 0))
		if sw > 0.001 and sc.a > 0.001:
			for rg in rings:
				for sr in _stroke_rings(rg, sw * 0.5 * maxf(xf.get_scale().x, 0.0001), true):
					pieces.append({"pts": sr, "col": sc, "g": gi, "e": 1})
		var col: Color = o.get("fill", Color(0.15, 0.15, 0.18))
		for poly in SG.evenodd_fill(rings):
			if (poly as PackedVector2Array).size() >= 3:
				pieces.append({"pts": poly, "col": col, "g": gi})
				any = true
	return any

## Trazo de pincel: su forma REAL (anchura por presión, remates); si es un
## trazo de objeto, sus estampas.
static func _collect_brush_stroke(l: Line2D, xf: Transform2D, pieces: Array) -> void:
	if l.points.size() < 1:
		return
	if l.has_meta(TINT):
		for s in vol_pieces(l):
			for p in s["pcs"]:
				pieces.append({"pts": xf * (s["xf"] as Transform2D) * (p["pts"] as PackedVector2Array), "col": p["col"]})
		return
	var R = load("res://script_gdscript/shapes/brush_stroke_render.gd")
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	var ax: Array = R.centerline(l)
	var col := l.default_color
	col.a = maxf(col.a, 0.2)
	if String(l.get_meta("brush_style", "")) == "object":
		var bo: Dictionary = l.get_meta("brush_obj", {})
		var src: Array = from_data(bo.get("src", []))
		if src.is_empty():
			src = preset("star")
		for r in outlines(ax[0], ax[1], src, bo.get("params", {})):
			pieces.append({"pts": xf * (r["pts"] as PackedVector2Array), "col": r["col"]})
		return
	var caps := {Line2D.LINE_CAP_ROUND: 1, Line2D.LINE_CAP_BOX: 2}
	for ring in SG.outline(ax[0], ax[1], caps.get(l.begin_cap_mode, 0), caps.get(l.end_cap_mode, 0)):
		if (ring as PackedVector2Array).size() >= 3 and not Geometry2D.is_polygon_clockwise(ring):
			pieces.append({"pts": xf * (ring as PackedVector2Array), "col": col})

## Contorno de un borde de grosor 2·h: en una figura cerrada, un anillo
## (puenteado para poder rellenarlo); en un trazado abierto, su contorno.
static func _stroke_rings(pts: PackedVector2Array, h: float, closed: bool) -> Array:
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	var out: Array = []
	if closed:
		var outer := Geometry2D.offset_polygon(pts, h, Geometry2D.JOIN_MITER)
		var inner := Geometry2D.offset_polygon(pts, -h, Geometry2D.JOIN_MITER)
		if outer.is_empty():
			return out
		if inner.is_empty():
			out.append(outer[0])
		else:
			out.append(SG.bridge(outer[0], inner[0]))
		return out
	var half := PackedFloat32Array()
	half.resize(pts.size())
	half.fill(h)
	for ring in SG.outline(pts, half, 1, 1):
		if (ring as PackedVector2Array).size() >= 3 and not Geometry2D.is_polygon_clockwise(ring):
			out.append(ring)
	return out

# ── Texto en trazado / referencias (VGSE fase 3) ─────────────────────────────
## Trazado → puntos del eje en el espacio de `into` (padre del trazo).
## `whole`: el contorno entero (dibujos repetidos); si no, la guía de un texto.
static func path_points(path: Node, into: Node2D, rel: Variant = null, whole: bool = false) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not is_instance_valid(path) or not (path is CanvasItem):
		return out
	var pts := PackedVector2Array()
	var closed: bool = not ("closed" in path) or bool(path.closed)
	if "curve" in path and path.curve != null:
		pts = (path.curve as Curve2D).get_baked_points()
	elif path is Line2D:   # trazo de pincel: su recorrido, no su contorno
		pts = (path as Line2D).points.duplicate()
	else:
		var cg := circle_guide(path, whole)
		if not cg.is_empty():
			pts = cg[0]
			closed = cg[1]
		else:
			var g: Array = GeomCore.get_evaluated_geometry(path)
			if not g.is_empty():
				pts = g[0]
	if pts.size() < 2:
		return out
	if closed and pts[0].distance_to(pts[pts.size() - 1]) > 0.001:
		pts.append(pts[0])
	var xf: Transform2D = rel if rel is Transform2D else into.get_global_transform().affine_inverse() * (path as CanvasItem).get_global_transform()
	return xf * pts

## Guía de un anillo, sector, arco o cuerda: [puntos, cerrada], o [] si vale su
## contorno. Antes un texto recorría el borde de fuera, saltaba al de dentro y
## volvía (al girarlo iba a otra velocidad y el final iba al revés), en un sector
## empezaba en el centro y en un arco se cerraba por la cuerda (2026-12-23).
static func circle_guide(path: Node, whole: bool = false) -> Array:
	if not (path is VectorCircle):
		return []
	var ci := path as VectorCircle
	if ci.shape_mode == "whole" or load("res://script_gdscript/shapes/path_fx.gd").node_has(ci):
		return []
	var half := ci.size * 0.5
	if ci.is_full_ring():
		return [ci._instance_ring_contours(half)[0], true]
	if whole and ci.shape_mode != "arc":
		return []
	var span := VectorCircle.arc_span(ci.start_angle_deg, ci.end_angle_deg)
	var a0 := deg_to_rad(ci.start_angle_deg)
	var n := maxi(12, int(roundf(span / TAU * VectorCircle.CIRCLE_QUALITY)))
	var pts := PackedVector2Array()
	for i in n + 1:
		pts.append(ci.eval_point(a0 + span * i / n, half))
	return [pts, is_equal_approx(span, TAU)]

## Texto hecho cuando la guía era el contorno entero: inicio y final pasan al
## mismo sitio de la guía de ahora, para que no se mueva al abrir el documento.
static func _to_guide(line: Line2D, ref: Dictionary, path: Node, pts: PackedVector2Array) -> void:
	if not (path is VectorCircle) or ref.has("arc"):
		return
	ref["arc"] = 1
	line.set_meta("brush_ref", ref)
	if circle_guide(path).is_empty() or line.points.size() < 2 or line.points == pts:
		return
	var bo: Dictionary = (line.get_meta("brush_obj", {}) as Dictionary).duplicate()
	var pr: Dictionary = (bo.get("params", {}) as Dictionary).duplicate()
	var old := line.points
	var oc := _cum(old)
	var nc := _cum(pts)
	var nt := maxf(nc[nc.size() - 1], 0.0001)
	for k in [["start_at", 0.0], ["end_at", 1.0]]:
		var v := float(pr.get(k[0], k[1]))
		if v <= 0.001 or v >= 0.999:
			continue
		var q := _point_at(old, oc, v * oc[oc.size() - 1])
		var best := INF
		for i in pts.size() - 1:
			var w := Geometry2D.get_closest_point_to_segment(q, pts[i], pts[i + 1])
			if w.distance_squared_to(q) < best:
				best = w.distance_squared_to(q)
				pr[k[0]] = clampf((nc[i] + w.distance_to(pts[i])) / nt, 0.0, 1.0)
	bo["params"] = pr
	line.set_meta("brush_obj", bo)

## Fuente (normalizada) y alto real en el lienzo de un objeto, aunque esté
## oculto (el texto de un texto en trazado se oculta).
static func source_of(node: Node, into: Node2D) -> Dictionary:
	var pieces: Array = []
	# Un texto se lee SIN su posición en la página (da igual: se centra): lejos
	# del origen el redondeo cambiaba las letras y dos clones no eran iguales.
	var gx: Transform2D = (node as CanvasItem).get_global_transform() if node is CanvasItem else Transform2D()
	if not (String(node.get_meta("shape_type", "")).begins_with("text") and _collect_text(node, Transform2D(gx.x, gx.y, Vector2.ZERO), pieces)):
		pieces = []
		_collect(node, pieces, true)
	if pieces.is_empty():
		return {}
	var inv := into.get_global_transform().affine_inverse()
	var r := _obj_rect(pieces.map(func(pc): return {"pts": inv * (pc["pts"] as PackedVector2Array), "col": pc["col"]}))
	return {"src": [_normalize(pieces)], "height": maxf(r.size.y, 0.01)}

## VOLUMEN 3D de un texto en curva: UN solo trazo que pinta todos los pasos
## (antes, 61 trazos con sus 61 copias de las letras: 122 nodos y 52 MB por
## fusión). Meta: {base: color del lateral, end: color final,
## steps: [[Transform2D, t, opacidad], …]}. Las letras son las de la cara.
const TINT := &"_vol_tint"

static func vol_face(l: Node) -> Line2D:
	if l.get_parent():
		for c in l.get_parent().get_children():
			if c is Line2D and c.has_meta("_blend_end"):
				return c
	return null

## Piezas de cada paso: [{xf, op, pcs: [{pts, col}]}], en el espacio del volumen.
static func vol_pieces(l: Line2D) -> Array:
	var f := vol_face(l)
	if f == null:
		return []
	var B = load("res://script_gdscript/shapes/blend.gd")
	var bo: Dictionary = f.get_meta("brush_obj", {})
	var tint: Dictionary = l.get_meta(TINT)
	var pcs := placed(l, from_data(bo.get("src", [])), bo.get("params", {}))
	var out: Array = []
	for s in tint["steps"]:
		out.append({"xf": s[0], "op": s[2], "pcs": pcs.map(func(p) -> Dictionary:
			return {"pts": p["pts"], "col": B.tint_col(p["col"], tint["base"], tint["end"], s[1])})})
	return out

## ¿Es un texto en trazado (un trazo enlazado a su texto)?
static func is_linked(n) -> bool:
	return is_instance_valid(n) and n is Line2D and n.has_meta("brush_ref")

## Letras de un texto en trazado como polígonos simples, en local del trazo.
static func letter_polys(line: Line2D) -> Array:
	var bo: Dictionary = line.get_meta("brush_obj", {})
	return placed(line, pieces_of(bo.get("src", [])), bo.get("params", {})).map(func(o) -> PackedVector2Array: return o["pts"])

## Contornos de las figuras de un trazo POR DONDE SE VEN: con sus efectos de forma
## y los de su grupo (onda, espejo, repetir…: un eje por copia). Antes la sombra,
## la selección y el SVG usaban el trazo sin deformar.
static func placed(line: Line2D, src: Array, params: Dictionary) -> Array:
	var R = load("res://script_gdscript/shapes/brush_stroke_render.gd")
	var out: Array = []
	for a in (R.fx_axes(line) if R.has_fx(line) else [line.points]):
		var ax: Array = R.centerline(line, a)
		out.append_array(outlines(ax[0], ax[1], src, params))
	return out

## Colocación del trazado respecto al texto cuando ya NO están juntos (el texto
## entró en una máscara, un grupo o una fusión): conserva su curva.
static func ref_rel(line: Node) -> Variant:
	var r = (line.get_meta("brush_ref", {}) as Dictionary).get("rel")
	if r is Array and (r as Array).size() == 6:
		return Transform2D(Vector2(r[0], r[1]), Vector2(r[2], r[3]), Vector2(r[4], r[5]))
	return null

const LINE_META := &"_linked_line"   # en el texto original: id de su trazo (no se guarda)

## Texto en trazado visible que sale del texto original `src`, o null.
static func line_of_source(src) -> Line2D:
	if not is_instance_valid(src) or not src.has_meta(LINE_META):
		return null
	var l = instance_from_id(int(src.get_meta(LINE_META)))
	if not is_linked(l) or not l.is_inside_tree() or l.get_parent() == null:
		return null
	# recién metido en una fusión o un grupo, su ruta aún es la vieja (se pone al
	# día en el siguiente fotograma): Capas volvía a enseñar el texto original
	var r = l.get_node_or_null("StrokeRender")
	if r and r.get("_ref_nodes") is Dictionary and r._ref_nodes.get("source") == src:
		return l
	if l.get_parent().get_node_or_null(NodePath(String((l.get_meta("brush_ref") as Dictionary).get("source", "")))) != src:
		return null
	return l

## Capas metidas dentro de `n` (sin sus piezas internas de dibujo).
static func inner_layers(n: Node) -> Array:
	return n.get_children().filter(func(c) -> bool: return c is Node2D and not c.has_meta(&"_vectopen_internal") \
		and not String(c.name).begins_with("_") and not (String(c.name) in [OWN, "StrokeRender", "TextFxBack", "TextFxFront", "TextFxTop", "VectorRichText"]) \
		and (c is VectorShape or c is Line2D or c is Path2D or c is Polygon2D or c is Sprite2D or c.has_meta("shape_type")))

## Pasa las capas (y el recorte) del texto original al que se ve, o al revés.
## `follow`: lo de dentro sigue a las letras (al soltar la curva el texto vuelve
## a su sitio; el contenido se quedaba atrás y ya no se veía en las letras).
static func move_layers(from: Node2D, to: Node2D, follow: bool = false) -> void:
	var kids := inner_layers(from)
	if kids.is_empty():
		return
	var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	var mode: String = MM.mode_of(from)
	var by := letters_rect(to).get_center() - letters_rect(from).get_center() if follow else Vector2.ZERO
	for k in kids:
		k.reparent(to, true)
		k.global_position += by
		if k is VectorShape:
			k.doc_position = DVec2.from_v2(k.position)
	if mode != "":
		MM.apply(from, "")
		MM.apply(to, mode)

## Caja global de las letras de un texto, normal o en trazado.
static func letters_rect(n: Node2D) -> Rect2:
	var ps: Array = []
	if is_linked(n):
		var xf := n.get_global_transform()
		for q in letter_polys(n):
			ps.append({"pts": xf * (q as PackedVector2Array)})
	else:
		_collect(n, ps, true)
	return _obj_rect(ps) if not ps.is_empty() else Rect2(n.global_position, Vector2.ZERO)

## ¿Tienen contorno las letras de este texto en trazado?
static func has_edge(line: Node) -> bool:
	for obj in (line.get_meta("brush_obj", {}) as Dictionary).get("src", []):
		for pc in obj:
			if (pc as Dictionary).has("e"):
				return true
			break   # el contorno de cada letra va antes que su relleno
	return false

# ── aspecto (no destructivo) ─────────────────────────────────────────────────
const _LOOK := ["opacity", "blend_mode", "effects", "filters", "custom_shader"]

## Todo lo aplicado a `n` que no es su forma: patrones, efectos, shader…
static func look_of(n: Node2D) -> Dictionary:
	var ic := n.get_node_or_null("/root/InspectorCore")
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var d := {"fill": P.fill_of(n, "fill").duplicate(true), "stroke": P.fill_of(n, "stroke").duplicate(true),
		"mat": String(n.get_meta("vector_material_id", ""))}
	if ic:
		for k in _LOOK:
			var v = ic._read(n, k)
			d[k] = v.duplicate(true) if v is Array or v is Dictionary else v
	return d

## Pone en `n` el aspecto `d` (al poner un texto en una curva o soltarlo no se
## pierde nada: antes se quedaba en el objeto que desaparecía).
static func set_look(n: Node2D, d: Dictionary) -> void:
	var ic := n.get_node_or_null("/root/InspectorCore")
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var now := look_of(n)
	for s in ["fill", "stroke"]:
		if d[s] == now[s]:
			continue
		if (d[s] as Dictionary).is_empty():
			P.clear(n, s)
		else:
			P.apply(n, String(d[s]["id"]), d[s], s)
	if ic:
		for k in _LOOK:
			if d.get(k) != null and d[k] != now.get(k):
				ic._write(n, k, d[k])
	if d["mat"] != now["mat"]:
		var VM = load("res://script_gdscript/shapes/vector_material.gd")
		if d["mat"] == "":
			VM.clear(n)
		else:
			VM.assign(n, d["mat"], n.get_tree().get_first_node_in_group("_vectopen_canvas"))

## `nodes` + los textos originales ocultos de los textos en trazado que haya
## (borrar el texto visible borra también el suyo).
## También los de los textos en trazado que haya DENTRO (un grupo, una fusión):
## al borrar la fusión su texto oculto se quedaba suelto en Capas.
static func with_sources(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		if is_instance_valid(n):
			for l in ([n] if is_linked(n) else n.find_children("*", "Line2D", true, false).filter(is_linked)):
				var s := _source_node(l)
				if s != null and not s.visible and not n.is_ancestor_of(s) and line_of_source(s) == l and not (s in nodes) and not (s in out):
					out.append(s)
		out.append(n)
	return out

static func _source_node(l: Node) -> Node2D:
	if l.get_parent() == null:
		return l.get_node_or_null(OWN) as Node2D
	return l.get_parent().get_node_or_null(NodePath(String((l.get_meta("brush_ref") as Dictionary).get("source", "")))) as Node2D

# ── copias ───────────────────────────────────────────────────────────────────
## Una COPIA de un texto en trazado lleva su propio texto, oculto y dentro de
## ella (compartía el del original: editar una cambiaba las dos).
const OWN := "Texto original"
const PATH_COPY := &"_path_copy"   # id del trazado copiado a la vez

static func own_copies(orig: Node, clone: Node) -> void:
	var list: Array = [orig] if is_linked(orig) else orig.find_children("*", "Line2D", true, false).filter(is_linked)
	for o in list:
		var c: Node = clone if o == orig else clone.get_node_or_null(orig.get_path_to(o))
		if c == null:
			continue
		# la copia ya trae las letras exactas: no hace falta releer su texto
		if o.has_meta("brush_obj"):
			c.set_meta("brush_obj", o.get_meta("brush_obj"))
		var r = c.get_node_or_null("StrokeRender")
		if r:
			r.fresh_copy = true
		if o.get_parent() != null and not o.has_node(OWN):
			embed(o, c, orig)

## Copia el texto de `o` dentro de `c` (copia de `o`). `whole`: lo copiado; si
## ya contiene el texto, no hace falta.
static func embed(o: Line2D, c: Line2D, whole: Node = null) -> void:
	var src := _source_node(o)
	if src == null or c.has_node(OWN) or (whole != null and whole != o and whole.is_ancestor_of(src)):
		return
	var s: Node2D = src.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
	load("res://script_gdscript/text/text_core.gd").resync_texts(s)
	if s.has_meta(LINE_META):
		s.remove_meta(LINE_META)
	s.name = OWN
	s.visible = false
	c.add_child(s)
	var ref: Dictionary = (o.get_meta("brush_ref") as Dictionary).duplicate()
	ref["source"] = String(c.name) + "/" + OWN
	var path := o.get_parent().get_node_or_null(NodePath(String(ref.get("path", "")))) as Node2D
	# sigue la forma de la misma curva, pero en su propio sitio
	if path != null and not ref.has("rel") and (whole == null or whole == o or not whole.is_ancestor_of(path)):
		var r: Transform2D = o.global_transform.affine_inverse() * path.global_transform
		ref["rel"] = [r.x.x, r.x.y, r.y.x, r.y.y, r.origin.x, r.origin.y]
	c.set_meta("brush_ref", ref)

## Copiados a la vez el texto y su curva: cada copia va con la suya.
## `pairs`: [[original, copia], …]
static func pair_paths(pairs: Array) -> void:
	for p in pairs:
		if not is_linked(p[0]):
			continue
		var path: Node = null
		if p[0].has_meta(PATH_COPY):
			path = instance_from_id(int(p[0].get_meta(PATH_COPY)))
		elif p[0].get_parent():
			path = p[0].get_parent().get_node_or_null(NodePath(String((p[0].get_meta("brush_ref") as Dictionary).get("path", ""))))
		if p[1].has_meta(PATH_COPY):
			p[1].remove_meta(PATH_COPY)
		for q in pairs:
			if path != null and q[0] == path:
				p[1].set_meta(PATH_COPY, q[1].get_instance_id())

## Rehace un texto en trazado (u otro trazo enlazado) a partir de sus objetos
## fuente: el texto (contenido, formato) y el trazado (forma, posición).
## true si cambió algo.
static func refresh_ref(line: Line2D, with_source: bool = true) -> bool:
	var ref: Dictionary = line.get_meta("brush_ref", {})
	var parent := line.get_parent() as Node2D
	if ref.is_empty() or parent == null:
		return false
	var src_node := parent.get_node_or_null(NodePath(String(ref.get("source", ""))))
	var path_node := parent.get_node_or_null(NodePath(String(ref.get("path", ""))))
	if src_node == null or (path_node == null and not with_source):
		return false
	# En el espacio del PROPIO trazo: si se mueve (y lleva consigo su
	# trazado), las letras no se desplazan dos veces.
	# (sin su trazado —borrado— conserva la curva y se puede seguir editando)
	var rep := bool(((line.get_meta("brush_obj", {}) as Dictionary).get("params", {}) as Dictionary).get("repeat", true))
	var pts := path_points(path_node, line, ref_rel(line), rep) if path_node != null else line.points
	if pts.size() < 2:
		return false
	if not rep:
		_to_guide(line, ref, path_node, pts)
	# solo redondeo (la misma curva vista desde el sitio de un clon): no es un
	# cambio, y así todos los clones comparten la misma forma
	if _same_curve(line.points, pts):
		pts = line.points
	if not with_source:
		# solo se movió / cambió la curva: recolocar, sin releer las letras
		if line.points == pts:
			return false
		line.points = pts
		return true
	var so := source_of(src_node, src_node.get_parent() as Node2D)
	if so.is_empty():
		return false
	var bo: Dictionary = line.get_meta("brush_obj", {}).duplicate()
	bo["src"] = to_data(so["src"])
	line.set_meta("brush_obj", bo)
	line.width = float(so["height"])
	line.points = pts
	return true

static func _same_curve(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if absf(a[i].x - b[i].x) > 0.004 or absf(a[i].y - b[i].y) > 0.004:
			return false
	return true

## Cada objeto normalizado (centro 0,0 y lado mayor 1).
static func _normalize_all(src: Array) -> Array:
	var out: Array = []
	for o in src:
		out.append(_normalize(o))
	return out

## Centro (0,0) y lado mayor 1.
static func _normalize(pieces: Array) -> Array:
	var r := Rect2()
	var first := true
	for pc in pieces:
		for q in pc["pts"]:
			if first:
				r = Rect2(q, Vector2.ZERO)
				first = false
			else:
				r = r.expand(q)
	var c := r.get_center()
	var s := maxf(maxf(r.size.x, r.size.y), 0.000001)
	var out: Array = []
	for pc in pieces:
		var p := PackedVector2Array()
		for q in pc["pts"]:
			p.append((q - c) / s)
		var np := {"pts": p, "col": pc["col"]}
		if pc.has("g"):
			np["g"] = pc["g"]
		if pc.has("e"):
			np["e"] = 1   # contorno de la letra (no su relleno)
		out.append(np)
	return out

## Triángulos de cada pieza (una vez por fuente).
static func _triangulate(src: Array) -> Array:
	var out: Array = []
	for obj in src:
		var tri_obj: Array = []
		for pc in obj:
			var pts: PackedVector2Array = pc["pts"]
			var idx := Geometry2D.triangulate_polygon(pts)
			if idx.is_empty():
				# polígono que se corta: se descompone en convexos
				for cv in Geometry2D.decompose_polygon_in_convex(pts):
					var ci := Geometry2D.triangulate_polygon(cv)
					if not ci.is_empty():
						tri_obj.append({"pts": cv, "idx": ci, "col": pc["col"]})
				continue
			tri_obj.append({"pts": pts, "idx": idx, "col": pc["col"]})
		out.append(tri_obj)
	return out

## Generador reproducible (sin tocar el aleatorio global).
static func _rand(rnd_seed: int, i: int, k: int) -> float:
	var h := hash([rnd_seed, i, k])
	return float(h & 0xFFFFFF) / float(0xFFFFFF)

## Estampas a lo largo del eje. `pts` eje, `half` medio grosor por punto
## (tamaño de la estampa = 2·half, con la presión). Devuelve
## {points, indices, colors, stamps} (stamps = nº de estampas).
static func build(pts: PackedVector2Array, half: PackedFloat32Array, src: Array, params: Dictionary = {}) -> Dictionary:
	var m := {"points": PackedVector2Array(), "indices": PackedInt32Array(), "colors": PackedColorArray(), "stamps": 0}
	var n := pts.size()
	if n == 0 or src.is_empty() or half.size() < n:
		return m
	var pr := DEFAULTS.duplicate()
	pr.merge(params, true)
	if String(pr["mode"]) == "pattern" and n >= 2:
		return build_pattern(pts, half, src, pr)
	var tris := _triangulate(src)
	var verts: PackedVector2Array = m["points"]
	var idx: PackedInt32Array = m["indices"]
	var cols: PackedColorArray = m["colors"]
	var lay := _stamp_layout(pts, half, tris.size(), pr)
	for st in lay:
		var xf: Transform2D = st["xf"]
		for pc in tris[int(st["oi"])]:
			var base := verts.size()
			for q in pc["pts"]:
				verts.append(xf * q)
				cols.append(pc["col"])
			for t in pc["idx"]:
				idx.append(base + t)
	m["points"] = verts
	m["indices"] = idx
	m["colors"] = cols
	m["stamps"] = lay.size()
	return m

## Dónde va cada estampa: [{xf: Transform2D (figura normalizada → eje), oi}]
## repartidas por LONGITUD DE ARCO; separación según el tamaño en cada sitio.
static func _stamp_layout(pts: PackedVector2Array, half: PackedFloat32Array, n_objs: int, pr: Dictionary) -> Array:
	var out: Array = []
	var n := pts.size()
	var cum := _cum(pts)
	var total := cum[n - 1]
	var rnd_seed := int(pr["seed"])
	var spacing := maxf(float(pr["spacing"]), 0.05)
	var d := 0.0
	var j := 0
	var s_i := 0
	while d <= total + 0.0001 and s_i < 20000:
		while j < n - 2 and cum[j + 1] < d:
			j += 1
		var j2 := mini(j + 1, n - 1)
		var seg := maxf(cum[j2] - cum[j], 0.000001)
		var f := clampf((d - cum[j]) / seg, 0.0, 1.0)
		var c := pts[j].lerp(pts[j2], f)
		var size := 2.0 * lerpf(half[j], half[j2], f)
		var dir := (pts[j2] - pts[j]).normalized() if j2 != j else Vector2.RIGHT
		if dir == Vector2.ZERO:
			dir = Vector2.RIGHT
		var sz := maxf(size * (1.0 + float(pr["size_jitter"]) * (_rand(rnd_seed, s_i, 1) * 2.0 - 1.0)), 0.0)
		var ang := dir.angle() if bool(pr["rotate"]) else 0.0
		ang += deg_to_rad(float(pr["angle_jitter"])) * (_rand(rnd_seed, s_i, 2) * 2.0 - 1.0)
		var normal := Vector2(-dir.y, dir.x)
		var pos := c + normal * size * float(pr["scatter"]) * (_rand(rnd_seed, s_i, 3) * 2.0 - 1.0)
		out.append({"xf": Transform2D(ang, Vector2(sz, sz), 0.0, pos), "oi": _pick(n_objs, s_i, rnd_seed, pr)})
		s_i += 1
		d += maxf(size * spacing, total / 5000.0 + 0.0001)
	return out

static func _pick(n_objs: int, i: int, rnd_seed: int, pr: Dictionary) -> int:
	if n_objs <= 1:
		return 0
	if String(pr["multi"]) == "random":
		return int(_rand(rnd_seed, i, 4) * n_objs) % n_objs
	return i % n_objs

static func _cum(pts: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	cum.resize(pts.size())
	for i in range(1, pts.size()):
		cum[i] = cum[i - 1] + pts[i].distance_to(pts[i - 1])
	return cum

# ── Pincel de PATRÓN: la figura se dobla siguiendo la curva ─────────────────
const STRIPS_PER_TILE := 24

## Rectángulo de la figura y su proporción (largo / alto).
static func _obj_rect(obj: Array) -> Rect2:
	var r := Rect2()
	var first := true
	for pc in obj:
		for q in pc["pts"]:
			if first:
				r = Rect2(q, Vector2.ZERO)
				first = false
			else:
				r = r.expand(q)
	return r

## Figura en espacio de TESELA: u a lo largo (0..aspecto, en altos de la
## figura) y v a lo ancho (-0,5..0,5).
static func _to_tile(obj: Array) -> Dictionary:
	var r := _obj_rect(obj)
	var h := maxf(r.size.y, 0.000001)
	var aspect := maxf(r.size.x / h, 0.02)
	var polys: Array = []
	for pc in obj:
		var poly := PackedVector2Array()
		for q in pc["pts"]:
			poly.append(Vector2((q.x - r.position.x) / h, (q.y - r.get_center().y) / h))
		polys.append({"pts": poly, "col": pc["col"], "g": int(pc.get("g", -1)), "e": int(pc.get("e", 0)), "r": _obj_rect([{"pts": poly}])})
	return {"aspect": aspect, "polys": polys}

## Tesela cortada en franjas finas en u y triangulada: al llevarla a la
## curva sus bordes se doblan. {aspect, pieces: [{pts, idx, col}]}
static func _tile(obj: Array) -> Dictionary:
	var t := _to_tile(obj)
	var aspect: float = t["aspect"]
	var strip_w := aspect / float(STRIPS_PER_TILE)
	var pieces: Array = []
	for pc in t["polys"]:
		for si in STRIPS_PER_TILE:
			var x0 := si * strip_w - (0.0001 if si == 0 else 0.0)
			var x1 := (si + 1) * strip_w + (0.0001 if si == STRIPS_PER_TILE - 1 else 0.0)
			var strip := PackedVector2Array([Vector2(x0, -1.0), Vector2(x1, -1.0), Vector2(x1, 1.0), Vector2(x0, 1.0)])
			# El corte puede dejar contornos y HUECOS (letras como la «o»):
			# relleno par-impar con los huecos puenteados (antes el hueco se
			# descartaba y la letra salía rellena).
			var cuts := Geometry2D.intersect_polygons(pc["pts"], strip)
			if cuts.is_empty():
				continue
			var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
			for cut in SG.evenodd_fill(cuts):
				var sub := _subdivide(cut, strip_w * 0.5)
				var idx := Geometry2D.triangulate_polygon(sub)
				if idx.is_empty():
					idx = Geometry2D.triangulate_polygon(cut)
					sub = cut
				if not idx.is_empty():
					pieces.append({"pts": sub, "idx": idx, "col": pc["col"], "e": pc["e"]})
	return {"aspect": aspect, "pieces": pieces}

## Plan B para triangular un contorno difícil: cortarlo en franjas finas
## (relleno par-impar en cada una) y triangular cada trozo.
static func _strip_tris(pc: Dictionary, n_strips: int = 16) -> Array:
	var out: Array = []
	var r := _obj_rect([pc])
	var w := maxf(r.size.x, 0.000001) / float(n_strips)
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	for si in n_strips:
		var x0 := r.position.x + si * w - 0.0001
		var x1 := r.position.x + (si + 1) * w + 0.0001
		var strip := PackedVector2Array([Vector2(x0, r.position.y - 1.0), Vector2(x1, r.position.y - 1.0), Vector2(x1, r.end.y + 1.0), Vector2(x0, r.end.y + 1.0)])
		var cuts := Geometry2D.intersect_polygons(pc["pts"], strip)
		for cut in SG.evenodd_fill(cuts):
			var idx := Geometry2D.triangulate_polygon(cut)
			if not idx.is_empty():
				out.append({"pts": cut, "idx": idx, "col": pc["col"]})
	return out

## Parte los lados largos (para que se doblen al seguir la curva).
static func _subdivide(poly: PackedVector2Array, max_len: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		out.append(a)
		var k := int(a.distance_to(b) / maxf(max_len, 0.0001))
		for j in range(1, k + 1):
			out.append(a.lerp(b, float(j) / float(k + 1)))
	return out

## Reparto de teselas a lo largo del eje (encajan justas de principio a fin)
## y normales suavizadas: lo comparten la malla y «convertir en figuras».
static func _pattern_ctx(pts: PackedVector2Array, half: PackedFloat32Array, aspects: Array, pr: Dictionary) -> Dictionary:
	var n := pts.size()
	var cum := _cum(pts)
	var total := cum[n - 1]
	var nrm := PackedVector2Array()
	nrm.resize(n)
	for i in n:
		var d0 := (pts[i] - pts[i - 1]).normalized() if i > 0 else (pts[1] - pts[0]).normalized()
		var d1 := (pts[i + 1] - pts[i]).normalized() if i < n - 1 else d0
		var t := (d0 + d1).normalized()
		if t == Vector2.ZERO:
			t = d1
		nrm[i] = Vector2(-t.y, t.x)
	var hmax := 0.0
	for hh in half:
		hmax = maxf(hmax, hh)
	var gap := maxf(maxf(float(pr["spacing"]), 0.05) - 1.0, 0.0)   # 1,1 → 10 % de hueco
	var n_obj := aspects.size()
	var sp := clampi(int(pr.get("start_piece", -1)), -1, n_obj - 1)
	var ep := clampi(int(pr.get("end_piece", -1)), -1, n_obj - 1)
	var cp := clampi(int(pr.get("corner_piece", -1)), -1, n_obj - 1)
	# Lateral: las figuras que no son de inicio / final / esquina.
	var sides := PackedInt32Array()
	for k in n_obj:
		if k != sp and k != ep and k != cp:
			sides.append(k)
	if sides.is_empty():
		sides.append(0)
	var nominal := float(aspects[sides[0]]) * 2.0 * hmax * (1.0 + gap)
	var count := clampi(int(round(total / maxf(nominal, 0.0001))), 1, 4000)
	var seg_len := total / float(count)
	var start := 0.0
	if not bool(pr.get("repeat", true)):
		# UNA copia a su tamaño natural (texto en trazado), alineada y
		# desplazada a lo largo del trazado; sin hueco.
		count = 1
		gap = 0.0
		seg_len = float(aspects[0]) * 2.0 * hmax
		var r := _span_of(pr, pts, total)
		if not _is_rigid(pr) and bool(pr.get("baseline", false)) and seg_len > r.y - r.x and r.y > r.x:
			var k0 := (r.y - r.x) / seg_len   # deformado con la curva: también cabe
			seg_len *= k0
			half = _scaled(half, k0)
		start = r.x + (r.y - r.x - seg_len) * clampf(float(pr.get("align", 0.0)), 0.0, 1.0) + float(pr.get("offset", 0.0)) * total
	var order := PackedInt32Array()
	for ti in count:
		order.append(sides[_pick(sides.size(), ti, int(pr["seed"]), pr)])
	var starts := PackedFloat32Array()
	var lens := PackedFloat32Array()
	if count > 1 and bool(pr.get("repeat", true)):
		if cp >= 0:
			# Pieza de esquina CENTRADA en cada giro (como Illustrator): el trazo
			# se parte en tramos entre esquinas y en cada tramo las teselas
			# laterales se reparten por igual; la de esquina ocupa
			# [giro − L/2, giro + L/2], con su centro justo en el giro.
			var corner_len := float(aspects[cp]) * 2.0 * hmax * (1.0 + gap)
			var cs: Array = []
			var last_end := 0.0
			for s_c in _corners(pts, cum, seg_len / 3.0, float(pr.get("corner_angle", 45.0))):
				if s_c - corner_len * 0.5 >= last_end and s_c + corner_len * 0.5 <= total:
					cs.append(s_c)
					last_end = s_c + corner_len * 0.5
			if not cs.is_empty():
				order = PackedInt32Array()
				var cursor := 0.0
				var side_i := 0
				for c in cs + [-1.0]:
					var sec_end: float = total if c < 0.0 else c - corner_len * 0.5
					var span := sec_end - cursor
					if span > 0.001:
						var k := maxi(1, int(round(span / maxf(nominal, 0.0001))))
						for j in k:
							starts.append(cursor + span * j / k)
							lens.append(span / k)
							order.append(sides[_pick(sides.size(), side_i, int(pr["seed"]), pr)])
							side_i += 1
					if c >= 0.0:
						starts.append(c - corner_len * 0.5)
						lens.append(corner_len)
						order.append(cp)
						cursor = c + corner_len * 0.5
				count = starts.size()
		if sp >= 0:
			order[0] = sp
		if ep >= 0:
			order[count - 1] = ep
	var loop := not bool(pr.get("repeat", true)) and _is_loop(pts)
	if loop:   # unión del trazado cerrado: la misma dirección a los dos lados
		var nn := (nrm[0] + nrm[n - 1]).normalized()
		if nn != Vector2.ZERO:
			nrm[0] = nn
			nrm[n - 1] = nn
	return {"pts": pts, "half": half, "cum": cum, "nrm": nrm, "total": total, "loop": loop,
		"count": count, "seg_len": seg_len, "gap": gap, "order": order, "start": start,
		"starts": starts, "lens": lens,
		"flip": -1.0 if bool(pr.get("flip", false)) else 1.0,
		"vshift": -0.5 if bool(pr.get("baseline", false)) else 0.0}

## Distancias (a lo largo del trazado) de sus ESQUINAS: puntos donde la
## dirección gira más de `deg` grados entre `w` antes y `w` después (así un
## giro hecho en varias muestras cuenta como una sola esquina y una curva
## suave no cuenta). Una por racha: la del giro máximo.
static func _corners(pts: PackedVector2Array, cum: PackedFloat32Array, w: float, deg: float) -> Array:
	var out: Array = []
	var n := pts.size()
	var total := cum[n - 1]
	if n < 3 or w <= 0.0:
		return out
	var lim := deg_to_rad(deg)
	var best_s := -1.0
	var best_a := 0.0
	for i in range(1, n - 1):
		var s := cum[i]
		if s < w or s > total - w:
			continue
		var d_in := pts[i] - _point_at(pts, cum, s - w)
		var d_out := _point_at(pts, cum, s + w) - pts[i]
		var a := absf(d_in.angle_to(d_out)) if d_in.length() > 0.0001 and d_out.length() > 0.0001 else 0.0
		if a > lim:
			if a > best_a:
				best_a = a
				best_s = s
		elif best_s >= 0.0:
			out.append(best_s)
			best_s = -1.0
			best_a = 0.0
	if best_s >= 0.0:
		out.append(best_s)
	return out

static func _point_at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	var n := pts.size()
	if s <= 0.0:
		return pts[0]
	if s >= cum[n - 1]:
		return pts[n - 1]
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		@warning_ignore("integer_division")
		var mid := (lo + hi) / 2
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	var seg := cum[hi] - cum[lo]
	return pts[lo].lerp(pts[hi], (s - cum[lo]) / seg if seg > 0.0 else 0.0)

## Tramo [inicio, final] del trazado (en distancia) que ocupa una copia.
## En un trazado cerrado (`loop`) un final menor que el inicio cruza la unión.
static func range_of(pr: Dictionary, total: float, loop: bool = false) -> Vector2:
	var a := clampf(float(pr.get("start_at", 0.0)), 0.0, 1.0)
	var b := clampf(float(pr.get("end_at", 1.0)), 0.0, 1.0)
	if b < a and loop:
		b += 1.0
	elif b < a:
		var t := a
		a = b
		b = t
	return Vector2(a * total, b * total)

static func _is_loop(pts: PackedVector2Array) -> bool:
	return pts.size() > 3 and pts[0].distance_to(pts[pts.size() - 1]) < 0.05

static func _scaled(a: PackedFloat32Array, k: float) -> PackedFloat32Array:
	var out := a.duplicate()
	for i in out.size():
		out[i] *= k
	return out

## Trazado cerrado con solo el INICIO movido (o nada): el texto puede dar la
## vuelta entera desde ahí, como en Illustrator. Con el final también puesto,
## se respeta ese tramo. (`pr` ya orientado: con «reverse» los papeles cambian.)
static func _is_lap(pr: Dictionary, pts: PackedVector2Array) -> bool:
	if not _is_loop(pts):
		return false
	return float(pr.get("start_at", 0.0)) <= 0.001 if bool(pr.get("reverse", false)) else float(pr.get("end_at", 1.0)) >= 0.999

static func _span_of(pr: Dictionary, pts: PackedVector2Array, total: float) -> Vector2:
	var r := range_of(pr, total, _is_loop(pts) and not bool(pr.get("repeat", true)))
	if not _is_lap(pr, pts):
		return r
	return Vector2(r.y - total, r.y) if bool(pr.get("reverse", false)) else Vector2(r.x, r.x + total)

## Alturas (desde la línea base) a las que se mide el hueco entre dos letras.
const GAP_AT := [0.06, 0.2, 0.34, 0.48, 0.62]

## Borde izquierdo y derecho de cada letra a cada altura: grp["l"], grp["r"].
static func _profiles(groups: Array, polys: Array, base: float, top: float) -> void:
	var saved: Array = polys[0].get("_prof", []) if not polys.is_empty() else []
	if saved.size() == 3 and saved[0] == base and saved[1] == top and (saved[2] as Array).size() == groups.size():
		for i in groups.size():
			groups[i]["l"] = saved[2][i][0]
			groups[i]["r"] = saved[2][i][1]
		return
	for g in groups:
		var l := PackedFloat32Array()
		var r := PackedFloat32Array()
		for f in GAP_AT:
			var v := lerpf(base, top, f)
			var lo := INF
			var hi := -INF
			for i in g["polys"]:
				var p: PackedVector2Array = polys[i]["pts"]
				var q := p[p.size() - 1]
				for w in p:
					if (q.y <= v) != (w.y <= v):
						var u := q.x + (w.x - q.x) * (v - q.y) / (w.y - q.y)
						lo = minf(lo, u)
						hi = maxf(hi, u)
					q = w
			l.append(lo if lo != INF else float(g["u0"]))   # sin tinta ahí: su caja
			r.append(hi if hi != -INF else float(g["u1"]))
		g["l"] = l
		g["r"] = r
	if not polys.is_empty():
		polys[0]["_prof"] = [base, top, groups.map(func(g): return [g["l"], g["r"]])]

## Misma separación VISIBLE entre todas las letras que en el texto recto. Con
## la distancia a lo largo de la curva sola, por fuera de un círculo las anchas
## («C o») se abrían más que las estrechas, y en un rincón se pisaban.
static func _even_gaps(ctx: Dictionary, groups: Array, aspect: float, trk: float) -> void:
	var v := PackedFloat32Array()
	for f in GAP_AT:
		v.append(lerpf(float(ctx["v_base"]), float(ctx["v_top"]), f))
	var acc := 0.0   # corrección acumulada: la arrastran las siguientes
	for i in range(1, groups.size()):
		var a: Dictionary = groups[i - 1]
		var b: Dictionary = groups[i]
		var xa := _glyph_xf(ctx, 0, a, aspect)
		b["du"] = trk * i + acc
		# Separado de la curva, avanzar 1 por ella mueve la letra (R + d) / R:
		# se mide esa ganancia. Sin ella el ajuste se pasaba más en cada vuelta
		# y a 100 px de un círculo pequeño las letras acababan amontonadas.
		var dc := (float(b["u0"]) + float(b["u1"]) - float(a["u0"]) - float(a["u1"])) * 0.5
		for it in 8:
			var du0 := float(b["du"])
			var m0 := _gap_error(ctx, xa, a, b, v, trk, aspect)
			b["du"] = du0 + 0.02
			var m1 := _gap_error(ctx, xa, a, b, v, trk, aspect)
			var gain := clampf((m1.x - m0.x) / 0.02, 0.3, 12.0)
			var move := -m0.x / gain
			# …pero sin que lleguen a tocarse por el pie (o por arriba en un rincón)
			var floor_gap := m0.z * 0.55 if m0.z > 0.0 else m0.z
			move = clampf(maxf(move, (floor_gap - m0.y) / gain), -dc, dc * 2.0)
			b["du"] = maxf(du0 + move, float(a["du"]) + trk - dc * (1.0 - 0.3 / maxf(gain, 1.0)))
			if absf(float(b["du"]) - du0) < 0.001:
				break
		acc = float(b["du"]) - trk * i

## (error medio del hueco, hueco mínimo, hueco mínimo del texto recto)
static func _gap_error(ctx: Dictionary, xa: Transform2D, a: Dictionary, b: Dictionary, v: PackedFloat32Array, trk: float, aspect: float) -> Vector3:
	var xb := _glyph_xf(ctx, 0, b, aspect)
	var t := (xa.x.normalized() + xb.x.normalized())
	t = t.normalized() if t.length() > 0.2 else xb.x.normalized()
	var hu := maxf(xb.x.length(), 0.000001)
	var out := Vector3(0.0, INF, INF)
	for k in v.size():
		var flat: float = b["l"][k] - a["r"][k] + trk
		var cur := (xb * Vector2(b["l"][k], v[k]) - xa * Vector2(a["r"][k], v[k])).dot(t) / hu
		out.x += (cur - flat) / v.size()
		out.y = minf(out.y, cur)
		out.z = minf(out.z, flat)
	return out

## El texto NUNCA se sale de su trazado (antes seguía recto por la tangente y,
## en un círculo, se cruzaba con su principio). Si no cabe: letras más pequeñas
## o se ocultan las que sobran, según "overflow".
static func _keep_on_path(ctx: Dictionary, groups: Array, polys: Array, aspect: float, pr: Dictionary) -> Array:
	if groups.is_empty() or int(ctx["count"]) != 1 or bool(pr.get("repeat", true)) or not bool(pr.get("baseline", false)):
		return groups
	var total: float = ctx["total"]
	var pts: PackedVector2Array = ctx["pts"]
	var trk := float(pr.get("tracking", 0.0))
	var hide := String(pr.get("overflow", "fit")) == "hide"
	var r := _span_of(pr, pts, total)
	var avail := maxf(r.y - r.x, 0.001)
	var half: PackedFloat32Array = ctx["half"]
	var seg0 := float(ctx["seg_len"])
	var sh := float(ctx.get("vshift_px", 0.0))
	var v0 := float(ctx["vshift"]) - sh
	# vuelta entera: un hueco entre la última letra y la primera
	var gap := half[0] * 0.3 if _is_lap(pr, pts) else 0.0
	_profiles(groups, polys, float(ctx["v_base"]), float(ctx["v_top"]))
	var k := 1.0
	var n_all := groups.size()
	for it in 6:
		_even_gaps(ctx, groups, aspect, trk)
		var e := Vector2(INF, -INF)
		for g in groups:
			var hi := _s_free(ctx, 0, float(g["u1"]) + float(g["du"]), aspect)
			if hide and e.y > -INF and hi - e.x + gap > avail + 0.01:
				groups = groups.slice(0, groups.find(g))
				break
			e.x = minf(e.x, _s_free(ctx, 0, float(g["u0"]) + float(g["du"]), aspect))
			e.y = maxf(e.y, hi)
		var need := e.y - e.x
		var ratio := avail / maxf(need + gap * k, 0.001)
		var k2 := clampf(k * ratio, 0.01, 1.0)
		var over := ratio < 0.9999
		if over or (k < 1.0 and ratio > 1.004):
			ctx["start"] = float(ctx["start"]) + (e.x - float(ctx["start"])) * (1.0 - k2 / k)
			k = k2
			ctx["seg_len"] = seg0 * k
			ctx["half"] = _scaled(half, k)
			ctx["vshift"] = v0 + sh / k   # la distancia al trazado no encoge
			e = Vector2(INF, -INF)
			for g in groups:
				e.x = minf(e.x, _s_free(ctx, 0, float(g["u0"]) + float(g["du"]), aspect))
				e.y = maxf(e.y, _s_free(ctx, 0, float(g["u1"]) + float(g["du"]), aspect))
			need = e.y - e.x
		var want := r.x + (avail - need) * clampf(float(pr.get("align", 0.0)), 0.0, 1.0) + float(pr.get("offset", 0.0)) * total
		if not bool(ctx.get("loop", false)):
			want = clampf(want, 0.0, maxf(total - need, 0.0))
		var dx := want - e.x
		ctx["start"] = float(ctx["start"]) + dx
		if not over and absf(dx) < 0.05:
			break
	ctx["fit"] = k
	ctx["hidden"] = n_all - groups.size()
	return groups

## Punto (u, v) de la tesela `ti` → curva: a la distancia s(u) y apartado
## v·grosor por la normal.
static func _warp(ctx: Dictionary, ti: int, q: Vector2, aspect: float) -> Vector2:
	var a := _axis_at(ctx, _s_of(ctx, ti, q.x, aspect))
	return a["p"] + a["n"] * (q.y + float(ctx.get("vshift", 0.0))) * 2.0 * float(a["h"])

## Distancia a lo largo del trazado de la coordenada u de la tesela `ti`.
static func _s_of(ctx: Dictionary, ti: int, u: float, aspect: float) -> float:
	var st: PackedFloat32Array = ctx.get("starts", PackedFloat32Array())
	if st.size() > ti:   # teselas de largo propio (pieza de esquina centrada)
		return st[ti] + clampf(u / aspect, 0.0, 1.0) * (ctx["lens"] as PackedFloat32Array)[ti] / (1.0 + float(ctx["gap"]))
	var seg_len: float = ctx["seg_len"]
	var body := seg_len / (1.0 + float(ctx["gap"]))
	return float(ctx.get("start", 0.0)) + ti * seg_len + clampf(u / aspect, 0.0, 1.0) * body

## Como _s_of pero sin limitar u a la tesela (letras con espaciado extra).
static func _s_free(ctx: Dictionary, ti: int, u: float, aspect: float) -> float:
	var st: PackedFloat32Array = ctx.get("starts", PackedFloat32Array())
	if st.size() > ti:
		return st[ti] + u / maxf(aspect, 0.000001) * (ctx["lens"] as PackedFloat32Array)[ti] / (1.0 + float(ctx["gap"]))
	var seg_len: float = ctx["seg_len"]
	var body := seg_len / (1.0 + float(ctx["gap"]))
	return float(ctx.get("start", 0.0)) + ti * seg_len + u / maxf(aspect, 0.000001) * body

## Letras de una tesela listas para colocar: agrupadas, con su espaciado
## extra ("du") y la línea base (mediana del pie de las letras: la «p» o la
## «g» bajan, pero no mueven la base). Ajusta ctx: base y alineación.
## Caja de una pieza preparada (guardada al prepararla).
static func _poly_rect(p: Dictionary) -> Rect2:
	return p["r"] if p.has("r") else _obj_rect([p])

static func _rigid_groups(ctx: Dictionary, polys: Array, aspect: float, pr: Dictionary) -> Array:
	# las letras del texto, en orden: una vez por texto (guardado en su 1.ª pieza)
	var groups: Array
	if not polys.is_empty() and polys[0].has("_groups"):
		groups = (polys[0]["_groups"] as Array).map(func(g): return g.duplicate())
	else:
		groups = _glyph_groups(polys)
		groups.sort_custom(func(a, b): return a["u0"] < b["u0"])
		if not polys.is_empty():
			polys[0]["_groups"] = groups.map(func(g): return g.duplicate())
	var trk := float(pr.get("tracking", 0.0))
	var bottoms: Array = []
	for k in groups.size():
		var grp: Dictionary = groups[k]
		grp["du"] = trk * k
		var bot := -INF
		for i in grp["polys"]:
			bot = maxf(bot, _poly_rect(polys[i]).end.y)
		bottoms.append(bot)
	if bool(pr.get("baseline", false)) and not bottoms.is_empty():
		bottoms.sort()
		@warning_ignore("integer_division")
		var base := float(bottoms[(bottoms.size() - 1) / 2])
		var top := 0.0
		for i in polys.size():
			top = minf(top, _poly_rect(polys[i]).position.y)
		ctx["v_base"] = base
		ctx["v_top"] = top
		match String(pr.get("valign", "baseline")):
			"top": ctx["vshift"] = -top                     # cuelga: la parte de arriba toca el trazo
			"center": ctx["vshift"] = -(top + base) * 0.5   # centrado en el trazo
			_: ctx["vshift"] = -base
		# "shift": distancia entre el texto y el trazado (hacia el lado de las letras)
		var half: PackedFloat32Array = ctx["half"]
		if half.size() > 0 and absf(float(pr.get("shift", 0.0))) > 0.0:
			ctx["vshift_px"] = (1.0 if String(pr.get("valign", "baseline")) == "top" else -1.0) \
				* float(pr["shift"]) / maxf(half[0] * 2.0, 0.0001)
			ctx["vshift"] = float(ctx["vshift"]) + float(ctx["vshift_px"])
	if int(ctx["count"]) == 1 and groups.size() > 1 and absf(trk) > 0.0:
		var body := float(ctx["seg_len"]) / (1.0 + float(ctx["gap"]))
		var extra := trk * (groups.size() - 1) / maxf(aspect, 0.000001) * body
		ctx["start"] = float(ctx["start"]) - extra * clampf(float(pr.get("align", 0.0)), 0.0, 1.0)
	return _keep_on_path(ctx, groups, polys, aspect, pr)

## Tramo que ocupa el texto (una copia) a lo largo del trazado: Vector2(s0, s1)
## en distancia, y el tramo permitido. Para los tiradores del lienzo.
static func text_span(pts0: PackedVector2Array, half0: PackedFloat32Array, src: Array, params: Dictionary) -> Dictionary:
	var pr0 := DEFAULTS.duplicate()
	pr0.merge(params, true)
	if src.is_empty() or pts0.size() < 2:
		return {}
	var rv := _oriented(pts0, half0, pr0)
	var pts: PackedVector2Array = rv[0]
	var half: PackedFloat32Array = rv[1]
	var pr: Dictionary = rv[2]
	var t := _to_tile(src[0])
	var ctx := _pattern_ctx(pts, half, [t["aspect"]], pr)
	var asp := float(t["aspect"])
	var groups := _rigid_groups(ctx, t["polys"], asp, pr)
	var a := INF
	var b := -INF
	for grp in groups:
		a = minf(a, _s_free(ctx, 0, float(grp["u0"]) + float(grp["du"]), asp))
		b = maxf(b, _s_free(ctx, 0, float(grp["u1"]) + float(grp["du"]), asp))
	var total := float(ctx["total"])
	var tx := Vector2(total - b, total - a) if bool(pr0.get("reverse", false)) else Vector2(a, b)
	# Punto del texto que NO se mueve al alejarlo del trazado (su principio si va
	# al inicio, su final si va al final): ahí va el tirador de esa distancia.
	var an := lerpf(a, b, clampf(float(pr.get("align", 0.0)), 0.0, 1.0))
	var rg := range_of(pr0, total, bool(ctx["loop"]))
	var lap := _is_lap(pr, pts)
	if lap:   # vuelta entera: el final está donde el inicio
		rg.y = rg.x + total
	return {"text": tx, "range": rg, "lap": lap, "total": total, "loop": ctx["loop"],
		"anchor": total - an if bool(pr0.get("reverse", false)) else an,
		"fit": float(ctx.get("fit", 1.0)), "hidden": int(ctx.get("hidden", 0))}

## «Invertir dirección»: el trazado recorrido al revés. Inicio, final,
## alineación y desplazamiento se traducen para que sigan refiriéndose al
## trazado original (los tiradores no cambian de sitio). [pts, half, pr]
static func _oriented(pts: PackedVector2Array, half: PackedFloat32Array, pr: Dictionary) -> Array:
	if not bool(pr.get("reverse", false)):
		return [pts, half, pr]
	var p2 := PackedVector2Array()
	var h2 := PackedFloat32Array()
	for i in range(pts.size() - 1, -1, -1):
		p2.append(pts[i])
		h2.append(half[mini(i, half.size() - 1)])
	var r := pr.duplicate()
	r["start_at"] = 1.0 - clampf(float(pr.get("end_at", 1.0)), 0.0, 1.0)
	r["end_at"] = 1.0 - clampf(float(pr.get("start_at", 0.0)), 0.0, 1.0)
	r["align"] = 1.0 - clampf(float(pr.get("align", 0.0)), 0.0, 1.0)
	r["offset"] = -float(pr.get("offset", 0.0))
	return [p2, h2, r]

## Punto del eje a la distancia s: {p, n (normal, con «al otro lado»), h (medio
## grosor)}. Fuera del trazado sigue recto por la tangente del extremo.
static func _axis_at(ctx: Dictionary, s: float) -> Dictionary:
	var cum: PackedFloat32Array = ctx["cum"]
	var pts: PackedVector2Array = ctx["pts"]
	var nrm: PackedVector2Array = ctx["nrm"]
	var half: PackedFloat32Array = ctx["half"]
	var n := pts.size()
	var total: float = ctx["total"]
	if bool(ctx.get("loop", false)):   # trazado cerrado: da la vuelta
		s = fposmod(s, total)
	if s < 0.0 or s > total:
		# una copia que se sale del trazado: sigue recta por la tangente
		var e := 0 if s < 0.0 else n - 1
		var e2 := 1 if s < 0.0 else n - 2
		var tg := (pts[e] - pts[e2]).normalized() * (1.0 if s > total else -1.0)
		var over := (s - total) if s > total else -s
		return {"p": pts[e] + tg * over, "n": nrm[e] * float(ctx.get("flip", 1.0)), "h": half[e]}
	var j := clampi(cum.bsearch(s) - 1, 0, n - 2)
	var j2 := j + 1
	var f := clampf((s - cum[j]) / maxf(cum[j2] - cum[j], 0.000001), 0.0, 1.0)
	var no := nrm[j].lerp(nrm[j2], f).normalized() * float(ctx.get("flip", 1.0))
	return {"p": pts[j].lerp(pts[j2], f), "n": no, "h": lerpf(half[j], half[j2], f)}

# ── Letras rígidas (texto en trazado) ────────────────────────────────────────
static func _is_rigid(pr: Dictionary) -> bool:
	return bool(pr.get("rigid", not bool(pr.get("repeat", true))))

## Piezas de una tesela agrupadas por letra: [{u0, u1, polys: [índices]}].
## Con índice de letra ("g") se usa; si no (documentos antiguos), se agrupan
## las piezas que se solapan a lo largo (la «i» con su punto).
static func _glyph_groups(polys: Array) -> Array:
	var by_g := {}
	var loose: Array = []
	for i in polys.size():
		var pc: Dictionary = polys[i]
		var r := _poly_rect(pc)
		var it := {"u0": r.position.x, "u1": r.end.x, "polys": [i]}
		var g := int(pc.get("g", -1))
		if g < 0:
			loose.append(it)
		elif by_g.has(g):
			var e: Dictionary = by_g[g]
			e["u0"] = minf(e["u0"], it["u0"])
			e["u1"] = maxf(e["u1"], it["u1"])
			(e["polys"] as Array).append(i)
		else:
			by_g[g] = it
	loose.sort_custom(func(a, b): return a["u0"] < b["u0"])
	var merged: Array = []
	for it in loose:
		if not merged.is_empty() and it["u0"] < merged[-1]["u1"]:
			merged[-1]["u1"] = maxf(merged[-1]["u1"], it["u1"])
			(merged[-1]["polys"] as Array).append_array(it["polys"])
		else:
			merged.append(it)
	var out: Array = by_g.values()
	out.append_array(merged)
	return out

## Transformación rígida de una letra (u, v de la tesela → trazado): su
## centro sobre la curva y girada con la dirección media bajo la letra.
static func _glyph_xf(ctx: Dictionary, ti: int, grp: Dictionary, aspect: float) -> Transform2D:
	var u0: float = grp["u0"]
	var u1: float = grp["u1"]
	var uc := (u0 + u1) * 0.5
	var du := float(grp.get("du", 0.0))   # espaciado extra (tracking)
	var s0 := _s_free(ctx, ti, u0 + du, aspect)
	var s1 := _s_free(ctx, ti, u1 + du, aspect)
	var sc := _s_free(ctx, ti, uc + du, aspect)
	var a := _axis_at(ctx, sc)
	var t: Vector2 = _axis_at(ctx, s1)["p"] - _axis_at(ctx, s0)["p"]
	t = t.normalized() if t.length() > 0.000001 else Vector2(-a["n"].y, a["n"].x) * float(ctx.get("flip", 1.0))
	var nrm := Vector2(-t.y, t.x) * float(ctx.get("flip", 1.0))
	if nrm.dot(a["n"]) < 0.0:
		nrm = -nrm
	var hv := 2.0 * float(a["h"])                      # alto (v) en px
	var hu := (s1 - s0) / maxf(u1 - u0, 0.000001)      # largo (u) en px
	if u1 - u0 <= 0.000001:
		hu = hv
	var origin: Vector2 = a["p"] + nrm * float(ctx.get("vshift", 0.0)) * hv - t * uc * hu
	return Transform2D(t * hu, nrm * hv, origin)

## La figura repetida a lo largo del eje y DOBLADA con él. Grosor = 2·half.
static func build_pattern(pts: PackedVector2Array, half: PackedFloat32Array, src: Array, pr: Dictionary) -> Dictionary:
	var m := {"points": PackedVector2Array(), "indices": PackedInt32Array(), "colors": PackedColorArray(), "stamps": 0}
	if _cum(pts)[pts.size() - 1] <= 0.0001:
		return m
	if _is_rigid(pr):
		return _build_rigid(pts, half, src, pr)
	var tiles: Array = []
	var aspects: Array = []
	for obj in src:
		var t := _tile(obj)
		tiles.append(t)
		aspects.append(t["aspect"])
	var ctx := _pattern_ctx(pts, half, aspects, pr)
	var verts: PackedVector2Array = m["points"]
	var idx: PackedInt32Array = m["indices"]
	var cols: PackedColorArray = m["colors"]
	var edge := PackedByteArray()   # 1 = vértice del contorno de la letra
	for e in [1, 0]:   # los trazos, detrás de todas las letras
		for ti in int(ctx["count"]):
			var tile: Dictionary = tiles[(ctx["order"] as PackedInt32Array)[ti]]
			var asp := float(tile["aspect"])
			for pc in tile["pieces"]:
				if int(pc["e"]) != e:
					continue
				var base := verts.size()
				for q in pc["pts"]:
					verts.append(_warp(ctx, ti, q, asp))
					cols.append(pc["col"])
					edge.append(pc["e"])
				for t in pc["idx"]:
					idx.append(base + t)
	m["points"] = verts
	m["indices"] = idx
	m["colors"] = cols
	m["edge"] = edge
	m["stamps"] = int(ctx["count"])
	return m

## Letras preparadas y trianguladas, UNA vez por texto: al mover o cambiar la curva
## solo cambian de sitio (se rehacían las 18 letras en cada movimiento del ratón).
static var _TILES := {}   # firma → [letras, preparadas]

static func _tile_tris(obj: Array) -> Dictionary:
	var k := hash(obj)
	var e: Array = _TILES.get(k, [])
	if not e.is_empty() and e[0] == obj:
		return e[1]
	var t := _to_tile(obj)
	var tris: Array = []
	for pc in t["polys"]:
		var tp: Array = []
		var ti0 := Geometry2D.triangulate_polygon(pc["pts"])
		if ti0.is_empty():
			tp = _strip_tris(pc)   # contorno raro (letras con hueco puenteado)
		else:
			tp = [{"pts": pc["pts"], "idx": ti0, "col": pc["col"]}]
		tris.append(tp)
	t["tris"] = tris
	if _TILES.size() > 32:
		_TILES.clear()
	_TILES[k] = [obj, t]
	return t

## Patrón con letras rígidas: cada letra entera, girada con la curva.
static func _build_rigid(pts0: PackedVector2Array, half0: PackedFloat32Array, src: Array, pr0: Dictionary) -> Dictionary:
	var rv := _oriented(pts0, half0, pr0)
	var pts: PackedVector2Array = rv[0]
	var half: PackedFloat32Array = rv[1]
	var pr: Dictionary = rv[2]
	var m := {"points": PackedVector2Array(), "indices": PackedInt32Array(), "colors": PackedColorArray(), "stamps": 0}
	var tiles: Array = []
	var aspects: Array = []
	for obj in src:
		var t := _tile_tris(obj)
		tiles.append(t)
		aspects.append(t["aspect"])
	var ctx := _pattern_ctx(pts, half, aspects, pr)
	var verts: PackedVector2Array = m["points"]
	var idx: PackedInt32Array = m["indices"]
	var cols: PackedColorArray = m["colors"]
	var edge := PackedByteArray()   # 1 = vértice del contorno de la letra
	var seq := PackedInt32Array()   # qué piezas y en qué orden
	var put: Array = []   # letras colocadas: [figura, sitio, piezas]
	for ti in int(ctx["count"]):
		var tile: Dictionary = tiles[(ctx["order"] as PackedInt32Array)[ti]]
		var asp := float(tile["aspect"])
		for grp in _rigid_groups(ctx, tile["polys"], asp, pr):
			var gx := _glyph_xf(ctx, ti, grp, asp)
			put.append([(ctx["order"] as PackedInt32Array)[ti], gx, grp["polys"]])
	# TODOS los trazos detrás de TODAS las letras: letra a letra, el trazo grueso
	# de una tapaba a la de al lado (2026-12-23, usuario)
	for e in [1, 0]:
		for w in put:
			var tile: Dictionary = tiles[w[0]]
			var some := false
			for k in w[2]:
				if int(tile["polys"][k]["e"]) != e:
					continue
				some = true
				seq.append(k)
				for tp in tile["tris"][k]:
					verts.append_array(w[1] * (tp["pts"] as PackedVector2Array))
			if some:
				seq.append(-1 - int(w[0]))
	# triángulos, colores y contorno: los mismos mientras sean las mismas letras
	var first: Dictionary = tiles[0]
	var done: Array = first.get("joined", []) if tiles.size() == 1 else []
	if done.is_empty() or done[0] != seq:
		var base := 0
		var ks: Array = []
		for s in seq:
			if s >= 0:
				ks.append(s)
				continue
			var tile: Dictionary = tiles[-1 - s]
			for k in ks:
				for tp in tile["tris"][k]:
					var nv := (tp["pts"] as PackedVector2Array).size()
					var cc := PackedColorArray()
					cc.resize(nv)
					cc.fill(tp["col"])
					cols.append_array(cc)
					var ee := PackedByteArray()
					ee.resize(nv)
					ee.fill(int(tile["polys"][k]["e"]))
					edge.append_array(ee)
					for t in tp["idx"]:
						idx.append(base + t)
					base += nv
			ks.clear()
		done = [seq, idx, cols, edge]
		if tiles.size() == 1:
			first["joined"] = done
	idx = done[1]
	cols = done[2]
	edge = done[3]
	m["points"] = verts
	m["indices"] = idx
	m["colors"] = cols
	m["edge"] = edge
	m["stamps"] = int(ctx["count"])
	return m

## Piezas con los trazos de las letras delante en la lista (se pintan detrás).
static func _edges_first(l: Array) -> Array:
	var a := l.filter(func(q): return int(q["e"]) == 1)
	if not a.is_empty():
		a.append_array(l.filter(func(q): return int(q["e"]) != 1))
		return a
	return l

## Contornos de cada estampa (para «Convertir trazo en contorno»): Array de
## {pts (polígono cerrado, en el espacio del trazo), col}. En patrón, la
## figura doblada con la curva.
static func outlines(pts: PackedVector2Array, half: PackedFloat32Array, src: Array, params: Dictionary = {}) -> Array:
	var out: Array = []
	var n := pts.size()
	if n == 0 or src.is_empty() or half.size() < n:
		return out
	var pr := DEFAULTS.duplicate()
	pr.merge(params, true)
	if String(pr["mode"]) == "pattern" and n >= 2:
		if _cum(pts)[n - 1] <= 0.0001:
			return out
		if _is_rigid(pr):
			var rv := _oriented(pts, half, pr)
			pts = rv[0]
			half = rv[1]
			pr = rv[2]
		var tiles: Array = []
		var aspects: Array = []
		for obj in src:
			var t := _tile_tris(obj) if _is_rigid(pr) else _to_tile(obj)
			tiles.append(t)
			aspects.append(t["aspect"])
		var ctx := _pattern_ctx(pts, half, aspects, pr)
		for ti in int(ctx["count"]):
			var tile: Dictionary = tiles[(ctx["order"] as PackedInt32Array)[ti]]
			var asp := float(tile["aspect"])
			if _is_rigid(pr):
				for grp in _rigid_groups(ctx, tile["polys"], asp, pr):
					var gx := _glyph_xf(ctx, ti, grp, asp)
					for k in grp["polys"]:
						var pc: Dictionary = tile["polys"][k]
						out.append({"pts": gx * (pc["pts"] as PackedVector2Array), "col": pc["col"], "e": pc["e"], "i": k})
				continue
			for pc in tile["polys"]:
				var ring := PackedVector2Array()
				for q in _subdivide(pc["pts"], asp / float(STRIPS_PER_TILE) * 0.5):
					ring.append(_warp(ctx, ti, q, asp))
				out.append({"pts": ring, "col": pc["col"], "e": pc["e"]})
		return _edges_first(out)
	for st in _stamp_layout(pts, half, src.size(), pr):
		var xf: Transform2D = st["xf"]
		for pc in src[int(st["oi"])]:
			out.append({"pts": xf * (pc["pts"] as PackedVector2Array), "col": pc["col"]})
	return out

## Datos para guardar (JSON): colores en hex, puntos como [x, y].
static func to_data(src: Array) -> Array:
	var out: Array = []
	for obj in src:
		var o: Array = []
		for pc in obj:
			var p: Array = []
			for q in pc["pts"]:
				p.append([snappedf(q.x, 0.0001), snappedf(q.y, 0.0001)])
			var d := {"pts": p, "col": (pc["col"] as Color).to_html(true)}
			if pc.has("g"):
				d["g"] = int(pc["g"])
			if pc.has("e"):
				d["e"] = 1
			o.append(d)
		out.append(o)
	return out

## Las figuras de un trazo, ya leídas (SOLO LECTURA: se comparten). Leer las
## letras de un texto en cada paso de un arrastre costaba 0,6 ms.
static var _READ: Array = []   # [[datos, figuras], …], las últimas

static func pieces_of(data) -> Array:
	for e in _READ:
		if is_same(e[0], data):
			return e[1]
	var out := from_data(data)
	if data is Array:
		_READ.push_front([data, out])
		if _READ.size() > 12:
			_READ.pop_back()
	return out

static func from_data(data) -> Array:
	var out: Array = []
	if not (data is Array):
		return out
	for o in data:
		var obj: Array = []
		for pc in o:
			var p := PackedVector2Array()
			for q in pc.get("pts", []):
				if q is Array and q.size() >= 2:
					p.append(Vector2(float(q[0]), float(q[1])))
				elif q is Vector2:
					p.append(q)
			var col = pc.get("col", "262630")
			var piece := {"pts": p, "col": col if col is Color else Color.from_string(String(col), Color(0.15, 0.15, 0.18))}
			if pc.has("g"):
				piece["g"] = int(pc["g"])
			if pc.has("e"):
				piece["e"] = 1
			obj.append(piece)
		if not obj.is_empty():
			out.append(obj)
	return out
