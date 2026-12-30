# =============================================================================
# VECTOPEN — PROFESSIONAL UI STYLE HELPERS
# RUTA: res://script_gdscript/ui/pro/pro_ui_style.gd
# Shared, theme-driven styling for the compact Professional mode widgets
# (ProStudio, ProTopBar, ProContextMenu). Every color comes from ThemeManager
# so all five themes render consistently.
# =============================================================================
class_name ProUIStyle
extends RefCounted

const UIScale = preload("res://script_gdscript/system/ui_scale.gd")

const FONT_SIZE := 11
const FONT_SIZE_SMALL := 10
const ROW_H := 20
const ICON_SIZE := 14
const BAR_ICON_SIZE := 16

static func icon_size(base: int = ICON_SIZE) -> int:
	return UIScale.scaled_icon_px(base)

static func bar_icon_size() -> int:
	return UIScale.scaled_icon_px(BAR_ICON_SIZE)

static func bar_button_size() -> Vector2:
	var ic := bar_icon_size()
	return Vector2(ic + 10, ic + 8)

static func bar_height() -> float:
	return maxf(34.0, bar_button_size().y + 10.0)

static var _icon_cache: Dictionary = {}

static func tm() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null("/root/ThemeManager")

## Theme color for a ThemeManager slot name, with a dark fallback.
static func col(slot_name: String) -> Color:
	var t := tm()
	if t:
		return t.get_color(t.Slot[slot_name])
	match slot_name:
		"PANEL_BG": return Color(0.125, 0.125, 0.125)
		"PANEL_SURFACE": return Color(0.145, 0.145, 0.145)
		"PANEL_TEXT", "ICON_PRIMARY": return Color(0.9, 0.9, 0.9)
		"TOOLBAR_BG", "INPUT_BG": return Color(0.094, 0.094, 0.094)
		"BORDER": return Color(0.22, 0.22, 0.22)
		"ACCENT": return Color(0.35, 0.5, 0.68)
	return Color(0.5, 0.5, 0.5)

static func is_dark() -> bool:
	var t := tm()
	return t.is_dark() if t else true

## Loads an SVG icon and recolors every opaque pixel to `color`, keeping alpha.
## Cached per (path, color, size) so theme switches stay cheap.
static func icon(path: String, color: Color, size: int = -1) -> Texture2D:
	if size <= 0:
		size = icon_size(ICON_SIZE)
	var key := "%s|%s|%d" % [path, color.to_html(), size]
	if _icon_cache.has(key):
		return _icon_cache[key]
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() != size or img.get_height() != size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			if a > 0.0:
				img.set_pixel(x, y, Color(color.r, color.g, color.b, a * color.a))
	var out := ImageTexture.create_from_image(img)
	_icon_cache[key] = out
	return out

static func flat(bg: Color, radius: int = 0, border: Color = Color(0, 0, 0, 0), margin_h: int = 0, margin_v: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if border.a > 0.0:
		sb.border_color = border
		sb.set_border_width_all(1)
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v
	return sb

static func label(text: String, muted: bool = true, size: int = FONT_SIZE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col("TEXT_SECONDARY") if muted else col("PANEL_TEXT"))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

## Flat toggle button: icon (tinted) or short text. Active state = raised chip
## with accent outline, the same language as the rest of the Pro panels.
static func toggle_button(text: String, icon_path: String = "", tooltip: String = "") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(ROW_H + 2, ROW_H)
	b.tooltip_text = tooltip
	b.set_meta("pro_icon_path", icon_path)
	if icon_path != "":
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = false
	else:
		b.text = text
	b.add_theme_font_size_override("font_size", FONT_SIZE_SMALL)
	style_toggle(b, false)
	return b

## Color «interactivo» del tema (el borde de la pestaña activa de Capas).
static func interactive() -> Color:
	var t := tm()
	if t and t.has_method("get_interactive_color"):
		return t.get_interactive_color()
	return col("ACCENT")

static func style_toggle(b: Button, active: bool) -> void:
	if not is_instance_valid(b):
		return
	# mismo estado y mismos colores del tema: nada que hacer (se llamaba en
	# cada cambio del inspector, ~0,3 ms por botón, también al arrastrar)
	var style_key := "%s|%s|%s|%s" % [active, interactive().to_html(), col("BUTTON_HOVER").to_html(), col("PANEL_BG").to_html()]
	if b.get_meta("_pro_toggle_key", "") == style_key:
		return
	b.set_meta("_pro_toggle_key", style_key)
	b.set_meta("pro_active", active)
	# Activo como las pestañas de Capas (UI_DESIGN regla 5): gris elevado y
	# borde fino del color interactivo (blanco en oscuro, azul fino en claro).
	var edge := interactive()
	var normal := flat(col("SURFACE_RAISED") if active else Color(0, 0, 0, 0), 3,
		edge if active else Color(0, 0, 0, 0), 4, 1)
	var hover := flat(col("BUTTON_HOVER"), 3, edge if active else Color(0, 0, 0, 0), 4, 1)
	var pressed := flat(col("BUTTON_PRESSED"), 3, Color(0, 0, 0, 0), 4, 1)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", flat(Color(0, 0, 0, 0), 3, Color(0, 0, 0, 0), 4, 1))
	b.add_theme_color_override("font_disabled_color", col("TEXT_DISABLED"))
	var text_col := col("PANEL_TEXT") if active else col("TEXT_SECONDARY")
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, text_col if key == "font_color" else col("PANEL_TEXT"))
	var path := String(b.get_meta("pro_icon_path", ""))
	if path != "":
		var sz := int(b.get_meta("pro_icon_size", -1))
		b.icon = icon(path, col("ICON_PRIMARY") if active else col("TEXT_SECONDARY"), sz)

