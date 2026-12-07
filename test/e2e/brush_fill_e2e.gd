# =============================================================================
# PINCEL: el selector de color edita su TRAZO (no el relleno) y el pincel
# puede tener RELLENO propio sin convertirlo en curva (área de su línea
# central, detrás del trazo). Deshacer, ocho que se cruza, guardar y recargar,
# y que se ve en pantalla.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.03 and absf(a.g - b.g) < 0.03 and absf(a.b - b.b) < 0.03 and absf(a.a - b.a) < 0.03
func loop(c: Vector2, r: float, n: int = 48) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n + 1:
		var t := TAU * i / n
		p.append(c + Vector2(cos(t), sin(t)) * r)
	return p
const _KEEP := ["user://brush_pressure.cfg", "user://color_state.cfg"]
var _saved := {}

## La prueba elige colores y cambia ajustes del pincel: al terminar se deja
## la configuración del usuario exactamente como estaba.
func _backup() -> void:
	for f in _KEEP:
		_saved[f] = FileAccess.get_file_as_bytes(f) if FileAccess.file_exists(f) else null
func _restore() -> void:
	for f in _saved:
		if _saved[f] == null:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
		else:
			var fa := FileAccess.open(f, FileAccess.WRITE)
			fa.store_buffer(_saved[f])
			fa.close()

