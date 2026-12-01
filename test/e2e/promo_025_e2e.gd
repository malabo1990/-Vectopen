# =============================================================================
# VÍDEO PROMOCIONAL 0.2.5-beta. Vectopen se graba a sí mismo (Movie Maker)
# mientras este guion usa cada novedad, con la interfaz en PROMO_LANG (en/es):
#   masivo · patrones · efectos · pincel · imprimir · ajustes · modos
# Imprime «MARK <escena> <fotograma>» y «MARK <escena>_fin …» para el montaje
# (tools/promo/make_promo_025.py).
#   E2E_TIMEOUT=900 E2E_ENV="PROMO_LANG=en" \
#   E2E_ARGS="--write-movie $HOME/.cache/vectopen_tests/promo025_en/f.png --fixed-fps 30" \
#       test/run_e2e.sh promo_025_e2e
# PROMO_DEBUG=1: una captura por escena en user://promo025/ (sin grabar).
# =============================================================================
extends SceneTree

const Kit = preload("res://test/e2e/lib/campaign_kit.gd")
const INK := Color("#1f1d36")
const VIOLET := Color("#5a4bda")
const CORAL := Color("#ff6b6b")
const AMBER := Color("#ffb547")
const TEAL := Color("#20c5b5")
const BLUE := Color("#3366e6")
const PAPER := Color("#fbfaff")

var K
var canvas
var api
var ab: Node2D
var cam: Camera2D
var ic
var ge
var _cursor: Sprite2D
var _shot := 0
var LANG := "en"