## Plain icon/text action button (no persistent active state).
static func action_button(text: String, icon_path: String = "", tooltip: String = "") -> Button:
	var b := toggle_button(text, icon_path, tooltip)
	b.set_meta("pro_action", true)
	return b

## RENDIMIENTO: ¿`c` ya lleva puesto el estilo `kind` con los colores actuales?
## Se comprueba que el estilo aplicado sigue siendo el MISMO objeto que se puso
## (si otro código lo cambió, se vuelve a poner). Repintar sin cambios costaba
## 60–90 ms por panel en cada edición. Tras pintar: mark_styled().
static func is_styled(c: Control, kind: String, box: String = "normal") -> bool:
	var m: Array = c.get_meta(&"_styled", [])
	return m.size() == 2 and m[0] == kind + theme_stamp() and c.has_theme_stylebox_override(box) \
		and is_same(m[1], c.get_theme_stylebox(box))

static func mark_styled(c: Control, kind: String, box: String = "normal") -> void:
	c.set_meta(&"_styled", [kind + theme_stamp(), c.get_theme_stylebox(box)])

## Cambia cuando cambia algún color del tema.
static func theme_stamp() -> String:
	var t := tm()
	return "|%s|%d" % [t.current_mode, t._overrides.hash()] if t else ""

## Color de tema propio, solo si es distinto del que ya tiene.
static func set_color(c: Control, key: String, value: Color) -> void:
	if not c.has_theme_color_override(key) or c.get_theme_color(key) != value:
		c.add_theme_color_override(key, value)

static func style_line_edit(le: LineEdit) -> void:
	if is_styled(le, "line"):
		return
	le.add_theme_stylebox_override("normal", flat(col("INPUT_BG"), 3, col("INPUT_BORDER"), 5, 1))
	le.add_theme_stylebox_override("focus", flat(col("INPUT_BG"), 3, col("ACCENT"), 5, 1))
	le.add_theme_stylebox_override("read_only", flat(col("INPUT_BG"), 3, col("INPUT_BORDER"), 5, 1))
	le.add_theme_color_override("font_color", col("PANEL_TEXT"))
	le.add_theme_color_override("caret_color", col("PANEL_TEXT"))
	# Texto de ayuda («Ir a…»): sin esto salía casi blanco en el tema claro.
	le.add_theme_color_override("font_placeholder_color", col("TEXT_SECONDARY"))
	le.add_theme_font_size_override("font_size", FONT_SIZE)
	le.custom_minimum_size.y = ROW_H
	mark_styled(le, "line")

static func style_option(opt: OptionButton) -> void:
	if is_styled(opt, "option"):
		return
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size.y = ROW_H
	opt.add_theme_font_size_override("font_size", FONT_SIZE)
	opt.add_theme_stylebox_override("normal", flat(col("INPUT_BG"), 3, col("INPUT_BORDER"), 8, 0))
	opt.add_theme_stylebox_override("hover", flat(col("INPUT_HOVER"), 3, col("INPUT_BORDER"), 8, 0))
	opt.add_theme_stylebox_override("pressed", flat(col("INPUT_HOVER"), 3, col("ACCENT"), 8, 0))
	opt.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		opt.add_theme_color_override(key, col("PANEL_TEXT"))
	opt.add_theme_icon_override("arrow", icon("res://icon/UI/nav-arrow-down.svg", col("TEXT_SECONDARY"), 10))
	style_popup(opt.get_popup())
	mark_styled(opt, "option")

