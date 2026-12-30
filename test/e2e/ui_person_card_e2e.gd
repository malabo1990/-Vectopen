## PERSONA 3D con el RATÓN: el maniquí nuevo es la persona (cuerpo, cara, gesto y
## manos), sin descargas; arrastrar un ajuste, un deshacer, pestañas, al azar,
## contornos a vector, guardar y abrir; un documento de antes conserva su figura.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(85.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func click(c: Control) -> void:
	var p: Node = c.get_parent()
	while p:
		if p is ScrollContainer:
			p.ensure_control_visible(c)
		p = p.get_parent()
	await K.frames(8)
	await drag(c.get_global_rect().get_center(), Vector2.ZERO)
func reveal(c: Control) -> void:
	var p: Node = c.get_parent()
	while p:
		if p is ScrollContainer:
			p.ensure_control_visible(c)
		p = p.get_parent()
	await K.frames(8)
func drag(at: Vector2, by: Vector2) -> void:
	for step in [["m", at, 0], ["d", at, 1], ["m", at + by * 0.5, 1], ["m", at + by, 1], ["u", at + by, 0]]:
		if step[0] == "m":
			if by == Vector2.ZERO and step[2] == 1:
				continue
			var e := InputEventMouseMotion.new()
			e.position = step[1]
			e.global_position = step[1]
			e.relative = by * 0.5 if step[2] else Vector2.ZERO
			e.button_mask = step[2]
			Input.parse_input_event(e)
		else:
			var e := InputEventMouseButton.new()
			e.position = step[1]
			e.global_position = step[1]
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = step[0] == "d"
			e.button_mask = step[2]
			Input.parse_input_event(e)
		await K.frames(2)
	await K.frames(4)
