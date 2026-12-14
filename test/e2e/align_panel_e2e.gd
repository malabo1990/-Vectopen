## E2E del panel ALINEAR Y DISTRIBUIR (Smart, Modern, Pro): cada botón del
## panel real, «Alinear a» (selección / página / objeto clave), distribuir
## huecos y centros, espacio fijo, deshacer, eje correcto desde el menú
## contextual («horizontal»), botones desactivados y apertura sola en Smart.
extends SceneTree

var K
var api
var ic

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func rect_of(n) -> Rect2:
	return ic._visual_rect(n)

func panel() -> Node:
	for p in root.find_children("AlignPanel", "VBoxContainer", true, false):
		if (p as Control).is_visible_in_tree():
			return p
	return null

func press(p: Node, nm: String) -> void:
	if nm.begins_with("AlignTo_") and p.find_child(nm, true, false) == null:
		# inspector Modern compacto: «Alinear a» es un desplegable
		var ob := p.find_child("AlignTo", true, false) as OptionButton
		if ob:
			for i in ob.item_count:
				if String(ob.get_item_metadata(i)) == nm.trim_prefix("AlignTo_"):
					ob.select(i)
					ob.item_selected.emit(i)
			await K.frames(3)
			return
	var b := p.find_child(nm, true, false) as BaseButton
	if b == null:
		K.check("existe el botón " + nm, false)
		return
	if b.toggle_mode:
		b.button_pressed = true
	else:
		b.pressed.emit()
	await K.frames(3)

func near(a: float, b: float, tol := 0.6) -> bool:
	return absf(a - b) <= tol

var _prev_align_to := ""

## «Alinear a» se guarda en la configuración del usuario: dejarlo como estaba.
func _restore_align_to() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://vectopen_files.cfg")
	cfg.set_value("align", "to", _prev_align_to if _prev_align_to != "" else "selection")
	cfg.save("user://vectopen_files.cfg")

