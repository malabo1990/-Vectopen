# =============================================================================
# VECTOPEN — DOCK DE PANELES DE HERRAMIENTA
# RUTA: res://script_gdscript/ui/tool_panel_dock.gd
#
# Acopla los paneles de herramienta (Selector, Bézier, Pincel, Polígono,
# Texto) dentro del inspector lateral en los modos Modern (DockedInspector) y
# Pro (ProStudio), en vez de dejarlos flotando sobre el lienzo como en Smart.
# Pedido del usuario: "cambiar los paneles de herramientas a inspector para
# UI modern y pro también".
#
# - Un panel acoplado pierde su marco flotante (fondo, sombra, borde) y se
#   ajusta al ancho del lateral; al soltarlo recupera todo tal cual estaba.
# - El dock solo se ve cuando hay algún panel de herramienta abierto, y
#   muestra UNO a la vez: abrir otro cierra el anterior (antes se apilaban
#   Polígonos + Pincel + Texto en el lateral).
# - El propio dock es persistente: ProStudio reconstruye su UI al cambiar de
#   tema y lo vuelve a insertar (no se pierden los paneles acoplados).
# =============================================================================
class_name ToolPanelDock
extends VBoxContainer

## Se emite cuando cambia qué paneles se ven (para reajustar el lateral).
signal content_changed()

var _slot: VBoxContainer
var _hosted: Dictionary = {}   # panel -> {estado original}

func _init(header: Control = null) -> void:
	name = "ToolPanelDock"
	add_theme_constant_override("separation", 4)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visible = false
	if header:
		add_child(header)
	_slot = VBoxContainer.new()
	_slot.name = "ToolPanelSlot"
	_slot.add_theme_constant_override("separation", 6)
	_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_slot)

func _ready() -> void:
	# Los paneles repintan su marco flotante al cambiar de tema: quitarlo
	# otra vez después (diferido, para ir detrás de su propio _apply_theme).
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _reflatten.call_deferred())

## Tamaño de letra base de los paneles de herramienta (Smart, Modern y Pro).
## Sus títulos y notas ya fijan 10-13 px, pero casillas, desplegables y
## botones sin tamaño propio caían al de Godot (16 px) y se veían enormes al
## lado del resto. Solo pone el tamaño base: no toca colores ni estilos.
const BASE_FONT_SIZE := 11

## Tipos sin tamaño propio. Hace falta fijarlos uno a uno: el tema del
## lateral (Modern/Pro) define "Button/font_size" = 16 y eso gana a un simple
## default_font_size del panel ("+ Crear en el centro" salía enorme).
const _FONT_TYPES := ["Label", "Button", "CheckBox", "CheckButton", "OptionButton",
	"MenuButton", "LineEdit", "SpinBox", "PopupMenu"]

