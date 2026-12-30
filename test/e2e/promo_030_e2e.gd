# =============================================================================
# VÍDEO PROMOCIONAL INTERACTIVO 0.3.0. Vectopen se graba a sí mismo (Movie Maker)
# mientras este guion actúa como un diseñador gráfico usando cada novedad en vivo:
#   mannequin (IK) · shapes3d (primitivas + patrones + sombra silueta) ·
#   width_tool (ancho variable) · blend (OKLab + 3D) · vertical_text (CJK) ·
#   modes (Modern / Pro / Smart)
# Imprime «MARK <escena> <fotograma>» y «MARK <escena>_fin …» para el montaje
# (tools/promo/make_promo_030.py).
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

func btn(at: Vector2, down: bool, dbl := false) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = at
	mb.global_position = at
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = down
	mb.double_click = dbl
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(mb)
	await process_frame

func smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func glide(to: Vector2, n: int) -> void:
	var from: Vector2 = _cursor.position if _cursor else to
	for i in n:
		await move(from.lerp(to, smooth(float(i + 1) / n)), false)

func drag(from: Vector2, to: Vector2, n: int) -> void:
	await glide(from, 12)
	await btn(from, true)
	await frames(2)
	for i in n:
		await move(from.lerp(to, smooth(float(i + 1) / n)), true)
	await btn(to, false)
	await frames(4)

func click_ctl(c: Control, n := 18) -> void:
	var p := c.get_global_rect().get_center()
	await glide(p, n)
	await btn(p, true)
	await frames(2)
	await btn(p, false)
	await frames(4)

