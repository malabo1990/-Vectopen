# =============================================================================
# Pestañas Capas / Páginas / Recursos y la zona de Páginas (retícula,
# página maestra) con el ratón ENCIMA, en el tema claro y en los 3 modos:
# el fondo al pasar el ratón tiene que ser gris claro (casi blanco) con el
# texto oscuro; las casillas, interruptores (toggle); ningún botón con el
# gris oscuro de Godot. Capturas en user://ui_tabs_hover/.
#   test/run_e2e.sh ui_tabs_hover_e2e
# =============================================================================
extends SceneTree

var K
var TM

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _hover(c: Control) -> void:
	# a la vista dentro de su zona con desplazamiento
	var p := c.get_parent()
	while p:
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(c)
			await K.frames(3)
			break
		p = p.get_parent()
	var ev := InputEventMouseMotion.new()
	ev.position = c.get_global_rect().get_center()
	ev.global_position = ev.position
	root.push_input(ev)
	await K.frames(3)

## Color pintado en el centro-izquierda del control (fondo, no el texto).
func _bg_px(c: Control) -> Color:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var r := c.get_global_rect()
	return img.get_pixelv(Vector2i(int(r.position.x + 2), int(r.get_center().y)))

func _layers() -> Node:
	for n in root.find_children("*", "", true, false):
		if n.has_method("_switch_left_tab") and (n as Control).is_visible_in_tree():
			return n
	return null

func _run() -> void:
	for mode in ["smart", "modern", "professional"]:
		K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_tabs_hover")
		if not await K.boot(mode):
			quit(1)
			return
		TM = root.get_node("ThemeManager")
		TM.set_mode("light")
		await K.frames(6)
		var ls := _layers()
		if ls == null:
			K.check("%s: panel de capas" % mode, false)
			continue
		ls._switch_left_tab("paginas")
		await K.frames(8)
		for b in [ls._tab_capas_btn, ls._tab_paginas_btn, ls._tab_recursos_btn]:
			await _hover(b)
			var px := await _bg_px(b)
			var fc: Color = b.get_theme_color("font_hover_color")
			K.check("%s: pestaña «%s» con el ratón: fondo claro y texto oscuro" % [mode, b.text],
				px.get_luminance() > 0.82 and fc.get_luminance() < 0.35, "fondo %s texto %s" % [px.to_html(false), fc.to_html(false)])
		# zona de Páginas: casillas = interruptores; botones sin gris oscuro
		var extras: Control = ls._paginas_panel
		var dark := []
		var checks := 0
		var toggles := 0
		for b in extras.find_children("*", "BaseButton", true, false):
			if not (b as Control).is_visible_in_tree():
				continue
			if b is CheckBox or b is CheckButton:
				checks += 1
				var ic: Texture2D = (b as Button).get_theme_icon("unchecked")
				if ic and ic.get_width() > ic.get_height() * 1.3:
					toggles += 1
			elif b is Button and not (b as Button).flat:
				await _hover(b)
				var px2 := await _bg_px(b)
				if px2.get_luminance() < 0.6:
					dark.append("%s %s" % [(b as Button).text, px2.to_html(false)])
		K.check("%s: Páginas: todas las casillas son interruptores" % mode, checks > 0 and toggles == checks, "%d de %d" % [toggles, checks])
		K.check("%s: Páginas: ningún botón gris oscuro al pasar el ratón" % mode, dark.is_empty(), str(dark))
		K.check("%s: el panel lateral entero en pantalla" % mode, (ls as Control).get_global_rect().position.x >= 0.0, str((ls as Control).get_global_rect()))
		var sc := extras.find_child("PageExtrasScroll", true, false) as ScrollContainer
		if sc:
			sc.scroll_vertical = 10000
			await K.frames(4)
		await K.shot("%s_paginas" % mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
