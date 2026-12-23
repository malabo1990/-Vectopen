# =============================================================================
# RUTA: res://script_gdscript/text/text_in_shape.gd
# TEXTO DENTRO DE UN POLÍGONO / FORMA (Area Type / Fluir en marco — como
# Inkscape «Fluir en marco» e Illustrator «Texto de área»).
#
# Funciona con CUALQUIER forma cerrada (VectorPolygon, VectorCircle, VectorStar,
# VectorRectangle, VectorPath cerrado — incluso formas cóncavas o estrellas):
#   · Calcula las franjas horizontales interiores (scanline ray-casting par-impar)
#     para cada línea de texto, respetando `padding` y `line_height`.
#   · Ajusta palabras automáticamente en los tramos válidos (con alineación
#     left / center / right / justify).
#   · Dibuja el texto directamente en un nodo ligero `_TextInShapeRender` sin
#     ensuciar el panel Capas (`_vectopen_internal = true`), y se recalcula
#     en vivo al cambiar el texto o la geometría de la forma contenedora.
# =============================================================================
extends RefCounted

const META := "text_in_shape"
const RENDER_NAME := "_TextInShapeRender"
const DEFAULTS := {
	"text": "",
	"font_size": 18,
	"color": "#111827",
	"padding": 10.0,
	"line_height": 1.25,
	"align": "left",           # "left" | "center" | "right" | "justify"
	"hide_container": false,   # oculta relleno/trazo del contenedor dejando solo el texto
	"font_path": "",
}

static func is_area_text(n: Node) -> bool:
	return is_instance_valid(n) and n.has_meta(META)

static func params(n: Node) -> Dictionary:
	var p := DEFAULTS.duplicate(true)
	if is_instance_valid(n) and n.has_meta(META):
		var raw = n.get_meta(META)
		if raw is Dictionary:
			p.merge(raw, true)
	return p

## Obtiene el polígono exterior local de cualquier figura/trazado cerrado,
## respetando deformaciones paramétricas (PathFx, Envolvente, Topología, ondas, etc.).
static func shape_polygon(n: Node2D) -> PackedVector2Array:
	if not is_instance_valid(n):
		return PackedVector2Array()
	var pfx = load("res://script_gdscript/shapes/path_fx.gd")
	if pfx != null and not (n is Line2D) and pfx.node_has(n):
		var geo: Array = pfx.effective_geometry(n)
		var best_poly := PackedVector2Array()
		var best_area := -1.0
		for g in geo:
			var gp: PackedVector2Array = g
			if gp.size() >= 3:
				var a := _poly_area(gp)
				if a > best_area:
					best_area = a
					best_poly = gp.duplicate()
		if best_poly.size() >= 3:
			return best_poly

	var poly := PackedVector2Array()
	if n is VectorPath:
		var vp := n as VectorPath
		poly = VectorPath.closed_points(vp.curve) if vp.closed else vp.curve.get_baked_points()
	elif n.has_method("get_effect_points"):
		poly = (n.get_effect_points() as PackedVector2Array).duplicate()
	elif "vertices" in n and n.get("vertices") is PackedVector2Array:
		poly = (n.get("vertices") as PackedVector2Array).duplicate()
	elif "size" in n and n.get("size") is Vector2:
		var sz: Vector2 = n.get("size")
		poly = PackedVector2Array([Vector2(-sz.x * 0.5, -sz.y * 0.5), Vector2(sz.x * 0.5, -sz.y * 0.5), Vector2(sz.x * 0.5, sz.y * 0.5), Vector2(-sz.x * 0.5, sz.y * 0.5)])

	if poly.size() >= 3:
		var env = load("res://script_gdscript/shapes/envelope_warp.gd")
		if env != null and env.is_enveloped(n):
			poly = env.deform_points(n, poly)
		var topo = load("res://script_gdscript/shapes/topology_deform.gd")
		if topo != null and topo.is_deformed(n):
			poly = topo.deform_points(n, poly)
	return poly

static func _poly_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	var m := pts.size()
	for i in m:
		var p := pts[i]
		var q := pts[(i + 1) % m]
		a += p.x * q.y - q.x * p.y
	return absf(a) * 0.5

