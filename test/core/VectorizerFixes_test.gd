extends GdUnitTestSuite

## Fallos del vectorizador corregidos el 2026-12-07:
##  · «Mejorar ×4» perdía la transparencia (con «Quitar fondo» antes, el fondo
##    quitado volvía a aparecer al vectorizar).
##  · «Ignorar el fondo blanco» con ×4 comparaba con la imagen ÷16 y borraba
##    también zonas blancas interiores grandes.
##  · Imagen con región recortada o volteada: se vectorizaba la textura
##    entera / sin voltear.
##  · Dos trabajos a la vez compartían los nombres de los temporales.

const VecPanel = preload("res://script_gdscript/ui/panels/effects/vectorize_panel.gd")

func _sprite(img: Image) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = ImageTexture.create_from_image(img)
	sp.centered = false
	return auto_free(sp)

func test_x4_conserva_la_transparencia() -> void:
	if not ClassDB.class_exists("ImageUpscaler"):
		fail("GDExtension del vectorizador no cargado")
		return
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.fill_rect(Rect2i(0, 0, 8, 16), Color(0.9, 0.1, 0.1, 1.0))   # mitad izquierda opaca
	var src := ProjectSettings.globalize_path("user://vfix_alpha_in.png")
	var out := ProjectSettings.globalize_path("user://vfix_alpha_out.png")
	img.save_png(src)
	var err: String = ClassDB.instantiate("ImageUpscaler").upscale_to_file(src, out)
	assert_str(err).is_equal("")
	var res := Image.load_from_file(out)
	assert_object(res).is_not_null()
	assert_vector(Vector2(res.get_size())).is_equal(Vector2(64, 64))
	assert_float(res.get_pixel(56, 32).a).is_less(0.05)      # derecha: sigue transparente
	assert_float(res.get_pixel(8, 32).a).is_greater(0.95)    # izquierda: opaca
	DirAccess.remove_absolute(src)
	DirAccess.remove_absolute(out)

