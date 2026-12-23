# =============================================================================
# VECTOPEN — ESTILO COMÚN DE LOS PANELES DE HERRAMIENTA (Pincel, Bézier…)
# RUTA: res://script_gdscript/ui/components/tool_panel_style.gd
#
# UX-06 / UX-07: los paneles de Pincel y Bézier tenían colores escritos a mano
# (gris fijo en las tarjetas, fondo oscuro aunque el tema fuera claro, textos
# atenuados con «modulate»). Todo sale ahora de los colores del TEMA ACTUAL
# (ThemeManager vía ProUIStyle.col) con la misma estructura que el panel de
# Capas: cabeceras de sección en versalitas atenuadas, superficies con borde
# fino, botones-interruptor con el estilo del resto de la app.
# =============================================================================
extends RefCounted

## 2026-11-30: TODOS los paneles de herramienta con el estilo de Capas y del
## panel Texto (el que mejor queda): secciones PLANAS separadas por una línea
## fina, títulos de sección en minúscula y color de texto, mismos
## interruptores, casillas y desplegables. Antes unos usaban tarjetas
## grises, otros no, y los interruptores eran de tres tipos.
const SECTION_FONT := 11
const TITLE_FONT := 13

## Marco del panel FLOTANTE (Smart). Acoplado en el Inspector (Modern/Pro)
## lo quita ToolPanelDock: aquí no se toca.
static func apply_frame(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	_follow_icon_scale(panel)
	normalize_controls.call_deferred(panel)
	var p := panel.get_parent()
	if p and String(p.name) == "ToolPanelSlot":
		return
	if ProUIStyle.is_styled(panel, "frame", "panel"):
		return
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 12, ProUIStyle.col("BORDER"))
	sb.set_border_width_all(1)
	var shadow := Color.BLACK
	shadow.a = 0.22
	sb.shadow_color = shadow
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 4)
	panel.add_theme_stylebox_override("panel", sb)
	ProUIStyle.mark_styled(panel, "frame", "panel")

## Título del panel.
static func style_title(l: Label) -> void:
	if not is_instance_valid(l):
		return
	if l.get_theme_font_size("font_size") != TITLE_FONT or not l.has_theme_font_size_override("font_size"):
		l.add_theme_font_size_override("font_size", TITLE_FONT)
	ProUIStyle.set_color(l, "font_color", ProUIStyle.col("PANEL_TEXT"))

## Cabecera de sección como en Capas («CAPAS», «PÁGINAS»): versalitas,
## pequeña y atenuada.
static func style_section_label(l: Label) -> void:
	if not is_instance_valid(l):
		return
	l.uppercase = false
	var t := l.text.strip_edges()
	if t.length() > 1 and t == t.to_upper():
		l.text = t.substr(0, 1) + t.substr(1).to_lower()   # «ESTRUCTURA» → «Estructura»
	if l.get_theme_font_size("font_size") != SECTION_FONT or not l.has_theme_font_size_override("font_size"):
		l.add_theme_font_size_override("font_size", SECTION_FONT)
	ProUIStyle.set_color(l, "font_color", ProUIStyle.col("PANEL_TEXT"))

## Texto secundario (estado, ayuda): color atenuado del tema, no «modulate».
static func style_muted(l: Label) -> void:
	if not is_instance_valid(l):
		return
	l.modulate = Color.WHITE
	ProUIStyle.set_color(l, "font_color", ProUIStyle.col("TEXT_SECONDARY"))

## Etiqueta normal de una fila.
static func style_text(l: Label) -> void:
	if is_instance_valid(l):
		ProUIStyle.set_color(l, "font_color", ProUIStyle.col("PANEL_TEXT"))

## Superficie de una tarjeta / grupo (antes: negro al 8 % fijo).
static func style_card(pc: PanelContainer) -> void:
	if not is_instance_valid(pc):
		return
	if ProUIStyle.is_styled(pc, "card", "panel"):
		return
	# sección plana, SIN línea: los apartados se separan solo con aire
	# (diseño limpio, 2026-12-14)
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(0, 0, 0, 0)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 8
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	ProUIStyle.mark_styled(pc, "card", "panel")

