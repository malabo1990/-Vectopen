# =============================================================================
# PATRÓN EN EL TRAZO: api.set_stroke_pattern y el selector Relleno / Trazo
# del panel Patrones. Se ve en el lienzo, no toca el relleno, sale en el SVG
# (stroke="url(#pt…)"), se guarda / abre y se deshace. Mide el coste.
# =============================================================================
extends SceneTree

const P = preload("res://script_gdscript/shapes/patterns.gd")
var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func colors_in(img: Image, r: Rect2i) -> int:
	var seen := {}
	r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			var c := img.get_pixel(x, y)
			seen["%d,%d,%d" % [int(c.r * 8), int(c.g * 8), int(c.b * 8)]] = true
	return seen.size()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://stroke_pattern")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Trazos", Color.WHITE)
	await K.look_at(ab, 0.8)
	var r = api.add_rect(Vector2(300, 330), Vector2(320, 240), 20.0, "Marco")
	api.set_props(r, {"stroke_width": 40.0, "fill_color": Color("#fbf7ef"), "stroke_color": Color.BLACK})
	var p = api.add_path(PackedVector2Array([Vector2(560, 450), Vector2(700, 200), Vector2(880, 470)]), false, "Línea")
	api.set_props(p, {"stroke_width": 36.0, "stroke_color": Color.BLACK})
	await K.frames(4)
	K.check("set_stroke_pattern en un rectángulo", api.set_stroke_pattern(r, "lib:stripes_diag", {}) and P.has_stroke(r))
	K.check("el relleno no cambia (sin patrón de relleno)", not P.has_fill(r))
	K.check("set_stroke_pattern en un trazado", api.set_stroke_pattern(p, "lib:bricks", {"scale": 0.6}) and P.has_stroke(p))
	await K.frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	# franja del borde izquierdo del rectángulo (el trazo de 40 px)
	var edge: Vector2 = vp * r.to_global(Vector2(-160, 0))
	var nc := colors_in(img, Rect2i(Vector2i(edge) - Vector2i(10, 40), Vector2i(20, 80)))
	K.check("el patrón se ve en el trazo (≥ 2 colores)", nc >= 2, str(nc))
	await K.shot("patron_trazo")
	# SVG
	var dir := OS.get_cache_dir().path_join("vectopen_stroke_pattern")
	DirAccess.make_dir_recursive_absolute(dir)
	var sp := dir.path_join("t.svg")
	await api.export(sp, ab)
	var svg := FileAccess.get_file_as_string(sp)
	K.check("el SVG lleva el patrón en el trazo", svg.contains('stroke="url(#pt'), str(svg.length()))
	var im2 := Image.new()
	K.check("el SVG es válido", im2.load_svg_from_string(svg, 0.25) == OK)
	# guardar / abrir
	var path := OS.get_cache_dir().path_join("vectopen_stroke_pattern.vtp")
	var dr = root.get_node("DataRepository")
	var saved: String = dr.save_project(path)
	K.check("se guarda y se abre", saved != "" and dr.load_project(saved))
	await K.frames(10)
	var found := 0
	for a in K.canvas.get_node("ArtboardsContainer").get_children():
		if a.has_method("wake_now"):
			a.wake_now()
			for n in a.find_children("*", "", true, false):
				if P.has_stroke(n):
					found += 1
	K.check("al abrir siguen los 2 patrones de trazo", found == 2, str(found))
	DirAccess.remove_absolute(path)
	# panel: selector Relleno / Trazo
	var ab2: Node2D = await K.artboard(Vector2(800, 600), "Panel", Color.WHITE)
	await K.look_at(ab2, 0.8)
	var e = api.add_ellipse(Vector2(400, 300), Vector2(300, 200))
	api.set_props(e, {"stroke_width": 30.0})
	api.select([e])
	root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__patterns")
	await K.frames(15)
	var panel: Control = root.find_child("panel__patterns", true, false)
	panel.set_slot("stroke")
	await K.frames(3)
	var th: Button = panel.find_child("Pat_lib_dots", true, false)
	th.pressed.emit()
	await K.frames(5)
	K.check("panel en «Trazo»: la miniatura pone el patrón en el trazo", P.has_stroke(e) and not P.has_fill(e))
	await K.shot("panel_trazo")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z quita el patrón del trazo", not P.has_stroke(e))
	# coste: 300 figuras con patrón en el trazo
	for i in 300:
		var q = api.add_rect(Vector2(40 + (i % 20) * 36, 40 + int(i / 20) * 36), Vector2(28, 28))
		api.set_props(q, {"stroke_width": 6.0})
		load("res://script_gdscript/shapes/patterns.gd").apply(q, "lib:stripes", {}, "stroke")
	root.get_node("PerformanceManager").set_idle_render(false)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await K.frames(10)
	var ms: float = await K.frame_ms("trazos", 40)
	print("BENCH ms_300_trazos_con_patron=%.2f" % ms)
	K.check("300 trazos con patrón: < 16 ms por fotograma", ms < 16.0, "%.2f ms" % ms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
