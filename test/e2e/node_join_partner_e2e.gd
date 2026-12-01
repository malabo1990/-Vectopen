# =============================================================================
# UNIR NODOS DE DOS ELEMENTOS sin convertir a mano: con un nodo propio
# seleccionado, Mayús+clic en un nodo de OTRO elemento lo marca como pareja y
# «Unir» (Mayús+J) / «Unir con línea» (Alt+J) los junta. Vale con trazados
# abiertos, cerrados y figuras (se convierten en el mismo paso). Un Ctrl+Z.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func shift_key(down: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = KEY_SHIFT
	k.physical_keycode = KEY_SHIFT
	k.pressed = down
	send(k)

func shift_click(p: Vector2) -> void:
	shift_key(true)
	await K.frames(1)
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	m.shift_pressed = true
	send(m)
	await K.frames(1)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		e.shift_pressed = true
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		send(e)
		await K.frames(2)
	shift_key(false)
	await K.frames(1)

func key(code: int, shift := false, alt := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		e.shift_pressed = shift
		e.alt_pressed = alt
		send(e)
		await K.frames(2)

func scr(n: Node2D, local: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * n.to_global(local)

func node_tool(path: Node2D, idx: int):
	api.select([path])
	K.canvas.switch_tool("node")
	await K.frames(3)
	var t = K.canvas.current_tool
	t.edit_path = path
	t.selected_nodes.clear()
	t.selected_nodes.append(idx)
	await K.frames(2)
	return t

func paths_in(ab: Node2D) -> Array:
	return ab.get_children().filter(func(c): return c is Path2D or c is VectorShape)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://node_join")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1200, 700), "Unir", Color.WHITE)
	await K.look_at(ab, 0.7)
	var a = api.add_path(PackedVector2Array([Vector2(100, 300), Vector2(300, 200), Vector2(450, 300)]), false, "A")
	var b = api.add_path(PackedVector2Array([Vector2(600, 300), Vector2(750, 420), Vector2(900, 300)]), false, "B")
	var r = api.add_rect(Vector2(700, 580), Vector2(200, 120), 0.0, "Caja")
	var c = api.add_path(PackedVector2Array([Vector2(150, 520), Vector2(300, 470), Vector2(330, 620)]), true, "Cerrado")
	for n in [a, b, c]:
		api.set_props(n, {"stroke_width": 6.0, "stroke_color": Color("#3b1d63")})
	await K.frames(4)
	var before := paths_in(ab).size()
	var tool = await node_tool(a, 2)          # extremo final de A
	# 1. trazado abierto + trazado abierto (extremo inicial de B)
	await shift_click(scr(b, Vector2(600, 300)))
	K.check("Mayús+clic marca el nodo de B como pareja", not tool.join_partner.is_empty() and tool.join_partner["node"] == b,
		str(tool.join_partner.get("node")))
	K.check("la herramienta sigue editando A", tool.edit_path == a)
	await K.shot("pareja")
	await key(KEY_J, true)
	K.check("Mayús+J une A y B en un trazado de 5 nodos", a.curve.point_count == 5 and b.get_parent() == null,
		"%d nodos" % a.curve.point_count)
	K.check("queda un elemento menos", paths_in(ab).size() == before - 1, "%d → %d" % [before, paths_in(ab).size()])
	api.undo()
	await K.frames(3)
	K.check("un Ctrl+Z devuelve A y B como estaban", a.curve.point_count == 3 and b.get_parent() == ab, "%d nodos" % a.curve.point_count)
	# 2. con una FIGURA (rectángulo): se convierte en el mismo paso
	tool = await node_tool(a, 2)
	await shift_click(scr(r, Vector2(-100, -60)))   # esquina superior izquierda (local de la figura)
	K.check("Mayús+clic en la esquina del rectángulo lo marca", not tool.join_partner.is_empty() and tool.join_partner["node"] == r,
		str(tool.join_partner.get("node")))
	await key(KEY_J, false, true)                   # Alt+J: unir con línea
	K.check("Alt+J une A con el rectángulo (abierto por esa esquina)", r.get_parent() == null and a.curve.point_count >= 3 + 5,
		"%d nodos" % a.curve.point_count)
	await K.shot("con_rectangulo")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z devuelve el rectángulo", r.get_parent() == ab and a.curve.point_count == 3)
	# 3. pareja en un trazado CERRADO
	tool = await node_tool(a, 0)
	await shift_click(scr(c, Vector2(300, 470)))
	await key(KEY_J, true)
	K.check("se une con un trazado cerrado (abierto por ese nodo)", c.get_parent() == null and a.curve.point_count == 3 + 4 - 1,
		"%d nodos" % a.curve.point_count)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