func world_to_screen(pt: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * pt

func local_to_screen(node: Node2D, pt: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * (node.get_global_transform() * pt)

func clear_selection() -> void:
	root.get_node("SelectionManager").clear()

func quiet() -> void:
	var sv := root.get_node_or_null("SaveManager")
	if sv:
		sv.is_modified = false

func fill(n: Node, c: Color, stroke_w := 0.0, stroke_c := INK) -> void:
	api.set_props(n, {"fill_color": c, "stroke_width": stroke_w, "stroke_color": stroke_c})

func fit_free(target: Node2D, margin := 0.86) -> void:
	var vp: Vector2 = canvas.get_viewport().get_visible_rect().size
	var x0 := 0.0
	var x1 := vp.x
	var y0 := 0.0
	var y1 := vp.y
	for n in ["Layout", "DockedInspector", "ModernTopBar", "ModernBottomToolbar", "ProStudio", "ProTopBar", "ProContextBar", "ProStatusBar"]:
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
		elif r.size.x > vp.x * 0.3 and r.position.y > vp.y * 0.7:
			y1 = minf(y1, r.position.y)
	cam = canvas.camera
	var avail := Vector2(x1 - x0, y1 - y0) * margin
	var z: float = minf(avail.x / target.artboard_size.x, avail.y / target.artboard_size.y)
	cam.zoom = Vector2(z, z)
	var c2: Vector2 = target.global_position + target.artboard_size / 2.0
	cam.position = c2 + (vp * 0.5 - Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)) / z

func scene_board(title: String, size := Vector2(1400, 860), bg := PAPER) -> void:
	ab = await K.artboard(size, title, bg)
	ab.visible = true
	for c in K.cont.get_children():
		if c.has_method("wake_now") and c != ab:
			c.visible = false
	await frames(2)
	fit_free(ab)
	await frames(3)

func _run() -> void:
	LANG = OS.get_environment("PROMO_LANG") if OS.has_environment("PROMO_LANG") else "en"
	root.get_node("LanguageManager").set_locale(LANG, false)
	K = Kit.new(self, "user://promo030")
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

	await scene_mannequin()
	await scene_shapes3d()
	await scene_width_tool()
	await scene_blend()
	await scene_vertical_text()
	await scene_modes()
	quiet()
	print("RESULT: OK")
	quit(0)

# ── 1. 3D Mannequin: live on-canvas IK posing ────────────────────────────────
func scene_mannequin() -> void:
	await scene_board("3D Mannequin", Vector2(1200, 820), Color("#f6f6fa"))
	var m = api.add_mannequin(Vector2(600, 410), "stand", 620.0)
	m.model_rotation = Vector3(0.0, 0.0, 0.0)
	fit_free(ab, 0.90)
	await frames(25)
	mark("mannequin")
	# Double-click mannequin to enter live 3D pose editing
	var center := local_to_screen(m, Vector2.ZERO)
	await glide(center, 18)
	await btn(center, true)
	await btn(center, false)
	await btn(center, true, true)
	await btn(center, false)
	await frames(15)
	var g = m.pose_gizmo() if m.has_method("pose_gizmo") else null
	if g:
		var P: Dictionary = g.joint_positions()
		# Drag right hand up into a dynamic waving / superhero pose (two-bone IK!)
		if P.has("wrist_r"):
			var w0: Vector2 = g.to_local2d(P["wrist_r"])
			await drag(local_to_screen(m, w0), local_to_screen(m, w0 + Vector2(-75, -210)), 34)
			await frames(14)
		# Drag left hand out & up
		P = g.joint_positions()
		if P.has("wrist_l"):
			var wl: Vector2 = g.to_local2d(P["wrist_l"])
			await drag(local_to_screen(m, wl), local_to_screen(m, wl + Vector2(95, -90)), 30)
			await frames(14)
		# Drag left ankle up into a dynamic pose
		P = g.joint_positions()
		if P.has("ankle_l"):
			var al: Vector2 = g.to_local2d(P["ankle_l"])
			await drag(local_to_screen(m, al), local_to_screen(m, al + Vector2(85, -135)), 30)
			await frames(16)
		# Click head to show X/Y/Z joint rings
		P = g.joint_positions()
		if P.has("head"):
			var hp: Vector2 = g.to_local2d(P["head"])
			await glide(local_to_screen(m, hp), 16)
			await btn(local_to_screen(m, hp), true)
			await btn(local_to_screen(m, hp), false)
			await frames(18)
	# Smooth 3D orbit so the client sees real 3D depth
	for i in 45:
		var e := smooth(float(i + 1) / 45.0)
		m.model_rotation = Vector3(8.0 * sin(e * PI), 38.0 * sin(e * PI), 0.0)
		await process_frame
	await frames(18)
	mark("mannequin_fin")
	clear_selection()
	await frames(4)

# ── 2. 3D for Graphic Design: primitives, patterns & silhouette shadows ──────
func scene_shapes3d() -> void:
	await scene_board("3D Design", Vector2(1400, 860), Color("#f8f7fc"))
	var bg_card = api.add_rect(Vector2(700, 430), Vector2(1260, 720), 36.0)
	fill(bg_card, Color("#ffffff"), 2.0, Color("#e4e3f0"))
	clear_selection()
	await frames(8)
	mark("shapes3d")
	# Drop in 3D shapes one by one like a designer building a hero visual
	var specs := [
		["torus", Vector2(360, 430), 270.0, CORAL],
		["sphere", Vector2(700, 390), 260.0, VIOLET],
		["cube", Vector2(1040, 440), 250.0, TEAL],
	]
	var objs: Array = []
	for sp in specs:
		var pos: Vector2 = sp[1]
		await glide(world_to_screen(ab.global_position + pos), 16)
		var o = api.add_primitive(String(sp[0]), pos, float(sp[2]), sp[3])
		o.model_rotation = Vector3(-18.0, 26.0, 0.0)
		objs.append(o)
		await frames(22)
	# Apply triplanar pattern to the center sphere
	var sp_mid = objs[1]
	await glide(local_to_screen(sp_mid, Vector2.ZERO), 18)
	api.select([sp_mid])
	await frames(10)
	api.set_pattern(sp_mid, "lib:stripes_diag", {"scale": 1.6, "opacity": 0.45})
	await frames(22)
	# Add silhouette Drop Shadow to all 3D shapes
	for o in objs:
		api.add_effect(o, "Drop Shadow", {"distance": 18.0, "blur": 14.0, "opacity": 0.35})
		await frames(12)
	# Smooth synchronized 3D orbit + light sweep
	clear_selection()
	for i in 60:
		var a := float(i + 1) / 60.0
		for j in objs.size():
			var o = objs[j]
			o.model_rotation = Vector3(-18.0 + 16.0 * sin(a * TAU), 26.0 + 55.0 * sin(a * PI), 0.0)
		await process_frame
	await frames(16)
	mark("shapes3d_fin")

# ── 3. Width Tool (Shift+W): sculpting variable stroke width live ────────────
func scene_width_tool() -> void:
	await scene_board("Width Tool", Vector2(1400, 860), Color("#ffffff"))
	# Draw an elegant S-curve vector path
	var pts := [
		Vector2(240, 560),
		Vector2(540, 260),
		Vector2(860, 600),
		Vector2(1160, 300),
	]
	var path = api.add_path(pts, false)
	api.set_props(path, {"fill_color": Color(0, 0, 0, 0), "stroke_color": VIOLET, "stroke_width": 10.0})
	# Make smooth handles on interior points
	if path is Path2D and path.curve and path.curve.point_count >= 4:
		path.curve.set_point_out(0, Vector2(120, -180))
		path.curve.set_point_in(1, Vector2(-140, 0))
		path.curve.set_point_out(1, Vector2(140, 0))
		path.curve.set_point_in(2, Vector2(-140, 0))
		path.curve.set_point_out(2, Vector2(140, 0))
		path.curve.set_point_in(3, Vector2(-120, 180))
		path.queue_redraw()
	api.select([path])
	await frames(10)
	canvas.switch_tool("width")
	await frames(12)
	mark("width_tool")
	# Sculpt 1st peak (thick calligraphic swell at crest)
	var p1 := world_to_screen(ab.global_position + Vector2(540, 260))
	await drag(p1, p1 + Vector2(0, -68), 34)
	await frames(14)
	# Sculpt 2nd swell at lower trough
	var p2 := world_to_screen(ab.global_position + Vector2(860, 600))
	await drag(p2, p2 + Vector2(0, 58), 32)
	await frames(14)
	# Taper the end cleanly
	var p3 := world_to_screen(ab.global_position + Vector2(1130, 320))
	await drag(p3, p3 + Vector2(0, 6), 24)
	await frames(28)
	mark("width_tool_fin")
	canvas.switch_tool("select")
	clear_selection()
	await frames(4)

# ── 4. Blend, rebuilt: OKLab color + curved path ─────────────────────────────
func scene_blend() -> void:
	await scene_board("OKLab Blend", Vector2(1400, 860), Color("#15122b"))
	var left_sh = api.add_rect(Vector2(280, 440), Vector2(210, 210), 28.0)
	fill(left_sh, CORAL, 0.0)
	var right_sh = api.add_star(Vector2(1120, 440), 130.0, 6, 0.52)
	fill(right_sh, TEAL, 0.0)
	await frames(14)
	mark("blend")
	await glide(world_to_screen(ab.global_position + Vector2(700, 440)), 18)
	var grp = api.make_blend(left_sh, right_sh, {"steps": 1})
	await frames(18)
	# Animate steps increasing smoothly (1 -> 11) + curve bending smoothly
	var Blend = load("res://script_gdscript/shapes/blend.gd")
	for steps in [3, 5, 7, 9, 11]:
		if is_instance_valid(grp) and grp.has_meta("blend_spec"):
			var sp: Dictionary = (grp.get_meta("blend_spec") as Dictionary).duplicate(true)
			sp["steps"] = steps
			grp.set_meta("blend_spec", sp)
			Blend.rebuild(grp)
		await frames(10)
	# Gently move the end star up/down to show live interactive OKLab blend
	for i in 44:
		var e := sin(float(i + 1) / 44.0 * TAU)
		right_sh.position = Vector2(1120, 440 + e * 135.0)
		right_sh.rotation_degrees = e * 45.0
		Blend.rebuild(grp)
		await process_frame
	await frames(22)
	mark("blend_fin")
	clear_selection()
	await frames(4)

# ── 5. Vertical CJK Text: Japanese editorial poster live ─────────────────────
func scene_vertical_text() -> void:
	await scene_board("Editorial Poster", Vector2(1400, 860), Color("#faf7f2"))
	# Warm red Japanese sun motif
	var sun = api.add_ellipse(Vector2(470, 430), Vector2(400, 400))
	fill(sun, Color("#e84855"), 0.0)
	var title_en = api.add_text(Vector2(160, 670), "TOKYO DESIGN", 64, INK)
	var sub_en = api.add_text(Vector2(162, 748), "Vectopen 0.3.0  ·  Vertical Typography", 24, Color("#625f7a"))
	var jp = api.add_text(Vector2(860, 140), "東京デザイン\n縦書き対応。", 68, INK)
	api.select([jp])
	await frames(18)
	mark("vertical_text")
	# Glide cursor near Japanese text, then switch orientation to Vertical live!
	await glide(world_to_screen(ab.global_position + Vector2(960, 260)), 22)
	await frames(16)
	ic.apply("text_orientation", "vertical")
	await frames(38)
	# Reposition neatly on the right column of the poster
	var p0: Vector2 = jp.position
	var p1 := Vector2(1030, 130)
	for i in 24:
		jp.position = p0.lerp(p1, smooth(float(i + 1) / 24.0))
		await process_frame
	clear_selection()
	await frames(42)
	mark("vertical_text_fin")

# ── 6. Three interfaces, one document (Modern · Pro · Smart) ─────────────────
func scene_modes() -> void:
	await scene_board("Vectopen 0.3", Vector2(1500, 860), Color("#15142b"))
	var bg = api.add_rect(Vector2(750, 430), Vector2(1500, 860), 0.0)
	api.set_props(bg, {"stroke_width": 0.0})
	var g := Gradient.new()
	g.colors = PackedColorArray([Color("#141a3a"), Color("#3b1d63"), Color("#c2456b")])
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	bg.fill_gradient = g
	bg.fill_gradient_type = 0
	bg.fill_gradient_angle = 90.0
	var orb = api.add_primitive("torus", Vector2(750, 340), 310.0, AMBER)
	orb.model_rotation = Vector3(-22.0, 28.0, 0.0)
	var t = api.add_text(Vector2(375, 580), "VECTOPEN 0.3", 104, Color.WHITE)
	api.add_effect(t, "Drop Shadow", {"distance": 8.0, "blur": 12.0})
	clear_selection()
	_cursor.visible = false
	await frames(12)
	mark("modos")
	var gui = root.get_node("GlobalUI")
	for m in ["modern", "professional", "smart"]:
		gui.set_ui_mode(m)
		await frames(18)
		canvas = get_first_node_in_group("_vectopen_canvas")
		fit_free(ab, 0.88)
		await frames(52)
	mark("modos_fin")
