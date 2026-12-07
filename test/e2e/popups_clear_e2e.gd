# =============================================================================
# Ventanitas que se colocan solas (Tamaño de página, Tonos del color) en
# Modern y Pro: a 10 px de las reglas y del lateral, sin taparlos.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func _gaps(name: String, r: Rect2, mode: String) -> void:
	var rh: Control = root.find_child("regla horizontal", true, false)
	var rv: Control = root.find_child("regla vertical", true, false)
	var side: Control = root.find_child("DockedInspector" if mode == "modern" else "ProStudio", true, false)
	var top := r.position.y - rh.get_global_rect().end.y
	var right := side.get_global_rect().position.x - r.end.x
	var left := r.position.x - rv.get_global_rect().end.x
	K.check("%s/%s: no tapa la regla ni el lateral (≥ 8 px)" % [mode, name], top >= 8.0 and right >= 8.0 and left >= 8.0,
		"arriba %.0f · derecha %.0f · izquierda %.0f" % [top, right, left])
func _run() -> void:
	for mode in ["professional", "modern"]:
		K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://popups_clear")
		if not await K.boot(mode):
			quit(1); return
		var api = K.api
		await K.artboard(Vector2(900, 600), "P", Color.WHITE)
		var r: Node2D = api.add_rect(Vector2(300, 300), Vector2(160, 120))
		api.select([r])
		await K.frames(10)
		# Tamaño de página
		var opened := false
		if mode == "professional":
			var ps: Node = root.find_child("ProStudio", true, false)
			ps._toggle_presets_window()
			await K.frames(6)
			_gaps("Tamaño de página", (ps._config_window as Control).get_global_rect(), mode)
			ps._toggle_presets_window()
		else:
			for tp in root.find_children("*", "", true, false):
				if tp.get_script() and String(tp.get_script().resource_path).ends_with("transform_panel.gd") and (tp as Control).is_visible_in_tree():
					if not is_instance_valid(tp._config_window): tp._init_config_window()
					if is_instance_valid(tp._config_window):
						tp._config_window.visible = true
						tp._position_config_window()
						await K.frames(6)
						_gaps("Tamaño de página (Transformar)", (tp._config_window as Control).get_global_rect(), mode)
						tp._config_window.visible = false
					break
			for n in root.find_children("*", "", true, false):
				if n.get_script() and String(n.get_script().resource_path).ends_with("page_section.gd") and n.is_visible_in_tree():
					n._toggle_presets()
					opened = true
					await K.frames(6)
					_gaps("Tamaño de página", (n._presets as Control).get_global_rect(), mode)
					n._toggle_presets()
					break
		# Tonos del color: abrir el selector y su paleta
		var pk: Control = null
		for n in root.find_children("pickr_color_windows", "Control", true, false):
			pk = n
		if mode == "professional":
			var ps2: Node = root.find_child("ProStudio", true, false)
			ps2._select_tab_a(0) if ps2.has_method("_select_tab_a") else null
			await K.frames(4)
			for n in root.find_children("*", "", true, false):
				if n.get_script() and String(n.get_script().resource_path).ends_with("managercolor_pickrColor.gd") and (n as Control).is_visible_in_tree():
					pk = n
		elif pk:
			pk.visible = true
		await K.frames(6)
		if pk:
			var pal: Control = pk.get_node_or_null("palleteColor")
			if pal:
				pal.visible = true
				await K.frames(8)
				var panel: Control = pal.get_node("Panel_ multicolor")
				_gaps("Tonos del color", panel.get_global_rect(), mode)
				pal.visible = false
		await K.shot(mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
