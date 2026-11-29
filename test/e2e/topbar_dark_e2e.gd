## Barra superior de Modern en tema OSCURO: todos los botones (Vista previa,
## Shader, Script, Vectorizar, Complementos, Deshacer…) con el fondo del tema,
## no blancos; al arrancar y al cambiar de tema con la app abierta.
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func check_bar(label: String) -> void:
	var tm = root.get_node("ThemeManager")
	var want: Color = tm.get_color(tm.Slot.BUTTON_BG)
	var bar: Node = root.find_children("*", "PanelContainer", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("modern_top_bar.gd")).front()
	var bad := []
	var n := 0
	for b in bar.find_children("*", "Button", true, false):
		if not (b as Button).is_visible_in_tree():
			continue
		var sb := (b as Button).get_theme_stylebox("normal") as StyleBoxFlat
		if sb == null:
			continue
		n += 1
		if not sb.bg_color.is_equal_approx(want):
			bad.append("%s %s" % [b.name, sb.bg_color])
	K.check("%s: %d botones con el fondo del tema" % [label, n], bad.is_empty() and n >= 8, str(bad))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://topbar_dark")
	if not await K.boot("modern"):
		quit(1)
		return
	var tm = root.get_node("ThemeManager")
	tm.set_mode("light")
	await K.frames(10)
	check_bar("claro")
	tm.set_mode("dark")
	await K.frames(10)
	check_bar("cambio a oscuro")
	await K.shot("barra_oscura")
	tm.set_mode("light")
	await K.frames(10)
	check_bar("vuelta a claro")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
