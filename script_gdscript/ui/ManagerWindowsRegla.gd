# =============================================================================
# VECTOPEN — GESTOR DE VENTANA DE CONFIGURACIÓN Y REGLAS
# RUTA: res://script_gdscript/ui/ManagerWindowsRegla.gd
# Controla la apertura, cierre (botón ✕, tecla ESC), adaptación de tema y visibilidad
# =============================================================================
class_name ManagerWindowsRegla
extends PanelContainer

signal closed
signal opened

@onready var btn_close: Button = find_child("BtnClose", true, false) as Button

var _active_tab_index: int = 0
var _tab_container: BoxContainer = null

func _ready() -> void:
	if not btn_close:
		btn_close = find_child("ButtonClose", true, false) as Button
	if btn_close and not btn_close.pressed.is_connected(close_settings):
		btn_close.pressed.connect(close_settings)

	_tab_container = find_child("tab", true, false) as BoxContainer

	var tm_node = find_child("TabManager", true, false)
	if tm_node and tm_node.has_signal("button_clicked"):
		if not tm_node.button_clicked.is_connected(_on_tab_changed):
			tm_node.button_clicked.connect(_on_tab_changed)

	_build_layout()
	_connect_theme()
	# ARRANQUE RÁPIDO: la ventana empieza oculta → se estiliza al abrirla.
	LazyTheme.apply(self, _apply_theme)

func _connect_theme() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	if tm:
		if tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
			tm.theme_changed.connect(_on_theme_changed)
		if tm.has_signal("color_slot_changed") and not tm.color_slot_changed.is_connected(_on_color_slot_changed):
			tm.color_slot_changed.connect(_on_color_slot_changed)

func _on_theme_changed(_mode: String) -> void:
	LazyTheme.apply(self, _apply_theme)

func _on_color_slot_changed(_slot: String, _color: Color) -> void:
	LazyTheme.apply(self, _apply_theme)

func _on_tab_changed(index: int) -> void:
	_active_tab_index = index
	_update_tab_styles()

# ── DISEÑO COMO BLENDER / GODOT (2026-11-30) ─────────────────────────────────
# Barra lateral de CATEGORÍAS (icono + nombre, buscador arriba) y a la derecha
# la categoría activa: título, descripción y sus ajustes en secciones, con
# desplazamiento. Antes: pestañas pequeñas arriba con nombres mezclados
# («reglas», «snap»), textos en inglés y ventana de 480 × 480.
## Tamaño por defecto + límites mínimo/máximo (redimensionable arrastrando bordes/esquina).
const WIN_SIZE := Vector2(680, 480)
const MIN_WIN_SIZE := Vector2(520, 360)
const MAX_WIN_SIZE := Vector2(960, 720)
const SIDEBAR_W := 176.0
## Categorías en el orden de la barra lateral: [página, nombre, icono, descripción].
## Las páginas «dibujo», «edicion» e «ia» salen de repartir la antigua
## pestaña Tema, que lo mezclaba todo (como en Blender: cada cosa en su sitio).
const CATEGORIES := [
	["wkindwos", "Interfaz y ventana", "res://icon/UI/app-window.svg", "Tamaño de la interfaz e iconos, idioma, modo y tamaño de la ventana."],
	["tema", "Tema y colores", "res://icon/UI/palette.svg", "Modo de interfaz, tema y colores de la interfaz."],
	["dibujo", "Dibujo por defecto", "res://icon/UI/design-pencil.svg", "Colores y tamaño de texto con los que se crean las figuras nuevas."],
	["regla", "Reglas y guías", "res://icon/UI/ruler-combine.svg", "Reglas del lienzo, guías y sus colores."],
	["snap_section", "Ajuste (imán)", "res://icon/UI/magnet.svg", "Ajuste inteligente a objetos, guías y cuadrícula."],
	["edicion", "Edición y archivos", "res://icon/UI/folder.svg", "Guardado automático, selección, cursor, deshacer y app predeterminada."],
	["tableta", "Tableta gráfica", "res://icon/UI/pen-tablet-connect-usb.svg", "Presión, botones y goma del lápiz para Wacom, Huion, XP-Pen… sin el programa del fabricante."],
	["paneles", "Paneles", "res://icon/UI/window-tabs.svg", "Paneles flotantes visibles en el modo Smart."],
	["ia", "Integraciones IA", "res://icon/UI/brain.svg", "Servidor MCP para que un agente de IA trabaje con Vectopen."],
]
## Textos que seguían en inglés o con mayúsculas raras (solo en español).
const ES_FIX := {
	"Grid Snap": "Ajustar a la cuadrícula", "Grid Size": "Tamaño de cuadrícula",
	"Snapping": "Ajuste", "Color text": "Color del texto", "Text size": "Tamaño del texto",
	"Colores del Tema": "Colores del tema", "Restablecer Todo": "Restablecer todo",
	"Colores interfaz": "Colores de la interfaz", "Dibujo": "Colores",
	"Affirmative": "Afirmativo", "Negative": "Negativo", "Fondo Panel": "Fondo del panel",
	"Superficie Panel": "Superficie del panel", "Texto Panel": "Texto del panel",
	"Fondo Botón": "Fondo del botón", "Botón Hover": "Botón al pasar", "Botón Presionado": "Botón pulsado",
	"Texto Botón": "Texto del botón", "Integraciones IA (MCP)": "Servidor MCP local",
	"Color relleno": "Color de relleno", "Color trazo": "Color de trazo",
}

