# =============================================================================
# VÍDEO 0.3.2 (pieza de lanzamiento). Graba escenas a 60 fps en 4K dibujadas y
# manejadas dentro de la app. PART elige la escena; el puntero no se dibuja:
# su posición se apunta («CUR fotograma x y pulsado») y se pone en el montaje.
#   bash tools/promo/rec_032.sh 91 vinyl     → fotogramas JPG + marks.txt
#   python3 tools/promo/make_promo_032.py    → montaje
# =============================================================================
extends SceneTree

const W := Vector2(1920, 1080)
const BLEND := preload("res://script_gdscript/shapes/blend.gd")
var OB
var TPH
var K
var api
var ic
var S
var OUT := ""
var PART := ""
var rec := false
var n := 0
var pend: Array = []
var pos := Vector2(960, 540)
var held := 0
var shift := false

func _init() -> void:
	_run.call_deferred()

# ── grabación ───────────────────────────────────────────────────────────────
func tick(k := 1) -> void:
	for i in k:
		await process_frame
		if not rec:
			continue
		RenderingServer.force_draw(false)
		var im := root.get_texture().get_image()
		var f := "%s/f%05d.jpg" % [OUT, n]
		print("CUR %d %.2f %.2f %d" % [n, pos.x, pos.y, held])
		n += 1
		pend.append(WorkerThreadPool.add_task(func() -> void:
			im.convert(Image.FORMAT_RGB8)
			im.save_jpg(f, 0.93)))
		while pend.size() > 10:
			WorkerThreadPool.wait_for_task_completion(pend.pop_front())

func mark(m: String) -> void:
	print("MARK %s %d" % [m, n])

func still(m: String) -> void:
	await K.frames(20)
	RenderingServer.force_draw(false)
	await K.frames(3)
	RenderingServer.force_draw(false)
	root.get_texture().get_image().save_png("%s/%s.png" % [OUT, m])
	print("STILL ", m)

func over(k: int, fn: Callable, ease_it := true) -> void:
	for i in k:
		var t := float(i + 1) / k
		fn.call(eio(t) if ease_it else t)
		await tick()

func eio(t: float) -> float:
	return 4.0 * t * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0

