extends Control

## Barra vertical de herramientas (izquierda del lienzo).
##
## Mismo lenguaje visual que el panel de capas: superficie blanca sin marco ni
## sombra, esquinas redondeadas y chips de botón que sólo se ven al pasar el
## ratón. La herramienta ACTIVA se marca con un chip gris claro y el icono en
## NEGRO; las inactivas van en gris medio. Sin azul. Los iconos SVG del proyecto
## son negros, así que se reconvierten a blanco (`_blanco`) para poder teñirlos
## claros u oscuros con `icon_*_color` (el modulate MULTIPLICA: un negro no se
## puede aclarar).

const UIScale = preload("res://script_gdscript/system/ui_scale.gd")
const _ICON_PX := 20
const _ICONO_OFF := Color(0.44, 0.44, 0.47, 1.0)   # inactiva: gris medio, legible
const _ICONO_HOVER := Color(0.10, 0.10, 0.11, 1.0) # al pasar el ratón: negro
const _ICONO_ON := Color(0.10, 0.10, 0.11, 1.0)    # activa: negro

static var _blanco_cache: Dictionary = {}

var _tool_activa: String = "select"

func _ready() -> void:
	call_deferred("_init_toolbar")

func _init_toolbar() -> void:
	# Fusión, Cuchillo, Tijeras y Borrador vectorial ya NO van sueltos en la
	# barra (pedido del usuario): la Fusión está en el panel Efectos (con 2+
	# objetos), el corte en «Bézier y nodos» y el borrador en «Pincel».
	_add_smart_fill()
	_preparar_iconos()
	_conectar_botones()
	_aplicar_tema()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
		tm.theme_changed.connect(_on_theme_changed)
	# Atajos de teclado (V/M/B/T…) cambian de herramienta sin pasar por el botón;
	# ToolManager emite `data_tool_changed` para las que gestiona.
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("data_tool_changed") and not ge.data_tool_changed.is_connected(_on_data_tool_changed):
		ge.data_tool_changed.connect(_on_data_tool_changed)
	var sc := UIScale.service(get_tree())
	if sc and sc.has_signal("icon_scale_changed") and not sc.icon_scale_changed.is_connected(_on_icon_scale_changed):
		sc.icon_scale_changed.connect(_on_icon_scale_changed)
	var gui := get_node_or_null("/root/GlobalUI")
	if gui:
		if gui.has_signal("ui_mode_changed") and not gui.ui_mode_changed.is_connected(_on_ui_mode_changed):
			gui.ui_mode_changed.connect(_on_ui_mode_changed)
		if gui.has_signal("layout_prefs_changed") and not gui.layout_prefs_changed.is_connected(_aplicar_tema):
			gui.layout_prefs_changed.connect(_aplicar_tema)

## Relleno inteligente (0.3.3), junto al degradado de malla. Por código: las
## escenas .tscn no se editan a mano.
func _add_smart_fill() -> void:
	var mesh := get_node_or_null("button_toolmesh") as Button
	if mesh == null or has_node("button_toolsmartfill"):
		return
	var b := Button.new()
	b.set_script(load("res://scenes/ui/tool_button.gd"))
	b.name = "button_toolsmartfill"
	b.tool_name = "smartfill"
	b.tooltip_text = "Relleno inteligente (K)"
	b.accessibility_name = "Relleno inteligente"
	b.icon = load("res://icon/UI/fill-color.svg")
	b.custom_minimum_size = mesh.custom_minimum_size
	add_child(b)
	move_child(b, mesh.get_index())
	var p := get_parent()
	while p and p.name != "Herramientas":
		p = p.get_parent()
	b.target_node = p.get_node_or_null("smartfill") if p else null

func _is_pro_mode() -> bool:
	var gui := get_node_or_null("/root/GlobalUI")
	return is_instance_valid(gui) and gui.has_method("get_ui_mode") and gui.get_ui_mode() == "professional"

func _on_ui_mode_changed(_mode: String) -> void:
	_aplicar_tema()

func _on_icon_scale_changed(_s: float) -> void:
	_preparar_iconos()
	_aplicar_tema()

func _on_theme_changed(_mode: String) -> void:
	_aplicar_tema()

func _on_data_tool_changed(tool_name: String) -> void:
	marcar_activa(tool_name)