var _cat_buttons: Array[Button] = []
var _pages: Array[Control] = []
var _cat_title: Label
var _cat_desc: Label
var _search: LineEdit
var _sidebar_bg: PanelContainer

func _build_layout() -> void:
	var mc := get_node_or_null("MarginContainer") as MarginContainer
	var box := mc.get_node_or_null("BoxContainer") if mc else null
	var cont := box.get_node_or_null("Container") as Control if box else null
	if box == null or cont == null or box.has_node("Body"):
		return
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(k, 0)
	(box as BoxContainer).add_theme_constant_override("separation", 0)
	clip_contents = true
	custom_minimum_size = MIN_WIN_SIZE
	# cabecera con margen propio y línea debajo
	var header := box.get_node_or_null("Header") as Control
	if header:
		var hm := MarginContainer.new()
		hm.name = "HeaderMargin"
		for k in ["margin_left", "margin_right"]:
			hm.add_theme_constant_override(k, 16)
		hm.add_theme_constant_override("margin_top", 10)
		hm.add_theme_constant_override("margin_bottom", 10)
		box.add_child(hm)
		box.move_child(hm, 0)
		header.reparent(hm)
		var lbl := header.get_node_or_null("Label") as Label
		if lbl:
			lbl.text = tr("Configuración")
		# ARRASTRAR la ventana desde la cabecera (como una ventana normal)
		hm.mouse_filter = Control.MOUSE_FILTER_STOP
		hm.mouse_default_cursor_shape = Control.CURSOR_MOVE
		header.mouse_filter = Control.MOUSE_FILTER_PASS
		if lbl:
			lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		hm.gui_input.connect(_on_header_input)
	var tabs := box.get_node_or_null("tab") as Control
	if tabs:
		tabs.visible = false
	var hl := HSeparator.new()
	hl.name = "HeaderLine"
	box.add_child(hl)
	box.move_child(hl, 1)
	# cuerpo: barra lateral | contenido
	var body := HBoxContainer.new()
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	box.add_child(body)
	_sidebar_bg = PanelContainer.new()
	_sidebar_bg.name = "Sidebar"
	_sidebar_bg.custom_minimum_size.x = SIDEBAR_W
	body.add_child(_sidebar_bg)
	var sm := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		sm.add_theme_constant_override(k, 10)
	_sidebar_bg.add_child(sm)
	var side_scroll := ScrollContainer.new()
	side_scroll.name = "SideScroll"
	side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sm.add_child(side_scroll)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 2)
	side_scroll.add_child(side)
	_search = LineEdit.new()
	_search.name = "Search"
	_search.placeholder_text = tr("Buscar ajuste…")
	_search.clear_button_enabled = true
	_search.right_icon = ProUIStyle.icon("res://icon/UI/search.svg", ProUIStyle.col("TEXT_SECONDARY"), 14)
	_search.text_changed.connect(_on_search)
	side.add_child(_search)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	side.add_child(gap)
	_side = side
	_cont = cont
	var vline := VSeparator.new()
	vline.name = "SideLine"
	body.add_child(vline)
	# contenido
	var right := MarginContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("margin_left", 22)
	right.add_theme_constant_override("margin_right", 14)
	right.add_theme_constant_override("margin_top", 16)
	right.add_theme_constant_override("margin_bottom", 14)
	body.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 4)
	right.add_child(rv)
	_cat_title = Label.new()
	_cat_title.name = "CatTitle"
	rv.add_child(_cat_title)
	_cat_desc = Label.new()
	_cat_desc.name = "CatDesc"
	_cat_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_cat_desc)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 10
	rv.add_child(gap2)
	var scroll := ScrollContainer.new()
	scroll.name = "PageScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	# margen a la derecha: la barra de desplazamiento no pisa los controles
	var pad := MarginContainer.new()
	pad.name = "PagePad"
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 14)
	scroll.add_child(pad)
	cont.reparent(pad)
	cont.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc := scroll.get_v_scroll_bar()
	if sc:
		sc.custom_minimum_size.x = 8
	_build_resize_handles()
	_finish_layout.call_deferred()