func _run() -> void:
	_backup()
	# un color guardado de una sesión anterior (rojo): la nueva empieza en negro
	var bcfg := ConfigFile.new()
	bcfg.load("user://brush_pressure.cfg")
	bcfg.set_value("brush", "color", Color(0.9, 0.1, 0.1))
	bcfg.save("user://brush_pressure.cfg")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://brush_fill")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "P", Color.WHITE)
	await K.look_at(ab)
	var cc: Node = root.get_node("ColorCore")
	var ic: Node = root.get_node("InspectorCore")
	K.canvas.switch_tool("brush")
	await K.frames(4)
	var bt0 = K.canvas.current_tool
	K.check("al iniciar sesión el pincel dibuja en NEGRO (aunque se guardara otro color)", bt0 and (bt0.brush_color as Color).is_equal_approx(Color.BLACK), str(bt0.brush_color if bt0 else null))
	K.canvas.switch_tool("select")
	await K.frames(3)
	var red := Color(0.9, 0.1, 0.1)
	var l: Line2D = K.brush(loop(Vector2(300, 300), 120.0), 10.0, "pen", red, false, "Lazo")
	api.select([l])
	await K.frames(8)
	K.check("pincel seleccionado: el objetivo es el TRAZO", cc.active_target == "stroke", cc.active_target)
	K.check("…y el selector muestra su color en la muestra de trazo", near(cc.stroke_color, red), str(cc.stroke_color))
	K.check("…y la de relleno vacía (sin relleno)", cc.fill_color.a < 0.01, str(cc.fill_color))
	var blue := Color(0.1, 0.3, 0.9)
	cc.set_color(blue, "stroke")
	await K.frames(4)
	K.check("color de trazo → el cuerpo del pincel", near(l.default_color, blue), str(l.default_color))
	K.check("…sin crear relleno", not l.has_meta("brush_fill"))
	var yellow := Color(1.0, 0.85, 0.1)
	cc.set_color(yellow, "fill")
	await K.frames(6)
	var fill_node := l.get_node_or_null("_BrushFill")
	K.check("color de relleno → relleno propio del pincel", l.has_meta("brush_fill") and near(l.get_meta("brush_fill"), yellow))
	K.check("…dibujado en un nodo interno detrás del trazo", fill_node != null and fill_node.show_behind_parent and not l.get_children().has(fill_node))
	K.check("…con su área calculada", fill_node != null and fill_node._polys.size() >= 1)
	K.check("…el trazo sigue siendo pincel (Line2D, mismo color)", l is Line2D and near(l.default_color, blue))
	K.check("el inspector lee relleno y trazo por separado", near(ic._read(l, "fill_color"), yellow) and near(ic._read(l, "stroke_color"), blue))
	# se ve: centro del lazo amarillo
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var sc: Vector2 = K.canvas.get_viewport().get_canvas_transform() * ab.to_global(Vector2(300, 300))
	var px := img.get_pixelv(Vector2i(sc))
	K.check("se ve el relleno en pantalla (centro del lazo)", px.r > 0.85 and px.g > 0.7 and px.b < 0.4, str(px))
	await K.shot("relleno")
	root.get_node("HistoryManager").undo()
	await K.frames(4)
	K.check("deshacer quita el relleno", not l.has_meta("brush_fill"))
	root.get_node("HistoryManager").redo()
	await K.frames(4)
	K.check("rehacer lo vuelve a poner", l.has_meta("brush_fill"))
	# ocho que se cruza
	var eight := PackedVector2Array()
	for i in 65:
		var t := TAU * i / 64.0
		eight.append(Vector2(650 + sin(t) * 110, 300 + sin(t) * cos(t) * 70))
	var BF = load("res://script_gdscript/shapes/brush_fill.gd")
	K.check("ocho que se cruza: dos lóbulos rellenables", BF.fill_polys(eight).size() >= 2, str(BF.fill_polys(eight).size()))
	# guardar y recargar
	var CS = load("res://scripts/canvas/canvas_serializer.gd")
	var d: Dictionary = CS._serialize_element(l)
	K.check("se guarda el relleno", d.has("brush_fill"))
	var l2: Node2D = CS._element_from(d)
	ab.add_child(l2)
	await K.frames(4)
	K.check("se recarga con el relleno dibujado", l2 is Line2D and l2.has_meta("brush_fill") and l2.get_node_or_null("_BrushFill") != null)
	# quitar relleno (alfa 0)
	api.select([l])
	await K.frames(3)
	cc.set_color(Color(0, 0, 0, 0), "fill")
	await K.frames(4)
	K.check("relleno transparente = sin relleno", not l.has_meta("brush_fill") and l.get_node_or_null("_BrushFill") == null)
	# dibujar de verdad con la herramienta Pincel y «Trazos nuevos con relleno»
	var BT = load("res://script_gdscript/tools/brushtool.gd")
	api.select([])
	await K.frames(3)
	K.canvas.switch_tool("brush")
	await K.frames(6)
	# (el Pincel recarga sus ajustes al activarse: la casilla, después)
	var prev_new: bool = BT.fill_new
	BT.fill_new = true
	cc.set_color(Color(0.2, 0.8, 0.3), "fill")
	var before_n := ab.get_child_count()
	var tf := func(g: Vector2) -> Vector2: return K.canvas.get_viewport().get_canvas_transform() * ab.to_global(g)
	var pts := loop(Vector2(600, 420), 70.0, 40)
	await _mouse(tf.call(pts[0]), true, false)
	for i in range(1, pts.size()):
		await _mouse(tf.call(pts[i]), true, true)
	await _mouse(tf.call(pts[pts.size() - 1]), false, false)
	await K.frames(8)
	var drawn: Line2D = null
	for c in ab.get_children():
		if c is Line2D and c != l and c != l2:
			drawn = c
	K.check("pincel real: se dibujó un trazo nuevo", drawn != null, str(ab.get_child_count() - before_n))
	K.check("…que nace con relleno (color de relleno actual)", drawn != null and drawn.has_meta("brush_fill") and near(drawn.get_meta("brush_fill"), Color(0.2, 0.8, 0.3)))
	root.get_node("HistoryManager").undo()
	await K.frames(4)
	K.check("un solo Deshacer quita el trazo con su relleno", drawn == null or not is_instance_valid(drawn) or drawn.get_parent() == null)
	BT.fill_new = prev_new
	K.check("la casilla del usuario queda como estaba", BT.fill_new == prev_new)
	# el color de RELLENO no cambia el color del pincel
	K.canvas.switch_tool("brush")
	await K.frames(4)
	var bt = K.canvas.get("current_tool")
	if bt and "brush_color" in bt:
		api.select([])
		await K.frames(2)
		var prev_fn: bool = BT.fill_new
		# sin relleno en uso: la muestra de relleno activa NO deja el pincel en negro
		BT.fill_new = false
		cc.set_color(Color(0.1, 0.9, 0.9), "fill")
		await K.frames(2)
		K.check("sin relleno en uso, el color elegido (aunque sea en Relleno) es el del pincel", bt.brush_color.is_equal_approx(Color(0.1, 0.9, 0.9)), str(bt.brush_color))
		# con «Trazos nuevos con relleno»: ese color es el del relleno
		BT.fill_new = true
		var bc0: Color = bt.brush_color
		cc.set_color(Color(0.9, 0.6, 0.1), "fill")
		await K.frames(2)
		K.check("con «Trazos nuevos con relleno», el color de RELLENO no cambia el pincel", bt.brush_color.is_equal_approx(bc0), str(bt.brush_color))
		BT.fill_new = prev_fn
		cc.set_color(Color(0.5, 0.2, 0.7), "stroke")
		await K.frames(2)
		K.check("elegir color de TRAZO sí lo cambia", bt.brush_color.is_equal_approx(Color(0.5, 0.2, 0.7)), str(bt.brush_color))
	_restore()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)

func _mouse(at: Vector2, down: bool, motion: bool) -> void:
	Input.warp_mouse(at)
	if motion:
		var m := InputEventMouseMotion.new()
		m.position = at
		m.global_position = at
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.pressure = 1.0
		Input.parse_input_event(m)
	else:
		var b := InputEventMouseButton.new()
		b.position = at
		b.global_position = at
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		Input.parse_input_event(b)
	Input.flush_buffered_events()
	await process_frame