# ── ratón ───────────────────────────────────────────────────────────────────
## Las posiciones van en px de la interfaz; el evento, en px de la ventana (×2).
func send(e: InputEvent) -> void:
	if e is InputEventMouse:
		var z := root.content_scale_factor
		e.position *= z
		e.global_position *= z
		if e is InputEventMouseMotion:
			e.relative *= z
			e.screen_relative *= z
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func move(p: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	m.relative = p - pos
	m.screen_relative = m.relative
	m.button_mask = held
	m.shift_pressed = shift
	pos = p
	if held == 0:
		Input.warp_mouse(p * root.content_scale_factor)
	send(m)
	await tick()

func btn(down: bool, which := MOUSE_BUTTON_LEFT) -> void:
	var b := InputEventMouseButton.new()
	b.position = pos
	b.global_position = pos
	b.button_index = which
	b.pressed = down
	held = (1 if which == MOUSE_BUTTON_LEFT else 2) if down else 0
	b.button_mask = held
	send(b)
	await tick()

func glide(to: Vector2, k: int) -> void:
	var a := pos
	var bend := (to - a).orthogonal().normalized() * minf(40.0, a.distance_to(to) * 0.08)
	for i in k:
		var t := eio(float(i + 1) / k)
		await move(a.lerp(to, t) + bend * sin(t * PI))

func click(which := MOUSE_BUTTON_LEFT) -> void:
	await btn(true, which)
	await tick(3)
	await btn(false, which)

func scr(g: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * g

# ── ayudas ──────────────────────────────────────────────────────────────────
## Página 1920×1080 que llena la pantalla; sin barras ni paneles si `clean`.
func page(name: String, bg: Color, clean := true, size := W) -> Node2D:
	var ab: Node2D = await K.artboard(size, name, bg)
	await K.look_at(ab, W.x / size.x * 1.012)   # los tiradores de la página, fuera de cuadro
	if clean:
		chrome(false)
	return ab

var _hidden: Array = []
func chrome(on: bool) -> void:
	if on:
		for c in _hidden:
			if is_instance_valid(c):
				c.visible = true
		_hidden.clear()
		return
	for c in root.find_children("*", "Control", true, false):
		var p: Node = c.get_parent()
		if p is Control or not c.visible or p is SubViewport or String(c.get_path()).contains("QuickAccess"):
			continue
		if K.canvas == c or c.is_ancestor_of(K.canvas):
			continue
		_hidden.append(c)
		print("OCULTA ", c.get_path(), " ", c.get_global_rect())
		c.visible = false

func disc(c: Vector2, d: float, col: Color, name: String, stroke := Color.TRANSPARENT, sw := 0.0) -> Node2D:
	var e = api.add_ellipse(c, Vector2(d, d), name)
	e.fill_color = col
	api.set_props(e, {"stroke_width": sw})
	if sw > 0.0:
		e.stroke_color = stroke
	return e

func on_curve(s: String, size: int, col: Color, c: Node2D, family: String, weight := 0, spacing := 0.0, params := {}) -> Node2D:
	var t: Node2D = await S.text(Vector2(10, 10), s, size, col, family, weight, spacing)
	var l = api.text_on_path(t, c, params)
	await K.frames(8)
	return l

## Gira la guía para que el centro del texto quede arriba.
func top(l: Node2D, c: Node2D) -> void:
	var ps: Array = OB.letter_polys(l)
	var ang := []
	for q in [ps[0], ps[-1]]:
		var m := Vector2.ZERO
		for v in q:
			m += v / q.size()
		ang.append((l.to_global(m) - c.global_position).angle())
	var span: float = fposmod(ang[1] - ang[0], TAU)
	c.rotation += wrapf(-PI / 2.0 - (ang[0] + span / 2.0), -PI, PI)
	OB.refresh_ref(l, false)
	await K.frames(8)

func handle(l: Node2D, key: String) -> Vector2:
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	return scr(TPH._handle_pos(TPH.layout(l)[key], key, z))

func _run() -> void:
	PART = OS.get_environment("PART")
	OUT = OS.get_environment("OUT")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	OB = load("res://script_gdscript/shapes/object_brush.gd")
	TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	root.get_node("LanguageManager").set_locale("en", false)
	if not await K.boot("modern" if PART in ["app", "app2"] else "smart"):
		quit(1)
		return
	api = K.api
	ic = K.ic
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode("light")
	S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
	root.get_node("UIScaleService").set_scale(2.0, false)
	var sc := root.get_node_or_null("SmartCursor")
	if sc:
		for q in [sc] + sc.find_children("*", "", true, false):
			if q is CanvasLayer or q is CanvasItem:
				q.visible = false
	await K.frames(20)
	print("VISTA ", root.size, " ", K.canvas.get_viewport().get_visible_rect().size, " ", root.content_scale_factor)
	await call("p_" + PART)
	for t in pend:
		WorkerThreadPool.wait_for_task_completion(t)
	print("RESULT: OK")
	quit(0)

# ── escenas ─────────────────────────────────────────────────────────────────
func param(l: Node2D, k: String, v) -> void:
	var d: Dictionary = l.get_meta("brush_obj")
	var q: Dictionary = (d["params"] as Dictionary).duplicate()
	q[k] = v
	l.set_meta("brush_obj", d.merged({"params": q}, true))
	OB.refresh_ref(l, false)
	l.queue_redraw()

## Una línea recta que se dobla; el texto va con ella.
func bend(cv: Curve2D, y: float, a: float, b: float) -> void:
	cv.set_point_out(0, Vector2(330, -a))
	cv.set_point_in(1, Vector2(-300, -b))
	cv.set_point_out(1, Vector2(300, b * 0.75))
	cv.set_point_in(2, Vector2(-330, a * 0.6))
	cv.set_point_position(0, Vector2(120, y))
	cv.set_point_position(1, Vector2(960, y))
	cv.set_point_position(2, Vector2(1840, y))

func three(y: float) -> Curve2D:
	var cv := Curve2D.new()
	for x in [80, 960, 1840]:
		cv.add_point(Vector2(x, y))
	bend(cv, y, 0.0, 0.0)
	return cv

func p_bend() -> void:
	await page("Bend", Color("#0b0a10"))
	var path: Node2D = api.add_curve(three(640), false, "Line")
	api.set_props(path, {"stroke_width": 4.0})
	path.stroke_color = Color("#ff5a36")
	var l := await on_curve("BEND THE RULES", 222, Color("#fbf6ea"), path, "Anton", 0, 20.0)
	param(l, "start_at", 0.05)
	api.select([])
	await K.frames(10)
	var cv: Curve2D = path.curve
	rec = true
	mark("flat")
	await tick(20)
	mark("bend")
	# golpe con rebote: sube, se pasa y se queda ondulando
	for i in 170:
		var t := i / 60.0
		var k := 1.0 - exp(-5.0 * t) * cos(9.0 * t)
		var w := sin(t * 2.2) * 0.35
		bend(cv, 640.0, 310.0 * k * (1.0 - w), 310.0 * k * (0.75 + w))
		OB.refresh_ref(l, false)
		await tick()
	mark("fin")

## Texto cinético: cinco pistas de una curva, cada una a su velocidad.
func p_tracks() -> void:
	await page("Tracks", Color("#ff5a36"))
	var ls: Array = []
	var cvs: Array = []
	var words := ["RUN THE CITY  /  RUN THE CITY  /  RUN THE CITY  /  ", "42 KM  —  LISBON  —  42 KM  —  LISBON  —  42 KM  —  ", "RUN THE NIGHT  /  RUN THE NIGHT  /  RUN THE NIGHT  /  "]
	for i in 6:
		var cv := Curve2D.new()
		for x in [-500, 420, 1380, 2420]:
			cv.add_point(Vector2(x, 0), Vector2(-330, 0), Vector2(330, 0))
		var p: Node2D = api.add_curve(cv, false, "Track")
		api.set_props(p, {"stroke_width": 0.0})
		cvs.append(p.curve)
		ls.append(await on_curve(words[i % 3], 178, Color("#fff3e2") if i % 2 == 0 else Color("#16110f"), p, "Anton", 0, 4.0))
	var pose := func(t: float) -> void:
		for i in 6:
			var cv: Curve2D = cvs[i]
			for j in 4:
				var s := sin(t * 1.6 + j * 2.1 + i * 0.22)
				cv.set_point_position(j, Vector2([-500, 420, 1380, 2420][j], 90.0 + i * 205.0 + s * 95.0))
			param(ls[i], "start_at", 0.005 + 0.05 * (0.5 + 0.5 * sin(t * 1.3 + i * 1.7)))
	pose.call(0.0)
	api.select([])
	await K.frames(10)
	rec = true
	for i in 190:
		pose.call(i / 60.0)
		await tick()
	mark("fin")

func vinyl_art() -> Array:
	var ab := await page("Vinyl", Color("#17122e"), PART != "app")
	await S.mesh_rect(Rect2(Vector2.ZERO, W), 4, 3, [Color("#1b1240"), Color("#4a2185"), Color("#0f2a5c"), Color("#7a2a80"), Color("#12123a")], 90.0, "Night mesh")
	var c := Vector2(960, 620)
	disc(c, 640, Color("#0d0a1c"), "Record", Color("#2d2352"), 3.0)
	for d in [590, 540, 490, 440, 390, 340]:
		disc(c, d, Color.TRANSPARENT, "Groove", Color(1, 1, 1, 0.10), 1.5)
	disc(c, 260, Color("#ff7a59"), "Label")
	disc(c, 30, Color("#17122e"), "Hole")
	var small := disc(c, 174, Color.TRANSPARENT, "Label guide")
	var l2 := await on_curve("SIDE A  ·  33 RPM  ·  STEREO  ·", 25, Color("#2a120b"), small, "Inter", 700, 1.0)
	var guide := disc(c, 700, Color.TRANSPARENT, "Guide")
	var l := await on_curve("MIDNIGHT VINYL", 154, Color("#ffd36b"), guide, "Anton", 0, 8.0)
	ic._write(l, "stroke_color", Color("#2a1d4f"))
	ic._write(l, "stroke_width", 7.0)
	await top(l, guide)
	return [ab, l, guide, small, l2]

func p_vinyl() -> void:
	var a := await vinyl_art()
	var l: Node2D = a[1]
	var guide: Node2D = a[2]
	K.canvas.switch_tool("move")
	api.select([l])
	await K.frames(10)
	var ce := scr(guide.global_position)
	var h := handle(l, "mid")
	await move(Vector2(1330, 700))
	await K.frames(4)
	rec = true
	mark("drag")
	await glide(h, 44)
	await tick(8)
	await btn(true)
	for i in 170:
		var t := eio(float(i + 1) / 170)
		await move(ce + (h - ce).rotated(t * TAU))
	await btn(false)
	await tick(20)
	rec = false
	api.select([])
	await move(Vector2(1910, 1070))
	await top(l, guide)
	var g: Node2D = BLEND.make_transform(l, {"steps": 1, "offset_x": 0.1, "offset_y": 0.1, "end_color": "#6a3cff"})
	await K.frames(8)
	rec = true
	mark("extrude")
	var small: Node2D = a[3]
	for i in 150:
		var t := i / 60.0
		var k := 1.0 - exp(-4.2 * t) * cos(5.5 * t)
		var m: Dictionary = g.get_meta(BLEND.META).duplicate()
		m["steps"] = clampi(int(56 * minf(k, 1.0)), 2, 56)
		m["offset_x"] = 26.0 * k * cos(t * 1.1)
		m["offset_y"] = 58.0 * k
		g.set_meta(BLEND.META, m)
		BLEND.rebuild(g)
		small.rotation += 0.022
		OB.refresh_ref(a[4], false)
		await tick()
	mark("fin")

func p_logo() -> void:
	await page("Logo", Color("#f7f1e4"))
	var a := disc(Vector2(790, 470), 520, Color("#ff7a59"), "Sun")
	var b := disc(Vector2(1070, 470), 520, Color("#1f5c50"), "Hill")
	K.canvas.switch_tool("move")
	api.select([a, b])
	await move(Vector2(1500, 930))
	await K.frames(10)
	# la tarjeta vive dentro de la interfaz oculta: se abre una vez para saber
	# dónde, y se deja visible solo su rama
	chrome(true)
	await glide(Vector2(1180, 400), 4)
	await click(MOUSE_BUTTON_RIGHT)
	await K.frames(10)
	var qc := root.find_child("QuickAccessCard", true, false) as Control
	print("RAMA ", qc.get_path())
	qc.close()
	var kid: Node = qc
	while String(kid.name) != "main":
		for o in kid.get_parent().get_children():
			if o != kid and (o is CanvasItem or o is CanvasLayer) and o != K.canvas and not o.is_ancestor_of(K.canvas):
				o.visible = false
		kid = kid.get_parent()
	for q in root.find_children("*", "CanvasLayer", true, false):
		if not q.is_ancestor_of(qc) and not q.is_ancestor_of(K.canvas) and not K.canvas.is_ancestor_of(q):
			q.visible = false
	api.select([a, b])
	await move(Vector2(1500, 930))
	await K.frames(10)
	rec = true
	mark("select")
	await tick(10)
	await glide(Vector2(1180, 400), 34)
	mark("card")
	await click(MOUSE_BUTTON_RIGHT)
	await tick(26)
	var card := root.find_child("QuickAccessCard", true, false) as Control
	print("CARD ", card.get_global_rect(), " ", card.visible)
	for id in ["A_boolean_union", "A_boolean_intersect", "A_boolean_subtract"]:
		var bt := card.find_child(id, true, false) as Control
		await glide(bt.get_global_rect().get_center(), 24)
		await tick(9)
	mark("op")
	await click()
	await tick(8)
	await glide(Vector2(1560, 900), 30)
	await tick(20)
	rec = false
	api.select([])
	await S.text(Vector2(985, 385), "HALFMOON", 122, Color("#23201a"), "Merriweather", 700, 8.0)
	await K.frames(6)
	await still("final")
	mark("fin")

func p_menu() -> void:
	await page("Menu", Color("#f7f1e4"))
	var ink := Color("#23201a")
	var rust := Color("#b4502c")
	await S.text(Vector2(112, 84), "WINTER TABLE", 24, rust, "Inter", 700, 6.0)
	await S.text(Vector2(108, 122), "Bread, smoke & citrus", 92, ink, "Merriweather", 700, -2.0)
	api.add_line(Vector2(112, 274), Vector2(1808, 274), 2.5, ink)
	var story: Node2D = api.add_text_box(Rect2(112, 322, 760, 640), "Every winter the kitchen slows down. The oven stays lit from dawn, the lemons arrive from the coast in paper bags, and the menu gets shorter because fewer things are worth serving.\nWe cook with what the week brings. Some dishes last three days, others one night.", 30, Color("#3a352c"), 1, 20.0, "Story")
	ic._write(story, "font_family", "Merriweather")
	for kv in [["line_spacing", 1.45], ["drop_cap_gap", 16.0], ["space_after", 22.0]]:
		ic._write(story, kv[0], kv[1])
	var m: Node2D = api.add_text_box(Rect2(1010, 322, 800, 700), "Smoked beetroot, labneh\t11\nLeek and hazelnut soup\t9\nCharred cabbage, anchovy\t13\nHand-cut noodles, fennel\t17\nSea bass in lemon leaves\t24\nSlow lamb, orange\t26\nBlack rice, winter squash\t18", 32, ink, 1, 20.0, "Prices")
	ic._write(m, "font_family", "Merriweather")
	ic._write(m, "space_after", 30.0)
	api.select([])
	await K.frames(10)
	await still("s0")
	for d in [2, 3, 4]:
		ic._write(story, "drop_cap", d)
		await still("cap%d" % d)
	for kv in [["left", "400:left:"], ["right", "790:right:"], ["dots", "790:right:."]]:
		ic._write(m, "tab_stops", kv[1])
		await still("tab_" + kv[0])

func p_layout() -> void:
	await page("Layout", Color("#dfe4ff"))
	var cols := ["#1b1b3a", "#5a4bff", "#ff5a36", "#ffc83d", "#0fa37f", "#ff8fb8", "#2f6bff", "#fff7ea", "#8b5cf6", "#13201d"]
	var items: Array = []
	for i in cols.size():
		items.append(await S.rrect(Vector2(520 + (i % 5) * 190, 385 + (i / 5) * 190), Vector2(174, 174), 40.0, Color(cols[i]), "Tile %d" % (i + 1)))
	var g: Node2D = api.make_layout(items, {"mode": "wrap", "gap": 16.0, "padding": 40.0, "wrap_width": 1130.0, "align": "start"})
	await K.frames(8)
	var AL = load("res://script_gdscript/shapes/auto_layout.gd")
	ic._write(g, "fill_color", Color.WHITE)
	print("LAYOUT ", AL.params(g), " ", AL.outer_box(g), " bg ", AL.background(g))
	K.canvas.switch_tool("move")
	api.select([g])
	await K.frames(10)
	var lh = K.canvas.current_tool._lyh
	lh.layout = g
	print("PTS ", lh.points())
	await still("a")
	var pts: Dictionary = lh.points()
	var key := "col_gap"
	var o: Rect2 = AL.outer_box(g)
	await move(scr(g.to_global(o.end)) + Vector2(200, 160))
	rec = true
	mark("gap")
	var h := scr(pts[key])
	await glide(h, 34)
	await btn(true)
	for i in 56:
		await move(h + Vector2(34.0 * sin(PI * eio(float(i + 1) / 56) * 0.5), 0))
	await btn(false)
	await tick(6)
	mark("size")
	o = AL.outer_box(g)
	h = scr(g.to_global(Vector2(o.end.x, o.get_center().y)))
	await glide(h, 30)
	await btn(true)
	for i in 80:
		await move(h + Vector2(-330.0 * eio(float(i + 1) / 80), 0))
	await tick(8)
	h = pos
	for i in 70:
		await move(h + Vector2(420.0 * eio(float(i + 1) / 70), 0))
	await btn(false)
	await tick(10)
	mark("fin")

func p_clones() -> void:
	var ab := await page("Clones", Color("#0f1030"))
	var pal := ["#ff5a36", "#ffd36b", "#7c5cff", "#35d0ba", "#ff8fb8"]
	var made: Array = []
	for i in 5:
		var s: Node2D = await S.text(Vector2(0, 0), "&", 92, Color(pal[i]), "Playfair Display", 900)
		var g: Node2D = BLEND.make_transform(s, {"steps": 22, "offset_x": 12.0, "offset_y": 16.0, "end_color": ["#7a1f3d", "#a34a00", "#1d1470", "#0b4a5c", "#7c1d6f"][i]})
		await K.frames(3)
		made.append(g)
	var all: Array = []
	for i in 510:
		var o: Node2D = made[i] if i < 5 else api.duplicate(made[(i * 7 + i / 30) % 5], Vector2.ZERO)
		all.append(o)
	await K.frames(20)
	var pose := func(t: float) -> void:
		for i in all.size():
			var x := i % 30
			var y := i / 30
			var d := Vector2(x - 14.5, y - 8.0).length()
			var w := sin(t * 3.4 - d * 0.5)
			all[i].position = Vector2(10 + x * 63.0, -10 + y * 63.0) + Vector2(0, w * 16.0)
			all[i].rotation = w * 0.22
			all[i].scale = Vector2.ONE * (0.62 + 0.14 * w)
	pose.call(0.0)
	api.select([])
	await K.frames(20)
	await still("a")
	rec = true
	for i in 130:
		pose.call(i / 60.0)
		await tick()
	mark("fin")

func p_stills() -> void:
	var ab := await page("Olive", Color("#e9dcc4"), true, Vector2(1200, 800))
	await S.packaging(ab)
	api.select([])
	await still("pack")
	ab = await page("Festival", Color("#1b1240"), true, Vector2(1000, 640))
	await S.type3d(ab)
	api.select([])
	await still("type")
	ab = await page("Map", Color("#0e1a1f"), true, Vector2(1400, 787))
	await S.svg("topo", Vector2(0, -150), "Topographic map")
	api.find("Topographic map").scale = Vector2(1.75, 1.75)
	await K.frames(8)
	await still("map")
	var abs_: Array = []
	for i in 3:
		abs_.append(await K.artboard(Vector2(390, 844), "Screen %d" % (i + 1), Color("#ffffff")))
	await S.mobile(abs_)
	api.select([])
	var cam: Camera2D = K.canvas.camera
	cam.zoom = Vector2(1.15, 1.15)
	cam.position = (abs_[1] as Node2D).global_position + Vector2(195, 422)
	await still("mobile")

func p_app() -> void:
	var a := await vinyl_art()
	root.get_node("UIScaleService").set_scale(2.0, false)
	BLEND.make_transform(a[1], {"steps": 56, "offset_x": 18.0, "offset_y": 58.0, "end_color": "#6a3cff"})
	await K.frames(10)
	await K.look_at(a[0], 0.56)
	K.canvas.switch_tool("move")
	api.select([])
	print("PAGE ", scr(a[0].global_position), " ", scr(a[0].global_position + W))
	await still("light")
	root.get_node("ThemeManager").set_mode("dark")
	await K.frames(40)
	await still("dark")