var _side: VBoxContainer
var _cont: Control
var _cats: Array = []   # filas de CATEGORIES presentes

## Tras construir sus filas la página Tema (espera un fotograma), se reparte
## y se crean los botones de la barra lateral.
func _finish_layout() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_split_theme_page()
	# Tableta gráfica (2026-12-13): misma página que la pestaña Tableta del
	# panel Teclado y ratón, para tenerla también en Moderno, Pro y Clásico.
	if _cont.get_node_or_null("tableta") == null:
		var tab_page: Control = load("res://script_gdscript/ui/tablet_panel.gd").new()
		tab_page.name = "tableta"
		tab_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_cont.add_child(tab_page)
	_pages.clear()
	_cats.clear()
	_cat_buttons.clear()
	for cat in CATEGORIES:
		var pg := _cont.get_node_or_null(String(cat[0])) as Control
		if pg == null:
			continue
		var i := _pages.size()
		_pages.append(pg)
		_cats.append(cat)
		var b := Button.new()
		b.name = "Cat_" + String(cat[0])
		b.text = tr(String(cat[1]))
		b.set_meta("icon_path", String(cat[2]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.y = 30
		b.add_theme_constant_override("h_separation", 10)
		b.pressed.connect(_select_category.bind(i))
		_side.add_child(b)
		_cat_buttons.append(b)
	for c in _cont.get_children():
		if c is Control and not (c in _pages):
			c.visible = false
	_fix_texts(_cont)
	_select_category(0)
	if visible:
		_apply_theme()

func _new_page(nm: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = nm
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cont.add_child(v)
	return v

func _section_title(page: Control, text: String) -> void:
	var l := Label.new()
	l.text = tr(text)
	page.add_child(l)

## Reparte la antigua pestaña Tema: Dibujo por defecto, Idioma (a Interfaz),
## Edición y archivos, Integraciones IA; quita el «Tamaño de la interfaz»
## repetido (ya está en Interfaz y ventana).
func _split_theme_page() -> void:
	var t := _cont.get_node_or_null("tema")
	if t == null or _cont.has_node("dibujo"):
		return
	var slots := t.get_node_or_null("MarginContainer/VBoxContainer/ScrollContainer/MarginContainer/SlotContainer") as Control
	var tscroll := t.get_node_or_null("MarginContainer/VBoxContainer/ScrollContainer") as ScrollContainer
	if slots == null:
		return
	if tscroll:
		# sin desplazamiento propio: desplaza la ventana entera
		tscroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var kids: Array = slots.get_children()
	var idx := func(nm: String) -> int:
		for i in kids.size():
			if String(kids[i].name) == nm:
				return i
		return -1
	# Dibujo por defecto
	var dib := _new_page("dibujo")
	for nm in ["SecDibujo", "RowFill", "RowStroke", "SecTexto", "RowTextColor", "RowTextSize"]:
		var n := slots.get_node_or_null(nm)
		if n:
			n.reparent(dib)
	# Idioma → Interfaz y ventana
	var lang := slots.get_node_or_null("RowLang")
	var win := _cont.get_node_or_null("wkindwos")
	if lang and win:
		var sep := HSeparator.new()
		sep.name = "SepLang"
		win.add_child(sep)
		_section_title(win, "Idioma")
		lang.reparent(win)
	# «Interfaz» repetido: fuera
	var i_int: int = idx.call("SecInterface")
	var i_files: int = idx.call("SecFiles")
	if i_int >= 0:
		var from := i_int - 1 if i_int > 0 and kids[i_int - 1] is HSeparator else i_int
		var to := i_files if i_files > 0 else kids.size()
		for k in range(from, to):
			if is_instance_valid(kids[k]):
				kids[k].queue_free()
	# Edición y archivos / Integraciones IA
	var mcp_lbl: Node = t.get("_sec_mcp")
	var i_mcp := kids.find(mcp_lbl) if mcp_lbl else -1
	if i_files >= 0:
		var ed := _new_page("edicion")
		var end := (i_mcp - 1) if i_mcp > 0 else kids.size()
		for k in range(i_files, end):
			if is_instance_valid(kids[k]) and not (kids[k] is HSeparator):
				kids[k].reparent(ed)
		var sec := ed.get_child(0) as Label if ed.get_child_count() > 0 else null
		if sec:
			sec.text = tr("Guardado y edición")
	if i_mcp >= 0:
		var ia := _new_page("ia")
		for k in range(i_mcp, kids.size()):
			if is_instance_valid(kids[k]):
				kids[k].reparent(ia)
	# separadores sueltos que quedaron al final de Tema
	for c in slots.get_children():
		if c is HSeparator and c.get_index() == slots.get_child_count() - 1:
			c.queue_free()

var _dragging := false
## Posición y tamaño que dejó el usuario al arrastrar (se respetan al volver a abrir).
var user_moved := false
var user_resized := false
var _resize_mode := ""   # "right" | "bottom" | "corner"
var _resize_start_mouse := Vector2.ZERO
var _resize_start_size := Vector2.ZERO
var _resize_corner_grip: Control = null

func _max_allowed_size() -> Vector2:
	var vp := get_viewport_rect().size if get_viewport() else Vector2(1920, 1080)
	if vp.x <= 0.0 or vp.y <= 0.0:
		return MAX_WIN_SIZE
	return Vector2(
		minf(MAX_WIN_SIZE.x, maxf(MIN_WIN_SIZE.x, vp.x - 32.0)),
		minf(MAX_WIN_SIZE.y, maxf(MIN_WIN_SIZE.y, vp.y - 48.0))
	)

func _min_allowed_size() -> Vector2:
	var vp := get_viewport_rect().size if get_viewport() else Vector2(1920, 1080)
	if vp.x <= 0.0 or vp.y <= 0.0:
		return MIN_WIN_SIZE
	return Vector2(minf(MIN_WIN_SIZE.x, maxf(320.0, vp.x - 32.0)), minf(MIN_WIN_SIZE.y, maxf(260.0, vp.y - 48.0)))

func set_dialog_size(target: Vector2) -> void:
	var lo := _min_allowed_size()
	var hi := _max_allowed_size()
	var w := clampf(target.x, lo.x, hi.x)
	var h := clampf(target.y, lo.y, hi.y)
	custom_minimum_size = lo
	offset_right = offset_left + w
	offset_bottom = offset_top + h
	size = Vector2(w, h)

func _build_resize_handles() -> void:
	if has_node("ResizeOverlay"):
		return
	var overlay := Control.new()
	overlay.name = "ResizeOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 40
	add_child(overlay)

	var h_right := Control.new()
	h_right.name = "ResizeRight"
	h_right.mouse_filter = Control.MOUSE_FILTER_STOP
	h_right.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	h_right.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	h_right.offset_left = -6.0
	h_right.offset_right = 2.0
	h_right.offset_top = 8.0
	h_right.offset_bottom = -14.0
	h_right.gui_input.connect(_on_resize_input.bind("right"))
	overlay.add_child(h_right)

	var h_bottom := Control.new()
	h_bottom.name = "ResizeBottom"
	h_bottom.mouse_filter = Control.MOUSE_FILTER_STOP
	h_bottom.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	h_bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	h_bottom.offset_left = 8.0
	h_bottom.offset_right = -14.0
	h_bottom.offset_top = -6.0
	h_bottom.offset_bottom = 2.0
	h_bottom.gui_input.connect(_on_resize_input.bind("bottom"))
	overlay.add_child(h_bottom)

	var h_corner := Control.new()
	h_corner.name = "ResizeCorner"
	h_corner.mouse_filter = Control.MOUSE_FILTER_STOP
	h_corner.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	h_corner.tooltip_text = tr("Arrastra para cambiar el tamaño de la ventana")
	h_corner.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	h_corner.offset_left = -16.0
	h_corner.offset_right = 0.0
	h_corner.offset_top = -16.0
	h_corner.offset_bottom = 0.0
	h_corner.gui_input.connect(_on_resize_input.bind("corner"))
	h_corner.draw.connect(func() -> void:
		var tm := get_node_or_null("/root/ThemeManager")
		var c: Color = tm.get_color(tm.Slot.TEXT_MUTED) if tm else Color(0.5, 0.5, 0.5, 0.7)
		c.a = 0.65
		h_corner.draw_line(Vector2(5, 13), Vector2(13, 5), c, 1.3, true)
		h_corner.draw_line(Vector2(9, 13), Vector2(13, 9), c, 1.3, true)
	)
	overlay.add_child(h_corner)
	_resize_corner_grip = h_corner

func _on_resize_input(ev: InputEvent, mode: String) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			_resize_mode = mode
			_resize_start_mouse = get_global_mouse_position()
			_resize_start_size = Vector2(offset_right - offset_left, offset_bottom - offset_top)
			if _resize_start_size.x <= 1.0 or _resize_start_size.y <= 1.0:
				_resize_start_size = size
		else:
			_resize_mode = ""
		accept_event()
	elif ev is InputEventMouseMotion and _resize_mode != "":
		var delta := get_global_mouse_position() - _resize_start_mouse
		var nw := _resize_start_size.x + (delta.x if (_resize_mode == "right" or _resize_mode == "corner") else 0.0)
		var nh := _resize_start_size.y + (delta.y if (_resize_mode == "bottom" or _resize_mode == "corner") else 0.0)
		set_dialog_size(Vector2(nw, nh))
		user_resized = true
		_clamp_to_viewport()
		accept_event()

func _on_header_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_dragging = ev.pressed
		accept_event()
	elif ev is InputEventMouseMotion and _dragging:
		var vp := get_viewport_rect().size
		var sz := size
		var x := clampf(offset_left + ev.relative.x, 8.0 - sz.x + 120.0, vp.x - 120.0)
		var y := clampf(offset_top + ev.relative.y, 0.0, vp.y - 40.0)
		offset_left = x
		offset_top = y
		offset_right = x + sz.x
		offset_bottom = y + sz.y
		user_moved = true
		accept_event()

## Abre la ventana en una categoría (id de CATEGORIES: "regla", "tema"…).
func open_category(id: String) -> void:
	for k in 10:   # recién creada: las páginas tardan un par de fotogramas
		if not _cats.is_empty():
			break
		await get_tree().process_frame
	for i in _cats.size():
		if String(_cats[i][0]) == id:
			_select_category(i)

func _select_category(i: int) -> void:
	_active_tab_index = i
	for k in _pages.size():
		_pages[k].visible = (k == i)
	if is_instance_valid(_cat_title) and i < _cats.size():
		_cat_title.text = tr(String(_cats[i][1]))
		_cat_desc.text = tr(String(_cats[i][3]))
	_style_sidebar()
	var sc := find_child("PageScroll", true, false) as ScrollContainer
	if sc:
		sc.scroll_vertical = 0

## Buscador (como el de Godot / Blender): deja a la vista solo las categorías
## que tienen un ajuste con ese texto y abre la primera.
func _on_search(q: String) -> void:
	q = q.strip_edges().to_lower()
	var first := -1
	for i in _cat_buttons.size():
		var hit := q == "" or tr(String(_cats[i][1])).to_lower().contains(q) or _page_text(_pages[i]).contains(q)
		_cat_buttons[i].visible = hit
		if hit and first < 0:
			first = i
	if first >= 0 and _active_tab_index < _cat_buttons.size() and (not _cat_buttons[_active_tab_index].visible):
		_select_category(first)

func _page_text(n: Node) -> String:
	var out := ""
	for c in n.find_children("*", "", true, false):
		if c is Label or c is Button:
			# lo que se LEE (traducido): el buscador no encontraba nada en otros idiomas
			out += " " + String(c.atr(c.text)).to_lower()
	return out

func _fix_texts(root_node: Node) -> void:
	if not TranslationServer.get_locale().begins_with("es"):
		return
	for c in root_node.find_children("*", "", true, false):
		if (c is Label or c is Button) and ES_FIX.has(String(c.text)):
			c.text = ES_FIX[String(c.text)]

## Títulos de sección: etiqueta sola dentro de una columna (no en una fila
## «etiqueta · control»).
func _is_section_label(l: Label) -> bool:
	var p := l.get_parent()
	if p is VBoxContainer:
		return true
	return p is BoxContainer and (p as BoxContainer).vertical

func _style_sidebar() -> void:
	if _cat_buttons.is_empty():
		return
	var accent := ProUIStyle.col("ACCENT")
	var text_col := ProUIStyle.col("PANEL_TEXT")
	var sec := ProUIStyle.col("TEXT_SECONDARY")
	for i in _cat_buttons.size():
		var b := _cat_buttons[i]
		var on := i == _active_tab_index
		var normal := StyleBoxFlat.new()
		normal.set_corner_radius_all(6)
		normal.content_margin_left = 10
		normal.content_margin_right = 8
		normal.bg_color = Color(accent, 0.16) if on else Color(0, 0, 0, 0)
		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = Color(accent, 0.22) if on else ProUIStyle.col("BUTTON_HOVER")
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", normal)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var fg := text_col if on else sec
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k, text_col if k != "font_color" else fg)
		b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 1)
		b.icon = ProUIStyle.icon(String(b.get_meta("icon_path")), accent if on else sec, 16)

func _apply_theme() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	if not tm:
		return
	var S = tm.Slot
	var surface_col: Color = tm.get_color(S.PANEL_SURFACE)
	var border_col: Color = tm.get_color(S.BORDER)
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var text_sec: Color = tm.get_color(S.TEXT_SECONDARY)
	var neg_col: Color = tm.get_color(S.NEGATIVE)
	var is_dark: bool = tm.is_dark()

	# 1. Contenedor principal
	var sb := StyleBoxFlat.new()
	sb.bg_color = surface_col
	sb.border_color = border_col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.shadow_color = Color(0, 0, 0, 0.30 if is_dark else 0.08)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 5)
	add_theme_stylebox_override("panel", sb)

	# 2. Header
	var title_lbl := find_child("Header", true, false)
	if title_lbl:
		var lbl = title_lbl.find_child("Label", true, false) as Label
		if lbl:
			lbl.add_theme_color_override("font_color", text_col)
			lbl.add_theme_font_size_override("font_size", 13)

	if btn_close:
		btn_close.add_theme_color_override("font_color", text_sec)
		btn_close.add_theme_color_override("font_hover_color", neg_col)
		btn_close.add_theme_color_override("font_pressed_color", neg_col)
		btn_close.flat = true

	# 3. Pestañas (ocultas) y barra lateral de categorías
	_update_tab_styles()
	if is_instance_valid(_sidebar_bg):
		var side_sb := StyleBoxFlat.new()
		side_sb.bg_color = tm.get_color(S.PANEL_BG) if not is_dark else surface_col.darkened(0.15)
		side_sb.corner_radius_bottom_left = 12
		_sidebar_bg.add_theme_stylebox_override("panel", side_sb)
		ProUIStyle.style_line_edit(_search)
		_style_sidebar()
	for nm in ["HeaderLine", "SideLine"]:
		var sep := find_child(nm, true, false) as Separator
		if sep:
			var line := StyleBoxLine.new()
			line.color = border_col
			line.thickness = 1
			line.vertical = sep is VSeparator
			sep.add_theme_stylebox_override("separator", line)
			sep.add_theme_constant_override("separation", 1)
	if is_instance_valid(_cat_title):
		_cat_title.add_theme_font_size_override("font_size", 16)
		_cat_title.add_theme_color_override("font_color", text_col)
		_cat_desc.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		_cat_desc.add_theme_color_override("font_color", text_sec)

	# 4. Recursivamente estilar controles en las páginas de Container
	var content_container = find_child("Container", true, false)
	if content_container:
		_style_tree_controls(content_container, tm)
		_fix_texts.call_deferred(content_container)

