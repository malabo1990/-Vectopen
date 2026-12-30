# =============================================================================
# E2E VISUAL + RATÓN REAL: FLEX & CSS GRID PRO (Auto Layout avanzado)
#   1. Flex Pro: space-evenly, reverse, flex-grow proporcional (1 vs 2),
#      align-self, posición absoluta, padding 4 lados y matriz 3×3 visual
#   2. CSS Grid Bento 2D: pistas proporcionales "1fr 2fr 1fr", col_span=2,
#      row_span=2, col_gap y row_gap independientes + arrastre real de tiradores
#   3. Controles de elemento hijo: reordenar (←/→), spans, align-self +
#      tirador cian wrap_width en modo Salto (Wrap)
# =============================================================================
extends SceneTree

const AL = preload("res://script_gdscript/shapes/auto_layout.gd")
const LH = preload("res://script_gdscript/tools/move/layout_handles.gd")

var K
var api
var canvas
var sm
var ab: Node2D
var OUT := "user://flex_grid_pro"
var issues: Array[String] = []

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(cond: bool, msg: String) -> void:
	if not cond:
		issues.append(msg)
		print("AUDIT_FAIL: ", msg)
	else:
		print("AUDIT_OK: ", msg)

func _scr(gp: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * gp

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _drag_world(a_g: Vector2, b_g: Vector2, steps: int = 8) -> void:
	var a := _scr(a_g)
	var b := _scr(b_g)
	var mm := InputEventMouseMotion.new()
	mm.position = a; mm.global_position = a
	_send(mm); await K.frames(2)
	var dn := InputEventMouseButton.new()
	dn.button_index = MOUSE_BUTTON_LEFT; dn.pressed = true; dn.button_mask = MOUSE_BUTTON_MASK_LEFT
	dn.position = a; dn.global_position = a
	_send(dn); await K.frames(2)
	var prev := a
	for i in range(1, steps + 1):
		var cur := a.lerp(b, float(i) / float(steps))
		var mv := InputEventMouseMotion.new()
		mv.position = cur; mv.global_position = cur; mv.relative = cur - prev
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(mv); await K.frames(1)
		prev = cur
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; up.button_mask = 0
	up.position = b; up.global_position = b
	_send(up); await K.frames(4)

func snap(fname: String) -> void:
	await K.frames(8)
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo no llega ningún dibujo
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var p := ProjectSettings.globalize_path(OUT.path_join(fname + ".png"))
	img.save_png(p)
	print("SHOT: ", p, " ", img.get_size())

func _clear_ab() -> void:
	for c in ab.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			c.queue_free()

func _rect(pos: Vector2, sz: Vector2, col: Color, nm: String) -> VectorRectangle:
	var r := VectorRectangle.new()
	r.name = nm
	r.size = sz
	r.fill_color = col
	r.stroke_color = Color(0.15, 0.20, 0.28, 0.85)
	r.stroke_width = 1.5
	r.corner_radius = 8.0
	r.position = pos
	ab.add_child(r)
	return r

func _run() -> void:
	Input.use_accumulated_input = false
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	if not await K.boot("modern"):
		print("RESULT: FAIL boot modern")
		quit(1)
		return
	api = K.api
	canvas = K.canvas
	sm = K.sm
	ab = canvas.get_node("manager_script").get_active_artboard()
	canvas.camera.zoom = Vector2.ONE
	canvas.camera.position = ab.to_global(ab.artboard_size * 0.5)
	canvas.switch_tool("move")
	await K.frames(10)

	var c: Vector2 = ab.artboard_size * 0.5
	var ic := root.get_node("InspectorCore")

	# =========================================================================
	# 1. FLEX PRO: GROW PROPORCIONAL, SPACE-EVENLY, ALIGN-SELF, ABSOLUTE, 4-SIDE PAD
	# =========================================================================
	print("=== 1. FLEX PRO ENGINE + PANEL UI ===")
	_clear_ab()
	await K.frames(4)
	var bg_f := _rect(c, Vector2(460, 120), Color(0.95, 0.97, 1.0), "FlexCard")
	var g_flex: Node2D = api.make_layout([bg_f], {
		"mode": "row", "gap": 12.0, "auto": false,
		"pad_individual": true, "pad_top": 14.0, "pad_bottom": 14.0, "pad_left": 20.0, "pad_right": 20.0,
		"align": "space-evenly", "cross": "center"
	})
	var f1 := _rect(Vector2.ZERO, Vector2(60, 50), Color(0.22, 0.56, 0.96), "F1")
	var f2 := _rect(Vector2.ZERO, Vector2(60, 50), Color(0.95, 0.45, 0.28), "F2")
	var f3 := _rect(Vector2.ZERO, Vector2(60, 50), Color(0.18, 0.72, 0.52), "F3")
	var badge := _rect(Vector2(205, -45), Vector2(26, 26), Color(0.95, 0.20, 0.45), "BadgeAbs")
	for it in [f1, f2, f3, badge]:
		it.get_parent().remove_child(it)
		g_flex.add_child(it)
	AL.write_prop(badge, "layout_item_absolute", true)
	badge.position = Vector2(205, -45)
	AL.write_prop(f1, "layout_item_grow", 1.0)
	AL.write_prop(f2, "layout_item_grow", 2.0)
	AL.write_prop(f3, "layout_item_align_self", "stretch")
	AL.apply(g_flex)
	api.select([g_flex])
	await K.frames(8)

	_check(f2.size.x > f1.size.x + 40.0,
		"Flex grow proporcional (1 vs 2): F2 (%.1f px) > F1 (%.1f px)" % [f2.size.x, f1.size.x])
	_check(absf(f3.size.y - (120.0 - 28.0)) < 2.0,
		"Flex align-self=stretch estiró F3 a %.1f px (esperado ~92)" % f3.size.y)
	_check(badge.position.distance_to(Vector2(205, -45)) < 1.0,
		"Flex pos. absoluta: BadgeAbs mantuvo su posición flotante sin romper el flujo")

	# Verificar panel UI (matriz 3x3 + plantillas + padding 4 lados)
	var lp: Control = null
	for cand in root.find_children("layout", "PanelContainer", true, false):
		if (cand as Control).is_visible_in_tree():
			lp = cand as Control
			break
	_check(lp != null, "Panel Contenedor Flex/Grid visible al seleccionar contenedor")
	if lp != null:
		_check(lp.find_child("AlignMatrix", true, false) != null, "Panel Contenedor muestra Matriz visual 3×3")
		_check(lp.find_child("LayoutPresets", true, false) != null, "Panel Contenedor muestra Plantillas rápidas")
		var p4 := lp.find_child("Pad4Box", true, false) as Control
		_check(p4 != null and p4.visible, "Panel Contenedor expande 4 lados de padding (Arr/Der/Abj/Izq)")
	await snap("01_flex_pro_panel_and_handles")

	# =========================================================================
	# 2. CSS GRID BENTO 2D: 1fr 2fr 1fr + col_span + row_span + TIRADORES EN LIENZO
	# =========================================================================
	print("=== 2. CSS GRID BENTO 2D + LIVE GRID HANDLES ===")
	_clear_ab()
	await K.frames(4)
	var bg_g := _rect(c, Vector2(520, 320), Color(0.96, 0.97, 0.99), "BentoBg")
	var g_grid: Node2D = api.make_layout([bg_g], {
		"mode": "grid", "columns": 3, "grid_tracks": "1fr 2fr 1fr",
		"gap": 12.0, "row_gap": 16.0, "padding": 16.0,
		"cross": "stretch", "auto": false
	})
	var b0 := _rect(Vector2.ZERO, Vector2(80, 70), Color(0.24, 0.45, 0.92), "Hero2Cols")
	var b1 := _rect(Vector2.ZERO, Vector2(80, 70), Color(0.95, 0.62, 0.16), "Tall2Rows")
	var b2 := _rect(Vector2.ZERO, Vector2(80, 70), Color(0.16, 0.72, 0.56), "CellA")
	var b3 := _rect(Vector2.ZERO, Vector2(80, 70), Color(0.62, 0.36, 0.88), "CellB")
	var b4 := _rect(Vector2.ZERO, Vector2(80, 70), Color(0.90, 0.30, 0.46), "CellC")
	for it in [b0, b1, b2, b3, b4]:
		it.get_parent().remove_child(it)
		g_grid.add_child(it)
	AL.write_prop(b0, "layout_item_col_span", 2)
	AL.write_prop(b1, "layout_item_row_span", 2)
	AL.apply(g_grid)
	api.select([g_grid])
	await K.frames(8)

	var gm := AL.compute_grid_metrics(g_grid)
	var cw: Array = gm["col_w"]
	_check(cw.size() == 3 and absf(float(cw[1]) / maxf(float(cw[0]), 0.1) - 2.0) < 0.08,
		"CSS Grid tracks '1fr 2fr 1fr': col 1 (%.1f) = 2× col 0 (%.1f)" % [float(cw[1]), float(cw[0])])
	_check(b0.size.x > float(cw[0]) + float(cw[1]),
		"CSS Grid col_span=2: Hero2Cols abarca col 0 + col 1 (ancho=%.1f px)" % b0.size.x)
	_check(b1.size.y > float((gm["row_h"] as Array)[0]) * 1.8,
		"CSS Grid row_span=2: Tall2Rows abarca fila 0 + fila 1 (alto=%.1f px)" % b1.size.y)

	# Arrastre REAL del tirador `col_gap` y `row_gap` en el lienzo
	var lh := LH.new()
	lh.layout = g_grid
	var pts := lh.points()
	_check(pts.has("col_gap") and pts.has("row_gap"), "Grid en lienzo expone tiradores col_gap y row_gap")
	if pts.has("col_gap"):
		var cg0: float = float(AL.params(g_grid)["gap"])
		await _drag_world(pts["col_gap"] as Vector2, (pts["col_gap"] as Vector2) + Vector2(14, 0))
		var cg1: float = float(AL.params(g_grid)["gap"])
		_check(cg1 > cg0 + 5.0, "Arrastre real de col_gap subió separación columnas (%.0f -> %.0f px)" % [cg0, cg1])
	lh.layout = g_grid
	var pts2 := lh.points()
	if pts2.has("row_gap"):
		var rg0: float = AL.effective_row_gap(AL.params(g_grid))
		await _drag_world(pts2["row_gap"] as Vector2, (pts2["row_gap"] as Vector2) + Vector2(0, 14))
		var rg1: float = AL.effective_row_gap(AL.params(g_grid))
		_check(rg1 > rg0 + 5.0, "Arrastre real de row_gap subió separación filas (%.0f -> %.0f px)" % [rg0, rg1])
	await snap("02_grid_bento_pro_tracks_and_handles")

	# =========================================================================
	# 3. CONTROLES DE HIJO (REORDENAR + SPANS) + MODO WRAP CON TIRADOR ANCHO
	# =========================================================================
	print("=== 3. ITEM CHILD CONTROLS + WRAP WIDTH HANDLE ===")
	api.select([b0])
	await K.frames(6)
	var lp_item: Control = null
	for cand in root.find_children("layout", "PanelContainer", true, false):
		if (cand as Control).is_visible_in_tree():
			lp_item = cand as Control
			break
	_check(lp_item != null and lp_item.find_child("Layout_item_col_span", true, false) != null,
		"Al seleccionar un hijo en Grid aparecen controles de Ocupar cols / filas y Reordenar")
	var idx_before := AL.items(g_grid).find(b0)
	_check(AL.reorder_item(b0, 1) and AL.items(g_grid).find(b0) == idx_before + 1,
		"Reordenar elemento en 1 clic movió Hero2Cols (%d -> %d)" % [idx_before, AL.items(g_grid).find(b0)])

	# Probar tirador wrap_w en modo Salto (Wrap)
	api.select([g_grid])
	await K.frames(4)
	ic.apply("layout_mode", "wrap")
	await K.frames(6)
	lh.layout = g_grid
	var pts_w := lh.points()
	_check(pts_w.has("wrap_w"), "Modo Salto (Wrap) expone tirador cian de ancho en lienzo")
	ic.apply("layout_mode", "grid")
	await K.frames(4)
	api.select([b0])
	await K.frames(6)
	await snap("03_item_controls_and_wrap_handle")

	if issues.is_empty():
		print("FLEX_GRID_PRO_PASS: ALL CHECKS PASSED (0 issues)")
		quit(0)
	else:
		print("FLEX_GRID_PRO_FAIL: %d issues:" % issues.size())
		for i in issues:
			print("  - ", i)
		quit(1)
