## Herramienta FUSIÓN (Modern y Smart): su botón en la barra; clic en A y en B
## crea la fusión; Mayús+clic en tres e Intro = cadena; fusión de GRUPOS;
## «Girar y escalar» desde el panel; Esc cancela.
extends SceneTree

var K
var api
const BL = preload("res://script_gdscript/shapes/blend.gd")

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func click(at: Vector2, shift := false) -> void:
	if shift:
		var k := InputEventKey.new(); k.keycode = KEY_SHIFT; k.pressed = true; k.shift_pressed = true
		_send(k)
	var m := InputEventMouseMotion.new(); m.position = at; m.global_position = at
	_send(m)
	await process_frame
	for down in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = at; b.global_position = at; b.shift_pressed = shift
		b.button_index = MOUSE_BUTTON_LEFT; b.pressed = down
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		_send(b)
		await process_frame
	if shift:
		var k2 := InputEventKey.new(); k2.keycode = KEY_SHIFT; k2.pressed = false
		_send(k2)
	await create_timer(0.3).timeout

func key(code: int) -> void:
	for down in [true, false]:
		var k := InputEventKey.new(); k.keycode = code; k.physical_keycode = code; k.pressed = down
		_send(k)
		await process_frame

func scr(ab: Node2D, p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(p)

func blends_in(ab: Node) -> Array:
	return ab.get_children().filter(func(n) -> bool: return BL.is_blend(n))

func tool_button() -> Button:
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and (str(b.get("tool_name")) == "blend" or b.tooltip_text.begins_with(tr("Fusión (Blend)")) or b.tooltip_text.begins_with("Fusión (Blend)")):
			return b
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://blend_tool")
	for mode in ["modern", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1000, 700), "Fusión " + mode, Color.WHITE)
		await K.look_at(ab)
		K.canvas.zoom_at_point(0.8, ab.to_global(Vector2(500, 350)))
		await K.frames(3)
		var a = api.add_rect(Vector2(150, 150), Vector2(80, 80), 0.0, "A")
		var b = api.add_ellipse(Vector2(750, 150), Vector2(90, 90), "B")
		a.fill_color = Color.RED
		b.fill_color = Color.BLUE
		await K.frames(3)
		# La Fusión ya no va en la barra (se crea desde el panel Efectos con
		# 2+ objetos; toolbar_reorg_e2e); la herramienta de clic A → B sigue
		K.check("%s: la Fusión ya no está suelta en la barra" % mode, tool_button() == null)
		K.canvas.switch_tool("blend")
		await K.frames(3)
		K.check("%s: herramienta activa" % mode, K.canvas.current_tool.get_class_name() == "BlendTool", K.canvas.current_tool.get_class_name())
		await click(scr(ab, Vector2(150, 150)))
		await click(scr(ab, Vector2(750, 150)))
		await K.frames(4)
		var bl := blends_in(ab)
		K.check("%s: clic en A y en B crea la fusión" % mode, bl.size() == 1 and BL.keys(bl[0]).size() == 2, str(bl.size()))
		if bl.size() == 1:
			var steps: Array = (bl[0] as Node).get_children().filter(func(c): return c.has_meta(BL.STEP_META))
			K.check("%s: con sus pasos" % mode, steps.size() >= 3, str(steps.size()))
			var cb: CheckButton = root.find_child("Blend_rot_scale", true, false)
			K.check("%s: el panel tiene «Girar y escalar»" % mode, cb != null and cb.is_visible_in_tree())
			if cb:
				await click(cb.get_global_rect().get_center())
				await K.frames(3)
				K.check("%s: «Girar y escalar» se aplica" % mode, BL.read_prop(bl[0], "blend_rot_scale") == true)
		# cadena: Mayús + clic en tres y luego Intro
		var c1 = api.add_rect(Vector2(150, 400), Vector2(60, 60), 0.0, "C1")
		var c2 = api.add_rect(Vector2(380, 520), Vector2(60, 60), 0.0, "C2")
		var c3 = api.add_rect(Vector2(580, 400), Vector2(60, 60), 0.0, "C3")
		await K.frames(3)
		K.canvas.switch_tool("blend")
		await K.frames(2)
		for p in [Vector2(150, 400), Vector2(380, 520), Vector2(580, 400)]:
			await click(scr(ab, p), true)
		await key(KEY_ENTER)
		await K.frames(4)
		bl = blends_in(ab)
		var chain: Array = bl.filter(func(g): return BL.keys(g).size() == 3)
		K.check("%s: Mayús+clic en tres e Intro crea una cadena A→B→C" % mode, chain.size() == 1, str(bl.map(func(g): return BL.keys(g).size())))
		# grupos
		api.undo()
		await K.frames(3)
		var ga = api.group([c1, c2]) if api.has_method("group") else null
		await K.frames(3)
		if ga:
			var gb_r1 = api.add_rect(Vector2(580, 400), Vector2(40, 40), 0.0, "D1")
			var gb_r2 = api.add_rect(Vector2(640, 520), Vector2(40, 40), 0.0, "D2")
			c3.queue_free()
			var gb = api.group([gb_r1, gb_r2])
			await K.frames(3)
			K.canvas.switch_tool("blend")
			await K.frames(2)
			await click(scr(ab, Vector2(150, 400)))
			await click(scr(ab, Vector2(580, 400)))
			await K.frames(4)
			var gbl: Array = blends_in(ab).filter(func(g): return BL.keys(g).has(ga))
			var gsteps: Array = (gbl[0] as Node).get_children().filter(func(c): return c.has_meta(BL.STEP_META)) if gbl.size() == 1 else []
			K.check("%s: fusión de dos GRUPOS: pasos con sus piezas" % mode, gsteps.size() >= 3 and (gsteps[0] as Node).get_child_count() == 2, "%d pasos" % gsteps.size())
		await K.shot("fusion_" + mode)
		# Esc sin nada elegido vuelve a Mover
		K.canvas.switch_tool("blend")
		await K.frames(2)
		await key(KEY_ESCAPE)
		await K.frames(2)
		K.check("%s: Esc vuelve a Mover" % mode, K.canvas.current_tool.get_class_name() != "BlendTool")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
