# =============================================================================
# CAPTURAS DE LA WEB 0.3.1: trabajos reales dentro de la app (no figuras
# sueltas). Las ilustraciones salen de tools/showcase/make_svgs.py (Bézier +
# degradados); aquí se importan, se compone la tipografía, el texto 3D y se
# fotografía la interfaz completa. Interfaz en inglés.
#   SHOT_PART=hero|nodes|type3d|quick|dark
#   E2E_ENV="SHOT_PART=hero" E2E_TIMEOUT=300 bash test/run_e2e.sh web_showcase_shots
# PNG en user://web_showcase/
# =============================================================================
extends SceneTree

var K
var api
var ic
var OUT := "user://web_showcase"
var S

func _init() -> void:
	_run.call_deferred()
	create_timer(280.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func snap(name: String, rect: Rect2 = Rect2()) -> void:
	await K.frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if rect.size != Vector2.ZERO:
		var r := Rect2i(rect).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		img = img.get_region(r)
	img.save_png(OUT.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size(), " ", ProjectSettings.globalize_path(OUT))

func boot(mode: String, theme: String) -> bool:
	root.get_node("LanguageManager").set_locale("en", false)
	var ok: bool = await K.boot(mode)
	api = K.api
	ic = K.ic
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode(theme)
	await K.frames(10)
	return ok

func to_screen(p: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * p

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
	await K.frames(8)

# ── escenas ─────────────────────────────────────────────────────────────────
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	var part := OS.get_environment("SHOT_PART")
	var mode: String = {"hero": "professional", "nodes": "modern", "type3d": "modern", "quick": "smart", "mobile": "modern"}.get(part, "modern")
	if not await boot(mode, "dark" if part == "nodes" else "light"):
		quit(1); return
	S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
	match part:
		"hero":
			var a1: Node2D = await K.artboard(Vector2(800, 1100), "Spread · map", Color("#0e1a1f"))
			await S.spread_left(a1)
			var a2: Node2D = api.add_artboard(Vector2(800, 1100), "Spread · story")
			a2.global_position = a1.global_position + Vector2(800, 0)
			var head: Node2D = await S.spread_right(a2)
			var cam: Camera2D = K.canvas.camera
			cam.zoom = Vector2(0.6, 0.6)
			cam.position = a1.global_position + Vector2(800, 560)
			api.select([head])
			await create_timer(1.5).timeout
			await snap("web_hero_pro")
		"quick":
			var ab: Node2D = await K.artboard(Vector2(1200, 800), "Olea label", Color("#e9dcc4"))
			var badge: Node2D = await S.packaging(ab)
			await K.look_at(ab)
			api.select([])
			await K.frames(6)
			# clic derecho en el BORDE del sello: la tarjeta muestra el trazo
			var sp := to_screen(ab.global_position + Vector2(600, 150))
			await right_click(sp)
			var card := root.find_child("QuickAccessCard", true, false) as Control
			print("CARD ", card != null and card.visible)
			await snap("web_quick")
		"mobile":
			var a1: Node2D = await K.artboard(Vector2(390, 844), "Phone · Welcome", Color("#0e1a1f"))
			var a2: Node2D = api.add_artboard(Vector2(390, 844), "Phone · Trail")
			a2.global_position = a1.global_position + Vector2(470, 0)
			var a3: Node2D = api.add_artboard(Vector2(390, 844), "Phone · Navigate")
			a3.global_position = a1.global_position + Vector2(940, 0)
			var btn: Node2D = await S.mobile([a1, a2, a3])
			var cam: Camera2D = K.canvas.camera
			cam.zoom = Vector2(0.78, 0.78)
			cam.position = a1.global_position + Vector2(665, 430)
			api.set_active_artboard(a2)
			api.select([btn])
			await create_timer(1.5).timeout
			await snap("web_mobile")
		"type3d":
			var ab: Node2D = await K.artboard(Vector2(1000, 640), "Festival title", Color("#1b1240"))
			var g: Node2D = await S.type3d(ab)
			await K.look_at(ab)
			api.select([g])
			await create_timer(1.5).timeout
			await snap("web_type3d")
		"nodes":
			var ab: Node2D = await K.artboard(Vector2(800, 1100), "Spread · map", Color("#0e1a1f"))
			await S.spread_left(ab)
			var cam: Camera2D = K.canvas.camera
			cam.zoom = Vector2(1.5, 1.5)
			cam.position = ab.global_position + Vector2(420, 560)
			var route: Node2D = null
			var mapg: Node = api.find("Topographic map")
			if mapg == null:
				for c in ab.get_children():
					if String(c.name).begins_with("Topographic"):
						mapg = c
			if mapg and mapg.get_child_count() >= 4:
				route = mapg.get_child(mapg.get_child_count() - 4)
			print("ROUTE ", route)
			if route:
				api.select([route])
			K.canvas.switch_tool("node")
			await K.frames(4)
			if route:
				api.select([route])
			await create_timer(1.0).timeout
			await snap("web_nodes")
	print("RESULT: OK")
	quit(0)

func _nth_shape(ab: Node, i: int) -> Node2D:
	var list: Array = []
	for n in ab.find_children("*", "", true, false):
		if n is Node2D and n.has_meta("shape_type"):
			list.append(n)
	print("SHAPES ", list.size())
	return list[i] if i < list.size() else null
