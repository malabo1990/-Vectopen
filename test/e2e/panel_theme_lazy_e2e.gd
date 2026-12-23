extends SceneTree
# Los paneles ocultos se pintan al abrirse, y los estilos que se saltan por
# «ya está puesto» siguen el cambio de tema (abiertos, ocultos y al volver).
const PUS := preload("res://script_gdscript/ui/pro/pro_ui_style.gd")
var K
var fails := 0
func ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: fails += 1
func _init() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void: quit(2))
func wait(n := 6) -> void:
	for i in n: await process_frame
func bad(p: Control) -> String:
	for b in p.find_children("*", "Button", true, false):
		if b.has_meta("tps_icon") and b.is_visible_in_tree() and not b.toggle_mode:
			var sb := b.get_theme_stylebox("normal") as StyleBoxFlat
			if sb == null or sb.bg_color != PUS.col("BUTTON_BG") or b.get_theme_color("font_color") != PUS.col("BUTTON_TEXT"):
				return "botón %s" % b.name
	var f := p.get_theme_stylebox("panel") as StyleBoxFlat
	return "" if f and f.bg_color == PUS.col("PANEL_BG") else "marco"
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ptl")
	await K.boot("smart")
	var tm = root.get_node("ThemeManager")
	var aui = get_first_node_in_group("adaptive_ui_manager")
	var m0 = tm.current_mode
	var names := ["model3d", "table", "layout", "light", "blend"]
	for n in names:
		var p: Control = aui._get_tool_panel(n)
		ok(not p.visible, "%s empieza oculto" % n)
		p.visible = true
		await wait()
		ok(bad(p) == "", "%s: pintado al abrir %s" % [n, bad(p)])
		for m in tm.THEMES:
			tm.set_mode(m)
			await wait(3)
			if bad(p) != "":
				ok(false, "%s: abierto, tema %s: %s" % [n, m, bad(p)])
		p.visible = false
		tm.set_mode(m0)
		await wait(3)
		p.visible = true
		await wait()
		ok(bad(p) == "", "%s: tema cambiado oculto %s" % [n, bad(p)])
		p.visible = false
	print("RESULT: OK" if fails == 0 else "RESULT: %d FAIL" % fails)
	quit(1 if fails else 0)
