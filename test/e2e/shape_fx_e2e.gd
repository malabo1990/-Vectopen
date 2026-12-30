## EFECTOS DE FORMA en el panel Efectos (efectos de trazado en vivo), con la
## interfaz REAL en Modern, Pro y Smart:
##  · «+ Añadir efecto» muestra los grupos Forma y Apariencia, cada efecto con
##    su icono; la tarjeta lleva el icono y el botón «Expandir»;
##  · el efecto cambia la forma: la caja de selección, el clic sobre una copia,
##    el dibujo (píxeles) y la exportación SVG siguen la forma resultante;
##  · editar un valor en la tarjeta, apagarlo, deshacer / rehacer;
##  · Expandir → trazados normales (un deshacer lo devuelve);
##  · guardar y abrir conserva los efectos;
##  · todos los efectos, uno a uno, en figura, elipse, estrella y trazado abierto;
##  · rendimiento: 150 figuras con repetición radial de 12 copias.
extends SceneTree

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const FxIcons = preload("res://script_gdscript/ui/panels/effects/fx_icons.gd")

var K
var api
var hm

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

# ── ayudas de interfaz ───────────────────────────────────────────────────────
func mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func move_to(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)

## Como un usuario: desplazar TODOS los contenedores (lista de efectos e
## inspector) hasta que el control se vea.
func reveal(c: Control) -> void:
	var sc: Node = c.get_parent()
	while sc:
		if sc is ScrollContainer:
			(sc as ScrollContainer).ensure_control_visible(c)
		sc = sc.get_parent()
	await K.frames(3)

func click(c: Control) -> void:
	await reveal(c)
	var p := c.get_global_rect().get_center()
	move_to(p)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(3)

func click_canvas(world: Vector2) -> void:
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * world
	move_to(sp)
	await K.frames(1)
	mouse(sp, true)
	await K.frames(2)
	mouse(sp, false)
	await K.frames(4)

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
		var ge := root.get_node("GlobalEvents")
		if fx_panel() == null:
			ge.emit_safe("request_floating_panel", "panel__effects")
	await K.frames(8)
	return fx_panel()

func gbox(n: Node2D) -> Rect2:
	return K.canvas.current_tool._global_rect(n) if K.canvas.current_tool and K.canvas.current_tool.has_method("_global_rect") else Rect2()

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
		K.check("fila %s existe" % key, false)
		return
	f.set_value_no_signal(v)
	f.value_changed.emit(v)

func add_from_menu(panel: Control, kind: String) -> void:
	var add_btn := panel.get("_add_button") as Button
	await click(add_btn)
	var pop := panel.get("_add_popup") as PopupMenu
	await K.frames(2)
	var id := 100 + PathFx.ORDER.find(kind) if PathFx.is_shape_fx(kind) else int(panel.EFFECT_ORDER.find(kind))
	pop.id_pressed.emit(id)
	pop.hide()
	var cols = panel.get("_col_popup")   # el menú en columnas: abierto taparía los botones
	if cols and cols.visible:
		cols.hide()
	await K.frames(4)

func wait_commit() -> void:
	await create_timer(0.7).timeout
	await K.frames(3)

func shape_types(n: Node) -> Array:
	return (n.get("effects") as Array).map(func(f): return String(f.get("type", "")))

