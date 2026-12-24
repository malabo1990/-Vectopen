# =============================================================================
# CAPTURAS DEL BLOG 0.3.2 (interfaz en inglés). PNG en user://blog_032/.
# PART: "poster" (título en curva 3D) · "guides" (guías verde/rojo) ·
#       "menu" (párrafos) · "brushes" (barra de pinceles) ·
#       "quick" (tarjeta de Smart con dos objetos) · "container" (contenedor) ·
#       "recent" (barra de inicio: ejecutar DOS veces; la 1.ª guarda los trabajos)
#   sed 's/PART := "poster"/PART := "menu"/' … y bash invisible.sh <copia>
# =============================================================================
extends SceneTree

const PART := "poster"
var K
var api
var ic
var S
var OUT := "user://blog_032"

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func snap(name: String, rect: Rect2 = Rect2()) -> void:
	await create_timer(1.2).timeout
	await K.frames(6)
	RenderingServer.force_draw(false)   # en reposo la app no redibuja
	var img := root.get_texture().get_image()
	if rect.size != Vector2.ZERO:
		img = img.get_region(Rect2i(rect).intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	img.save_png(OUT.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func on_screen(ab: Node2D) -> Rect2:
	return K.canvas.get_viewport().get_canvas_transform() * Rect2(ab.global_position, ab.artboard_size)

func disc(c: Vector2, d: float, col: Color, name: String, stroke := Color.TRANSPARENT, sw := 0.0) -> Node2D:
	var e = api.add_ellipse(c, Vector2(d, d), name)
	e.fill_color = col
	api.set_props(e, {"stroke_width": sw})
	if sw > 0.0:
		e.stroke_color = stroke
	return e

func on_circle(s: String, size: int, col: Color, c: Node2D, family: String, weight := 0, spacing := 0.0) -> Node2D:
	var t: Node2D = await S.text(Vector2(10, 10), s, size, col, family, weight, spacing)
	var l = api.text_on_path(t, c)
	await K.frames(8)
	# gira la guía hasta que el centro del texto quede arriba
	var ps: Array = load("res://script_gdscript/shapes/object_brush.gd").letter_polys(l)
	var ang := []
	for q in [ps[0], ps[-1]]:
		var m := Vector2.ZERO
		for v in q:
			m += v / q.size()
		ang.append((l.to_global(m) - c.global_position).angle())
	var span: float = fposmod(ang[1] - ang[0], TAU)
	api.set_props(c, {"rotation": rad_to_deg(wrapf(-PI / 2.0 - (ang[0] + span / 2.0), -PI, PI))})
	await K.frames(8)
	print("GIRO ", c.rotation_degrees)
	return l

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	root.get_node("LanguageManager").set_locale("en", false)
	if not await K.boot("smart" if PART in ["brushes", "quick", "recent"] else "modern"):
		quit(1); return
	api = K.api
	ic = K.ic
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode("light")
	S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
	await K.frames(10)
	match PART:
		"poster": await poster()
		"guides": await guides()
		"menu": await menu()
		"brushes": await brushes()
		"quick": await quick()
		"container": await container()
		"recent": await recent()
	print("RESULT: OK")
	quit(0)

func poster() -> void:
	var ab: Node2D = await K.artboard(Vector2(1200, 760), "Poster", Color("#17122e"))
	await S.mesh_rect(Rect2(Vector2.ZERO, ab.artboard_size), 4, 3, [Color("#1b1240"), Color("#3b1d6e"), Color("#0f2a5c"), Color("#5a2470"), Color("#12123a")], 70.0, "Night mesh")
	var c := Vector2(600, 440)
	disc(c, 430, Color("#0d0a1c"), "Record", Color("#2d2352"), 2.0)
	for d in [390, 350, 310, 270, 230]:
		disc(c, d, Color.TRANSPARENT, "Groove", Color(1, 1, 1, 0.10), 1.2)
	disc(c, 180, Color("#ff7a59"), "Label")
	disc(c, 22, Color("#17122e"), "Hole")
	var guide := disc(c, 470, Color.TRANSPARENT, "Guide")
	var l := await on_circle("MIDNIGHT VINYL", 104, Color("#ffd36b"), guide, "Anton", 0, 6.0)
	ic._write(l, "stroke_color", Color("#2a1d4f"))
	ic._write(l, "stroke_width", 5.0)
	await K.frames(4)
	load("res://script_gdscript/shapes/blend.gd").make_transform(l, {"steps": 50, "offset_x": 14.0, "offset_y": 30.0, "end_color": "#6a3cff"})
	var small := disc(c, 118, Color.TRANSPARENT, "Label guide")
	await on_circle("SIDE A  ·  33 RPM  ·  STEREO  ·", 17, Color("#2a120b"), small, "Inter", 700, 1.0)
	api.select([])
	await K.look_at(ab)
	await snap("032_curve_3d", on_screen(ab))

func guides() -> void:
	var ab: Node2D = await K.artboard(Vector2(1000, 760), "Badge", Color("#efe6d6"))
	var c := Vector2(500, 380)
	disc(c, 620, Color("#2f3d24"), "Badge")
	disc(c, 584, Color.TRANSPARENT, "Line", Color("#e9dcc4"), 2.0)
	disc(c, 360, Color("#f3ead9"), "Center")
	await S.svg("olive", c - Vector2(110, 100), "Olive branch")
	var og: Node2D = api.find("Olive branch")
	if og:
		og.scale = Vector2(0.42, 0.42)
	var guide := disc(c, 400, Color.TRANSPARENT, "Guide")
	var l := await on_circle("COAST ROAST COFFEE", 58, Color("#f3e6cf"), guide, "Merriweather", 700, 3.0)
	await K.look_at(ab)
	K.canvas.switch_tool("move")
	api.select([l])
	await K.frames(10)
	await snap("032_guides")

func menu() -> void:
	var ab: Node2D = await K.artboard(Vector2(1180, 760), "Menu", Color("#f7f1e4"))
	var ink := Color("#23201a")
	var rust := Color("#b4502c")
	await S.text(Vector2(64, 50), "WINTER TABLE", 15, rust, "Inter", 700, 4.0)
	await S.text(Vector2(62, 78), "Bread, smoke & citrus", 52, ink, "Merriweather", 700, -1.0)
	api.add_line(Vector2(64, 168), Vector2(1116, 168), 1.5, ink)
	var story: Node2D = api.add_text_box(Rect2(64, 196, 480, 330), "Every winter the kitchen slows down. The oven stays lit from dawn, the lemons arrive from the coast in paper bags, and the menu gets shorter because fewer things are worth serving.\nWe cook with what the week brings. Some dishes last three days, others one night. Ask us what is new: the answer is usually still on the stove.", 17, Color("#3a352c"), 1, 20.0, "Story")
	ic._write(story, "font_family", "Merriweather")
	for kv in [["line_spacing", 1.45], ["drop_cap", 3], ["drop_cap_gap", 10.0], ["space_after", 14.0]]:
		ic._write(story, kv[0], kv[1])
	await S.text(Vector2(64, 556), "TONIGHT", 14, rust, "Inter", 700, 3.0)
	var li: Node2D = api.add_text_box(Rect2(64, 588, 480, 130), "Sourdough baked at five\nOysters from the morning boat\nOrange cake, still warm", 17, ink, 1, 20.0, "List")
	ic._write(li, "font_family", "Merriweather")
	for kv in [["list_type", "bullet"], ["space_after", 8.0]]:
		ic._write(li, kv[0], kv[1])
	await S.text(Vector2(636, 196), "THE MENU", 14, rust, "Inter", 700, 3.0)
	var m: Node2D = api.add_text_box(Rect2(636, 236, 480, 480), "Smoked beetroot, labneh\t11\nLeek and hazelnut soup\t9\nCharred cabbage, anchovy\t13\nHand-cut noodles, wild fennel\t17\nSea bass in lemon leaves\t24\nSlow lamb, preserved orange\t26\nBlack rice, winter squash\t18\nOrange cake, bay cream\t8", 19, ink, 1, 20.0, "Prices")
	ic._write(m, "font_family", "Merriweather")
	for kv in [["tab_stops", "470:right:."], ["space_after", 24.0]]:
		ic._write(m, kv[0], kv[1])
	api.select([])
	await K.look_at(ab)
	await K.frames(10)
	await snap("032_paragraphs", on_screen(ab))

func brushes() -> void:
	var ab: Node2D = await K.artboard(Vector2(1400, 800), "Map", Color("#0e1a1f"))
	await S.svg("topo", Vector2(0, -150), "Topographic map")
	var g: Node2D = api.find("Topographic map")
	if g:
		g.scale = Vector2(1.75, 1.75)
		var clip = api.add_rect(ab.artboard_size / 2.0, ab.artboard_size, 0.0, "Clip")
		api.make_mask(clip, [g])
	await K.look_at(ab)
	api.select([])
	K.canvas.switch_tool("brush")
	await K.frames(30)
	for n in root.find_children("*", "Control", true, false):
		var sc: Script = n.get_script()
		if sc and sc.resource_path.ends_with("brush_shelf.gd"):
			print("SHELF ", n.name, " ", n.is_visible_in_tree(), " ", n.get_global_rect())
	await snap("032_brushes")

func right_click(sp: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.warp_mouse(sp)
	Input.parse_input_event(m)
	await K.frames(3)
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
	await K.frames(10)

func quick() -> void:
	var ab: Node2D = await K.artboard(Vector2(1100, 700), "Logo", Color("#f7f1e4"))
	var a := disc(Vector2(300, 300), 270, Color("#ff7a59"), "Sun")
	var b := disc(Vector2(450, 300), 270, Color("#1f5c50"), "Hill")
	await S.text(Vector2(196, 480), "HALFMOON", 64, Color("#23201a"), "Merriweather", 700, 4.0)
	await S.text(Vector2(262, 570), "STUDIO FOR SLOW DESIGN", 16, Color("#b4502c"), "Inter", 700, 3.0)
	await K.look_at(ab)
	K.canvas.switch_tool("move")
	api.select([a, b])
	await K.frames(8)
	await right_click(K.canvas.get_viewport().get_canvas_transform() * (ab.global_position + Vector2(520, 300)))
	var card := root.find_child("QuickAccessCard", true, false) as Control
	print("SHELF card ", card != null and card.visible, " ", card.get_global_rect() if card else null)
	await snap("032_quick", on_screen(ab).merge(card.get_global_rect()).grow(12.0) if card else Rect2())

func container() -> void:
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Palette", Color("#fbf8f1"))
	await S.text(Vector2(70, 52), "WINTER PALETTE", 15, Color("#b4502c"), "Inter", 700, 4.0)
	await S.text(Vector2(68, 80), "Bread, smoke & citrus", 44, Color("#23201a"), "Merriweather", 700, -1.0)
	var items: Array = []
	var cols := ["#2f3d24", "#6f8a4c", "#c9d3b0", "#e9dcc4", "#ffb84d", "#ff7a59", "#b4502c", "#23201a"]
	for i in cols.size():
		items.append(await S.rrect(Vector2(160 + (i % 4) * 210, 270 + (i / 4) * 200), Vector2(180, 170), 22.0, Color(cols[i]), "Swatch %d" % (i + 1)))
	var g: Node2D = api.make_layout(items, {"mode": "grid", "columns": 4, "gap": 24.0})
	await K.frames(6)
	await K.look_at(ab)
	K.canvas.switch_tool("move")
	api.select([g])
	await K.frames(12)
	await snap("032_container")

func recent() -> void:
	var rf = root.get_node("RecentFilesManager")
	if not rf.get_files().is_empty():   # 2.ª vez: tal como abre la app
		await create_timer(6.0).timeout
		var bar := root.find_child("RecentShelf", true, false) as Control
		print("SHELF recent ", bar != null and bar.visible, " ", bar.get_global_rect() if bar else null)
		await snap("032_recent")
		return
	var dir := ProjectSettings.globalize_path("user://trabajos")
	DirAccess.make_dir_recursive_absolute(dir)
	var works := {"Olive oil label": func() -> void: await S.packaging(await K.artboard(Vector2(1200, 800), "Label")),
		"Mountain map": func() -> void: await S.spread_left(await K.artboard(Vector2(800, 1100), "Map")),
		"Halfmoon logo": quick, "Winter palette": container, "Winter menu": menu, "Coast Roast badge": guides,
		"Type festival": func() -> void: await S.type3d(await K.artboard(Vector2(1000, 640), "Festival")),
		"Midnight Vinyl": poster}
	for n in works:
		# el primer trabajo usa la página que ya hay
		var antes: Array = K.cont.get_children().filter(func(a): return a.is_in_group("artboards")) if n != works.keys()[0] else []
		await works[n].call()
		for a in antes:
			K.cont.remove_child(a)
			a.free()
		api.select([])
		await K.frames(6)
		var f := dir.path_join(n + ".vtc")
		print("GUARDA ", n, " ", K.CS.write_vtc(f, K.cont))
		rf.add_file(f)
