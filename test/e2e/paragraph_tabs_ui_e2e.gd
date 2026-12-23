extends SceneTree
# Editor de tabuladores en los tres modos.
var K
var api
var ic
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void: quit(2))
func near(a: float, b: float, e := 1.0) -> bool:
	return absf(a - b) <= e
func body(v) -> Array:
	return v.get_line_data().filter(func(d): return not d.has("cap") and not d.has("marker"))
func leaders(v) -> Array:
	return v.get_line_data().filter(func(d): return d.has("leader"))
func segs(v, i := 0) -> Array:
	return body(v)[i].get("segs", [])
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://para_tabs")
	await K.boot("smart")
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo va a 10 fps
	api = K.api
	ic = K.ic
	await K.artboard(Vector2(1000, 800), "Tabuladores", Color.WHITE)
	var p: Node2D = api.add_text_box(Rect2(60, 60, 400, 160), "Uno\tdos", 18)
	await K.frames(6)
	K.sm.set_selection([p])
	await K.frames(3)
	ic.apply("tab_stops", "300:right:.")
	await K.frames(3)
	# panel
	for mode in ["smart", "modern", "professional"]:
		root.get_node("GlobalUI").set_ui_mode(mode)
		await K.frames(20)
		K.sm.set_selection([p])
		await K.frames(10)
		var eds := root.find_children("Tabs_tab_stops", "", true, false)
		K.check("%s: está el editor de tabuladores" % mode, eds.any(func(e): return e.get_node_or_null("Stops") != null and e._value == "300:right:."), str(eds.map(func(e): return [e._value, e.is_visible_in_tree()])))
		for ed in eds:
			var par: Node = ed.get_parent()
			while par and not par is ScrollContainer:
				par = par.get_parent()
			if ed.is_visible_in_tree() and par:
				(par as ScrollContainer).ensure_control_visible(ed)
				await K.frames(4)
				K.check("%s: cabe a lo ancho" % mode, par.get_global_rect().grow(1).encloses(Rect2(ed.global_position.x, par.global_position.y, ed.size.x, 1)), str([par.get_global_rect(), ed.get_global_rect()]))
		await K.shot("panel_" + mode)
	var e: Control = root.find_children("Tabs_tab_stops", "", true, false)[0]
	e._add.pressed.emit()
	await K.frames(4)
	K.check("Añadir pone otra a 100 px", String(p.get_meta("tab_stops")) == "300:right:.;400:left", String(p.get_meta("tab_stops")))
	(e._rows.get_child(1).get_node("Kind") as OptionButton).select(3)
	(e._rows.get_child(1).get_node("Kind") as OptionButton).item_selected.emit(3)
	await K.frames(4)
	K.check("cambiar el tipo", String(p.get_meta("tab_stops")).ends_with("400:decimal"), String(p.get_meta("tab_stops")))
	(e._rows.get_child(0).get_node("Remove") as Button).pressed.emit()
	await K.frames(4)
	K.check("quitar una", String(p.get_meta("tab_stops")) == "400:decimal", String(p.get_meta("tab_stops")))
	print("RESULT: ", "OK" if K.fails == 0 else "%d FAIL" % K.fails)
	quit(0 if K.fails == 0 else 1)
