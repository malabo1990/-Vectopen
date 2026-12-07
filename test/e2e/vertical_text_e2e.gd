# =============================================================================
# TEXTO VERTICAL (japonés, chino, coreano): letras de arriba abajo en
# columnas de derecha a izquierda; cursor, selección y clic en vertical;
# párrafo con alto fijo que reparte en columnas; guardar / abrir; exportar.
#   test/run_e2e.sh vertical_text_e2e
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _vrt(n: Node) -> Object:
	return n.get_node_or_null("VectorRichText")

## Tinta oscura en pantalla dentro del rect local `r` del texto.
func ink(n: Node2D, r: Rect2) -> int:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var v: Control = _vrt(n)
	var xf: Transform2D = vp * n.get_global_transform() * v.get_transform()
	var sr := Rect2i(Rect2(xf * r.position, r.size * xf.get_scale())).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var dark := 0
	for y in range(sr.position.y, sr.end.y):
		for x in range(sr.position.x, sr.end.x):
			if img.get_pixel(x, y).get_luminance() < 0.5:
				dark += 1
	return dark

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://vertical_text")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 800), "Vertical", Color.WHITE)
	await K.look_at(ab, 0.8)
	var ic = root.get_node("InspectorCore")
	var t = api.add_text(ab.global_position + Vector2(400, 80), "日本語\nたてがき。", 48)
	await K.frames(5)
	var v = _vrt(t)
	K.check("motor nativo con texto vertical", v != null and v.has_method("set_vertical"))
	var hsz: Vector2 = v.get_content_size()
	api.select([t])
	await K.frames(2)
	ic.apply("text_orientation", "vertical")
	for i in 6:
		await process_frame
	var vsz: Vector2 = v.get_content_size()
	print("E2E tamaño horizontal=%s vertical=%s" % [hsz, vsz])
	K.check("vertical: más alto que ancho (antes al revés)", vsz.y > vsz.x * 1.5 and hsz.x > hsz.y, "%s → %s" % [hsz, vsz])
	K.check("meta e idioma japonés por defecto", String(t.get_meta("text_orientation")) == "vertical" and String(t.get_meta("text_language")) == "ja")
	K.check("la caja del texto sigue al contenido", float(t.get_meta("height", 0)) > float(t.get_meta("width", 0)))
	# columnas: «日本語» (1.ª línea) a la DERECHA, «たてがき。» a la izquierda
	var r0: Array = v.get_range_rects(0, 1)       # 日
	var r1: Array = v.get_range_rects(1, 2)       # 本
	var r4: Array = v.get_range_rects(4, 5)       # た
	K.check("letras de arriba abajo en la misma columna", not r0.is_empty() and not r1.is_empty()
		and is_equal_approx(r0[0].position.x, r1[0].position.x) and r1[0].position.y > r0[0].position.y)
	K.check("la 2.ª columna va a la izquierda", not r4.is_empty() and r4[0].position.x < r0[0].position.x - 10.0)
	# se dibuja donde dice el layout (tinta en la celda de 日)
	var ink_cell := await ink(t, r0[0])
	K.check("la letra se dibuja en su celda vertical", ink_cell > 40, str(ink_cell))
	# clic: mitad de arriba de 本 → índice 1; mitad de abajo → 2
	var c1: Rect2 = r1[0]
	K.check("clic en vertical da el carácter correcto",
		v.hit_test(c1.position + Vector2(c1.size.x * 0.5, c1.size.y * 0.25)) == 1
		and v.hit_test(c1.position + Vector2(c1.size.x * 0.5, c1.size.y * 0.75)) == 2)
	# contornos (convertir a curvas / exportar): en la columna derecha
	var outs: Array = v.get_glyph_outlines()
	var first_x := 1e9
	for o in outs:
		if int(o["char_index"]) == 0:
			for sd in o["subs"]:
				for p in sd["anchors"]:
					first_x = minf(first_x, p.x)
	K.check("contornos de las letras en vertical", outs.size() >= 7 and first_x >= r0[0].position.x - 4.0, "%d letras x=%.1f" % [outs.size(), first_x])
	var svg: String = api.svg(ab)
	K.check("exportar SVG: las letras van en curvas", svg.count("<path") >= 7)
	await K.shot("vertical")
	# párrafo: alto fijo, el texto largo se reparte en varias columnas
	var p = api.add_text_box(Rect2(ab.global_position + Vector2(100, 300), Vector2(300, 220)), "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。", 32)
	await K.frames(5)
	api.select([p])
	await K.frames(2)
	ic.apply("text_orientation", "vertical")
	for i in 6:
		await process_frame
	var vp = _vrt(p)
	var cols := {}
	for k in String(p.get_meta("text")).length():
		var rr: Array = vp.get_range_rects(k, k + 1)
		if not rr.is_empty():
			cols[int(rr[0].position.x)] = true
	print("E2E párrafo columnas=%d tamaño=%s" % [cols.size(), vp.get_content_size()])
	K.check("párrafo vertical: varias columnas dentro del alto", cols.size() >= 3 and vp.get_content_size().y <= 225.0, str(cols.size()))
	# Ctrl+Z vuelve a horizontal
	api.undo()
	await K.frames(4)
	K.check("Ctrl+Z vuelve a horizontal", String(p.get_meta("text_orientation", "horizontal")) == "horizontal" and not vp.is_vertical())
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_vertical.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var ok := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if String(n.get_meta("text_orientation", "")) == "vertical":
				await K.frames(3)
				var vv = _vrt(n)
				ok = vv != null and vv.is_vertical()
	K.check("al abrir: sigue en vertical", ok)
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
