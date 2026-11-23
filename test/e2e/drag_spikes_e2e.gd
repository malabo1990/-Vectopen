## Tirones al ARRASTRAR un grupo importado de SVG (201 figuras), con vsync y
## los 60 FPS reales de la app: mide cada fotograma y lista los lentos (>25 ms).
## SPIKE_SVG = ruta del SVG (por defecto ~/.cache/vectopen_tests/gt/prueba_grupo.svg).
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://drag_spikes")
	if not await K.boot(OS.get_environment("SPIKE_MODE") if OS.get_environment("SPIKE_MODE") != "" else "smart"):
		quit(1)
		return
	api = K.api
	var path := OS.get_environment("SPIKE_SVG") if OS.get_environment("SPIKE_SVG") != "" else OS.get_environment("HOME") + "/.cache/vectopen_tests/gt/prueba_grupo.svg"
	var ab: Node2D = await K.artboard(Vector2(1600, 1000), "Tirones", Color.WHITE)
	var g: Node2D = api.import_svg(FileAccess.get_file_as_string(path), Vector2.ZERO, "prueba")
	await K.look_at(ab)
	await K.frames(30)
	K.canvas.switch_tool("move")
	api.select([])
	await K.frames(10)
	# el cuadrado magenta: el último hijo con ese relleno
	var sq: Node2D = null
	for n in g.find_children("*", "Node2D", true, false):
		if "fill_color" in n and (n.fill_color as Color).is_equal_approx(Color("#ff00ff")):
			sq = n
	var ct: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var p0: Vector2 = ct * (sq.global_position if sq else ab.global_position + Vector2(290, 250))
	if sq and sq.has_method("get_effect_points"):
		var pts: PackedVector2Array = sq.get_effect_points()
		var c := Vector2.ZERO
		for q in pts:
			c += q
		p0 = ct * sq.to_global(c / pts.size())
	var mm := InputEventMouseMotion.new()
	mm.position = p0
	mm.global_position = p0
	_send(mm)
	await K.frames(3)
	var b := InputEventMouseButton.new()
	b.position = p0
	b.global_position = p0
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = true
	b.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(b)
	var DC = load("res://script_gdscript/tools/move/drag_cursor.gd")
	DC.set_enabled(true)
	var dc_ok := 0
	var dc_n := 0
	var times := PackedFloat32Array()
	var labels: Array = []
	var last := Time.get_ticks_usec()
	for i in range(1, 181):
		var x := sin(float(i) / 180.0 * PI * 2.0) * 300.0
		var m := InputEventMouseMotion.new()
		m.position = p0 + Vector2(x, 0)
		m.global_position = m.position
		m.relative = Vector2(1, 0)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(m)
		var dcn = root.get_node_or_null("DragCursor")
		if i > 3 and dcn:
			dc_n += 1
			if dcn.active and dcn.get_child(0).position.distance_to(m.position) < 0.5 and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
				dc_ok += 1
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	var u := InputEventMouseButton.new()
	u.position = p0
	u.global_position = p0
	u.button_index = MOUSE_BUTTON_LEFT
	u.pressed = false
	_send(u)
	var t_rel := Time.get_ticks_usec()
	await process_frame
	var rel_ms := (Time.get_ticks_usec() - t_rel) / 1000.0
	K.check("cursor propio: activo y en la posición del ratón en cada fotograma del arrastre", dc_n > 100 and dc_ok == dc_n, "%d/%d" % [dc_ok, dc_n])
	var dcn2 = root.get_node_or_null("DragCursor")
	K.check("al soltar vuelve el cursor del sistema", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and dcn2 and not dcn2.active)
	# un clic suelto (sin arrastrar) no lo activa
	_send(b)
	await K.frames(2)
	K.check("un clic sin arrastrar no oculta el cursor", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not dcn2.active)
	_send(u)
	await K.frames(2)
	# apagado en Ajustes: no se activa
	DC.set_enabled(false)
	_send(b)
	for k in range(1, 20):
		var m2 := InputEventMouseMotion.new()
		m2.position = p0 + Vector2(k * 4, 0)
		m2.global_position = m2.position
		m2.relative = Vector2(4, 0)
		m2.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(m2)
		await process_frame
	K.check("con el ajuste apagado se usa el cursor del sistema", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not dcn2.active)
	_send(u)
	await K.frames(2)
	DC.set_enabled(true)
	var spikes: Array = []
	var worst := 0.0
	var tot := 0.0
	for i in times.size():
		tot += times[i]
		worst = maxf(worst, times[i])
		if times[i] > 25.0:
			spikes.append("f%d=%.0fms" % [i, times[i]])
	print("BENCH fotograma_medio=%.1f peor=%.1f lentos=%d soltar_fot=%.1f  %s" % [tot / times.size(), worst, spikes.size(), rel_ms, " ".join(spikes)])
	K.check("arrastrar sin tirones (ningún fotograma > 25 ms)", spikes.is_empty(), " ".join(spikes))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
