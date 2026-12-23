## RENDIMIENTO y PARPADEO de los efectos de forma en TEXTOS y GRUPOS, con la
## interfaz real (Smart por defecto; ONLY_MODE=modern|professional):
##  · arrastrar un valor de la tarjeta (cambio en vivo cada fotograma);
##  · mover el objeto con el ratón (herramienta Mover);
##  · mover un objeto DENTRO del grupo; zoom.
## Mide ms por fotograma (media, p95, máx.) y, en otra pasada, busca
## parpadeo: un fotograma en que el objeto desaparece o se ve sin deformar.
extends SceneTree

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

var K
var api
var report: Array = []

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func move_to(pos: Vector2, held := false) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(mm)

func sp_of(world: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * world

func fx_panel() -> Control:
	for n in root.find_children("*", "PanelContainer", true, false):
		var s: Script = n.get_script()
		if s and String(s.resource_path).ends_with("panels/effects/effects.gd") and (n as Control).is_visible_in_tree():
			return n
	return null

func open_fx(mode: String) -> Control:
	if mode == "professional":
		var pro := root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))
		if not pro.is_empty() and pro[0].has_method("_select_tab_b"):
			pro[0]._select_tab_b(2)
	elif mode == "smart":
		if fx_panel() == null:
			root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__effects")
	await K.frames(8)
	return fx_panel()

func card_of(panel: Control, kind: String) -> Control:
	var list: Node = panel.get("_effects_list")
	for c in list.get_children():
		if String(c.get("effect_name")) == kind and not c.is_queued_for_deletion():
			return c
	return null

func set_card_value(card: Control, key: String, v: float) -> void:
	var row := card.find_child("Row_" + key, true, false)
	var f = row.get_node("Value") if row else null
	if f == null:
		return
	f.set_value_no_signal(v)
	f.value_changed.emit(v)

## Ejecuta `step(i)` durante `n` fotogramas y mide el tiempo de cada uno.
func timed(label: String, n: int, step: Callable) -> Dictionary:
	var ms: Array = []
	await K.frames(3)
	var t0 := Time.get_ticks_usec()
	for i in n:
		Engine.max_fps = 0   # el PerformanceManager vuelve a fijar 60 en reposo
		step.call(i)
		await process_frame
		var t1 := Time.get_ticks_usec()
		ms.append((t1 - t0) / 1000.0)
		t0 = t1
	ms.sort()
	var avg := 0.0
	for v in ms:
		avg += v
	avg /= maxf(ms.size(), 1)
	var r := {"label": label, "avg": snappedf(avg, 0.1), "p95": snappedf(ms[int(ms.size() * 0.95)], 0.1), "max": snappedf(ms[ms.size() - 1], 0.1)}
	print("BENCH %s avg=%.1f p95=%.1f max=%.1f" % [label, r["avg"], r["p95"], r["max"]])
	report.append(r)
	return r

## Píxeles de tinta en `area` (pantalla).
func ink(area: Rect2) -> int:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var ri := Rect2i(area).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var n := 0
	for y in range(ri.position.y, ri.end.y, 2):
		for x in range(ri.position.x, ri.end.x, 2):
			var c := img.get_pixel(x, y)
			if c.r + c.g + c.b < 1.5:
				n += 1
	return n

