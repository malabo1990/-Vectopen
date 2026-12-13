# =============================================================================
# RENDIMIENTO de las funciones nuevas de la 0.4 en la app real:
#   · Fusión 3D falso con sombra: rehacer al cambiar pasos (barra de arrastre);
#   · CAD: resolver 60 objetos con 120 restricciones (lo que pasa al arrastrar);
#   · Materiales: 100 objetos con material en reposo / zoom;
#   · Filtros nuevos: 40 objetos con 3 filtros de la pila.
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/perf_040_e2e.gd
# =============================================================================
extends SceneTree

const Blend = preload("res://script_gdscript/shapes/blend.gd")
const Solver = preload("res://script_gdscript/cad/parametric_solver.gd")
const VMat = preload("res://script_gdscript/shapes/vector_material.gd")
const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")

var K
var fails := 0

func _init() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(ok: bool, msg: String) -> void:
	print("PERF ", "OK   " if ok else "FAIL ", msg)
	if not ok:
		fails += 1

func _ms(n: int, step: Callable = Callable()) -> float:
	var best := INF
	for r in 3:
		var t0 := Time.get_ticks_usec()
		for i in n:
			if step.is_valid():
				step.call(i)
			await process_frame
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0 / n)
	return best

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://perf_040")
	if not await K.boot("modern"):
		quit(1)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	var pm = root.get_node_or_null("PerformanceManager")
	if pm:
		pm.target_fps = 0
	var ab: Node2D = await K.artboard(Vector2(2000, 1400), "Perf040", Color.WHITE)
	await K.look_at(ab)
	var base := await _ms(20)
	print("PERF base vacío %.2f ms" % base)

	# ── Fusión 3D falso con sombra ─────────────────────────────────────────
	var star: Node2D = K.api.add_rect(Vector2(400, 400), Vector2(200, 140), 12.0)
	var g: Node2D = Blend.make_transform(star, {"steps": 24, "shadow": true})
	await K.frames(4)
	_check(g != null, "fusión 3D creada")
	if g:
		var t0 := Time.get_ticks_usec()
		for k in 20:
			Blend.write_prop(g, "blend_steps", 10 + k * 2)
		var per := (Time.get_ticks_usec() - t0) / 1000.0 / 20.0
		_check(per < 25.0, "fusión con sombra: rehacer al cambiar pasos %.2f ms (< 25)" % per)
		var ms := await _ms(20, func(i: int) -> void: Blend.write_prop(g, "blend_steps", 12 + (i % 20)))
		_check(ms < base + 12.0, "fusión con sombra: arrastrar la barra de pasos %.2f ms/fotograma (base %.2f)" % [ms, base])
		Blend.write_prop(g, "blend_shadow", false)
		await K.frames(3)
		var ms2 := await _ms(20, func(i: int) -> void: Blend.write_prop(g, "blend_steps", 12 + (i % 20)))
		print("PERF fusión SIN sombra: arrastrar pasos %.2f ms/fotograma" % ms2)
		g.queue_free()
		await K.frames(3)

	# ── CAD ────────────────────────────────────────────────────────────────
	var holder := Node2D.new()
	holder.name = "CadPerf"
	ab.add_child(holder)
	var nodes := {}
	for i in 60:
		var r: Node2D = K.api.add_rect(Vector2(100 + (i % 10) * 150, 700 + (i / 10) * 100), Vector2(80, 50))
		r.get_parent().remove_child(r)
		holder.add_child(r)
		r.name = "R%d" % i
		nodes[r.name] = r
	var sys := Solver.new_system()
	for i in 59:
		Solver.add_constraint(sys, {"type": "hdistance", "a": "R%d" % i, "b": "R%d" % (i + 1), "value": 150.0})
		Solver.add_constraint(sys, {"type": "horizontal", "a": "R%d" % i, "b": "R%d" % (i + 1)})
	var t1 := Time.get_ticks_usec()
	for k in 10:
		(nodes["R0"] as Node2D).position.x += 3.0
		Solver.solve(sys, nodes, "R0")
	var solve_ms := (Time.get_ticks_usec() - t1) / 1000.0 / 10.0
	_check(solve_ms < 8.0, "CAD: resolver 60 objetos / 118 restricciones %.2f ms (< 8)" % solve_ms)
	holder.queue_free()
	await K.frames(3)

	# ── Materiales ─────────────────────────────────────────────────────────
	var ids: Array = VMat.library_order()
	var mats: Array = []
	for i in 100:
		var r2: Node2D = K.api.add_rect(Vector2(100 + (i % 10) * 160, 100 + (i / 10) * 120), Vector2(120, 90), 10.0)
		VMat.assign(r2, String(ids[i % ids.size()]), ab)
		mats.append(r2)
	await K.frames(10)
	var mrest := await _ms(20)
	var cam: Camera2D = K.canvas.camera
	var z0 := cam.zoom
	var mzoom := await _ms(20, func(i: int) -> void: cam.zoom = z0 * (1.0 + 0.02 * (i % 10)))
	cam.zoom = z0
	_check(mrest < base + 6.0, "materiales: 100 objetos en reposo %.2f ms (base %.2f)" % [mrest, base])
	_check(mzoom < base + 8.0, "materiales: 100 objetos con zoom %.2f ms" % mzoom)
	for m in mats:
		m.queue_free()
	await K.frames(3)

	# ── Filtros de la pila ─────────────────────────────────────────────────
	var fl: Array = []
	for i in 40:
		var r3: Node2D = K.api.add_rect(Vector2(100 + (i % 8) * 200, 100 + (i / 8) * 160), Vector2(150, 110))
		r3.set_meta("filters", [FilterFx.make("hue_saturation"), FilterFx.make("vignette"), FilterFx.make("sharpen")])
		FilterFx.sync(r3)
		fl.append(r3)
	await K.frames(10)
	var frest := await _ms(20)
	var fzoom := await _ms(20, func(i: int) -> void: cam.zoom = z0 * (1.0 + 0.02 * (i % 10)))
	cam.zoom = z0
	_check(frest < base + 8.0, "filtros: 40 objetos × 3 filtros en reposo %.2f ms" % frest)
	_check(fzoom < base + 10.0, "filtros: 40 objetos × 3 filtros con zoom %.2f ms" % fzoom)

	print("RESULT: ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
