# =============================================================================
# LOTES con CIENTOS DE MILES de figuras (bulk_tile.gd).
#  1. Fidelidad: 400 figuras variadas dibujadas como nodos y como lote → la
#     misma imagen (diferencia de píxeles casi nula).
#  2. Benchmark: N figuras variadas (rectángulos, elipses, estrellas,
#     polígonos y trazados, tamaños y colores distintos) en una página:
#     crear, fps con todo a la vista, desplazar, zoom, al 100 %, clic que
#     saca una figura, memoria, guardar y cargar (mismo número de figuras).
#   E2E_TIMEOUT=3000 E2E_ENV="BULK_N=500000" test/run_e2e.sh bulk_benchmark_e2e
#   VECTOPEN_BULK=0 en E2E_ENV → sin lotes (comparar)
# =============================================================================
extends SceneTree

var Ser
const BG = preload("res://script_gdscript/canvas/bulk_geom.gd")

var fails := 0
var N := 100000
var canvas

func _init() -> void:
	N = int(OS.get_environment("BULK_N")) if OS.has_environment("BULK_N") else 100000
	_run.call_deferred()
	create_timer(float(OS.get_environment("BULK_TIMEOUT")) if OS.has_environment("BULK_TIMEOUT") else 2900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func check(name: String, ok: bool, extra: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ("" if extra == "" else "  [" + extra + "]"))
	if not ok:
		fails += 1

func bench(key: String, value) -> void:
	print("BENCH %s=%s" % [key, str(value)])

func frames(n: int = 2) -> void:
	for i in n:
		await process_frame

func frame_ms(n: int, step: Callable = Callable()) -> float:
	await RenderingServer.frame_post_draw
	var t0 := Time.get_ticks_usec()
	for i in n:
		if step.is_valid():
			step.call(i)
		await process_frame
	await RenderingServer.frame_post_draw
	return (Time.get_ticks_usec() - t0) / 1000.0 / float(n)

## Mismo valor tras pasar por JSON (en el archivo, 5 y 5.0 son lo mismo).
static func _norm(d) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(d)))

func mem_mb() -> float:
	return OS.get_static_memory_usage() / 1048576.0

static func _c(rng: RandomNumberGenerator, a: float = 1.0) -> Array:
	return [rng.randf(), rng.randf(), rng.randf(), a]

## Figura variada número i en (x, y).
static func make_item(rng: RandomNumberGenerator, i: int, x: float, y: float) -> Dictionary:
	var base := {"name": "F%d" % i, "pos": [x, y], "rot": 0.0 if i % 3 else rng.randf_range(-0.6, 0.6),
		"scale": [1.0, 1.0], "visible": true, "fill": _c(rng), "stroke": _c(rng, 1.0),
		"stroke_w": [0.0, 1.0, 1.5, 2.0][i % 4]}
	var w := rng.randf_range(6, 22)
	var h := rng.randf_range(6, 22)
	match i % 5:
		0:
			base.merge({"kind": "rect", "size": [w, h], "corner": 0.0})
		1:
			base.merge({"kind": "circle", "size": [w, w], "shape_mode": "whole", "start_angle_deg": 0.0,
				"end_angle_deg": 360.0, "inner_radius_ratio": 0.5})
		2:
			base.merge({"kind": "star", "size": [w, w], "points_count": 5 + i % 3, "inner_radius_ratio": 0.45,
				"corner_radius": 0.0, "inner_corner_radius": -1.0, "star_angle": 0.0})
		3:
			base.merge({"kind": "poly", "verts": [[0, 0], [w, 0], [w * 0.6, h], [-w * 0.2, h * 0.7]], "closed": true,
				"corner_radius": 0.0, "poly_angle": 0.0, "poly_aspect": 1.0, "radius": 70.0, "regular": false, "sides": 4})
		4:
			base.merge({"kind": "path", "pts": [[0, 0], [w, h * 0.3], [w * 0.4, h]],
				"in": [[0, 0], [0, -h * 0.3], [w * 0.2, 0]], "out": [[w * 0.2, 0], [0, h * 0.3], [0, 0]],
				"path_closed": i % 10 != 4})
	return base

