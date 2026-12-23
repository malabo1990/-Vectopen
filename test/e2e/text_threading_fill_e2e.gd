extends SceneTree
# Marcos enlazados: cada marco se LLENA (la línea siguiente ya no cabría),
# ninguno se desborda y no se pierde ni una letra de la historia.
var K
var PT
func _init() -> void:
	_run.call_deferred()
	create_timer(75.0).timeout.connect(func() -> void: quit(2))
func _story(n: int) -> String:
	var w := ["sol", "mar", "extraordinariamente", "de", "casa", "la", "ventana", "y", "camino", "azul"]
	var out := PackedStringArray()
	for i in n:
		out.append(w[(i * 7 + i / 3) % 10] + (".\n" if i % 23 == 22 else ""))
	return " ".join(out).replace("\n ", "\n")
func _chain(n: int, size: Vector2, story: String, props: Dictionary, runs: Array = []) -> Array:
	var out: Array = []
	for i in n:
		var f: Node2D = K.api.add_text_box(Rect2(40 + i * (size.x + 10), 40, size.x, size.y), story if i == 0 else "", 16)
		out.append(f)
	await K.frames(4)
	for f in out:
		for k in props:
			K.ic._write_prop(f, k, props[k])
	await K.frames(2)
	for f in out:
		f.set_meta("width", size.x)
		f.set_meta("height", size.y)
	if not runs.is_empty():
		out[0].set_meta("runs", runs)
	for i in n - 1:
		PT.link(out[i], out[i + 1])
	await K.frames(4)
	return out
func _verify(name: String, fr: Array, story: String) -> void:
	var joined := ""
	var over := 0
	var holes := 0
	var full := 0
	for i in fr.size():
		var v = fr[i].get_node("VectorRichText")
		var r: Vector2i = fr[i].get_meta("story_range")
		joined += story.substr(r.x, r.y - r.x)
		if String(v.get_text()).strip_edges() == "" or i == fr.size() - 1 or fr[i + 1].get_meta("text") == "":
			continue
		full += 1
		if v.is_overset(): over += 1
		if v.is_vertical(): continue
		# hueco libre: menos de línea y media (más el espacio de párrafo)
		var bottom := 0.0
		for d in v.get_line_data():
			bottom = maxf(bottom, d["y"] + d["descent"])
		var free: float = float(fr[i].get_meta("height")) - bottom
		var lh: float = v.get_line_rect(0).size.y
		if free > lh * 1.5 + float(fr[i].get_meta("space_after", 0.0)): holes += 1
	var clean := func(s: String) -> String: return s.replace(" ", "").replace("\n", "")
	# si la historia no cabe entera, el resto queda en el último marco
	joined += String(fr[-1].get_meta("overflow_text", ""))
	K.check("%s: todos los marcos con su tamaño de letra" % name, fr.all(func(f): return name == "tamaños mezclados" or is_equal_approx(f.get_node("VectorRichText").get_font_size(), 16.0)))
	K.check("%s: no se pierde texto" % name, clean.call(joined) == clean.call(story), "%d de %d" % [clean.call(joined).length(), clean.call(story).length()])
	K.check("%s: %d marcos llenos, sin desbordar ni huecos" % [name, full], full > 0 and over == 0 and holes == 0, "desbordan %d · con hueco %d" % [over, holes])
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://thread_fill")
	PT = load("res://script_gdscript/tools/ParagraphThreading.gd")
	await K.boot("smart")
	var s := _story(220)
	var sized := [{"length": 100, "size": 28.0}, {"length": s.length() - 100}]
	for c in [["normal", {}, []], ["sangrías y espacio", {"indent_left": 12.0, "indent_first": 14.0, "space_after": 9.0}, []],
			["lista", {"list_type": "decimal"}, []], ["2 columnas", {"columns": 2}, []], ["centrado", {"text_align": "center"}, []],
			["tamaños mezclados", {}, sized], ["vertical", {"text_orientation": "vertical"}, []]]:
		var fr: Array = await _chain(5, Vector2(230, 190), s, c[1], c[2])
		_verify(c[0], fr, s)
		if c[0] == "normal":
			# idempotente, y al agrandar el primero el texto vuelve a él
			var r0: Vector2i = fr[0].get_meta("story_range")
			PT.reflow_chain(fr[0])
			K.check("repetir no mueve nada", fr[0].get_meta("story_range") == r0)
			fr[0].set_meta("height", 380.0)
			PT.reflow_chain(fr[0])
			K.check("marco más alto: entra más texto", fr[0].get_meta("story_range").y > r0.y * 1.7)
		for f in fr:
			f.free()
		await K.frames(2)
	# un cuadro vacío conserva color y tamaño para lo primero que se escriba
	var e: Node2D = K.api.add_text_box(Rect2(40, 400, 200, 60), "", 31)
	await K.frames(4)
	K.ic._write_prop(e, "fill_color", Color.RED)
	await K.frames(2)
	var ve = e.get_node("VectorRichText")
	ve.set_text("Hola")
	K.check("cuadro vacío: tamaño y color", is_equal_approx(ve.get_font_size(), 31.0) and ve.get_text_color().is_equal_approx(Color.RED), "%s %s" % [ve.get_font_size(), ve.get_text_color()])
	# historia larga: tiene que seguir siendo rápido
	var big := _story(6000)
	var many: Array = await _chain(30, Vector2(230, 190), big, {})
	var t := Time.get_ticks_usec()
	PT.reflow_chain(many[0])
	print("COSTE 30 marcos, ", big.length(), " letras: ", (Time.get_ticks_usec() - t) / 1000, " ms")
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
