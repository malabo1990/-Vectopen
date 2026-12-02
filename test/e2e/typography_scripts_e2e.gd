# =============================================================================
# TIPOGRAFÍA: escrituras del mundo (devanagari completo, árabe y hebreo de
# derecha a izquierda, CJK), dirección e idioma, funciones OpenType
# (versalitas, fracciones…) desde el inspector, guardar / abrir.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func ink(n: Node2D) -> int:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var vrt: Control = n.get_node_or_null("VectorRichText")
	var sz: Vector2 = vrt.get_content_size() if vrt else Vector2(300, 60)
	var r := Rect2i(Rect2(vp * n.global_position, sz * vp.get_scale().x)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var dark := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x, 2):
			if img.get_pixel(x, y).get_luminance() < 0.5:
				dark += 1
	return dark

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://typography_scripts")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Escrituras", Color.WHITE)
	await K.look_at(ab, 0.8)
	var hi = api.add_text(Vector2(60, 60), "नम", 48)
	var ar = api.add_text(Vector2(60, 160), "مرحبا بالعالم", 48)
	var ja = api.add_text(Vector2(60, 260), "こんにちは世界", 48)
	var la = api.add_text(Vector2(60, 360), "Office 1/2 2026", 48)
	for i in 15:
		await process_frame
	var ink_hi := await ink(hi)
	K.check("devanagari: «नम» se dibuja (antes salía en blanco)", ink_hi > 150, str(ink_hi))
	K.check("árabe y japonés se dibujan", await ink(ar) > 150 and await ink(ja) > 150)
	var ic = root.get_node("InspectorCore")
	api.select([ar])
	await K.frames(2)
	ic.apply("text_direction", "rtl")
	ic.apply("text_language", "ar")
	await K.frames(3)
	print("DBG kids=", ar.get_children().map(func(c): return [c.name, c.get_class()]))
	var vrt_ar = ar.find_children("*", "VectorRichText", true, false)[0] if not ar.find_children("*", "VectorRichText", true, false).is_empty() else null
	K.check("dirección derecha → izquierda e idioma en el texto", vrt_ar.get_text_direction() == 2 and String(vrt_ar.get_language()) == "ar" and String(ar.get_meta("text_align", "")) == "right")
	# OpenType: versalitas y fracciones cambian la forma (la tinta cambia)
	api.select([la])
	await K.frames(2)
	var ink0 := await ink(la)
	ic.apply("ot_smcp", true)
	ic.apply("ot_frac", true)
	for i in 6:
		await process_frame
	var ink1 := await ink(la)
	K.check("versalitas y fracciones se guardan en el texto", bool(la.get_meta("ot_features")["ot_smcp"]) and bool(la.get_meta("ot_features")["ot_frac"]))
	print("BENCH tinta_antes=%d despues=%d" % [ink0, ink1])
	K.check("las funciones OpenType cambian el dibujo", ink0 != ink1, "%d → %d" % [ink0, ink1])
	await K.shot("escrituras")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z deshace (fracciones)", not bool(la.get_meta("ot_features").get("ot_frac", false)))
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_typo.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var ok_rtl := false
	var ok_ot := false
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if String(n.get_meta("text_direction", "")) == "rtl" and String(n.get_meta("text_language", "")) == "ar":
				var v = n.get_node_or_null("VectorRichText")
				ok_rtl = v == null or v.get_text_direction() == 2
			if (n.get_meta("ot_features", {}) as Dictionary).get("ot_smcp", false):
				ok_ot = true
	K.check("al abrir: dirección, idioma y OpenType siguen", ok_rtl and ok_ot)
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
