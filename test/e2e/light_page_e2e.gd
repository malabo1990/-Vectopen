## Luz «Solo su página»: una luz direccional azul en la página A no tiñe la
## página B (antes sí: la direccional cubría 40 000 px y la puntual pasaba a
## lo cercano); apagando la opción alumbra las dos. El PNG de A sale iluminado.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func px(ab: Node2D, local: Vector2) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * ab.to_global(local)
	return img.get_pixelv(Vector2i(sp))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://light_page")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var a: Node2D = await K.artboard(Vector2(500, 400), "A", Color(0.5, 0.5, 0.5))
	var b: Node2D = await K.artboard(Vector2(500, 400), "B", Color(0.5, 0.5, 0.5))
	b.global_position = a.global_position + Vector2(560, 0)
	await K.frames(3)
	api.set_active_artboard(a) if api.has_method("set_active_artboard") else null
	var ra = api.add(VectorRectangle.new(), a)
	ra.size = Vector2(200, 150); ra.position = Vector2(250, 200); ra.fill_color = Color(0.6, 0.6, 0.6)
	var rb = api.add(VectorRectangle.new(), b)
	rb.size = Vector2(200, 150); rb.position = Vector2(250, 200); rb.fill_color = Color(0.6, 0.6, 0.6)
	var cam: Camera2D = K.canvas.camera
	cam.position = a.global_position + Vector2(530, 200)
	cam.zoom = Vector2(0.9, 0.9)
	await K.frames(4)
	var b0: Color = await px(b, Vector2(250, 200))
	var l = api.add_light(Vector2(250, 60), "directional", {"color": Color(0.1, 0.3, 1.0), "energy": 1.5, "shadows": false})
	if l.get_parent() != a:
		l.get_parent().remove_child(l)
		a.add_child(l)
	await K.frames(8)
	var a1: Color = await px(a, Vector2(250, 200))
	var b1: Color = await px(b, Vector2(250, 200))
	print("COL a1=%s b0=%s b1=%s" % [a1, b0, b1])
	K.check("la luz alumbra su página (A se tiñe de azul)", a1.b - a1.r > 0.15, str(a1))
	K.check("«Solo su página»: B no cambia", absf(b1.b - b0.b) < 0.03 and absf(b1.r - b0.r) < 0.03, "%s → %s" % [b0, b1])
	l.lamp_page_only = false
	await K.frames(6)
	var b2: Color = await px(b, Vector2(250, 200))
	K.check("sin la opción alumbra también B", b2.b - b2.r > 0.15, str(b2))
	l.lamp_page_only = true
	await K.frames(6)
	# PNG de la página A: sale iluminada
	var out := ProjectSettings.globalize_path("user://light_page/a.png")
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var ok: bool = await api.export(out, a, {"format": "png"})
	await K.frames(10)
	var img := Image.load_from_file(out) if ok and FileAccess.file_exists(out) else null
	if img:
		var c := img.get_pixel(int(img.get_width() * 0.5), int(img.get_height() * 0.5))
		K.check("el PNG de A sale iluminado", c.b - c.r > 0.15, str(c))
	else:
		K.check("se exporta el PNG", false)
	# SVG / PDF: luz (capas con fusión «trama») y sombras (copias difuminadas)
	l.lamp_shadows = true
	l.lamp_type = "point"
	l.lamp_radius = 400.0
	l.lamp_energy = 1.2
	l.lamp_shadow_soft = 0.4
	await K.frames(6)
	var svg_path := ProjectSettings.globalize_path("user://light_page/a.svg")
	var ok_svg: bool = await api.export(svg_path, a, {"format": "svg"})
	var svg := FileAccess.get_file_as_string(svg_path) if ok_svg else ""
	K.check("SVG: la luz va como capa con fusión «trama»", svg.contains("mix-blend-mode:screen"), "%d bytes" % svg.length())
	K.check("SVG: las sombras van difuminadas", svg.contains("feGaussianBlur"))
	var i_rect := svg.find(ra.fill_color.to_html(false).to_lower())
	var i_light := svg.find("mix-blend-mode:screen")
	K.check("SVG: la luz por encima de las figuras", i_rect >= 0 and i_light > i_rect, "%d %d" % [i_rect, i_light])
	var pdf_path := ProjectSettings.globalize_path("user://light_page/a.pdf")
	var ok_pdf: bool = await api.export(pdf_path, a, {"format": "pdf"})
	var pdf: String = load("res://test/e2e/lib/campaign_kit.gd").pdf_text(pdf_path) if ok_pdf else ""
	K.check("PDF: la luz con /BM /Screen", pdf.contains("/BM /Screen"), "%d bytes" % pdf.length())
	await K.shot("paginas")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