## Devuelve los intervalos horizontales [x0, x1] dentro de `poly` a la altura `y`
## aplicando un margen interior `pad` por cada lado. Soporta polígonos cóncavos.
static func horizontal_spans(poly: PackedVector2Array, y: float, pad: float = 0.0) -> Array:
	var n := poly.size()
	if n < 3:
		return []
	var xs: Array[float] = []
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		if (a.y <= y and b.y > y) or (b.y <= y and a.y > y):
			var t := (y - a.y) / (b.y - a.y)
			xs.append(a.x + t * (b.x - a.x))
	xs.sort()
	var spans: Array = []
	var idx := 0
	while idx + 1 < xs.size():
		var x0 := xs[idx] + pad
		var x1 := xs[idx + 1] - pad
		if x1 - x0 >= 8.0:
			spans.append(Vector2(x0, x1))
		idx += 2
	return spans

## Calcula la distribución completa de líneas [{text, x, y, width, align}] dentro de `poly`.
static func layout_text(poly: PackedVector2Array, opts: Dictionary, font: Font = null) -> Array:
	if poly.size() < 3:
		return []
	var txt := String(opts.get("text", ""))
	if txt.is_empty():
		return []
	var f: Font = font if font != null else ThemeDB.fallback_font
	var fs := maxi(6, int(opts.get("font_size", 18)))
	var pad := maxf(0.0, float(opts.get("padding", 10.0)))
	var lh := maxf(0.8, float(opts.get("line_height", 1.25))) * float(fs)
	var align := String(opts.get("align", "left"))

	var min_y := INF
	var max_y := -INF
	for p in poly:
		if p.y < min_y: min_y = p.y
		if p.y > max_y: max_y = p.y
	if max_y - min_y < float(fs):
		return []

	var paragraphs := txt.split("\n")
	var words_queue: Array[String] = []
	for pi in paragraphs.size():
		var parts := paragraphs[pi].strip_edges().split(" ", false)
		for w in parts:
			words_queue.append(w)
		if pi < paragraphs.size() - 1:
			words_queue.append("\n")

	var lines: Array = []
	var wi := 0
	var y := min_y + pad + float(fs) * 0.85
	var space_w := f.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if f else float(fs) * 0.3

	while y <= max_y - pad and wi < words_queue.size():
		if words_queue[wi] == "\n":
			wi += 1
			y += lh
			continue
		# Comprobamos los spans en la línea base y en la parte superior del renglón
		var sp_top := horizontal_spans(poly, y - float(fs) * 0.65, pad)
		var sp_bot := horizontal_spans(poly, y + float(fs) * 0.15, pad)
		var spans := _intersect_spans(sp_top, sp_bot)
		if spans.is_empty():
			y += lh * 0.5
			continue
		for sp in spans:
			if wi >= words_queue.size():
				break
			if words_queue[wi] == "\n":
				wi += 1
				break
			var avail := (sp as Vector2).y - (sp as Vector2).x
			if avail < float(fs) * 0.6:
				continue
			var line_words: Array[String] = []
			var cur_w := 0.0
			while wi < words_queue.size() and words_queue[wi] != "\n":
				var word := words_queue[wi]
				var ww := f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if f else float(word.length() * fs) * 0.55
				var add_w := ww if line_words.is_empty() else (space_w + ww)
				if line_words.is_empty() and ww > avail and y < (min_y + max_y) * 0.55:
					# En vértices estrechos (punta de triángulo/pentágono/estrella),
					# bajamos a un tramo más ancho para que la palabra no se salga.
					break
				if not line_words.is_empty() and cur_w + add_w > avail:
					break
				line_words.append(word)
				cur_w += add_w
				wi += 1
			if not line_words.is_empty():
				var line_str := " ".join(line_words)
				var draw_x := (sp as Vector2).x
				if align == "center":
					draw_x += maxf(0.0, (avail - cur_w) * 0.5)
				elif align == "right":
					draw_x += maxf(0.0, avail - cur_w)
				lines.append({
					"text": line_str,
					"x": draw_x,
					"y": y,
					"span_x0": (sp as Vector2).x,
					"span_x1": (sp as Vector2).y,
					"width": cur_w,
					"align": align,
				})
		y += lh
	return lines

