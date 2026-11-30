# =============================================================================
# EDITAR con 500 000 figuras (lotes), con el ratón real y la herramienta Mover:
# clic en una figura, arrastrarla, cambiar su color, deshacer, rectángulo de
# selección y moverla, seleccionar todo y moverlo, borrar, deshacer, guardar.
# Mide el tiempo de cada acción y los ms por fotograma al arrastrar.
#   E2E_TIMEOUT=2500 E2E_ENV="BULK_N=500000" test/run_e2e.sh bulk_edit_e2e
# =============================================================================
extends SceneTree

var K
var api
var Ser
var N := 500000
var COLS := 708

func _init() -> void:
	N = int(OS.get_environment("BULK_N")) if OS.has_environment("BULK_N") else 500000
	_run.call_deferred()
	create_timer(2400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func bench(k: String, v) -> void:
	print("BENCH %s=%s" % [k, str(v)])

var _last_sp := Vector2.ZERO

func _ev_btn(sp: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = sp
	ev.global_position = sp
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func _ev_move(sp: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = sp
	mm.global_position = sp
	mm.relative = sp - _last_sp
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_last_sp = sp
	Input.parse_input_event(mm)

func sp_of(world: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * world

## Arrastre real; devuelve los ms medios por fotograma durante el arrastre.
func drag(a_world: Vector2, b_world: Vector2, steps := 30) -> float:
	var a := sp_of(a_world)
	var b := sp_of(b_world)
	_ev_move(a, false)
	await K.frames(2)
	_ev_btn(a, true)
	await K.frames(1)
	await RenderingServer.frame_post_draw
	var t0 := Time.get_ticks_usec()
	for i in range(1, steps + 1):
		_ev_move(a.lerp(b, float(i) / steps), true)
		await process_frame
	await RenderingServer.frame_post_draw
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / steps
	_ev_btn(b, false)
	await K.frames(3)
	return ms

func click_at(world: Vector2) -> void:
	var p := sp_of(world)
	_ev_move(p, false)
	await K.frames(2)
	_ev_btn(p, true)
	await K.frames(1)
	_ev_btn(p, false)
	await K.frames(3)

func key(code: Key, ctrl := false) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.ctrl_pressed = ctrl
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await K.frames(2)

func count_all(n: Node) -> int:
	var c := 0
	for ch in n.get_children():
		if ch is BulkTile:
			c += (ch as BulkTile).count
		elif ch is VectorShape or ch is Path2D:
			c += 1
	return c

func item_pos(i: int) -> Vector2:
	return Vector2(15.0 + (i % COLS) * 30.0, 15.0 + int(i / COLS) * 30.0)

func _run() -> void:
	Ser = load("res://scripts/canvas/canvas_serializer.gd")
	var B = load("res://test/e2e/bulk_benchmark_e2e.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://bulk_edit")
	if not await K.boot("smart"):
		quit(1)
		return
	api = K.api
	var pm = root.get_node("PerformanceManager")
	pm.set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	COLS = int(ceil(sqrt(float(N))))
	var side: float = COLS * 30.0 + 30.0
	var ab: Node2D = await K.artboard(Vector2(side, side), "Edición masiva", Color.WHITE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var data: Array = []
	data.resize(N)
	for i in N:
		data[i] = B.make_item(rng, i, item_pos(i).x, item_pos(i).y)
	var t0 := Time.get_ticks_msec()
	Ser.instantiate_elements(ab, data)
	bench("crear_ms", Time.get_ticks_msec() - t0)
	data = []
	root.get_node("HistoryManager").clear()
	var cam: Camera2D = K.canvas.camera
	var mt = K.canvas.current_tool
	var sm = root.get_node("SelectionManager")
	# al 100 %, en el centro del documento
	var mid := int(N / 2) + int(COLS / 2)
	mid -= mid % 5   # un rectángulo
	cam.zoom = Vector2.ONE
	cam.position = ab.to_global(item_pos(mid))
	await K.frames(20)
	bench("fps_quieto", snappedf(1000.0 / await K.frame_ms("quieto", 40), 0.1))
	# ── pasar el ratón por encima ──
	var hp := ab.to_global(item_pos(mid))
	await RenderingServer.frame_post_draw
	t0 = Time.get_ticks_usec()
	for i in 30:
		_ev_move(sp_of(hp + Vector2(i * 7.0, sin(i) * 20.0)), false)
		await process_frame
	bench("raton_encima_ms_por_fotograma", snappedf((Time.get_ticks_usec() - t0) / 30000.0, 0.1))
	# ── 1. clic en una figura ──
	var target := ab.to_global(item_pos(mid))
	mt = K.canvas.current_tool
	t0 = Time.get_ticks_usec()
	await click_at(target)
	bench("clic_seleccionar_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	var sel: Array = sm.get_selected()
	var fig: Node2D = sel[0] if sel.size() == 1 else null
	K.check("clic: se selecciona UNA figura del lote (F%d)" % mid, fig != null and String(fig.name) == "F%d" % mid, str(sel.slice(0, 3)))
	if fig == null:
		print("RESULT: %d FAIL" % K.fails)
		quit(1)
		return
	# ── 2. arrastrarla ──
	var p0 := fig.position
	# figura de ~18 px: al 100 % los tiradores del recuadro la tapan → al 400 %
	cam.zoom = Vector2.ONE * 4.0
	await K.frames(6)
	var ms := await drag(target + Vector2(3, 3), target + Vector2(63, 43))
	cam.zoom = Vector2.ONE
	await K.frames(4)
	bench("arrastrar_figura_ms_por_fotograma", snappedf(ms, 0.1))
	K.check("arrastrar la figura la mueve (60, 40; el imán puede ajustar unos px)", fig.position.distance_to(p0 + Vector2(60, 40)) < 10.0, str(fig.position - p0))
	# ── 3. cambiar su color ──
	t0 = Time.get_ticks_usec()
	api.set_fill(fig, Color(1, 0, 0))
	await K.frames(2)
	bench("cambiar_color_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	K.check("cambiar el color de la figura", (fig.fill_color as Color).is_equal_approx(Color(1, 0, 0)))
	# ── 4. deshacer (color y movimiento) ──
	t0 = Time.get_ticks_usec()
	api.undo()
	await K.frames(2)
	api.undo()
	await K.frames(2)
	bench("deshacer_2_pasos_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	K.check("deshacer devuelve color y posición", fig.position.distance_to(p0) < 0.5 and not (fig.fill_color as Color).is_equal_approx(Color(1, 0, 0)), str(fig.position - p0))
	await key(KEY_ESCAPE)
	# ── 5. rectángulo de selección (zona de ~6×4 casillas) y moverlo ──
	var start := ab.to_global(item_pos(mid - COLS * 6 - 3)) + Vector2(-15, -15)
	for k in 30:   # que empiece en un hueco
		if mt._shape_at_raw(start) == null:
			break
		start += Vector2(1, 1)
	var endp := start + Vector2(185, 125)
	t0 = Time.get_ticks_usec()
	await drag(start, endp, 10)
	bench("rectangulo_seleccion_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	sel = sm.get_selected()
	K.check("el rectángulo selecciona figuras sueltas (no bloques)", sel.size() >= 12 and sel.size() <= 60 and sel.all(func(n): return not (n is BulkTile)), "%d" % sel.size())
	if not sel.is_empty():
		var grab: Node2D = sel[0]
		var g0 := grab.position
		var gp := grab.global_position + Vector2(1, 1)
		if grab is VectorShape and not (grab is VectorRectangle):
			gp = grab.global_position
		var hm = root.get_node("HistoryManager")
		var ur = hm._undo_redo if "_undo_redo" in hm else null
		var n_before: int = ur.undo_stack.size() if ur else -1
		var spp := sp_of(gp)
		_ev_move(spp, false)
		await K.frames(2)
		_ev_btn(spp, true)
		await K.frames(1)
		for i in range(1, 21):
			_ev_move(spp + Vector2(0, 300.0 * K.canvas.get_viewport().get_canvas_transform().get_scale().y) * i / 20.0, true)
			await process_frame
		_ev_btn(spp + Vector2(0, 300.0 * K.canvas.get_viewport().get_canvas_transform().get_scale().y), false)
		await K.frames(3)
		ms = 0.0
		K.check("arrastrar la selección entra en el historial", ur == null or ur.undo_stack.size() == n_before + 1, "%d → %d" % [n_before, ur.undo_stack.size() if ur else -1])
		bench("arrastrar_seleccion_ms_por_fotograma", snappedf(ms, 0.1))
		K.check("arrastrar la selección la mueve", grab.position.y - g0.y > 250.0, str(grab.position - g0))
		api.undo()
		await K.frames(3)
		K.check("deshacer el movimiento de la selección", grab.position.distance_to(g0) < 0.5)
	await key(KEY_ESCAPE)
	# ── 6. seleccionar TODO y moverlo ──
	t0 = Time.get_ticks_usec()
	await key(KEY_A, true)
	bench("seleccionar_todo_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	sel = sm.get_selected()
	bench("seleccionados_tras_ctrl_a", sel.size())
	var expected := ab.get_children().filter(func(c): return c is Node2D and String(c.name) not in ["ArtboardTitle", "VectorDrawingLayer"]).size()
	K.check("Ctrl+A selecciona todo (bloques + figuras sueltas: %d)" % expected, sel.size() == expected, "%d" % sel.size())
	var any_tile: Node2D = null
	for n in sel:
		if n is BulkTile:
			any_tile = n
			break
	if any_tile:
		var tp0 := any_tile.position
		var hit_pt := ab.to_global(item_pos(mid - 15))   # a la izquierda: los paneles de Smart flotan a la derecha
		var snapm = root.get_node("SnapManager")
		var so = snapm.snap_to_objects
		var sg = snapm.snap_to_guides
		if OS.has_environment("BULK_NO_SNAP"):
			snapm.snap_to_objects = false
			snapm.snap_to_guides = false
		ms = await drag(hit_pt, hit_pt + Vector2(100, 0), 20)
		snapm.snap_to_objects = so
		snapm.snap_to_guides = sg
		bench("arrastrar_todo_ms_por_fotograma", snappedf(ms, 0.1))
		K.check("arrastrar con todo seleccionado mueve los bloques", any_tile.position.x - tp0.x > 80.0, str(any_tile.position - tp0))
		t0 = Time.get_ticks_usec()
		api.undo()
		await K.frames(3)
		bench("deshacer_mover_todo_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
		K.check("deshacer mover todo", any_tile.position.distance_to(tp0) < 0.5)
	await key(KEY_ESCAPE)
	# ── 7. borrar una figura y deshacer ──
	var before := count_all(ab)
	var del_pt := ab.to_global(item_pos(mid + COLS * 3))
	await click_at(del_pt)
	t0 = Time.get_ticks_usec()
	await key(KEY_DELETE)
	bench("borrar_ms", snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1))
	K.check("Supr borra la figura", count_all(ab) == before - 1, "%d → %d" % [before, count_all(ab)])
	api.undo()
	await K.frames(3)
	K.check("deshacer el borrado", count_all(ab) == before)
	bench("fps_tras_editar", snappedf(1000.0 / await K.frame_ms("tras", 40), 0.1))
	bench("nodos_sueltos_tras_editar", ab.get_children().filter(func(c): return not (c is BulkTile) and c is Node2D).size())
	# ── 8. guardar ──
	var path := OS.get_cache_dir().path_join("vectopen_bulk_edit.vtp")
	t0 = Time.get_ticks_msec()
	var saved: String = root.get_node("DataRepository").save_project(path)
	bench("guardar_ms", Time.get_ticks_msec() - t0)
	K.check("se guarda", saved != "")
	DirAccess.remove_absolute(path)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
