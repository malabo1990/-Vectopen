# =============================================================================
# LINT DE INTERFAZ EN PROFUNDIDAD (app real, ventana en la Huion)
# Modos Smart / Modern / Pro × tema claro / oscuro × 1366×768 y maximizada,
# con nada, una figura y un texto seleccionados. Para cada control visible:
#   · FUERA: se sale de la ventana (y ningún contenedor con scroll/recorte lo
#     justifica);
#   · CORTADO: Label / Button con texto más ancho que su caja (recortado o
#     con «…»);
#   · PEQUEÑO: botón pulsable de menos de 18×18 px;
#   · CONTRASTE: texto con contraste < 3:1 contra el fondo real (píxeles de
#     la captura alrededor del control).
# Informe: user://ui_lint/informe.txt (+ capturas por estado).
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/ui_lint_deep_e2e.gd      (LINT_MODES=smart,modern)
# =============================================================================
extends SceneTree

var K
var OUT := "user://ui_lint"
var issues: Dictionary = {}     # clave única -> texto
var counts := {"FUERA": 0, "CORTADO": 0, "PEQUEÑO": 0, "CONTRASTE": 0}
var _img: Image = null

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _path(n: Node) -> String:
	var parts: Array[String] = []
	var c: Node = n
	var depth := 0
	while c and c != root and depth < 5:
		parts.push_front(String(c.name))
		c = c.get_parent()
		depth += 1
	return "/".join(parts)

func _clipped_by_ancestor(c: Control) -> bool:
	var p := c.get_parent()
	while p:
		if p is ScrollContainer or (p is Control and (p as Control).clip_contents):
			return true
		if p is Window and p != root:
			return true
		p = p.get_parent()
	return false

func _in_popup(c: Node) -> bool:
	var p := c.get_parent()
	while p:
		if p is Window and p != root:
			return true
		p = p.get_parent()
	return false

func _lum(c: Color) -> float:
	var f := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * f.call(c.r) + 0.7152 * f.call(c.g) + 0.0722 * f.call(c.b)

func _contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## Fondo real: mediana de luminancia de 8 píxeles del borde del control.
func _bg_at(r: Rect2) -> Color:
	if _img == null:
		return Color.TRANSPARENT
	var pts := [r.position + Vector2(1, 1), Vector2(r.end.x - 2, r.position.y + 1), Vector2(r.position.x + 1, r.end.y - 2),
		r.end - Vector2(2, 2), Vector2(r.get_center().x, r.position.y + 1), Vector2(r.get_center().x, r.end.y - 2),
		Vector2(r.position.x + 1, r.get_center().y), Vector2(r.end.x - 2, r.get_center().y)]
	var cols: Array = []
	for p in pts:
		var x := clampi(int(p.x), 0, _img.get_width() - 1)
		var y := clampi(int(p.y), 0, _img.get_height() - 1)
		cols.append(_img.get_pixel(x, y))
	cols.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
	return cols[cols.size() / 2]

func _add(kind: String, state: String, c: Control, detail: String) -> void:
	var key := kind + "|" + _path(c) + "|" + state.get_slice("·", 0)
	if issues.has(key):
		return
	issues[key] = "%-9s %-28s %s  — %s" % [kind, state, _path(c), detail]
	counts[kind] += 1

func _text_of(c: Control) -> String:
	if c is Label:
		return (c as Label).text
	if c is Button:
		return (c as Button).text
	return ""

