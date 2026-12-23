extends SceneTree
# Tabuladores: izquierda, centro, derecha, decimal, relleno, ajuste de línea,
# teclado, panel, guardar / abrir, deshacer, exportar e índice de páginas.
var K
var api
var ic
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void: quit(2))
func near(a: float, b: float, e := 1.0) -> bool:
	return absf(a - b) <= e
func body(v) -> Array:
	return v.get_line_data().filter(func(d): return not d.has("cap") and not d.has("marker"))
func leaders(v) -> Array:
	return v.get_line_data().filter(func(d): return d.has("leader"))
func segs(v, i := 0) -> Array:
	return body(v)[i].get("segs", [])
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://para_tabs")
	await K.boot("smart")
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo va a 10 fps
	api = K.api
	ic = K.ic
	await K.artboard(Vector2(1000, 800), "Tabuladores", Color.WHITE)
	var p: Node2D = api.add_text_box(Rect2(60, 60, 400, 160), "Uno\tdos\ttres", 18)
	await K.frames(6)
	var v = p.get_node("VectorRichText")
	K.sm.set_selection([p])
	await K.frames(3)
	var s := segs(v)
	K.check("sin paradas: una cada 54 px", s.size() == 3 and near(s[1][2], 54.0) and near(s[2][2], 108.0), str(s))
	ic.apply("tab_stops", "120:left;300:left")
	await K.frames(3)
	s = segs(v)
	K.check("izquierda: empieza en la parada", near(s[1][2], 120.0) and near(s[2][2], 300.0), str(s))
	ic.apply("tab_stops", "200:center;390:right")
	await K.frames(3)
	s = segs(v)
	K.check("centro: centrado en la parada", near(s[1][2] + s[1][3] / 2.0, 200.0), str(s))
	K.check("derecha: acaba en la parada", near(s[2][2] + s[2][3], 390.0), str(s))
	ic.apply("tab_stops", "100:left;5000:right:.")
	await K.frames(3)
	s = segs(v)
	var l := leaders(v)
	K.check("parada fuera del marco: en el margen derecho", near(s[2][2] + s[2][3], 400.0), str(s))
	K.check("relleno de puntos solo en su hueco", l.size() == 1 and String(l[0]["marker"]).length() > 20 and l[0]["x"] >= s[1][2] + s[1][3] and l[0]["x"] + l[0]["w"] <= s[2][2], str(l))
	K.check("el relleno no es texto", String(v.get_text()) == "Uno\tdos\ttres")
	K.check("el relleno se dibuja", v.get_glyph_outlines().size() > 30)
	# clic y cursor
	K.check("clic en el texto tras el tabulador", v.hit_test(Vector2(s[2][2] + 1, 10)) == 8, str(v.hit_test(Vector2(s[2][2] + 1, 10))))
	# decimal
	ic.apply("text", "Pan\t1,50\nLeche\t12,25\nTotal\t1.013,75\nOtro\t7")
	ic.apply("tab_stops", "250:decimal")
	await K.frames(3)
	var ok := true
	var dig := ""
	for i in 4:
		var line: Dictionary = body(v)[i]
		var t: String = String(v.get_text()).substr(line["start"], int(line["end"]) - int(line["start"]))
		var at := t.find(",")
		var want: float
		if at >= 0:
			want = (v.get_range_rects(int(line["start"]) + at, int(line["start"]) + at + 1)[0] as Rect2).position.x
		else:
			want = line["segs"][1][2] + line["segs"][1][3]
		dig += "%.1f " % want
		ok = ok and near(want, 250.0)
	K.check("decimal: comas en columna y el entero acaba ahí", ok, dig)
	await K.shot("decimal")
	# ajuste de línea: texto largo tras un tabulador, sin salirse
	ic.apply("tab_stops", "80:left")
	ic.apply("text", "Uno\t" + "palabra ".repeat(24).strip_edges() + "\tfin")
	await K.frames(3)
	K.check("párrafo largo con tabuladores: no sale del marco", body(v).size() > 3 and body(v).all(func(d): return d["x"] + d["w"] <= 401.0), str(body(v).map(func(d): return d["w"])))
	K.check("no se pierde ni repite texto", body(v)[0]["start"] == 0 and range(1, body(v).size()).all(func(i): return body(v)[i]["start"] == body(v)[i - 1]["end"]))
	ic.apply("text_align", "fill")
	await K.frames(3)
	K.check("justificado: la parada se respeta y llega al margen", near(segs(v)[1][2], 80.0) and near(body(v)[0]["x"] + body(v)[0]["w"], 400.0, 2.0), str(body(v)[0]))
	ic.apply("text_align", "left")
	# con lista, sangría y capital
	ic.apply("text", "Uno\tdos")
	ic.apply("indent_left", 30.0)
	ic.apply("indent_first", 10.0)
	await K.frames(3)
	K.check("con sangría se mide desde el borde de la columna", near(segs(v)[1][2], 80.0), str(segs(v)))
	ic.apply("indent_left", 0.0)
	ic.apply("indent_first", 0.0)
	ic.apply("tab_stops", "200:left")
	ic.apply("list_type", "decimal")
	await K.frames(3)
	K.check("con lista también", near(segs(v)[1][2], 200.0), str(segs(v)))
	ic.apply("list_type", "none")
	# de derecha a izquierda
	ic.apply("text", "مرحبا\tعالم")
	ic.apply("tab_stops", "200:left")
	await K.frames(3)
	s = segs(v)
	print("INFO rtl ", s, " línea ", body(v)[0]["x"], " + ", body(v)[0]["w"])
	K.check("de derecha a izquierda: 200 px desde la derecha", s.size() == 2 and near(s[0][3] + 200.0, body(v)[0]["w"], 1.5), str(s))
	# deshacer, guardar y abrir
	ic.apply("text", "Título\tdos & más")
	ic.apply("tab_stops", "300:right:.")
	await K.frames(3)
	var seen := str(v.get_line_data())
	ic.apply("tab_stops", "")
	await K.frames(3)
	K.check("quitar: sin meta", not p.has_meta("tab_stops"))
	api.undo()
	await K.frames(4)
	K.check("deshacer lo devuelve", String(p.get_meta("tab_stops", "")) == "300:right:." and str(v.get_line_data()) == seen)
	var host := Node2D.new()
	p.get_parent().add_child(host)
	K.CS.instantiate_elements(host, JSON.parse_string(JSON.stringify(K.CS.serialize_elements(p.get_parent()))))
	await K.frames(5)
	K.check("al abrir el archivo vuelve igual", host.get_children().any(func(n): return n.has_meta("tab_stops") and str(n.get_node("VectorRichText").get_line_data()) == seen))
	host.queue_free()
	# SVG: cada trozo en su sitio y los puntos en el hueco
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var data: Dictionary = VE.collect(p.get_parent(), true, [p])
	var svg: String = VE.to_svg(data)
	var sg := segs(v)
	K.check("SVG: tres piezas con su sitio", svg.count("<tspan x=") == 3 and svg.contains(">Título<") and svg.contains(">dos &amp; más<") and svg.contains(">......") and svg.contains('x="%s"' % VE._n(sg[1][2])), svg.right(420))
	K.check("SVG: ningún tabulador suelto", not svg.get_slice("<text", 1).contains("\t"))
	var gd: Node = VE.to_godot_scene(data, "Prueba")
	if gd:
		K.check("escena de Godot: conserva el tabulador", gd.find_children("*", "Label", true, false).any(func(n): return n.text == "Título\tdos & más"))
	# teclado: la tecla Tab escribe un tabulador
	v.start_editing()
	await K.frames(3)
	v.set_caret_index(3)
	v.grab_focus()
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = KEY_TAB
		k.pressed = down
		Input.parse_input_event(k)
		Input.flush_buffered_events()
		await K.frames(2)
	K.check("tecla Tab al escribir: un tabulador", String(v.get_text()) == "Tít\tulo\tdos & más", String(v.get_text()).c_escape())
	v.stop_editing()
	await K.frames(3)
	# índice de páginas
	var toc = api.make_toc()
	await K.frames(5)
	var tv = toc.get_node("VectorRichText")
	K.check("índice: puntos y número en el margen", leaders(tv).size() == body(tv).size() and leaders(tv).size() >= 1, str(tv.get_line_data()))
	K.sm.set_selection([toc])
	await K.shot("indice")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FAIL" % K.fails)
	quit(0 if K.fails == 0 else 1)
