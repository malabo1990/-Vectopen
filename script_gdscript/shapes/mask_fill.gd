# =============================================================================
# RUTA: res://script_gdscript/shapes/mask_fill.gd
# MÁSCARA DE «TRAZOS» EN UN TEXTO (recto o en curva): sus LETRAS, encima del
# contenido. En un texto el trazo va DETRÁS del relleno; con el contenido dentro
# del trazo, las letras (color, patrón, degradado) tienen que seguir viéndose
# encima. Antes el contenido también tapaba el relleno y el patrón (2026-12-23).
#   · Nodo interno, hijo del texto: el último, justo debajo del relieve
#     («TextFxTop»). No se guarda ni sale en Capas.
#   · En las figuras el trazo va encima del relleno: lo resuelve mask_stroke.gd.
# =============================================================================
extends Node2D

const NAME := "_MaskFill"
const _OB = preload("res://script_gdscript/shapes/object_brush.gd")
const _MM = preload("res://script_gdscript/shapes/mask_mode.gd")
const _Pat = preload("res://script_gdscript/shapes/patterns.gd")

var _sig := 0
var _polys_ref = null

static func wants(n: Node) -> bool:
	if not (n is CanvasItem) or int(n.clip_children) == CanvasItem.CLIP_CHILDREN_DISABLED or String(n.get_meta("mask_by", "")) != "stroke":
		return false
	var linked: bool = _OB.is_linked(n)
	if not linked and not _MM.is_text(n):
		return false
	if not _MM.has_stroke(n):
		return false
	for e in n.get_meta("effects", []) if n.get_meta("effects", []) is Array else []:
		if e is Dictionary and bool(e.get("enabled", true)) and String(e.get("type", "")).to_lower() == "blur":
			return false   # las letras desenfocadas las pinta su capa de efectos
	if linked or _Pat.has_fill(n):
		return true
	# relleno transparente: se ve el contenido a través, como antes
	var c = n.get_meta("text_color", Color.WHITE)
	return not (c is Color) or (c as Color).a >= 0.999

static func sync_for(n: Node) -> void:
	var c := n.get_node_or_null(NAME)
	if not wants(n):
		if c:
			n.remove_child(c)
			c.queue_free()
		return
	if c == null:
		c = load("res://script_gdscript/shapes/mask_fill.gd").new()
		c.name = NAME
		c.set_meta(&"_vectopen_internal", true)
		n.add_child(c)
	c.sync()

func _process(_d: float) -> void:
	if not wants(get_parent()):
		queue_free()
		return
	sync()

func sync() -> void:
	var t := get_parent()
	var last := t.get_child_count() - 1
	var top := t.get_node_or_null("TextFxTop")
	if top and get_index() < top.get_index():
		last = top.get_index() - 1
	elif top:
		last = top.get_index()
	if get_index() != last:
		t.move_child(self, last)
	var tf := t.get_node_or_null("TextFx")
	var s: int
	if _OB.is_linked(t):
		var r = t.get_node_or_null("StrokeRender")
		s = hash([r.paint_rev if r else 0, tf.get_instance_id() if tf else 0, t.get_meta("effects", [])])
	else:
		var dl = t.get_node("DisplayLabel")
		var polys: Array = dl._get_triangle_polys()
		s = hash([dl._stroke_sig(), dl.get_transform(), dl.get_theme_font_size("font_size"), t.get_meta("text_color", 0), t.get_meta("runs", []),
			t.get_meta(_Pat.META_FILL, {}), t.get_meta("effects", []), tf.get_instance_id() if tf else 0, _Pat.view_scale(self)])
		if not is_same(polys, _polys_ref):
			_polys_ref = polys
			_sig = 0
	if s == _sig:
		return
	_sig = s
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if tf:
		if not _OB.is_linked(t):
			tf._drawer(self, "shape_glyphs" if tf._has_shape(t) else "glyphs_color", {})
			if _Pat.has_fill(t):
				var pf: Node2D = tf._drawer(self, "pattern_fill", {})
				pf.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
				pf.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		for e in tf.enabled_effects(t):   # colores y degradados del relleno
			var k: String = tf.canonical(String(e.get("type", "")))
			if k in ["color_overlay", "gradient_overlay"]:
				tf._drawer(self, k, e)
	queue_redraw()

func _draw() -> void:
	var t := get_parent()
	if _OB.is_linked(t):
		var r = t.get_node_or_null("StrokeRender")
		if r:
			r.paint_fills(self)
	elif t.get_node_or_null("TextFx") == null:
		var dl = t.get_node("DisplayLabel")
		var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl._outline_fs)))
		draw_set_transform_matrix(dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO))
		var runs: Array = dl._effective_runs()
		for p in dl._get_triangle_polys():
			var i := int(p.get("run", 0))
			draw_colored_polygon(p["poly"], runs[i].get("color", dl.font_color()) if i >= 0 and i < runs.size() else dl.font_color())
