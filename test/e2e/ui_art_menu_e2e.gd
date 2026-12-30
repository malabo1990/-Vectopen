## ARTE PROCEDURAL: clic derecho REAL sobre el dibujo → tarjeta con sus
## medidas y acciones; otra semilla, abrir el panel, en imagen y en trazados.
extends SceneTree
var K
var A
func _init() -> void:
	_run.call_deferred()
	create_timer(50.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func right_click(gm: Vector2) -> void:
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * gm
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(2)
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
	await K.frames(4)
func card() -> Control:
	return root.find_child("QuickAccessCard", true, false) as Control

func click(c: Control) -> void:
	var p := c.get_global_rect().get_center()
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)
	await K.frames(2)
	for pressed in [true, false]:
		var b := InputEventMouseButton.new()
		b.position = p
		b.global_position = p
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(b)
		await K.frames(2)
	await K.frames(5)

func action(id: String) -> Control:
	for b in card().find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and (String(b.name).ends_with(id) or String(b.get_meta("action", "")) == id or String(b.get_meta("id", "")) == id):
			return b
	return null

## Modern y Pro: su propio menú, con las cuatro entradas; «En trazados» de verdad.
func other_menu(mode: String, g) -> void:
	await K.shot(mode + "_1_menu")
	var want := ["Arte procedural…", "Otra semilla al azar", "Convertir en trazados", "Convertir en imagen"]
	var found: Array = []
	var pick: Array = []
	for m in root.find_children("*", "PopupMenu", true, false):
		if m.visible:
			for i in m.item_count:
				if m.get_item_text(i) in want.map(func(t): return tr(t)):
					found.append(m.get_item_text(i))
					if m.get_item_text(i) == tr(want[2]):
						pick = [m, i]
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			for c in [b] + b.find_children("*", "Label", true, false):
				if String(c.get("text")) in want.map(func(t): return tr(t)):
					found.append(c.text)
					if c.text == tr(want[2]):
						pick = [b]
	K.check("menú con las cuatro entradas", found.size() == 4, str(found))
	if pick.size() == 2:
		pick[0].id_pressed.emit(pick[0].get_item_id(pick[1]))
	elif pick.size() == 1:
		await click(pick[0])
	await K.frames(6)
	K.check("en trazados", not A.is_art(g) and g.get_child_count() == 6)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://art_menu")
	A = load("res://script_gdscript/shapes/art_object.gd")
	var mode := OS.get_environment("FORCE_MODE") if OS.get_environment("FORCE_MODE") != "" else "smart"
	K.check("arranque", await K.boot(mode))
	var a = K.api
	var sm = root.get_node("SelectionManager")
	var ab = await K.artboard(Vector2(1000, 700), "Menú")
	await K.look_at(ab, 0.6)
	var c0 = a.add_circle(Vector2(400, 350), 180.0) if a.has_method("add_circle") else a.add_ellipse(Vector2(400, 350), Vector2(360, 360))
	var g = a.make_art("voronoi", c0)
	a.select([])
	await K.frames(4)
	var at: Vector2 = ab.global_position + Vector2(400, 350)
	await right_click(at)
	K.check("clic derecho: elige el dibujo entero", sm.get_active() == g, str(sm.get_active()))
	if mode != "smart":
		await other_menu(mode, g)
		return
	var cd := card()
	K.check("tarjeta abierta", cd != null and cd.is_visible_in_tree())
	await K.shot(mode + "_1_tarjeta")
	if cd == null:
		quit(1)
		return
	print("INFO botones: ", cd.find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree()).map(func(b): return String(b.name)))
	var s0 := int(A.params(g)["seed"])
	var b := action("art_random")
	K.check("acción «Otra semilla»", b != null)
	if b:
		await click(b)
		K.check("cambia la semilla", int(A.params(g)["seed"]) != s0)
		K.hm.undo()
		await K.frames(4)
		K.check("con su deshacer", int(A.params(g)["seed"]) == s0)
	await right_click(at)
	b = action("art_panel")
	if b:
		await click(b)
	await K.frames(8)
	var PP = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd")
	K.check("«Arte procedural…» abre el panel en su pestaña", get_nodes_in_group(PP.GROUP).any(func(p): return p.is_visible_in_tree() and p._tab == "art" and p._art.is_visible_in_tree()))
	await K.shot(mode + "_2_panel")
	a.select([g])
	await K.frames(2)
	await right_click(at)
	b = action("expand_art")
	if b:
		await click(b)
	K.check("en trazados", not A.is_art(g) and g.get_child_count() == 6)
	K.hm.undo()
	await K.frames(4)
	await right_click(at)
	b = action("art_to_image")
	if b:
		await click(b)
	K.check("en imagen", g.get_parent() == null and sm.get_active() is Sprite2D, str(sm.get_active()))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)
