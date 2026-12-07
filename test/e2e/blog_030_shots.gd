# =============================================================================
# CAPTURAS DEL BLOG 0.3.0, con la interfaz en INGLÉS y tema claro. Guarda PNG
# en user://blog_030/; luego se pasan a .webp para la web.
#   E2E_TIMEOUT=600 bash test/run_e2e.sh blog_030_shots
# =============================================================================
extends SceneTree

var K
var api
var OUT := "user://blog_030"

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
	print("SHOT ", name, " ", img.get_size())

func boot(mode: String) -> bool:
	root.get_node("LanguageManager").set_locale("en", false)
	var ok: bool = await K.boot(mode)
	api = K.api
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode("light")
	await K.frames(10)
	return ok

func _layers() -> Node:
	for n in root.find_children("*", "", true, false):
		if n.has_method("_switch_left_tab") and (n as Control).is_visible_in_tree():
			return n
	return null

func poster(ab: Node2D) -> Node2D:
	var o := Vector2.ZERO
	api.set_active_artboard(ab)
	var bg = api.add_rect(o + Vector2(450, 300), Vector2(900, 600), 0.0)
	bg.name = "Background"
	api.set_props(bg, {"stroke_width": 0.0})
	bg.fill_color = Color("#f3efe6")
	var sun = api.add_ellipse(o + Vector2(640, 250), Vector2(170, 170))
	sun.name = "Sun"
	api.set_props(sun, {"stroke_width": 0.0})
	sun.fill_color = Color("#ff8a5b")
	var card = api.add_rect(o + Vector2(300, 330), Vector2(360, 260), 28.0)
	card.name = "Card"
	api.set_props(card, {"stroke_width": 4.0, "stroke_color": Color("#2b2f3a")})
	card.fill_color = Color("#3366e6")
	var st = api.add_star(o + Vector2(700, 470), 90, 5, 0.5)
	st.name = "Star"
	api.set_props(st, {"stroke_width": 0.0})
	st.fill_color = Color("#ffd36b")
	var t = api.add_text(o + Vector2(140, 90), "Vectopen 0.3", 64, Color("#2b2f3a"))
	t.name = "Title"
	return card

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	# ── 1. MODERN: inspector nuevo + Capas ───────────────────────────────────
	if not await boot("modern"):
		quit(1)
		return
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Poster", Color.WHITE)
	var card := await poster(ab)
	api.add_artboard(Vector2(900, 600), "Poster 2")
	api.add_artboard(Vector2(600, 900), "Flyer")
	api.set_active_artboard(ab)
	await K.look_at(ab, 0.7)
	api.select([card])
	await K.frames(15)
	await snap("01_modern")
	var di: Control = root.find_child("DockedInspector", true, false)
	if di:
		await snap("02_inspector", di.get_global_rect(), 0)
	# ── 2. Páginas y Recursos ────────────────────────────────────────────────
	var ls := _layers()
	if ls:
		for tab in ["capas", "paginas", "recursos"]:
			ls._switch_left_tab(tab)
			await K.frames(12)
			await snap("03_" + tab, (ls as Control).get_global_rect(), 0)
		ls._switch_left_tab("capas")
	# ── 3. Texto vertical ────────────────────────────────────────────────────
	var ab2: Node2D = await K.artboard(Vector2(900, 600), "Vertical text", Color.WHITE)
	await K.look_at(ab2, 0.8)
	var t = api.add_text(Vector2(560, 70), "縦書きの文字\n日本語の組版。", 54, Color("#2b2f3a"))
	api.select([t])
	await K.frames(4)
	root.get_node("InspectorCore").apply("text_orientation", "vertical")
	await K.frames(10)
	var h = api.add_text(Vector2(60, 70), "Vertical text\nfor CJK", 40, Color("#3366e6"))
	api.select([t])
	await K.frames(10)
	await snap("04_vertical_text")
	# ── 4. PRO ───────────────────────────────────────────────────────────────
	if not await boot("professional"):
		quit(1)
		return
	var ab3: Node2D = await K.artboard(Vector2(900, 600), "Poster", Color.WHITE)
	await K.look_at(ab3, 0.7)
	var c3 := await poster(ab3)
	api.select([c3])
	await K.frames(15)
	await snap("05_pro")
	# ── 5. SMART ─────────────────────────────────────────────────────────────
	if not await boot("smart"):
		quit(1)
		return
	var ab4: Node2D = await K.artboard(Vector2(900, 600), "Poster", Color.WHITE)
	await K.look_at(ab4, 0.7)
	var c4 := await poster(ab4)
	api.select([c4])
	await K.frames(15)
	await snap("06_smart")
	print("RESULT: OK")
	quit(0)
