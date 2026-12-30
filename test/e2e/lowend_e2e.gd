# =============================================================================
# ORDENADOR ANTIGUO: detección automática, modo ligero y tiempos.
# Simulación del peor caso (2 núcleos, 3 GB, gráficos por software):
#   systemd-run --user --scope -q -p MemoryMax=3G -p MemorySwapMax=0 \
#     taskset -c 0,1 flatpak run --env=LIBGL_ALWAYS_SOFTWARE=1 \
#     --env=LP_NUM_THREADS=2 \
#     --env=__EGL_VENDOR_LIBRARY_FILENAMES=/usr/lib/x86_64-linux-gnu/GL/default/share/glvnd/egl_vendor.d/50_mesa.json \
#     --env=__GLX_VENDOR_LIBRARY_NAME=mesa --command=godot org.godotengine.Godot \
#     --path . --screen 1 --rendering-driver opengl3 -s res://test/e2e/lowend_e2e.gd
# En un equipo normal (sin esas opciones) comprueba que NO entra en modo ligero.
# LOWEND_EXPECT=light|normal fuerza lo que se espera de la detección.
# =============================================================================
extends SceneTree

const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")
const VMat = preload("res://script_gdscript/shapes/vector_material.gd")

var K
var fails := 0

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(ok: bool, msg: String) -> void:
	print("LOWEND ", "OK   " if ok else "FAIL ", msg)
	if not ok:
		fails += 1

func _ms(n: int, step: Callable = Callable()) -> float:
	var best := INF
	for r in 2:
		var t0 := Time.get_ticks_usec()
		for i in n:
			if step.is_valid():
				step.call(i)
			await process_frame
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0 / n)
	return best

## `or_image`: también cuenta el que duerme porque ya se ve su imagen filtrada guardada.
func _groups(list: Array, or_image := false) -> int:
	var c := 0
	for r in list:
		var fx = r.get_node_or_null(FilterFx.NAME)
		if fx and (fx._group.is_valid() or (or_image and fx._asleep)):
			c += 1
	return c

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://lowend")
	if not await K.boot("modern"):
		quit(1)
		return
	var pm = root.get_node("PerformanceManager")
	var soft: bool = pm.software_gpu
	var expect := OS.get_environment("LOWEND_EXPECT")
	if expect == "":
		expect = "light" if soft else "normal"
	print("LOWEND equipo: gpu=%s clase=%s ligero=%s método=%s" % [pm.gpu_name, pm.quality_preset, pm.light_mode, RenderingServer.get_current_rendering_method()])
	_check(pm.light_mode == (expect == "light"), "detección automática: modo %s (esperado %s)" % ["ligero" if pm.light_mode else "normal", expect])
	if soft:
		_check(pm.quality_preset == "potato", "gráficos por software → clase mínima (%s)" % pm.quality_preset)
		_check(pm.renderer_api == pm.RendererAPI.GL_COMPATIBILITY, "detecta el OpenGL que funciona de verdad")

	# Configuración ▸ Ventana: la opción existe
	var ws = load("res://script_gdscript/ui/WindowSettings.gd").new()
	root.add_child(ws)
	await K.frames(2)
	var has_btns: bool = ws.find_child("Perf_light", true, false) != null and ws.find_child("Perf_auto", true, false) != null
	var info := ws.find_child("PerfInfo", true, false) as Label
	_check(has_btns and info != null and info.text != "", "Configuración: Rendimiento (Automático / Ligero / Normal) — «%s»" % (info.text if info else ""))
	ws.queue_free()

	# Forzar modo ligero para medir (y comprobar el cambio en caliente)
	var prev_choice: String = pm.quality_choice
	pm.set_quality_choice("light")
	_check(pm.light_mode and Engine.max_fps <= 30, "Ligero en caliente: 30 FPS (max_fps=%d)" % Engine.max_fps)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	pm.target_fps = 0

	var ab: Node2D = await K.artboard(Vector2(2000, 1400), "Antiguo", Color.WHITE)
	await K.look_at(ab)
	var base := await _ms(15)
	print("LOWEND base (mesa vacía) %.2f ms" % base)

	# Filtros: 40 objetos × 3
	var fl: Array = []
	for i in 40:
		var r: Node2D = K.api.add_rect(Vector2(100 + (i % 8) * 220, 100 + (i / 8) * 250), Vector2(150 + i, 130))   # distintos: los iguales comparten imagen
		r.set_meta("filters", [FilterFx.make("hue_saturation"), FilterFx.make("vignette"), FilterFx.make("sharpen")])
		FilterFx.sync(r)
		fl.append(r)
	await K.frames(6)
	var g0 := _groups(fl)
	var cam: Camera2D = K.canvas.camera
	var z0 := cam.zoom
	var frest := await _ms(15)
	pm.begin_interaction()
	await K.frames(2)
	var g1 := _groups(fl)
	var fdrag := await _ms(15, func(i: int) -> void:
		pm.begin_interaction()
		cam.zoom = z0 * (1.0 + 0.02 * (i % 10)))
	cam.zoom = z0
	_check(g0 == 40 and g1 == 0, "al arrastrar se quitan los filtros (%d → %d)" % [g0, g1])
	var t_back := Time.get_ticks_msec()
	while (_groups(fl, true) < 40 or pm.interacting) and Time.get_ticks_msec() - t_back < 3000:
		await create_timer(0.05).timeout
	print("LOWEND los filtros vuelven en %d ms" % (Time.get_ticks_msec() - t_back))
	var g2 := _groups(fl, true)
	_check(g2 == 40 and not pm.interacting, "al soltar vuelven (%d)" % g2)
	print("LOWEND filtros 40×3: quieto %.2f ms · arrastrando (modo ligero) %.2f ms" % [frest, fdrag])
	_check(fdrag < frest, "arrastrar con filtros más rápido en modo ligero (%.2f < %.2f ms)" % [fdrag, frest])
	for r in fl:
		r.queue_free()
	await K.frames(3)

	# Materiales: 60 objetos
	var ids: Array = VMat.library_order()
	var mats: Array = []
	for i in 60:
		var r2: Node2D = K.api.add_rect(Vector2(100 + (i % 10) * 180, 100 + (i / 10) * 200), Vector2(130, 100), 10.0)
		VMat.assign(r2, String(ids[i % ids.size()]), ab)
		mats.append(r2)
	await K.frames(6)
	print("LOWEND materiales 60: %.2f ms" % await _ms(15))
	for m in mats:
		m.queue_free()
	await K.frames(3)

	# Luz con sombras: menos copias en modo ligero
	var lshapes: Array = []
	for i in 20:
		var r3: Node2D = K.api.add_rect(Vector2(300 + (i % 5) * 300, 300 + (i / 5) * 250), Vector2(120, 90))
		lshapes.append(r3)
	var light: Node2D = K.api.add_light(Vector2(1000, 100), "point", {"shadows": true}) if K.api.has_method("add_light") else null
	if light:
		await K.frames(6)
		var lmove := await _ms(15, func(i: int) -> void: light.position.x = 900 + (i % 10) * 20)
		var LS = load("res://script_gdscript/shapes/light_shadow_node.gd")
		_check(LS.budget <= 20, "sombras de luz: como mucho 20 copias (%d)" % LS.budget)
		print("LOWEND mover luz con 20 sombras: %.2f ms" % lmove)
		light.queue_free()
	for r in lshapes:
		r.queue_free()

	pm.set_quality_choice(prev_choice)
	print("RESULT: ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
