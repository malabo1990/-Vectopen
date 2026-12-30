## DOCUMENTOS PESADOS: cuánto tarda y cuánto gasta cada caso (arte con miles de
## puntos, patrones, Repetir, personas 3D, foto con patrón, dibujo importado y
## mucho texto). SOLO_GESTOS=caso1,caso2 para medir algunos. Sin topes de fps.
## Salida: «BENCH caso …» y el dibujo se comprueba con una captura.
extends SceneTree
var K
var api
var cam: Camera2D
var ab: Node2D
const CASES := ["vacio", "puntos", "patrones", "repetir", "personas", "foto", "dibujo", "texto"]

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))

func _ticks() -> int:      # tiempo de CPU del proceso, en centésimas
	var s := FileAccess.open("/proc/self/stat", FileAccess.READ).get_line().get_slice(") ", 1).split(" ")
	return int(s[11]) + int(s[12])

func _rss() -> float:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	for i in 60:
		var l := f.get_line()
		if l.begins_with("VmRSS"):
			return int(l.get_slice(":", 1)) / 1024.0
	return 0.0

## [media, p95, peor] en ms por fotograma llamando a `step` antes de cada uno.
func _measure(n: int, step: Callable) -> Array:
	var ms: Array = []
	for i in n:
		var t := Time.get_ticks_usec()
		step.call(i)
		await process_frame
		RenderingServer.force_sync()
		ms.append((Time.get_ticks_usec() - t) / 1000.0)
	var sum := 0.0
	for v in ms:
		sum += v
	ms.sort()
	return [snappedf(sum / n, 0.1), snappedf(ms[int(n * 0.95)], 0.1), snappedf(ms[-1], 0.1)]

func _make(c: String) -> void:
	match c:
		"puntos":
			api.make_art("ht_classic", null, {"cell": 7})
			api.make_art("stippling", null, {})
		"patrones":
			var ids: Array = api.pattern_ids()
			for i in 300:
				var r = api.add_rect(Vector2(40 + (i % 20) * 58, 40 + (i / 20) * 58), Vector2(50, 50), 8.0)
				api.set_pattern(r, ids[i % ids.size()])
		"repetir":
			var s = api.add_star(Vector2(60, 60), 14, 5)
			api.make_repeat([s], {"mode": "grid", "cols": 40, "rows": 25, "gap_x": 1, "gap_y": 4})
		"personas":
			for i in 6:
				api.add_mannequin(Vector2(130 + 190 * i, 450), ["stand", "walk", "run", "sit", "wave", "hero"][i], 700.0)
		"foto":
			for i in 2:
				var img := Image.create(2400, 1800, false, Image.FORMAT_RGB8)
				for y in 60:
					for x in 80:
						img.fill_rect(Rect2i(x * 30, y * 30, 30, 30), Color.from_hsv(x / 80.0, 0.5, 0.4 + 0.5 * y / 60.0))
				var p := "user://heavy_%d.png" % i
				img.save_png(p)
				var sp = api.add_image(p, Vector2(300 + 600 * i, 450))
				sp.scale = Vector2.ONE * 0.24
				sp.position = Vector2(300 + 600 * i, 450)
				api.set_pattern(sp, api.pattern_ids()[3 + i])
		"dibujo":
			var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='1200' height='900'>"
			for i in 3000:
				var cx := 15.0 + (i % 60) * 20.0
				var cy := 10.0 + (i / 60) * 18.0
				var d := "M"
				for k in 8:
					var a := TAU * k / 8.0
					var r := 9.0 if k % 2 == 0 else 5.0
					d += "%.1f %.1f " % [cx + cos(a) * r, cy + sin(a) * r] + ("L" if k < 7 else "Z")
				svg += "<path d='%s' fill='#%02x%02x90' stroke='#222' stroke-width='0.6'/>" % [d, i % 256, (i * 7) % 256]
			api.import_svg(svg + "</svg>")
		"texto":
			var par := "La luz de la tarde cae sobre los tejados y cada calle guarda un color distinto. "
			for i in 12:
				api.add_text_box(Rect2(30 + (i % 4) * 290, 30 + (i / 4) * 290, 270, 270), par.repeat(9), 11)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://heavy")
	K.check("arranque", await K.boot("smart"))
	api = K.api
	cam = K.canvas.camera
	var pm := root.get_node("PerformanceManager")
	print("INFO %s · ligero=%s · %d núcleos" % [pm.gpu_name, pm.light_mode, OS.get_processor_count()])
	var want := OS.get_environment("SOLO_GESTOS")
	for c: String in (want.split(",") if want != "" else CASES):
		ab = await K.artboard(Vector2(1200, 900), c)
		await K.look_at(ab)
		var m0 := _rss()
		var t := Time.get_ticks_usec()
		_make(c)
		var t_make := (Time.get_ticks_usec() - t) / 1000.0
		await K.frames(3)
		RenderingServer.force_sync()
		var t_seen := (Time.get_ticks_usec() - t) / 1000.0
		api.select([])
		root.get_node("GlobalEvents").emit_safe("close_tool_panels")
		await create_timer(1.5).timeout
		await K.shot(c)
		pm.set_idle_render(false)
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		var p0 := cam.position
		var z0 := cam.zoom
		var pan := await _measure(60, func(i: int) -> void: cam.position = p0 + Vector2(sin(i * 0.2) * 90.0, cos(i * 0.2) * 50.0))
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		cam.position = p0
		var zoom := await _measure(40, func(i: int) -> void: cam.zoom = z0 * (1.0 + 1.5 * i / 40.0))
		cam.zoom = z0
		await K.frames(10)
		var o: Node2D = null
		for x in ab.get_children():
			if x is Node2D and not String(x.name).begins_with("_") and not x.has_meta(&"_vectopen_internal") and "position" in x and (x.has_meta("shape_type") or x is VectorShape or x is Path2D or x is Sprite2D or x.has_method("is_mannequin")):
				o = x
				break
		var drag := [0, 0, 0]
		if o:
			api.select([o])
			await K.frames(6)
			var q := o.position
			drag = await _measure(40, func(i: int) -> void: o.position = q + Vector2(i, i * 0.5))
			o.position = q
			api.select([])
			await K.frames(6)
		pm.set_idle_render(true)
		await create_timer(4.5).timeout
		var c0 := _ticks()
		await create_timer(3.0).timeout
		var idle := (_ticks() - c0) / 3.0
		print("BENCH %-9s crear %.0f ms · verse %.0f ms · mover vista %s · zoom %s · arrastrar %s · reposo %.1f %% CPU · %d dibujos · RAM +%.0f MB (total %.0f) · vídeo %.0f MB" % [c, t_make, t_seen, pan, zoom, drag, idle, draws, _rss() - m0, _rss(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
