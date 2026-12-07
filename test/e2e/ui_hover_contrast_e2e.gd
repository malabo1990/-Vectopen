# =============================================================================
# CONTRASTE AL PASAR EL RATÓN (tema claro y oscuro): para cada botón visible
# de los paneles (Capas, Páginas, Recursos, inspector…) se calcula el color
# del texto y del icono en «hover» y en «hover + pulsado» contra el fondo que
# se pinta en ese estado. Antes, en el tema claro, un botón activado (toggle)
# con el ratón encima salía con el fondo oscuro de Godot o texto BLANCO sobre
# gris claro. Además saca capturas de Capas / Páginas / Recursos.
#   test/run_e2e.sh ui_hover_contrast_e2e
#   E2E_ENV="HOVER_MODES=smart" para un solo modo
# =============================================================================
extends SceneTree

var K
var TM

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _lum(c: Color) -> float:
	var f := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * f.call(c.r) + 0.7152 * f.call(c.g) + 0.0722 * f.call(c.b)

func _contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## Fondo detrás del control: el primer panel/estilo opaco de sus padres.
func _under(c: Control) -> Color:
	var n: Node = c.get_parent()
	while n:
		if n is Control:
			for key in [["panel", ""], ["normal", ""]]:
				if (n as Control).has_theme_stylebox(key[0]):
					var sb = (n as Control).get_theme_stylebox(key[0])
					if sb is StyleBoxFlat and (sb as StyleBoxFlat).bg_color.a > 0.5 and (n is PanelContainer or n is Panel):
						return (sb as StyleBoxFlat).bg_color
		n = n.get_parent()
	return TM.get_color(TM.Slot.PANEL_BG)

func _bg(b: Button, state: String) -> Color:
	var under := _under(b)
	if b.flat:
		return under
	var sb = b.get_theme_stylebox(state)
	if sb is StyleBoxFlat:
		var f := sb as StyleBoxFlat
		return under.lerp(Color(f.bg_color, 1.0), f.bg_color.a)
	return under

func _audit(tag: String) -> int:
	var bad := 0
	var seen := 0
	for n in root.find_children("*", "Button", true, false):
		var b := n as Button
		if not b.is_visible_in_tree() or b.disabled or b.get_global_rect().size.x < 4:
			continue
		seen += 1
		var states := [["hover", "font_hover_color", "icon_hover_color"]]
		if b.toggle_mode and b.button_pressed:
			states.append(["hover_pressed", "font_hover_pressed_color", "icon_hover_pressed_color"])
		for st in states:
			var sname: String = st[0]
			if sname == "hover_pressed" and not b.has_theme_stylebox("hover_pressed"):
				sname = "pressed"
			var bg := _bg(b, sname)
			var who := "%s «%s» %s" % [b.get_class(), b.text.left(24) if b.text != "" else b.tooltip_text.left(30), String(b.get_path()).get_file()]
			if b.text.strip_edges() != "":
				var fc: Color = b.get_theme_color(st[1])
				var cr := _contrast(fc, bg)
				if cr < 2.6:
					bad += 1
					print("BAD %s %s texto %s sobre %s (%.2f) %s" % [tag, st[0], fc.to_html(false), bg.to_html(false), cr, who])
			if b.icon and not b.get_meta("icon_untinted", false):
				var ic: Color = b.get_theme_color(st[2])
				var ci := _contrast(ic, bg)
				if ci < 2.0:
					bad += 1
					print("BAD %s %s icono %s sobre %s (%.2f) %s" % [tag, st[0], ic.to_html(false), bg.to_html(false), ci, who])
	print("INFO %s botones revisados=%d" % [tag, seen])
	return bad

func _layers() -> Node:
	for n in root.find_children("*", "", true, false):
		if n.has_method("_switch_left_tab") and (n as Control).is_visible_in_tree():
			return n
	return null

func _run() -> void:
	var modes := OS.get_environment("HOVER_MODES").split(",", false) if OS.has_environment("HOVER_MODES") else PackedStringArray(["smart", "modern", "professional"])
	var total := 0
	for mode in modes:
		K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://ui_hover")
		if not await K.boot(mode):
			quit(1)
			return
		TM = root.get_node("ThemeManager")
		var api = K.api
		var ab: Node2D = await K.artboard(Vector2(900, 600), "P", Color.WHITE)
		api.add_artboard(Vector2(600, 400), "P2")
		var r: Node2D = api.add_rect(ab.global_position + Vector2(200, 200), Vector2(160, 120))
		api.select([r])
		await K.frames(10)
		for theme in ["light", "dark"]:
			TM.set_mode(theme)
			await K.frames(8)
			var ls := _layers()
			for tab in ["capas", "paginas", "recursos"]:
				if ls:
					ls._switch_left_tab(tab)
					await K.frames(8)
				total += _audit("%s/%s/%s" % [mode, theme, tab])
				if theme == "light":
					await K.shot("%s_%s" % [mode, tab])
			if ls:
				ls._switch_left_tab("capas")
		TM.set_mode("light")
		await K.frames(4)
	K.check("contraste suficiente al pasar el ratón (texto ≥ 2.6, icono ≥ 2.0)", total == 0, "%d fallos" % total)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
