## E2E de las REGLAS en Smart, Modern y Pro con ratón real:
##   · se ven y no las tapa ningún panel;
##   · sus coordenadas coinciden con el lienzo (también tras zoom y desplazar);
##   · arrastrar desde la regla horizontal / vertical crea una guía donde se suelta;
##   · la guía se mueve arrastrándola y se borra devolviéndola a la regla.
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mv(at: Vector2, held: bool) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(m)
	await process_frame

func bt(at: Vector2, down: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = at
	b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(b)
	await process_frame

func drag(a: Vector2, b: Vector2, steps := 12) -> void:
	await mv(a, false)
	await bt(a, true)
	for i in range(1, steps + 1):
		await mv(a.lerp(b, float(i) / steps), true)
	await bt(b, false)
	await K.frames(3)

## ¿Qué control recibe el clic en `p`? (para saber si algo tapa la regla)
func control_at(p: Vector2) -> Control:
	await mv(p, false)
	await process_frame
	return root.gui_get_hovered_control()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://rulers_modes")
	var modes: Array = Array(OS.get_environment("RULER_MODES").split(",")) if OS.get_environment("RULER_MODES") != "" else ["smart", "modern", "professional"]
	for mode in modes:
		if not await K.boot(mode):
			quit(1)
			return
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Reglas " + mode, Color.WHITE)
		await K.look_at(ab)
		await K.frames(6)
		var R: Control = null
		for n in root.find_children("*", "Control", true, false):
			if n.get_script() and String(n.get_script().resource_path).ends_with("regla.gd") and (n as Control).is_visible_in_tree() and not n.is_queued_for_deletion():
				R = n
		K.check("%s: existe el nodo de reglas" % mode, R != null)
		if R == null:
			continue
		var rh: Control = R.regla_horizontal
		var rv: Control = R.regla_vertical
		K.check("%s: las dos reglas se ven" % mode, rh.is_visible_in_tree() and rv.is_visible_in_tree(), "h=%s v=%s" % [rh.is_visible_in_tree(), rv.is_visible_in_tree()])
		var hr := rh.get_global_rect()
		var vr := rv.get_global_rect()
		print("DBG %s regla_h=%s regla_v=%s viewport=%s" % [mode, hr, vr, root.get_visible_rect().size])
		var ph := Vector2(hr.position.x + hr.size.x * 0.5, hr.get_center().y)
		var pv := Vector2(vr.get_center().x, vr.position.y + vr.size.y * 0.5)
		var ch: Control = await control_at(ph)
		var cv: Control = await control_at(pv)
		K.check("%s: nada tapa la regla horizontal" % mode, ch == rh or (ch != null and rh.is_ancestor_of(ch)), str(ch.get_path() if ch else "-"))
		K.check("%s: nada tapa la regla vertical" % mode, cv == rv or (cv != null and rv.is_ancestor_of(cv)), str(cv.get_path() if cv else "-"))
		# coordenadas: la regla y el lienzo dicen lo mismo
		var ct: Transform2D = K.canvas.get_viewport().get_canvas_transform()
		var sx := 900.0
		var world_x: float = (ct.affine_inverse() * Vector2(sx, 500)).x
		K.check("%s: la regla horizontal coincide con el lienzo" % mode, absf(R._pantalla_a_lienzo_x(sx) - world_x) < 1.0, "%.1f vs %.1f" % [R._pantalla_a_lienzo_x(sx), world_x])
		# el 0 de las reglas es la esquina de la página (como Inkscape / Affinity)
		var ab_screen: Vector2 = ct * ab.global_position
		K.check("%s: el origen de las reglas es la página activa" % mode, R.origen().distance_to(ab.global_position) < 0.5, "%s vs %s" % [R.origen(), ab.global_position])
		K.check("%s: el borde izquierdo de la página marca 0" % mode, absf(R._pantalla_a_lienzo_x(ab_screen.x) - R.origen().x) < 1.0)
		K.check("%s: el borde superior de la página marca 0" % mode, absf(R._pantalla_a_lienzo_y(ab_screen.y) - R.origen().y) < 1.0)
		# crear una guía horizontal: arrastrar desde la regla de arriba
		var gh0: int = R.guias_horizontales.size()
		var drop := Vector2(ph.x, 520)
		await drag(ph, drop)
		var ok_h: bool = R.guias_horizontales.size() == gh0 + 1
		K.check("%s: arrastrar desde la regla horizontal crea una guía" % mode, ok_h, str(R.guias_horizontales))
		if ok_h:
			var want_y: float = (K.canvas.get_viewport().get_canvas_transform().affine_inverse() * drop).y
			K.check("%s: la guía queda donde se soltó" % mode, absf(float(R.guias_horizontales[-1]) - want_y) < 2.0, "%.1f vs %.1f" % [R.guias_horizontales[-1], want_y])
		# crear una guía vertical
		var gv0: int = R.guias_verticales.size()
		await drag(pv, Vector2(820, pv.y))
		K.check("%s: arrastrar desde la regla vertical crea una guía" % mode, R.guias_verticales.size() == gv0 + 1, str(R.guias_verticales))
		# mover la guía horizontal
		if ok_h:
			var y_before: float = R.guias_horizontales[-1]
			await drag(Vector2(1000, 520), Vector2(1000, 600))
			K.check("%s: la guía se mueve al arrastrarla" % mode, absf(float(R.guias_horizontales[-1]) - y_before) > 20.0, "%.1f → %.1f" % [y_before, R.guias_horizontales[-1]])
			# borrarla devolviéndola a la regla
			await drag(Vector2(1000, 600), Vector2(1000, hr.get_center().y))
			K.check("%s: devolver la guía a la regla la borra" % mode, R.guias_horizontales.size() == gh0, str(R.guias_horizontales))
		# zoom y desplazamiento: sigue coincidiendo
		K.canvas.zoom_at_point(1.6, K.canvas.get_global_mouse_position())
		await K.frames(4)
		var ct2: Transform2D = K.canvas.get_viewport().get_canvas_transform()
		var wx2: float = (ct2.affine_inverse() * Vector2(sx, 500)).x
		K.check("%s: tras el zoom la regla sigue coincidiendo" % mode, absf(R._pantalla_a_lienzo_x(sx) - wx2) < 1.0, "%.1f vs %.1f" % [R._pantalla_a_lienzo_x(sx), wx2])
		# botón de ajustes de la esquina (visible en Smart)
		var gear := R.get_node_or_null("Button") as Button
		if gear and gear.is_visible_in_tree():
			var gp := gear.get_global_rect().get_center()
			await mv(gp, false)
			await bt(gp, true)
			await bt(gp, false)
			await K.frames(6)
			var mg := root.find_child("MANAGER WINDWS_REGLA", true, false) as Control
			K.check("%s: el engranaje de la esquina abre los ajustes de reglas" % mode, mg != null and mg.is_visible_in_tree())
			if mg and mg.is_visible_in_tree():
				var hb := mg.find_child("*Horizontal*", true, false)
				await bt(gp, true)
				await bt(gp, false)
				await K.frames(4)
		# ocultar / mostrar reglas desde la API de ajustes
		R.set_ruler_h_visible(false)
		await K.frames(2)
		K.check("%s: se puede ocultar la regla horizontal" % mode, not rh.is_visible_in_tree())
		R.set_ruler_h_visible(true)
		await K.frames(2)
		R.clear_all_guides()
		await K.shot("reglas_" + mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