static func _intersect_spans(a: Array, b: Array) -> Array:
	var out: Array = []
	for sa in a:
		for sb in b:
			var x0 := maxf((sa as Vector2).x, (sb as Vector2).x)
			var x1 := minf((sa as Vector2).y, (sb as Vector2).y)
			if x1 - x0 >= 8.0:
				out.append(Vector2(x0, x1))
	return out

## Adjunta o actualiza texto fluido dentro de la forma `shape`.
static func attach(shape: Node2D, text: String, opts: Dictionary = {}) -> Node2D:
	if not is_instance_valid(shape):
		return null
	var p := params(shape)
	p["text"] = text
	p.merge(opts, true)
	shape.set_meta(META, p)
	sync(shape)
	return shape

static func detach(shape: Node2D) -> void:
	if not is_instance_valid(shape):
		return
	if shape.has_meta(META):
		shape.remove_meta(META)
	var r := shape.get_node_or_null(RENDER_NAME)
	if is_instance_valid(r):
		shape.remove_child(r)
		r.queue_free()

## Sincroniza el nodo visual interno `_TextInShapeRender` con la geometría actual.
static func sync(shape: Node2D) -> void:
	if not is_instance_valid(shape) or not shape.has_meta(META):
		return
	var r := shape.get_node_or_null(RENDER_NAME) as _AreaTextNode
	if r == null:
		r = _AreaTextNode.new()
		r.name = RENDER_NAME
		r.set_meta(&"_vectopen_internal", true)
		shape.add_child(r)
	r.rebuild(shape)

## Tipografía elegida (familia, grosor, cursiva) por FontCore; los documentos
## antiguos sin ella siguen con la de siempre.
static func font_for(p: Dictionary) -> Font:
	var fp := String(p.get("font_path", ""))
	if not fp.is_empty() and ResourceLoader.exists(fp):
		return load(fp) as Font
	var t := Engine.get_main_loop() as SceneTree
	var fc := t.root.get_node_or_null("FontCore") if t else null
	if fc and String(p.get("font_family", "")) != "":
		return fc.get_font(fc.make_spec(String(p["font_family"]), int(p.get("font_weight", 400)), bool(p.get("font_italic", false))))
	return ThemeDB.fallback_font

class _AreaTextNode extends Node2D:
	var _lines: Array = []
	var _fs := 18
	var _col := Color(0.07, 0.09, 0.15, 1.0)
	var _font: Font = null
	var _geo_sig := []
	var _sync_queued := false

	func _ready() -> void:
		var host := get_parent() as CanvasItem
		if host != null and not host.draw.is_connected(_on_host_draw):
			host.draw.connect(_on_host_draw)

	func _sig(pts: PackedVector2Array) -> Array:
		var n := pts.size()
		if n == 0:
			return [0]
		return [n, pts[0], pts[n - 1], pts[n >> 1], pts[n >> 2], pts[(n * 3) >> 2]]

	func _on_host_draw() -> void:
		if _sync_queued:
			return
		var host := get_parent() as Node2D
		if not is_instance_valid(host) or not host.has_meta(TextInShape.META):
			return
		var poly := TextInShape.shape_polygon(host)
		if _sig(poly) != _geo_sig:
			_sync_queued = true
			_deferred_rebuild.call_deferred()

	func _deferred_rebuild() -> void:
		_sync_queued = false
		var host := get_parent() as Node2D
		if is_instance_valid(host) and host.has_meta(TextInShape.META):
			rebuild(host)

	func rebuild(host: Node2D) -> void:
		var p := TextInShape.params(host)
		_fs = maxi(6, int(p.get("font_size", 18)))
		var cr = p.get("color", "#111827")
		_col = cr if cr is Color else Color.from_string(String(cr), Color(0.07, 0.09, 0.15, 1.0))
		_font = TextInShape.font_for(p)
		var poly := TextInShape.shape_polygon(host)
		_geo_sig = _sig(poly)
		_lines = TextInShape.layout_text(poly, p, _font)
		queue_redraw()

	func _draw() -> void:
		if _lines.is_empty():
			return
		var f: Font = _font if _font != null else ThemeDB.fallback_font
		for ln in _lines:
			draw_string(f, Vector2(float(ln["x"]), float(ln["y"])), String(ln["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, _col)

const TextInShape = preload("res://script_gdscript/text/text_in_shape.gd")
