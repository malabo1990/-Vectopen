## SUAVIZAR con el RATÓN: un trazado tembloroso con muchos nodos y un trazo de
## pincel dibujado a pulso, desde el panel «Bézier y nodos» (vista previa,
## aplicar, deshacer) y desde el clic derecho.
extends "res://test/e2e/ui_path_menu_e2e.gd"

func info() -> String:
	return (ctl("SmoothInfo") as Label).text if ctl("SmoothInfo") else ""

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_path_smooth")
	K.check("arranque", await K.boot("smart"))
	dx = 260.0 if OS.get_environment("FORCE_MODE") == "professional" else 0.0
	api = K.api
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	ab = await K.artboard(Vector2(1200, 800), "Suavizar")
	await K.look_at(ab, 0.8)
	root.get_node("PerformanceManager").set_idle_render(false)
	# ── trazado con 160 nodos y temblor ──
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var c := Curve2D.new()
	for i in 160:
		var x := i * 3.0
		c.add_point(Vector2(100 + dx + x, 260 + sin(x * 0.02) * 90.0) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3)))
	var w = api.add_path(PackedVector2Array([Vector2.ZERO, Vector2.ONE]), false, "Mano")
	w.position = Vector2.ZERO
	w.curve = c
	w.stroke_width = 4.0
	root.get_node("HistoryManager").clear()
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
	api.select([w])
	await K.frames(8)
	await K.shot("1_antes")
	await press("Tab_smooth")
	await K.frames(20)
	var pv = preview()
	K.check("vista previa con pocos nodos", pv and pv.visible and pv._old.size() == 160 and pv._new.size() >= 3 and pv._new.size() <= 9, str([pv._old.size(), pv._new.size()] if pv else []))
	K.check("el original no cambia hasta aplicar", w.curve.point_count == 160)
	K.check("dice los nodos de antes y de después", info().contains("160"), info())
	await K.shot("2_vista_previa")
	await press("Soft_little")
	await K.frames(20)
	K.check("«Ligero» pone 25 %", is_equal_approx((ctl("SmoothAmount") as NumericField).value, 25.0))
	K.check("y se separa menos o igual", pv._new.size() >= 3, info())
	await press("Soft_much")
	await K.frames(20)
	K.check("«Fuerte» pone 80 %", is_equal_approx((ctl("SmoothAmount") as NumericField).value, 80.0))
	await press("Soft_medium")
	await K.frames(20)
	var n1: int = pv._new.size()
	await press("SmoothApply")
	await K.frames(6)
	K.check("aplicar deja los de la vista previa", w.curve.point_count == n1 and not pv.visible, "%d %d" % [w.curve.point_count, n1])
	await K.shot("3_despues")
	await undo()
	K.check("un Ctrl+Z lo deshace", w.curve.point_count == 160, str(w.curve.point_count))
	# ── pincel dibujado con el ratón ──
	await wipe()
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
	await K.frames(4)
	await press("Tab_smooth")   # se queda abierta al ponerse a dibujar
	K.canvas.switch_tool("brush")
	await K.frames(8)
	var pts: Array = []
	for i in 60:
		var x := i * 8.0
		pts.append(scr(Vector2(110 + x, 420 + sin(x * 0.018) * 80.0) + Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))))
	await move(pts[0])
	ev(pts[0], 1, true)
	await K.frames(2)
	var red := false
	for p in pts:
		ev(p, 0, true)
		await process_frame
		red = red or pv.visible
	await K.shot("3b_dibujando")
	ev(pts[pts.size() - 1], 1, false)
	for i in 30:
		await K.frames(1)
		red = red or pv.visible
	K.check("al dibujar no sale ninguna línea de vista previa", not red and ctl("SmoothApply") == null)
	var lines := paths().filter(func(n: Node) -> bool: return n is Line2D)
	K.check("hay un trazo de pincel", lines.size() == 1, str(paths()))
	if lines.size() == 1:
		var l: Line2D = lines[0]
		var was := l.points.duplicate()
		K.canvas.switch_tool("move")
		api.select([l])
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
		await K.frames(10)
		await K.shot("4_pincel_antes")
		await press("Tab_smooth")
		await K.frames(20)
		K.check("el pincel también tiene vista previa", pv.visible and pv._new.size() >= 3, info())
		await K.shot("5_pincel_vista_previa")
		await press("SmoothApply")
		await K.frames(8)
		K.check("sigue siendo pincel, y más liso", is_instance_valid(l) and turning(l.points) < turning(was) * 0.7, "%.0f → %.0f" % [turning(was), turning(l.points)])
		K.check("mismos extremos", l.points[0].distance_to(was[0]) < 0.5 and l.points[l.points.size() - 1].distance_to(was[was.size() - 1]) < 0.5)
		await K.shot("6_pincel_despues")
		await undo()
		K.check("se deshace", l.points == was)
	# ── clic derecho ──
	await wipe()
	var w2 = api.add_path(PackedVector2Array([Vector2.ZERO, Vector2.ONE]), false, "Mano 2")
	w2.position = Vector2.ZERO
	w2.curve = c
	w2.stroke_width = 14.0
	await K.frames(4)
	await choose(w2, scr(c.get_point_position(40) - Vector2(dx, 0)), "Suavizar trazado…", "7_menu")
	K.check("abre Suavizar con el trazado elegido", ctl("SmoothApply") != null and not (ctl("SmoothApply") as Button).disabled, info())
	for k in Settings.DEFAULTS:
		Settings.store(k, Settings.DEFAULTS[k])
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)

func turning(p: PackedVector2Array) -> float:
	var t := 0.0
	for i in range(1, p.size() - 1):
		t += absf((p[i] - p[i - 1]).angle_to(p[i + 1] - p[i]))
	return rad_to_deg(t)
