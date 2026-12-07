# =============================================================================
# RENDIMIENTO de funciones pesadas: polígonos y estrellas, luces con sombras,
# modelos 3D y filtros. Por escena: fotograma en reposo, zoom continuo, paneo
# y mover un objeto (la luz / un modelo / una figura) en vivo.
# Salida: líneas «E2E PERF <escena> <caso> <ms>» (sin aserciones duras salvo
# «no congela»: ningún caso con media > 50 ms).
#   test/run_e2e.sh features_perf_e2e
#   E2E_ENV="FEAT_ONLY=lights" → solo una escena (polygons|lights|3d|filters)
# =============================================================================
extends SceneTree

var K
var api
var fails := 0

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _perf(scene: String, label: String, v: float) -> void:
	print("E2E PERF %-9s %-26s %8.2f ms" % [scene, label, v])
	if v > 50.0:
		fails += 1
		print("FAIL %s %s congela (%.1f ms)" % [scene, label, v])

## Media de n fotogramas (process_frame, como effects_perf_e2e), con `step` antes de cada uno.
func _ms(n: int, step := Callable()) -> float:
	await K.frames(3)
	var t0 := Time.get_ticks_usec()
	for i in n:
		if step.is_valid():
			step.call(i)
		await process_frame
	return (Time.get_ticks_usec() - t0) / 1000.0 / n

func _measure(scene: String, ab: Node2D, mover: Node2D) -> void:
	await K.look_at(ab)
	var cam: Camera2D = K.canvas.camera
	var z0 := cam.zoom
	var p0 := cam.position
	await K.frames(30)   # horneados / cachés
	_perf(scene, "reposo", await _ms(90))
	_perf(scene, "zoom continuo", await _ms(60, func(i): cam.zoom = z0 * (1.0 + 0.4 * sin(i * 0.2))))
	cam.zoom = z0
	_perf(scene, "paneo", await _ms(60, func(i): cam.position = p0 + Vector2(sin(i * 0.15), cos(i * 0.15)) * 200.0))
	cam.position = p0
	if is_instance_valid(mover):
		var m0 := mover.position
		_perf(scene, "mover objeto", await _ms(60, func(i): mover.position = m0 + Vector2(sin(i * 0.2), cos(i * 0.2)) * 120.0))
		mover.position = m0
	ab.visible = false
	await K.frames(5)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://features_perf")
	if not await K.boot("modern"):
		print("RESULT: BOOT FAIL")
		quit(2)
		return
	api = K.api
	# medir el coste real: sin esperar al refresco del monitor ni límite de fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	var pm = root.get_node_or_null("PerformanceManager")
	if pm:
		pm.target_fps = 0   # si no, el gestor vuelve a limitar a 60 / 30 fps en reposo
	var only := OS.get_environment("FEAT_ONLY")

	if only == "" or only == "polygons":
		var ab: Node2D = await K.artboard(Vector2(2000, 1400), "Polígonos", Color.WHITE)
		var last: Node2D = null
		for i in 400:
			var c := ab.global_position + Vector2(60 + (i % 20) * 96, 60 + (i / 20) * 66)
			if i % 2 == 0:
				last = api.add_star(c, 30, 5 + i % 4, 0.5, "E%d" % i)
			else:
				last = api.add_polygon(c, 30, 3 + i % 6, 4.0, "P%d" % i)
		await _measure("polígonos", ab, last)

	if only == "" or only == "lights":
		var ab: Node2D = await K.artboard(Vector2(1600, 1100), "Luces", Color(0.85, 0.85, 0.85))
		for i in 150:
			var c := ab.global_position + Vector2(100 + (i % 15) * 95, 120 + (i / 15) * 90)
			if i % 3 == 0:
				api.add_rect(c, Vector2(50, 50), 0.0, "R%d" % i)
			elif i % 3 == 1:
				api.add_ellipse(c, Vector2(50, 50), "C%d" % i)
			else:
				api.add_star(c, 28, 5, 0.5, "S%d" % i)
		var lamp: Node2D = api.add_light(ab.global_position + Vector2(400, 300), "point", {"radius": 1400.0, "energy": 1.2, "shadows": true, "shadow_length": 120.0})
		api.add_light(ab.global_position + Vector2(1200, 300), "point", {"radius": 900.0, "energy": 1.0, "shadows": true, "color": Color(1, 0.6, 0.2)})
		api.add_light(ab.global_position + Vector2(800, 900), "point", {"radius": 1000.0, "energy": 0.8, "shadows": false})
		await _measure("luces", ab, lamp)

	if only == "" or only == "3d":
		var ab: Node2D = await K.artboard(Vector2(1600, 1000), "3D", Color.WHITE)
		var model: Node2D = null
		for i in 8:
			var c := ab.global_position + Vector2(200 + (i % 4) * 380, 260 + (i / 4) * 450)
			var src: Node2D = api.add_star(c, 120, 5, 0.5, "Est3D%d" % i) if i % 2 == 0 else api.add_rect(c, Vector2(200, 160), 20.0, "Rect3D%d" % i)
			var m = api.to_3d(src, {})
			if m:
				model = m
		await _measure("3d", ab, model)

	if only == "" or only == "filters":
		var ab: Node2D = await K.artboard(Vector2(1600, 1000), "Filtros", Color.WHITE)
		var last: Node2D = null
		var kinds := ["glass", "grain", "duotone", "neon", "halftone", "pixelate"]
		for i in 60:
			var c := ab.global_position + Vector2(100 + (i % 10) * 145, 120 + (i / 10) * 150)
			last = api.add_ellipse(c, Vector2(110, 110), "F%d" % i)
			api.set_prop(last, "fill_color", Color.from_hsv(float(i) / 60.0, 0.7, 0.9))
			api.add_filter(last, kinds[i % kinds.size()])
		await _measure("filtros", ab, last)

	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAIL" % fails))
	quit(1 if fails else 0)
