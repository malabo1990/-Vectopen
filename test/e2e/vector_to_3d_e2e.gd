# =============================================================================
# VECTOR → 3D: api.to_3d convierte un grupo (anillo con hueco, estrella con
# trazo, trazado curvo) en un modelo 3D real con bisel. Se ve, cada pieza con
# su color, profundidad / bisel / material en vivo, guardar / abrir, deshacer,
# exportar GLB y OBJ, y el coste de rehacer la malla.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func colorful(img: Image, r: Rect2i) -> int:
	var seen := {}
	r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(r.position.y, r.end.y, 3):
		for x in range(r.position.x, r.end.x, 3):
			var c := img.get_pixel(x, y)
			seen["%d,%d,%d" % [int(c.r * 10), int(c.g * 10), int(c.b * 10)]] = true
	return seen.size()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://vector_to_3d")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Logo 3D", Color(0.96, 0.96, 0.97))
	await K.look_at(ab, 0.8)
	var ring = api.add_ellipse(Vector2(380, 350), Vector2(300, 300), "Anillo")
	api.set_props(ring, {"fill_color": Color("#2b6cb0"), "stroke_width": 0.0, "shape_mode": "donut", "inner_radius_ratio": 0.55})
	var star = api.add_star(Vector2(380, 350), 70, 5, 0.45, "Estrella")
	api.set_props(star, {"fill_color": Color("#f6ad55"), "stroke_width": 6.0, "stroke_color": Color("#7b341e")})
	var wave = api.add_path(PackedVector2Array([Vector2(560, 470), Vector2(640, 260), Vector2(720, 470), Vector2(800, 260)]), false, "Onda")
	api.set_props(wave, {"stroke_width": 28.0, "stroke_color": Color("#38a169"), "fill_color": Color(0, 0, 0, 0)})
	api.select([ring, star, wave])
	await K.frames(3)
	var g = api.group([ring, star, wave]) if api.has_method("group") else null
	K.check("grupo creado", g != null)
	await K.frames(4)
	await K.shot("antes_2d")
	var t0 := Time.get_ticks_usec()
	var m = api.to_3d(g)
	var conv_ms := (Time.get_ticks_usec() - t0) / 1000.0
	K.check("to_3d devuelve un modelo 3D extruido", m != null and m.is_extruded())
	if m == null:
		print("RESULT: 1 FAIL")
		quit(1)
		return
	print("BENCH to_3d_ms=%.1f malla_ms=%.1f" % [conv_ms, m.extrude_build_ms])
	K.check("4+ piezas (anillo, estrella, su trazo, onda)", m.extrude_pieces.size() >= 4, str(m.extrude_pieces.size()))
	K.check("no destructivo: el grupo original se guarda dentro del modelo, oculto", g.get_parent() == m and not g.visible and m.source_2d() == g)
	for i in 30:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var r := Rect2(vp * (m.global_position - m.size * 0.5), m.size * vp.get_scale())
	var nc := colorful(img, Rect2i(r))
	K.check("se ve el modelo con varios tonos (luz y colores)", nc >= 25, str(nc))
	await K.shot("modelo_3d")
	# color fiel: ningún píxel de la cara frontal quemado a blanco y el
	# naranja de la estrella presente
	var white := 0
	var orange := 0
	var blue := 0
	for y in range(int(r.position.y), int(r.end.y), 2):
		for x in range(int(r.position.x), int(r.end.x), 2):
			var cc := img.get_pixel(x, y)
			if cc.r > 0.985 and cc.g > 0.985 and cc.b > 0.985:
				white += 1
			if absf(cc.r - 0.965) < 0.1 and absf(cc.g - 0.68) < 0.12 and absf(cc.b - 0.33) < 0.15:
				orange += 1
			if absf(cc.r - 0.17) < 0.12 and absf(cc.g - 0.42) < 0.12 and absf(cc.b - 0.69) < 0.12:
				blue += 1
	K.check("sin zonas quemadas a blanco", white < 40, str(white))
	K.check("el naranja y el azul del diseño se ven", orange > 150 and blue > 400, "naranja %d · azul %d" % [orange, blue])
	# profundidad / bisel / material en vivo
	var ms_list: Array = []
	for d in [20.0, 60.0, 90.0, 50.0]:
		m.extrude_depth = d
		ms_list.append(m.extrude_build_ms)
	m.extrude_material = "metal"
	m.extrude_bevel = 10.0
	print("BENCH rehacer_malla_ms=%s" % [ms_list])
	K.check("rehacer la malla es rápido (< 40 ms)", ms_list.max() < 40.0, str(ms_list))
	for i in 20:
		await process_frame
	await K.shot("metal_bisel")
	# exportar
	var dir := OS.get_cache_dir().path_join("vectopen_3d")
	DirAccess.make_dir_recursive_absolute(dir)
	var glb := dir.path_join("logo.glb")
	var obj := dir.path_join("logo.obj")
	K.check("exporta GLB", api.export_3d(m, glb) and FileAccess.file_exists(glb))
	K.check("exporta OBJ", api.export_3d(m, obj) and FileAccess.get_file_as_string(obj).contains("\nf "))
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	K.check("el GLB se vuelve a abrir con mallas", doc.append_from_file(glb, st) == OK and st.get_meshes().size() >= 1, str(st.get_meshes().size()))
	# guardar / abrir
	var npieces: int = m.extrude_pieces.size()
	var path := OS.get_cache_dir().path_join("vectopen_3d.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found = null
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
		for n in a.find_children("*", "", true, false):
			if n.has_method("is_extruded") and n.is_extruded():
				found = n
	K.check("al abrir sigue siendo 3D con sus piezas y metal", found != null and found.extrude_pieces.size() == npieces and found.extrude_material == "metal")
	DirAccess.remove_absolute(path)
	# rendimiento: contorno de 2000 puntos (flor ondulada)
	var ab3: Node2D = await K.artboard(Vector2(800, 800), "Pesado", Color.WHITE)
	var pts := PackedVector2Array()
	for i in 2000:
		var t := TAU * i / 2000.0
		pts.append(Vector2(400, 400) + Vector2(cos(t), sin(t)) * (260.0 + 40.0 * sin(t * 24.0)))
	var heavy = api.add_path(pts, true, "Flor")
	api.set_props(heavy, {"fill_color": Color("#805ad5"), "stroke_width": 0.0})
	await K.frames(3)
	var t1 := Time.get_ticks_usec()
	var hm = api.to_3d(heavy)
	var hms := (Time.get_ticks_usec() - t1) / 1000.0
	print("BENCH flor_2000_to_3d_ms=%.1f malla_ms=%.1f" % [hms, hm.extrude_build_ms if hm else -1.0])
	K.check("2000 puntos: la malla en < 120 ms", hm != null and hm.extrude_build_ms < 120.0, "%.1f ms" % (hm.extrude_build_ms if hm else -1.0))
	# degradado: la textura del degradado va a la malla (cara y paredes)
	var ab4: Node2D = await K.artboard(Vector2(800, 600), "Degradado", Color.WHITE)
	await K.look_at(ab4, 0.8)
	var gr = api.add_rect(Vector2(400, 300), Vector2(420, 260), 30.0, "Degradado")
	var grad := Gradient.new()
	grad.set_color(0, Color("#e53e3e"))
	grad.set_color(1, Color("#ecc94b"))
	gr.fill_gradient = grad
	gr.fill_gradient_type = 0
	api.set_props(gr, {"stroke_width": 0.0})
	await K.frames(4)
	var gm = api.to_3d(gr)
	var mi: MeshInstance3D = gm._current_imported_scene.get_child(0) if gm else null
	var mat: StandardMaterial3D = mi.mesh.surface_get_material(0) if mi and mi.mesh else null
	K.check("degradado: la malla lleva la textura del degradado", gm != null and gm.extrude_pieces[0].has("tex") and mat != null and mat.albedo_texture != null)
	for i in 25:
		await process_frame
	await RenderingServer.frame_post_draw
	var img4 := root.get_texture().get_image()
	var vp4: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var lc := img4.get_pixelv(Vector2i(vp4 * ab4.to_global(Vector2(260, 300))))
	var rc := img4.get_pixelv(Vector2i(vp4 * ab4.to_global(Vector2(540, 300))))
	K.check("degradado: rojo a la izquierda, amarillo a la derecha", lc.g < rc.g - 0.15 and lc.r > 0.6, "%s → %s" % [lc, rc])
	await K.shot("degradado_3d")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
