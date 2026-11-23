## Esc con una selección y nada en curso → quita la selección (como Inkscape,
## Figma, Illustrator), en Smart, Modern y Pro.
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://esc_deselect")
	for mode in ["smart", "modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		var api = K.api
		var ab: Node2D = await K.artboard(Vector2(800, 600), "Esc " + mode, Color.WHITE)
		await K.look_at(ab)
		var r = api.add_rect(Vector2(300, 300), Vector2(120, 80), 0.0, "R")
		K.canvas.switch_tool("move")
		await K.frames(3)
		api.select([r])
		await K.frames(3)
		var ev := InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.pressed = true
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await K.frames(3)
		var up := InputEventKey.new()
		up.keycode = KEY_ESCAPE
		up.pressed = false
		Input.parse_input_event(up)
		await K.frames(3)
		K.check("%s: Esc quita la selección" % mode, root.get_node("InspectorCore").selection().is_empty(), str(root.get_node("InspectorCore").selection()))
		K.check("%s: la figura sigue ahí" % mode, is_instance_valid(r) and r.is_inside_tree())
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
