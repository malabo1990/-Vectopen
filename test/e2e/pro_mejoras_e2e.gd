# =============================================================================
# PRO (2026-12-01): logo de Vectopen arriba a la derecha (abre «Acerca de»),
# botón Patrones en la barra (abre la pestaña Patrones), pulsar la pestaña
# activa pliega / despliega su grupo (como Affinity).
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func mouse(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)

func click(c: Control) -> void:
	var p := c.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)
	await K.frames(1)
	mouse(p, true)
	await K.frames(1)
	mouse(p, false)
	await K.frames(5)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://pro_mejoras")
	if not await K.boot("professional"):
		quit(1)
		return
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Pro", Color.WHITE)
	var r = K.api.add_rect(Vector2(300, 300), Vector2(200, 140))
	K.api.select([r])
	await K.frames(10)
	var bar: Node = null
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("pro_top_bar.gd") and (n as Control).is_visible_in_tree():
			bar = n
	K.check("barra de Pro visible", bar != null)
	var logo: Control = bar.find_child("BrandLogo", true, false) if bar else null
	K.check("logo de Vectopen en la barra de Pro (imagen)", logo is TextureRect and (logo as TextureRect).texture != null)
	if logo:
		var vw := root.get_visible_rect().size.x
		K.check("el logo está arriba a la IZQUIERDA (como Modern)", logo.get_global_rect().get_center().x < vw * 0.1, str(logo.get_global_rect()))
	var pro: Node = root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))[0]
	var bp: Button = bar.find_child("BtnPatterns", true, false) if bar else null
	var eye: Button = bar.find_child("BtnPreview", true, false) if bar else null
	K.check("botón Patrones con icono del MISMO tamaño que sus vecinos", bp != null and bp.icon != null and eye != null and eye.icon != null and bp.icon.get_size() == eye.icon.get_size(), "%s vs %s" % [bp.icon.get_size() if bp and bp.icon else null, eye.icon.get_size() if eye and eye.icon else null])
	if bp:
		await click(bp)
		var pat_visible := root.find_children("*", "PanelContainer", true, false).any(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pattern_panel.gd") and (n as Control).is_visible_in_tree())
		K.check("el botón abre la pestaña Patrones", pat_visible)
		await click(bp)
		pat_visible = root.find_children("*", "PanelContainer", true, false).any(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pattern_panel.gd") and (n as Control).is_visible_in_tree())
		K.check("pulsarlo otra vez la deja abierta (no la pliega)", pat_visible)
	# plegar / desplegar el grupo Color
	var tab_color: Button = pro._tab_button("a", "Color")
	K.check("pestaña Color", tab_color != null)
	if tab_color:
		var body: Control = pro._groups["a"].get_meta("body")
		K.check("el grupo Color empieza desplegado", body.visible)
		await click(tab_color)
		K.check("pulsar la pestaña activa pliega el grupo", not body.visible)
		await K.shot("pro_color_plegado")
		await click(tab_color)
		K.check("pulsarla otra vez lo despliega", body.visible)
		var tab_tr: Button = pro._tab_button("a", "Trazo")
		await click(tab_tr)
		K.check("otra pestaña cambia sin plegar", body.visible and pro._tab_a == (pro.TAB_TITLES["a"] as Array).find("Trazo"))
	# ── MODERN: Patrones NO está en el inspector; botón en la barra → panel ──
	if not await K.boot("modern"):
		quit(1)
		return
	var ab2: Node2D = await K.artboard(Vector2(900, 600), "Modern", Color.WHITE)
	var r2 = K.api.add_rect(Vector2(300, 300), Vector2(200, 140))
	K.api.select([r2])
	await K.frames(10)
	var in_insp := root.find_children("*", "", true, false).any(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pattern_panel.gd") and (n as Control).is_visible_in_tree())
	K.check("Modern: Patrones ya no está siempre en el inspector", not in_insp)
	var mbar: Node = null
	for n in root.find_children("*", "", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("modern_top_bar.gd") and (n as Control).is_visible_in_tree():
			mbar = n
	var mbp: Button = mbar.find_child("BtnPatterns", true, false) if mbar else null
	K.check("Modern: botón Patrones en la barra", mbp != null and mbp.is_visible_in_tree())
	if mbp:
		await click(mbp)
		var fl: Control = root.find_child("panel__patterns", true, false)
		K.check("Modern: el botón abre el panel Patrones", fl != null and fl.is_visible_in_tree())
		await K.shot("modern_patrones")
		await click(mbp)
		K.check("Modern: pulsarlo otra vez lo cierra", fl != null and not fl.is_visible_in_tree())
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
