## PERSONA 3D + CONTORNOS: poses, caras y manos, y su dibujo de línea.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://person_trace")
	K.check("arranque", await K.boot("smart"))
	var api = K.api
	var ab = await K.artboard(Vector2(1500, 900), "Figuras")
	await K.look_at(ab)
	var gm = load("res://script_gdscript/shapes/person3d.gd")
	var MQ = load("res://script_gdscript/shapes/mannequin3d.gd")
	var x := 0
	var worst := 0
	for pose in ["stand", "walk", "run", "sit", "wave", "hero"]:
		var fig: Node3D = gm.figure({"weight": -0.4 + 0.15 * x, "smile": 0.7})
		var path := "user://person/zz%d.glb" % x
		MQ.offer_figure(path, fig)
		fig.free()
		var m = api.add_mannequin(Vector2(140 + 240 * x, 230), pose, 400.0)
		var d: Dictionary = m.mannequin.duplicate(true)
		d["style"] = "figure"
		d["figure"] = path
		m.set_mannequin(d)
		await K.frames(6)
		var t := Time.get_ticks_msec()
		var g = api.trace_3d(m)
		var ms := Time.get_ticks_msec() - t
		worst = maxi(worst, ms)
		K.check(pose + ": silueta y líneas", g != null and g.get_child_count() > 12, "%d ms, %d trazados" % [ms, g.get_child_count() if g else 0])
		if g:
			var nodes := 0
			for c in g.get_children():
				nodes += c.curve.point_count
			print("INFO %s %d ms, %d trazados, %d nodos" % [pose, ms, g.get_child_count(), nodes])
			g.position += Vector2(0, 440)
			if "doc_position" in g:
				g.doc_position = DVec2.from_v2(g.position)
		x += 1
	print("BENCH peor %d ms" % worst)
	# regression: con un brazo fuera del encuadre, la mancha tocaba el borde, su
	# contorno quedaba abierto y no había silueta
	for pose in ["tpose", "jump", "hero"]:
		var out = api.add_mannequin(Vector2(700, 400), pose, 400.0)
		out.model_rotation = Vector3.ZERO
		await K.frames(4)
		var g = api.trace_3d(out)
		var sil = g.get_child(0) if g else null
		var box: Rect2 = Rect2()
		if sil:
			var pts: PackedVector2Array = sil.curve.get_baked_points()
			box = Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				box = box.expand(p)
		K.check(pose + ": silueta aunque se salga del encuadre", sil != null and sil.stroke_width == 0.0 and box.size.y > 300.0 and box.size.x <= 301.0, str(box))
		api.delete([g, out])
	api.select([])
	await K.frames(30)
	await K.shot("1_figuras")
	# ── cara de cerca y detalle ──
	var ab2 = await K.artboard(Vector2(1500, 900), "Caras")
	await K.look_at(ab2)
	x = 0
	for mood in [{"smile": 1.0}, {"open": 1.0, "brows": 0.8}, {"angry": 1.0, "teeth": 0.7}]:
		var fig: Node3D = gm.figure(mood)
		MQ.offer_figure("user://person/cara%d.glb" % x, fig)
		fig.free()
		var m = api.add_mannequin(Vector2(250 + 500 * x, 230), "stand", 440.0)
		var d: Dictionary = m.mannequin.duplicate(true)
		d["style"] = "figure"
		d["figure"] = "user://person/cara%d.glb" % x
		m.set_mannequin(d)
		m.size = Vector2(440, 440)
		m.view_target = Vector3(0, 0.76, 0)
		m.camera_distance = 0.75
		await K.frames(8)
		var t := Time.get_ticks_msec()
		var g = api.trace_3d(m, {"detail": 0.7, "width": 1.6})
		print("INFO cara %d ms, %d trazados" % [Time.get_ticks_msec() - t, g.get_child_count() if g else 0])
		K.check("cara %d" % x, g != null and g.get_child_count() > 8)
		if g:
			g.position += Vector2(0, 450)
			if "doc_position" in g:
				g.doc_position = DVec2.from_v2(g.position)
		x += 1
	root.get_node("GlobalEvents").emit_safe("close_tool_panels")
	api.select([])
	await K.frames(10)
	await K.shot("2_caras")
	# ── manos: abierta, a medias y puño (la punta va hacia la palma) ──
	var tips: Array = []
	for k in [0.0, 1.0]:
		var bd: Dictionary = gm.body({"hand_l": k, "hand_r": k})
		var nm: Array = Array(gm._names)
		var one: Array = []
		for side in ["left", "right"]:
			var w: Vector3 = bd["joints"][nm.find(side + "_hand")]
			one.append((bd["joints"][nm.find(side + "_hand_middle_4")] as Vector3) - w)
		tips.append(one)
	for i in 2:
		var inward := -1.0 if i == 0 else 1.0       # la izquierda está en +x
		K.check("cerrar la mano %s: dedos hacia la palma" % ["izquierda", "derecha"][i], (tips[1][i].x - tips[0][i].x) * inward > 0.02 and tips[1][i].length() < tips[0][i].length() * 0.75, "%s → %s" % [tips[0][i], tips[1][i]])
	var ab3 = await K.artboard(Vector2(1500, 900), "Manos")
	await K.look_at(ab3)
	x = 0
	for k in [0.0, 0.45, 1.0]:
		var fig: Node3D = gm.figure({"hand_l": k, "hand_r": k})
		MQ.offer_figure("user://person/mano%d.glb" % x, fig)
		fig.free()
		for row in 2:
			var m = api.add_mannequin(Vector2(180 + 360 * x, 230 + 430 * row), "stand", 420.0)
			var d: Dictionary = m.mannequin.duplicate(true)
			d["style"] = "figure"
			d["figure"] = "user://person/mano%d.glb" % x
			d["pose"]["elbow_r"] = [-95.0, 0.0, 0.0]
			d["pose"]["elbow_l"] = [-95.0, 0.0, 0.0]
			m.set_mannequin(d)
			m.size = Vector2(340, 420)
			m.view_target = Vector3(0, 0.25, 0.25)
			m.camera_distance = 0.75
			m.model_rotation = Vector3(0, 25 if row == 0 else 100, 0)
		x += 1
	await K.frames(20)
	root.get_node("GlobalEvents").emit_safe("close_tool_panels")
	api.select([])
	await K.frames(40)
	await K.shot("3_manos")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
