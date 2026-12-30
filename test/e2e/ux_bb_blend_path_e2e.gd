# =============================================================================
# E2E VISUAL + RATÓN REAL:
#   1. BoundingBox hit-test real: clicar en el área vacía del BB selecciona el
#      elemento que está DETRÁS (donut, estrella cóncava y multiselección)
#   2. Fusión (Blend) UX directa en lienzo A TRAVÉS del BB (+ pasos, curva
#      ámbar y arrastre directo del extremo B) + panel Fusión mejorado
#   3. Texto en trazado (Path) DESBLOQUEADO: arrastrar tirador cian a través
#      del BB + adaptación automática a deformación paramétrica (ondas / PathFx)
#   4. Texto en forma (Polígono / Estrella) con adaptación viva al deformar
#      parámetros (lados, esquinas, envolvente)
# =============================================================================
extends SceneTree

const _Blend = preload("res://script_gdscript/shapes/blend.gd")
const _BlendH = preload("res://script_gdscript/tools/move/blend_handles.gd")
const _TOP = preload("res://script_gdscript/text/text_on_path.gd")
const _TIS = preload("res://script_gdscript/text/text_in_shape.gd")
const _PTH = preload("res://script_gdscript/tools/move/path_text_handles.gd")
const _Env = preload("res://script_gdscript/shapes/envelope_warp.gd")

var K
var api
var canvas
var sm
var ab: Node2D
var OUT := "user://ux_bb_blend_path"
var issues: Array[String] = []

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(cond: bool, msg: String) -> void:
	if not cond:
		issues.append(msg)
		print("AUDIT_FAIL: ", msg)
	else:
		print("AUDIT_OK: ", msg)