func items(n: int, cols: int, gap: float, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var out: Array = []
	out.resize(n)
	for i in n:
		out[i] = make_item(rng, i, 15.0 + (i % cols) * gap, 15.0 + int(i / cols) * gap)
	return out

func _count(n: Node) -> int:
	var c := 0
	for ch in n.get_children():
		if ch is BulkTile:
			c += (ch as BulkTile).count
		elif ch is VectorShape or ch is Path2D:
			c += 1
	return c

func _run() -> void:
	Ser = load("res://scripts/canvas/canvas_serializer.gd")
	DisplayServer.window_set_current_screen(mini(1, DisplayServer.get_screen_count() - 1))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	for _w in 600:
		if Engine.has_meta(&"vectopen_startup_done"):
			break
		await process_frame
	await frames(30)
	root.get_node("GlobalUI").set_ui_mode("smart")
	await frames(10)
	var pm = root.get_node("PerformanceManager")
	pm.set_quality("ultra")
	pm.set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	canvas = get_first_node_in_group("_vectopen_canvas")
	var cam: Camera2D = canvas.camera
	var mgr = canvas.get_node("manager_script")
	var api = root.get_node("PluginManager").api
	var ab: Node2D = mgr.get_active_artboard()
	var side: float = ceil(sqrt(float(N))) * 30.0 + 30.0
	if ab == null:
		ab = api.add_artboard(Vector2(side, side), "Lotes")
	ab.artboard_size = Vector2(side, side)
	api.set_active_artboard(ab)
	await frames(2)
	bench("lotes", BG.enabled)
	# ── 1. FIDELIDAD: nodos frente a lote ──
	if BG.enabled and not OS.has_environment("BULK_SKIP_FIDELITY"):
		var set400 := items(400, 20, 30.0, 7)
		var keep: Array = ab.get_children()
		var fresh := func() -> Array:
			return ab.get_children().filter(func(c): return not (c in keep))
		var cnt := func() -> int:
			var c := 0
			for ch in fresh.call():
				c += (ch as BulkTile).count if ch is BulkTile else (1 if (ch is VectorShape or ch is Path2D) else 0)
			return c
		cam.position = ab.global_position + Vector2(310, 310)
		cam.zoom = Vector2.ONE * 1.4
		BG.enabled = false
		Ser.instantiate_elements(ab, set400)
		BG.enabled = true
		await frames(12)
		await RenderingServer.frame_post_draw
		var img_nodes := root.get_texture().get_image()
		for ch in fresh.call():
			ab.remove_child(ch)
			ch.free()
		Ser.instantiate_elements(ab, set400)
		var tiles: Array = fresh.call().filter(func(c): return c is BulkTile)
		check("400 figuras sencillas → lote (%d bloques)" % tiles.size(), tiles.size() >= 1 and cnt.call() == 400, str(cnt.call()))
		await frames(12)
		await RenderingServer.frame_post_draw
		var img_bulk := root.get_texture().get_image()
		var diff := 0
		var tot := 0
		var vr := Rect2i(Vector2i(200, 150), Vector2i(img_nodes.get_width() - 900, img_nodes.get_height() - 300))
		for y in range(vr.position.y, vr.end.y, 2):
			for x in range(vr.position.x, vr.end.x, 2):
				tot += 1
				var a := img_nodes.get_pixel(x, y)
				var b := img_bulk.get_pixel(x, y)
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.25:
					diff += 1
		var pct := 100.0 * diff / maxf(tot, 1)
		bench("fidelidad_pixeles_distintos_pct", snappedf(pct, 0.01))
		check("el lote se ve igual que los nodos (< 0,5 % de píxeles distintos)", pct < 0.5, "%.2f %%" % pct)
		img_nodes.save_png("user://bulk_nodes.png")
		img_bulk.save_png("user://bulk_lote.png")
		var ser_fresh := func() -> Array:
			var out: Array = []
			for ch in fresh.call():
				if ch is BulkTile:
					out.append_array(ch.serialized())
				elif ch is VectorShape or ch is Path2D:
					out.append(Ser._serialize_element(ch))
			return out
		var back: Array = ser_fresh.call()
		check("guardar el lote devuelve las 400 figuras idénticas", back.size() == 400 and _norm(back[123]) == _norm(set400[123]))
		# clic: saca la figura como nodo, en su sitio
		var target: Dictionary = set400[210]
		var gp: Vector2 = ab.to_global(Vector2(target["pos"][0], target["pos"][1]) + Vector2(2, 2))
		var mt = canvas.current_tool
		var got: Node2D = mt._shape_at(gp) if mt and mt.has_method("_shape_at") else null
		check("clic en una figura del lote: sale como nodo", got != null and not (got is BulkTile) and String(got.name).begins_with("F"), str(got))
		if got:
			check("la figura sacada es la del clic (F210)", String(got.name) == "F210", String(got.name))
			check("sigue habiendo 400 figuras", cnt.call() == 400, str(cnt.call()))
			var back2: Array = ser_fresh.call()
			var same_order := back2.size() == 400
			for k in 400:
				if same_order and String(back2[k]["name"]) != String(set400[k]["name"]):
					same_order = false
			check("el orden de apilado no cambia al sacarla", same_order)
		for ch in fresh.call():
			ab.remove_child(ch)
			ch.free()
		await frames(4)
	# ── 2. BENCHMARK ──
	var mem0 := mem_mb()
	bench("N", N)
	var cols := int(ceil(sqrt(float(N))))
	var t0 := Time.get_ticks_msec()
	var data := items(N, cols, 30.0, 42)
	bench("generar_datos_ms", Time.get_ticks_msec() - t0)
	var mem_data := mem_mb()
	var page: Node2D = ab
	t0 = Time.get_ticks_msec()
	Ser.instantiate_elements(page, data)
	var t_create := Time.get_ticks_msec() - t0
	data = []
	await frames(5)
	bench("crear_ms", t_create)
	bench("figuras", _count(page))
	bench("nodos_bloque", page.get_children().filter(func(c): return c is BulkTile).size())
	var lote_b := 0
	for c in page.get_children():
		if c is BulkTile:
			lote_b += (c as BulkTile).cpu_bytes()
	bench("lote_bytes_por_figura_cpu", snappedf(float(lote_b) / maxf(N, 1), 0.1))
	var size := Vector2(cols * 30.0 + 30.0, ceil(float(N) / cols) * 30.0 + 30.0)
	var vs := root.get_visible_rect().size
	cam.position = page.global_position + size * 0.5
	cam.zoom = Vector2.ONE * clampf(minf(vs.x / size.x, vs.y / size.y) * 0.9, 0.005, 4.0)
	await frames(20)
	bench("fps_todo_visible", snappedf(1000.0 / await frame_ms(60), 0.1))
	bench("mem_doc_mb", snappedf(mem_mb() - mem0, 1))
	bench("mem_doc_sin_datos_generados_mb", snappedf(mem_mb() - mem0 - (mem_data - mem0), 1))
	bench("vram_mb", snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 1))
	var z0 := cam.zoom
	var p0 := cam.position
	bench("fps_desplazar", snappedf(1000.0 / await frame_ms(90, func(i): cam.position = p0 + Vector2(sin(i * 0.1), cos(i * 0.1)) * 200.0 / z0.x), 0.1))
	bench("fps_zoom", snappedf(1000.0 / await frame_ms(90, func(i): cam.zoom = z0 * (1.0 + 0.5 * sin(i * 0.07))), 0.1))
	cam.zoom = Vector2.ONE
	await frames(10)
	bench("fps_zoom_100", snappedf(1000.0 / await frame_ms(60), 0.1))
	bench("fps_zoom_100_desplazar", snappedf(1000.0 / await frame_ms(90, func(i): cam.position = p0 + Vector2(i * 40.0, 0)), 0.1))
	# clic en una figura del centro
	var mt2 = canvas.current_tool
	if BG.enabled and mt2 and mt2.has_method("_shape_at"):
		var ci := int(N / 2) + int(cols / 2)
		ci -= ci % 5   # un rectángulo (los trazados tienen huecos)
		var gpos: Vector2 = page.to_global(Vector2(15.0 + (ci % cols) * 30.0 + 2.0, 15.0 + int(ci / cols) * 30.0 + 2.0))
		cam.position = gpos
		await frames(3)
		t0 = Time.get_ticks_usec()
		var hit: Node2D = mt2._shape_at(gpos)
		bench("clic_sacar_figura_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.01))
		check("clic en el centro de %d figuras saca una figura" % N, hit != null and not (hit is BulkTile), str(hit))
	# guardar y cargar
	var before := _count(page)
	var path := OS.get_cache_dir().path_join("vectopen_bulk_%d.vtp" % N)
	var dr = root.get_node("DataRepository")
	t0 = Time.get_ticks_msec()
	var saved: String = dr.save_project(path)
	bench("guardar_ms", Time.get_ticks_msec() - t0)
	bench("archivo_mb", snappedf(FileAccess.get_file_as_bytes(saved).size() / 1048576.0, 0.01) if saved != "" else -1)
	if OS.has_environment("VECTOPEN_PERF"):
		# qué temporizadores saltan mientras se abre (parones ajenos al despertar)
		for tm_n in root.find_children("*", "Timer", true, false):
			var tn: Timer = tm_n
			tn.timeout.connect(func() -> void:
				print("[perf] temporizador %s (t=%d)" % [tn.get_path(), Time.get_ticks_msec()]))
	t0 = Time.get_ticks_msec()
	var ok: bool = dr.load_project(saved) if saved != "" else false
	bench("cargar_archivo_ms", Time.get_ticks_msec() - t0)
	bench("t_tras_cargar_archivo", Time.get_ticks_msec())
	var page2: Node2D = mgr.get_active_artboard()
	var _tl := Time.get_ticks_msec()
	for _w in 3000:
		if not page2.is_dormant and page2._waking_queue.is_empty():
			break
		await process_frame
		if OS.has_environment("VECTOPEN_PERF"):
			var now := Time.get_ticks_msec()
			print("[perf] fotograma %d ms (proceso %.0f ms, físicas %.0f ms, objetos %d, nodos %d)" % [now - _tl,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			_tl = now
	bench("cargar_ms", Time.get_ticks_msec() - t0)
	bench("t_fin_carga", Time.get_ticks_msec())
	var after := _count(page2)
	check("guardar y cargar: %d de %d figuras" % [after, before], ok and after == before)
	bench("mem_tras_cargar_mb", snappedf(mem_mb(), 1))
	cam.position = page2.global_position + size * 0.5
	cam.zoom = z0
	await frames(20)
	bench("fps_todo_visible_tras_cargar", snappedf(1000.0 / await frame_ms(60), 0.1))
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if fails == 0 else "%d FAIL" % fails))
	quit(1 if fails else 0)
