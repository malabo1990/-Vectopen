# =============================================================================
# DIRECTOR DE EFECTOS: herramienta de la barra (clic real); botón flotante
# «+ Sombra»; arrastrar el tirador de la sombra (desplazamiento) y el del
# desenfoque; «+ Contorno» y su grosor; deshacer. Todo con el ratón.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func btn(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func click(at: Vector2) -> void:
	await move(at, false)
	await btn(at, true)
	await btn(at, false)
	await K.frames(4)

func drag(a: Vector2, b: Vector2) -> void:
	await move(a, false)
	await btn(a, true)
	for i in range(1, 11):
		await move(a.lerp(b, i / 10.0), true)
	await btn(b, false)
	await K.frames(4)

func fx_of(n, t: String) -> Dictionary:
	for f in n.effects:
		if f is Dictionary and String(f.get("type", "")) == t:
			return f
	return {}

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://fx_director")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Efectos", Color(0.97, 0.97, 0.98))
	await K.look_at(ab, 0.8)
	var r = api.add_rect(Vector2(450, 300), Vector2(260, 180), 24.0, "Tarjeta")
	api.set_props(r, {"fill_color": Color("#4299e1"), "stroke_width": 0.0})
	api.select([r])
	await K.frames(3)
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	var b: Button = tb.find_child("Tool_fx", true, false)
	K.check("la barra tiene el Director de efectos", b != null)
	await click(b.get_global_rect().get_center())
	var tool = K.canvas.current_tool
	K.check("activa la herramienta y conserva la figura", tool.get_script().resource_path.ends_with("FxDirectorTool.gd") and tool.target() == r)
	for i in 3:
		await process_frame
	K.check("se ven los botones flotantes (+ Sombra…)", tool._chip_rects.size() >= 4, str(tool._chip_rects.size()))
	await K.shot("botones")
	var chip: Rect2 = tool._chip_rects[0][0]
	await click(chip.get_center())
	K.check("«+ Sombra» añade la sombra", not fx_of(r, "Drop Shadow").is_empty())
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var hs: Dictionary = tool.handles(r)
	var hpos: Vector2 = vp * (hs["shadow"][0] as Vector2)
	await drag(hpos, hpos + Vector2(40, 30))
	var f := fx_of(r, "Drop Shadow")
	K.check("arrastrar el tirador mueve la sombra", float(f["offset_x"]) > 40.0 and float(f["offset_y"]) > 30.0, "%s, %s" % [f["offset_x"], f["offset_y"]])
	hs = tool.handles(r)
	var bpos: Vector2 = vp * (hs["shadow_blur"][0] as Vector2)
	await drag(bpos, bpos + Vector2(30, 0))
	f = fx_of(r, "Drop Shadow")
	K.check("el anillo cambia el desenfoque", float(f["blur"]) > 20.0, str(f["blur"]))
	await K.shot("sombra")
	api.undo()
	await K.frames(3)
	K.check("Ctrl+Z deshace el desenfoque", float(fx_of(r, "Drop Shadow")["blur"]) < 20.0)
	# contorno
	var oc: Rect2 = Rect2()
	for cr in tool._chip_rects:
		if String(cr[1]) == "Outline":
			oc = cr[0]
	await click(oc.get_center())
	K.check("«+ Contorno» añade el contorno", not fx_of(r, "Outline").is_empty())
	hs = tool.handles(r)
	var opos: Vector2 = vp * (hs["outline"][0] as Vector2)
	await drag(opos, opos + Vector2(12, 0))
	K.check("el tirador ensancha el contorno", float(fx_of(r, "Outline")["width"]) > 8.0, str(fx_of(r, "Outline")["width"]))
	await K.shot("contorno")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
