# =============================================================================
# INSPECTOR MODERN: módulos plegables. Clic en el título (Diseño, Relleno…)
# los pliega / despliega; siguen plegados al cambiar de selección; se
# recuerdan (y la prueba deja la configuración del usuario como estaba).
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
func click(c: Control) -> void:
	var at := c.get_global_rect().position + Vector2(30, c.size.y * 0.5)
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	_send(mm)
	await process_frame
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		_send(e)
		await process_frame
	await K.frames(4)
func head_of(di: Node, key: String) -> Control:
	for n in di.find_children("*", "", true, false):
		if n is Control and n.get_meta("_collapse_key", "") == key:
			return n
	return null
func _run() -> void:
	var LS = load("res://script_gdscript/ui/panels/layers_settings.gd")
	var cfg0 := ConfigFile.new()
	cfg0.load(LS.CFG)
	var prev = cfg0.get_value("panel", "inspector_collapsed", null)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://inspector_collapse")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	await K.artboard(Vector2(900, 600), "C", Color.WHITE)
	var a: Node2D = api.add_rect(Vector2(200, 200), Vector2(120, 90))
	var b: Node2D = api.add_star(Vector2(500, 300), 60.0)
	api.select([a])
	await K.frames(12)
	var di: Control = root.find_child("DockedInspector", true, false)
	var hd := head_of(di, "design")
	var hf := head_of(di, "fill")
	K.check("Diseño y Relleno tienen cabecera plegable", hd != null and hf != null)
	var tp: Control = di.find_child("DockedTransformPanel", true, false)
	var x_field: Control = tp._fields["pos_x"]
	K.check("desplegado: X visible", x_field.is_visible_in_tree())
	di.find_children("*", "ScrollContainer", true, false)[0].ensure_control_visible(hd)
	await K.frames(3)
	await click(hd)
	K.check("clic en «Diseño» lo pliega (X oculto)", not x_field.is_visible_in_tree())
	K.check("…con la flecha ▸", bool(hd.get_node("CollapseArrow").get_meta("collapsed", false)))
	di.find_children("*", "ScrollContainer", true, false)[0].ensure_control_visible(hf)
	await K.frames(3)
	await click(hf)
	var hex_row: Control = di.sec_fill.get_child(1)
	K.check("clic en «Relleno» lo pliega", not hex_row.is_visible_in_tree())
	api.select([b])
	await K.frames(12)
	K.check("otra selección: siguen plegados", not x_field.is_visible_in_tree() and not hex_row.is_visible_in_tree())
	await K.shot("plegados")
	var cfg := ConfigFile.new()
	cfg.load(LS.CFG)
	var saved = cfg.get_value("panel", "inspector_collapsed", {})
	K.check("se recuerda (configuración)", saved is Dictionary and saved.has("design") and saved.has("fill"))
	await click(hd)
	await click(hf)
	await K.frames(6)
	K.check("clic otra vez: se despliegan", x_field.is_visible_in_tree() and hex_row.is_visible_in_tree())
	# dejar la configuración del usuario como estaba
	var cfg2 := ConfigFile.new()
	cfg2.load(LS.CFG)
	if prev == null:
		if cfg2.has_section_key("panel", "inspector_collapsed"):
			cfg2.erase_section_key("panel", "inspector_collapsed")
	else:
		cfg2.set_value("panel", "inspector_collapsed", prev)
	cfg2.save(LS.CFG)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
