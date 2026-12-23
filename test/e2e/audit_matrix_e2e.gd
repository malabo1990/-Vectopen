## AUDITORÍA: cada tipo de objeto × cada propiedad del inspector: aplicar un
## valor, leerlo, deshacer (todo vuelve) y rehacer. Y cada tecla de objeto.
extends SceneTree
var K
var bad := {}
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT"); quit(2))
func note(tipo: String, what: String) -> void:
	print("FAIL ", tipo, " · ", what)
	bad[what] = true
func same(a, b) -> bool:
	return K.ic._approx_eq(a, b) or var_to_str(a) == var_to_str(b)
func state(s) -> Dictionary:
	var d := {}
	for p in K.ic.PROPS:
		d[p] = K.ic._read(s, p)
	d["_z"] = [s.position, s.scale, s.rotation]
	return d
func diff(a: Dictionary, b: Dictionary) -> Array:
	var out := []
	for k in a:
		if not same(a[k], b[k]) and not (k == "_z" and a[k][0].distance_to(b[k][0]) < 0.05):
			out.append("%s: %s → %s" % [k, str(a[k]).left(60), str(b[k]).left(60)])
	return out
func newval(p: String, v):
	if v is bool: return not v
	if v is Color: return Color(0.2, 0.7, 0.3) if not same(v, Color(0.2, 0.7, 0.3)) else Color(0.8, 0.2, 0.3)
	if p in ["opacity"]: return 0.5
	if v is float: return v + 7.0
	if v is int: return v + 1
	return null
func grad() -> Dictionary:
	return {"type": "linear", "angle": 0.0, "p0": Vector2(0.1, 0.5), "p1": Vector2(0.9, 0.5), "stops": [[0.0, Color.RED], [1.0, Color.BLUE]]}
