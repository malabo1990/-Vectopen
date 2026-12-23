# Panel de archivos: cabecera en UNA línea y altura que se cambia arrastrando.
extends SceneTree
var fails := 0
func _init() -> void:
	_run.call_deferred()
	create_timer(75.0).timeout.connect(func() -> void: quit(2))
func check(n: String, ok: bool, extra := "") -> void:
	print(("PASS " if ok else "FAIL ") + n + ("" if extra == "" else "  [" + extra + "]"))
	if not ok: fails += 1
func frames(n := 2) -> void:
	for i in n: await process_frame
func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("user://files_panel")
	root.get_texture().get_image().save_png("user://files_panel/%s.png" % n)
func mouse(at: Vector2, pressed: bool, dbl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.double_click = dbl
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(e, true)
	await process_frame
func move(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)
	await process_frame
func drag(from: Vector2, to: Vector2) -> void:
	await move(from)
	await mouse(from, true)
	for i in range(1, 9):
		await move(from.lerp(to, i / 8.0), MOUSE_BUTTON_MASK_LEFT)
	await mouse(to, false)
	await frames(3)

func _run() -> void:
	DirAccess.remove_absolute("user://panel_heights.cfg")
	var K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://files_panel")
	check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var gui = root.get_node("GlobalUI")
	var vp := root.get_visible_rect().size
	for mode in ["smart", "modern", "professional"]:
		gui.set_ui_mode(mode)
		await frames(20)
		root.get_node("GlobalEvents").emit_safe("request_export_dialog")
		await frames(12)
		var panel: Control = root.find_child("Panel_export", true, false)
		if not panel.is_visible_in_tree():
			panel.visible = true
			await frames(12)
		var ffl = root.find_child("FileFlowLayout", true, false)
		ffl.set_view("files")
		ffl.set_details_mode(false)
		await frames(8)
		var bar: Control = ffl.get_node("FileLibraryPanel/VBoxContainer/ViewBar")
		var row := bar.get_node("HBoxContainer")
		var ys := []
		for c in row.get_children():
			if c.visible:
				ys.append(c.get_global_rect().get_center().y)
		check(mode + " todo en una línea", ys.max() - ys.min() < 3.0 and bar.size.y <= 36.0, "alto %s" % bar.size.y)
		var rights: float = row.get_children().filter(func(c): return c.visible).back().get_global_rect().end.x
		check(mode + " la línea cabe", rights <= bar.get_global_rect().end.x + 0.5)
		check(mode + " dentro de la ventana", panel.get_global_rect().end.y <= vp.y + 0.5, str(panel.get_global_rect()))
		var g = panel.get_node("HeightGrip")
		var b: Control = g._bar
		var h0 := panel.size.y
		var from := b.get_global_rect().get_center()
		var dir := -1.0 if g.on_top() else 1.0
		var edge0 := panel.get_global_rect().end.y if g.on_top() else panel.global_position.y
		await drag(from, from + Vector2(0, 150.0 * dir))
		check(mode + " arrastrar agranda", absf(panel.size.y - h0 - 150.0) < 3.0, "%s → %s" % [h0, panel.size.y])
		var edge1 := panel.get_global_rect().end.y if g.on_top() else panel.global_position.y
		check(mode + " el borde pegado no se mueve", absf(edge0 - edge1) < 1.0)
		check(mode + " el tirador sigue al borde", absf(b.get_global_rect().get_center().y - from.y - 150.0 * dir) < 3.0)
		await shot(mode + "_grande")
		from = b.get_global_rect().get_center()
		await drag(from, from - Vector2(0, 900.0 * dir))
		check(mode + " no baja del mínimo", panel.size.y >= panel.get_combined_minimum_size().y - 0.5 and panel.size.y < h0, str(panel.size.y))
		await shot(mode + "_min")
		from = b.get_global_rect().get_center()
		await mouse(from, true, true)
		await mouse(from, false)
		await frames(3)
		check(mode + " doble clic amplía sin salirse", panel.size.y > vp.y * 0.6 and panel.get_global_rect().end.y <= vp.y + 0.5 and panel.global_position.y >= 0.0, str(panel.get_global_rect()))
		g.set_height(420.0)
		g._save()
		panel.visible = false
		await frames(4)
		panel.visible = true
		await frames(6)
		check(mode + " recuerda la altura", absf(panel.size.y - 420.0) < 2.0, str(panel.size.y))
		ffl.set_details_mode(true)
		await frames(6)
		check(mode + " en lista no sale el tamaño de iconos", not row.get_node("ZoomSlider").visible and row.get_node("detalles").button_pressed)
		ffl.set_view("recent")
		await frames(3)
		check(mode + " en Recientes no hay flechas", not row.get_node("BtnUp").visible)
		await shot(mode + "_lista")
		panel.visible = false
		await frames(3)
	var cfg := ConfigFile.new()
	check("altura guardada en disco", cfg.load("user://panel_heights.cfg") == OK and is_equal_approx(float(cfg.get_value("height", "files", 0)), 420.0))
	# pinceles
	gui.set_ui_mode("smart")
	await frames(15)
	var tm = root.get_node("ThemeManager")
	for th in ["light", "dark"]:
		tm.set_mode(th)
		K.canvas.switch_tool("brush")
		await frames(12)
		var bs: Control = current_scene.find_child("BrushShelf", true, false)
		if th == "light":
			var t = K.canvas.get_current_tool()
			t.apply_brush_style("pen")
			t.brush_width = 40.0
			bs.BrushPresets.add("Tinta gorda", t)
			t.brush_width = 2.0
			bs.refresh_presets()
			await frames(6)
		for id in bs._cards:
			var art = bs._cards[id].get_node("Sample")
			if art._tool.texture == null:
				check("dibujo de " + id, false)
		check(th + " barra de pinceles entera", bs.visible and bs.get_global_rect().end.y <= vp.y and bs._cards.size() == 7, str(bs.get_global_rect()))
		current_scene.queue_redraw()
		await frames(4)
		await RenderingServer.frame_post_draw
		var r := Rect2i(bs.get_global_rect().grow(14))
		var im := root.get_texture().get_image()
		im = im.get_region(r.intersection(Rect2i(Vector2i.ZERO, im.get_size())))
		im.resize(im.get_width() * 2, im.get_height() * 2, Image.INTERPOLATE_LANCZOS)
		im.save_png("user://files_panel/brush_%s.png" % th)
		var panel2: Control = root.find_child("Panel_export", true, false)
		panel2.visible = true
		root.find_child("FileFlowLayout", true, false).set_view("files")
		root.find_child("FileFlowLayout", true, false).set_details_mode(false)
		await frames(10)
		await shot("panel_" + th)
		panel2.visible = false
	print("RESULT fails=", fails)
	quit(1 if fails else 0)
