## Arrastre REAL (herramienta Mover, ratón) de una selección enorme:
## BIG_N rectángulos (por defecto 3000), Ctrl+A, arrastrar 30 pasos.
## Mide el coste del manejador por movimiento y el tiempo de fotograma;
## al soltar, todas las figuras se han movido lo mismo y un Ctrl+Z las devuelve.
##   E2E_TIMEOUT=900 E2E_ENV="BIG_N=50000" test/run_e2e.sh big_selection_drag_e2e
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(880.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> float:
	var t := Time.get_ticks_usec()
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	return (Time.get_ticks_usec() - t) / 1000.0

func mv(at: Vector2, held: bool) -> float:
	var m := InputEventMouseMotion.new()
	m.position = at; m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	return _send(m)

func bt(at: Vector2, down: bool) -> float:
	var b := InputEventMouseButton.new()
	b.position = at; b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT; b.pressed = down
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	return _send(b)

func key(code: int, ctrl := false) -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code; k.physical_keycode = code; k.pressed = down; k.ctrl_pressed = ctrl
		_send(k)
		await process_frame

func _run() -> void:
	var n := int(OS.get_environment("BIG_N")) if OS.has_environment("BIG_N") else 3000
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://big_drag")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var side := int(ceil(sqrt(n)))
	var cell := 12.0
	var ab: Node2D = await K.artboard(Vector2(side * cell + 40, side * cell + 40), "Grande", Color.WHITE)
	var t0 := Time.get_ticks_msec()
	var hm = root.get_node("HistoryManager")
	var tb := Time.get_ticks_msec()
	for i in n:
		if i > 0 and i % 2000 == 0:
			print("BENCH tanda_%d_ms=%d" % [i, Time.get_ticks_msec() - tb])
			tb = Time.get_ticks_msec()
		var r = api.add_rect(Vector2(20 + (i % side) * cell, 20 + int(i / side) * cell), Vector2(9, 9), 0.0, "R%d" % i)
	hm.clear()
	print("BENCH crear_ms=%d" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	await K.frames(2)
	var first_ms := Time.get_ticks_msec() - t0
	print("BENCH primer_fotograma_ms=%d" % first_ms)
	# antes: pasos de historial encolaban un recorrido del documento cada uno
	# (3000 figuras → 19 s de bloqueo en el primer fotograma)
	K.check("el primer fotograma tras crear no se bloquea", first_ms < 2000 + n / 20, "%d ms" % first_ms)
	t0 = Time.get_ticks_msec()
	await K.look_at(ab)
	await K.frames(10)
	print("BENCH encuadrar_ms=%d" % (Time.get_ticks_msec() - t0))
	K.canvas.switch_tool("move")
	await K.frames(3)
	t0 = Time.get_ticks_msec()
	await key(KEY_A, true)
	await K.frames(2)
	var sel: Array = root.get_node("SelectionManager").get_selected()
	print("BENCH ctrl_a_ms=%d seleccionadas=%d" % [Time.get_ticks_msec() - t0, sel.size()])
	var fs: float = await K.frame_ms("quieto_seleccion", 20)
	root.get_node("SelectionManager").clear()
	await K.frames(3)
	var fn: float = await K.frame_ms("quieto_sin_seleccion", 20)
	print("BENCH quieto_con_seleccion_ms=%.1f quieto_sin_seleccion_ms=%.1f" % [fs, fn])
	await key(KEY_A, true)
	await K.frames(60)
	print("BENCH quieto_con_seleccion_estable_ms=%.1f" % await K.frame_ms("d", 30))
	sel = root.get_node("SelectionManager").get_selected()
	K.check("Ctrl+A selecciona las %d" % n, sel.size() == n, str(sel.size()))
	var first: Node2D = sel[0]
	var last: Node2D = sel[sel.size() - 1]
	var f0 := first.global_position
	var l0 := last.global_position
	var p0s: Array = sel.map(func(x): return x.global_position)
	# agarrar una figura del CENTRO (en la esquina está el tirador de escalar)
	var mid: Node2D = sel[int(sel.size() / 2) + int(side / 2)]
	var start: Vector2 = K.canvas.get_viewport().get_canvas_transform() * mid.global_position
	mv(start, false)
	await process_frame
	bt(start, true)
	await process_frame
	var handler := 0.0
	var worst := 0.0
	var t1 := Time.get_ticks_usec()
	var steps := 30
	for s in range(1, steps + 1):
		var c := mv(start + Vector2(s * 4, s * 2), true)
		handler += c
		worst = maxf(worst, c)
		await RenderingServer.frame_post_draw
	var frame := (Time.get_ticks_usec() - t1) / 1000.0 / steps
	var tr := Time.get_ticks_usec()
	bt(start + Vector2(steps * 4, steps * 2), false)
	await process_frame
	var release := (Time.get_ticks_usec() - tr) / 1000.0
	await K.frames(3)
	print("BENCH n=%d manejador_ms=%.1f peor_ms=%.1f fotograma_ms=%.1f soltar_ms=%.0f" % [n, handler / steps, worst, frame, release])
	var okc := 0
	var bad: Array = []
	var dref := first.global_position - f0
	for i in sel.size():
		var d: Vector2 = sel[i].global_position - p0s[i]
		if d.distance_to(dref) < 0.01: okc += 1
		elif bad.size() < 5: bad.append("%s %s d=%s" % [i, sel[i].name, d])
	K.check("las %d figuras se mueven exactamente lo mismo" % sel.size(), okc == sel.size(), str(bad))
	var df := first.global_position - f0
	var dl := last.global_position - l0
	K.check("todas se mueven lo mismo", df.length() > 20.0 and df.distance_to(dl) < 0.01, "%s %s" % [df, dl])
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z las devuelve", first.global_position.distance_to(f0) < 0.01 and last.global_position.distance_to(l0) < 0.01)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
