# =============================================================================
# HERRAMIENTA DE ANCHO (Mayús+W) con ratón real, para trazado Bézier, figura
# cerrada (rectángulo) y pincel: ancho en cualquier punto, asimétrico con Alt,
# mover un punto, doble clic para quitarlo, un deshacer por gesto, guardar y
# recargar, se ve en pantalla, y el atajo de la herramienta de nodos
# (aviso + Mayús+arrastrar justo en ese punto). Rendimiento del arrastre.
# =============================================================================
extends SceneTree
var K
var api
var ab: Node2D
func _init() -> void:
	_run.call_deferred()
	create_timer(220.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func scr(g: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(g)
func ev_motion(at: Vector2, held: bool, mods := {}) -> void:
	Input.warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	m.shift_pressed = mods.get("shift", false)
	m.alt_pressed = mods.get("alt", false)
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	await process_frame
func ev_button(at: Vector2, down: bool, mods := {}, dbl := false) -> void:
	var b := InputEventMouseButton.new()
	b.position = at
	b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.double_click = dbl
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	b.shift_pressed = mods.get("shift", false)
	b.alt_pressed = mods.get("alt", false)
	Input.parse_input_event(b)
	Input.flush_buffered_events()
	await process_frame
func drag(from: Vector2, to: Vector2, steps := 20, mods := {}) -> void:
	await ev_motion(from, false, mods)
	await ev_button(from, true, mods)
	for i in range(1, steps + 1):
		await ev_motion(from.lerp(to, float(i) / steps), true, mods)
	await ev_button(to, false, mods)
	await K.frames(3)
func key(code: Key, shift := false) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = true
	k.shift_pressed = shift
	Input.parse_input_event(k)
	Input.flush_buffered_events()
	await process_frame
	k = k.duplicate()
	k.pressed = false
	Input.parse_input_event(k)
	Input.flush_buffered_events()
	await process_frame
## ancho visible (px de pantalla) del trazo cruzando en `g` hacia `dir`
func ink(g: Vector2, dir: Vector2, reach := 60.0) -> Vector2:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var c := scr(g)
	var d := dir.normalized()
	var pos := 0
	var neg := 0
	for s in range(0, int(reach)):
		var p := c + d * s
		if Rect2(Vector2.ZERO, img.get_size()).has_point(p) and img.get_pixelv(Vector2i(p)).get_luminance() < 0.5:
			pos = s
	for s in range(0, int(reach)):
		var p := c - d * s
		if Rect2(Vector2.ZERO, img.get_size()).has_point(p) and img.get_pixelv(Vector2i(p)).get_luminance() < 0.5:
			neg = s
	return Vector2(pos, neg)   # alcance a cada lado
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://width_tool")
	if not await K.boot("modern"):
		quit(1); return
	api = K.api
	ab = await K.artboard(Vector2(1000, 640), "W", Color.WHITE)
	await K.look_at(ab)
	var ic: Node = root.get_node("InspectorCore")
	var hm: Node = root.get_node("HistoryManager")
	var SP = load("res://script_gdscript/shapes/stroke_profile.gd")
	# ── 1. trazado abierto ──
	var path: Node2D = api.add_path(PackedVector2Array([Vector2(120, 140), Vector2(520, 140)]), false, "Línea")
	api.set_props(path, {"stroke_width": 6.0, "stroke_color": Color.BLACK})
	api.select([])
	await K.frames(6)
	await key(KEY_W, true)
	await K.frames(4)
	var tool = K.canvas.current_tool
	K.check("Mayús+W activa la herramienta de ancho", tool != null and tool.get_class_name() == "WidthTool", str(tool.get_class_name() if tool else null))
	var zoom: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	await ev_motion(scr(Vector2(320, 141)), false)
	await K.frames(2)
	K.check("pasar el ratón por el trazo: lo detecta y sale el aviso", tool.engine.hover.get("shape") == path and tool.engine.hint != "", tool.engine.hint)
	var before_ink := await ink(Vector2(320, 140), Vector2(0, 1))
	await drag(scr(Vector2(320, 142)), scr(Vector2(320, 142 + 14.0)))
	var prof: PackedVector2Array = path.stroke_profile
	var mid := -1
	for i in prof.size():
		if absf(prof[i].x - 0.5) < 0.03:
			mid = i
	K.check("arrastrar en el centro crea un punto de ancho ahí (t≈0,5)", mid >= 0, str(prof))
	K.check("…más ancho que el resto (el grosor general sube)", float(path.stroke_width) > 6.5 and mid >= 0 and prof[mid].y > 0.99, "sw=%.2f" % float(path.stroke_width))
	var end_abs: float = SP.sample(prof, 0.0) * float(path.stroke_width)
	K.check("…y los extremos conservan su ancho real (6 px)", absf(end_abs - 6.0) < 0.3, "%.2f" % end_abs)
	var after_ink := await ink(Vector2(320, 140), Vector2(0, 1))
	var end_ink := await ink(Vector2(140, 140), Vector2(0, 1))
	K.check("se ve más grueso en el centro que en el extremo", after_ink.x + after_ink.y > (end_ink.x + end_ink.y) + 6, "centro %s · extremo %s · antes %s" % [after_ink, end_ink, before_ink])
	await K.shot("trazado_ancho")
	hm.undo()
	await K.frames(3)
	K.check("un Deshacer lo devuelve (uniforme, 6 px)", SP.is_uniform(path.stroke_profile) and absf(float(path.stroke_width) - 6.0) < 0.01, "%s %.2f" % [path.stroke_profile, float(path.stroke_width)])
	hm.redo()
	await K.frames(3)
	# ── 2. asimétrico con Alt ──
	await drag(scr(Vector2(220, 138)), scr(Vector2(220, 138 - 12.0)), 16, {"alt": true})
	var bias: PackedVector2Array = path.stroke_bias
	K.check("Alt + arrastrar: ancho asimétrico (sesgo guardado)", not SP.is_symmetric(bias), str(bias))
	var asym := await ink(Vector2(220, 140), Vector2(0, -1))
	K.check("…se ve más hacia un lado que hacia el otro", absf(asym.x - asym.y) >= 4, str(asym))
	# ── 3. mover un punto a lo largo (agarrando el rombo en el eje) ──
	prof = path.stroke_profile
	var mi := -1
	for i in prof.size():
		if absf(prof[i].x - 0.5) < 0.03:
			mi = i
	if mi >= 0:
		await drag(scr(Vector2(120 + 400 * prof[mi].x, 140)), scr(Vector2(120 + 400 * 0.7, 140)))
		var moved := false
		for q in path.stroke_profile:
			if absf(q.x - 0.7) < 0.03:
				moved = true
		K.check("arrastrar el rombo mueve el punto a lo largo (0,5 → 0,7)", moved, str(path.stroke_profile))
		# ── 4. doble clic para quitarlo ──
		var n0: int = (path.stroke_profile as PackedVector2Array).size()
		await ev_button(scr(Vector2(120 + 400 * 0.7, 140)), true, {}, true)
		await ev_button(scr(Vector2(120 + 400 * 0.7, 140)), false)
		await K.frames(3)
		K.check("doble clic en un punto lo quita", (path.stroke_profile as PackedVector2Array).size() < n0 or SP.is_uniform(path.stroke_profile), "%d → %d" % [n0, (path.stroke_profile as PackedVector2Array).size()])
	# ── 5. figura cerrada: rectángulo ──
	var rect: Node2D = api.add_rect(Vector2(300, 400), Vector2(240, 140), 0.0)
	api.set_props(rect, {"stroke_width": 4.0, "stroke_color": Color.BLACK, "fill_color": Color(1, 1, 1, 0)})
	await K.frames(4)
	await drag(scr(Vector2(300, 331)), scr(Vector2(300, 331 - 12.0)))
	var rp: PackedVector2Array = rect.stroke_profile
	K.check("figura cerrada: el borde de arriba engorda en ese punto", not SP.is_uniform(rp) and float(rect.stroke_width) > 4.5, "%s sw=%.2f" % [rp, float(rect.stroke_width)])
	K.check("…y en una figura cerrada el inicio y el final coinciden", rp.size() >= 2 and absf(SP.sample(rp, 0.0) - SP.sample(rp, 1.0)) < 0.01)
	var top_ink := await ink(Vector2(300, 330), Vector2(0, 1))
	var side_ink := await ink(Vector2(180, 400), Vector2(1, 0))
	K.check("…se ve más grueso arriba que en el lado", top_ink.x + top_ink.y > side_ink.x + side_ink.y + 4, "arriba %s · lado %s" % [top_ink, side_ink])
	await K.shot("rectangulo_ancho")
	# ── 6. pincel ──
	var bp := PackedVector2Array()
	for i in 41:
		bp.append(Vector2(620 + i * 8, 420 + sin(i * 0.3) * 30))
	var br: Line2D = K.brush(bp, 8.0, "pen", Color.BLACK, false, "Pincel")
	await K.frames(6)
	var mid_b: Vector2 = bp[20]
	await drag(scr(mid_b + Vector2(0, 3)), scr(mid_b + Vector2(0, 3 + 14.0)))
	K.check("pincel: ancho en ese punto sin convertirlo (sigue siendo Line2D)", br is Line2D and br.has_meta("stroke_profile") and br.width > 8.5, "w=%.2f" % br.width)
	# ── 6b. pincel con PRESIÓN densa (cientos de puntos, como al dibujar) ──
	var dp := PackedVector2Array()
	for i in 41:
		dp.append(Vector2(620 + i * 8, 540 + sin(i * 0.25) * 20))
	var dense: Line2D = K.brush(dp, 10.0, "pen", Color(0.85, 0.1, 0.1), false, "Presión")
	var press := PackedVector2Array()
	for k in 300:
		var tt := k / 299.0
		press.append(Vector2(tt, 0.55 + 0.45 * sin(tt * PI) + 0.03 * sin(tt * 60.0)))
	dense.set_meta("stroke_profile", SP.normalize(press))
	dense.width_curve = SP.to_curve(SP.normalize(press))
	await K.frames(4)
	var WEn = load("res://script_gdscript/tools/width_engine.gd")
	var ep: PackedVector2Array = WEn.edit_points(dense)
	K.check("pincel con presión de 300 puntos: se muestran ≤ 8 puntos editables", ep.size() <= 8 and ep.size() >= 2, "%d" % ep.size())
	K.check("pincel recién dibujado: no se ve ningún punto de ancho (su presión no es del usuario)", WEn.shown_points(dense).is_empty())
	var orig_far: float = SP.sample(SP.normalize(press), 0.15)
	await drag(scr(dp[30] + Vector2(0, 3)), scr(dp[30] + Vector2(0, 3 + 10.0)))
	var np: PackedVector2Array = SP.normalize(dense.get_meta("stroke_profile"))
	K.check("…al editar queda un perfil de pocos puntos", np.size() <= 10, "%d" % np.size())
	K.check("…y tras crear uno, se ven sus puntos", not WEn.shown_points(dense).is_empty())
	var far_abs_before: float = orig_far * 10.0
	var far_abs_after: float = SP.sample(np, 0.15) * dense.width
	K.check("…y la forma lejos del arrastre casi no cambia (< 5 %)", absf(far_abs_after - far_abs_before) / maxf(far_abs_before, 0.001) < 0.05, "%.2f → %.2f" % [far_abs_before, far_abs_after])
	await K.shot("pincel_presion")
	# ── 7. guardar y recargar ──
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	for n in [path, rect, br]:
		var d: Dictionary = CS._serialize_element(n)
		var n2: Node2D = CS._element_from(d)
		var same := true
		if n is Line2D:
			same = n2.has_meta("stroke_profile")
		else:
			same = (n2.stroke_profile as PackedVector2Array).size() == (n.stroke_profile as PackedVector2Array).size() \
				and (SP.is_symmetric(n.stroke_bias) == SP.is_symmetric(n2.stroke_bias))
		K.check("se guarda y recarga el ancho de «%s»" % n.name, same)
		n2.free()
	# ── 8. herramienta de NODOS: aviso y Mayús+arrastrar justo ahí ──
	var p2: Node2D = api.add_path(PackedVector2Array([Vector2(120, 560), Vector2(520, 560)]), false, "Línea 2")
	api.set_props(p2, {"stroke_width": 5.0, "stroke_color": Color.BLACK})
	api.select([p2])
	await K.frames(4)
	K.canvas.switch_tool("node")
	await K.frames(6)
	var nt = K.canvas.current_tool
	if "edit_path" in nt:
		nt.edit_path = p2
	await K.frames(4)
	await ev_motion(scr(Vector2(420, 561)), false)
	await K.frames(2)
	var wg = K.canvas.get("_width_gesture")
	K.check("nodos: el ratón sobre el trazo muestra «Mayús + arrastrar: grosor aquí»", wg != null and wg._we != null and String(wg._we.hint).begins_with("Mayús"), str(wg._we.hint if wg and wg._we else ""))
	await drag(scr(Vector2(420, 562)), scr(Vector2(420, 562 + 12.0)), 16, {"shift": true})
	var at75 := false
	for q in p2.stroke_profile:
		if absf(q.x - 0.75) < 0.03:
			at75 = true
	K.check("nodos: Mayús+arrastrar cambia el grosor EXACTAMENTE ahí (t≈0,75)", at75 and float(p2.stroke_width) > 5.5, "%s sw=%.2f" % [p2.stroke_profile, float(p2.stroke_width)])
	# ── 8b. perfiles propios (preajustes del usuario) ──
	var CFGP := "user://stroke_profiles.cfg"
	var saved_cfg = FileAccess.get_file_as_bytes(CFGP) if FileAccess.file_exists(CFGP) else null
	if FileAccess.file_exists(CFGP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFGP))
	api.select([path])   # tiene perfil y ancho asimétrico
	await K.frames(4)
	var side: Control = root.find_child("DockedInspector", true, false)
	var SPop = load("res://script_gdscript/ui/pro/stroke_popover.gd")
	var pop: Control = SPop.toggle(side, "profile", side)
	await K.frames(6)
	var save_b := pop.find_child("SaveProfile", true, false) as Button
	K.check("perfil: botón «Guardar el perfil actual»", save_b != null)
	K.check("perfil: botón «Editar en el lienzo» (Mayús+W)", pop.find_child("OpenWidthTool", true, false) != null)
	if save_b:
		save_b.pressed.emit()
		await K.frames(6)
	var custom: Button = null
	for b in pop.find_children("Custom_*", "Button", true, false):
		custom = b
	K.check("se guarda como preajuste propio y aparece en «Mis perfiles»", custom != null and SP.custom_presets().size() == 1)
	if custom:
		api.select([p2])
		await K.frames(4)
		custom.pressed.emit()
		await K.frames(4)
		K.check("aplicarlo a otro trazo copia perfil y ancho asimétrico", not SP.is_uniform(p2.stroke_profile) and not SP.is_symmetric(p2.stroke_bias), "%s / %s" % [p2.stroke_profile, p2.stroke_bias])
		var rc := InputEventMouseButton.new()
		rc.button_index = MOUSE_BUTTON_RIGHT
		rc.pressed = true
		custom.gui_input.emit(rc)
		await K.frames(6)
		K.check("clic derecho lo borra", SP.custom_presets().is_empty())
	pop.visible = false
	# dejar el archivo del usuario como estaba
	if saved_cfg == null:
		if FileAccess.file_exists(CFGP):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CFGP))
	else:
		var fa := FileAccess.open(CFGP, FileAccess.WRITE)
		fa.store_buffer(saved_cfg)
		fa.close()
	# ── 9. rendimiento ──
	K.canvas.switch_tool("width")
	await K.frames(4)
	var pm := root.get_node_or_null("PerformanceManager")
	if pm and pm.has_method("set_idle_render"):
		pm.set_idle_render(false)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var a0 := scr(Vector2(400, 142))
	await ev_motion(a0, false)
	await ev_button(a0, true)
	var t := Time.get_ticks_usec()
	for i in 60:
		await ev_motion(a0 + Vector2(0, i * 0.3), true)
	var fms := (Time.get_ticks_usec() - t) / 60000.0
	await ev_button(a0 + Vector2(0, 18), false)
	print("BENCH arrastre_ancho fotograma_medio=%.2f ms" % fms)
	K.check("arrastrar el ancho va fluido (< 16 ms por fotograma)", fms < 16.0, "%.2f ms" % fms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