func _update_tab_styles() -> void:
	if not _tab_container:
		return
	var tm = get_node_or_null("/root/ThemeManager")
	if not tm:
		return
	var S = tm.Slot
	var btn_bg: Color = tm.get_color(S.BUTTON_BG)
	var btn_hov: Color = tm.get_color(S.BUTTON_HOVER)
	var surface_raised: Color = tm.get_color(S.SURFACE_RAISED)
	var accent: Color = tm.get_color(S.ACCENT)
	var border_col: Color = tm.get_color(S.BORDER)
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var text_sec: Color = tm.get_color(S.TEXT_SECONDARY)

	var t_norm := StyleBoxFlat.new()
	t_norm.bg_color = btn_bg
	t_norm.border_color = border_col
	t_norm.set_border_width_all(1)
	t_norm.set_corner_radius_all(6)
	t_norm.content_margin_left = 12
	t_norm.content_margin_right = 12
	t_norm.content_margin_top = 5
	t_norm.content_margin_bottom = 5

	var t_hov := StyleBoxFlat.new()
	t_hov.bg_color = btn_hov
	t_hov.border_color = border_col
	t_hov.set_border_width_all(1)
	t_hov.set_corner_radius_all(6)
	t_hov.content_margin_left = 12
	t_hov.content_margin_right = 12
	t_hov.content_margin_top = 5
	t_hov.content_margin_bottom = 5

	var t_act := StyleBoxFlat.new()
	t_act.bg_color = surface_raised
	t_act.border_color = accent
	t_act.set_border_width_all(1)
	t_act.set_corner_radius_all(6)
	t_act.content_margin_left = 12
	t_act.content_margin_right = 12
	t_act.content_margin_top = 5
	t_act.content_margin_bottom = 5

	for i in range(_tab_container.get_child_count()):
		var btn = _tab_container.get_child(i) as Button
		if btn:
			var is_act := (i == _active_tab_index)
			btn.add_theme_stylebox_override("normal", t_act if is_act else t_norm)
			btn.add_theme_stylebox_override("hover", t_hov)
			btn.add_theme_stylebox_override("pressed", t_act)
			btn.add_theme_color_override("font_color", text_col if is_act else text_sec)
			btn.add_theme_color_override("font_hover_color", text_col)
			btn.add_theme_color_override("font_pressed_color", text_col)
			btn.add_theme_font_size_override("font_size", 11)