func _scr(gp: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * gp

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _click_world(gp: Vector2) -> void:
	var sp := _scr(gp)
	var mm := InputEventMouseMotion.new()
	mm.position = sp; mm.global_position = sp
	_send(mm); await K.frames(2)
	var dn := InputEventMouseButton.new()
	dn.button_index = MOUSE_BUTTON_LEFT; dn.pressed = true; dn.button_mask = MOUSE_BUTTON_MASK_LEFT
	dn.position = sp; dn.global_position = sp
	_send(dn); await K.frames(2)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; up.button_mask = 0
	up.position = sp; up.global_position = sp
	_send(up); await K.frames(4)

func _drag_world(a_g: Vector2, b_g: Vector2, steps: int = 10) -> void:
	var a := _scr(a_g)
	var b := _scr(b_g)
	var mm := InputEventMouseMotion.new()
	mm.position = a; mm.global_position = a
	_send(mm); await K.frames(2)
	var dn := InputEventMouseButton.new()
	dn.button_index = MOUSE_BUTTON_LEFT; dn.pressed = true; dn.button_mask = MOUSE_BUTTON_MASK_LEFT
	dn.position = a; dn.global_position = a
	_send(dn); await K.frames(2)
	var prev := a
	for i in range(1, steps + 1):
		var cur := a.lerp(b, float(i) / float(steps))
		var mv := InputEventMouseMotion.new()
		mv.position = cur; mv.global_position = cur; mv.relative = cur - prev
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		_send(mv); await K.frames(1)
		prev = cur
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; up.button_mask = 0
	up.position = b; up.global_position = b
	_send(up); await K.frames(4)

func snap(fname: String) -> void:
	await K.frames(8)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var p := ProjectSettings.globalize_path(OUT.path_join(fname + ".png"))
	img.save_png(p)
	print("SHOT: ", p, " ", img.get_size())

func _clear_ab() -> void:
	for c in ab.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			c.queue_free()

func _run() -> void:
	Input.use_accumulated_input = false
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	if not await K.boot("modern"):
		print("RESULT: FAIL boot modern")
		quit(1)
		return
	api = K.api
	canvas = K.canvas
	sm = K.sm
	ab = canvas.get_node("manager_script").get_active_artboard()
	canvas.camera.zoom = Vector2.ONE
	# el dibujo, a la izquierda: el panel de la fusión tapaba su extremo B
	canvas.camera.position = ab.to_global(ab.artboard_size * 0.5) + Vector2(200, 0)
	canvas.switch_tool("move")
	await K.frames(10)

	var c: Vector2 = ab.artboard_size * 0.5

	# =========================================================================
	# 1. BOUNDING BOX REAL HIT-TEST: SELECCIONAR ELEMENTO DETRÁS DEL BB
	# =========================================================================
	print("=== 1. BB REAL HIT-TEST & SELECT OBJECT BEHIND ===")
	_clear_ab()
	await K.frames(4)
	# Elemento DETRÁS (en el centro hueco del anillo)
	var behind := VectorCircle.new()
	behind.name = "BehindCircle"
	behind.size = Vector2(56, 56)
	behind.fill_color = Color(0.95, 0.35, 0.25)
	behind.stroke_width = 2.0
	behind.position = c
	ab.add_child(behind)

	# Elemento DELANTE: Donut (anillo hueco) cuyo BB cubre completamente a `behind`
	var donut := VectorCircle.new()
	donut.name = "FrontDonut"
	donut.shape_mode = "donut"
	donut.inner_radius_ratio = 0.58
	donut.size = Vector2(220, 220)
	donut.fill_color = Color(0.20, 0.52, 0.90)
	donut.stroke_width = 3.0
	donut.position = c
	ab.add_child(donut)
	await K.frames(6)

	# Seleccionar el Donut → su BB queda encima tapando visualmente el centro
	sm.select(donut)
	await K.frames(6)
	_check(sm.get_selected() == [donut], "BB Test: Donut seleccionado inicialmente")

	# Clic REAL con ratón en el centro hueco (donde está `behind`, dentro del BB de `donut`)
	await _click_world(ab.to_global(c))
	_check(sm.get_selected() == [behind],
		"BB Test: clic en hueco interior del BB seleccionó el elemento DETRÁS (%s)" % str(sm.get_selected()))

	# Caso 2: Multiselección con hueco en medio y objeto detrás en el medio
	var left_r := VectorRectangle.new()
	left_r.name = "LeftRect"; left_r.size = Vector2(60, 60); left_r.fill_color = Color(0.25, 0.70, 0.45)
	left_r.position = c + Vector2(-240, 150); ab.add_child(left_r)
	var mid_behind := VectorRectangle.new()
	mid_behind.name = "MidBehind"; mid_behind.size = Vector2(60, 60); mid_behind.fill_color = Color(0.95, 0.72, 0.15)
	mid_behind.position = c + Vector2(0, 150); ab.add_child(mid_behind)
	var right_r := VectorRectangle.new()
	right_r.name = "RightRect"; right_r.size = Vector2(60, 60); right_r.fill_color = Color(0.25, 0.70, 0.45)
	right_r.position = c + Vector2(240, 150); ab.add_child(right_r)
	await K.frames(4)
	api.select([left_r, right_r])
	await K.frames(6)
	await _click_world(ab.to_global(c + Vector2(0, 150)))
	_check(sm.get_selected() == [mid_behind],
		"BB Test: clic en espacio vacío de multiselección seleccionó objeto intermedio DETRÁS (%s)" % str(sm.get_selected()))
	await snap("01_bb_select_behind")

	# =========================================================================
	# 2. FUSIÓN (BLEND) UX DIRECTA A TRAVÉS DEL BB (RATÓN REAL)
	# =========================================================================
	print("=== 2. BLEND DIRECT ON-CANVAS UX THROUGH BB ===")
	_clear_ab()
	await K.frames(4)
	var ba := VectorCircle.new()
	ba.name = "BlendA"; ba.size = Vector2(74, 74); ba.fill_color = Color(0.95, 0.30, 0.45); ba.stroke_width = 2.0
	ba.position = c + Vector2(-170, 0); ab.add_child(ba)
	var bb := VectorStar.new()
	bb.name = "BlendB"; bb.size = Vector2(82, 82); bb.points_count = 5; bb.fill_color = Color(0.18, 0.65, 0.95); bb.stroke_width = 2.0
	bb.position = c + Vector2(170, 0); ab.add_child(bb)
	await K.frames(4)
	var blend_g: Node2D = api.make_blend(ba, bb)
	_check(blend_g != null and _Blend.is_blend(blend_g), "Blend 2-objetos creado")
	api.select([blend_g])
	await K.frames(8)

	var zoom_now: float = canvas.get_viewport().get_canvas_transform().get_scale().x
	var lay0: Dictionary = _BlendH.layout(blend_g, zoom_now)
	var steps0: int = int(_Blend.params(blend_g).get("steps", 5))
	# Clic REAL en botón '+' de la píldora sobre el lienzo (dentro del BB!)
	await _click_world(lay0["inc_pt"] as Vector2)
	var steps1: int = int(_Blend.params(blend_g).get("steps", 5))
	_check(steps1 == steps0 + 1, "Blend UX directa: clic real en '+' subió pasos (%d -> %d) a través del BB" % [steps0, steps1])

	# Arrastre REAL en el diamante ámbar de curvatura (dentro del BB!)
	var lay1: Dictionary = _BlendH.layout(blend_g, zoom_now)
	var bpt: Vector2 = lay1["bend_pt"]
	await _drag_world(bpt, bpt + Vector2(0, -85.0))
	var bend_after: float = float(_Blend.params(blend_g).get("bend", 0.0))
	_check(absf(bend_after) >= 20.0, "Blend UX directa: arrastre real en diamante ámbar curvó la espina (bend=%.1f%%)" % bend_after)

	# Arrastre REAL en el extremo B (mueve el objeto B en vivo sin expandir!)
	var lay2: Dictionary = _BlendH.layout(blend_g, zoom_now)
	var b_end0: Vector2 = bb.position
	await _drag_world(lay2["b"] as Vector2, (lay2["b"] as Vector2) + Vector2(30, 50))
	_check(bb.position.distance_to(b_end0) > 25.0,
		"Blend UX directa: arrastre real del tirador extremo B movió el destino en vivo (delta=%.1f px)" % bb.position.distance_to(b_end0))
	await snap("02_blend_direct_ux")

	# =========================================================================
	# 3. TEXTO EN TRAZADO (PATH) DESBLOQUEADO + POLÍGONOS DEFORMADOS PARAMÉTRICOS
	# =========================================================================
	print("=== 3. UNBLOCKED TEXT-ON-PATH + PARAMETRIC DEFORMED POLYGONS ===")
	_clear_ab()
	await K.frames(4)
	# Curva Bézier con texto en trazado
	var vp := VectorPath.new()
	vp.name = "CurvePath"; vp.closed = false; vp.stroke_width = 2.5; vp.stroke_color = Color(0.30, 0.36, 0.48)
	vp.position = c + Vector2(0, -140)
	var cv := Curve2D.new()
	cv.add_point(Vector2(-180, 40), Vector2.ZERO, Vector2(90, -110))
	cv.add_point(Vector2(0, -55), Vector2(-70, 0), Vector2(70, 0))
	cv.add_point(Vector2(180, 40), Vector2(-90, -110), Vector2.ZERO)
	vp.curve = cv
	ab.add_child(vp)
	_TOP.attach(vp, "VECTOPEN TEXTO EN TRAZADO VIVO", {"font_size": 20, "start_offset": 0.02, "color": "#0f172a"})
	await K.frames(6)
	api.select([vp])
	await K.frames(6)

	# Arrastre REAL del tirador cian de Texto en Trazado A TRAVÉS del BB!
	var ph0: Dictionary = _PTH._handle_world(vp)
	_check(not ph0.is_empty(), "PathText: tirador cian visible")
	if not ph0.is_empty():
		var start_p: Vector2 = ph0["stem_top"]
		var dest_p: Vector2 = vp.get_global_transform() * Vector2(0, -55)
		await _drag_world(start_p, dest_p)
		var off_now: float = float(_TOP.params(vp).get("start_offset", 0.0))
		_check(off_now > 0.25, "PathText DESBLOQUEADO: arrastre real del tirador cian a través del BB movió start_offset=%.2f" % off_now)

	# Círculo paramétrico con ondas + Texto en trazado (auto-sincronización al deformar!)
	var wavy := VectorCircle.new()
	wavy.name = "WavyCircle"; wavy.size = Vector2(180, 180); wavy.fill_color = Color(0.93, 0.96, 1.0); wavy.stroke_width = 2.5
	wavy.position = c + Vector2(-170, 110)
	ab.add_child(wavy)
	_TOP.attach(wavy, "CIRCULO ONDULADO PARAMETRICO · VECTOPEN · ", {"font_size": 14, "color": "#1d4ed8"})
	await K.frames(6)
	var r_top := wavy.get_node_or_null(_TOP.RENDER_NAME)
	var g_before: Array = (r_top.get("_glyphs") as Array).duplicate(true) if r_top != null else []
	wavy.wave_freq = 7
	wavy.wave_amp = 16.0
	wavy.queue_redraw()
	await K.frames(8)
	var g_after: Array = (r_top.get("_glyphs") as Array).duplicate(true) if r_top != null else []
	var max_shift := 0.0
	for gi in mini(g_before.size(), g_after.size()):
		max_shift = maxf(max_shift, (g_before[gi]["pos"] as Vector2).distance_to(g_after[gi]["pos"] as Vector2))
	_check(max_shift > 5.0, "Texto en Path se re-adapta automáticamente al deformar parámetros (ondas) de la forma (max_shift=%.1f px)" % max_shift)

	# Polígono paramétrico con Texto en Forma + deformación viva (lados + Envolvente!)
	var poly := VectorPolygon.new()
	poly.name = "DeformedPoly"; poly.sides = 6; poly.radius = 105.0; poly.is_regular = true
	poly.fill_color = Color(0.99, 0.96, 0.88); poly.stroke_color = Color(0.78, 0.48, 0.12); poly.stroke_width = 3.0
	poly.position = c + Vector2(170, 110)
	ab.add_child(poly)
	_TIS.attach(poly, "Vectopen adapta este texto automaticamente dentro de cualquier poligono deformado parametricamente o con envolvente viva.", {"font_size": 13, "padding": 12.0, "align": "center", "color": "#78350f"})
	await K.frames(6)
	var r_tis := poly.get_node_or_null(_TIS.RENDER_NAME)
	var l_before: Array = (r_tis.get("_lines") as Array).duplicate(true) if r_tis != null else []
	# Deformar: 5 lados + esquinas redondeadas + envolvente arco
	poly.sides = 5
	poly.corner_radius = 18.0
	_Env.attach(poly, "arch_upper", 0.30)
	poly.queue_redraw()
	await K.frames(8)
	var l_after: Array = (r_tis.get("_lines") as Array).duplicate(true) if r_tis != null else []
	_check(l_after.size() >= 3 and var_to_str(l_after) != var_to_str(l_before),
		"Texto en Forma se redistribuye en vivo al deformar polígono paramétrico + Envolvente (%d -> %d líneas)" % [l_before.size(), l_after.size()])

	api.select([vp])
	await K.frames(6)
	await snap("03_parametric_text_path_shape")

	if issues.is_empty():
		print("UX_BB_BLEND_PATH_PASS: ALL CHECKS PASSED (0 issues)")
		quit(0)
	else:
		print("UX_BB_BLEND_PATH_FAIL: %d issues:" % issues.size())
		for i in issues:
			print("  - ", i)
		quit(1)