## Compact desktop-style popup menu, used by dropdowns and the Pro context menu.
static func style_popup(pop: PopupMenu) -> void:
	if not is_instance_valid(pop):
		return
	var panel := flat(col("PANEL_SURFACE"), 4, col("BORDER_STRONG"), 4, 4)
	panel.shadow_color = Color(0, 0, 0, 0.35 if is_dark() else 0.15)
	panel.shadow_size = 6
	panel.shadow_offset = Vector2(0, 2)
	pop.add_theme_stylebox_override("panel", panel)
	pop.add_theme_stylebox_override("hover", flat(col("BUTTON_HOVER"), 3))   # gris neutro, no azul
	var sep := StyleBoxLine.new()
	sep.color = col("BORDER")
	sep.thickness = 1
	pop.add_theme_stylebox_override("separator", sep)
	pop.add_theme_font_size_override("font_size", FONT_SIZE + 1)
	pop.add_theme_constant_override("v_separation", 6)
	pop.add_theme_constant_override("h_separation", 8)
	pop.add_theme_constant_override("item_start_padding", 8)
	pop.add_theme_constant_override("item_end_padding", 10)
	pop.add_theme_color_override("font_color", col("PANEL_TEXT"))
	pop.add_theme_color_override("font_hover_color", col("PANEL_TEXT"))
	pop.add_theme_color_override("font_accelerator_color", col("TEXT_MUTED"))
	pop.add_theme_color_override("font_disabled_color", col("TEXT_DISABLED"))
	pop.add_theme_color_override("font_separator_color", col("TEXT_MUTED"))
	var arrow := icon("res://icon/UI/nav-arrow-right.svg", col("TEXT_SECONDARY"), 10)
	pop.add_theme_icon_override("submenu", arrow)
	pop.add_theme_icon_override("submenu_mirrored", icon("res://icon/UI/nav-arrow-left.svg", col("TEXT_SECONDARY"), 10))
	var check := icon("res://icon/UI/badge-check.svg", col("PANEL_TEXT"), 12)
	if check:
		pop.add_theme_icon_override("checked", check)
		pop.add_theme_icon_override("radio_checked", check)

## HSlider with a thin theme-colored track: the engine default is a dark bar
## that looks broken on light themes.
static func style_slider(s: Slider) -> void:
	s.focus_mode = Control.FOCUS_NONE
	var vertical := s is VSlider
	if vertical:
		s.custom_minimum_size.x = maxf(s.custom_minimum_size.x, ROW_H)
	else:
		s.custom_minimum_size.y = ROW_H
	# The track thickness comes from the margins across the slider axis
	var track := flat(col("INPUT_BG"), 2, col("INPUT_BORDER"))
	var fill := flat(col("ACCENT"), 2)
	for sb in [track, fill]:
		if vertical:
			sb.content_margin_left = 1
			sb.content_margin_right = 1
		else:
			sb.content_margin_top = 1
			sb.content_margin_bottom = 1
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob := _knob_texture(col("PANEL_TEXT") if is_dark() else Color.WHITE, col("BORDER_STRONG"))
	s.add_theme_icon_override("grabber", knob)
	s.add_theme_icon_override("grabber_highlight", knob)
	s.add_theme_icon_override("grabber_disabled", knob)
	s.add_theme_constant_override("center_grabber", 0)

## Slider SUAVE (2026-12-14) para Capas / Páginas / Recursos: el mismo en
## las tres pestañas (antes uno era el de Godot y otro una raya de 2 px).
## Pensado para baja visión: pista redondeada de 6 px, la parte llena en el
## color de acento, botón redondo de 16 px con aro de acento y bordes
## suavizados; al pasar el ratón el aro se engorda.
static func style_slider_soft(s: Slider) -> void:
	s.focus_mode = Control.FOCUS_NONE
	var vertical := s is VSlider
	if vertical:
		s.custom_minimum_size.x = maxf(s.custom_minimum_size.x, 22)
	else:
		s.custom_minimum_size.y = maxf(s.custom_minimum_size.y, 22)
	var acc := col("ACCENT")
	var track_col := Color(col("PANEL_TEXT"), 0.16)
	var track := flat(track_col, 3)
	var fill := flat(acc, 3)
	for sb in [track, fill]:
		(sb as StyleBoxFlat).anti_aliasing = true
		if vertical:
			sb.content_margin_left = 3
			sb.content_margin_right = 3
		else:
			sb.content_margin_top = 3
			sb.content_margin_bottom = 3
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	var face := Color.WHITE
	s.add_theme_icon_override("grabber", _soft_knob(face, acc, 2.0))
	s.add_theme_icon_override("grabber_highlight", _soft_knob(face, acc, 3.5))
	s.add_theme_icon_override("grabber_disabled", _soft_knob(Color(face, 0.5), Color(acc, 0.5), 2.0))
	s.add_theme_constant_override("center_grabber", 0)
	s.add_theme_constant_override("grabber_offset", 0)