func _style_tree_controls(node: Node, tm: Node) -> void:
	var S = tm.Slot
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var border_col: Color = tm.get_color(S.BORDER)

	for child in node.get_children():
		if child is Label:
			child.add_theme_color_override("font_color", text_col)
			if _is_section_label(child):
				# título de sección (como Blender): algo mayor y con aire arriba
				child.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 1)
				child.custom_minimum_size.y = 30
				child.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			else:
				child.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		elif child is CheckButton:
			load("res://script_gdscript/ui/components/tool_panel_style.gd").style_switch(child)
		elif child is CheckBox and String(child.text) == "":
			# casilla sola al final de una fila = interruptor, como el resto
			_switch_like(child)
		elif child is OptionButton:
			ProUIStyle.style_option(child)
		elif child is SpinBox:
			child.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
			ProUIStyle.style_line_edit((child as SpinBox).get_line_edit())
		elif child is CheckBox:
			child.add_theme_color_override("font_color", text_col)
			child.add_theme_font_size_override("font_size", 11)
		elif child is Button and not child.get_parent() is ColorPickerButton:
			if not (child is CheckButton or child is CheckBox):
				_style_dialog_button(child, tm)
		elif child is ColorPickerButton:
			_style_color_picker_button(child, border_col)
		elif child is LineEdit:
			_style_line_edit(child, tm)

		if child.get_child_count() > 0 and not (child is ThemeConfigPanel):
			_style_tree_controls(child, tm)
		elif child is ThemeConfigPanel:
			for o in child.find_children("*", "OptionButton", true, false):
				ProUIStyle.style_option(o)