func _lint(state: String) -> void:
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo no llega ningún dibujo
	await RenderingServer.frame_post_draw
	_img = root.get_texture().get_image()
	var vp := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	for n in root.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or _in_popup(c):
			continue
		var r := c.get_global_rect()
		if r.size.x < 1.0 or r.size.y < 1.0 or c.modulate.a < 0.1:
			continue
		# FUERA
		if not vp.grow(1.0).encloses(r) and not _clipped_by_ancestor(c) and r.intersects(vp) == false:
			_add("FUERA", state, c, "rect %s fuera de %s" % [r, vp.size])
		elif not vp.grow(1.0).encloses(r) and not _clipped_by_ancestor(c) and (c is Button or c is Label or c is LineEdit or c is Range):
			_add("FUERA", state, c, "rect %s se sale de %s" % [r, vp.size])
		var txt := _text_of(c)
		if txt.strip_edges() != "" and (c is Label or c is Button):
			var font := c.get_theme_font("font")
			var fs := c.get_theme_font_size("font_size")
			if font:
				var tw := font.get_string_size(txt.get_slice("\n", 0), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var avail := r.size.x
				if c is Button:
					var sb := c.get_theme_stylebox("normal")
					avail -= (sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)) if sb else 0.0
					var ic: Texture2D = (c as Button).icon
					if ic:
						avail -= minf(ic.get_width(), r.size.y) + c.get_theme_constant("h_separation")
				var cut := false
				if c is Label:
					var lb := c as Label
					cut = (lb.clip_text or lb.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING) and lb.autowrap_mode == TextServer.AUTOWRAP_OFF and tw > avail + 1.0
				else:
					var bt := c as Button
					cut = (bt.clip_text or bt.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING) and tw > avail + 1.0
				if cut:
					_add("CORTADO", state, c, "«%s» necesita %d px, tiene %d" % [txt.left(40), tw, avail])
			# CONTRASTE (solo textos sin fondo propio especial y opacos)
			var fc: Color = c.get_theme_color("font_color")
			if c is Button and (c as Button).disabled:
				fc = c.get_theme_color("font_disabled_color")
			if c is Label and (c as Label).label_settings and (c as Label).label_settings.font_color:
				fc = (c as Label).label_settings.font_color
			fc = fc * c.get_global_transform_with_canvas().get_scale().x / maxf(0.001, c.get_global_transform_with_canvas().get_scale().x)
			var mod := c.modulate
			var p := c.get_parent()
			while p is CanvasItem:
				mod *= (p as CanvasItem).modulate * (p as CanvasItem).self_modulate
				p = p.get_parent()
			if mod.a > 0.6 and fc.a > 0.5 and not (c is Button and (c as Button).disabled):
				var bg := _bg_at(r)
				var eff := Color(fc.r * mod.r, fc.g * mod.g, fc.b * mod.b)
				eff = bg.lerp(eff, fc.a * mod.a)
				var k := _contrast(eff, bg)
				if k < 3.0:
					_add("CONTRASTE", state, c, "«%s» %.1f:1 (texto %s, fondo %s)" % [txt.left(30), k, eff.to_html(false), bg.to_html(false)])
		# PEQUEÑO
		if c is BaseButton and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and not (c is CheckBox and _text_of(c) != ""):
			if r.size.x < 18.0 or r.size.y < 18.0:
				_add("PEQUEÑO", state, c, "%dx%d px" % [r.size.x, r.size.y])

func _shot(name: String) -> void:
	if _img:
		_img.save_png(OUT.path_join(name + ".png"))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	DirAccess.make_dir_recursive_absolute(OUT)
	var modes := ["smart", "modern", "professional"]
	if OS.get_environment("LINT_MODES") != "":
		modes = OS.get_environment("LINT_MODES").split(",")
	if not await K.boot(modes[0]):
		quit(1)
		return
	var ab: Node2D = await K.artboard(Vector2(1000, 700), "Lint", Color.WHITE)
	var rect: Node2D = K.api.add_rect(Vector2(240, 200), Vector2(240, 160)) if K.api.has_method("add_rect") else null
	var txt: Node2D = K.api.add_text(Vector2(450, 160), "Texto de prueba", 32) if K.api.has_method("add_text") else null
	await K.look_at(ab)
	var gui := root.get_node("GlobalUI")
	var tm := root.get_node("ThemeManager")
	var sizes := [["1366", Vector2i(1366, 768)], ["max", Vector2i.ZERO]]
	for mode in modes:
		gui.set_ui_mode(mode)
		await K.frames(20)
		for theme in ["light", "dark"]:
			tm.set_mode(theme)
			await K.frames(10)
			for sz in sizes:
				if sz[1] == Vector2i.ZERO:
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
				else:
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
					DisplayServer.window_set_size(sz[1])
				await K.frames(25)
				for sel in [["nada", null], ["figura", rect], ["texto", txt]]:
					if sel[1] == null and sel[0] != "nada":
						continue
					K.sm.set_selection([] if sel[1] == null else [sel[1]])
					K.ic._sync_selection()
					await K.frames(12)
					var state := "%s·%s·%s·%s" % [mode, theme, sz[0], sel[0]]
					await _lint(state)
					if theme == "light":
						_shot(state.replace("·", "_"))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	var lines: Array = issues.values()
	lines.sort()
	var f := FileAccess.open(OUT.path_join("informe.txt"), FileAccess.WRITE)
	f.store_line("RESUMEN %s" % [counts])
	for l in lines:
		f.store_line(l)
	f.close()
	print("LINT RESUMEN ", counts)
	for l in lines.slice(0, 200):
		print("LINT ", l)
	print("RESULT: DONE")
	quit(0)