## Botón redondo de 16 px con aro, bordes suavizados (antialias por cobertura).
static func _soft_knob(face: Color, ring: Color, ring_w: float) -> Texture2D:
	var key := "softknob|%s|%s|%.1f" % [face.to_html(), ring.to_html(), ring_w]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var n := 16
	var r_out := 7.5
	var r_in := r_out - ring_w
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n / 2.0, n / 2.0)
	for y in n:
		for x in n:
			# 4×4 muestras por píxel
			var cov_all := 0.0
			var cov_face := 0.0
			for sy in 4:
				for sx in 4:
					var d := Vector2(x + (sx + 0.5) / 4.0, y + (sy + 0.5) / 4.0).distance_to(c)
					if d <= r_out:
						cov_all += 1.0
						if d <= r_in:
							cov_face += 1.0
			cov_all /= 16.0
			cov_face /= 16.0
			if cov_all <= 0.0:
				continue
			var k: float = cov_face / cov_all
			var px: Color = ring.lerp(face, k)
			px.a *= cov_all
			img.set_pixel(x, y, px)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex

static func _knob_texture(fill_col: Color, ring: Color) -> Texture2D:
	var key := "knob|%s|%s" % [fill_col.to_html(), ring.to_html()]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var n := 12
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n / 2.0 - 0.5, n / 2.0 - 0.5)
	for y in n:
		for x in n:
			var d := Vector2(x, y).distance_to(c)
			if d <= 4.6:
				img.set_pixel(x, y, fill_col)
			elif d <= 5.6:
				img.set_pixel(x, y, ring)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex

static func style_check(cb: CheckBox) -> void:
	if is_styled(cb, "check", "focus"):
		return
	cb.focus_mode = Control.FOCUS_NONE
	cb.add_theme_font_size_override("font_size", FONT_SIZE)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		cb.add_theme_color_override(key, col("PANEL_TEXT"))
	cb.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# fila limpia, alineada con las etiquetas: la caja con borde (azul al
	# encender) de unas filas sí y otras no despistaba (2026-12-30)
	for st in ["normal", "pressed", "disabled", "hover", "hover_pressed"]:
		var sb := flat(col("BUTTON_HOVER") if st.begins_with("hover") else Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 0, 2)
		cb.add_theme_stylebox_override(st, sb)
	# interruptor (toggle) como en toda la app, no la casilla cuadrada
	var TPS = load("res://script_gdscript/ui/components/tool_panel_style.gd")
	# 26×16: no hace más alta la fila que la casilla de antes
	cb.add_theme_icon_override("checked", TPS._switch_tex(true, Vector2i(26, 16)))
	cb.add_theme_icon_override("unchecked", TPS._switch_tex(false, Vector2i(26, 16)))
	cb.add_theme_constant_override("h_separation", 8)
	mark_styled(cb, "check", "focus")

static func _check_texture(on: bool) -> Texture2D:
	var box_bg := col("ACCENT") if on else col("INPUT_BG")
	var border := col("ACCENT") if on else col("BORDER_STRONG")
	var key := "check|%s|%s|%s" % [on, box_bg.to_html(), border.to_html()]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var n := 12
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var edge := x == 0 or y == 0 or x == n - 1 or y == n - 1
			img.set_pixel(x, y, border if edge else box_bg)
	if on:
		# Check mark polyline: (3,6) -> (5,8) -> (9,3)
		for p in [Vector2i(3, 6), Vector2i(4, 7), Vector2i(5, 8), Vector2i(6, 7), Vector2i(7, 6), Vector2i(8, 5), Vector2i(9, 4)]:
			img.set_pixel(p.x, p.y, Color.WHITE)
			img.set_pixel(p.x, p.y - 1, Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex

static func vsep() -> Control:
	var s := ColorRect.new()
	s.color = col("BORDER")
	s.custom_minimum_size = Vector2(1, 16)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

static func hline() -> Control:
	var s := ColorRect.new()
	s.color = col("BORDER")
	s.custom_minimum_size = Vector2(0, 1)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


## ¿El punto cae en `c` o en algo que flota desde él (hijos «top_level» como
## la paleta del selector de color)? Para cerrar popovers al pulsar FUERA sin
## cerrarlos al usar sus partes flotantes (UX-20).
static func hit_deep(c: Control, p: Vector2) -> bool:
	if not is_instance_valid(c) or not c.is_visible_in_tree():
		return false
	if c.get_global_rect().has_point(p):
		return true
	for n in c.find_children("*", "Control", true, false):
		var k := n as Control
		if not (k.top_level and k.is_visible_in_tree()):
			continue
		# Solo las partes que reciben el ratón (el contenedor invisible de la
		# paleta es grande y deja pasar los clics: no cuenta).
		for q in [k] + k.find_children("*", "Control", true, false):
			var qc := q as Control
			if qc.mouse_filter != Control.MOUSE_FILTER_IGNORE and qc.is_visible_in_tree() and qc.get_global_rect().has_point(p):
				return true
	return false
