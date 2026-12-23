## Lo que ve quien usa la app en tres casos que las pruebas antiguas daban por
## malos: círculo en figura alargada, textos ilegibles al alejar, caja del párrafo.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void: quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://old_failures")
	DirAccess.make_dir_recursive_absolute("user://old_failures")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var ab: Node2D = K.api.artboard()
	# 1. degradado circular en un rectángulo 400×200: a igual distancia, igual color
	var r = K.api.add_rect(Vector2(200, 200), Vector2(400, 200), 0)
	var g := Gradient.new()
	g.set_color(0, Color.RED)
	g.set_color(1, Color.BLUE)
	r.fill_gradient = g
	r.fill_gradient_type = 1
	r.fill_gradient_p0 = Vector2(0.5, 0.5)
	r.fill_gradient_p1 = Vector2(0.7, 0.5)
	r.queue_redraw()
	K.api.select([])
	await K.frames(12)
	await RenderingServer.frame_post_draw
	var im := root.get_texture().get_image()
	im.save_png("user://old_failures/circulo.png")
	var c: Vector2 = r.get_global_transform_with_canvas() * Vector2.ZERO
	var k: float = r.get_global_transform_with_canvas().get_scale().x
	var px := func(o: Vector2) -> Color: return im.get_pixelv(Vector2i(c + o * k))
	var mid: Color = px.call(Vector2.ZERO)
	var h: Color = px.call(Vector2(45, 0))
	var v: Color = px.call(Vector2(0, 45))
	print("INFO centro ", mid, " derecha ", h, " abajo ", v)
	K.check("el centro es rojo", mid.r > 0.8 and mid.b < 0.2)
	K.check("círculo de verdad, no elipse", absf(h.r - v.r) < 0.04 and absf(h.b - v.b) < 0.04 and h.b > 0.3)
	K.check("más lejos del radio ya es azul", (px.call(Vector2(0, 90)) as Color).b > 0.9)
	await K.export_all(ab, "circulo_exp")
	# 2. párrafo: la caja contiene lo que se dibuja, también tras un texto largo
	var tool = load("res://script_gdscript/tools/ParagraphTool.gd").new()
	root.add_child(tool)
	tool.set("target_artboard", ab)
	tool.set("canvas", current_scene)
	var p: Node2D = tool._create_new_paragraph_at(Vector2(60, 500))
	await K.frames(3)
	var vrt = p.get_node("VectorRichText")
	print("INFO caja ", p.get_meta("height"), " dibujado ", vrt.get_content_size())
	K.check("párrafo nuevo dentro de su caja", vrt.get_content_size().y <= float(p.get_meta("height")) + 0.5)
	tool._check_and_trigger_edit_at(p)
	p.get_node("MultiLineEdit").text = "Texto con LÍNEAS SUPER LARGAS para probar. ".repeat(8)
	tool.commit_text_edit(false)
	await K.frames(3)
	print("INFO caja ", p.get_meta("height"), " dibujado ", vrt.get_content_size())
	K.check("tras texto largo la caja crece", vrt.get_content_size().y <= float(p.get_meta("height")) + 0.5 and float(p.get_meta("height")) > 200.0)
	# 3. LOD: textos ilegibles al alejar
	var cam: Camera2D = root.get_camera_2d()
	var labels: Array = []
	for i in 400:
		var l := WorldTextLabel.new()
		l.text = "Texto de prueba %d" % i
		l.position = Vector2((i % 20) * 200, (i / 20) * 60)
		ab.add_child(l)
		labels.append(l)
	await K.frames(6)
	for z in [1.0, 0.02]:
		cam.zoom = Vector2(z, z)
		for n in [3, 3, 6, 20]:
			await K.frames(n)
			print("INFO zoom %s +%d fotogramas: %d encendidos" % [z, n, labels.filter(func(l): return l.visible).size()])
	K.check("con el zoom muy alejado no queda ninguno encendido", labels.filter(func(l): return l.visible).is_empty())
	K.finish() if K.has_method("finish") else quit(0)