# ── API (compatible con canvas.gd::_sincronizar_ui_toolbar) ──────────────────
func actualizar_botones_visuales(current_tool) -> void:
	if current_tool is String and String(current_tool) != "":
		_tool_activa = String(current_tool)
	elif current_tool != null:
		var cname := ""
		if current_tool.has_method("get_class_name"):
			cname = String(current_tool.get_class_name())
		elif current_tool is NodeSelectionTool:
			cname = "NodeSelectionTool"
		if cname == "NodeSelectionTool":
			_tool_activa = "nodeselection"
		elif cname == "MoveTool" and _tool_activa != "move":
			_tool_activa = "select"
	_refrescar_estado()

## Fija la herramienta resaltada por nombre (lo usan los propios botones).
func marcar_activa(nombre: String) -> void:
	if nombre == "":
		return
	_tool_activa = nombre
	_refrescar_estado()

# ── Botones ─────────────────────────────────────────────────────────────────
func _botones() -> Array:
	var out: Array = []
	for c in get_children():
		if c is Button:
			out.append(c)
	return out

func _conectar_botones() -> void:
	for b in _botones():
		if not b.pressed.is_connected(_on_boton_pulsado):
			b.pressed.connect(_on_boton_pulsado.bind(b))

func _on_boton_pulsado(b: Button) -> void:
	if "tool_name" in b and String(b.tool_name) != "":
		_tool_activa = String(b.tool_name)
	# Los botones-panel (btn_toggle) cambian la visibilidad de su panel en el
	# mismo frame; se relee de forma diferida.
	call_deferred("_refrescar_estado")

func _es_activo(b: Button) -> bool:
	if "tool_name" in b and String(b.tool_name) != "":
		return String(b.tool_name) == _tool_activa
	if "target_node" in b:
		var t = b.target_node
		return is_instance_valid(t) and "visible" in t and t.visible
	return false

# ── Tema ────────────────────────────────────────────────────────────────────
func _icon_px() -> int:
	return UIScale.scaled_icon_px(_ICON_PX, get_tree())

func _preparar_iconos() -> void:
	var px := _icon_px()
	for b in _botones():
		b.focus_mode = Control.FOCUS_NONE
		b.expand_icon = false
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		if b.icon and not b.has_meta("_icono_raw"):
			b.set_meta("_icono_raw", b.icon)
		var raw: Texture2D = b.get_meta("_icono_raw", b.icon)
		if raw:
			b.icon = _blanco(raw, px)
			b.set_meta("_icono_blanco", true)

func _panel_container() -> PanelContainer:
	var n := get_parent()
	while n:
		if n is PanelContainer:
			return n
		n = n.get_parent()
	return null

func _aplicar_tema() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var S = tm.Slot
	var is_pro := _is_pro_mode()
	var pc := _panel_container()
	if pc:
		var sb := StyleBoxFlat.new()
		if is_pro:
			# Raíl acoplado plano estilo Affinity (solo en modo Pro)
			var gui := get_node_or_null("/root/GlobalUI")
			var mirrored: bool = is_instance_valid(gui) and gui.has_method("is_layout_mirrored") and gui.is_layout_mirrored()
			sb.bg_color = tm.get_color(S.TOOLBAR_BG)
			sb.set_corner_radius_all(0)
			sb.border_color = tm.get_color(S.BORDER)
			sb.border_width_left = 1 if mirrored else 0
			sb.border_width_right = 0 if mirrored else 1
			sb.content_margin_left = 3
			sb.content_margin_right = 3
			sb.content_margin_top = 4
			sb.content_margin_bottom = 4
			sb.shadow_size = 0
		else:
			sb.bg_color = tm.get_color(S.PANEL_SURFACE)
			sb.set_corner_radius_all(14)
			sb.set_border_width_all(0)
			sb.shadow_size = 0
		pc.add_theme_stylebox_override("panel", sb)
	add_theme_constant_override("separation", 3 if is_pro else 6)
	_theme_subpanels()
	_refrescar_estado()