func _run() -> void:
	var mode := OS.get_environment("FORCE_MODE")
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_person")
	K.check("arranque", await K.boot(mode if mode != "" else "smart"))
	var api = K.api
	var sm := root.get_node("SelectionManager")
	var hm := root.get_node("HistoryManager")
	var P3 = load("res://script_gdscript/shapes/person3d.gd")
	var ab = await K.artboard(Vector2(1000, 800), "Persona")
	await K.look_at(ab)
	K.check("al arrancar no se lee la figura", P3._d.is_empty())
	root.get_node("GlobalEvents").emit_safe("request_tool_panel", "model3d")
	await K.frames(20)
	var panel = get_first_node_in_group("vectopen_panel_3d")
	K.check("panel 3D a la vista", panel != null and panel.is_visible_in_tree())
	await K.shot("1_crear")
	var t0 := Time.get_ticks_usec()
	await click(panel.find_child("AddMannequin", true, false))
	print("BENCH crear el maniquí %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	await K.frames(20)
	var m = sm.get_selected_node() if sm.has_method("get_selected_node") else api.selection()[0]
	K.check("maniquí nuevo: la persona", m.is_mannequin() and P3.is_person(m.mannequin) and m._current_imported_scene.find_child("Skin", true, false) != null, str(m.mannequin.get("figure")))
	var card = panel.find_child("PersonCard", true, false)
	var n = card.find_child("Person_height", true, false) if card else null
	K.check("deslizadores a la vista", n != null and n.is_visible_in_tree())
	if n == null:
		print("RESULT: %d FALLOS" % K.fails)
		quit()
		return
	K.check("«Persona» marcada; «Anterior», solo en documentos de antes", panel.find_child("Style_figure", true, false).button_pressed and not panel.find_child("Style_human", true, false).visible)
	var docked := false      # Modern y Pro: dentro del inspector, que ya se desplaza
	var up: Node = panel.get_parent()
	while up:
		docked = docked or up is ScrollContainer
		up = up.get_parent()
	K.check("el panel cabe en la pantalla", docked or (panel.get_global_rect().end.y <= panel.get_viewport_rect().size.y and panel.get_global_rect().position.y >= 0), str(panel.get_global_rect()))
	await K.shot("2_cuerpo")
	var h := func() -> float: return m._current_imported_scene.find_child("Skin", true, false).mesh.get_aabb().size.y
	var h0: float = h.call()
	await reveal(n)
	await drag(n.get_global_rect().get_center(), Vector2(60, 0))
	await K.frames(10)
	var h1: float = h.call()
	K.check("arrastrar «Altura»: crece", h1 > h0 + 0.02, "%.3f → %.3f (%s)" % [h0, h1, n.value])
	hm.undo()
	await K.frames(10)
	K.check("un solo deshacer la devuelve", absf(h.call() - h0) < 0.001, "%.3f" % h.call())
	hm.redo()
	await K.frames(6)
	var ms: Array = []
	for i in 10:
		var tt := Time.get_ticks_usec()
		card._change("weight", i * 5.0, false)
		ms.append((Time.get_ticks_usec() - tt) / 1000.0)
	card._change("weight", 0.0, true)
	ms.sort()
	print("BENCH mover un ajuste %.1f ms (mediana)" % ms[5])
	K.check("ajuste fluido", ms[5] < 30.0, "%.1f ms" % ms[5])
	await click(card.find_child("Person_mood", true, false))
	var sn = card.find_child("PersonGrid", true, false).find_child("Person_smile", true, false)
	K.check("pestaña Gesto", sn != null and sn.is_visible_in_tree())
	await reveal(sn)
	await drag(sn.get_global_rect().get_center(), Vector2(150, 0))
	K.check("Sonrisa guardada en el maniquí", float(m.mannequin["gnm"].get("smile", 0)) > 0.3, str(m.mannequin["gnm"]))
	await click(card.find_child("Person_face", true, false))
	var before: Dictionary = m.mannequin["gnm"].duplicate()
	await click(card.find_child("PersonRandom", true, false))
	var after: Dictionary = m.mannequin["gnm"]
	K.check("Al azar cambia la cara y respeta lo demás", after.has("nose_w") and after.get("smile") == before.get("smile") and after.get("height") == before.get("height"), str(after))
	await K.shot("3_cara")
	api.set_mannequin_pose(m, "wave")
	await K.frames(5)
	K.check("las poses conservan la persona", P3.is_person(m.mannequin) and m.mannequin["gnm"] == after)
	# ── madera y vuelta ──
	await click(panel.find_child("Style_wood", true, false))
	K.check("Articulado: sin la tarjeta Persona", String(m.mannequin["style"]) == "wood" and not card.visible)
	await click(panel.find_child("Style_figure", true, false))
	K.check("Persona otra vez: con sus ajustes", P3.is_person(m.mannequin) and m.mannequin["gnm"] == after and card.visible)
	# ── contornos ──
	var kids: int = m.get_parent().get_child_count()
	await click(panel.find_child("Trace3D", true, false))
	await K.frames(20)
	var g = m.get_parent().get_child(mini(m.get_index() + 1, m.get_parent().get_child_count() - 1))
	K.check("Contornos a vector: grupo encima, seleccionado", m.get_parent().get_child_count() == kids + 1 and g.get_child_count() > 15 and sm.is_selected(g), "%s %d" % [g.name, g.get_child_count()])
	api.set_position(g, api.get_position(m) + Vector2(330, 0))
	api.set_position(m, api.get_position(m) - Vector2(150, 0))
	await K.frames(20)
	await K.shot("4_contornos")
	# ── guardar y abrir ──
	await K.save_reload("persona")
	await K.frames(20)
	var again = null
	for x in root.find_children("*", "VectorModel3D", true, false):
		if x.is_mannequin():
			again = x
	K.check("guardar y abrir: mismos ajustes", again != null and str(again.mannequin.get("gnm")) == str(after), "%s / %s" % [again.mannequin.get("gnm") if again else null, after])
	K.check("guardar y abrir: misma figura", again != null and again._current_imported_scene.find_child("Skin", true, false) != null)
	# ── documento de antes de la 0.3.3 ──
	if again:
		var old: Dictionary = again.mannequin.duplicate(true)
		old["style"] = "human"
		old.erase("figure")
		old.erase("gnm")
		again.set_mannequin(old)
		api.select([again])
		await K.frames(20)
		K.check("documento de antes: su figura de siempre", again._current_imported_scene.find_child("Skin", true, false) == null and not again._current_imported_scene.find_children("*", "Skeleton3D", true, false).is_empty())
		K.check("documento de antes: «Anterior» marcada, sin tarjeta Persona", panel.find_child("Style_human", true, false).is_visible_in_tree() and panel.find_child("Style_human", true, false).button_pressed and not card.visible)
		await K.shot("5_anterior")
		await click(panel.find_child("Style_figure", true, false))
		K.check("«Persona» la cambia, con la misma pose", P3.is_person(again.mannequin) and again.mannequin["pose"] == old["pose"] and card.visible)
		K.check("y se puede volver a la anterior", panel.find_child("Style_human", true, false).visible)
		hm.undo()
		await K.frames(6)
		K.check("deshacer: la de antes", String(again.mannequin["style"]) == "human")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
