## FUSIÓN de más de 200 pasos con RATÓN de verdad (0.3.3): crearla, subir los
## pasos en el panel, arrastrar una figura (los pasos la siguen en vivo),
## deshacer, duplicar, guardar y abrir, exportar, soltar. Todo sin parones.
##   FORCE_MODE=modern bash ~/.local/share/vectopen-dev/invisible.sh ui_blend_many_e2e
extends SceneTree
const B = preload("res://script_gdscript/shapes/blend.gd")
var K
var api
var ab: Node2D
var sm

func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func ev(p: Vector2, btn: int, down: bool, dbl := false) -> void:
	var e: InputEventMouse
	if btn > 0:
		var b := InputEventMouseButton.new()
		b.button_index = btn
		b.pressed = down
		b.double_click = dbl
		e = b
	else:
		e = InputEventMouseMotion.new()
	e.button_mask = 1 if down else 0
	e.position = p
	e.global_position = p
	Input.parse_input_event(e)

func scr(p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * (ab.global_transform * p)

func click(p: Vector2, dbl := false) -> void:
	ev(p, 0, false)
	await K.frames(2)
	ev(p, 1, true, dbl)
	await K.frames(2)
	ev(p, 1, false, dbl)
	await K.frames(4)

func key(code: Key, ctrl := false) -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.ctrl_pressed = ctrl
		k.pressed = down
		Input.parse_input_event(k)
		await K.frames(2)

func view(g: Node) -> Node2D:
	for c in g.get_children():
		if c.has_method("step_node"):
			return c
	return null

## Arrastra de `a` a `b` y devuelve [media, peor] en ms por fotograma.
func drag(a: Vector2, b: Vector2, mid := Callable()) -> Array:
	ev(a, 0, false)
	await K.frames(3)
	ev(a, 1, true)
	await K.frames(2)
	var worst := 0.0
	var sum := 0.0
	var n := 24
	for i in range(1, n + 1):
		var t := Time.get_ticks_usec()
		ev(a.lerp(b, float(i) / n), 0, true)
		await process_frame
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		sum += ms
		worst = maxf(worst, ms)
	if mid.is_valid():
		await K.frames(2)
		mid.call()
	ev(b, 1, false)
	await K.frames(4)
	return [snappedf(sum / n, 0.1), snappedf(worst, 0.1)]

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_blend_many")
	var mode := OS.get_environment("FORCE_MODE") if OS.has_environment("FORCE_MODE") else "smart"
	K.check("arranque", await K.boot(mode))
	api = K.api
	sm = root.get_node("SelectionManager")
	ab = await K.artboard(Vector2(1000, 700), "Fusión")
	await K.look_at(ab, 0.62)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var a: Node2D = api.add_star(Vector2(220, 240), 110.0, 5, 0.5, "S")
	var b: Node2D = api.add_ellipse(Vector2(620, 460), Vector2(230, 230))
	api.set_props(a, {"fill_color": Color("e63946"), "stroke_color": Color("1d3557"), "stroke_width": 1.5})
	api.set_props(b, {"fill_color": Color("ffd166"), "stroke_color": Color("1d3557"), "stroke_width": 1.5})
	var g: Node2D = B.make(a, b, {"steps": 30})
	K.check("con 30 pasos, una figura por paso", view(g) == null and g.get_child_count() == 32, str(g.get_child_count()))
	api.select([g])
	await K.frames(10)

	# 1) pasos en el panel, arrastrando el número
	var nf: Control = null
	for c in root.find_children("Blend_steps", "", true, false):
		if (c as Control).is_visible_in_tree():
			nf = c
	K.check("el campo Pasos está a la vista", nf != null)
	if nf:
		var p := nf.get_global_rect().get_center()
		var ms := await drag(p, p + Vector2(420, 0))
		var n1: int = B.params(g)["steps"]
		K.check("arrastrar Pasos pasa de 200", n1 > 200, str(n1))
		K.check("sin parones al cambiar los pasos", ms[0] < 20.0 and ms[1] < 60.0, str(ms))
	B.set_params(g, {"steps": 300})
	await K.frames(4)
	var v := view(g)
	K.check("300 pasos, un solo objeto", v != null and v.step_count() == 300 and g.get_child_count() == 3, str(g.get_child_count()))
	if v == null:
		print("RESULT: FAIL")
		quit(1)
		return
	await K.shot("1_300")

	# 2) arrastrar la figura B: los pasos la siguen antes de soltar
	api.select([])
	await K.frames(3)
	await create_timer(0.5).timeout
	var pb := scr(Vector2(620, 480))
	await click(pb)
	K.check("un clic elige la fusión", sm.get_selected() == [g], str(sm.get_selected()))
	await click(pb, true)
	if sm.get_selected() != [b]:
		api.select([b])
		await K.frames(4)
	var last0: Vector2 = v.data()["xf"][299].origin
	var pos0: Vector2 = b.position
	var live := [Vector2.ZERO]
	var ms2 := await drag(pb, pb + Vector2(90, -120), func() -> void: live[0] = v.data()["xf"][299].origin)
	K.check("la figura se movió", b.position.distance_to(pos0) > 60.0, str(b.position - pos0))
	K.check("los pasos la siguen EN VIVO", (live[0] as Vector2).distance_to(last0) > 60.0, str(live[0] - last0))
	K.check("arrastrar es fluido", ms2[0] < 20.0 and ms2[1] < 60.0, str(ms2))
	K.check("al soltar, los pasos acaban en la figura", v.data()["xf"][299].origin.distance_to(b.position + (last0 - pos0)) < 3.0)
	await K.shot("2_movida")
	await key(KEY_Z, true)
	await K.frames(6)
	K.check("Ctrl+Z: vuelven la figura y los pasos", b.position.distance_to(pos0) < 0.6 and view(g).data()["xf"][299].origin.distance_to(last0) < 1.0, str(b.position - pos0))

	# 2b) con contorno y sombra de grupo, igual de fluido
	api.set_props(g, {"effects": [{"type": "Outline", "enabled": true, "width": 8.0, "color": Color(0, 0.6, 1)}, {"type": "Drop Shadow", "enabled": true, "color": Color(0, 0, 0, 0.5), "blur": 8.0}]})
	api.select([b])
	await K.frames(8)
	var ms3 := await drag(pb, pb + Vector2(-60, -90))
	K.check("con contorno y sombra de grupo, también fluido", b.position.distance_to(pos0) > 40.0 and ms3[0] < 24.0 and ms3[1] < 70.0, str(ms3))
	await K.shot("2b_contorno")
	await key(KEY_Z, true)
	api.set_props(g, {"effects": []})
	await K.frames(4)

	# 3) duplicar: la copia no depende del original
	var g2: Node2D = api.duplicate(g, Vector2(0, 130))
	await K.frames(6)
	var v2 := view(g2)
	K.check("la copia también es un solo objeto", v2 != null and v2.step_count() == 300)
	if v2:
		var a2: Node2D = B.keys(g2)[0]
		B.set_params(g, {"steps": 220})
		await K.frames(4)
		K.check("cambiar el original no toca la copia", v2.step_count() == 300 and v2.data()["tex"] != view(g).data()["tex"] and v2.material != view(g).material)
		var st: Node2D = v2.step_node(0)
		K.check("y la copia da sus propios pasos", st != null and B.keys(g2)[0] == a2)
		if st:
			st.free()
	await K.shot("3_copia")
	api.delete([g2]) if api.has_method("delete") else g2.queue_free()
	B.set_params(g, {"steps": 300})
	await K.frames(4)

	# 4) exportar y guardar
	var svg: String = api.svg(ab)
	K.check("el SVG lleva los 302 dibujos", svg.count("<path") + svg.count("<polygon") + svg.count("<ellipse") + svg.count("<circle") >= 302, str(svg.count("<path")))
	var abs: Array = await K.save_reload("muchos")
	await K.frames(12)
	var g3: Node2D = null
	for x in abs:
		for n in [x] + x.find_children("*", "Node2D", true, false):
			if B.is_blend(n):
				g3 = n
	K.check("al abrir, 300 pasos en un solo objeto", g3 != null and view(g3) != null and view(g3).step_count() == 300)
	if g3:
		ab = abs[0]
		await K.shot("4_abierto")
		# 5) soltar: quedan las dos figuras
		B.release(g3)
		await K.frames(4)
		K.check("soltar deja las dos figuras y ningún paso", ab.find_children("*", "Node2D", true, false).filter(func(n) -> bool: return n.has_method("step_node") or n.has_meta(B.STEP_META)).is_empty())
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
