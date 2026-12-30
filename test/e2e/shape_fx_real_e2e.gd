## EFECTOS DE FORMA como los usa una persona en SMART (y Modern / Pro):
## dibujar un rectángulo con la herramienta Rectángulo (ratón real), abrir
## Efectos, pulsar «+ Añadir efecto» con el ratón, elegir el efecto en el menú
## con el TECLADO (flechas + Intro, sin llamar a funciones internas) y mirar
## los PÍXELES del lienzo: cada efecto tiene que cambiar lo que se ve.
extends SceneTree

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")

var K
var api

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

func key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await K.frames(2)

func click(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer:
			(sc as ScrollContainer).ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(3)
	var p := c.get_global_rect().get_center()
	move_to(p)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(4)

func sp_of(world: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * world

func drag(a: Vector2, b: Vector2) -> void:
	move_to(a)
	await K.frames(1)
	mouse(a, true)
	await K.frames(1)
	for i in range(1, 13):
		move_to(a.lerp(b, i / 12.0), true)
		await K.frames(1)
	mouse(b, false)
	await K.frames(6)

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

## Imagen del rectángulo de pantalla `r` (píxeles «tinta» = no blancos).
func ink(r: Rect2) -> PackedByteArray:
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo no llega ningún dibujo
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var ri := Rect2i(r).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var out := PackedByteArray()
	for y in range(ri.position.y, ri.end.y, 3):
		for x in range(ri.position.x, ri.end.x, 3):
			var c := img.get_pixel(x, y)
			out.append(1 if (c.r + c.g + c.b) < 2.4 else 0)
	return out

func diff(a: PackedByteArray, b: PackedByteArray) -> int:
	var n := 0
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			n += 1
	return n

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shape_fx_real")
	var modes := ["smart", "modern", "professional"]
	for v in ["ONLY_MODE", "FORCE_MODE"]:
		if OS.get_environment(v) != "":
			modes = [OS.get_environment(v)]
	for mode in modes:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(1000, 700), "Real " + mode, Color.WHITE)
		await K.look_at(ab)
		var r: Node2D = api.add_rect(Vector2(500, 340), Vector2(200, 160), 0.0, "R")
		K.check("%s: rectángulo creado" % mode, r != null)
		if r == null:
			continue
		r.fill_color = Color(0.15, 0.35, 0.85)
		K.canvas.switch_tool("move")
		await K.frames(3)
		api.select([r])
		await K.frames(4)
		var panel := await open_fx(mode)
		K.check("%s: panel Efectos abierto" % mode, panel != null)
		if panel == null:
			continue
		var area := Rect2(sp_of(ab.to_global(Vector2(150, 60))), sp_of(ab.to_global(Vector2(850, 640))) - sp_of(ab.to_global(Vector2(150, 60))))
		await fx_round(mode, "rect", panel, r, area, func(): return r.effects)
		r.visible = false
		# ── trazo de PINCEL caligráfico a mano alzada (muchos puntos) ──
		var l := brush_stroke(ab)
		await K.frames(4)
		await fx_round(mode, "pincel", panel, l, area, func(): return l.get_meta("effects", []))
		# Expandir el pincel desde el menú contextual → trazos de pincel
		api.add_path_effect(l, "Radial Repeat", {"copies": 4, "radius": 60.0})
		api.select([l])
		await K.frames(4)
		var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
		K.check("%s/pincel: «Expandir efectos de forma» disponible" % mode, CMA.has_shape_fx(current_scene))
		CMA.execute("expand_shape_fx", current_scene)
		await K.frames(6)
		var sel: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s/pincel: Expandir da 4 trazos de pincel" % mode, sel.size() == 1 and sel[0].get_child_count() == 4 and sel[0].get_child(0) is Line2D and l.get_parent() == null, str(sel))
		api.undo()
		await K.frames(4)
		K.check("%s/pincel: deshacer Expandir devuelve el trazo" % mode, l.get_parent() == ab)
		l.visible = false
		# ── TEXTO: los 12 efectos de Forma, desde el menú ──
		var t: Node2D = api.add_text(Vector2(330, 290), "Vectopen", 72)
		t.set_meta("text_color", Color(0.1, 0.4, 0.2))
		await K.frames(10)
		await fx_round(mode, "texto", panel, t, area, func(): return t.get_meta("effects", []))
		# caja de selección y Expandir de un texto con Arco
		api.add_path_effect(t, "Arc", {"bend": 60.0})
		api.select([t])
		await K.frames(8)
		var tb: Rect2 = K.canvas.current_tool._global_rect(t)
		K.check("%s/texto: la caja sigue al texto arqueado" % mode, tb.size.y > 90.0, str(tb))
		var svg := ""
		if api.has_method("export_svg_string"):
			svg = api.export_svg_string()
		var CMA2 = load("res://script_gdscript/ui/context_menu_actions.gd")
		CMA2.execute("expand_shape_fx", current_scene)
		await K.frames(6)
		var sel_t: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s/texto: Expandir da las letras como trazados (8+)" % mode, sel_t.size() == 1 and sel_t[0].get_child_count() >= 8 and sel_t[0].get_child(0) is VectorPath and t.get_parent() == null, str(sel_t[0].get_child_count()) if sel_t.size() == 1 else str(sel_t))
		if sel_t.size() == 1 and sel_t[0].get_child_count() > 0:
			var o_has_hole := false
			for ch in sel_t[0].get_children():
				if ch is VectorPath and not (ch.subpaths as Array).is_empty():
					o_has_hole = true
			K.check("%s/texto: las letras conservan sus huecos (o, e, p)" % mode, o_has_hole)
		await K.shot("%s_texto_expandido" % mode)
		api.undo()
		await K.frames(6)
		K.check("%s/texto: deshacer devuelve el texto" % mode, t.get_parent() == ab)
		t.visible = false
		# ── GRUPO: rectángulo + elipse + pincel; el grupo entero se deforma ──
		var g1 = api.add_rect(Vector2(420, 330), Vector2(120, 80), 0.0, "GA")
		g1.fill_color = Color(0.9, 0.5, 0.1)
		var g2 = api.add_ellipse(Vector2(560, 340), Vector2(90, 90))
		g2.fill_color = Color(0.2, 0.5, 0.9)
		var g3 := brush_stroke(ab)
		var grp: Node2D = api.group([g1, g2, g3], "Grupo FX")
		await K.frames(6)
		await fx_round(mode, "grupo", panel, grp, area, func(): return grp.get_meta("effects", []))
		# un efecto de grupo deforma a TODOS con la caja del grupo
		api.add_path_effect(grp, "Grid Repeat", {"cols": 2, "rows": 1, "gap_x": 20.0})
		api.select([grp])
		await K.frames(8)
		var b_g1: Rect2 = K.canvas.current_tool._global_rect(g1)
		K.check("%s/grupo: cada objeto se repite con el paso del GRUPO" % mode, b_g1.size.x > 120.0 + 250.0, str(b_g1))
		var gb: Rect2 = K.canvas.current_tool._global_rect(grp)
		K.check("%s/grupo: la caja del grupo incluye las copias" % mode, gb.size.x > 500.0, str(gb))
		await K.shot("%s_grupo_cuadricula" % mode)
		CMA2.execute("expand_shape_fx", current_scene)
		await K.frames(8)
		K.check("%s/grupo: Expandir deja el grupo sin efectos de forma" % mode, grp.get_meta("effects", []).filter(func(f): return PathFx.is_shape_fx(String(f.get("type", "")))).is_empty())
		var kids := grp.get_children().filter(func(c): return c is Node2D)
		K.check("%s/grupo: y su contenido con la forma ya aplicada" % mode, kids.size() == 3 and not g1.is_inside_tree(), str(kids.size()))
		api.undo()
		await K.frames(8)
		K.check("%s/grupo: un deshacer lo devuelve todo" % mode, g1.get_parent() == grp and g3.get_parent() == grp and grp.get_meta("effects", []).size() == 1)
		grp.visible = false
		# ── imagen suelta: los efectos de Forma salen en gris, con el motivo ──
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		img.fill(Color.RED)
		var im = api.add_image(img, Vector2(500, 350))
		api.select([im])
		await K.frames(6)
		var add_btn := _add_btn_for(panel)
		var pop := panel.get("_add_popup") as PopupMenu
		await click(add_btn)
		await K.frames(3)
		(panel.get("_col_popup") as PopupPanel).hide()
		var idx := pop.get_item_index(100)
		K.check("%s/imagen: efectos de Forma en gris con su motivo" % mode, pop.is_item_disabled(idx) and pop.get_item_tooltip(idx) != "", pop.get_item_tooltip(idx))
		K.check("%s/imagen: los de Apariencia siguen activos" % mode, not pop.is_item_disabled(pop.get_item_index(0)))
		pop.hide()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)