func test_fondo_blanco_con_x4_conserva_blancos_interiores() -> void:
	var sp := _sprite(Image.create(100, 100, false, Image.FORMAT_RGBA8))
	# SVG de la imagen ×4 (400 × 400): fondo blanco entero, un blanco interior
	# grande (la mitad de la imagen) y una figura roja
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400">
<path d="M0 0 L400 0 L400 400 L0 400 Z" fill="#ffffff"/>
<path d="M40 40 L360 40 L360 240 L40 240 Z" fill="#cc2020"/>
<path d="M100 100 L300 100 L300 200 L100 200 Z" fill="#ffffff"/>
</svg>"""
	var group: Node2D = VecPanel.build_group(sp, svg, 0.25, true, false)
	assert_object(group).is_not_null()
	var whites := 0
	for p in group.get_children():
		var c: Color = p.get("fill_color")
		if c.r > 0.94 and c.g > 0.94 and c.b > 0.94:
			whites += 1
	assert_int(group.get_child_count()).is_equal(2)   # sin el fondo
	assert_int(whites).is_equal(1)                    # el blanco interior se queda
	group.free()

func test_region_y_volteo_como_se_ve() -> void:
	var img := Image.create(20, 10, false, Image.FORMAT_RGBA8)
	img.fill_rect(Rect2i(0, 0, 10, 10), Color.RED)
	img.fill_rect(Rect2i(10, 0, 10, 10), Color.BLUE)
	var sp := _sprite(img)
	sp.region_enabled = true
	sp.region_rect = Rect2(10, 0, 10, 10)
	var a: Image = VecPanel.source_image(sp)
	assert_vector(Vector2(a.get_size())).is_equal(Vector2(10, 10))
	assert_bool(a.get_pixel(5, 5).is_equal_approx(Color.BLUE)).is_true()
	sp.region_enabled = false
	sp.flip_h = true
	var b: Image = VecPanel.source_image(sp)
	assert_bool(b.get_pixel(2, 5).is_equal_approx(Color.BLUE)).is_true()   # volteada: azul a la izquierda
	# la textura original no se toca
	assert_bool(sp.texture.get_image().get_pixel(2, 5).is_equal_approx(Color.RED)).is_true()

func test_dos_trabajos_a_la_vez_no_se_pisan() -> void:
	if not ClassDB.class_exists("VectorizerJob"):
		fail("GDExtension del vectorizador no cargado")
		return
	var imgs := []
	for k in 2:
		var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		img.fill_rect(Rect2i(4, 4, 16, 16), Color.RED if k == 0 else Color.BLUE)
		var src := ProjectSettings.globalize_path("user://vfix_job%d.png" % k)
		img.save_png(src)
		imgs.append(src)
	var jobs := []
	var outs := []
	for k in 2:
		var out := ProjectSettings.globalize_path("user://vfix_job%d.svg" % k)
		outs.append(out)
		var j = ClassDB.instantiate("VectorizerJob")
		# con ×4 (usa temporales intermedios): los dos a la vez
		j.start_vectorize(imgs[k], out, {"color_mode": "color"}, false, true, ProjectSettings.globalize_path("user://"))
		jobs.append(j)
	var t0 := Time.get_ticks_msec()
	while not (jobs[0].is_done() and jobs[1].is_done()) and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
	for k in 2:
		assert_str(jobs[k].get_error()).is_equal("")
		var svg := FileAccess.get_file_as_string(outs[k])
		assert_str(svg).contains("<svg")
		# cada uno con SU color (el otro trabajo no le cambió la imagen);
		# vtracer redondea los colores (#FE0101…): se mira el tono
		var reds := 0
		var blues := 0
		var re := RegEx.create_from_string("fill=\"#([0-9A-Fa-f]{6})\"")
		for m in re.search_all(svg):
			var c := Color.html(m.get_string(1))
			if c.r > 0.8 and c.g < 0.3 and c.b < 0.3:
				reds += 1
			elif c.b > 0.8 and c.r < 0.3 and c.g < 0.3:
				blues += 1
		if k == 0:
			assert_bool(reds > 0 and blues == 0).override_failure_message("rojos %d azules %d" % [reds, blues]).is_true()
		else:
			assert_bool(blues > 0 and reds == 0).override_failure_message("rojos %d azules %d" % [reds, blues]).is_true()
		DirAccess.remove_absolute(imgs[k])
		DirAccess.remove_absolute(outs[k])

# ── informe de fallos del vectorizador ───────────────────────────────────────
const BugReport = preload("res://script_gdscript/system/bug_report.gd")

func test_error_nativo_dice_el_paso() -> void:
	if not ClassDB.class_exists("VectorizerJob"):
		fail("GDExtension del vectorizador no cargado")
		return
	var j = ClassDB.instantiate("VectorizerJob")
	j.start_vectorize(ProjectSettings.globalize_path("user://no_existe_vfix.png"),
		ProjectSettings.globalize_path("user://vfix_x.svg"), {}, false, false, ProjectSettings.globalize_path("user://"))
	var t0 := Time.get_ticks_msec()
	while not j.is_done() and Time.get_ticks_msec() - t0 < 10000:
		await get_tree().process_frame
	assert_str(j.get_error()).starts_with("[vectorizar]")

func test_fallo_se_guarda_sin_datos_personales_y_va_al_informe() -> void:
	BugReport.clear_feature_errors()
	var home := OS.get_environment("HOME")
	var user_dir := ProjectSettings.globalize_path("user://")
	BugReport.capture_feature("Vectorizar", "quitar fondo", "no se pudo abrir %s/fotos/gato.png ni %sx.png" % [home, user_dir],
		{"imagen": "800×600 opaca", "ruta": "C:\\Users\\Ana\\Desktop\\a.png"})
	var e: Dictionary = BugReport.recent_feature_errors(1)[0]
	assert_str(e["error"]).not_contains(home)
	assert_str(e["error"]).contains("~/fotos/gato.png")
	assert_str(e["error"]).contains("user://x.png")
	assert_str(e["ctx"]["ruta"]).not_contains("Ana")
	# en disco: sobrevive a cerrar la app
	assert_bool(FileAccess.file_exists(BugReport.FEATURE_FILE)).is_true()
	BugReport.feature_errors.clear()
	BugReport._feature_loaded = false
	assert_int(BugReport.recent_feature_errors().size()).is_equal(1)
	var r := BugReport.build("bug", "prueba")
	assert_str(r).contains("### Fallos de funciones")
	assert_str(r).contains("paso «quitar fondo»")
	assert_str(r).contains("imagen=800×600 opaca")
	assert_str(r).contains("núcleos")
	assert_str(r).contains("quitar fondo IA sí")
	BugReport.clear_feature_errors()
	assert_bool(FileAccess.file_exists(BugReport.FEATURE_FILE)).is_false()

func test_panel_fallo_muestra_enviar_y_rellena_el_informe() -> void:
	BugReport.clear_feature_errors()
	var panel = auto_free(load("res://script_gdscript/ui/panels/effects/vectorize_panel.gd").new())
	add_child(panel)
	var img := Image.create(40, 30, false, Image.FORMAT_RGBA8)
	panel._fail("Vectorizar", "[mejorar x4] ONNX Runtime: sin memoria", panel._ctx(img, {"bg": true, "up": true, "opts": {"mode": "spline"}}))
	assert_bool(panel._btn_report.visible).is_true()
	assert_str(panel._status.text).contains("mejorar x4")
	var e: Dictionary = BugReport.recent_feature_errors(1)[0]
	assert_str(e["step"]).is_equal("mejorar x4")
	assert_str(e["error"]).is_equal("ONNX Runtime: sin memoria")
	assert_str(e["ctx"]["mejorar_x4"]).is_equal("true")
	var w: Window = panel.open_report()
	assert_str(w._title.text).contains("[Vectorizador]")
	assert_str(w._text.text).contains("ONNX Runtime: sin memoria")
	assert_str(w.report()).contains("Fallos de funciones")
	w.free()
	BugReport.clear_feature_errors()
