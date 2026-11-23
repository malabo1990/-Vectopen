## Voltear (H y V) y luego ARRASTRAR varias veces con Mover (ratón real): la
## figura debe seguir volteada y en su sitio nuevo (antes se desvolteaba /
## volvía a voltear con cada movimiento). Smart y Modern; figuras, texto,
## grupo; también girada.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func drag(a: Vector2, b: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = a
	mm.global_position = a
	_send(mm)
	await K.frames(2)
	var p := InputEventMouseButton.new()
	p.position = a
	p.global_position = a
	p.button_index = MOUSE_BUTTON_LEFT
	p.pressed = true
	p.button_mask = MOUSE_BUTTON_MASK_LEFT
	_send(p)
	await K.frames(2)
	for i in range(1, 13):
		var m := InputEventMouseMotion.new()
		m.position = a.lerp(b, i / 12.0)
		m.global_position = m.position
		m.relative = (b - a) / 12.0
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(m)
		await process_frame
	var u := InputEventMouseButton.new()
	u.position = b
	u.global_position = b
	u.button_index = MOUSE_BUTTON_LEFT
	u.pressed = false
	_send(u)
	await K.frames(4)

## Orientación visible: signo del determinante y dirección del eje X local.
func orient(n: Node2D) -> String:
	var t := n.global_transform
	return "%s%s" % ["+" if t.x.x >= 0 else "-", "+" if t.determinant() >= 0 else "-"]

func center_screen(n: Node2D) -> Vector2:
	var pts: PackedVector2Array = n.get_effect_points() if n.has_method("get_effect_points") else PackedVector2Array([Vector2.ZERO])
	var c := Vector2.ZERO
	for q in pts:
		c += q
	c /= maxf(1, pts.size())
	return K.canvas.get_viewport().get_canvas_transform() * n.to_global(c)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://flip_drag")
	var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	for mode in ["smart", "modern"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Voltear " + mode, Color.WHITE)
		await K.look_at(ab)
		K.canvas.switch_tool("move")
		var cases := {
			"triángulo": api.add_polygon(Vector2(300, 300), 90.0, 3),
			"estrella girada": api.add_star(Vector2(700, 300), 90.0, 5),
		}
		cases["estrella girada"].rotation_degrees = 30.0
		for k in cases:
			var s: Node2D = cases[k]
			for axis in ["flip_h", "flip_v"]:
				api.select([s])
				await K.frames(3)
				var before := orient(s)
				CMA.execute(axis, root)
				await K.frames(3)
				var flipped := orient(s)
				K.check("%s/%s/%s: voltear cambia la orientación" % [mode, k, axis], flipped != before, "%s → %s" % [before, flipped])
				var ok := true
				var detail := ""
				for step in 4:
					var c := center_screen(s)
					var pos0 := s.global_position
					await drag(c, c + Vector2(60, 25))
					var o := orient(s)
					if o != flipped or s.global_position.distance_to(pos0) < 20.0:
						ok = false
						detail = "paso %d: %s (esperado %s), movido %.0f px" % [step, o, flipped, s.global_position.distance_to(pos0)]
						break
				K.check("%s/%s/%s: tras 4 arrastres sigue volteada y se mueve" % [mode, k, axis], ok, detail)
				# deshacer el último arrastre no debe desvoltear
				api.undo()
				await K.frames(3)
				K.check("%s/%s/%s: deshacer un arrastre no desvoltea" % [mode, k, axis], orient(s) == flipped, orient(s))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