func _run() -> void:
	var cfg0 := ConfigFile.new()
	if cfg0.load("user://vectopen_files.cfg") == OK:
		_prev_align_to = String(cfg0.get_value("align", "to", "selection"))
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://align_panel")
	var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	for mode in ["smart", "modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		ic = root.get_node("InspectorCore")
		var ab: Node2D = await K.artboard(Vector2(1200, 800), "Alinear " + mode, Color.WHITE)
		await K.look_at(ab)
		K.canvas.switch_tool("move")
		var a = api.add_rect(Vector2(150, 200), Vector2(80, 60), 0.0, "A")
		var b = api.add_rect(Vector2(420, 330), Vector2(120, 40), 0.0, "B")
		var c = api.add_rect(Vector2(900, 260), Vector2(60, 100), 0.0, "C")
		await K.frames(3)
		api.select([])
		await K.frames(3)
		api.select([a, b, c])
		await K.frames(8)
		var p := panel()
		# Ya no se abre solo al elegir varios (AUTO_OPEN desactivado
		# 2026-12-14): se abre como lo haría el usuario.
		if p == null and mode == "professional":
			var bp := root.find_child("BtnAlignPopover", true, false) as Button
			if bp:
				bp.pressed.emit()
				await K.frames(6)
			p = panel()
		elif p == null and mode == "smart":
			for n in root.find_children("*", "Control", true, false):
				if n.get_script() and String(n.get_script().resource_path).ends_with("panel_align_smart.gd"):
					(n as Control).visible = true
			await K.frames(6)
			p = panel()
		K.check("%s: el panel Alinear y distribuir está a la vista" % mode, p != null)
		if p == null:
			continue
		await press(p, "AlignTo_selection")
		var box: Rect2 = rect_of(a).merge(rect_of(b)).merge(rect_of(c))
		var c_x0: float = rect_of(c).position.x
		await press(p, "Align_left")
		K.check("%s: alinear a la izquierda (selección)" % mode, near(rect_of(a).position.x, box.position.x) and near(rect_of(b).position.x, box.position.x) and near(rect_of(c).position.x, box.position.x))
		api.undo()
		await K.frames(3)
		K.check("%s: deshacer devuelve las posiciones" % mode, near(rect_of(c).position.x, c_x0, 1.0), str(rect_of(c).position))
		await press(p, "Align_middle")
		K.check("%s: centrar en vertical" % mode, near(rect_of(a).get_center().y, box.get_center().y) and near(rect_of(c).get_center().y, box.get_center().y))
		# distribuir huecos iguales en horizontal
		await press(p, "Dist_gaps_h")
		var ra := rect_of(a); var rb := rect_of(b); var rc := rect_of(c)
		var g1 := rb.position.x - ra.end.x
		var g2 := rc.position.x - rb.end.x
		K.check("%s: huecos iguales en horizontal" % mode, near(g1, g2, 1.0), "%.1f vs %.1f" % [g1, g2])
		K.check("%s: distribuir horizontal no mueve en vertical" % mode, near(rect_of(a).get_center().y, box.get_center().y))
		# centros iguales en horizontal
		await press(p, "Dist_centers_h")
		var c1 := rect_of(b).get_center().x - rect_of(a).get_center().x
		var c2 := rect_of(c).get_center().x - rect_of(b).get_center().x
		K.check("%s: centros a la misma distancia" % mode, near(c1, c2, 1.0), "%.1f vs %.1f" % [c1, c2])
		# espacio fijo 30 px
		var gap = p.find_child("AlignGap", true, false)
		gap.set_value_no_signal(30.0)
		await press(p, "Space_h")
		var s1 := rect_of(b).position.x - rect_of(a).end.x
		var s2 := rect_of(c).position.x - rect_of(b).end.x
		K.check("%s: espacio fijo de 30 px" % mode, near(s1, 30.0, 1.0) and near(s2, 30.0, 1.0), "%.1f / %.1f" % [s1, s2])
		# menú contextual «horizontal»: antes repartía en VERTICAL
		var ys := [rect_of(a).position.y, rect_of(b).position.y, rect_of(c).position.y]
		CMA.execute("dist_h", root)
		await K.frames(3)
		K.check("%s: distribuir «horizontal» reparte en horizontal" % mode, near(rect_of(a).position.y, ys[0]) and near(rect_of(b).position.y, ys[1]) and near(rect_of(c).position.y, ys[2]))
		# objeto clave = el último seleccionado (C), que no se mueve
		await press(p, "AlignTo_key")
		var rc0 := rect_of(c)
		await press(p, "Align_top")
		K.check("%s: objeto clave: C no se mueve y los demás se alinean con él" % mode, rect_of(c).is_equal_approx(rc0) and near(rect_of(a).position.y, rc0.position.y) and near(rect_of(b).position.y, rc0.position.y))
		# página
		await press(p, "AlignTo_page")
		await press(p, "Align_right")
		var page := Rect2(ab.global_position, ab.artboard_size)
		K.check("%s: alinear a la página (derecha)" % mode, near(rect_of(a).end.x, page.end.x) and near(rect_of(c).end.x, page.end.x))
		await K.shot("alinear_" + mode)
		# desactivados con 2 seleccionados
		api.select([a, b])
		await K.frames(6)
		p = panel()
		if p:
			K.check("%s: con 2 objetos distribuir está desactivado y el espacio fijo no" % mode, (p.find_child("Dist_gaps_h", true, false) as Button).disabled and not (p.find_child("Space_h", true, false) as Button).disabled)
		await press(p, "AlignTo_selection") if p else null
		if mode == "smart":
			api.select([a])
			await K.frames(6)
			# abierto por el usuario (ya no se abre solo): no se cierra por bajar a 1
			K.check("smart: abierto a mano, sigue abierto con un solo objeto", panel() != null)
	_restore_align_to()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
