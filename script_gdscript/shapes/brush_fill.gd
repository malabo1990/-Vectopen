# =============================================================================
# RUTA: res://script_gdscript/shapes/brush_fill.gd
# RELLENO DE UN TRAZO DE PINCEL sin convertirlo en curva: el área que encierra
# la línea central del trazo (cerrada sola, del final al principio) se pinta
# DETRÁS del trazo con un color propio. El trazo sigue siendo pincel (presión,
# estilo, perfil de grosor…) y su color sigue siendo el del TRAZO.
#
# · Guardado en el meta "brush_fill" (Color; sin meta o alfa 0 = sin relleno).
# · Se dibuja en un hijo interno "_BrushFill" (show_behind_parent): las
#   herramientas, Capas y el guardado ignoran los hijos que empiezan por "_".
# · Trazos que se cruzan (un ocho, un lazo): Clipper los pasa a contornos
#   simples (unión no-cero) y los huecos se cosen como en los trazados.
# · Si cambian los puntos (editar nodos, suavizar…), se recalcula solo al
#   redibujarse el trazo (comparación barata de la firma de los puntos).
# =============================================================================
extends Node2D

const NODE_NAME := "_BrushFill"
const META := "brush_fill"
const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")

var _polys: Array = []     # piezas triangulables, en coordenadas de la línea
var _sig := []             # firma de los puntos con los que se calcularon
var _color := Color(0, 0, 0, 0)

# ── API estática ─────────────────────────────────────────────────────────────

## Color del relleno (transparente si no tiene).
static func color_of(line: Node) -> Color:
	if line is Line2D and line.has_meta(META) and line.get_meta(META) is Color:
		return line.get_meta(META)
	return Color(0, 0, 0, 0)

static func has_fill(line: Node) -> bool:
	if line.has_meta("brush_ref"):
		return false   # texto en trazado: el relleno es el de sus letras
	if color_of(line).a > 0.001:
		return true
	var _P = load("res://script_gdscript/shapes/patterns.gd")
	return line is Line2D and _P != null and _P.has_fill(line, "fill")

## Pone (o quita, con alfa 0) el relleno y lo dibuja.
static func set_fill(line: Line2D, c: Color) -> void:
	if c.a <= 0.001:
		if line.has_meta(META):
			line.remove_meta(META)
	else:
		line.set_meta(META, c)
	apply(line)

## Crea / actualiza / quita el nodo de relleno según el meta.
static func apply(line: Line2D) -> void:
	if not is_instance_valid(line):
		return
	var node := line.get_node_or_null(NODE_NAME)
	if not has_fill(line):
		if node:
			node.queue_free()
			line.remove_child(node)
		return
	if node == null:
		node = load("res://script_gdscript/shapes/brush_fill.gd").new()
		node.name = NODE_NAME
		node.set_meta(&"_vectopen_internal", true)
		node.show_behind_parent = true
		line.add_child(node, false, Node.INTERNAL_MODE_FRONT)
	node.refresh()

## Contorno(s) de relleno de unos puntos: lista de polígonos triangulables.
static func fill_polys(pts: PackedVector2Array) -> Array:
	if pts.size() < 3:
		return []
	var ring := pts
	if ring[0].distance_to(ring[ring.size() - 1]) < 0.01:
		ring = ring.slice(0, ring.size() - 1)
	if ring.size() < 3:
		return []
	# Unión no-cero: un trazo que se cruza queda en contornos simples
	var parts: Array = Geometry2D.merge_polygons(ring, PackedVector2Array())
	if parts.is_empty():
		return []
	return StrokeGeom.evenodd_fill(parts)

# ── nodo ─────────────────────────────────────────────────────────────────────

func _ready() -> void:
	var line := get_parent() as Line2D
	if line and not line.draw.is_connected(_on_line_draw):
		line.draw.connect(_on_line_draw)

func _signature(line: Line2D) -> Array:
	var p := line.points
	var n := p.size()
	if n == 0:
		return [0]
	return [n, p[0], p[n - 1], p[n >> 1], p[n >> 2], p[(n * 3) >> 2]]

## La línea se redibuja (p. ej. cambiaron sus puntos): ¿hay que recalcular?
func _on_line_draw() -> void:
	var line := get_parent() as Line2D
	if line == null:
		return
	if _signature(line) != _sig or color_of(line) != _color:
		refresh.call_deferred()

func refresh() -> void:
	var line := get_parent() as Line2D
	if line == null:
		return
	_color = color_of(line)
	_sig = _signature(line)
	_polys = fill_polys(line.points)
	queue_redraw()

func _draw() -> void:
	var line := get_parent() as Line2D
	if line != null:
		var _P = load("res://script_gdscript/shapes/patterns.gd")
		if _P != null and _P.has_fill(line, "fill") and not _polys.is_empty():
			var pf: Dictionary = _P.fill_of(line, "fill")
			var pid := String(pf.get("id", ""))
			var pdef: Dictionary = _P.get_def(pid)
			if not pdef.is_empty():
				var ptex: Texture2D = _P.texture(pid, _P.view_scale(self) * maxf(float(pf.get("scale", 1.0)), 0.001))
				if ptex != null:
					texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
					texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
					var inv_p: Transform2D = _P.tile_xform(pf).affine_inverse()
					var tsz: Vector2 = _P.tile_size(pdef)
					var pcol := PackedColorArray([Color(1, 1, 1, clampf(float(pf.get("opacity", 1.0)), 0.0, 1.0))])
					for poly in _polys:
						var pp: PackedVector2Array = poly
						if pp.size() < 3:
							continue
						var idx := Geometry2D.triangulate_polygon(pp)
						if idx.size() < 3:
							continue
						var tp: PackedVector2Array = inv_p * pp
						var uvs := PackedVector2Array()
						uvs.resize(tp.size())
						for i in tp.size():
							uvs[i] = tp[i] / tsz
						RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pp, pcol, uvs, PackedInt32Array(), PackedFloat32Array(), ptex.get_rid())
					return
	if _color.a <= 0.001:
		return
	for poly in _polys:
		var pp: PackedVector2Array = poly
		if pp.size() >= 3:
			draw_colored_polygon(pp, _color)