static func normalize_fonts(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	# RENDIMIENTO: el tema se prepara FUERA del panel y se asigna UNA vez.
	# Cambiar uno ya asignado propiedad a propiedad avisaba a todos los
	# nodos del panel en CADA cambio (~70 cambios × 257 nodos en el panel
	# 3D = ~700 ms por panel, ~2,5 s al arrancar en Modern).
	var th: Theme = panel.theme.duplicate() if panel.theme else Theme.new()
	th.default_font_size = BASE_FONT_SIZE
	for t in _FONT_TYPES:
		th.set_font_size("font_size", t, BASE_FONT_SIZE)
	_fill_theme_colors(th)
	panel.theme = th
	# Al cambiar de tema (claro / oscuro / preset) se vuelven a pintar.
	var tm := panel.get_node_or_null("/root/ThemeManager") if panel.is_inside_tree() else null
	if tm == null and Engine.get_main_loop() is SceneTree:
		tm = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("ThemeManager")
	if tm and tm.has_signal("theme_changed") and not panel.has_meta("_tpd_theme_hooked"):
		panel.set_meta("_tpd_theme_hooked", true)
		var hook := Node.new()
		hook.name = "_TpdThemeHook"
		hook.set_script(preload("res://script_gdscript/ui/components/theme_hook.gd"))
		panel.add_child(hook, false, Node.INTERNAL_MODE_BACK)
		tm.theme_changed.connect(hook._on_theme_changed)

## Colores del TEMA ACTUAL para textos, casillas y botones sin estilo propio.
## Antes heredaban el blanco por defecto de Godot: flotando sobre su fondo
## oscuro se leía, pero acoplados en el inspector con tema claro el texto
## quedaba blanco sobre gris claro (ilegible).
static func apply_theme_colors(panel: Control) -> void:
	if not is_instance_valid(panel) or panel.theme == null:
		return
	# (mismo motivo: se rellena una copia y se asigna una sola vez)
	var th: Theme = panel.theme.duplicate()
	_fill_theme_colors(th)
	panel.theme = th

static func _fill_theme_colors(th: Theme) -> void:
	var text := ProUIStyle.col("PANEL_TEXT")
	var muted := ProUIStyle.col("TEXT_SECONDARY")
	var disabled := ProUIStyle.col("TEXT_DISABLED")
	for t in ["Label", "CheckBox", "CheckButton"]:
		th.set_color("font_color", t, text)
		th.set_color("font_hover_color", t, text)
		th.set_color("font_pressed_color", t, text)
		th.set_color("font_disabled_color", t, disabled)
	th.set_color("font_color", "LineEdit", text)
	th.set_color("font_placeholder_color", "LineEdit", muted)
	for t in ["Button", "OptionButton", "MenuButton"]:
		th.set_color("font_color", t, ProUIStyle.col("BUTTON_TEXT"))
		th.set_color("font_hover_color", t, ProUIStyle.col("BUTTON_TEXT"))
		th.set_color("font_pressed_color", t, ProUIStyle.col("BUTTON_TEXT"))
		th.set_color("font_focus_color", t, ProUIStyle.col("BUTTON_TEXT"))
		th.set_color("font_disabled_color", t, disabled)
		th.set_color("icon_normal_color", t, ProUIStyle.col("ICON_PRIMARY"))
		th.set_stylebox("normal", t, ProUIStyle.flat(ProUIStyle.col("BUTTON_BG"), 5, ProUIStyle.col("BORDER"), 6, 3))
		th.set_stylebox("hover", t, ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 5, ProUIStyle.col("BORDER_STRONG"), 6, 3))
		th.set_stylebox("pressed", t, ProUIStyle.flat(ProUIStyle.col("BUTTON_PRESSED"), 5, ProUIStyle.col("ACCENT"), 6, 3))
		th.set_stylebox("disabled", t, ProUIStyle.flat(ProUIStyle.col("BUTTON_BG"), 5, ProUIStyle.col("BORDER"), 6, 3))
		th.set_stylebox("focus", t, StyleBoxEmpty.new())

func is_hosting(panel: Control) -> bool:
	return _hosted.has(panel)

func hosted_panels() -> Array:
	return _hosted.keys()

## Mueve `panel` dentro del dock (idempotente).
func host(panel: Control) -> void:
	if not is_instance_valid(panel):
		return
	if _hosted.has(panel):
		_refresh()
		return
	_hosted[panel] = {
		"min": panel.custom_minimum_size,
		"anchors": [panel.anchor_left, panel.anchor_top, panel.anchor_right, panel.anchor_bottom],
		"offsets": [panel.offset_left, panel.offset_top, panel.offset_right, panel.offset_bottom],
		"hflags": panel.size_flags_horizontal,
		"z": panel.z_index,
		"had_style": panel.has_theme_stylebox_override("panel"),
		"style": panel.get_theme_stylebox("panel") if panel.has_theme_stylebox_override("panel") else null,
	}
	var old_parent := panel.get_parent()
	if is_instance_valid(old_parent):
		old_parent.remove_child(panel)
	_slot.add_child(panel)
	panel.custom_minimum_size = Vector2.ZERO
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Flotando llevan z_index 100; acoplados no deben tapar popovers del lateral.
	panel.z_index = 0
	_flatten(panel)
	# Sin márgenes laterales propios: la sección del lateral ya los pone (si no,
	# el panel pedía más ancho que el lateral y el contenido se cortaba)
	var mc := _first_margin(panel)
	if mc:
		_hosted[panel]["margins"] = [mc.get_theme_constant("margin_left"), mc.get_theme_constant("margin_right")]
		mc.add_theme_constant_override("margin_left", 0)
		mc.add_theme_constant_override("margin_right", 0)
	_fit_width(panel)
	# Letra y colores del tema para CUALQUIER panel acoplado (texto y
	# Selector no tienen script propio que lo haga).
	normalize_fonts(panel)
	# lo que el panel monte después (filas por selección, textos) también se
	# ajusta: al cambiar su tamaño mínimo, otra pasada (una por fotograma)
	var fit_cb := func() -> void:
		if not panel.has_meta("_fit_pending") and is_instance_valid(panel):
			panel.set_meta("_fit_pending", true)
			(func() -> void:
				if is_instance_valid(panel):
					panel.remove_meta("_fit_pending")
					_fit_width(panel)).call_deferred()
	panel.minimum_size_changed.connect(fit_cb)
	_hosted[panel]["fit_cb"] = fit_cb
	var cb := _on_panel_visibility.bind(panel)
	_hosted[panel]["cb"] = cb
	panel.visibility_changed.connect(cb)
	_refresh()