func _switch_like(cb: CheckBox) -> void:
	var TPS = load("res://script_gdscript/ui/components/tool_panel_style.gd")
	cb.add_theme_icon_override("checked", TPS._switch_tex(true))
	cb.add_theme_icon_override("unchecked", TPS._switch_tex(false))
	cb.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		cb.add_theme_stylebox_override(st, StyleBoxEmpty.new())

func _style_dialog_button(btn: Button, tm: Node) -> void:
	if tm.has_method("style_button"):
		tm.style_button(btn, false, 6)
	btn.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)

func _style_color_picker_button(cp: ColorPickerButton, border_col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = cp.color
	sb.border_color = border_col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	cp.add_theme_stylebox_override("normal", sb)

func _style_line_edit(le: LineEdit, tm: Node) -> void:
	var S = tm.Slot
	var bg: Color = tm.get_color(S.INPUT_BG)
	var border: Color = tm.get_color(S.BORDER)
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	le.add_theme_stylebox_override("normal", sb)
	le.add_theme_stylebox_override("focus", sb)
	le.add_theme_color_override("font_color", text_col)

func open_settings() -> void:
	_apply_theme()
	_clamp_to_viewport()
	visible = true
	move_to_front()
	opened.emit()

func close_settings() -> void:
	visible = false
	closed.emit()

func toggle_settings() -> void:
	if visible:
		close_settings()
	else:
		open_settings()

func _clamp_to_viewport() -> void:
	var vp := get_viewport_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	var lo := _min_allowed_size()
	var hi := _max_allowed_size()
	var cur_w: float = offset_right - offset_left
	var cur_h: float = offset_bottom - offset_top
	if cur_w <= 1.0: cur_w = WIN_SIZE.x
	if cur_h <= 1.0: cur_h = WIN_SIZE.y
	var w := clampf(cur_w, lo.x, hi.x)
	var h := clampf(cur_h, lo.y, hi.y)
	custom_minimum_size = lo
	offset_right = offset_left + w
	offset_bottom = offset_top + h
	if offset_right > vp.x - 8.0:
		var shift_x = offset_right - (vp.x - 8.0)
		offset_left = maxf(8.0, offset_left - shift_x)
		offset_right = offset_left + w
	if offset_bottom > vp.y - 8.0:
		var shift_y = offset_bottom - (vp.y - 8.0)
		offset_top = maxf(8.0, offset_top - shift_y)
		offset_bottom = offset_top + h
	if is_instance_valid(_resize_corner_grip):
		_resize_corner_grip.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_settings()
		get_viewport().set_input_as_handled()

