## EDICIÓN DE TRAZADOS con la interfaz real (Modern y Smart):
##  · botones Cuchillo, Tijeras y Borrador vectorial en la barra, con icono;
##  · CUCHILLO: arrastrar con el ratón por encima de un rectángulo lo parte en
##    dos piezas con el mismo color; un deshacer lo devuelve entero;
##  · TIJERAS: clic sobre el borde de un trazado abierto lo corta en dos;
##  · BORRADOR: arrastrar por el centro de una figura la parte (zona quitada);
##    [ y ] cambian el grosor;
##  · menú contextual: «Contornear trazo» y «Expandir efectos de forma».
extends SceneTree

const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")
const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _ev_btn(sp: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = sp
	ev.global_position = sp
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func _ev_move(sp: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = sp
	mm.global_position = sp
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(mm)

func sp_of(world: Vector2) -> Vector2:
	return K.canvas.get_viewport().get_canvas_transform() * world

func drag(a_world: Vector2, b_world: Vector2, steps := 16) -> void:
	var a := sp_of(a_world)
	var b := sp_of(b_world)
	_ev_move(a, false)
	await K.frames(1)
	_ev_btn(a, true)
	await K.frames(1)
	for i in range(1, steps + 1):
		_ev_move(a.lerp(b, float(i) / steps), true)
		await K.frames(1)
	_ev_btn(b, false)
	await K.frames(4)

func click_at(world: Vector2) -> void:
	var p := sp_of(world)
	_ev_move(p, false)
	await K.frames(2)
	_ev_btn(p, true)
	await K.frames(1)
	_ev_btn(p, false)
	await K.frames(4)

func key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await K.frames(2)

## Cuchillo y Tijeras viven en el panel «Bézier y nodos»; el Borrador
## vectorial, en el panel Pincel (ya no sueltos en la barra).
func press_tool(mode: String, tool_id: String) -> bool:
	var panel := "brush" if tool_id == "vector_eraser" else "bezier"
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", panel)
	await K.frames(6)
	var btn: Button = null
	for b in root.find_children("Tool_" + tool_id, "Button", true, false):
		if (b as Control).is_visible_in_tree():
			btn = b
	if btn == null:
		K.check("%s: botón %s en el panel %s" % [mode, tool_id, panel], false)
		return false
	K.check("%s: botón %s con icono en el panel %s" % [mode, tool_id, panel], btn.icon != null)
	btn.pressed.emit()
	await K.frames(4)
	return true

func pieces_named(ab: Node, prefix: String) -> Array:
	return ab.get_children().filter(func(c): return String(c.name).begins_with(prefix) and PathCut.editable(c))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://path_edit_tools")
	for mode in ["modern", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var hm = root.get_node("HistoryManager")
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Edición " + mode, Color.WHITE)
		await K.look_at(ab, 0.8)
		# ── CUCHILLO ──
		var r = api.add_rect(Vector2(250, 250), Vector2(240, 140), 0.0, "Pan")
		r.fill_color = Color(0.85, 0.55, 0.2)
		api.select([])
		hm.clear()
		if await press_tool(mode, "knife"):
			K.check("%s: herramienta Cuchillo activa" % mode, K.canvas.current_tool and K.canvas.current_tool.get_class_name() == "KnifeTool")
			await drag(ab.to_global(Vector2(250, 120)), ab.to_global(Vector2(250, 380)))
			var cut := pieces_named(ab, "Pan")
			K.check("%s: el cuchillo parte el rectángulo en dos" % mode, cut.size() == 2 and r.get_parent() == null, str(cut.size()))
			K.check("%s: las piezas conservan el color" % mode, cut.size() == 2 and cut.all(func(c): return (c.fill_color as Color).is_equal_approx(r.fill_color)))
			await K.shot("%s_cuchillo" % mode)
			api.undo()
			await K.frames(3)
			K.check("%s: deshacer devuelve el rectángulo entero" % mode, r.get_parent() == ab and pieces_named(ab, "Pan").size() == 1)
		# ── TIJERAS ──
		var line = api.add_path(PackedVector2Array([Vector2(100, 600), Vector2(700, 600)]), false, "Cable")
		line.stroke_width = 4.0
		api.select([])
		if await press_tool(mode, "scissors"):
			await click_at(ab.to_global(Vector2(400, 601)))
			var parts := pieces_named(ab, "Cable")
			K.check("%s: las tijeras cortan la línea en dos" % mode, parts.size() == 2 and line.get_parent() == null, str(parts.size()))
		# ── BORRADOR ──
		# a la izquierda: en Smart el panel Pincel (con el borrador) flota a la derecha
		var e = api.add_rect(Vector2(600, 250), Vector2(200, 200), 0.0, "Muro")
		e.fill_color = Color(0.3, 0.5, 0.9)
		api.select([])
		if await press_tool(mode, "vector_eraser"):
			var t0 = K.canvas.current_tool
			var w0: float = t0.eraser_width
			await key(KEY_BRACKETRIGHT)
			K.check("%s: ] aumenta el grosor del borrador" % mode, t0.eraser_width > w0)
			await drag(ab.to_global(Vector2(600, 120)), ab.to_global(Vector2(600, 380)))
			var walls := pieces_named(ab, "Muro")
			K.check("%s: el borrador parte la figura en dos" % mode, walls.size() == 2 and e.get_parent() == null, str(walls.size()))
			await K.shot("%s_borrador" % mode)
		# Esc vuelve a Mover
		await key(KEY_ESCAPE)
		K.check("%s: Esc vuelve a Mover" % mode, K.canvas.current_tool and K.canvas.current_tool.get_class_name() == "MoveTool")
		# ── menú contextual: Contornear trazo ──
		var o = api.add_ellipse(Vector2(250, 500), Vector2(120, 80))
		o.stroke_width = 8.0
		o.fill_color = Color(0.9, 0.9, 0.2)
		api.select([o])
		await K.frames(3)
		var host := current_scene
		K.check("%s: «Contornear trazo» disponible en el menú" % mode, CMA.can_outline_stroke(host))
		CMA.execute("outline_stroke", host)
		await K.frames(4)
		var sel: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s: contornear crea relleno + trazo como figuras" % mode, sel.size() == 1 and sel[0].get_child_count() == 2 and o.get_parent() == null, str(sel))
		# Expandir efectos de forma desde el menú
		var m = api.add_rect(Vector2(700, 300), Vector2(50, 50), 0.0, "Rep")
		api.add_path_effect(m, "Radial Repeat", {"copies": 5, "radius": 40.0})
		api.select([m])
		await K.frames(3)
		K.check("%s: «Expandir efectos de forma» disponible" % mode, CMA.has_shape_fx(host))
		CMA.execute("expand_shape_fx", host)
		await K.frames(4)
		var sel2: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s: expandir desde el menú da 5 piezas" % mode, sel2.size() == 1 and sel2[0].get_child_count() == 5, str(sel2))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
