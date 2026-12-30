## ZOOM CON LA RUEDA en un documento cargado (arte con miles de puntos, 200
## patrones, personas 3D y párrafos): ningún fotograma largo mientras se mueve
## y, al parar, todo se rehace nítido. (Antes: paradas de medio segundo.)
extends SceneTree
var K
var cam: Camera2D

func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))

func wheel(at: Vector2, up: bool) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = down
		e.factor = 1.0
		Input.parse_input_event(e)

## Rueda `n` veces, un paso cada dos fotogramas. Peor fotograma en ms.
func zoom_by_wheel(at: Vector2, n: int, up: bool) -> float:
	var worst := 0.0
	for i in n * 2:
		if i % 2 == 0:
			wheel(at, up)
		var t := Time.get_ticks_usec()
		await process_frame
		RenderingServer.force_sync()
		worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
	return worst

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://heavy_zoom")
	var mode := OS.get_environment("FORCE_MODE")
	K.check("arranque", await K.boot(mode if mode != "" else "smart"))
	var api = K.api
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var SG = load("res://script_gdscript/shapes/stroke_geom.gd")
	cam = K.canvas.camera
	var ab = await K.artboard(Vector2(1600, 1200), "Cargado")
	await K.look_at(ab)
	var art = api.make_art("ht_classic", null, {"cell": 12})
	var ids: Array = api.pattern_ids()
	var pats: Array = []
	for i in 200:
		var r = api.add_rect(Vector2(40 + (i % 20) * 50, 700 + (i / 20) * 48), Vector2(42, 42), 6.0)
		api.set_pattern(r, ids[i % ids.size()])
		pats.append(r)
	var people: Array = []
	for i in 3:
		people.append(api.add_mannequin(Vector2(1150 + 160 * i, 950), ["stand", "walk", "wave"][i], 420.0))
	for i in 4:
		api.add_text_box(Rect2(60 + i * 260, 60, 240, 240), "La luz de la tarde cae sobre los tejados de la calle. ".repeat(12), 12)
	api.select([])
	root.get_node("GlobalEvents").emit_safe("close_tool_panels")
	await create_timer(2.0).timeout
	var pm := root.get_node("PerformanceManager")
	pm.set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var dots: VectorPath = art.get_child(art.get_child_count() - 1)
	var band0: int = dots._lod_key[2]
	var n0: int = dots._lod_rings[1].size()
	K.check("los puntos pequeños llevan pocos vértices", n0 < 40, str(n0))
	var at: Vector2 = root.get_canvas_transform() * pats[4 * 20 + 8].global_position
	var z0 := cam.zoom.x
	var tex0: Texture2D = P._held["%d|fill" % pats[88].get_instance_id()][2]
	var sc0: float = people[0]._render_scale
	await zoom_by_wheel(at, 2, true)      # la primera vez, aparte
	var worst := await zoom_by_wheel(at, 16, true)
	var z1 := cam.zoom.x
	K.check("la rueda acerca", z1 > z0 * 2.0, "%.2f → %.2f" % [z0, z1])
	print("BENCH acercar: fotograma más largo %.1f ms" % worst)
	K.check("acercar sin paradas", worst < 80.0, "%.1f ms" % worst)
	await create_timer(1.6).timeout
	await K.shot("1_cerca")
	var tex1: Texture2D = P._held["%d|fill" % pats[88].get_instance_id()][2]
	var need: float = P.view_scale(pats[88]) * maxf(P.tile_size(P.get_def(ids[88 % ids.size()])).x, P.tile_size(P.get_def(ids[88 % ids.size()])).y)
	K.check("al parar, el patrón es nítido", tex1.get_width() >= minf(need, 512.0) * 0.7 or maxi(tex1.get_width(), tex1.get_height()) >= need, "%d → %d (hacen falta %.0f)" % [tex0.get_width(), tex1.get_width(), need])
	K.check("al parar, los puntos llevan más detalle", dots._lod_key[2] > band0 and dots._lod_rings[1].size() > n0, "%d → %d vértices" % [n0, dots._lod_rings[1].size()])
	var gap: float = load("res://script_gdscript/shapes/path_lod.gd").error_of(dots._lod_key[2]) / SG.screen_px(dots)
	K.check("error menor de 0,2 píxeles", gap <= 0.2, "%.3f px" % gap)
	# la persona, a la vista: se rehace a la nitidez nueva
	cam.position = people[1].global_position
	await create_timer(2.0).timeout
	await K.shot("2_persona")
	K.check("la persona se rehace nítida", people[1]._render_scale > sc0 * 1.3 or people[1]._detail_active(), "%.2f → %.2f" % [sc0, people[1]._render_scale])
	cam.position = ab.global_position + ab.artboard_size / 2.0
	await K.frames(4)
	var c := root.get_visible_rect().size / 2.0
	worst = await zoom_by_wheel(c, 18, false)
	print("BENCH alejar: fotograma más largo %.1f ms" % worst)
	K.check("alejar sin paradas", worst < 80.0, "%.1f ms" % worst)
	await create_timer(1.6).timeout
	await K.shot("3_lejos")
	# clic en un punto del arte: lo elige
	api.select([])
	var boxes: Array = dots.sub_rects()
	var small := 0
	for i in boxes.size():      # el más pequeño: a 4 unidades ya no hay nada
		if boxes[i].size.x < boxes[small].size.x:
			small = i
	var ring: PackedVector2Array = dots.hit_rings()[small]
	var mid := Vector2.ZERO
	for q in ring:
		mid += q / ring.size()
	var Hit = load("res://script_gdscript/utils/shape_hit.gd")
	K.check("clic en un punto: acierta; entre puntos: no", Hit.path_hit(dots, dots.to_global(mid), 0.5) and not Hit.path_hit(dots, dots.to_global(mid + Vector2(4, 0)), 0.5))
	K.check("caja del arte dentro de la página", Rect2(-820, -620, 1640, 1240).encloses(dots.subs_rect()), str(dots.subs_rect()))
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
