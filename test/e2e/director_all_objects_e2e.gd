# =============================================================================
# DIRECTOR DE EFECTOS EN EL LIENZO CON TODOS LOS OBJETOS (clics reales):
# figura, círculo-astroide con agujero, Bézier, TEXTO, trazo de PINCEL,
# IMAGEN, GRUPO y modelo 3D. Para cada uno: la herramienta lo toma, «+ Sombra»
# la añade, arrastrar el tirador la mueve, se ve en el lienzo y Ctrl+Z la
# deshace. Antes solo funcionaba con figuras y trazados.
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/director_all_objects_e2e.gd
# =============================================================================
extends SceneTree

var Dir

var K
var api
var ab: Node2D

func _init() -> void:
	_run.call_deferred()
	create_timer(600.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	# Solo al MOVER: mover el puntero del sistema al pulsar provoca un
	# movimiento «sin botón» que cancela el arrastre (pruebas inestables).
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask == 0:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func click(at: Vector2) -> void:
	await move(at, false)
	await btn(at, true)
	await btn(at, false)
	await K.frames(4)

func drag(a: Vector2, b: Vector2) -> void:
	await move(a, false)
	await btn(a, true)
	for i in range(1, 11):
		await move(a.lerp(b, i / 10.0), true)
	await btn(b, false)
	await K.frames(4)

func shadow_of(n) -> Dictionary:
	for f in Dir._fx(n):
		if f is Dictionary and String(f.get("type", "")) == "Drop Shadow":
			return f
	return {}

func _shot() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _dark_count(img: Image, r: Rect2) -> int:
	var n := 0
	for y in range(int(r.position.y), int(r.end.y), 2):
		for x in range(int(r.position.x), int(r.end.x), 2):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				var c := img.get_pixel(x, y)
				if c.get_luminance() < 0.75 and absf(c.r - c.g) < 0.08 and absf(c.g - c.b) < 0.08:
					n += 1
	return n

func _make(kind: String, c: Vector2) -> Node2D:
	match kind:
		"rectángulo":
			var r: Node2D = api.add_rect(c, Vector2(200, 140), 16.0)
			r.fill_color = Color(0.26, 0.6, 0.9)
			r.stroke_width = 0.0
			return r
		"astroide con agujero":
			var e: Node2D = api.add_ellipse(c, Vector2(200, 230))
			e.lame_exp = 0.6
			e.shape_mode = "donut"
			e.inner_radius_ratio = 0.45
			e.fill_color = Color(0.95, 0.6, 0.2)
			e.stroke_width = 0.0
			return e
		"Bézier":
			var pts := PackedVector2Array()
			for i in 6:
				var a := TAU * i / 6.0
				pts.append(c + Vector2(cos(a), sin(a)) * (110.0 if i % 2 == 0 else 70.0))
			var p: Node2D = api.add_path(pts, true)
			p.fill_color = Color(0.3, 0.75, 0.45)
			return p
		"texto":
			return api.add_text(c - Vector2(120, 45), "Texto", 90, Color(0.85, 0.2, 0.3))
		"pincel":
			var l := Line2D.new()
			l.name = "Pincel"
			var lp := PackedVector2Array()
			for i in 60:
				var f := float(i) / 59.0
				lp.append(c + Vector2(-110 + 220 * f, 30 * sin(f * 6.0)))
			l.points = lp
			l.width = 18.0
			l.default_color = Color(0.5, 0.2, 0.8)
			l.joint_mode = Line2D.LINE_JOINT_ROUND
			l.begin_cap_mode = Line2D.LINE_CAP_ROUND
			l.end_cap_mode = Line2D.LINE_CAP_ROUND
			return api.add(l)
		"imagen":
			var img := Image.create(160, 120, false, Image.FORMAT_RGBA8)
			img.fill(Color(0.2, 0.7, 0.8))
			return api.add_image(img, c)
		"grupo":
			var a1: Node2D = api.add_rect(c - Vector2(50, 0), Vector2(90, 90), 8.0)
			a1.fill_color = Color(0.9, 0.4, 0.4)
			a1.stroke_width = 0.0
			var a2: Node2D = api.add_ellipse(c + Vector2(55, 0), Vector2(90, 90))
			a2.fill_color = Color(0.4, 0.5, 0.95)
			a2.stroke_width = 0.0
			return api.group([a1, a2])
		"modelo 3D":
			return api.add_primitive("cube", c, 150.0)
	return null

func _run() -> void:
	Dir = load("res://script_gdscript/tools/FxDirectorTool.gd")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://director_all")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	ab = await K.artboard(Vector2(900, 600), "Todos", Color(0.98, 0.98, 0.99))
	await K.look_at(ab, 1.0)
	K.canvas.camera.position = ab.global_position + Vector2(450, 300)
	await K.frames(4)
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	var tool_btn: Button = tb.find_child("Tool_fx", true, false) if tb else null
	K.check("la barra tiene el Director de efectos", tool_btn != null)
	if tool_btn == null:
		quit(1)
		return
	var only := OS.get_environment("DIRECTOR_ONLY")
	for kind in ["rectángulo", "astroide con agujero", "Bézier", "texto", "pincel", "imagen", "grupo", "modelo 3D"]:
		if only != "" and kind != only:
			continue
		var n: Node2D = _make(kind, Vector2(450, 300))
		await K.frames(4)
		if n == null:
			K.check("%s: se crea" % kind, false)
			continue
		api.select([n])
		await K.frames(3)
		await click(tool_btn.get_global_rect().get_center())
		var tool = K.canvas.current_tool
		var is_dir: bool = tool != null and tool.get_script() != null and String(tool.get_script().resource_path).ends_with("FxDirectorTool.gd")
		K.check("%s: el Director lo toma" % kind, is_dir and tool.target() == n, "tool=%s" % (tool.get_script().resource_path.get_file() if tool and tool.get_script() else "?"))
		if not is_dir or tool.target() != n:
			n.queue_free()
			await K.frames(3)
			continue
		for i in 3:
			await process_frame
		var area: Rect2 = K.canvas.get_viewport().get_canvas_transform() * (n.global_transform * Dir._bounds(n))
		area = area.grow(160)
		var before := _dark_count(await _shot(), area)
		var chip := Rect2()
		for cr in tool._chip_rects:
			if String(cr[1]) == "Drop Shadow":
				chip = cr[0]
		K.check("%s: botón «+ Sombra»" % kind, chip.size.x > 0)
		await click(chip.get_center())
		var f := shadow_of(n)
		K.check("%s: «+ Sombra» la añade" % kind, not f.is_empty())
		if f.is_empty():
			n.queue_free()
			continue
		var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
		var hs: Dictionary = tool.handles(n)
		K.check("%s: tirador de la sombra" % kind, hs.has("shadow"))
		if hs.has("shadow"):
			var hpos: Vector2 = vp * (hs["shadow"][0] as Vector2)
			var ox0 := float(f.get("offset_x", 0.0))
			await drag(hpos, hpos + Vector2(40, 30))
			f = shadow_of(n)
			K.check("%s: arrastrar mueve la sombra" % kind, float(f.get("offset_x", 0.0)) > ox0 + 20.0, "%s → %s" % [ox0, f.get("offset_x")])
		await K.frames(6)
		var after := _dark_count(await _shot(), area)
		K.check("%s: la sombra se ve en el lienzo" % kind, after > before + 30, "%d → %d" % [before, after])
		await K.shot("dir_" + kind.replace(" ", "_"))
		api.undo()
		await K.frames(3)
		var f2 := shadow_of(n)
		K.check("%s: Ctrl+Z deshace el arrastre" % kind, not f2.is_empty() and float(f2.get("offset_x", 0.0)) < float(f.get("offset_x", 0.0)) - 10.0)
		# volver a seleccionar para el siguiente
		api.select([])
		n.queue_free()
		await K.frames(4)
		var sel_tool = root.find_child("ModernBottomToolbar", true, false).find_child("Tool_select", true, false)
		if sel_tool:
			await click(sel_tool.get_global_rect().get_center())
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
