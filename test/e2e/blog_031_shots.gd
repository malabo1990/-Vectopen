# =============================================================================
# CAPTURAS DEL BLOG 0.3.1, interfaz en INGLÉS y tema claro. Guarda PNG en
# user://blog_031/; luego se pasan a .webp para la web.
#   E2E_TIMEOUT=600 bash test/run_e2e.sh blog_031_shots
# =============================================================================
extends SceneTree

var K
var api
var OUT := "user://blog_031"

func _init() -> void:
	_run.call_deferred()
	create_timer(580.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func snap(name: String, rect: Rect2 = Rect2(), pad: float = 0.0) -> void:
	await K.frames(4)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if rect.size != Vector2.ZERO:
		var r := Rect2i(rect.grow(pad)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		img = img.get_region(r)
	img.save_png(OUT.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size(), " ", ProjectSettings.globalize_path(OUT))

func boot(mode: String) -> bool:
	root.get_node("LanguageManager").set_locale("en", false)
	var ok: bool = await K.boot(mode)
	api = K.api
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode("light")
	await K.frames(10)
	return ok

func right_click(sp: Vector2) -> void:
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(2)
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = sp
		b.global_position = sp
		b.button_index = MOUSE_BUTTON_RIGHT
		b.pressed = pressed
		b.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		Input.parse_input_event(b)
		Input.flush_buffered_events()
		await K.frames(2)
	await K.frames(6)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	var part := OS.get_environment("SHOT_PART")   # "a" = Modern (fusión), "b" = Smart (tarjeta y tableta)
	if not await boot("modern" if part == "a" else "smart"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(1000, 640), "Poster", Color("#f3efe6"))
	var o := ab.global_position
	var B = load("res://script_gdscript/shapes/blend.gd")
	var ic = root.get_node("InspectorCore")

	# 1) Fusión 3D de un texto con trazo, 70 pasos
	var t = api.add_text(o + Vector2(140, 170), "Vectopen 0.3.1", 96, Color("#ffd36b"))
	ic._write(t, "stroke_color", Color("#2b2f3a"))
	ic._write(t, "stroke_width", 6.0)
	await K.frames(6)
	var g = B.make_transform(t, {"steps": 70, "offset_x": 40.0, "offset_y": 60.0, "end_color": "#3366e6"})
	var star = api.add_star(o + Vector2(260, 500), 90, 5, 0.5)
	api.set_props(star, {"stroke_width": 0.0})
	star.fill_color = Color("#ff8a5b")
	api.select([])
	await K.look_at(ab)
	await create_timer(1.5).timeout
	var vp := Rect2(Vector2.ZERO, Vector2(root.size))
	var gr: Rect2 = K.canvas.get_current_tool()._global_rect(g)
	var txt_rect: Rect2 = K.canvas.get_viewport().get_canvas_transform() * gr.grow(40.0)
	if part == "a":
		await snap("031_blend3d_text", txt_rect.intersection(vp), 10.0)
		print("RESULT: OK")
		quit(0)
		return

	# 2) Acceso rápido: clic derecho en la estrella
	var star_c: Vector2 = K.canvas.get_current_tool()._global_rect(star).get_center()
	K.canvas.camera.global_position = star_c + Vector2(120, 80)
	await K.frames(6)
	var sc: Vector2 = K.canvas.get_viewport().get_canvas_transform() * star_c
	await right_click(sc)
	var card := root.find_child("QuickAccessCard", true, false) as Control
	print("CARD ", card != null and card.visible)
	if card:
		var r := card.get_global_rect().merge(Rect2(sc - Vector2(130, 130), Vector2(260, 260)))
		await snap("031_quick_access", r.intersection(vp), 20.0)
		card.close()
	await K.frames(4)

	# 3) Panel de tableta (Teclado y ratón ▸ Tableta)
	var panel = root.find_child("Panel_keyboard", true, false)
	print("PANEL ", panel != null)
	if panel:
		var anc: Node = panel
		while anc and anc is CanvasItem:
			(anc as CanvasItem).visible = true
			anc = anc.get_parent()
		root.get_node("LanguageManager").set_locale("es", false)   # el panel aún no está traducido
		await K.frames(4)
		panel.ensure_built()
		panel.show_tab("tablet")
		await create_timer(0.8).timeout
		await snap("031_tablet", (panel as Control).get_global_rect().intersection(vp), 8.0)
	print("RESULT: OK")
	quit(0)