## Mismos controles en todos los paneles: interruptores (CheckButton) de la
## app, casillas y desplegables con el estilo de Capas.
static func normalize_controls(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	for n in panel.find_children("*", "", true, false):
		if n is CheckButton:
			style_switch(n)
		elif n is CheckBox:
			ProUIStyle.style_check(n)
		elif n is OptionButton:
			ProUIStyle.style_option(n)
		elif n is LineEdit and n.get_script() == null and not n.get_parent().has_method("apply_theme") and not (n.get_parent() is SpinBox) \
				and not (n.get_parent().get_parent() is NumericField):   # el campo numérico ya trae su caja (salía doble)
			ProUIStyle.style_line_edit(n)

static var _sw := {}

## Interruptor dibujado con los colores del TEMA: encendido = verde de la
## app, apagado = gris suave (el PNG apagado era casi negro y pesaba mucho).
static func _switch_tex(on: bool, out: Vector2i = Vector2i(30, 18)) -> Texture2D:
	var track: Color = Color("2fb36a") if on else ProUIStyle.col("BORDER_STRONG")
	var key := "%s|%s|%s" % [on, track.to_html(), out]
	if _sw.has(key):
		return _sw[key]
	var s := 3   # supermuestreo para bordes suaves
	var w := 30 * s
	var h := 18 * s
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := h / 2.0
	var kr := r - 2.0 * s
	var kc := Vector2(w - r if on else r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var cx := clampf(p.x, r, w - r)
			if p.distance_to(Vector2(cx, r)) <= r:
				img.set_pixel(x, y, track)
			if p.distance_to(kc) <= kr:
				img.set_pixel(x, y, Color.WHITE)
	img.resize(out.x, out.y, Image.INTERPOLATE_LANCZOS)
	var tex := ImageTexture.create_from_image(img)
	_sw[key] = tex
	return tex

static func style_switch(cb: CheckButton) -> void:
	cb.add_theme_icon_override("checked", _switch_tex(true))
	cb.add_theme_icon_override("unchecked", _switch_tex(false))
	cb.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		cb.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	cb.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		cb.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT"))

## Botón de acción con icono del tema (o solo texto).
## Tamaño de icono de los paneles según Configuración ▸ Tamaño de iconos.
static func icon_px(base: int = 14) -> int:
	var px: int = load("res://script_gdscript/system/ui_scale.gd").scaled_icon_px(base)
	return px

## El panel se repinta (su _apply_theme) cuando cambia el tamaño de iconos en
## Configuración: antes solo lo seguían las barras, no los paneles.
static func _follow_icon_scale(panel: Control) -> void:
	if panel.has_meta(&"_tps_icon_follow") or not panel.has_method("_apply_theme") or not panel.is_inside_tree():
		return
	var svc = load("res://script_gdscript/system/ui_scale.gd").service(panel.get_tree())
	if svc == null or not svc.has_signal("icon_scale_changed"):
		return
	panel.set_meta(&"_tps_icon_follow", true)
	var wr: WeakRef = weakref(panel)
	svc.icon_scale_changed.connect(func(_s: float) -> void:
		var pn = wr.get_ref()
		if pn and pn.is_inside_tree():
			pn.call_deferred("_apply_theme"))

## Devuelve false si ya estaba así y no hubo que tocar nada.
static func style_action(b: Button, icon_path: String = "") -> bool:
	if not is_instance_valid(b):
		return false
	if icon_path != "":
		b.set_meta("tps_icon", icon_path)
	var path := String(b.get_meta("tps_icon", ""))
	var kind := "action%s%d" % [path, icon_px(14)]
	if ProUIStyle.is_styled(b, kind):
		return false
	if path != "":
		b.icon = ProUIStyle.icon(path, ProUIStyle.col("ICON_PRIMARY"), icon_px(14))
		b.expand_icon = false
	for st in ["normal", "hover", "pressed", "disabled"]:
		var bg: String = {"normal": "BUTTON_BG", "hover": "BUTTON_HOVER", "pressed": "BUTTON_PRESSED", "disabled": "BUTTON_BG"}[st]
		# sin azul al pulsar (UI_DESIGN regla 5): borde gris fuerte
		var border: String = "BORDER_STRONG" if st in ["pressed", "hover"] else "BORDER"
		var sb := ProUIStyle.flat(ProUIStyle.col(bg), 6, ProUIStyle.col(border), 8, 4)
		sb.set_border_width_all(1)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, ProUIStyle.col("BUTTON_TEXT"))
	b.add_theme_color_override("font_disabled_color", ProUIStyle.col("TEXT_DISABLED"))
	ProUIStyle.mark_styled(b, kind)
	return true

## Interruptor (uno de un grupo): activo = gris elevado con borde fino, como Capas.
static func style_toggle(b: Button, active: bool) -> void:
	if is_instance_valid(b):
		ProUIStyle.style_toggle(b, active)

## Separador fino con el color de borde del tema.
static func style_separator(s: HSeparator) -> void:
	if not is_instance_valid(s):
		return
	var line := StyleBoxLine.new()
	line.color = ProUIStyle.col("BORDER")
	line.thickness = 1
	s.add_theme_stylebox_override("separator", line)