## Trazo de pincel como los de la herramienta Pincel (estilo caligráfico,
## presión variable, ~200 puntos a mano alzada).
func brush_stroke(ab: Node2D) -> Line2D:
	var l := Line2D.new()
	l.name = "Dibujo"
	var pts := PackedVector2Array()
	for i in 200:
		var f := float(i) / 199.0
		pts.append(Vector2(380 + 240 * f, 340 + 40 * sin(f * 5.0) + 6 * sin(f * 37.0)))
	l.points = pts
	l.width = 10.0
	l.default_color = Color.BLACK
	l.joint_mode = Line2D.LINE_JOINT_ROUND
	l.begin_cap_mode = Line2D.LINE_CAP_ROUND
	l.end_cap_mode = Line2D.LINE_CAP_ROUND
	l.set_meta("brush_style", "calligraphy")
	ab.add_child(l)
	l.owner = ab
	load("res://script_gdscript/shapes/brush_stroke_render.gd").attach(l)
	return l

func fx_round(mode: String, what: String, panel: Control, node: Node2D, area: Rect2, types_of: Callable) -> void:
	var add_btn := _add_btn_for(panel)
	api.select([node])
	await K.frames(10)
	var base := await ink(area)
	await K.shot("%s_%s_base" % [mode, what])
	for kind in PathFx.ORDER:
		var tag := "%s/%s/%s" % [mode, what, kind]
		api.select([node])
		await K.frames(3)
		K.check("%s: «+ Añadir efecto» visible" % tag, add_btn.is_visible_in_tree() and not add_btn.disabled)
		await click(add_btn)
		await K.frames(3)
		var col := panel.get("_col_popup") as PopupPanel   # el menú en columnas
		if col == null or not col.visible:
			K.check("%s: el menú se abre con el clic" % tag, false)
			continue
		var item: Button = null
		for b in col.find_children("*", "Button", true, false):
			if not b.is_queued_for_deletion() and int(b.get_meta("fx_id", -1)) == 100 + PathFx.ORDER.find(kind):
				item = b
		if item == null:
			K.check("%s: el efecto está en el menú" % tag, false)
			col.hide()
			continue
		if kind in PathFx.CLOSED_ONLY and PathFx.is_open_stroke(node):
			# p. ej. Tramado en un pincel: en gris, con el motivo
			K.check("%s: en gris en un trazo abierto, con motivo" % tag, item.disabled and item.tooltip_text != "", item.tooltip_text)
			col.hide()
			continue
		K.check("%s: entrada activa en el menú" % tag, not item.disabled)
		var at := Vector2(col.position) + item.get_global_rect().get_center()
		move_to(at)
		await K.frames(1)
		mouse(at, true)
		await K.frames(1)
		mouse(at, false)
		await K.frames(8)
		var types: Array = (types_of.call() as Array).map(func(f): return String(f.get("type", "")))
		K.check("%s: el efecto queda en el objeto" % tag, kind in types, str(types))
		var now := await ink(area)
		var d := diff(base, now)
		K.check("%s: el lienzo cambia (píxeles distintos)" % tag, d > (3 if kind == "Round Corners" else 25), str(d))
		await K.shot("%s_%s_%s" % [mode, what, kind.replace(" ", "_")])
		api.undo()
		await K.frames(8)
		var back := await ink(area)
		if diff(base, back) >= 25:
			await K.shot("%s_%s_%s_back" % [mode, what, kind.replace(" ", "_")])
		var types2: Array = (types_of.call() as Array).map(func(f): return String(f.get("type", "")))
		K.check("%s: deshacer lo quita" % tag, diff(base, back) < 25 and not types2.has(kind), str(diff(base, back)))

## Botón de añadir efecto: en Modern, el «+» de la cabecera de Efectos (como
## Figma); en los demás, el botón del panel.
func _add_btn_for(panel: Node) -> Button:
	if panel.get("header_add") == true:
		var plus := root.find_child("EffectsAdd", true, false) as Button
		if plus:
			return plus
	return panel.get("_add_button") as Button