func _theme_subpanels() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null: return
	var S = tm.Slot
	var surface_c: Color = tm.get_color(S.PANEL_SURFACE)
	var border_c: Color = tm.get_color(S.BORDER)
	var text_c: Color = tm.get_color(S.PANEL_TEXT)

	var parent_tools = get_parent()
	while parent_tools and parent_tools.name != "Herramientas":
		parent_tools = parent_tools.get_parent()
	if not parent_tools: return

	var sub_hov := StyleBoxFlat.new()
	sub_hov.bg_color = tm.get_color(S.BUTTON_HOVER)
	sub_hov.set_corner_radius_all(6)
	var sub_prs := StyleBoxFlat.new()
	sub_prs.bg_color = tm.get_color(S.BUTTON_PRESSED)
	sub_prs.set_corner_radius_all(6)

	for sub_name in ["polygon", "text", "Selector"]:
		var p = parent_tools.get_node_or_null(sub_name) as PanelContainer
		# Paneles con tema propio (p.ej. Polígonos: pestañas con icono y
		# estado activo): el estilo genérico de abajo les borraba el fondo.
		if is_instance_valid(p) and p.has_method("_apply_theme"):
			p._apply_theme()
			continue
		# «Texto» lo pinta su contenido, con el marco de los demás paneles
		var par: Node = p.find_child("ParagraphConfig", true, false) if is_instance_valid(p) else null
		if par:
			par._apply_theme()
			continue
		if is_instance_valid(p):
			var sb := StyleBoxFlat.new()
			sb.bg_color = surface_c
			sb.border_color = border_c
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(10)
			sb.shadow_color = Color(0, 0, 0, 0.3) if surface_c.get_luminance() < 0.5 else Color(0, 0, 0, 0.1)
			sb.shadow_size = 10
			p.add_theme_stylebox_override("panel", sb)
			for lbl in p.find_children("", "Label", true, false):
				(lbl as Label).add_theme_color_override("font_color", text_c)
			for btn in p.find_children("", "Button", true, false):
				var b := btn as Button
				if b.icon and tm.has_method("make_white_icon"):
					b.icon = tm.make_white_icon(b.icon, 20)
				b.modulate = Color.WHITE
				b.add_theme_color_override("icon_normal_color", tm.get_color(S.ICON_PRIMARY))
				b.add_theme_color_override("icon_hover_color", tm.get_color(S.PANEL_TEXT))
				b.add_theme_color_override("icon_pressed_color", tm.get_color(S.ACCENT))
				b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
				b.add_theme_stylebox_override("hover", sub_hov)
				b.add_theme_stylebox_override("pressed", sub_prs)
				b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

func _chip(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(4 if _is_pro_mode() else 9)
	s.set_content_margin_all(4 if _is_pro_mode() else 5)
	return s

func _transparente() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.set_content_margin_all(4 if _is_pro_mode() else 5)
	return s

func _refrescar_estado() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var S = tm.Slot
	var hov: Color = tm.get_color(S.BUTTON_HOVER)
	var prs: Color = tm.get_color(S.BUTTON_PRESSED)
	var activa_bg: Color = tm.get_color(S.SURFACE_RAISED)
	var icon_on: Color = tm.get_color(S.ICON_PRIMARY)
	var icon_off: Color = tm.get_color(S.ICON_MUTED)
	var icon_hover: Color = tm.get_color(S.ICON_PRIMARY)
	for b in _botones():
		var activo := _es_activo(b)
		b.add_theme_stylebox_override("normal", _chip(activa_bg) if activo else _transparente())
		b.add_theme_stylebox_override("hover", _chip(activa_bg) if activo else _chip(hov))
		b.add_theme_stylebox_override("pressed", _chip(prs))
		b.add_theme_stylebox_override("focus", _transparente())
		var col: Color = icon_on if activo else icon_off
		b.add_theme_color_override("icon_normal_color", col)
		b.add_theme_color_override("icon_pressed_color", icon_on)
		b.add_theme_color_override("icon_hover_color", icon_hover)
		b.add_theme_color_override("icon_focus_color", col)

## Copia del icono con todos los píxeles a blanco (mismo alfa), a `px`.
func _blanco(tex: Texture2D, px: int = _ICON_PX) -> Texture2D:
	if tex == null:
		return null
	var clave := "%s|%d" % [str(tex.get_rid()), px]
	if _blanco_cache.has(clave):
		return _blanco_cache[clave]
	var img := tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() != px or img.get_height() != px:
		img.resize(px, px, Image.INTERPOLATE_LANCZOS)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			if a > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, a))
	var out: Texture2D = ImageTexture.create_from_image(img)
	_blanco_cache[clave] = out
	return out
