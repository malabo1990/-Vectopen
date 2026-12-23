extends SceneTree
# Letra capital: ocupa N líneas, el texto la rodea y sigue siendo texto.
var K
var api
var ic
const TXT := "Había una vez un marco de texto con bastantes palabras para ocupar muchas líneas seguidas y poder rodear una letra grande sin problemas de ningún tipo.\nSegundo párrafo normal."
func _init() -> void:
	_run.call_deferred()
	create_timer(75.0).timeout.connect(func() -> void: quit(2))
func near(a: float, b: float, e := 1.0) -> bool:
	return absf(a - b) <= e
func cap(v) -> Dictionary:
	var d: Dictionary = v.get_line_data()[0]
	return d if d.has("cap") else {}
func body(v) -> Array:
	return v.get_line_data().filter(func(d): return not d.has("cap") and not d.has("marker"))
func ink(v, from: int, to: int) -> Rect2:
	var r := Rect2()
	var any := false
	for g in v.get_glyph_outlines():
		if g["char_index"] >= from and g["char_index"] < to:
			for s in g["subs"]:
				for p in s["anchors"]:
					r = r.expand(p) if any else Rect2(p, Vector2.ZERO)
					any = true
	return r
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://para_cap")
	await K.boot("smart")
	api = K.api
	ic = K.ic
	var p: Node2D = api.add_text_box(Rect2(60, 60, 300, 240), TXT, 18)
	await K.frames(6)
	var v = p.get_node("VectorRichText")
	K.sm.set_selection([p])
	await K.frames(3)
	var plain := str(v.get_line_data())
	for n in [2, 3, 5]:
		ic.apply("drop_cap", n)
		await K.frames(3)
		var c := cap(v)
		var b := body(v)
		K.check("%d líneas: hay capital «H»" % n, not c.is_empty() and c["end"] == 1)
		K.check("%d líneas: se apoya en la línea %d" % [n, n], near(c["y"], b[n - 1]["y"]))
		var h := ink(v, 0, 1)
		var x := ink(v, TXT.find("b"), TXT.find("b") + 1)   # «b»: alto parecido a una mayúscula
		K.check("%d líneas: arriba a la altura de la 1.ª línea" % n, near(h.position.y, x.position.y, 3.0), "%s %s" % [h.position.y, x.position.y])
		K.check("%d líneas: %d apartadas y la siguiente no" % [n, n], b.slice(0, n).all(func(l): return l["x"] >= h.end.x) and near(b[n]["x"], 0.0), str(b.map(func(l): return l["x"])))
		K.check("%d líneas: nada sale del marco" % n, b.all(func(l): return l["x"] + l["w"] <= 300.5))
	K.check("el texto no cambia", String(v.get_text()) == TXT)
	ic.apply("drop_cap", 3)
	await K.frames(3)
	# cursor, clic y selección
	var c3 := cap(v)
	K.check("clic en la mitad izquierda de la capital → 0", v.hit_test(Vector2(2, 30)) == 0)
	K.check("clic en la mitad derecha → 1", v.hit_test(Vector2(c3["w"] - 1, 30)) == 1)
	K.check("seleccionar la capital da una caja alta", v.get_range_rects(0, 1).size() == 1 and v.get_range_rects(0, 1)[0].size.y > 50.0, str(v.get_range_rects(0, 1)))
	v.set_caret_index(1)
	K.check("clic en el texto junto a la capital", v.hit_test(Vector2(body(v)[1]["x"] + 1, body(v)[1]["y"] - 4)) == body(v)[1]["start"])
	# alineaciones
	for al in ["center", "right", "fill", "left"]:
		ic.apply("text_align", al)
		await K.frames(3)
		K.check("%s: rodea la capital" % al, body(v).slice(0, 3).all(func(l): return l["x"] >= cap(v)["w"] and l["x"] + l["w"] <= 300.5))
	ic.apply("drop_cap_chars", 5)
	await K.frames(3)
	K.check("5 letras: «Había»", cap(v)["end"] >= 5)
	K.check("no pasa de la mitad del marco", cap(v)["w"] <= 151.0, str(cap(v)["w"]))
	ic.apply("drop_cap_chars", 1)
	ic.apply("drop_cap_gap", 30.0)
	await K.frames(3)
	K.check("separación de 30", near(body(v)[0]["x"] - cap(v)["w"], 30.0))
	# exportado igual que en pantalla
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var svg: String = VE.to_svg(VE.collect(p.get_parent(), true, [p]))
	K.check("SVG con la capital grande", svg.contains('<tspan font-size=') and svg.count("<tspan x=") == v.get_line_data().size(), svg.right(700).left(300))
	# guardar / abrir y deshacer
	var ref := str(v.get_line_data())
	var host := Node2D.new()
	p.get_parent().add_child(host)
	K.CS.instantiate_elements(host, JSON.parse_string(JSON.stringify(K.CS.serialize_elements(p.get_parent()))))
	await K.frames(5)
	K.check("al abrir el archivo vuelve igual", host.get_children().any(func(n): return n.has_meta("drop_cap") and str(n.get_node("VectorRichText").get_line_data()) == ref))
	host.queue_free()
	ic.apply("drop_cap_gap", 0.0)
	ic.apply("drop_cap", 0)
	await K.frames(3)
	K.check("0 líneas: como estaba", str(v.get_line_data()) == plain)
	api.undo()
	await K.frames(4)
	K.check("deshacer la repone", not cap(v).is_empty())
	# casos raros
	for t in [["¿Qué tal estás hoy con todo este texto que sigue y sigue?", 2, "«¿Q»"], ["Y", 1, "una letra sola"], ["Corto\nOtro párrafo que también rodea la capital porque el primero es corto", 1, "párrafo corto"], ["\nVacía primero", 0, "primera línea en blanco"], ["Árbol", 1, "acento compuesto"], ["مرحبا بالعالم كيف حالك اليوم يا صديقي العزيز", 5, "árabe: palabra entera"]]:
		var q: Node2D = api.add_text_box(Rect2(400, 60, 200, 160), t[0], 18)
		await K.frames(4)
		ic._write_prop(q, "drop_cap", 3)
		await K.frames(3)
		var w = q.get_node("VectorRichText")
		var k := cap(w)
		var ok: bool = (k.is_empty() and t[1] == 0) or (not k.is_empty() and k["end"] >= t[1] and k["end"] <= t[1] + 1)
		K.check("raro · %s" % t[2], ok and w.get_content_size().y >= (60.0 if t[1] > 0 else 0.0), "%s %s" % [k, w.get_content_size()])
		if t[2].begins_with("árabe"):
			K.check("árabe: capital a la derecha", k["x"] > 95.0 and body(w)[0]["x"] + body(w)[0]["w"] <= k["x"], str([k["x"], body(w)[0]]))
		if t[2] == "párrafo corto":
			K.check("el segundo párrafo también la rodea", body(w)[1]["x"] >= k["w"])
		if not t[2].begins_with("árabe"):
			q.free()
	ic._write_prop(p, "list_type", "bullet")
	await K.frames(3)
	K.check("con lista no hay capital", cap(v).is_empty())
	ic._write_prop(p, "list_type", "none")
	await K.frames(6)
	await K.shot("capital")
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
