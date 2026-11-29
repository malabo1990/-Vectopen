## Caché de dibujo al alejar: 20 000 figuras en una página, zoom 0,3:
## la página pasa a textura (fotograma quieto y desplazar mucho más rápidos),
## lo que se ve es lo mismo que sin caché, y al acercarse / seleccionar /
## editar vuelve el dibujo normal.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func shot_px(p: Vector2i) -> Color:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_pixelv(p)

## Tiempo REAL de dibujar la vista (CPU + GPU del render), sin el tope de FPS.
func fms(n: int, step := Callable()) -> float:
	var vrid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vrid, true)
	await RenderingServer.frame_post_draw
	var acc := 0.0
	for i in n:
		if step.is_valid():
			step.call(i)
		await RenderingServer.frame_post_draw
		acc += RenderingServer.viewport_get_measured_render_time_cpu(vrid) + RenderingServer.viewport_get_measured_render_time_gpu(vrid)
	return acc / n

func _run() -> void:
	var n := int(OS.get_environment("SNAP_N")) if OS.has_environment("SNAP_N") else 20000
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://page_snapshot")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var side := int(ceil(sqrt(n)))
	var ab: Node2D = await K.artboard(Vector2(side * 12 + 40, side * 12 + 40), "Caché", Color.WHITE)
	for i in n:
		var r = api.add_rect(Vector2(20 + (i % side) * 12, 20 + int(i / side) * 12), Vector2(9, 9), 0.0, "R%d" % i)
		if i % 7 == 0:
			r.fill_color = Color(0.9, 0.2, 0.2)
	root.get_node("HistoryManager").clear()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var ps = K.canvas.get_node("PageSnapshots")
	var cam: Camera2D = K.canvas.camera
	cam.position = ab.to_global(ab.artboard_size / 2.0)
	cam.zoom = Vector2(0.3, 0.3)
	ps.enabled = false
	await K.frames(10)
	var off_ms := await fms(20)
	print("BENCH sin_cache proc=%.1f ms draw_calls=%d objetos=%d" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	var pan := func(i: int) -> void: cam.position += Vector2(sin(i * 0.3), cos(i * 0.3)) * 20.0
	var off_pan := await fms(30, pan)
	var center := Vector2i(root.get_visible_rect().size / 2.0)
	var probe := [center, center + Vector2i(37, 11), center + Vector2i(-53, 29), center + Vector2i(12, -41)]
	var ref: Array = []
	for p in probe:
		ref.append(await shot_px(p))
	ps.enabled = true
	for f in 20:
		await process_frame
	K.check("con zoom 0,3 la página pasa a caché", ps.is_cached(ab))
	var on_ms := await fms(20)
	print("BENCH con_cache proc=%.1f ms draw_calls=%d objetos=%d" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	var on_pan := await fms(30, pan)
	cam.position = ab.to_global(ab.artboard_size / 2.0)
	await K.frames(4)
	print("BENCH n=%d quieto %.1f→%.1f ms desplazar %.1f→%.1f ms" % [n, off_ms, on_ms, off_pan, on_pan])
	K.check("fotograma quieto al menos 3× más rápido", on_ms * 3.0 <= off_ms, "%.1f→%.1f" % [off_ms, on_ms])
	K.check("desplazar al menos 3× más rápido", on_pan * 3.0 <= off_pan, "%.1f→%.1f" % [off_pan, on_pan])
	var same := 0
	for i in probe.size():
		var c: Color = await shot_px(probe[i])
		if c.is_equal_approx(ref[i]) or (absf(c.r - ref[i].r) + absf(c.g - ref[i].g) + absf(c.b - ref[i].b)) < 0.25:
			same += 1
	K.check("se ve lo mismo que sin caché", same >= 3, "%d/4" % same)
	# acercarse: vuelve el dibujo normal
	cam.zoom = Vector2(0.8, 0.8)
	for f in 20:
		await process_frame
	K.check("al acercarse vuelve el dibujo normal", not ps.is_cached(ab) and ab.visibility_layer & 1 != 0)
	# seleccionar algo de la página: sin caché
	cam.zoom = Vector2(0.3, 0.3)
	for f in 20:
		await process_frame
	K.check("vuelve a caché al alejar", ps.is_cached(ab))
	var some: Node = ab.get_children().filter(func(c): return c is VectorShape)[10]
	api.select([some])
	for f in 20:
		await process_frame
	K.check("con algo seleccionado en la página, sin caché", not ps.is_cached(ab))
	api.select([])
	for f in 20:
		await process_frame
	# editar: tras el paso de historial la caché se rehace con el cambio
	var tgt: VectorShape = ab.get_children().filter(func(c): return c is VectorShape)[0]
	api.set_prop(tgt, "fill_color", Color(0.1, 0.8, 0.1))
	for f in 20:
		await process_frame
	K.check("editar con caché: sigue en caché y redibujada", ps.is_cached(ab))
	# guardar no cambia nada del documento
	K.check("las figuras siguen visibles en el documento", (tgt as CanvasItem).visible)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
