extends SceneTree
# Sangría de primera línea y espacio antes / después de párrafo: motor
# nativo, columnas, alineación, clic, contornos, deshacer, guardar y abrir.
# DUMP=1 → escribe además las líneas de textos SIN esas propiedades (para
# comparar versiones del motor).
var K
var api
var ic
const TXT := "Uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce.\nSegundo párrafo con bastantes palabras para ocupar más de una línea del marco.\n\nCuarto."
func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void: quit(2))
func rects(v) -> Array:
	return range(v.get_line_count()).map(func(i): return v.get_line_rect(i))
func near(a: float, b: float, e := 0.6) -> bool:
	return absf(a - b) <= e
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://para_space")
	await K.boot("smart")
	api = K.api
	ic = K.ic
	var p: Node2D = api.add_text_box(Rect2(60, 60, 300, 200), TXT, 20)
	await K.frames(6)
	var v = p.get_node("VectorRichText")
	if OS.has_environment("DUMP"):
		for al in ["left", "center", "right", "fill"]:
			for cols in [1, 2]:
				for ls in [0.0, 9.0]:
					v.set_paragraph_align(al); v.set_columns(cols, 20.0); v.set_paragraph_line_spacing(ls)
					v.set_frame_size(Vector2(300, 260))
					print("DUMP ", al, cols, ls, " ", rects(v), v.get_content_size(), v.is_overset(), v.get_range_rects(5, 95), [v.hit_test(Vector2(50, 30)), v.hit_test(Vector2(200, 100))])
		quit()
		return
	K.sm.set_selection([p])
	await K.frames(3)
	var a := rects(v)
	var h0: float = p.get_meta("height")
	var lh: float = a[0].size.y
	# líneas: ¿cuáles empiezan párrafo?
	ic.apply("space_before", 10.0)
	ic.apply("space_after", 6.0)
	await K.frames(4)
	var b := rects(v)
	K.check("mismas líneas que sin espacio (+0)", b.size() == a.size(), "%d %d" % [a.size(), b.size()])
	K.check("la primera línea no baja", near(b[0].position.y, a[0].position.y))
	K.check("la última baja 3 espacios de 16", near(b[-1].position.y - a[-1].position.y, 48.0), str(b[-1].position.y - a[-1].position.y))
	K.check("el marco crece lo mismo", near(float(p.get_meta("height")) - h0, 48.0, 1.5), str(float(p.get_meta("height")) - h0))
	var gaps := 0
	for i in range(1, b.size()):
		if b[i].position.y - b[i - 1].end.y > 1.0: gaps += 1
	K.check("tres huecos entre cuatro párrafos", gaps == 3, str(gaps))
	# sangría de primera línea
	ic.apply("indent_first", 40.0)
	await K.frames(4)
	var c := rects(v)
	K.check("1.ª línea sangrada 40", near(c[0].position.x, 40.0) and near(c[1].position.x, 0.0), "%s %s" % [c[0].position.x, c[1].position.x])
	K.check("ninguna línea sale del marco", c.all(func(r): return r.end.x <= 300.5))
	ic.apply("indent_left", 50.0)
	ic.apply("indent_first", -30.0)
	await K.frames(4)
	c = rects(v)
	K.check("francesa: 1.ª en 20, resto en 50", near(c[0].position.x, 20.0) and near(c[1].position.x, 50.0), "%s %s" % [c[0].position.x, c[1].position.x])
	for al in ["center", "right", "fill"]:
		ic.apply("text_align", al)
		await K.frames(3)
		c = rects(v)
		K.check("%s: dentro del marco" % al, c.all(func(r): return r.position.x >= 19.5 and r.end.x <= 300.5), str(c.slice(0, 2)))
	ic.apply("text_align", "left")
	await K.frames(3)
	# clic y selección en el segundo párrafo
	var idx := TXT.find("Segundo")
	var rs: Array = v.get_range_rects(idx, idx + 7)
	K.check("selección de «Segundo» en una caja", rs.size() == 1 and near(rs[0].position.x, 20.0), str(rs))
	if rs.size() == 1:
		var hit: int = v.hit_test(rs[0].position + Vector2(1, rs[0].size.y * 0.5))
		K.check("clic al principio de «Segundo»", hit == idx, "%d %d" % [hit, idx])
		hit = v.hit_test(Vector2(rs[0].end.x - 1, rs[0].get_center().y))
		K.check("clic al final de «Segundo»", hit == idx + 7, "%d %d" % [hit, idx + 7])
	# contornos donde se ve el texto (también centrado en vertical)
	v.set_vertical_alignment("bottom")
	v.set_frame_size(Vector2(300, 700))
	var o: Array = v.get_glyph_outlines()
	var last: Rect2 = v.get_line_rect(v.get_line_count() - 1)
	var oy := -INF
	for g in o:
		var gd: Dictionary = g
		for s in gd.get("subs", gd.get("paths", [])):
			for pt in (s.get("points", s.get("anchors", [])) if s is Dictionary else s[0]):
				oy = maxf(oy, pt.y)
	K.check("contornos: la última letra cae en su línea", oy > last.position.y and oy <= last.end.y + 2.0, "%s en %s · %s" % [oy, last, o[0].keys() if not o.is_empty() else "vacío"])
	v.set_vertical_alignment("top")
	# deshacer
	var before := float(p.get_meta("space_before"))
	ic.apply("space_before", 33.0)
	api.undo()
	await K.frames(4)
	K.check("deshacer repone el espacio", near(float(p.get_meta("space_before")), before))
	# columnas
	ic.apply("columns", 2)
	await K.frames(4)
	c = rects(v)
	var tops := c.filter(func(r): return r.position.x >= 150.0)
	K.check("2.ª columna empieza arriba, sin espacio", not tops.is_empty() and near(tops[0].position.y, 0.0), str(tops.slice(0, 1)))
	K.check("cabe todo", not v.is_overset())
	ic.apply("columns", 1)
	await K.frames(4)
	# duplicar y guardar / abrir
	var ref := str(rects(v))
	var d: Node2D = api.duplicate(p)
	await K.frames(4)
	K.check("la copia se ve igual", str(rects(d.get_node("VectorRichText"))) == ref)
	d.queue_free()
	var els: Array = JSON.parse_string(JSON.stringify(K.CS.serialize_elements(p.get_parent())))
	var host := Node2D.new()
	p.get_parent().add_child(host)
	K.CS.instantiate_elements(host, els)
	await K.frames(4)
	var q: Node = null
	for n in host.get_children():
		if n.has_meta("space_before"):
			q = n
	K.check("al abrir el archivo vuelve igual", q != null and str(rects(q.get_node("VectorRichText"))) == ref, "" if q == null else str(rects(q.get_node("VectorRichText"))).left(120) + " / " + ref.left(120))
	host.queue_free()
	await K.frames(2)
	await K.shot("parrafo_espacios")
	print("RESULT: OK" if K.fails == 0 else "RESULT: %d FAIL" % K.fails)
	quit()