func key(k: Key, ctrl := false, shift := false) -> void:
	for pr in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k; e.physical_keycode = k; e.pressed = pr; e.ctrl_pressed = ctrl; e.shift_pressed = shift
		root.push_input(e)
	await K.frames(4)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://audit")
	K.check("arranque", await K.boot(OS.get_environment("MODE") if OS.has_environment("MODE") else "smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	await K.artboard(Vector2(1400, 1000), "Auditoria")
	var a = K.api
	var img := Image.create(80, 60, false, Image.FORMAT_RGBA8); img.fill(Color.ORANGE)
	var objs := {
		"rectángulo": a.add_rect(Vector2(150, 150), Vector2(120, 80)),
		"elipse": a.add_ellipse(Vector2(350, 150), Vector2(120, 80)),
		"polígono": a.add_polygon(Vector2(550, 150), 60, 6),
		"estrella": a.add_star(Vector2(750, 150), 60),
		"trazado": a.add_path(PackedVector2Array([Vector2(100, 300), Vector2(220, 300), Vector2(180, 400)]), true),
		"pincel": K.brush(PackedVector2Array([Vector2(300, 300), Vector2(380, 380), Vector2(480, 310)]), 14.0, "", Color.BLACK),
		"título": a.add_text(Vector2(600, 300), "Hola mundo", 40),
		"párrafo": a.add_text_box(Rect2(600, 420, 300, 120), "Un párrafo con varias palabras para probar", 18),
		"imagen": a.add_image(img, Vector2(1000, 150)),
		"grupo": a.group([a.add_rect(Vector2(1000, 400), Vector2(60, 60)), a.add_ellipse(Vector2(1080, 400), Vector2(60, 60))]),
	}
	await K.frames(20)
	var tested := 0
	for n in objs:
		var s = objs[n]
		if not is_instance_valid(s):
			note(n, "no se creó"); continue
		K.sm.set_selection([s] as Array[Node2D])
		await K.frames(4)
		for p in K.ic.PROPS:
			var v = K.ic._read(s, p)
			var nv = newval(p, v)
			if v == null or nv == null or p == "visible": continue
			var before := state(s)
			K.ic.apply(p, nv)
			await K.frames(2)
			tested += 1
			var got = K.ic._read(s, p)
			if p in ["width", "height"] and n != "párrafo" and absf(float(got) - float(nv)) > 0.6:
				note(n, "%s: pedido %s, queda %s" % [p, nv, got])
			if same(got, v):
				print("INFO sin efecto: ", n, " · ", p, " ", v, " → ", nv)
				continue
			var after := state(s)
			K.hm.undo()
			await K.frames(2)
			var d := diff(before, state(s))
			if not d.is_empty(): note(n, "%s: deshacer no lo deja igual %s" % [p, d.slice(0, 3)])
			K.hm.redo()
			await K.frames(2)
			d = diff(after, state(s))
			if not d.is_empty(): note(n, "%s: rehacer no lo deja igual %s" % [p, d.slice(0, 3)])
			K.hm.undo()
			await K.frames(1)
		# degradado y luego color liso (inspector y panel de color)
		if K.ic._read(s, "fill_paint") != null and n != "pincel":
			K.ic.apply("fill_paint", grad())
			await K.frames(2)
			var got_g: bool = K.ic._read(s, "fill_paint").get("type") == "linear"
			if not got_g: print("INFO sin degradado de relleno: ", n)
			else:
				K.ic.apply("fill_color", Color(0.1, 0.6, 0.2))
				await K.frames(2)
				if K.ic._read(s, "fill_paint").get("type") != "solid": note(n, "color liso no quita el degradado")
				K.hm.undo()
				await K.frames(2)
				if K.ic._read(s, "fill_paint").get("type") != "linear": note(n, "deshacer el color liso no devuelve el degradado")
				var c0 = K.ic._read(s, "fill_color")
				K.ic.apply("fill_color", c0)
				await K.frames(2)
				if K.ic._read(s, "fill_paint").get("type") != "solid": note(n, "elegir el mismo color no quita el degradado")
				K.hm.undo()
				await K.frames(2)
				K.ic.apply("fill_paint", {"type": "solid", "color": Color.BLACK})
				await K.frames(2)
			# elegir color ARRASTRANDO en el panel (en vivo) y deshacer
			if got_g:
				K.ic.apply("fill_paint", grad())
				await K.frames(2)
				var cc = root.get_node("ColorCore")
				cc._begin_live("fill")
				for c in [Color(0.3, 0.3, 0.9), Color(0.4, 0.8, 0.9)]:
					cc._fill_paint = {"type": "solid", "color": c}
					cc.fill_color = c
					cc._apply_live("fill")
				cc.end_live()
				await K.frames(2)
				if K.ic._read(s, "fill_paint").get("type") != "solid": note(n, "color en vivo no quita el degradado")
				K.hm.undo()
				await K.frames(2)
				if K.ic._read(s, "fill_paint").get("type") != "linear": note(n, "deshacer el color en vivo no devuelve el degradado")
				K.ic.apply("fill_paint", {"type": "solid", "color": Color.BLACK})
				await K.frames(2)
		# tiradores: agrandar y girar, deshacer y rehacer
		K.sm.set_selection([s] as Array[Node2D])
		await K.frames(3)
		var tool = K.ic._mt
		for h in ["br", "rc", "tc", "rot_br"]:
			var r0: Rect2 = tool._global_rect(s)
			tool.start_handle_transform(h)
			var g0: Vector2 = r0.end
			tool.transform_initial_mouse = g0
			var to: Vector2 = g0 + (Vector2(40, -30) if h != "br" else Vector2(40, 30))
			if h.begins_with("rot"): tool._apply_rotation(to)
			else: tool._apply_resize(to)
			var r1: Rect2 = tool._global_rect(s)
			tool._on_release(to)
			await K.frames(2)
			var r2: Rect2 = tool._global_rect(s)
			if r1.is_equal_approx(r0) and not (n in ["elipse"] and h.begins_with("rot")):
				note(n, "tirador %s no hace nada" % h)
				continue
			K.hm.undo()
			await K.frames(2)
			var ru: Rect2 = tool._global_rect(s)
			if ru.position.distance_to(r0.position) > 0.6 or ru.size.distance_to(r0.size) > 0.6: note(n, "tirador %s: deshacer %s → %s" % [h, r0, ru])
			K.hm.redo()
			await K.frames(2)
			ru = tool._global_rect(s)
			if ru.position.distance_to(r2.position) > 0.6 or ru.size.distance_to(r2.size) > 0.6: note(n, "tirador %s: rehacer %s → %s" % [h, r2, ru])
			K.hm.undo()
			await K.frames(2)
		# teclas
		K.sm.set_selection([s] as Array[Node2D])
		await K.frames(4)
		var mt = K.canvas.get("current_tool")
		await key(KEY_G)
		var bb = mt.get("_bounding_box")
		print("INFO tecla G ", n, ": línea ", bb.has_gradient_annotator() if bb else "sin caja")
		await key(KEY_ESCAPE)
		K.sm.set_selection([s] as Array[Node2D])
		await K.frames(3)
		var par: Node = s.get_parent()
		var n0: int = K.count_shapes(K.cont)
		await key(KEY_D, true)
		await K.frames(4)
		var n1: int = K.count_shapes(K.cont)
		if n1 <= n0: note(n, "Ctrl+D no duplica (%d → %d)" % [n0, n1])
		K.hm.undo()
		await K.frames(4)
		if K.count_shapes(K.cont) != n0: note(n, "deshacer duplicar (%d → %d)" % [n0, K.count_shapes(K.cont)])
		K.sm.set_selection([s] as Array[Node2D])
		await K.frames(3)
		await key(KEY_DELETE)
		if is_instance_valid(s) and s.is_inside_tree(): note(n, "Supr no borra")
		else:
			K.hm.undo()
			await K.frames(4)
			if not (is_instance_valid(s) and s.get_parent() == par): note(n, "deshacer borrar no lo devuelve")
	print("INFO propiedades probadas: ", tested)
	print("RESULT: ", bad.size())
	quit(mini(bad.size(), 100))
