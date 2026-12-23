# =============================================================================
# SELECTOR RÁPIDO DE MÁSCARA en Capas (0.2.6): con una figura DENTRO de otra,
# el botón de máscara de la fila o el clic derecho abren tres fichas:
# Relleno · Trazo · Relleno y trazo. Se comprueba el recorte en píxeles, el
# deshacer, y un TRAZO DE PINCEL como máscara (antes no recortaba nada).
# =============================================================================
extends SceneTree

var K
var api
var ls

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.pressure = 0.9 if held else 0.0
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func btn(at: Vector2, down: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = at
	mb.global_position = at
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = down
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(mb)
	await process_frame

func px(n: Node2D, local: Vector2) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p: Vector2 = K.canvas.get_viewport().get_canvas_transform() * n.to_global(local)
	return img.get_pixelv(Vector2i(p))

func is_red(c: Color) -> bool:
	return c.r > 0.75 and c.g < 0.4 and c.b < 0.4

func picker() -> Node:
	await K.frames(4)
	return root.get_node_or_null("MaskPicker")

## Posición en pantalla del botón de máscara (id 3) de la fila de `n`.
func clip_btn_pos(n: Node) -> Vector2:
	var tree: Tree = ls.get("layer_tree")
	var it := item_of(n)
	tree.scroll_to_item(it)
	var r: Rect2 = tree.get_item_area_rect(it)
	var y := r.get_center().y - tree.get_scroll().y
	for x in range(int(tree.size.x) - 2, 0, -1):
		if tree.get_button_id_at_position(Vector2(x, y)) == 3:
			return tree.get_global_rect().position + Vector2(x - 6, y)
	return Vector2(-1, -1)

func click_at(at: Vector2, button: int) -> void:
	await move(at, false)
	for down in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.position = at
		mb.global_position = at
		mb.button_index = button
		mb.pressed = down
		mb.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) if down else 0
		_send(mb)
		await process_frame
	await K.frames(4)

