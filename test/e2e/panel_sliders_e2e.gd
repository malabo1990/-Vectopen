extends SceneTree
## Capas / Páginas / Recursos: los tres sliders con el MISMO estilo suave
## (pista de 6 px redondeada, parte llena de acento, botón de 16 px con aro).
## Antes Capas usaba el slider de Godot y los otros una raya de 2 px.
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://panel_sliders")
	if not await K.boot("smart"):
		quit(1); return
	var ls = root.find_child("LayerSystem", true, false)
	if ls == null:
		for n in root.find_children("*", "", true, false):
			if n.has_method("_switch_left_tab"):
				ls = n; break
	K.check("hay panel de capas", ls != null)
	var got := {}
	for tab in ["capas", "paginas", "recursos"]:
		ls._switch_left_tab(tab)
		await K.frames(6)
		var s: Slider = null
		match tab:
			"capas": s = ls._slider_opacity
			"paginas": s = root.find_child("ThumbSize", true, false) as Slider
			"recursos": s = ls._recursos_panel.find_child("Zoom", true, false) as Slider
		var ok: bool = s != null and s.is_visible_in_tree()
		var tr_sb = s.get_theme_stylebox("slider") if s else null
		var knob = s.get_theme_icon("grabber") if s else null
		K.check("%s: slider visible con estilo suave (pista 6 px, botón 16 px)" % tab, ok and tr_sb is StyleBoxFlat and int(tr_sb.content_margin_top) == 3 and knob and knob.get_width() == 16, "%s %s" % [tr_sb, knob.get_width() if knob else -1])
		if s:
			got[tab] = [tr_sb.bg_color if tr_sb is StyleBoxFlat else null, (s.get_theme_stylebox("grabber_area") as StyleBoxFlat).bg_color if s.get_theme_stylebox("grabber_area") is StyleBoxFlat else null]
			var r: Rect2 = s.get_global_rect().grow(18)
			await K.shot("slider_" + tab)
			print("RECT ", tab, " ", r)
	K.check("los tres sliders son iguales", got.size() == 3 and got["capas"] == got["paginas"] and got["paginas"] == got["recursos"], str(got))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