func _init() -> void:
	_run.call_deferred()
	create_timer(880.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func T(en: String, es: String) -> String:
	return es if LANG == "es" else en

func frames(n: int = 1) -> void:
	for i in n:
		await process_frame

func mark(name: String) -> void:
	print("MARK %s %d" % [name, Engine.get_frames_drawn()])

func dbg(name: String) -> void:
	if OS.get_environment("PROMO_DEBUG") == "1":
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute("user://promo025")
		root.get_texture().get_image().save_png("user://promo025/%02d_%s.png" % [_shot, name])
		_shot += 1

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		var p := (ev as InputEventMouse).position
		Input.warp_mouse(p)
		if _cursor:
			_cursor.position = p
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func move(at: Vector2, held: bool, pressure := 1.0) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	mm.pressure = pressure
	if _cursor:
		mm.relative = at - _cursor.position
	_send(mm)
	await process_frame

func btn(at: Vector2, down: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = at
	mb.global_position = at
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = down
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(mb)
	await process_frame

func smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func glide(to: Vector2, n: int) -> void:
	var from: Vector2 = _cursor.position if _cursor else to
	for i in n:
		await move(from.lerp(to, smooth(float(i + 1) / n)), false)

## Lleva el cursor a un control y hace clic de verdad.
func click_ctl(c: Control, n := 22) -> void:
	var p := c.get_global_rect().get_center()
	await glide(p, n)
	await btn(p, true)
	await frames(2)
	await btn(p, false)
	await frames(4)

func clear_selection() -> void:
	root.get_node("SelectionManager").clear()

func quiet() -> void:
	var sv := root.get_node_or_null("SaveManager")
	if sv:
		sv.is_modified = false

func fill(n: Node, c: Color, stroke_w := 0.0, stroke_c := INK) -> void:
	api.set_props(n, {"fill_color": c, "stroke_width": stroke_w, "stroke_color": stroke_c})

## El tablero centrado en el hueco libre entre los paneles.
func fit_free(target: Node2D, margin := 0.86) -> void:
	var vp: Vector2 = canvas.get_viewport().get_visible_rect().size
	var x0 := 0.0
	var x1 := vp.x
	var y0 := 0.0
	var y1 := vp.y
	for n in ["Layout", "DockedInspector", "ModernTopBar", "ModernBottomToolbar", "ProStudio", "ProTopBar"]:
		var c := root.find_child(n, true, false) as Control
		if c == null or not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if r.size.y > vp.y * 0.5:
			if r.get_center().x < vp.x * 0.5:
				x0 = maxf(x0, r.end.x)
			else:
				x1 = minf(x1, r.position.x)
		elif r.size.x > vp.x * 0.3 and r.position.y < vp.y * 0.3:
			y0 = maxf(y0, r.end.y)
	cam = canvas.camera
	var avail := Vector2(x1 - x0, y1 - y0) * margin
	var z: float = minf(avail.x / target.artboard_size.x, avail.y / target.artboard_size.y)
	cam.zoom = Vector2(z, z)
	var c2: Vector2 = target.global_position + target.artboard_size / 2.0
	cam.position = c2 + (vp * 0.5 - Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)) / z

func scene_board(title: String, size := Vector2(1600, 900), bg := PAPER) -> void:
	ab = await K.artboard(size, title, bg)
	ab.visible = true
	for c in K.cont.get_children():
		if c.has_method("wake_now") and c != ab:
			c.visible = false
	await frames(2)
	fit_free(ab)
	await frames(3)

func set_fx(n: Node, key: String, val) -> void:
	var list: Array = ((n.get_meta("effects") if n.has_meta("effects") else n.get("effects")) as Array).duplicate(true)
	for fx in list:
		if fx is Dictionary and fx.has(key):
			fx[key] = val
			break
	api.set_prop(n, "effects", list)

func _run() -> void:
	LANG = OS.get_environment("PROMO_LANG") if OS.has_environment("PROMO_LANG") else "en"
	root.get_node("LanguageManager").set_locale(LANG, false)
	K = Kit.new(self, "user://promo025")
	if not await K.boot("modern"):
		quit(1)
		return
	root.get_node("LanguageManager").set_locale(LANG, false)
	canvas = K.canvas
	api = K.api
	ic = root.get_node("InspectorCore")
	ge = root.get_node("GlobalEvents")
	cam = canvas.camera
	var pm := root.get_node_or_null("PerformanceManager")
	if pm:
		pm.set_idle_render(false)
	var layer := CanvasLayer.new()
	layer.layer = 128
	root.add_child(layer)
	_cursor = Sprite2D.new()
	_cursor.texture = load("res://assets/cursor/cursor_default.png")
	_cursor.centered = false
	layer.add_child(_cursor)
	_cursor.position = Vector2(960, 540)

	await scene_bulk()
	await scene_patterns()
	await scene_effects()
	await scene_brush()
	await scene_print()
	await scene_settings()
	await scene_modes()
	quiet()
	print("RESULT: OK")
	quit(0)

# ── 1. 50 000 figuras: acercarse sin tirones ─────────────────────────────────
func scene_bulk() -> void:
	await scene_board("50,000", Vector2(6000, 6000), Color.WHITE)
	var B = load("res://test/e2e/bulk_benchmark_e2e.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var data: Array = []
	for i in 50000:
		data.append(B.make_item(rng, i, 15.0 + (i % 224) * 26.5, 15.0 + int(i / 224) * 26.5))
	load("res://scripts/canvas/canvas_serializer.gd").instantiate_elements(ab, data)
	clear_selection()
	fit_free(ab, 0.95)
	_cursor.visible = false
	await frames(30)
	var z0: Vector2 = cam.zoom
	var p0: Vector2 = cam.position
	var p1: Vector2 = ab.global_position + Vector2(2300, 2100)
	mark("masivo")
	await dbg("masivo")
	var n := 200
	for i in n:
		var e := smooth(float(i + 1) / n)
		cam.zoom = z0 * pow(9.0, e)
		cam.position = p0.lerp(p1, e)
		await process_frame
	for i in 70:
		cam.position += Vector2(4.0, 2.0)
		await process_frame
	await dbg("masivo_fin")
	mark("masivo_fin")
	_cursor.visible = true

# ── 2. Patrones: clic en las miniaturas del panel ────────────────────────────
func scene_patterns() -> void:
	await scene_board(T("Patterns", "Patrones"))
	var specs := [["rect", Vector2(330, 280)], ["ellipse", Vector2(800, 280)], ["star", Vector2(1270, 280)],
		["rect", Vector2(330, 650)], ["ellipse", Vector2(800, 650)], ["star", Vector2(1270, 650)]]
	var shapes: Array = []
	for sp in specs:
		var s
		match String(sp[0]):
			"rect": s = api.add_rect(sp[1], Vector2(340, 280), 30.0)
			"ellipse": s = api.add_ellipse(sp[1], Vector2(340, 280))
			_: s = api.add_star(sp[1], 160.0, 6, 0.55)
		fill(s, Color("#eef0f8"), 4.0, INK)
		shapes.append(s)
	clear_selection()
	ge.emit_safe("request_floating_panel", "panel__patterns")
	await frames(20)
	var panel: Control = root.find_child("panel__patterns", true, false)
	mark("patrones")
	await dbg("patrones")
	var ids := ["Pat_lib_stripes_diag", "Pat_lib_dots", "Pat_lib_hexagons", "Pat_lib_bricks", "Pat_lib_waves", "Pat_lib_stars"]
	for i in shapes.size():
		var sh: Node2D = shapes[i]
		var sp: Vector2 = canvas.get_viewport().get_canvas_transform() * sh.get_global_transform().origin
		await glide(sp, 16)
		await btn(sp, true)
		await frames(2)
		await btn(sp, false)
		await frames(4)
		var th: Control = panel.find_child(ids[i], true, false) if panel else null
		if th:
			await click_ctl(th, 18)
		else:
			api.set_pattern(sh, "lib:" + ids[i].trim_prefix("Pat_lib_"), {})
		await frames(8)
	clear_selection()
	await frames(30)
	await dbg("patrones_fin")
	mark("patrones_fin")
	ge.emit_safe("request_floating_panel", "panel__patterns")
	await frames(3)

# ── 3. Efectos de forma en vivo ──────────────────────────────────────────────
func scene_effects() -> void:
	await scene_board(T("Shape effects", "Efectos de forma"))
	var title = api.add_text(Vector2(330, 120), T("SHAPE EFFECTS", "EFECTOS DE FORMA"), 104, Color("#3b1d63"))
	api.add_path_effect(title, "Arc", {"bend": 0.0})
	var petal = api.add_ellipse(Vector2(380, 600), Vector2(130, 50))
	fill(petal, CORAL)
	api.add_path_effect(petal, "Radial Repeat", {"copies": 3, "radius": 130.0})
	var sq = api.add_rect(Vector2(800, 600), Vector2(280, 280), 0.0)
	fill(sq, TEAL)
	api.add_path_effect(sq, "Wave", {"amplitude": 0.0, "length": 70.0})
	var st = api.add_star(Vector2(1230, 600), 160.0, 5, 0.45)
	fill(st, BLUE)
	api.add_path_effect(st, "Twist", {"angle": 0.0})
	clear_selection()
	await frames(10)
	_cursor.visible = false
	mark("efectos")
	await dbg("efectos")
	var n := 150
	for i in n:
		var e := smooth(float(i + 1) / n)
		set_fx(title, "bend", lerpf(0.0, 38.0, e))
		set_fx(petal, "copies", int(lerpf(3.0, 10.0, e)))
		set_fx(sq, "amplitude", lerpf(0.0, 20.0, e))
		set_fx(st, "angle", lerpf(0.0, 75.0, e))
		await process_frame
	await frames(40)
	await dbg("efectos_fin")
	mark("efectos_fin")
	_cursor.visible = true

# ── 4. Pincel a relleno vectorial ────────────────────────────────────────────
func scene_brush() -> void:
	await scene_board(T("Brush", "Pincel"))
	var BT = load("res://script_gdscript/tools/brushtool.gd")
	BT.auto_fill = true
	canvas.switch_tool("brush")
	ge.emit_safe("request_tool_panel", "brush")
	await frames(10)
	for p in root.find_children("*", "", true, false):
		if p.get_script() and String(p.get_script().resource_path).ends_with("panel_brush.gd") and (p as Control).is_visible_in_tree():
			var bt = p._get_brush_tool()
			if bt:
				bt.brush_width = 22.0
				bt.brush_style = "pen"
			p._sync_from_tool()
	for cbx in root.find_children("AutoFill", "CheckBox", true, false):
		(cbx as CheckBox).set_pressed_no_signal(true)
	await frames(10)
	mark("pincel")
	await dbg("pincel")
	var xf: Transform2D = canvas.get_viewport().get_canvas_transform()
	for k in 3:
		var a: Vector2 = xf * ab.to_global(Vector2(260, 260 + k * 200))
		await glide(a, 14)
		await btn(a, true)
		for i in range(1, 46):
			var t := float(i) / 45.0
			var p := a + Vector2(t * 880.0 * xf.get_scale().x, sin(t * TAU * 1.5 + k) * 60.0 * xf.get_scale().y)
			await move(p, true, 0.35 + 0.65 * sin(t * PI))
		await btn(_cursor.position, false)
		await frames(12)
	await frames(30)
	BT.auto_fill = false
	canvas.switch_tool("move")
	await dbg("pincel_fin")
	mark("pincel_fin")

# ── 5. Imprimir con vista previa real ────────────────────────────────────────
func scene_print() -> void:
	await scene_board(T("Poster", "Cartel"), Vector2(1200, 1600), Color("#141a3a"))
	var bg = api.add_rect(Vector2(600, 800), Vector2(1200, 1600), 0.0)
	fill(bg, Color("#3b1d63"))
	var sun = api.add_ellipse(Vector2(600, 640), Vector2(700, 700))
	fill(sun, AMBER)
	api.set_pattern(sun, "lib:stripes", {"scale": 2.5, "opacity": 0.3})
	var t = api.add_text(Vector2(170, 1200), T("SUMMER", "VERANO"), 190, Color.WHITE)
	clear_selection()
	await frames(5)
	var pw: Window = api.print_dialog()
	await frames(25)
	mark("imprimir")
	await dbg("imprimir")
	await click_ctl(pw.ui_marks, 24)
	await frames(25)
	await glide(pw.ui_scale.get_global_rect().get_center(), 20)
	pw.ui_scale.select(2)
	pw.ui_scale.item_selected.emit(2)
	await frames(40)
	pw.ui_scale.select(0)
	pw.ui_scale.item_selected.emit(0)
	await frames(30)
	await glide(pw.ui_print.get_global_rect().get_center(), 20)
	await frames(25)
	await dbg("imprimir_fin")
	mark("imprimir_fin")
	pw.queue_free()
	await frames(3)

# ── 6. Configuración: categorías y buscador ──────────────────────────────────
func scene_settings() -> void:
	ge.emit_safe("request_tool_panel", "")
	ge.emit_safe("request_settings_dialog")
	await frames(20)
	var w: Control = root.find_child("MANAGER WINDWS_REGLA", true, false)
	w.user_moved = false
	ge.emit_safe("request_settings_dialog")
	await frames(3)
	ge.emit_safe("request_settings_dialog")
	await frames(15)
	mark("ajustes")
	await dbg("ajustes")
	for i in [1, 2, 3, 5]:
		await click_ctl(w._cat_buttons[i], 14)
		await frames(14)
	await click_ctl(w._search, 14)
	var q := "guide" if LANG == "en" else "guía"
	for i in q.length():
		w._search.text = q.substr(0, i + 1)
		w._on_search(w._search.text)
		await frames(7)
	await frames(40)
	await dbg("ajustes_fin")
	mark("ajustes_fin")
	w._search.text = ""
	w._on_search("")
	ge.emit_safe("request_settings_dialog")
	await frames(3)

# ── 7. Tres interfaces, el mismo documento ───────────────────────────────────
func scene_modes() -> void:
	ge.emit_safe("request_tool_panel", "")
	await scene_board(T("Poster", "Cartel"), Vector2(1600, 900), Color("#141a3a"))
	var bg = api.add_rect(Vector2(800, 450), Vector2(1600, 900), 0.0)
	api.set_props(bg, {"stroke_width": 0.0})
	var g := Gradient.new()
	g.colors = PackedColorArray([Color("#141a3a"), Color("#3b1d63"), Color("#c2456b")])
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	bg.fill_gradient = g
	bg.fill_gradient_type = 0
	bg.fill_gradient_angle = 90.0
	var sun = api.add_ellipse(Vector2(800, 400), Vector2(460, 460))
	fill(sun, Color("#ff7a59"))
	api.set_pattern(sun, "lib:stripes", {"scale": 2.0, "opacity": 0.3})
	var t = api.add_text(Vector2(330, 640), "SUMMER NIGHTS", 110, Color.WHITE)
	api.add_effect(t, "Drop Shadow", {"distance": 6.0})
	clear_selection()
	_cursor.visible = false
	await frames(10)
	mark("modos")
	await dbg("modos")
	var gui = root.get_node("GlobalUI")
	for m in ["smart", "professional", "modern"]:
		gui.set_ui_mode(m)
		await frames(20)
		canvas = get_first_node_in_group("_vectopen_canvas")
		fit_free(ab)
		await frames(45)
	await dbg("modos_fin")
	mark("modos_fin")
