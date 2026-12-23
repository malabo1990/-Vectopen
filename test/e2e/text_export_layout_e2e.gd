extends SceneTree
# Un párrafo ajustado al ancho del marco tiene que EXPORTARSE como se ve:
# mismas líneas, sangrías, espacios, alineación, colores y viñetas.
var K
const TXT := "Uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince.\nSegundo párrafo con bastantes palabras para ocupar más de una línea."
func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void: quit(2))
func boxes(data: Dictionary) -> Rect2:
	return load("res://script_gdscript/system/vector_export.gd").bounds(data)
func ink(v) -> Rect2:
	var r := Rect2()
	var any := false
	for g in v.get_glyph_outlines():
		for s in g["subs"]:
			for p in s["anchors"]:
				r = r.expand(p) if any else Rect2(p, Vector2.ZERO)
				any = true
	return r
func near(a: Rect2, b: Rect2, e := 3.0) -> bool:
	return a.position.distance_to(b.position) <= e and a.end.distance_to(b.end) <= e
func _run() -> void:
	var VE = load("res://script_gdscript/system/vector_export.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://text_export")
	await K.boot("smart")
	var ab: Node2D = K.api.active_artboard() if K.api.has_method("active_artboard") else get_nodes_in_group("artboards")[0]
	var p: Node2D = K.api.add_text_box(Rect2(60, 60, 300, 200), TXT, 20)
	await K.frames(6)
	var v = p.get_node("VectorRichText")
	for case in [{}, {"text_align": "center"}, {"text_align": "right", "space_after": 14.0}, {"text_align": "fill", "indent_left": 30.0, "indent_first": -20.0}, {"text_align": "left", "list_type": "decimal"}]:
		for k in case:
			K.ic.set_prop(p, k, case[k]) if K.ic.has_method("set_prop") else K.ic._write_prop(p, k, case[k])
		await K.frames(4)
		var d: Dictionary = VE.collect(p.get_parent(), true, [p])
		var xf: Transform2D = d["items"][0]["xf"] if not d["items"].is_empty() and d["items"][0].has("xf") else Transform2D.IDENTITY
		var want: Rect2 = xf * (v.get_transform() * ink(v))
		var got := boxes(VE.texts_to_curves(d))
		K.check("curvas %s" % case, near(got, want), "exportado %s · en pantalla %s" % [got, want])
		var svg: String = VE.to_svg(d)
		var n := svg.count("<tspan x=")
		var marks: int = 2 if case.has("list_type") else 0
		K.check("líneas SVG %s" % case, n == v.get_line_count() + marks, "%d de %d" % [n, v.get_line_count() + marks])
	var js := JSON.stringify(VE.to_svg(VE.collect(p.get_parent(), true, [p])))
	K.check("SVG con números", js.contains(">1.<") and js.contains(">2.<"))
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