# ── prueba ───────────────────────────────────────────────────────────────────
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://shape_fx")
	var errors0 := 0
	for mode in ["modern", "professional", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		hm = root.get_node("HistoryManager")
		var ab: Node2D = await K.artboard(Vector2(1400, 900), "FX " + mode, Color.WHITE)
		await K.look_at(ab, 0.8)
		var r = api.add_rect(Vector2(200, 200), Vector2(100, 60), 0.0, "Base")
		r.fill_color = Color(0.2, 0.35, 0.9)
		K.canvas.switch_tool("move")
		api.select([r])
		await K.frames(6)
		var panel := await open_fx(mode)
		K.check("%s: panel Efectos visible con la figura seleccionada" % mode, panel != null)
		if panel == null:
			continue
		# ── menú con grupos e iconos ──
		var pop := panel.get("_add_popup") as PopupMenu
		var n_shape := 0
		var n_icons := 0
		var seps := 0
		for i in pop.item_count:
			if pop.is_item_separator(i):
				seps += 1
				continue
			if pop.get_item_id(i) >= 100 and pop.get_item_id(i) < 900:   # 900+ = Fusión, envolvente… (Objetos)
				n_shape += 1
			if pop.get_item_icon(i) != null:
				n_icons += 1
		K.check("%s: menú con todos los efectos de Forma" % mode, n_shape == PathFx.ORDER.size(), str(n_shape))
		K.check("%s: menú en tres grupos (Forma / Apariencia / Objetos)" % mode, seps == 3, str(seps))
		K.check("%s: cada efecto del menú con su icono" % mode, n_icons == pop.item_count - seps, "%d/%d" % [n_icons, pop.item_count - seps])
		# ── añadir Repetición en cuadrícula desde el menú ──
		var b0 := gbox(r)
		await add_from_menu(panel, "Grid Repeat")
		K.check("%s: el efecto se añade a la figura" % mode, "Grid Repeat" in shape_types(r), str(shape_types(r)))
		await K.frames(4)
		var b1 := gbox(r)
		var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
		K.check("%s: la caja de selección sigue la forma (3 columnas)" % mode, b1.size.x > b0.size.x * 2.5, "%s → %s" % [b0.size, b1.size])
		var card := card_of(panel, "Grid Repeat")
		K.check("%s: tarjeta con su icono" % mode, card != null and (card.find_child("Enabled", true, false) as Button).icon != null)
		K.check("%s: tarjeta con «Expandir»" % mode, card != null and card.find_child("Expand", true, false) != null)
		K.check("%s: tarjeta con el nombre en español" % mode, card != null and (card.find_child("Enabled", true, false) as Button).text == "Repetición en cuadrícula", (card.find_child("Enabled", true, false) as Button).text if card else "")
		# clic real sobre la TERCERA copia: selecciona la figura
		api.select([])
		await K.frames(3)
		var third := Vector2(r.global_position.x + 2 * (100 + 10), r.global_position.y)
		await click_canvas(third)
		var sel: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s: clic sobre una copia selecciona la figura" % mode, sel.has(r), str(sel))
		api.select([r])
		await K.frames(6)
		panel = fx_panel()
		card = card_of(panel, "Grid Repeat") if panel else null
		# ── editar un valor en la tarjeta (en vivo + un deshacer) ──
		if card:
			set_card_value(card, "cols", 5)
			await K.frames(4)
			var b2 := gbox(r)
			K.check("%s: 5 columnas desde la tarjeta" % mode, b2.size.x > b1.size.x * 1.5, "%s → %s" % [b1.size, b2.size])
			await wait_commit()
			api.undo()
			await K.frames(6)
			K.check("%s: deshacer vuelve a 3 columnas" % mode, absf(gbox(r).size.x - b1.size.x) < 2.0, "%s" % gbox(r).size)
			api.redo()
			await K.frames(6)
			K.check("%s: rehacer, 5 otra vez" % mode, absf(gbox(r).size.x - b2.size.x) < 2.0)
			# apagar el efecto con su casilla
			panel = fx_panel()
			card = card_of(panel, "Grid Repeat")
			var en := card.find_child("Enabled", true, false) as Button
			en.button_pressed = false
			en.toggled.emit(false)
			await wait_commit()
			K.check("%s: apagado, la forma vuelve a la original" % mode, absf(gbox(r).size.x - b0.size.x) < 2.0, "%s" % gbox(r).size)
			en.button_pressed = true
			en.toggled.emit(true)
			await wait_commit()
		# ── sombra (apariencia) junto a un efecto de forma ──
		await add_from_menu(fx_panel(), "Drop Shadow")
		K.check("%s: forma + apariencia en la misma lista" % mode, shape_types(r).has("Drop Shadow") and shape_types(r).has("Grid Repeat"))
		# añadir otro de forma: va con los de forma, antes de la sombra
		await add_from_menu(fx_panel(), "Offset Path")
		var tt := shape_types(r)
		K.check("%s: los de forma quedan juntos arriba" % mode, tt.find("Offset Path") < tt.find("Drop Shadow"), str(tt))
		# 2 px: las copias (separadas 10) siguen sueltas (con 10 se unirían)
		var oc := card_of(fx_panel(), "Offset Path")
		if oc:
			set_card_value(oc, "distance", 2.0)
			await wait_commit()
		await K.frames(6)
		await K.shot("%s_forma_y_sombra" % mode)
		# píxeles: la última copia se pinta
		var img := root.get_texture().get_image()
		var last_world := Vector2(r.global_position.x + 4 * 110, r.global_position.y)
		var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * last_world
		var px := img.get_pixelv(Vector2i(sp))
		K.check("%s: la quinta copia se ve en pantalla" % mode, px.b > 0.6 and px.r < 0.5, str(px))
		# ── exportar SVG: la forma resultante ──
		var VE = load("res://script_gdscript/system/vector_export.gd")
		var data: Dictionary = VE.collect(ab)
		var subs := 0
		for it in data["items"]:
			if it.has("subs") and (it["subs"] as Array).size() > subs:
				subs = (it["subs"] as Array).size()
		K.check("%s: exportar saca las copias (≥ 4 contornos)" % mode, subs >= 4, str(subs))
		# ── Expandir ──
		panel = fx_panel()
		card = card_of(panel, "Grid Repeat") if panel else null
		var n_before: int = ab.get_child_count()
		if card:
			var exb := card.find_child("Expand", true, false) as Control
			await reveal(exb)
			await K.shot("%s_tarjeta_expandir" % mode)
			var vis := root.get_visible_rect().encloses(exb.get_global_rect())
			var clip_ok := true
			var a: Node = exb.get_parent()
			while a is Control:
				if (a as Control).clip_contents and not (a as Control).get_global_rect().grow(1).encloses(exb.get_global_rect()):
					clip_ok = false
				a = a.get_parent()
			K.check("%s: «Expandir» se ve entero (sin recortar)" % mode, vis and clip_ok, "%s" % exb.get_global_rect())
			await click(exb)
			await K.frames(6)
			var sel2: Array = root.get_node("SelectionManager").get_selected()
			var g: Node = sel2[0] if sel2.size() == 1 else null
			K.check("%s: Expandir crea un grupo con las piezas" % mode, g != null and g.get_child_count() >= 2 and r.get_parent() == null, "%s %d" % [sel2, g.get_child_count() if g else -1])
			if g and g.get_child_count() > 0:
				var keeps := true
				for ch in g.get_children():
					if ch is VectorPath and PathFx.has_any(ch.effects):
						keeps = false
				K.check("%s: las piezas ya no tienen efectos de forma (conservan la sombra)" % mode, keeps and (g.get_child(0).effects as Array).size() == 1, str(g.get_child(0).effects))
			api.undo()
			await K.frames(6)
			K.check("%s: deshacer Expandir devuelve la figura con sus efectos" % mode, r.get_parent() == ab and "Grid Repeat" in shape_types(r) and ab.get_child_count() == n_before)
		# ── guardar y abrir ──
		if mode == "modern":
			var reloaded: Array = await K.save_reload("shape_fx")
			var found := false
			for ch in K.cont.find_children("*", "Node2D", true, false):
				if "effects" in ch and PathFx.has_any(ch.effects):
					found = true
					K.check("guardar y abrir: los efectos de forma siguen", "Grid Repeat" in shape_types(ch) and "Offset Path" in shape_types(ch))
					break
			K.check("guardar y abrir: hay una figura con efectos de forma", found)
	# ── todos los efectos uno a uno, en varias figuras (Modern) ──
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab2: Node2D = await K.artboard(Vector2(2600, 1400), "Todos", Color.WHITE)
	await K.look_at(ab2, 0.45)
	var col := 0
	for kind in PathFx.ORDER:
		var x := 120 + col * 200
		var targets: Array = [
			api.add_rect(Vector2(x, 150), Vector2(90, 60), 0.0, kind + " R"),
			api.add_ellipse(Vector2(x, 350), Vector2(90, 70)),
			api.add_star(Vector2(x, 550), 45, 5),
			api.add_path(PackedVector2Array([Vector2(x - 50, 750), Vector2(x, 700), Vector2(x + 50, 760)]), false, kind + " L"),
		]
		for t in targets:
			t.set("stroke_width", 3.0)
			var before: Rect2 = PathFx.local_bounds(t)
			var base_geo: Array = t.get_evaluated_geometry()
			K.check("%s: se añade a %s" % [kind, t.get_class()], api.add_path_effect(t, kind))
			var eff: Array = PathFx.effective_geometry(t)
			var changed: bool = eff.size() != base_geo.size() or (eff.size() > 0 and base_geo.size() > 0 and eff[0] != base_geo[0])
			if kind == "Round Corners" and String(t.name).begins_with("Elipse"):
				continue   # una elipse no tiene esquinas que redondear
			if kind in PathFx.CLOSED_ONLY and PathFx.is_open_stroke(t):
				K.check("%s no toca el trazo abierto %s" % [kind, t.name], not changed)
			else:
				K.check("%s cambia la forma de %s" % [kind, t.name], changed, "%d anillos" % eff.size())
		col += 1
	await K.frames(10)
	await K.shot("todos_los_efectos")
	# ── rendimiento ──
	var ab3: Node2D = await K.artboard(Vector2(3000, 2000), "Rendimiento", Color.WHITE)
	await K.look_at(ab3, 0.3)
	for i in 150:
		var s = api.add_ellipse(Vector2(100 + (i % 15) * 190, 100 + int(i / 15) * 190), Vector2(30, 20))
		api.add_path_effect(s, "Radial Repeat", {"copies": 12, "radius": 40.0})
	root.get_node("HistoryManager").clear()
	await K.frames(10)
	var ms: float = await K.frame_ms("radial_150x12", 30)
	K.check("150 figuras × 12 copias: < 50 ms por fotograma", ms < 50.0, "%.1f ms" % ms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
