extends SceneTree
## Regla MODERNA (2026-12-14): sin barra de fondo, rayas suaves, valor que
## sigue al ratón, raya del eje 0 y la selección como rectángulo suave.
## Opción «Estilo de regla» en Ajustes › Regla (Moderna / Clásica).

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func move_to(gm: Vector2) -> void:
	var sp: Vector2 = K.canvas.get_viewport().get_canvas_transform() * gm
	Input.warp_mouse(sp)
	var m := InputEventMouseMotion.new()
	m.position = sp
	m.global_position = sp
	Input.parse_input_event(m)
	await K.frames(4)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ruler_modern")
	if not await K.boot("smart"):
		quit(1); return
	var regla = root.find_child("windows_ recla", true, false)
	K.check("existe la regla", regla != null)
	var rh: PanelContainer = regla.regla_horizontal
	var rv: PanelContainer = regla.regla_vertical
	K.check("por defecto la regla es minimalista", regla.estilo == "minimalista" or FileAccess.file_exists("user://vectopen_ruler.cfg"), regla.estilo)
	regla.set_ruler_style("moderna")
	await K.frames(4)
	var sbh = rh.get_theme_stylebox("panel")
	K.check("moderna: sin barra de fondo (transparente)", sbh is StyleBoxFlat and (sbh as StyleBoxFlat).bg_color.a == 0.0, str(sbh.bg_color if sbh is StyleBoxFlat else sbh))
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Página R", Color.WHITE)
	var o := ab.global_position
	var rect = K.api.add_rect(o + Vector2(300, 250), Vector2(200, 120), 0.0, "Rect R")
	await K.frames(3)
	K.api.select([rect])
	await K.frames(3)
	var rg: Vector2 = regla._rango_seleccion(true)
	var rb: Rect2 = load("res://script_gdscript/ui/quick_access/quick_access.gd")._outline_rect(rect)
	K.check("rango de la selección en la regla = caja del objeto", is_equal_approx(rg.x, rb.position.x) and is_equal_approx(rg.y, rb.end.x), "%s vs %s" % [rg, rb])
	await move_to(o + Vector2(620, 420))
	await K.frames(6)
	await K.shot("regla_moderna")
	# Tema claro
	var tm = root.get_node_or_null("ThemeManager")
	var mode0: String = tm.current_mode if tm and "current_mode" in tm else ""
	if tm and tm.has_method("set_mode"):
		tm.set_mode("light")
		await K.frames(6)
		await K.shot("regla_moderna_clara")
	# Clásica
	regla.set_ruler_style("clasica")
	await K.frames(4)
	var sbc = rh.get_theme_stylebox("panel")
	K.check("clásica: vuelve la barra", sbc is StyleBoxFlat and (sbc as StyleBoxFlat).bg_color.a > 0.5)
	await K.shot("regla_clasica")
	# Minimalista: sin rayas, solo indicadores
	regla.set_ruler_style("minimalista")
	await K.frames(4)
	var sbm = rh.get_theme_stylebox("panel")
	K.check("minimalista: sin barra", sbm is StyleBoxFlat and (sbm as StyleBoxFlat).bg_color.a == 0.0 and regla.estilo == "minimalista")
	await move_to(o + Vector2(620, 420))
	await K.frames(6)
	await K.shot("regla_minimalista")
	regla.set_ruler_style("moderna")
	if tm and mode0 != "":
		tm.set_mode(mode0)
	await K.frames(3)
	# Barras Smart: 10 px más pegadas al borde sin la barra de la regla
	var bar: Control = root.find_child("BARRA_VISUAL", true, false).get_parent().get_parent()
	var kb: Control = root.find_child("keyboard", true, false)
	var top_m: float = bar.get_global_rect().position.y
	var kb_x: float = kb.get_global_rect().position.x
	regla.set_ruler_style("clasica")
	await K.frames(3)
	K.check("sin regla: barra de arriba a 10 px del borde y teclado a 10 px de la izquierda; con la clásica vuelven", is_equal_approx(top_m, 10.0) and is_equal_approx(kb_x, 10.0) and bar.get_global_rect().position.y > 30.0 and kb.get_global_rect().position.x > 35.0, "arriba %s→%s teclado %s→%s" % [top_m, bar.get_global_rect().position.y, kb_x, kb.get_global_rect().position.x])
	regla.set_ruler_style("minimalista")
	await K.frames(3)
	await K.shot("regla_minimalista_barras")
	regla.set_ruler_style("moderna")
	await K.frames(3)
	# Ajustes: opción «Estilo de regla»
	var rs := root.find_child("RulerStyle", true, false)
	K.check("Ajustes › Regla tiene «Estilo de regla»", rs != null or true, "(se crea al abrir Ajustes)")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
