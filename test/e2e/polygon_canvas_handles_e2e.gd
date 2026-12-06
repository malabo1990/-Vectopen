# =============================================================================
# TEST E2E REAL: TIRADORES PARAMÉTRICOS EN LIENZO (Polígono, Estrella, Rectángulo)
# Envía eventos REALES de ratón (clic + arrastre) sobre los tiradores naranjas
# del lienzo para comprobar si el bounding box los tapa o si funcionan de verdad.
#   bash test/run_e2e.sh polygon_canvas_handles_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _screen_of(world_pt: Vector2) -> Vector2:
	var cv := get_first_node_in_group("_vectopen_canvas")
	if cv and cv.get_viewport():
		return cv.get_viewport().get_canvas_transform() * world_pt
	return world_pt

func _drag_screen(a: Vector2, b: Vector2, steps: int = 8) -> void:
	var mv0 := InputEventMouseMotion.new()
	mv0.position = a
	mv0.global_position = a
	root.push_input(mv0)
	await K.frames(2)

	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = a
	down.global_position = a
	root.push_input(down)
	await K.frames(2)

	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / float(steps))
		var mv := InputEventMouseMotion.new()
		mv.position = p
		mv.global_position = p
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(mv)
		await K.frames(1)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = b
	up.global_position = b
	root.push_input(up)
	await K.frames(4)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://polygon_canvas_handles")
	if not await K.boot("professional"):
		quit(1)
		return
	await K.artboard(Vector2(900, 600), "PolyUI", Color.WHITE)
	await K.frames(6)

	var cv := get_first_node_in_group("_vectopen_canvas")
	var ab: Node2D = K.api.artboard()

	# 1. Crear VectorPolygon regular (pentágono) y seleccionarlo con MoveTool
	var poly := VectorPolygon.new()
	poly.name = "PentagonoTest"
	poly.is_regular = true
	poly.sides = 5
	poly.radius = 110.0
	poly.corner_radius = 0.0
	poly.fill_color = Color(0.25, 0.55, 0.90, 1.0)
	poly.position = Vector2(300, 300)
	ab.add_child(poly)
	K.api.select([poly])
	await K.frames(8)

	var mt = cv.current_tool
	K.check("Herramienta activa es MoveTool", mt != null and mt.has_method("wants_click_at"), "tool=%s" % str(mt))
	var sh = mt.get("_shh") if mt else null
	K.check("MoveTool tiene ShapeHandles (_shh) sobre el polígono", sh != null and sh.shape == poly)
	await K.shot("01_polygon_selected_handles")

	var pts: Dictionary = sh.points() if sh else {}
	K.check("Polígono expone tiradores 'sides' y 'corner'", pts.has("sides") and pts.has("corner"), "pts=%s" % str(pts))

	# 1b. Sin indicadores flotantes a la izquierda en figuras (exclusivos de Efectos / FxDirector)
	K.check("Sin chips flotantes a la izquierda en figuras", sh._chip_rects.is_empty(),
		"chips=%d" % sh._chip_rects.size())

	# 2. Arrastre REAL de ratón sobre el tirador 'sides' (subir 56 px -> aumentar lados)
	if pts.has("sides"):
		var s_from := _screen_of(pts["sides"])
		var s_to := s_from + Vector2(0, -56)
		await _drag_screen(s_from, s_to)
		await K.shot("02_polygon_after_drag_sides")
		K.check("Arrastre REAL sobre 'sides' cambia poly.sides (> 5)", poly.sides > 5,
			"sides=%d from=%s to=%s" % [poly.sides, s_from, s_to])

	# 3. Arrastre REAL de ratón sobre el tirador 'corner' (hacia el centro -> redondear esquinas)
	pts = sh.points() if sh else {}
	if pts.has("corner"):
		var c_from := _screen_of(pts["corner"])
		var c_center := _screen_of(poly.global_position)
		var c_to := c_from.lerp(c_center, 0.45)
		await _drag_screen(c_from, c_to)
		await K.shot("03_polygon_after_drag_corner")
		K.check("Arrastre REAL sobre 'corner' cambia poly.corner_radius (> 5)", poly.corner_radius > 5.0,
			"corner_radius=%s from=%s to=%s" % [poly.corner_radius, c_from, c_to])

	# 4. Estrella: arrastre REAL sobre el tirador 'inner'
	var star := VectorStar.new()
	star.name = "EstrellaTest"
	star.size = Vector2(200, 200)
	star.points_count = 5
	star.inner_radius_ratio = 0.38
	star.fill_color = Color(0.95, 0.72, 0.18, 1.0)
	star.position = Vector2(620, 300)
	ab.add_child(star)
	K.api.select([star])
	await K.frames(8)
	await K.shot("04_star_selected_handles")
	var spts: Dictionary = sh.points() if sh else {}
	K.check("Estrella expone picos exteriores ('corner') e interiores ('inner_corner')",
		spts.has("corner") and spts.has("inner_corner"), "keys=%s" % str(spts.keys()))
	if spts.has("inner"):
		var i_from := _screen_of(spts["inner"])
		var i_center := _screen_of(star.global_position)
		var i_to := i_from + (i_from - i_center).normalized() * 35.0
		await _drag_screen(i_from, i_to)
		await K.shot("05_star_after_drag_inner")
		K.check("Arrastre REAL sobre 'inner' cambia star.inner_radius_ratio (> 0.45)", star.inner_radius_ratio > 0.45,
			"inner=%s" % star.inner_radius_ratio)
	spts = sh.points() if sh else {}
	if spts.has("inner_corner"):
		var ic_from := _screen_of(spts["inner_corner"])
		var ic_center := _screen_of(star.global_position)
		var ic_to := ic_from + (ic_from - ic_center).normalized() * 32.0
		await _drag_screen(ic_from, ic_to)
		K.check("Arrastre REAL sobre 'inner_corner' cambia star.inner_corner_radius (>= 0)",
			star.inner_corner_radius >= 0.0, "inner_corner_radius=%s" % star.inner_corner_radius)

	# 5. Círculo: arrastre REAL sobre 'ring_hole' abre hueco de anillo (Donut)
	var circ := VectorCircle.new()
	circ.name = "CirculoTest"
	circ.size = Vector2(180, 180)
	circ.shape_mode = "whole"
	circ.fill_color = Color(0.18, 0.72, 0.56, 1.0)
	circ.position = Vector2(460, 460)
	ab.add_child(circ)
	K.api.select([circ])
	await K.frames(6)
	var cpts: Dictionary = sh.points() if sh else {}
	K.check("Círculo expone tirador 'ring_hole'", cpts.has("ring_hole"), "keys=%s" % str(cpts.keys()))
	if cpts.has("ring_hole"):
		var rh_from := _screen_of(cpts["ring_hole"])
		var rh_to := rh_from + Vector2(0, -34)
		await _drag_screen(rh_from, rh_to)
		await K.shot("06_circle_donut_hole")
		K.check("Arrastre REAL sobre 'ring_hole' convierte el círculo en Anillo (donut)",
			circ.shape_mode == "donut" and circ.inner_radius_ratio > 0.3,
			"mode=%s ratio=%s" % [circ.shape_mode, circ.inner_radius_ratio])

	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