func item_of(n: Node) -> TreeItem:
	return ls.get("_node_to_item_map").get(n)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://layers_mask_picker")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	ls = root.find_child("LayersSystem", true, false)
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Capas máscara", Color.WHITE)
	await K.look_at(ab, 0.8)
	var frame = api.add_rect(Vector2(500, 350), Vector2(400, 300), 0.0, "Marco")
	api.set_props(frame, {"fill_color": Color(0.2, 0.6, 1.0), "stroke_width": 60.0, "stroke_color": Color.BLACK})
	var content = api.add_rect(Vector2(500, 350), Vector2(800, 560), 0.0, "Foto")
	api.set_props(content, {"fill_color": Color(0.9, 0.1, 0.1), "stroke_width": 0.0})
	await K.frames(4)
	content.reparent(frame, true)    # como arrastrar la capa dentro de otra
	ls._marcar_arbol_sucio()
	await K.frames(10)
	var it := item_of(frame)
	K.check("la figura con un hijo tiene fila en Capas", it != null)
	var MM = load("res://script_gdscript/shapes/mask_mode.gd")
	# 0) clic IZQUIERDO real en el botón: activa / desactiva
	var bp := clip_btn_pos(frame)
	K.check("se encuentra el botón de máscara de la fila", bp.x >= 0, str(bp))
	await click_at(bp, MOUSE_BUTTON_LEFT)
	K.check("clic izquierdo activa la máscara (relleno, con su borde encima)", MM.mode_of(frame) == "fill", MM.mode_of(frame))
	K.check("clic izquierdo no abre el selector", root.get_node_or_null("MaskPicker") == null)
	await click_at(clip_btn_pos(frame), MOUSE_BUTTON_LEFT)
	K.check("otro clic izquierdo la desactiva", MM.mode_of(frame) == "")
	# 1) clic DERECHO real en el botón → selector
	await click_at(clip_btn_pos(frame), MOUSE_BUTTON_RIGHT)
	var pk = await picker()
	K.check("clic derecho en el botón abre el selector de 3 tipos", pk != null and pk.tiles.size() == 3)
	var cm0: PopupMenu = ls.find_child("LayerContextMenu", true, false)
	K.check("y no abre también el menú de la capa", cm0 == null or not cm0.visible)
	if pk:
		print("BENCH selector_px=%s" % pk.size)
		K.check("selector compacto (≤ 220 × 80 px)", pk.size.x <= 220 and pk.size.y <= 80, str(pk.size))
	await K.frames(4)
	await K.shot("selector_boton")
	pk.tiles["stroke"].pressed.emit()
	await K.frames(8)
	K.check("Trazo: el contenido se ve en la línea", is_red(await px(frame, Vector2(-200, 0))))
	K.check("Trazo: no se ve en el interior", not is_red(await px(frame, Vector2(0, 0))))
	await K.shot("modo_trazo")
	# 2) clic derecho en el HIJO → selector (con el modo actual marcado)
	ls._mostrar_menu_contextual(item_of(content), Vector2(300, 300))
	pk = await picker()
	K.check("clic derecho en el hijo abre el selector", pk != null)
	pk.tiles["fill"].pressed.emit()
	await K.frames(8)
	K.check("Relleno: el interior recorta (se ve el contenido)", is_red(await px(frame, Vector2(0, 0))))
	K.check("Relleno: fuera de la figura no se ve", not is_red(await px(frame, Vector2(-260, 0))))
	await K.shot("modo_relleno")
	# 3) relleno y trazo
	ls._on_tree_button_clicked(item_of(frame), 2, 3, MOUSE_BUTTON_RIGHT)
	pk = await picker()
	pk.tiles["both"].pressed.emit()
	await K.frames(6)
	K.check("Relleno y trazo: modo puesto", load("res://script_gdscript/shapes/mask_mode.gd").mode_of(frame) == "both")
	# 4) deshacer → vuelve a relleno
	api.undo()
	await K.frames(6)
	K.check("Ctrl+Z vuelve al modo anterior (relleno)", load("res://script_gdscript/shapes/mask_mode.gd").mode_of(frame) == "fill")
	# 5) «Más opciones…» abre el menú normal de la capa
	ls._mostrar_menu_contextual(item_of(content), Vector2(300, 300))
	pk = await picker()
	var more: Button = null
	for b in pk.find_children("*", "Button", true, false):
		if b.text == TranslationServer.translate("Más opciones…"):
			more = b
	K.check("hay «Más opciones…»", more != null)
	if more:
		more.pressed.emit()
		await K.frames(4)
		var cm: PopupMenu = ls.find_child("LayerContextMenu", true, false)
		K.check("«Más opciones…» abre el menú de la capa", cm != null and cm.visible)
		cm.hide()
	# 6) PINCEL como máscara
	var ab2: Node2D = await K.artboard(Vector2(1000, 700), "Pincel máscara", Color.WHITE)
	await K.look_at(ab2, 0.8)
	var bg = api.add_rect(Vector2(500, 350), Vector2(900, 600), 0.0, "Fondo")
	api.set_props(bg, {"fill_color": Color(0.9, 0.1, 0.1), "stroke_width": 0.0})
	await K.frames(4)
	K.canvas.switch_tool("brush")
	await K.frames(4)
	var bt = K.canvas.current_tool
	bt.brush_width = 40.0
	var vp: Transform2D = K.canvas.get_viewport().get_canvas_transform()
	var a: Vector2 = vp * ab2.to_global(Vector2(200, 350))
	var b2: Vector2 = vp * ab2.to_global(Vector2(800, 350))
	var before: int = ab2.get_child_count()
	await move(a, false)
	await btn(a, true)
	for i in 41:
		await move(a.lerp(b2, i / 40.0) + Vector2(0, sin(i / 40.0 * TAU) * 60.0), true)
	await btn(b2, false)
	await K.frames(8)
	var line: Node = ab2.get_child(ab2.get_child_count() - 1) if ab2.get_child_count() > before else null
	K.check("trazo de pincel dibujado", line is Line2D, str(line))
	if line is Line2D:
		K.canvas.switch_tool("move")
		await K.frames(3)
		# el fondo rojo, dentro del pincel (con la posición en pantalla)
		bg.move_to_front()
		bg.reparent(line, true)
		ls._marcar_arbol_sucio()
		await K.frames(10)
		ls._on_tree_button_clicked(item_of(line), 2, 3, MOUSE_BUTTON_RIGHT)
		pk = await picker()
		K.check("pincel: solo «Trazo» activo", pk != null and not pk.tiles["stroke"].disabled and pk.tiles["fill"].disabled and pk.tiles["both"].disabled)
		await K.shot("selector_pincel")
		pk.tiles["stroke"].pressed.emit()
		await K.frames(10)
		var mid: Vector2 = (line as Line2D).points[(line as Line2D).points.size() / 2]
		K.check("pincel: se ve el contenido en la línea", is_red(await px(line, mid)), str(await px(line, mid)))
		K.check("pincel: fuera de la línea no", not is_red(await px(line, mid + Vector2(0, 150))))
		await K.shot("pincel_mascara")
		api.undo()
		await K.frames(8)
		K.check("pincel: Ctrl+Z quita la máscara y el trazo se ve normal", int(line.clip_children) == 0 and (line as Line2D).self_modulate.a == 0.0)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