## Que el panel quepa en el ancho del lateral: en las rejillas «etiqueta |
## campo» y en las filas de varios campos, las etiquetas largas se recortan
## con «…» (texto completo en la ayuda) y los campos ceden ancho. Antes una
## etiqueta larga ensanchaba todo el inspector y el contenido se cortaba.
static func _fit_width(panel: Control) -> void:
	for g in panel.find_children("*", "GridContainer", true, false):
		var cols := maxi(1, (g as GridContainer).columns)
		var i := 0
		for c in g.get_children():
			if c is Label and i % cols == 0:
				var l := c as Label
				if l.tooltip_text == "":
					l.tooltip_text = l.text
				# las que saltan de línea ya caben: recortadas se quedan en 1 px de alto
				if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
					l.clip_text = true
					l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				l.custom_minimum_size.x = minf(l.custom_minimum_size.x, 70.0)
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				l.mouse_filter = Control.MOUSE_FILTER_PASS
			elif c is Control and i % cols != 0:
				var ctl := c as Control
				if ctl.custom_minimum_size.x > 72.0:
					ctl.custom_minimum_size.x = 72.0
				ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if c is Control and (c as Control).visible or true:
				i += 1
	# desplegables: sin ajustarse a su elemento más largo
	for ob in panel.find_children("*", "OptionButton", true, false):
		(ob as OptionButton).fit_to_longest_item = false
		(ob as OptionButton).clip_text = true
		if (ob as OptionButton).size_flags_horizontal & Control.SIZE_EXPAND == 0:
			(ob as OptionButton).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# etiquetas de fila (etiqueta + control) con ancho fijo grande: ceden
	for h in panel.find_children("*", "HBoxContainer", true, false):
		if h.get_child_count() == 2 and h.get_child(0) is Label:
			var l0 := h.get_child(0) as Label
			if l0.custom_minimum_size.x > 80.0:
				l0.custom_minimum_size.x = 80.0
				l0.clip_text = true
				l0.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# textos largos sueltos (fuera de rejillas): saltan de línea
	for l in panel.find_children("*", "Label", true, false):
		var lb := l as Label
		if lb.autowrap_mode != TextServer.AUTOWRAP_OFF and lb.custom_minimum_size.x > 200.0:
			lb.custom_minimum_size.x = 0   # ya salta de línea: sin un ancho fijo mayor que el lateral
			continue
		if lb.get_parent() is GridContainer or lb.autowrap_mode != TextServer.AUTOWRAP_OFF or lb.clip_text:
			continue
		if lb.get_minimum_size().x > 170.0:
			lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lb.custom_minimum_size.x = 0
	# filas de 5+ botones de icono (tipos de figura…): cada uno puede encoger
	for h in panel.find_children("*", "HBoxContainer", true, false):
		var btns: Array = []
		for c in h.get_children():
			if c is Button and (c as Button).icon != null and (c as Button).text.length() <= 2:
				btns.append(c)
		if btns.size() >= 5:
			for b in btns:
				(b as Button).custom_minimum_size.x = minf((b as Button).custom_minimum_size.x, 24.0)
				(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
				(b as Button).expand_icon = false
	# filas de 3+ campos numéricos (sangrías…): cada uno puede encoger
	for h in panel.find_children("*", "HBoxContainer", true, false):
		var nums := 0
		for c in h.get_children():
			if c is Control and String((c as Control).get_class()) != "Label" and (c as Control).get_script() != null and ((c as Control).get_script() as Script).resource_path.ends_with("_num_field.gd"):
				nums += 1
		if nums >= 3:
			for c in h.get_children():
				if c is Control:
					(c as Control).custom_minimum_size.x = minf((c as Control).custom_minimum_size.x, 56.0)

## Primer MarginContainer del panel (su margen exterior).
static func _first_margin(panel: Control) -> MarginContainer:
	for c in panel.get_children():
		if c is MarginContainer:
			return c
	# (un nivel más abajo: Pincel lleva el margen dentro de su desplazador)
	for c in panel.get_children():
		if c is ScrollContainer or c is VBoxContainer:
			for c2 in c.get_children():
				if c2 is MarginContainer:
					return c2
	return null

## Devuelve todos los paneles a `target_parent` con su aspecto original.
## Quedan ocultos (como estaban en Smart antes de elegir herramienta).
func release_all(target_parent: Node) -> void:
	for key in _hosted.keys():
		var panel := key as Control
		var st: Dictionary = _hosted[key]
		if not is_instance_valid(panel):
			continue
		if panel.visibility_changed.is_connected(st["cb"]):
			panel.visibility_changed.disconnect(st["cb"])
		if st.has("fit_cb") and panel.minimum_size_changed.is_connected(st["fit_cb"]):
			panel.minimum_size_changed.disconnect(st["fit_cb"])
		panel.visible = false
		if is_instance_valid(panel.get_parent()):
			panel.get_parent().remove_child(panel)
		if is_instance_valid(target_parent):
			target_parent.add_child(panel)
		panel.custom_minimum_size = st["min"]
		panel.size_flags_horizontal = st["hflags"]
		if st.has("margins"):
			var mc2 := _first_margin(panel)
			if mc2:
				mc2.add_theme_constant_override("margin_left", int(st["margins"][0]))
				mc2.add_theme_constant_override("margin_right", int(st["margins"][1]))
		panel.z_index = st["z"]
		if st["had_style"]:
			panel.add_theme_stylebox_override("panel", st["style"])
		else:
			panel.remove_theme_stylebox_override("panel")
		# El marco guardado era del tema de cuando se acopló: si el tema cambió
		# mientras estaba en el lateral, volvía con el fondo viejo (texto claro
		# sobre fondo claro). Que se repinte con el tema actual.
		if panel.has_method("_apply_theme"):
			panel.call_deferred("_apply_theme")
		var a: Array = st["anchors"]
		var o: Array = st["offsets"]
		panel.anchor_left = a[0]
		panel.anchor_top = a[1]
		panel.anchor_right = a[2]
		panel.anchor_bottom = a[3]
		panel.offset_left = o[0]
		panel.offset_top = o[1]
		panel.offset_right = o[2]
		panel.offset_bottom = o[3]
	_hosted.clear()
	_refresh()

## Sin marco de ventana flotante: dentro del lateral se ve como una sección.
static func _flatten(panel: Control) -> void:
	var flat := StyleBoxEmpty.new()
	flat.content_margin_left = 0
	flat.content_margin_right = 0
	flat.content_margin_top = 2
	flat.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", flat)

func _reflatten() -> void:
	for key in _hosted.keys():
		if is_instance_valid(key):
			_flatten(key as Control)

func _on_panel_visibility(panel: Control) -> void:
	# (al mostrarse: ajustar al ancho también lo que el panel montó después)
	if is_instance_valid(panel) and panel.visible:
		_fit_width.call_deferred(panel)
	# Un panel a la vez: el que se abre cierra a los demás.
	if is_instance_valid(panel) and panel.visible:
		for key in _hosted.keys():
			if key != panel and is_instance_valid(key) and (key as Control).visible:
				(key as Control).visible = false
	_refresh()

func _refresh() -> void:
	var any := false
	for key in _hosted.keys():
		if is_instance_valid(key) and (key as Control).visible:
			any = true
			break
	visible = any
	content_changed.emit()