## Parpadeo: tinta en cada fotograma mientras se ejecuta `step`; un fotograma
## con menos del 55 % de la mediana = el objeto desapareció.
func flicker(label: String, n: int, area: Rect2, step: Callable) -> int:
	var vals: Array = []
	for i in n:
		step.call(i)
		await process_frame
		vals.append(await ink(area))
		if i == 5 or i == 6:
			await K.shot("flicker_%s_%d" % [label, i])
	var s := vals.duplicate()
	s.sort()
	var med: int = s[s.size() / 2]
	var bad := 0
	for v in vals:
		if v < med * 0.55:
			bad += 1
	print("FLICKER %s frames=%d med=%d min=%d bad=%d" % [label, n, med, s[0], bad])
	return bad

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shape_fx_perf")
	var mode := OS.get_environment("ONLY_MODE") if OS.get_environment("ONLY_MODE") != "" else "smart"
	if not await K.boot(mode):
		quit(1)
		return
	api = K.api
	# sin sincronía vertical: se mide el coste REAL (no el tope de 60 fps)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var ab: Node2D = await K.artboard(Vector2(1400, 900), "Perf " + mode, Color.WHITE)
	await K.look_at(ab)
	var panel: Control = null
	var limit_avg := float(OS.get_environment("LIMIT_AVG")) if OS.get_environment("LIMIT_AVG") != "" else 12.0

	# referencia: el MISMO zoom con un texto sin efectos de forma
	var t0n: Node2D = api.add_text(Vector2(250, 150), "Tipografía profesional Vectopen", 56)
	await K.frames(10)
	var r3b := await timed("texto_sin_fx_zoom", 40, func(i): K.canvas.camera.zoom *= (1.03 if i < 20 else 1.0 / 1.03))
	t0n.visible = false
	await K.frames(5)
	# ── TEXTO con Arco ──
	var t: Node2D = api.add_text(Vector2(250, 150), "Tipografía profesional Vectopen", 56)
	await K.frames(10)
	api.select([t])
	await K.frames(4)
	api.add_path_effect(t, "Arc", {"bend": 40.0})
	await K.frames(10)
	panel = await open_fx(mode)
	K.check("panel Efectos", panel != null)
	if panel == null:
		print("RESULT: 1 FAIL")
		quit(1)
		return
	var card := card_of(panel, "Arc")
	K.check("tarjeta Arco del texto", card != null)
	var tarea := Rect2(sp_of(ab.to_global(Vector2(200, 60))), sp_of(ab.to_global(Vector2(1250, 330))) - sp_of(ab.to_global(Vector2(200, 60))))
	var r1 := await timed("texto_arrastrar_valor", 90, func(i): set_card_value(card, "bend", 20.0 + (i % 60)))
	var ic0 = root.get_node("InspectorCore")
	var TF0 = load("res://script_gdscript/text/text_fx.gd")
	var tbase: Array = (t.get_meta("effects") as Array).duplicate(true)
	for variant in ["solo_meta_sync", "inspector_write", "tarjeta"]:
		var acc := 0
		for k in 30:
			Engine.max_fps = 0
			var l6 := tbase.duplicate(true)
			l6[0]["bend"] = 20.0 + k
			var ta6 := Time.get_ticks_usec()
			match variant:
				"solo_meta_sync":
					t.set_meta("effects", l6)
					TF0.sync(t)
				"inspector_write":
					ic0._write(t, "effects", l6)
				"tarjeta":
					set_card_value(card, "bend", 20.0 + k)
			await process_frame
			acc += Time.get_ticks_usec() - ta6
		print("BENCH texto_variante_%s_ms=%.2f" % [variant, acc / 30000.0])
	var f1 := await flicker("texto_arrastrar_valor", 40, tarea, func(i): set_card_value(card, "bend", 20.0 + (i % 40)))
	var f1b := await flicker("texto_al_soltar", 60, tarea, func(_i): pass)
	# coste de cada pieza (en aislado)
	var TF = load("res://script_gdscript/text/text_fx.gd")
	var tq := Time.get_ticks_usec()
	for k in 10:
		var fxl: Array = (t.get_meta("effects") as Array).duplicate(true)
		fxl[0]["bend"] = 30.0 + k
		t.set_meta("effects", fxl)
		TF.sync(t)
	print("BENCH pieza_textfx_sync_ms=%.2f" % ((Time.get_ticks_usec() - tq) / 10000.0))
	var geo = t.get_node("TextFx")._geom()
	tq = Time.get_ticks_usec()
	for k in 10:
		geo._key = 0
		geo._update()
	print("BENCH pieza_texto_deformar_ms=%.2f" % ((Time.get_ticks_usec() - tq) / 10000.0))
	# mover el texto con el ratón (Mover)
	K.canvas.switch_tool("move")
	await K.frames(3)
	var bb: Rect2 = K.canvas.current_tool._global_rect(t)
	var a := sp_of(bb.get_center())
	move_to(a)
	await K.frames(2)
	mouse(a, true)
	await K.frames(2)
	var r2 := await timed("texto_mover", 60, func(i): move_to(a + Vector2(i * 2.0, sin(i * 0.2) * 20.0), true))
	mouse(a + Vector2(120, 0), false)
	await K.frames(10)
	var tgeo0 = t.get_node("TextFx")._geom()
	var rb0: int = tgeo0.rebuilds
	var r3 := await timed("texto_zoom", 40, func(i): K.canvas.camera.zoom *= (1.03 if i < 20 else 1.0 / 1.03))
	print("BENCH texto_zoom_recalculos=%d" % (tgeo0.rebuilds - rb0))
	var tfx = t.get_node("TextFx")
	for i in 40:
		Engine.max_fps = 0
		var rb := int(tgeo0.rebuilds)
		var zz: float = K.canvas.camera.zoom.x
		var ta5 := Time.get_ticks_usec()
		K.canvas.camera.zoom *= (1.03 if i < 20 else 1.0 / 1.03)
		await process_frame
		var dt := (Time.get_ticks_usec() - ta5) / 1000.0
		if dt > 7.0:
			print("SPIKE zoom i=%d ms=%.1f z=%.3f recalc=%d baked=%s bake_at=%d" % [i, dt, zz, int(tgeo0.rebuilds) - rb, str(tfx.get("_baked_zoom")), int(tfx.get("_bake_at"))])
	await K.frames(10)
	# ── efectos «duros» en el texto: arrastrar sus valores SIN congelar ──
	var hard: Array = []
	for spec in [["Roughen", {"size": 10.0, "detail": 60.0}, "size", 4.0], ["Zig Zag", {"size": 4.0, "ridges": 4}, "size", 1.0],
			["Offset Path", {"distance": 2.0}, "distance", 0.5], ["Pucker Bloat", {"amount": -60.0}, "amount", 20.0],
			["Round Corners", {}, "radius", 1.0]]:
		t.set_meta("effects", [])
		api.select([t])
		await K.frames(3)
		api.add_path_effect(t, spec[0], spec[1])
		await K.frames(8)
		var hc := card_of(panel, spec[0])
		for _w in 30:
			if hc != null:
				break
			if _w % 10 == 9:
				api.select([])
				await K.frames(2)
				api.select([t])
			await K.frames(2)
			hc = card_of(panel, spec[0])
		if hc == null:
			K.check("tarjeta %s" % spec[0], false)
			continue
		var key: String = spec[2]
		var base_v: float = float((t.get_meta("effects") as Array)[0].get(key, 1.0))
		var step_v: float = spec[3]
		var rr := await timed("texto_%s_arrastrar" % String(spec[0]).replace(" ", "_"), 60, func(i): set_card_value(hc, key, base_v + step_v * float(i % 12)))
		hard.append(rr)
		await create_timer(0.6).timeout   # el gesto se confirma a los 0,45 s; antes, el panel aún ignora cambios
	t.set_meta("effects", [])
	t.visible = false

	# ── GRUPO: 40 figuras + 3 textos + 1 pincel con Onda ──
	var kids: Array = []
	for i in 40:
		var r = api.add_rect(Vector2(200 + (i % 10) * 90, 450 + (i / 10) * 80), Vector2(60, 50), 0.0, "R%d" % i)
		r.fill_color = Color.from_hsv(i / 40.0, 0.6, 0.9)
		kids.append(r)
	for i in 3:
		kids.append(api.add_text(Vector2(220 + i * 300, 780), "Texto %d" % i, 32))
	var grp: Node2D = api.group(kids, "Grupo perf")
	await K.frames(10)
	api.select([grp])
	await K.frames(4)
	api.add_path_effect(grp, "Wave", {"amplitude": 15.0, "length": 200.0})
	await K.frames(15)
	var gcard := card_of(panel, "Wave")
	for _w in 30:
		if gcard != null:
			break
		if _w % 10 == 9:
			api.select([])
			await K.frames(2)
			api.select([grp])
		await K.frames(2)
		gcard = card_of(panel, "Wave")
	K.check("tarjeta Onda del grupo", gcard != null)
	var garea := Rect2(sp_of(ab.to_global(Vector2(150, 400))), sp_of(ab.to_global(Vector2(1150, 850))) - sp_of(ab.to_global(Vector2(150, 400))))
	OS.low_processor_usage_mode = false
	api.select([])
	await K.frames(10)
	await timed("grupo_quieto_sin_seleccion", 90, func(_i): pass)
	api.select([grp])
	await K.frames(10)
	var r4 := await timed("grupo_quieto", 90, func(_i): pass)
	gcard = card_of(panel, "Wave")   # al volver a seleccionar se rehacen las tarjetas
	for _w in 20:
		if gcard != null:
			break
		await K.frames(2)
		gcard = card_of(panel, "Wave")
	var r5 := await timed("grupo_arrastrar_valor", 90, func(i): set_card_value(gcard, "amplitude", 5.0 + (i % 30)))
	var f5 := await flicker("grupo_arrastrar_valor", 40, garea, func(i): set_card_value(gcard, "amplitude", 5.0 + (i % 30)))
	var f5b := await flicker("grupo_al_soltar", 60, garea, func(_i): pass)
	K.check("sin parpadeo del grupo al soltar", f5b == 0, str(f5b))
	var GS = load("res://script_gdscript/shapes/group_shape_fx.gd")
	var tg := Time.get_ticks_usec()
	for k in 10:
		GS.redraw_all(grp)
		await process_frame
	print("BENCH pieza_grupo_repintar_todo_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	var ic = root.get_node("InspectorCore")
	var base_fx: Array = (grp.get_meta("effects") as Array).duplicate(true)
	tg = Time.get_ticks_usec()
	for k in 10:
		var l2 := base_fx.duplicate(true)
		l2[0]["amplitude"] = 10.0 + k
		ic._write(grp, "effects", l2)
	print("BENCH pieza_ic_write_grupo_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	tg = Time.get_ticks_usec()
	for k in 10:
		if ic.has_method("post_write_live"):
			ic.post_write_live()
	print("BENCH pieza_post_write_live_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	tg = Time.get_ticks_usec()
	for k in 10:
		panel._collect_effects_from_ui()
	print("BENCH pieza_collect_ui_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	tg = Time.get_ticks_usec()
	for k in 10:
		load("res://script_gdscript/shapes/layer_fx.gd").sync(grp)
	print("BENCH pieza_layer_fx_sync_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	tg = Time.get_ticks_usec()
	for k in 10:
		GS.redraw_all(grp)
	print("BENCH pieza_redraw_all_sin_frame_ms=%.2f" % ((Time.get_ticks_usec() - tg) / 10000.0))
	var t_sync := 0
	var t_frame := 0
	for k in 20:
		Engine.max_fps = 0
		var ta := Time.get_ticks_usec()
		set_card_value(gcard, "amplitude", 6.0 + k)
		var tb2 := Time.get_ticks_usec()
		await process_frame
		t_sync += tb2 - ta
		t_frame += Time.get_ticks_usec() - tb2
	print("BENCH pieza_cambio_valor_sincrono_ms=%.2f" % (t_sync / 20000.0))
	print("BENCH pieza_resto_del_fotograma_ms=%.2f" % (t_frame / 20000.0))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var vp_rid := root.get_viewport_rid()
	for variant in ["solo_repintar", "inspector_write", "texto_sin_grupo_fx", "repintar_misma_geom", "solo_calcular_d"]:
		var acc := 0
		var proc := 0.0
		var rcpu := 0.0
		var rgpu := 0.0
		for k in 20:
			Engine.max_fps = 0
			var l4 := base_fx.duplicate(true)
			l4[0]["amplitude"] = 8.0 + k
			var ta2 := Time.get_ticks_usec()
			match variant:
				"solo_repintar":
					grp.set_meta("effects", l4)
					GS.sync(grp)
				"inspector_write":
					ic._write(grp, "effects", l4)
				"texto_sin_grupo_fx":
					grp.set_meta("effects", l4)
					for c in kids:
						if c is VectorShape:
							c.queue_redraw()
				"repintar_misma_geom":
					for c in kids:
						if c is VectorShape:
							c.queue_redraw()
				"solo_calcular_d":
					grp.set_meta("effects", l4)
					for c in kids:
						if c is VectorShape:
							PathFx.rings_of(c, c.get_evaluated_geometry(), true, "d")
			await process_frame
			acc += Time.get_ticks_usec() - ta2
			proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
			rgpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		print("BENCH variante_%s_ms=%.2f proceso=%.2f dibujo_cpu=%.2f gpu=%.2f" % [variant, acc / 20000.0, proc / 20.0, rcpu / 20.0, rgpu / 20.0])
	var c1: VectorShape = kids[1]
	var ring1: PackedVector2Array = PathFx.effective_geometry(c1)[0]
	var SGJ = load("res://script_gdscript/shapes/stroke_geom.gd")
	var tm := Time.get_ticks_usec()
	for k in 100:
		SGJ.build(ring1, true, 0, 1.0, 0, 0, PackedVector2Array(), 1.0, 1.0, 0, 4.0)
	print("BENCH micro_borde_ms=%.3f pts=%d" % [(Time.get_ticks_usec() - tm) / 100000.0, ring1.size()])
	tm = Time.get_ticks_usec()
	for k in 100:
		Geometry2D.triangulate_polygon(ring1)
	print("BENCH micro_relleno_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		c1.remove_meta("_pfx_key_d")
		c1.remove_meta("_pfx_key_g")
		PathFx.rings_of(c1, c1.get_evaluated_geometry(), true, "d")
	print("BENCH micro_forma_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		c1.get_evaluated_geometry()
	print("BENCH micro_geom_base_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		PathFx.chain_key(c1, PathFx.group_chain(c1))
	print("BENCH micro_chain_key_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	var txt: Node2D = kids[40]
	var tgeo = txt.get_node("TextFx")._geom()
	tm = Time.get_ticks_usec()
	for k in 20:
		tgeo._key = 0
		tgeo._update()
		txt.get_node("TextFx")._redraw_all()
	print("BENCH micro_texto_grupo_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 20000.0))
	# grupo SOLO de figuras (sin textos) para separar costes
	grp.visible = false
	var kids2: Array = []
	for i in 40:
		var rr = api.add_rect(Vector2(200 + (i % 10) * 90, 100 + (i / 10) * 70), Vector2(60, 50), 0.0, "S%d" % i)
		kids2.append(rr)
	var grp2: Node2D = api.group(kids2, "Solo figuras")
	api.add_path_effect(grp2, "Wave", {"amplitude": 15.0, "length": 200.0})
	await K.frames(10)
	var b2fx: Array = (grp2.get_meta("effects") as Array).duplicate(true)
	var acc2 := 0
	for k in 20:
		Engine.max_fps = 0
		var l5 := b2fx.duplicate(true)
		l5[0]["amplitude"] = 8.0 + k
		var ta3 := Time.get_ticks_usec()
		grp2.set_meta("effects", l5)
		GS.sync(grp2)
		await process_frame
		acc2 += Time.get_ticks_usec() - ta3
	print("BENCH variante_grupo_solo_figuras_ms=%.2f" % (acc2 / 20000.0))
	acc2 = 0
	for k in 20:
		Engine.max_fps = 0
		var ta4 := Time.get_ticks_usec()
		await process_frame
		acc2 += Time.get_ticks_usec() - ta4
	print("BENCH variante_grupo_solo_figuras_quieto_ms=%.2f" % (acc2 / 20000.0))
	var c2: VectorShape = kids2[3]
	var base2: Array = c2.get_evaluated_geometry()
	tm = Time.get_ticks_usec()
	for k in 100:
		PathFx.draw_node(c2, base2, true)
	print("BENCH micro_draw_node_cache_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		c2.remove_meta("_pfx_key_d")
		c2.remove_meta("_pfx_key_g")
		PathFx.draw_node(c2, base2, true)
	print("BENCH micro_draw_node_nuevo_ms=%.3f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		c2.has_shape_fx()
	print("BENCH micro_has_shape_fx_ms=%.4f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		c2.draw_effects_shadows(base2[0])
		c2.draw_effects_overlays(base2[0])
	print("BENCH micro_fx_apariencia_vacios_ms=%.4f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	tm = Time.get_ticks_usec()
	for k in 100:
		PathFx.group_ref(grp2)
		grp2.remove_meta("_pfx_gref_f")
	print("BENCH micro_group_ref_ms=%.4f" % ((Time.get_ticks_usec() - tm) / 100000.0))
	grp2.visible = false
	grp.visible = true
	var bbn: Node = null
	for n in root.find_children("*", "Control", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("canvas/bounding_box.gd"):
			bbn = n
	tg = Time.get_ticks_usec()
	var tb_only := 0
	var te_only := 0
	for k in 10:
		var l3 := base_fx.duplicate(true)
		l3[0]["amplitude"] = 20.0 + k
		grp.set_meta("effects", l3)
		var t_a := Time.get_ticks_usec()
		for c in kids:
			if c.has_method("has_shape_fx"):
				PathFx.effective_geometry(c)
		te_only += Time.get_ticks_usec() - t_a
		l3 = base_fx.duplicate(true)
		l3[0]["amplitude"] = 40.0 + k
		grp.set_meta("effects", l3)
		t_a = Time.get_ticks_usec()
		if bbn:
			bbn._sincronizar_dimensiones_en_canvas()
		tb_only += Time.get_ticks_usec() - t_a
	print("BENCH pieza_geom_g_40_ms=%.2f" % (te_only / 10000.0))
	print("BENCH pieza_bbox_sync_ms=%.2f" % (tb_only / 10000.0))
	var gw = grp.get_node("GroupShapeFx")
	tg = Time.get_ticks_usec()
	for k in 50:
		gw._signature()
	print("BENCH pieza_grupo_firma_ms=%.3f" % ((Time.get_ticks_usec() - tg) / 50000.0))
	var c0: Node2D = kids[0]
	var p0 := c0.position
	var r6 := await timed("grupo_mover_hijo", 60, func(i): c0.position = p0 + Vector2(i * 3.0, 0))
	c0.position = p0
	await K.frames(5)
	var gb: Rect2 = K.canvas.current_tool._global_rect(grp)
	var ga := sp_of(gb.get_center())
	move_to(ga)
	await K.frames(2)
	mouse(ga, true)
	await K.frames(2)
	var r7 := await timed("grupo_mover", 60, func(i): move_to(ga + Vector2(i * 2.0, 0), true))
	mouse(ga + Vector2(120, 0), false)
	await K.frames(10)
	var f7 := await flicker("grupo_quieto_tras_mover", 30, garea.grow(150), func(_i): pass)

	for r in [r1, r2, r3, r4, r5, r6, r7]:
		# 43 objetos con efecto de grupo recalculados en cada fotograma: 14 ms
		var lim: float = 14.0 if r["label"] == "grupo_arrastrar_valor" else limit_avg
		K.check("rendimiento %s: media ≤ %.0f ms" % [r["label"], lim], float(r["avg"]) <= lim, "avg %.1f p95 %.1f max %.1f" % [r["avg"], r["p95"], r["max"]])
		K.check("rendimiento %s: 60 fps (p95 ≤ 16,7 ms)" % r["label"], float(r["p95"]) <= 16.7, "p95 %.1f" % r["p95"])
	for r in hard:
		# nunca congelado: ningún fotograma pasa de 40 ms; fluido de media
		K.check("sin congelar %s: máx ≤ 40 ms" % r["label"], float(r["max"]) <= 40.0, "avg %.1f p95 %.1f max %.1f" % [r["avg"], r["p95"], r["max"]])
		K.check("fluido %s: media ≤ 16,7 ms" % r["label"], float(r["avg"]) <= 16.7, "avg %.1f" % r["avg"])
	K.check("sin parpadeo al arrastrar el valor del texto", f1 == 0, str(f1))
	K.check("sin parpadeo al soltar (texto)", f1b == 0, str(f1b))
	K.check("sin parpadeo al arrastrar el valor del grupo", f5 == 0, str(f5))
	K.check("sin parpadeo del grupo quieto", f7 == 0, str(f7))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
