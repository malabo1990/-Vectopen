# =============================================================================
# E2E INTERACTIVO DE UX EN LIENZO: BÉZIER + POLÍGONOS + CAD PARAMÉTRICO
# Prueba gestos reales en el lienzo:
#   1. Pluma Bézier con Shift 45° + HUD en vivo de longitud y ángulo
#   2. Bézier → CAD → Nodos (sin secuestro de panel) + arrastre de nodo con CAD vivo
#   3. Polígono + Rectángulo con cota vertical CAD arrastrable + igualdad de tamaño
#      + fórmula vinculada a esquinas + borrado individual (×) en panel CAD
# Guarda capturas en user://ux_canvas_shots/ para inspección visual directa.
# =============================================================================
extends SceneTree

var K
var api
var OUT := "user://ux_canvas_shots"
var issues: Array[String] = []

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(cond: bool, msg: String) -> void:
	if not cond:
		issues.append(msg)
		print("UX_ISSUE: ", msg)
	else:
		print("UX_OK: ", msg)

func snap(name: String) -> void:
	await K.frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var p := ProjectSettings.globalize_path(OUT.path_join(name + ".png"))
	img.save_png(p)
	print("SHOT: ", p, " ", img.get_size())

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	if not await K.boot("smart"):
		print("RESULT: FAIL boot smart")
		quit(1)
		return
	api = K.api
	await K.frames(12)

	var cv := root.get_tree().get_first_node_in_group("_vectopen_canvas")
	_check(cv != null, "Canvas encontrado")

	# ── 1. BÉZIER: Pluma + Shift 45° + HUD en vivo ──────────────────────────
	print("=== 1. BEZIER PEN + SHIFT SNAP + LIVE HUD ===")
	var bez_btn := root.find_child("button_toolbezier", true, false) as Button
	if bez_btn != null:
		bez_btn.pressed.emit()
	await K.frames(6)
	var bt = cv.current_tool
	_check(bt != null and bt.has_method("_apply_shift_snap"), "BezierTool activo con _apply_shift_snap")
	# Simular dibujo real: punto 0 en (180, 180), mover con Shift hacia (320, 194) -> debe fijarse a Y=180 (0°)
	var ab: Node2D = bt.target_artboard if ("target_artboard" in bt and is_instance_valid(bt.target_artboard)) else null
	if ab != null:
		bt._on_left_press(Vector2(180, 180))
		bt.is_dragging_handle = false
		bt.mouse_canvas = bt._apply_shift_snap(Vector2(320, 194), true)
		_check(absf(bt.mouse_canvas.y - 180.0) < 0.5, "Bezier Shift-snap fija 0° exacto (y=%.2f)" % bt.mouse_canvas.y)
		cv.queue_redraw()
		await snap("01_bezier_live_hud")
		bt._on_left_press(bt.mouse_canvas)
		bt.is_dragging_handle = false
		bt._on_left_press(Vector2(320, 310))
		bt.is_dragging_handle = false
		bt._finalize(false)
	await K.frames(6)
	var drawn_path: Path2D = bt._last_path if ("_last_path" in bt) else null
	_check(is_instance_valid(drawn_path) and drawn_path.curve.point_count >= 3, "Trazado Bézier creado con 3 nodos")

	# ── 2. BÉZIER → CAD → NODOS CON RESTRICCIONES EN VIVO ────────────────────
	print("=== 2. BEZIER -> CAD -> LIVE NODE CONSTRAINTS ===")
	var cad_btn := root.find_child("button_toolcad", true, false) as Button
	if cad_btn != null:
		cad_btn.pressed.emit()
	await K.frames(8)
	var cad_panel := root.find_child("cad", true, false) as Control
	var bez_panel := root.find_child("bezier", true, false) as Control
	_check(cad_panel != null and cad_panel.visible and (bez_panel == null or not bez_panel.visible),
		"CAD abierto y Bézier cerrado tras pulsar button_toolcad")

	# Cambiar a herramienta Nodos manteniendo CAD abierto y aplicar restricciones CAD al Bézier
	cv.switch_tool("nodeselection")
	await K.frames(6)
	var nt = cv.current_tool
	if is_instance_valid(drawn_path) and nt != null:
		nt.edit_path = drawn_path
		nt.selected_nodes.assign([0, 1])
	_check(cad_panel.visible and (bez_panel == null or not bez_panel.visible),
		"NodeSelectionTool respeta CAD abierto (0 secuestro)")
	var BezierCAD = load("res://script_gdscript/cad/bezier_cad.gd")
	BezierCAD.add_constraint(drawn_path, {"type": "seg_horizontal", "a": 0, "b": 1})
	BezierCAD.add_constraint(drawn_path, {"type": "seg_length", "a": 0, "b": 1, "value": 160.0})
	BezierCAD.add_constraint(drawn_path, {"type": "seg_perpendicular", "a1": 0, "b1": 1, "a2": 1, "b2": 2})
	BezierCAD.solve_path(drawn_path, 0)
	cad_panel.sync()
	cv.queue_redraw()
	await snap("02_bezier_cad_live_nodes")

	# Simular arrastre del nodo 0 hacia arriba (+0, -40) -> nodo 1 DEBE seguir en Y y mantener 160 px!
	var p0_before := drawn_path.curve.get_point_position(0)
	drawn_path.curve.set_point_position(0, p0_before + Vector2(0, -40))
	nt.selected_nodes.assign([0])
	nt._solve_bezier_cad_live()
	var p0_after := drawn_path.curve.get_point_position(0)
	var p1_after := drawn_path.curve.get_point_position(1)
	_check(absf(p0_after.y - p1_after.y) < 0.5 and absf(p0_after.distance_to(p1_after) - 160.0) < 1.0,
		"Arrastrar nodo 0 en Bézier mueve nodo 1 manteniendo H + 160 px (dist=%.1f)" % p0_after.distance_to(p1_after))

	# ── 3. POLÍGONO + RECTÁNGULO + COTA VERTICAL ARRASTRABLE EN LIENZO ───────
	print("=== 3. POLYGON + RECT + VERTICAL CAD DIM DRAG ===")
	cv.switch_tool("select")
	await K.frames(6)
	var r1: Node2D = api.add_rect(Vector2(520, 220), Vector2(140, 80), 4.0, "CadRect")
	r1.set("fill_color", Color(0.22, 0.52, 0.94, 1.0))
	var poly := VectorPolygon.new()
	poly.name = "CadHex"
	poly.is_regular = true
	poly.sides = 6
	poly.radius = 48.0
	poly.position = Vector2(520, 400)
	poly.fill_color = Color(0.16, 0.72, 0.54, 1.0)
	r1.get_parent().add_child(poly)
	api.select([r1, poly])
	await K.frames(6)
	var sel_panel := root.find_child("Selector", true, false) as Control
	_check(cad_panel.visible and (sel_panel == null or not sel_panel.visible),
		"Smart: seleccionar 2 objetos con CAD abierto NO es secuestrado por Alinear y distribuir")

	var Solver = load("res://script_gdscript/cad/parametric_solver.gd")
	var layer_n := r1.get_parent()
	var sys: Dictionary = Solver.get_system(layer_n)
	Solver.set_variable(sys, "esquina", 16.0)
	Solver.add_constraint(sys, {"type": "vertical", "a": "CadRect", "b": "CadHex"})
	var dc: Dictionary = Solver.add_constraint(sys, {"type": "distance", "a": "CadRect", "b": "CadHex", "value": 180.0})
	Solver.add_constraint(sys, {"type": "expr_prop", "a": "CadRect", "prop": "corner_radius", "value_expr": "esquina"})
	Solver.solve(sys, {"CadRect": r1, "CadHex": poly}, "CadRect")
	cad_panel.sync()
	cv.queue_redraw()
	await snap("03_polygon_cad_dimensions")

	# Probar arrastre VERTICAL de la cota CAD en lienzo (+50 px hacia abajo → 180 -> 230 px!)
	var ParamHandles = load("res://script_gdscript/tools/move/parametric_handles.gd")
	var ph = ParamHandles.new()
	ph.root_layer = layer_n
	var handles: Array = ParamHandles.dimension_handles(layer_n)
	var dist_h := {}
	for h in handles:
		if String(h["id"]) == String(dc["id"]):
			dist_h = h
			break
	_check(not dist_h.is_empty(), "Cota vertical CAD presente en dimension_handles")
	var hit_id: String = ph.hit(dist_h["mid"], 1.0)
	_check(hit_id == String(dc["id"]), "Hit-test de píldora de cota vertical acertado")
	ph.begin(hit_id, dist_h["mid"])
	ph.update((dist_h["mid"] as Vector2) + Vector2(0, 50))
	ph.finish()
	var new_dist: float = Solver.node_center(r1).distance_to(Solver.node_center(poly))
	_check(absf(new_dist - 230.0) < 1.5, "Arrastre vertical de cota CAD actualiza distancia 180→230 px (actual=%.1f)" % new_dist)
	_check(is_equal_approx(float(r1.get("corner_radius")), 16.0), "Fórmula CAD aplicó corner_radius=16 al rectángulo")

	# ── 4. CLÚSTER DE 3 CÍRCULOS (ESCENARIO EXACTO DEL USUARIO): TANGENTE + COTA DESPLAZADA ──
	print("=== 4. 3-CIRCLE TANGENT + OUTWARD CAD DIMENSION + ARTBOARD PANEL ===")
	var c1 := VectorCircle.new()
	c1.name = "CircA"
	c1.size = Vector2(76, 76)
	c1.position = Vector2(220, 560)
	c1.fill_color = Color(0.84, 0.85, 0.87, 1.0)
	c1.stroke_color = Color(0.15, 0.16, 0.2, 1.0)
	c1.stroke_width = 1.5
	layer_n.add_child(c1)

	var c2 := VectorCircle.new()
	c2.name = "CircB"
	c2.size = Vector2(76, 76)
	c2.position = Vector2(290, 595)
	c2.fill_color = Color(0.84, 0.85, 0.87, 1.0)
	c2.stroke_color = Color(0.15, 0.16, 0.2, 1.0)
	c2.stroke_width = 1.5
	layer_n.add_child(c2)

	var c3 := VectorCircle.new()
	c3.name = "CircC"
	c3.size = Vector2(76, 76)
	c3.position = Vector2(235, 655)
	c3.fill_color = Color(0.84, 0.85, 0.87, 1.0)
	c3.stroke_color = Color(0.15, 0.16, 0.2, 1.0)
	c3.stroke_width = 1.5
	layer_n.add_child(c3)

	Solver.add_constraint(sys, {"type": "tangent", "a": "CircA", "b": "CircB"})
	Solver.add_constraint(sys, {"type": "tangent", "a": "CircB", "b": "CircC"})
	var dc_circ: Dictionary = Solver.add_constraint(sys, {"type": "distance", "a": "CircA", "b": "CircC", "value": 92.0})
	Solver.solve(sys, {"CadRect": r1, "CadHex": poly, "CircA": c1, "CircB": c2, "CircC": c3}, "CircA")
	api.select([c1])
	# Simular hover del ratón sobre la píldora «92 px» para comprobar el resalte interactivo ‹ 92 px ›
	if cv != null and is_instance_valid(cv.current_tool) and "_pmh" in cv.current_tool:
		cv.current_tool._pmh.hover_constraint_id = String(dc_circ["id"])
	cad_panel.sync()
	cv.queue_redraw()
	await snap("04_circles_outward_cad_and_icons")

	# Probar el nuevo panel dedicado de Artboard / Responsivo en Smart
	var ab_btn := root.find_child("button_artboard", true, false) as Button
	_check(ab_btn != null and ab_btn.is_visible_in_tree(), "Smart: button_artboard visible")
	if ab_btn != null:
		ab_btn.pressed.emit()
	await K.frames(10)
	var ab_panel := root.find_child("artboard", true, false) as Control
	_check(ab_panel != null and ab_panel.is_visible_in_tree() and not cad_panel.visible,
		"Smart: panel Artboard+Responsivo abierto al pulsar button_artboard (cierra CAD)")
	await snap("05_smart_artboard_responsive_panel")

	# Verificar en Modern también (CAD + Artboard acoplados)
	root.get_node("GlobalUI").set_ui_mode("modern")
	await K.frames(20)
	var mod_ab := root.find_child("artboard", true, false) as Control
	if mod_ab != null:
		mod_ab.visible = true
		mod_ab.sync()
	api.select([c1])
	cv.queue_redraw()
	await snap("06_modern_artboard_and_cad_outward")

	# Probar botón × eliminar restricción en panel_cad
	var before_cnt := (sys.get("constraints", []) as Array).size()
	cad_panel._delete_constraint(String(dc["id"]))
	_check((sys.get("constraints", []) as Array).size() == before_cnt - 1, "Eliminar restricción individual (×) funciona")

	print("TOTAL_UX_ISSUES: ", issues.size())
	for iss in issues:
		print("  - ", iss)
	print("RESULT: ", "PASS" if issues.is_empty() else "ISSUES_FOUND")
	quit(0 if issues.is_empty() else 1)
