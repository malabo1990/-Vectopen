# =============================================================================
# VECTOPEN STUDIO — LAYER SYSTEM (CORE BACKEND)
# ARCHIVO: res://script_gdscript/layers_system.gd
# MODALIDAD: @tool
# =============================================================================
@tool
extends Node
class_name LayerSystem

# ─── REFERENCIAS DE ARQUITECTURA ──────────────────────────────────────────────
@export_group("Componentes Core")
@export var layer_tree         : Tree      # Componente UI LayerTree
@export var artboard_container : Node2D    # ArtboardsContainer de canvas.tscn

# ─── ESTADO OPERATIVO INTERNO ─────────────────────────────────────────────────
var _bloquear_sincronizacion : bool = false
var _artboards_conectados    : Array[Node2D] = []
var _update_timer           : Timer = null
var _watchdog_timer         : Timer = null
var _watchdog_ticks_bloqueado : int = 0
var _pending_changes        : Array[Dictionary] = []
var _pending_since          : int = 0
var _node_to_item_map       : Dictionary = {}  # Mapeo nodo → TreeItem

## Label "Numer layer" del panel (layout.tscn): muestra el nº total de
## elementos dibujables dentro de los artboards — útil para ver de un vistazo
## contra cuántas figuras estás trabajando (rendimiento).
var _contador_label : Label = null

## Item raíz sintético que agrupa las figuras SUELTAS (hijas directas del
## contenedor, fuera de todo artboard). Solo existe si hay alguna. Así el panel
## refleja exactamente lo que un editor profesional: lo que está fuera de un
## artboard se ve fuera de un artboard, no colgando como si fuera un artboard.
const SUELTOS_LABEL := "Fuera de artboard"
var _sueltos_item : TreeItem = null

# ─── PESTAÑAS [ CAPAS | PÁGINAS ] Y FUSIÓN ───
var _tab_capas_btn: Button = null
var _tab_paginas_btn: Button = null
var _tab_recursos_btn: Button = null
var _recursos_panel: Control = null
var _fusion_row: HBoxContainer = null
var _opt_blend_mode: OptionButton = null
var _slider_opacity: HSlider = null
var _lbl_opacity: Label = null
var _paginas_panel: VBoxContainer = null
var _paginas_list: ItemList = null
var _pages_panel: PagesPanel = null
var _active_left_tab: String = "capas"

## Iconos de las acciones por fila (ojo, candado, máscara de recorte), escalados
## a 16 px para que las filas del panel de capas sean compactas.
const _ICON_PX := 16
static var _icon_cache: Dictionary = {}

static func _icon(path: String) -> Texture2D:
	if _icon_cache.has(path):
		return _icon_cache[path]
	var src: Texture2D = load(path)
	var tex: Texture2D = src
	if src:
		var img := src.get_image()
		if img:
			img.resize(_ICON_PX, _ICON_PX, Image.INTERPOLATE_LANCZOS)
			tex = ImageTexture.create_from_image(img)
	_icon_cache[path] = tex
	return tex

## Icono BLANCO (mismo alfa, píxeles a blanco). Necesario para los botones de
## fila cuyo color pone `set_button_color` (modulate MULTIPLICA: un icono negro
## no se puede ACLARAR, uno blanco se tiñe a cualquier tono → negro cuando está
## activado, gris casi blanco cuando no).
static func _icon_blanco(path: String) -> Texture2D:
	var clave := path + "#blanco"
	if _icon_cache.has(clave):
		return _icon_cache[clave]
	var src: Texture2D = load(path)
	var tex: Texture2D = src
	if src:
		var img := src.get_image()
		if img:
			img.resize(_ICON_PX, _ICON_PX, Image.INTERPOLATE_LANCZOS)
			img.convert(Image.FORMAT_RGBA8)
			for y in img.get_height():
				for x in img.get_width():
					var a := img.get_pixel(x, y).a
					if a > 0.0:
						img.set_pixel(x, y, Color(1, 1, 1, a))
			tex = ImageTexture.create_from_image(img)
	_icon_cache[clave] = tex
	return tex

static var _ICON_EYE: Texture2D = _icon_blanco("res://icon/UI/eye.svg")
static var _ICON_EYE_OFF: Texture2D = _icon_blanco("res://icon/UI/eye-off.svg")
static var _ICON_LOCK: Texture2D = _icon_blanco("res://icon/UI/lock.svg")
static var _ICON_LOCK_OPEN: Texture2D = _icon_blanco("res://icon/UI/lock-slash.svg")
static var _CLIP_ICON: Texture2D = _icon_blanco("res://icon/UI/exclude.svg")             # máscara ACTIVA (dos formas solapadas)
static var _CLIP_ICON_OFF: Texture2D = _icon_blanco("res://icon/UI/frame-alt-empty.svg") # máscara INACTIVA (marco vacío)

## Icono por tipo de capa en la columna del nombre (como un editor profesional).
const _TYPE_ICON_PATHS := {
	"rect": "res://icon/UI/square.svg",
	"circle": "res://icon/UI/circle-spark.svg",
	"triangle": "res://icon/UI/triangle.svg",
	"pentagon": "res://icon/UI/pentagon.svg",
	"star": "res://icon/UI/star.svg",
	"polygon": "res://icon/UI/hexagon.svg",
	"path": "res://icon/UI/design_nodoblack.svg",
	"brush": "res://icon/UI/draw.svg",
	"text": "res://icon/UI/text-square.svg",
	"image": "res://icon/UI/media-image.svg",
	"group": "res://icon/UI/folder.svg",
	"artboard": "res://icon/UI/frame-alt.svg",
	"shape": "res://icon/UI/frame-alt-empty.svg",
}
static var _type_icons: Dictionary = {}

static func _type_icon(clave: String) -> Texture2D:
	if _type_icons.has(clave):
		return _type_icons[clave]
	var path: String = _TYPE_ICON_PATHS.get(clave, _TYPE_ICON_PATHS["shape"])
	# _icon_blanco (no _icon): estos SVG traen stroke negro fijo; sin pasar a
	# blanco, set_icon_modulate() en _aplicar_estilo_visibilidad no puede
	# aclararlos — negro × cualquier color de tema sigue dando negro. Bug real
	# visto en captura: icono de "Artboard" invisible sobre panel oscuro.
	var tex := _icon_blanco(path)
	_type_icons[clave] = tex
	return tex

func _clave_icono(nodo: Node, tipo: String) -> String:
	if tipo == "artboard":
		return "artboard"
	if tipo == "group" or nodo is BulkTile:
		return "group"
	if String(tipo).begins_with("text"):
		return "text"
	if nodo is Sprite2D:
		return "image"
	if nodo is Path2D:
		return "path"
	if nodo is Line2D:
		if nodo.has_meta("brush_ref"):
			return "text"   # texto en trazado
		return "brush"
	var cls: String = nodo.get_class() if is_instance_valid(nodo) else ""
	var scr = nodo.get_script() if is_instance_valid(nodo) else null
	var scr_path: String = ""
	if scr != null:
		scr_path = String(scr.resource_path).to_lower()
	for k in ["rect", "circle", "triangle", "pentagon", "star", "polygon"]:
		if scr_path.contains(k):
			return k
	if cls == "Polygon2D":
		return "polygon"
	return "shape"

## IDs de botón por fila.
const _BTN_VIS  := 1
const _BTN_LOCK := 2
const _BTN_CLIP := 3
## Modo de recorte que activa el botón (recorta + dibuja la propia forma).
const _CLIP_ON := 2   # CanvasItem.CLIP_CHILDREN_AND_DRAW

# =============================================================================
# INICIALIZACIÓN Y CONEXIONES DE SEÑALES
# =============================================================================
func _ready() -> void:
	_wire_panel_toggle.call_deferred()
	# Localizar componentes automáticamente en la escena viva si quedan null
	if not layer_tree:
		var escena_activa = get_tree().current_scene
		if escena_activa:
			layer_tree = escena_activa.find_child("LayerTree", true, false) as Tree
			if not layer_tree:
				layer_tree = escena_activa.find_child("Tree", true, false) as Tree

	if not artboard_container:
		var escena_activa = get_tree().current_scene
		if escena_activa:
			artboard_container = escena_activa.find_child("ArtboardsContainer", true, false) as Node2D

	var escena: Node = get_tree().current_scene
	if escena == null:
		escena = owner if owner else get_tree().root
	if escena:
		_contador_label = escena.find_child("Numer layer", true, false) as Label

	_conectar_botones()
	_aplicar_tema_panel()
	_setup_tabs_fusion_pages()

	# Botones por fila (máscara de recorte) → toggle con undo.
	if is_instance_valid(layer_tree) and not layer_tree.button_clicked.is_connected(_on_tree_button_clicked):
		layer_tree.button_clicked.connect(_on_tree_button_clicked)

	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_changed):
		tm.theme_changed.connect(_on_theme_changed)

	var gui := get_node_or_null("/root/GlobalUI")
	if gui and gui.has_signal("ui_mode_changed") and not gui.ui_mode_changed.is_connected(_on_ui_mode_changed):
		gui.ui_mode_changed.connect(_on_ui_mode_changed)

	var lm := get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed") and not lm.language_changed.is_connected(_on_language_changed):
		lm.language_changed.connect(_on_language_changed)

	# Crear timer para actualizaciones batch
	_setup_update_timer()

	_crear_menu_contextual()

	conectar_senales_sistema()
	sincronizar_arbol_completo()

	var _dc := get_node_or_null("/root/DebugConsola")
	if _dc and _dc.has_method("registrar_layersystem"):
		_dc.registrar_layersystem(self)

## Ctrl+G / Ctrl+Shift+G desde CUALQUIER sitio (como el árbol de escena de
## Godot), no solo con el panel de capas enfocado. `_unhandled_key_input` solo
## salta si nadie más consumió la tecla.
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var kc: int = event.keycode if event.keycode != 0 else event.physical_keycode
	# F9 = volcado de diagnóstico del árbol (para verificación con MCP en vivo).
	if kc == KEY_F9:
		_volcar_diagnostico()
		get_viewport().set_input_as_handled()
		return
	# Agrupar / desagrupar: teclas del panel de teclado (Ctrl+G / Ctrl+Shift+G).
	var is_ungroup: bool = VectopenInput.is_action_exact(event, "ungroup")
	var is_group: bool = not is_ungroup and VectopenInput.is_action_exact(event, "group")
	if not (is_group or is_ungroup):
		return
	var fo = get_viewport().gui_get_focus_owner()
	if fo is LineEdit or fo is TextEdit:
		return
	if is_ungroup:
		_desagrupar_seleccion()
	else:
		_agrupar_seleccion()
	get_viewport().set_input_as_handled()

## Escribe en el log el estado REAL del árbol: por cada fila, su profundidad,
## la x del área del nombre (prueba de la sangría), el tipo y cuántos botones
## tiene. Además, la selección viva. Se dispara con F9.
func _volcar_diagnostico() -> void:
	var rt := get_node_or_null("/root/MCPRuntime")
	var log_fn := func(s: String) -> void:
		if rt and rt.has_method("push_runtime_log"):
			rt.push_runtime_log("info", s)
		print(s)
	log_fn.call("── DIAGNÓSTICO PANEL DE CAPAS ──")
	if not is_instance_valid(layer_tree):
		log_fn.call("  layer_tree NULL"); return
	log_fn.call("  columnas=%d  select_mode=%d  focus_mode=%d" % [
		layer_tree.columns, layer_tree.select_mode, layer_tree.focus_mode])
	var raiz: TreeItem = layer_tree.get_root()
	if raiz == null:
		log_fn.call("  root NULL"); return
	_volcar_item(raiz.get_first_child(), 0, layer_tree, log_fn)
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		var nombres: Array = []
		for n in sm.get_selected():
			nombres.append(String(n.name) if is_instance_valid(n) else "?")
		log_fn.call("  SELECCIÓN VIVA: %s" % str(nombres))
	log_fn.call("────────────────────────────────")

func _volcar_item(it: TreeItem, prof: int, tree: Tree, log_fn: Callable) -> void:
	while it != null:
		var area: Rect2 = tree.get_item_area_rect(it, 0)
		var nbtn := it.get_button_count(2)
		var sel := " [SEL]" if it.is_selected(0) else ""
		log_fn.call("  %s%s  prof=%d  nombre.x=%.0f  tipo=%s  botones=%d%s" % [
			"    ".repeat(prof), it.get_text(0), prof, area.position.x,
			str(it.get_metadata(0)), nbtn, sel])
		_volcar_item(it.get_first_child(), prof + 1, tree, log_fn)
		it = it.get_next()

func _on_theme_changed(_mode: String) -> void:
	_aplicar_tema_panel()
	_refrescar_tema_arbol_recursivo()
	_style_rename_editor()
	_apply_view_metrics.call_deferred()   # el tema del árbol vuelve a poner 16 px
	_style_pages_extras()

## Sangrado y Márgenes (pestaña Páginas): se creaban sin colores y en el tema
## claro las etiquetas salían blancas sobre fondo claro (invisibles).
func _style_pages_extras() -> void:
	if not is_instance_valid(_paginas_panel):
		return
	for n in _paginas_panel.find_children("*", "HBoxContainer", true, false):
		if not (n is HBoxContainer):
			continue
		for c in n.get_children():
			if c is Label:
				(c as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
			elif c is SpinBox:
				ProUIStyle.style_line_edit((c as SpinBox).get_line_edit())
				(c as SpinBox).add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)

func _on_ui_mode_changed(_mode: String) -> void:
	_aplicar_tema_panel()
	_refrescar_tema_arbol_recursivo()

func _on_language_changed(_locale: String) -> void:
	if is_instance_valid(_tab_capas_btn):
		_tab_capas_btn.text = tr("Layers")
	if is_instance_valid(_tab_paginas_btn):
		_tab_paginas_btn.text = tr("Pages")
	_update_panel_title()
	var barra := find_child("ButtonsBar", true, false)
	if barra:
		for b in barra.get_children():
			if b is Button and b.has_meta("tooltip_key"):
				b.tooltip_text = tr(String(b.get_meta("tooltip_key")))
	if is_instance_valid(_paginas_panel):
		for node in _paginas_panel.find_children("", "Control", true, false):
			if node.has_meta("txt_key"):
				if "text" in node:
					node.text = tr(String(node.get_meta("txt_key")))

func _refrescar_tema_arbol_recursivo() -> void:
	if not is_instance_valid(layer_tree):
		return
	var root: TreeItem = layer_tree.get_root()
	if root == null:
		return
	var stack: Array[TreeItem] = []
	var child: TreeItem = root.get_first_child()
	while child != null:
		stack.append(child)
		child = child.get_next()
	
	while not stack.is_empty():
		var it: TreeItem = stack.pop_back()
		var nodo = it.get_metadata(1)
		var tipo: String = str(it.get_metadata(0))
		if tipo == "sueltos":
			it.set_custom_color(0, Color(0.95, 0.65, 0.15))
		else:
			var is_vis: bool = nodo.visible if (is_instance_valid(nodo) and "visible" in nodo) else true
			var is_lock: bool = bool(nodo.get_meta("locked", false)) if (is_instance_valid(nodo) and nodo.has_meta("locked")) else false
			_aplicar_estilo_visibilidad(it, is_vis, tipo)
			_tintar_boton_id(it, _BTN_VIS, is_vis)
			_tintar_boton_id(it, _BTN_LOCK, is_lock)
			if is_instance_valid(nodo):
				_refrescar_boton_clip(it, nodo)
		
		var sub: TreeItem = it.get_first_child()
		while sub != null:
			stack.append(sub)
			sub = sub.get_next()

# =============================================================================
# TEMA DEL PANEL — usa los tokens de diseño (ThemeManager), sin blancos/negros fijos
# =============================================================================
func _aplicar_tema_panel() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null:
		return
	var S = tm.Slot

	# The layer counter is hardcoded black in layout.tscn; follow the theme so
	# it stays readable on dark themes.
	if is_instance_valid(_contador_label):
		_contador_label.add_theme_color_override("font_color", tm.get_color(S.TEXT_SECONDARY))
		_contador_label.add_theme_font_size_override("font_size", 11)

	var panel := get_node_or_null("Panel") as Panel
	if panel == null:
		panel = find_child("Panel", false, false) as Panel
	if panel:
		# En Smart UI: Estilo Apple (sin marco, esquinas redondeadas r=14).
		# En Modern UI: Estilo Figma UI3 (acoplado flat, sin radios las esquinas r=0).
		var is_modern: bool = false
		var gui := get_node_or_null("/root/GlobalUI")
		if gui and gui.has_method("is_modern_mode"):
			is_modern = gui.is_modern_mode()

		var sb := StyleBoxFlat.new()
		sb.bg_color = tm.get_color(S.PANEL_SURFACE)
		sb.set_corner_radius_all(0 if is_modern else 14)
		sb.set_border_width_all(0)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 14
		sb.content_margin_bottom = 14
		panel.add_theme_stylebox_override("panel", sb)

	# Más aire entre título / buscador / botones / árbol.
	var vbox := find_child("VBoxContainer", false, false)
	if vbox == null:
		vbox = panel.get_node_or_null("VBoxContainer") if is_instance_valid(panel) else null
	if vbox:
		vbox.add_theme_constant_override("separation", 10)

	var title := find_child("Title", true, false) as Label
	if title:
		# título de panel unificado: 13 px, color de texto, sin mayúsculas
		title.add_theme_color_override("font_color", tm.get_color(S.PANEL_TEXT))
		title.remove_theme_stylebox_override("normal")
		title.add_theme_font_size_override("font_size", 13)
		title.uppercase = false
		if title.text.strip_edges() == title.text.strip_edges().to_upper() and title.text.strip_edges().length() > 1:
			var tt := title.text.strip_edges()
			title.text = tt.substr(0, 1) + tt.substr(1).to_lower()

	var barra := find_child("ButtonsBar", true, false)
	if barra:
		if barra is HBoxContainer:
			barra.add_theme_constant_override("separation", 6)
		# Cada icono va DENTRO de un botón visible: chip gris claro redondeado
		# (estilo Apple), sin borde. Se ve al pasar el ratón y al pulsar.
		var chip: Color = tm.get_color(S.INPUT_BG)
		var hov: Color = tm.get_color(S.BUTTON_HOVER)
		var prs: Color = tm.get_color(S.BUTTON_PRESSED)
		var txt: Color = tm.get_color(S.BUTTON_TEXT)
		var icon_col: Color = tm.get_color(S.ICON_PRIMARY)
		var icon_hov: Color = tm.get_color(S.PANEL_TEXT)
		var icon_prs: Color = tm.get_color(S.ACCENT)
		for b in barra.get_children():
			if b is Button:
				b.custom_minimum_size = Vector2(28, 28)
				b.add_theme_color_override("font_color", txt)
				b.add_theme_color_override("icon_normal_color", icon_col)
				b.add_theme_color_override("icon_hover_color", icon_hov)
				b.add_theme_color_override("icon_pressed_color", icon_prs)
				b.add_theme_color_override("icon_focus_color", icon_col)
				b.add_theme_stylebox_override("normal", _chip_sb(chip))
				b.add_theme_stylebox_override("hover", _chip_sb(hov))
				b.add_theme_stylebox_override("pressed", _chip_sb(prs))

	var buscador := find_child("SearchLayers", true, false) as LineEdit
	if buscador:
		var inp := _btn_sb(tm.get_color(S.INPUT_BG), tm.get_color(S.INPUT_BORDER))
		inp.set_content_margin_all(6)
		buscador.add_theme_stylebox_override("normal", inp)
		var inp_foco := _btn_sb(tm.get_color(S.INPUT_BG), tm.get_interactive_color())
		inp_foco.set_content_margin_all(6)
		buscador.add_theme_stylebox_override("focus", inp_foco)
		buscador.add_theme_color_override("font_color", tm.get_color(S.PANEL_TEXT))
		buscador.add_theme_color_override("font_placeholder_color", tm.get_color(S.TEXT_DISABLED))
		buscador.add_theme_color_override("caret_color", tm.get_color(S.PANEL_TEXT))
		buscador.add_theme_font_size_override("font_size", 12)
	_style_tabs_fusion()

func _tab_sb(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(1)
	sb.border_color = border
	sb.content_margin_left = 6; sb.content_margin_right = 6; sb.content_margin_top = 3; sb.content_margin_bottom = 3
	return sb

func _btn_sb(c: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(6)
	s.set_border_width_all(1)
	s.border_color = border
	s.set_content_margin_all(4)
	return s

## Chip de botón estilo Apple: relleno suave, esquinas 7 px, sin borde.
func _chip_sb(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(7)
	s.content_margin_left = 5
	s.content_margin_right = 5
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


## Los botones de la barra del panel (+, +A, -, D, M, G) no tenían NINGUNA
## señal conectada en la .tscn → no hacían nada. Los cableamos por código.
func _conectar_botones() -> void:
	var barra := get_node_or_null("Panel/VBoxContainer/ButtonsBar")
	if not barra:
		barra = find_child("ButtonsBar", true, false)
	if not barra:
		return
	# + = capa/grupo nuevo vacío · +A = artboard · - = borrar
	# D = duplicar · G = agrupar selección · M = desagrupar
	var mapa := {
		"AddLayer": _on_btn_add_group,
		"AddLayerArtboard": _on_btn_add_artboard,
		"DeleteLayer": _eliminar_seleccion,
		"DuplicateLayer": _duplicar_seleccion,
		"GroupLayer": _agrupar_seleccion,
		"MergeLayer": _desagrupar_seleccion,
	}
	for nombre in mapa:
		var b := barra.get_node_or_null(nombre) as Button
		if b and not b.pressed.is_connected(mapa[nombre]):
			b.pressed.connect(mapa[nombre])
	# Iconos + tooltips (se entienden mejor que las letras +/+A/-/D/M/G).
	_icono_boton(barra, "AddLayer", "res://icon/UI/plus-square-dashed.svg", "New group/layer (empty)")
	_icono_boton(barra, "AddLayerArtboard", "res://icon/UI/frame-plus-in.svg", "New artboard")
	_icono_boton(barra, "DeleteLayer", "res://icon/UI/trash.svg", "Delete selection")
	_icono_boton(barra, "DuplicateLayer", "res://icon/UI/copy.svg", "Duplicate selection")
	_icono_boton(barra, "GroupLayer", "res://icon/UI/folder.svg", "Group selection (Ctrl+G)")
	_icono_boton(barra, "MergeLayer", "res://icon/UI/arrow-separate.svg", "Ungroup (Ctrl+Shift+G)")

	# Buscador de capas → filtra el árbol (nombre o fichas is:oculto / is:grupo /
	# is:texto / is:imagen / is:bloqueado / is:seleccionado). El filtro ya está
	# implementado en Layertree.actualizar_filtro_busqueda; aquí solo lo cableamos.
	var buscador := find_child("SearchLayers", true, false) as LineEdit
	if is_instance_valid(buscador) and not buscador.text_changed.is_connected(_on_buscar_capas):
		buscador.text_changed.connect(_on_buscar_capas)

func _on_buscar_capas(texto: String) -> void:
	if is_instance_valid(layer_tree) and layer_tree.has_method("actualizar_filtro_busqueda"):
		layer_tree.actualizar_filtro_busqueda(texto)

# =============================================================================
# PESTAÑAS [ CAPAS | PÁGINAS ] Y PANEL DE FUSIÓN / PLIEGOS
# =============================================================================
func _setup_tabs_fusion_pages() -> void:
	if Engine.is_editor_hint():
		return
	var vbox := get_node_or_null("Panel/VBoxContainer") as VBoxContainer
	if not vbox:
		vbox = find_child("VBoxContainer", true, false) as VBoxContainer
	if not vbox:
		return

	var title_bar := vbox.get_node_or_null("TitleBar") as Control

	# 1. Contenedor de pestañas [ Capas | Páginas ]
	var tabs_box := HBoxContainer.new()
	tabs_box.name = "TabsCapasPaginas"
	tabs_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs_box.add_theme_constant_override("separation", 4)

	_tab_capas_btn = Button.new()
	_tab_capas_btn.text = tr("Layers")
	_tab_capas_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_capas_btn.custom_minimum_size = Vector2(0, 26)
	_tab_capas_btn.focus_mode = Control.FOCUS_NONE
	_tab_capas_btn.add_theme_font_size_override("font_size", 11)
	_tab_capas_btn.pressed.connect(func(): _switch_left_tab("capas"))
	tabs_box.add_child(_tab_capas_btn)

	_tab_paginas_btn = Button.new()
	_tab_paginas_btn.text = tr("Pages")
	_tab_paginas_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_paginas_btn.custom_minimum_size = Vector2(0, 26)
	_tab_paginas_btn.focus_mode = Control.FOCUS_NONE
	_tab_paginas_btn.add_theme_font_size_override("font_size", 11)
	_tab_paginas_btn.pressed.connect(func(): _switch_left_tab("paginas"))
	tabs_box.add_child(_tab_paginas_btn)

	# Recursos: biblioteca reutilizable (logos, iconos…), como Assets de Affinity
	_tab_recursos_btn = Button.new()
	_tab_recursos_btn.name = "TabRecursos"
	_tab_recursos_btn.text = "Recursos"
	_tab_recursos_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_recursos_btn.custom_minimum_size = Vector2(0, 26)
	_tab_recursos_btn.focus_mode = Control.FOCUS_NONE
	_tab_recursos_btn.add_theme_font_size_override("font_size", 11)
	_tab_recursos_btn.pressed.connect(func(): _switch_left_tab("recursos"))
	tabs_box.add_child(_tab_recursos_btn)

	if title_bar:
		vbox.add_child(tabs_box)
		vbox.move_child(tabs_box, title_bar.get_index() + 1)
	else:
		vbox.add_child(tabs_box)
		vbox.move_child(tabs_box, 0)

	# 2. Fila de fusión y opacidad bajo las pestañas de capas
	_fusion_row = HBoxContainer.new()
	_fusion_row.name = "FusionRow"
	_fusion_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fusion_row.add_theme_constant_override("separation", 6)

	_opt_blend_mode = OptionButton.new()
	_opt_blend_mode.add_item("Normal")
	_opt_blend_mode.add_item("Multiplicar")
	_opt_blend_mode.add_item("Pantalla")
	_opt_blend_mode.add_item("Superponer")
	_opt_blend_mode.add_item("Aclarar")
	_opt_blend_mode.add_item("Oscurecer")
	_opt_blend_mode.add_item("Diferencia")
	_opt_blend_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_blend_mode.custom_minimum_size = Vector2(0, 24)
	_opt_blend_mode.focus_mode = Control.FOCUS_NONE
	_opt_blend_mode.add_theme_font_size_override("font_size", 10)
	_opt_blend_mode.item_selected.connect(_on_left_blend_mode_selected)
	_fusion_row.add_child(_opt_blend_mode)

	_slider_opacity = HSlider.new()
	_slider_opacity.min_value = 0.0
	_slider_opacity.max_value = 100.0
	_slider_opacity.step = 1.0
	_slider_opacity.value = 100.0
	_slider_opacity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_opacity.custom_minimum_size = Vector2(60, 20)
	_slider_opacity.value_changed.connect(_on_left_opacity_changed)
	_fusion_row.add_child(_slider_opacity)

	_lbl_opacity = Label.new()
	_lbl_opacity.text = "100%"
	_lbl_opacity.custom_minimum_size = Vector2(36, 0)
	_lbl_opacity.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_opacity.add_theme_font_size_override("font_size", 10)
	_fusion_row.add_child(_lbl_opacity)

	vbox.add_child(_fusion_row)
	vbox.move_child(_fusion_row, tabs_box.get_index() + 1)

	# 3. Panel de Páginas y Pliegos
	_paginas_panel = VBoxContainer.new()
	_paginas_panel.name = "PaginasPanel"
	_paginas_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paginas_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paginas_panel.add_theme_constant_override("separation", 8)
	_paginas_panel.visible = false
	vbox.add_child(_paginas_panel)

	_build_paginas_panel_content()
	_recursos_panel = load("res://script_gdscript/ui/panels/assets/assets_panel.gd").new()
	_recursos_panel.visible = false
	vbox.add_child(_recursos_panel)
	_style_tabs_fusion()

	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(_on_inspector_props_for_fusion)

func _build_paginas_panel_content() -> void:
	# Panel de páginas para documentos grandes (miniaturas virtualizadas,
	# ir a página, reordenar, selección múltiple). Antes: una ItemList de nombres.
	_pages_panel = PagesPanel.new()
	_paginas_panel.add_child(_pages_panel)

	# VAL-06: retícula de la página (antes «Sangrado» y «Márgenes» sueltos que
	# no estaban conectados a nada).
	# Retícula y página maestra en una zona con DESPLAZAMIENTO propio que
	# comparte el alto con las miniaturas: antes, en un panel bajo, la sección
	# de maestra se salía por debajo (encima del pie «N capas»).
	_pages_panel.size_flags_stretch_ratio = 1.4
	var extras_scroll := ScrollContainer.new()
	extras_scroll.name = "PageExtrasScroll"
	extras_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	extras_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extras_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	extras_scroll.size_flags_stretch_ratio = 1.0
	_paginas_panel.add_child(extras_scroll)
	var extras := VBoxContainer.new()
	extras.name = "PageExtras"
	extras.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extras.add_theme_constant_override("separation", 8)
	extras_scroll.add_child(extras)
	extras.add_child(PageLayoutSection.new())
	extras.add_child(load("res://script_gdscript/ui/components/master_pages_section.gd").new())
	_style_pages_extras()

func _switch_left_tab(tab: String) -> void:
	_active_left_tab = tab
	LayersSettings.save_value("last_tab", tab)
	_update_panel_title()
	var is_capas: bool = (tab == "capas")
	if is_instance_valid(_fusion_row): _fusion_row.visible = is_capas
	var buscador = find_child("SearchLayers", true, false) as Control
	if is_instance_valid(buscador): buscador.visible = is_capas
	var buttons_bar = find_child("ButtonsBar", true, false) as Control
	if is_instance_valid(buttons_bar): buttons_bar.visible = is_capas
	var layers_cont = find_child("LayersContainer", true, false) as Control
	if is_instance_valid(layers_cont): layers_cont.visible = is_capas
	if is_instance_valid(_paginas_panel):
		_paginas_panel.visible = tab == "paginas"
		if tab == "paginas":
			_refresh_paginas_list()
	if is_instance_valid(_recursos_panel):
		_recursos_panel.visible = tab == "recursos"
		if tab == "recursos":
			_recursos_panel.refresh()
	_style_tabs_fusion()

## El título del panel sigue a la pestaña (antes decía «CAPAS» también en
## Páginas y Recursos).
func _update_panel_title() -> void:
	var title := find_child("Title", true, false) as Label
	if title:
		title.text = tr({"paginas": "PÁGINAS", "recursos": "RECURSOS"}.get(_active_left_tab, "LAYERS"))

func _on_left_blend_mode_selected(index: int) -> void:
	if not is_instance_valid(_opt_blend_mode): return
	var mode_name: String = _opt_blend_mode.get_item_text(index)
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("blend_mode", mode_name)

func _on_left_opacity_changed(val: float) -> void:
	if is_instance_valid(_lbl_opacity):
		_lbl_opacity.text = "%d%%" % int(val)
	# The slider is 0..100 but InspectorCore's "opacity" is 0..1 (modulate.a)
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("apply"):
		ic.apply("opacity", val / 100.0)

func _on_inspector_props_for_fusion(props: Dictionary) -> void:
	if props.has("opacity") and is_instance_valid(_slider_opacity):
		var op_val: float = float(props["opacity"]["value"]) * 100.0
		_slider_opacity.set_value_no_signal(op_val)
		if is_instance_valid(_lbl_opacity):
			_lbl_opacity.text = "%d%%" % roundi(op_val)
	if props.has("blend_mode") and is_instance_valid(_opt_blend_mode):
		var bm_val: String = String(props["blend_mode"]["value"])
		for i in range(_opt_blend_mode.item_count):
			if _opt_blend_mode.get_item_text(i) == bm_val:
				_opt_blend_mode.selected = i
				break

func _on_pagina_selected(idx: int) -> void:
	if not is_instance_valid(_paginas_list): return
	var ab_name: String = _paginas_list.get_item_text(idx)
	if not is_instance_valid(artboard_container): return
	var ab := artboard_container.find_child(ab_name, false, false) as Node2D
	if is_instance_valid(ab):
		var m := _mgr()
		if m and m.has_method("set_active_artboard"):
			m.set_active_artboard(ab)
		var cam := get_viewport().get_camera_2d()
		if cam:
			cam.global_position = ab.global_position + (ab.artboard_size / 2.0 if "artboard_size" in ab else Vector2.ZERO)

func _refresh_paginas_list() -> void:
	if is_instance_valid(_pages_panel):
		_pages_panel.refresh()
	if not is_instance_valid(_paginas_list): return
	_paginas_list.clear()
	if not is_instance_valid(artboard_container): return
	for ch in artboard_container.get_children():
		if _es_artboard(ch):
			var idx: int = _paginas_list.add_item(ch.name)
			var m := _mgr()
			if m and m.has_method("get_active_artboard") and m.get_active_artboard() == ch:
				_paginas_list.select(idx)

func _style_tabs_fusion() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	# Active tab outline uses the interactive color (white on dark, blue on light)
	var accent: Color = tm.get_interactive_color() if (tm and tm.has_method("get_interactive_color")) else (tm.get_color(S.ACCENT) if (tm and S) else Color("0a84ff"))
	var panel_bg: Color = tm.get_color(S.PANEL_BG) if (tm and S) else Color(0.18, 0.18, 0.20, 1.0)
	var surface_raised: Color = tm.get_color(S.SURFACE_RAISED) if (tm and S) else Color(0.24, 0.24, 0.26, 1.0)
	var button_bg: Color = tm.get_color(S.BUTTON_BG) if (tm and S) else panel_bg
	var panel_text: Color = tm.get_color(S.PANEL_TEXT) if (tm and S) else Color(0.92, 0.92, 0.94, 1.0)
	var muted: Color = tm.get_color(S.TEXT_SECONDARY) if (tm and S) else Color(0.55, 0.55, 0.58, 1.0)
	var border_col: Color = tm.get_color(S.BORDER) if (tm and S) else Color(0.24, 0.24, 0.26, 1.0)

	# Las tres pestañas, IGUALES y con TODOS los estados (antes al pulsar
	# salía el gris oscuro de Godot y el texto no se leía): gris claro;
	# con el ratón encima, casi blanco; la activa, blanca con borde de acento.
	# El texto siempre oscuro (claro en el tema oscuro).
	var hover_bg: Color = button_bg.lerp(surface_raised, 0.6) if not (tm and tm.is_dark()) else button_bg.lightened(0.08)
	# Opacidad: el mismo slider suave que Páginas y Recursos
	if is_instance_valid(_slider_opacity):
		ProUIStyle.style_slider_soft(_slider_opacity)
	for pair in [[_tab_capas_btn, "capas"], [_tab_paginas_btn, "paginas"], [_tab_recursos_btn, "recursos"]]:
		var tb: Button = pair[0]
		if not is_instance_valid(tb):
			continue
		var is_act: bool = (_active_left_tab == pair[1])
		var base_bg: Color = surface_raised if is_act else button_bg
		var bcol: Color = accent if is_act else border_col
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_stylebox_override("normal", _tab_sb(base_bg, bcol))
		tb.add_theme_stylebox_override("hover", _tab_sb(surface_raised if is_act else hover_bg, accent if is_act else border_col))
		tb.add_theme_stylebox_override("pressed", _tab_sb(surface_raised, accent))
		tb.add_theme_stylebox_override("hover_pressed", _tab_sb(surface_raised, accent))
		tb.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			tb.add_theme_color_override(k, panel_text if (is_act or k != "font_color") else panel_text.lerp(muted, 0.35))

	if is_instance_valid(_opt_blend_mode):
		var sb_opt := StyleBoxFlat.new()
		sb_opt.bg_color = tm.get_color(S.INPUT_BG) if (tm and S) else panel_bg
		sb_opt.set_corner_radius_all(4)
		sb_opt.set_border_width_all(1)
		sb_opt.border_color = border_col
		sb_opt.content_margin_left = 8; sb_opt.content_margin_right = 6; sb_opt.content_margin_top = 2; sb_opt.content_margin_bottom = 2
		_opt_blend_mode.add_theme_stylebox_override("normal", sb_opt)
		_opt_blend_mode.add_theme_stylebox_override("hover", sb_opt)
		_opt_blend_mode.add_theme_color_override("font_color", panel_text)

	if is_instance_valid(_lbl_opacity):
		_lbl_opacity.add_theme_color_override("font_color", muted)


func _icono_boton(barra: Node, nombre: String, ruta_icono: String, texto: String) -> void:
	var b := barra.get_node_or_null(nombre) as Button
	if not b:
		return
	b.tooltip_text = tr(texto)
	b.set_meta("tooltip_key", texto)
	# _icon_blanco: el Theme global ya tiñe "icon_normal_color" en todos los
	# Button (ver ThemeManager.gd), pero esa multiplicación no puede aclarar
	# un SVG con stroke negro — mismo bug que _type_icon, mismo arreglo.
	var tex := _icon_blanco(ruta_icono)
	if tex:
		b.icon = tex
		b.text = ""
		b.expand_icon = false


func _hm() -> Node:
	return get_node_or_null("/root/HistoryManager")

func _mgr() -> ArtboardManager:
	return ArtboardManager.find(get_tree()) if get_tree() else null

func _artboard_activo() -> Node2D:
	var m := _mgr()
	if m and m.has_method("get_active_artboard"):
		var a = m.get_active_artboard()
		if is_instance_valid(a):
			return a
	if is_instance_valid(artboard_container):
		for ch in artboard_container.get_children():
			if _es_artboard(ch):
				return ch
	return null


## "+A": crea un artboard nuevo a la derecha del último (como añadir una página).
func _on_btn_add_artboard() -> void:
	if not is_instance_valid(artboard_container):
		return
	var GAP := 80.0
	var pos := Vector2(0, 0)
	var size := Vector2(794, 1123)
	var previos: Array = []
	for ch in artboard_container.get_children():
		if _es_artboard(ch):
			previos.append(ch)
	if not previos.is_empty():
		var ref: Node2D = previos.back()
		size = ref.artboard_size
		pos = ref.global_position + Vector2(ref.artboard_size.x + GAP, 0)
	var ab := Node2D.new()
	ab.set_script(load("res://scripts/canvas/artboard.gd"))
	ab.name = NameUtils.unique_child_name(artboard_container, "Artboard")
	ab.artboard_size = size
	var cont := artboard_container
	var m := _mgr()
	var do_fn := func() -> void:
		if not is_instance_valid(ab):
			return
		if ab.get_parent() == null:
			cont.add_child(ab)
		ab.global_position = pos
		if m and m.has_method("set_active_artboard"):
			m.set_active_artboard(ab)
	var undo_fn := func() -> void:
		if is_instance_valid(ab) and ab.get_parent():
			ab.get_parent().remove_child(ab)
	var h := _hm()
	if h and h.has_method("register_action"):
		h.register_action("Crear artboard")
		h.add_do(do_fn)
		h.add_undo(undo_fn)
		h.commit()
	do_fn.call()


## "+": crea un grupo vacío en el artboard activo (equivalente a "nueva capa").
func _on_btn_add_group() -> void:
	var destino := _artboard_activo()
	if not is_instance_valid(destino):
		return
	var grupo := Node2D.new()
	grupo.name = NameUtils.unique_child_name(destino, "Grupo")
	grupo.set_meta("shape_type", "group")
	grupo.position = Vector2(40, 40)
	var do_fn := func() -> void:
		if is_instance_valid(grupo) and grupo.get_parent() == null:
			destino.add_child(grupo)
	var undo_fn := func() -> void:
		if is_instance_valid(grupo) and grupo.get_parent():
			grupo.get_parent().remove_child(grupo)
	var h := _hm()
	if h and h.has_method("register_action"):
		h.register_action("Crear grupo")
		h.add_do(do_fn)
		h.add_undo(undo_fn)
		h.commit()
	do_fn.call()


## "-": borra el elemento seleccionado en el árbol (figura, grupo o artboard).
func _on_btn_delete() -> void:
	if not is_instance_valid(layer_tree):
		return
	var sel: TreeItem = layer_tree.get_selected()
	if not sel:
		return
	var nodo = sel.get_metadata(1)
	if not is_instance_valid(nodo) or not (nodo is Node):
		return
	var padre: Node = nodo.get_parent()
	var idx: int = nodo.get_index()
	var do_fn := func() -> void:
		if is_instance_valid(nodo) and nodo.get_parent():
			nodo.get_parent().remove_child(nodo)
	var undo_fn := func() -> void:
		if is_instance_valid(nodo) and is_instance_valid(padre) and nodo.get_parent() == null:
			padre.add_child(nodo)
			padre.move_child(nodo, mini(idx, padre.get_child_count() - 1))
	var h := _hm()
	if h and h.has_method("register_action"):
		h.register_action("Eliminar del panel de capas")
		h.add_do(do_fn)
		h.add_undo(undo_fn)
		h.commit()
	do_fn.call()


func conectar_senales_sistema() -> void:
	add_to_group(&"_vectopen_layers_panel")
	if not is_instance_valid(artboard_container):
		return
			
	# Monitorear si se añaden o quitan Artboards del contenedor principal
	if not artboard_container.child_entered_tree.is_connected(_on_node_added):
		artboard_container.child_entered_tree.connect(_on_node_added)
			
	# CORRECCIÓN DEL CRASH: 'child_exiting_tree' en lugar de 'child_exited_tree'
	if not artboard_container.child_exiting_tree.is_connected(_on_node_removed):
		artboard_container.child_exiting_tree.connect(_on_node_removed)

	# Altas / bajas a CUALQUIER profundidad (figura dentro de figura, dentro de
	# un grupo…). Antes solo se oían los hijos directos del contenedor y de
	# cada artboard: al meter una figura dentro de otra se borraba su fila y
	# nunca volvía a salir ("subcapas no visibles").
	var st := get_tree()
	if st and not st.node_added.is_connected(_on_any_node_added):
		st.node_added.connect(_on_any_node_added)
	if st and not st.node_removed.is_connected(_on_any_node_removed):
		st.node_removed.connect(_on_any_node_removed)

	# Conectar el evento de edición del propio Tree
	if is_instance_valid(layer_tree):
		if not layer_tree.item_edited.is_connected(_on_layer_tree_item_edited):
			layer_tree.item_edited.connect(_on_layer_tree_item_edited)
		# El LayerTree reparenta nodos reales en su _drop_data (drag&drop). Tras
		# eso hay que re-sincronizar el árbol con la jerarquía nueva — antes esta
		# señal se emitía pero nadie la escuchaba, así que el panel quedaba
		# desincronizado hasta el siguiente cambio estructural.
		if layer_tree.has_signal("hierarchy_changed_by_user") \
				and not layer_tree.hierarchy_changed_by_user.is_connected(_on_hierarchy_changed_by_user):
			layer_tree.hierarchy_changed_by_user.connect(_on_hierarchy_changed_by_user)

	# Refrescar el árbol (y con él, el indicador de "fuera del artboard") cuando
	# se termina de mover/transformar una figura — MoveTool.gd no emitía esta
	# señal (existía en GlobalEvents pero nada la disparaba); se conectó
	# también ahí. Sin esto, arrastrar una figura fuera del artboard no
	# actualizaba el panel de capas hasta el siguiente cambio estructural.
	if GlobalEvents and not GlobalEvents.object_transformed.is_connected(_on_object_transformed):
		GlobalEvents.object_transformed.connect(_on_object_transformed)

	# ── Sincronía BIDIRECCIONAL de selección (Fase 1) ─────────────────────────
	# Lienzo → panel: SelectionManager re-emite `GlobalEvents.selection_changed`.
	if GlobalEvents and GlobalEvents.has_signal("selection_changed") \
			and not GlobalEvents.selection_changed.is_connected(_on_canvas_selection_changed):
		GlobalEvents.selection_changed.connect(_on_canvas_selection_changed)
	# Panel → lienzo: cuando el usuario cambia la selección EN el árbol.
	if is_instance_valid(layer_tree):
		if layer_tree.has_signal("multi_selected") \
				and not layer_tree.multi_selected.is_connected(_on_tree_selection_changed):
			layer_tree.multi_selected.connect(_on_tree_selection_changed)
		if not layer_tree.item_selected.is_connected(_on_tree_item_selected):
			layer_tree.item_selected.connect(_on_tree_item_selected)
		if not layer_tree.item_collapsed.is_connected(_on_item_collapsed):
			layer_tree.item_collapsed.connect(_on_item_collapsed)
		# Menú contextual (clic derecho) de la fila.
		if layer_tree.has_signal("item_right_clicked") \
				and not layer_tree.item_right_clicked.is_connected(_mostrar_menu_contextual):
			layer_tree.item_right_clicked.connect(_mostrar_menu_contextual)
		# Navegación por teclado: Espacio (visibilidad) y Ctrl+G / Ctrl+Shift+G.
		if layer_tree.has_signal("key_toggle_visibility") \
				and not layer_tree.key_toggle_visibility.is_connected(_on_key_toggle_visibility):
			layer_tree.key_toggle_visibility.connect(_on_key_toggle_visibility)
			layer_tree.key_group_request.connect(_agrupar_seleccion)
			layer_tree.key_ungroup_request.connect(_desagrupar_seleccion)


## El usuario reordenó / reparentó nodos arrastrando en el propio panel de capas
## (LayerTree._drop_data ya movió los Node2D reales). Re-sincronizamos el árbol
## contra la jerarquía nueva.
##
## CRÍTICO: esta señal se emite DENTRO de `_drop_data`, es decir mientras Godot
## sigue ejecutando su máquina de estados de drag&drop del Viewport. Si
## `sincronizar_arbol_completo` (que hace `layer_tree.clear()` → libera TODOS los
## TreeItem) corre demasiado pronto, el sistema de drag de Godot se queda con
## punteros colgantes y el SIGUIENTE arrastre no arranca ("primer anidado OK, el
## segundo bloquea"). Por eso se aplaza a un frame LIMPIO, ya terminada la
## gestión del drop.
func _on_hierarchy_changed_by_user() -> void:
	if _bloquear_sincronizacion:
		return
	_resync_tras_drag()

func _resync_tras_drag() -> void:
	await get_tree().process_frame   # deja terminar la máquina de drag de Godot
	await get_tree().process_frame
	if not _bloquear_sincronizacion:
		sincronizar_arbol_completo()


func _on_object_transformed() -> void:
	# Mover/rotar/escalar NO cambia la ESTRUCTURA del árbol, solo si la figura
	# quedó fuera del artboard. Refrescamos ese indicador in situ en vez de
	# reconstruir N TreeItems. Agrupado a UNA vez por frame: al teclear en un
	# texto llegaba un evento por tecla y con 300 figuras costaba ~195 ms/tecla.
	if _refresco_estado_pendiente:
		return
	_refresco_estado_pendiente = true
	_refrescar_indicadores_estado_diferido.call_deferred()

var _refresco_estado_pendiente := false
## nodo → "fuera|visible|nombre" del último refresco (solo se tocan las filas
## cuyo estado CAMBIÓ: set_text/set_button del Tree son lo caro).
var _estado_fila: Dictionary = {}

func _refrescar_indicadores_estado_diferido() -> void:
	_refresco_estado_pendiente = false
	_refrescar_indicadores_estado()

## Guarda contra el eco: cuando reflejamos la selección del lienzo EN el árbol,
## los `select()` disparan `multi_selected`, que reenviaría al lienzo, etc.
var _reflejando_seleccion: bool = false

## El lienzo (SelectionManager) cambió la selección. Reflejamos esas figuras
## como filas seleccionadas en el árbol, abrimos sus padres y hacemos scroll.
func _on_canvas_selection_changed(shapes: Array) -> void:
	if not is_instance_valid(layer_tree) or _reflejando_seleccion:
		return
	_reflejando_seleccion = true
	layer_tree.deselect_all()
	var primero: TreeItem = null
	for s in shapes:
		if not (s is Node) or not is_instance_valid(s):
			continue
		var it: TreeItem = _item_para_nodo(s)
		if it == null:
			continue
		it.select(0)
		var p := it.get_parent()
		while p != null:
			p.collapsed = false
			p = p.get_parent()
		if primero == null:
			primero = it
	if primero != null:
		layer_tree.scroll_to_item(primero)
	_reflejando_seleccion = false

## TreeItem que representa a `nodo` (o a su ancestro-capa más cercano si el nodo
## es un hijo interno de render que no aparece como fila propia).
func _item_para_nodo(nodo: Node) -> TreeItem:
	var actual: Node = nodo
	while is_instance_valid(actual):
		if _node_to_item_map.has(actual):
			var it: TreeItem = _node_to_item_map[actual]
			if is_instance_valid(it):
				return it
		actual = actual.get_parent()
	return null

## El usuario cambió la selección EN el árbol (clic, Ctrl+clic, Shift+rango).
## `multi_selected` se dispara una vez por fila afectada → diferimos para
## empujar UNA sola vez el conjunto final a SelectionManager.
func _on_tree_selection_changed(_item: TreeItem = null, _column: int = 0, _selected: bool = false) -> void:
	if _reflejando_seleccion:
		return
	call_deferred("_empujar_seleccion_del_arbol")

func _on_tree_item_selected() -> void:
	if _reflejando_seleccion:
		return
	call_deferred("_empujar_seleccion_del_arbol")

func _empujar_seleccion_del_arbol() -> void:
	if _reflejando_seleccion or not is_instance_valid(layer_tree):
		return
	var sm := get_node_or_null("/root/SelectionManager")
	if sm == null:
		return
	var nodos: Array = []
	var it: TreeItem = layer_tree.get_next_selected(null)
	if it != null and str(it.get_metadata(0)) == "more":
		_mostrar_mas(it)
		return
	while it != null:
		var n = it.get_metadata(1)
		if is_instance_valid(n) and n is Node2D:
			nodos.append(n)
		it = layer_tree.get_next_selected(it)
	_reflejando_seleccion = true
	sm.set_selection(nodos)
	_reflejando_seleccion = false

## Recorre los items ya existentes y actualiza texto/color/aviso sin recrearlos.
func _refrescar_indicadores_estado() -> void:
	if _bloquear_sincronizacion or not is_instance_valid(layer_tree):
		return
	for nodo in _node_to_item_map.keys():
		var item: TreeItem = _node_to_item_map[nodo]
		if not is_instance_valid(item) or not is_instance_valid(nodo):
			continue
		var tipo := str(item.get_metadata(0))
		if tipo == "artboard" or tipo == "sueltos":
			continue
		# Suelto de primer nivel (hijo directo del grupo "Fuera de artboard") →
		# fuera por definición. Más profundo → se compara con su contenedor local.
		var es_suelto_top: bool = item.get_parent() == _sueltos_item
		var ab := _encontrar_artboard_ancestro(nodo)
		var fuera := es_suelto_top or (ab != null and _esta_fuera_del_artboard(nodo, ab))
		var base_name := _nombre_visible_nodo(nodo)
		var firma := "%s|%s|%s" % [fuera, nodo.visible, base_name]
		if _estado_fila.get(nodo) == firma and item.get_text(0).begins_with(base_name):
			continue   # sin cambios: no tocar la fila
		_estado_fila[nodo] = firma
		item.set_text(0, base_name + ("  ⚠ fuera del artboard" if fuera else ""))
		var idx := _indice_boton(item, 2, _BTN_VIS)
		if idx >= 0:
			item.set_button(2, idx, _ICON_EYE if nodo.visible else _ICON_EYE_OFF)
			_tintar_boton_id(item, _BTN_VIS, nodo.visible)
		_aplicar_estilo_visibilidad(item, nodo.visible, tipo)
		if fuera and nodo.visible:
			item.set_custom_color(0, Color(0.95, 0.65, 0.15))
	_repintar_canvas()


# =============================================================================
# SINCRO CORE: CONSTRUCCIÓN JERÁRQUICA DE LA UI
# =============================================================================
func sincronizar_arbol_completo() -> void:
	if _bloquear_sincronizacion or not is_instance_valid(layer_tree) or not is_instance_valid(artboard_container):
		return

	_bloquear_sincronizacion = true
	_arbol_pendiente = false
	layer_tree.clear()
	_node_to_item_map.clear()
	_pending_changes.clear()
	_sueltos_item = null

	# `Tree.clear()` puede dejar el estado de drop en un limbo → tras el primer
	# reparent por arrastre, `get_drop_section_at_position()` devolvía -100 y
	# NINGÚN drop posterior anidaba (todos sacaban la figura al artboard).
	# Re-afirmamos el modo de drop combinado (ENCIMA | ENTRE) en cada rebuild.
	if "drop_mode_flags" in layer_tree:
		layer_tree.drop_mode_flags = 3

	# Crear la raíz invisible obligatoria para el Tree
	var raiz_oculta : TreeItem = layer_tree.create_item()
	if not raiz_oculta:
		_bloquear_sincronizacion = false
		return

	# Limpiar registro de artboards antiguos para evitar fugas de memoria
	_artboards_conectados.clear()

	# Los hijos directos del contenedor son de DOS clases: artboards y figuras
	# SUELTAS (fuera de todo artboard). Solo se agrupan si realmente hay figuras sueltas.
	var hijos_sueltos: Array[Node2D] = []
	for hijo in artboard_container.get_children():
		if _es_artboard(hijo):
			_vincular_senales_artboard(hijo)
			_construir_nodo_recursivo(raiz_oculta, hijo, hijo)
		elif hijo is Node2D and hijo.name != "Contorno_Stroke":
			hijos_sueltos.append(hijo)

	if not hijos_sueltos.is_empty():
		var item_sueltos := _get_sueltos_item()
		for hijo_suelto in hijos_sueltos:
			_construir_nodo_recursivo(item_sueltos, hijo_suelto, null)

	_bloquear_sincronizacion = false
	_repintar_canvas()


## Crea (perezosamente) el grupo raíz "Fuera de artboard". null-safe.
func _get_sueltos_item() -> TreeItem:
	if is_instance_valid(_sueltos_item):
		return _sueltos_item
	var raiz := layer_tree.get_root()
	if not raiz:
		return raiz
	_sueltos_item = layer_tree.create_item(raiz)
	_sueltos_item.set_cell_mode(0, TreeItem.CELL_MODE_STRING)
	_sueltos_item.set_text(0, SUELTOS_LABEL)
	_sueltos_item.set_editable(0, false)
	for c in 3:
		_sueltos_item.set_selectable(c, false)
	_sueltos_item.set_metadata(0, "sueltos")
	_sueltos_item.set_custom_color(0, Color(0.95, 0.65, 0.15))
	return _sueltos_item


func _construir_nodo_recursivo(parent_item: TreeItem, real_node: Node2D, artboard_actual: Node2D) -> void:
	if not is_instance_valid(real_node) or real_node.name == "Contorno_Stroke":
		return # Ignorar líneas estéticas auxiliares de las herramientas

	# Crear el TreeItem para este nodo
	var item = _create_tree_item(parent_item, real_node, artboard_actual)
	if item == null:
		return

	# Se recurre si el nodo tiene hijos que son CAPAS: grupo, artboard, O una
	# figura/texto que a su vez contiene otras figuras (elemento DENTRO de
	# elemento, cualquier profundidad). Los hijos internos de render
	# (Contorno_Stroke, Render_Visual, DisplayLabel…) los descarta `_es_capa` /
	# el filtro `hijo is Node2D`, así que una figura hoja no genera flecha ">".
	var tipo := str(item.get_metadata(0))
	var es_contenedor := tipo == "group" or tipo == "artboard" or tipo == "sueltos"
	if not es_contenedor and not _tiene_hijos_capa(real_node):
		return

	var ab_para_hijos: Node2D = artboard_actual if artboard_actual != null else real_node
	var hijos: Array = []
	for hijo in real_node.get_children():
		if hijo is Node2D and _es_capa(hijo):
			hijos.append(hijo)
	# Documentos grandes: el árbol de Godot prepara CADA fila (≈1 ms) aunque
	# no se vea → con miles de capas el panel congelaba la app segundos. Un
	# grupo con muchas capas empieza CERRADO y sus filas se crean al abrirlo;
	# un contenedor con muchísimas, por tandas («Mostrar N más…»).
	if tipo == "group" and hijos.size() > LAZY_GROUP_MIN:
		_poner_perezoso(item, ab_para_hijos)
		return
	_construir_hijos_paginados(item, hijos, ab_para_hijos)

# ── Capas por demanda (documentos grandes) ───────────────────────────────────
const LAZY_GROUP_MIN := 12     # grupos con más capas: cerrados y por demanda
const LAYER_PAGE := 200        # filas por tanda en un contenedor

func _poner_perezoso(item: TreeItem, ab: Node2D) -> void:
	item.collapsed = true
	var ph := layer_tree.create_item(item)
	ph.set_text(0, "…")
	ph.set_metadata(0, "lazy")
	for c in 3:
		ph.set_selectable(c, false)
	item.set_meta("lazy_ab", ab)

func _es_perezoso(item: TreeItem) -> bool:
	var f := item.get_first_child() if item else null
	return f != null and str(f.get_metadata(0)) == "lazy"

func _construir_hijos_paginados(parent_item: TreeItem, hijos: Array, ab: Node2D) -> void:
	var fin := mini(hijos.size(), LAYER_PAGE)
	for i in fin:
		_construir_nodo_recursivo(parent_item, hijos[i], ab)
	if fin < hijos.size():
		_crear_fila_mas(parent_item, hijos.slice(fin), ab)

func _crear_fila_mas(parent_item: TreeItem, nodes: Array, ab: Node2D) -> TreeItem:
	var more := layer_tree.create_item(parent_item)
	more.set_text(0, tr("Mostrar %d capas más…") % nodes.size())
	more.set_metadata(0, "more")
	more.set_custom_color(0, _color_boton(false).lerp(_color_boton(true), 0.6))
	for c in [1, 2]:
		more.set_selectable(c, false)
	more.set_meta("more_nodes", nodes)
	more.set_meta("more_ab", ab)
	return more

## Alta incremental con el MISMO límite por tandas que la reconstrucción: con
## miles de figuras añadidas una a una (dibujar, pegar, scripts) cada fila
## costaba ~10 KB y ~1 ms aunque no se viera. Pasado el límite, la figura va
## a «Mostrar N más…».
func _anadir_fila_paginada(parent_item: TreeItem, nodo: Node2D, ab: Node2D) -> void:
	var n := parent_item.get_child_count()
	var last := parent_item.get_child(n - 1) if n > 0 else null
	if last != null and str(last.get_metadata(0)) == "more":
		var lst: Array = last.get_meta("more_nodes", [])
		# conjunto aparte: con decenas de miles, Array.has() sería O(n²)
		var seen: Dictionary = last.get_meta("more_set") if last.has_meta("more_set") else {}
		if seen.is_empty():
			for x in lst:
				seen[x] = true
			last.set_meta("more_set", seen)
		if not seen.has(nodo):
			seen[nodo] = true
			lst.append(nodo)   # mismo Array que guarda la meta (por referencia)
			last.set_text(0, tr("Mostrar %d capas más…") % lst.size())
		return
	if n >= LAYER_PAGE:
		_crear_fila_mas(parent_item, [nodo], ab)
		return
	_construir_nodo_recursivo(parent_item, nodo, ab)

## Al abrir un grupo perezoso se crean sus filas.
func _on_item_collapsed(item: TreeItem) -> void:
	if item == null or item.collapsed or not _es_perezoso(item):
		return
	var ph := item.get_first_child()
	item.remove_child(ph)
	ph.free()
	var nodo = item.get_metadata(1)
	if not is_instance_valid(nodo):
		return
	var hijos: Array = []
	for hijo in (nodo as Node).get_children():
		if hijo is Node2D and _es_capa(hijo):
			hijos.append(hijo)
	_construir_hijos_paginados(item, hijos, item.get_meta("lazy_ab") if item.has_meta("lazy_ab") else null)

## «Mostrar N más…»: la siguiente tanda en su sitio.
func _mostrar_mas(more: TreeItem) -> void:
	var parent := more.get_parent()
	var nodes: Array = more.get_meta("more_nodes", [])
	var ab = more.get_meta("more_ab") if more.has_meta("more_ab") else null
	parent.remove_child(more)
	more.free()
	# Solo las que siguen en ese contenedor (pudieron borrarse o moverse a
	# otro grupo mientras esperaban en la lista).
	var owner_node = parent.get_metadata(1)
	if parent == _sueltos_item:
		owner_node = artboard_container
	if owner_node is Node:
		nodes = nodes.filter(func(n) -> bool: return is_instance_valid(n) and n.get_parent() == owner_node and not _node_to_item_map.has(n))
	_construir_hijos_paginados(parent, nodes, ab)

## ¿Este Node2D es una CAPA de usuario (figura / grupo / artboard) y no un
## nodo interno de render de una herramienta?
## Nodos internos de render (sombra / 3D / contorno del texto…): ni ellos ni
## lo que cuelga de ellos son capas.
const INTERNAL_NAMES := ["Contorno_Stroke", "Render_Visual", "TextFxBack", "TextFxFront", "TextFxTop", "_MasterLayer"]

func _es_interno(n: Node) -> bool:
	var p := n
	while p != null and p != artboard_container:
		if p.has_meta(&"_vectopen_internal") or String(p.name) in INTERNAL_NAMES:
			return true
		p = p.get_parent()
	return false

func _es_capa(n: Node) -> bool:
	if n.has_meta(&"_vectopen_internal") or String(n.name) in INTERNAL_NAMES:
		return false
	# Las piezas de una TABLA (filas, líneas, celdas) se generan de sus datos:
	# en Capas la tabla es UN objeto.
	if n.get_parent() and n.get_parent().has_meta("table"):
		return false
	# El texto original (oculto) de un texto en trazado: en Capas es UNO.
	if _es_original_oculto(n):
		return false
	if n is VectorShape or n is Line2D or n is Polygon2D or n is Sprite2D or n is Path2D:
		return true
	if n.has_meta("shape_type"):
		return true
	if _es_artboard(n):
		return true
	# Node2D "pelado" con hijos → grupo. Sin hijos → probablemente auxiliar.
	return n.get_child_count() > 0

const _ObjBrush = preload("res://script_gdscript/shapes/object_brush.gd")
const _SUF_TRAZADO := " (en trazado)"

func _es_original_oculto(n: Node) -> bool:
	if n.name == _ObjBrush.OWN and _ObjBrush.is_linked(n.get_parent()):
		return true   # el texto propio de una copia
	return n is Node2D and not (n as Node2D).visible and n.has_meta(_ObjBrush.LINE_META) and _ObjBrush.line_of_source(n) != null

func _nombre_visible_nodo(nodo: Node) -> String:
	if not is_instance_valid(nodo):
		return ""
	var n := nodo.name
	if nodo is BulkTile:   # lote: un bloque de figuras sencillas
		return tr("Lote · %d figuras") % (nodo as BulkTile).count
	if n.begins_with("@Line2D") or n == "Line2D":
		return "Dibujo"
	if _ObjBrush.is_linked(nodo):
		return String(n).replace(_SUF_TRAZADO, "")
	return n

func _obtener_rect_global(node: Node2D) -> Rect2:
	if not is_instance_valid(node):
		return Rect2()
	if node is Line2D:
		if node.points.is_empty():
			return Rect2(node.global_position - Vector2(1, 1), Vector2(2, 2))
		var pts: PackedVector2Array = node.get_global_transform() * node.points
		var min_p := pts[0]
		var max_p := pts[0]
		for gp in pts:
			min_p.x = minf(min_p.x, gp.x)
			min_p.y = minf(min_p.y, gp.y)
			max_p.x = maxf(max_p.x, gp.x)
			max_p.y = maxf(max_p.y, gp.y)
		var stroke_pad := maxf(node.width * 0.5, 1.0)
		min_p -= Vector2(stroke_pad, stroke_pad)
		max_p += Vector2(stroke_pad, stroke_pad)
		var sz := max_p - min_p
		sz.x = maxf(sz.x, 2.0)
		sz.y = maxf(sz.y, 2.0)
		return Rect2(min_p, sz)
	if node is Path2D and node.curve:
		if node.curve.point_count == 0:
			return Rect2(node.global_position - Vector2(1, 1), Vector2(2, 2))
		var p0 := node.to_global(node.curve.get_point_position(0))
		var min_p := p0
		var max_p := p0
		for i in range(node.curve.point_count):
			var gp := node.to_global(node.curve.get_point_position(i))
			min_p.x = minf(min_p.x, gp.x)
			min_p.y = minf(min_p.y, gp.y)
			max_p.x = maxf(max_p.x, gp.x)
			max_p.y = maxf(max_p.y, gp.y)
		var sz := max_p - min_p
		sz.x = maxf(sz.x, 2.0)
		sz.y = maxf(sz.y, 2.0)
		return Rect2(min_p - Vector2(1, 1), sz + Vector2(2, 2))
	if node is Polygon2D:
		if node.polygon.is_empty():
			return Rect2(node.global_position - Vector2(1, 1), Vector2(2, 2))
		var p0 := node.to_global(node.polygon[0])
		var min_p := p0
		var max_p := p0
		for pt in node.polygon:
			var gp := node.to_global(pt)
			min_p.x = minf(min_p.x, gp.x)
			min_p.y = minf(min_p.y, gp.y)
			max_p.x = maxf(max_p.x, gp.x)
			max_p.y = maxf(max_p.y, gp.y)
		var sz := max_p - min_p
		sz.x = maxf(sz.x, 2.0)
		sz.y = maxf(sz.y, 2.0)
		return Rect2(min_p - Vector2(1, 1), sz + Vector2(2, 2))
	if node is VectorShape and node.get_doc_extent() == null and "vertices" in node and not (node.vertices as PackedVector2Array).is_empty():
		# Polígono regular paramétrico: sin extent de documento, se mide por sus vértices.
		var vr := Rect2(node.to_global(node.vertices[0]), Vector2.ZERO)
		for v in node.vertices:
			vr = vr.expand(node.to_global(v))
		return vr.grow(1.0)
	if node is VectorShape and node.get_doc_extent() != null:
		var ext_v2: Vector2 = node.get_doc_extent().to_v2()
		var p_min := node.global_position - ext_v2 * 0.5
		var sz := Vector2(maxf(ext_v2.x, 2.0), maxf(ext_v2.y, 2.0))
		return Rect2(p_min, sz)
	if node.has_meta("width") and node.has_meta("height"):
		var w: float = maxf(float(node.get_meta("width")), 2.0)
		var h: float = maxf(float(node.get_meta("height")), 2.0)
		return Rect2(node.global_position, Vector2(w, h))
	if node is Sprite2D and node.texture:
		var s: Vector2 = node.texture.get_size() * node.global_scale
		var p: Vector2 = node.global_position if not node.centered else (node.global_position - s * 0.5)
		return Rect2(p, Vector2(maxf(s.x, 2.0), maxf(s.y, 2.0)))
	if node.get_child_count() > 0:
		var has_child_rect := false
		var union_rect := Rect2()
		for ch in node.get_children():
			if ch is Node2D and ch.name != "Contorno_Stroke" and ch.name != "Render_Visual":
				var cr := _obtener_rect_global(ch)
				if cr.size.x > 0.0 and cr.size.y > 0.0:
					if not has_child_rect:
						union_rect = cr
						has_child_rect = true
					else:
						union_rect = union_rect.merge(cr)
		if has_child_rect:
			return union_rect
	return Rect2(node.global_position - Vector2(1, 1), Vector2(2, 2))

## Comprueba si el nodo cae completamente fuera del rectángulo del artboard.
## Utiliza intersección de cajas envolventes (AABB) reales para evitar falsos positivos
## en líneas o trazos con origen en la esquina superior del artboard.
func _esta_fuera_del_artboard(real_node: Node2D, artboard_actual: Node2D) -> bool:
	if real_node == artboard_actual:
		return false
	if artboard_actual == null:
		return true   # figura SUELTA: fuera de todo artboard, por definición
	if not is_instance_valid(artboard_actual) or not ("artboard_size" in artboard_actual):
		return false
	var ab_rect := Rect2(artboard_actual.global_position, artboard_actual.artboard_size).grow(4.0)
	var node_rect := _obtener_rect_global(real_node)
	return not ab_rect.intersects(node_rect)

func _create_tree_item(parent_item: TreeItem, real_node: Node2D, artboard_actual: Node2D = null) -> TreeItem:
	# 1. Identificar el tipo de capa para el estilo visual
	var type : String = "shape"
	if _es_artboard(real_node):
		type = "artboard"
	elif real_node.has_meta("shape_type"):
		type = real_node.get_meta("shape_type") as String
	elif _tiene_hijos_capa(real_node) and not _tiene_forma_propia(real_node):
		# Solo un contenedor SIN forma propia es un grupo. Una figura con
		# figuras dentro sigue siendo esa figura (su icono, su color); antes
		# salía como carpeta azul.
		type = "group"

	# 2. Instanciar el TreeItem de forma segura
	if is_instance_valid(layer_tree) and layer_tree.columns < 3:
		layer_tree.columns = 3
	var item : TreeItem = layer_tree.create_item(parent_item)
	if not item:
		return null

	# COLUMNA 0 = todo lo visible (flecha · líneas · sangría · icono · nombre).
	# En un Tree multi-columna de Godot la sangría por nivel SOLO afecta a la
	# columna 0 → si el nombre va en otra columna, los hijos no se ven a la
	# derecha. COL 1 solo guarda la referencia al nodo. COL 2 = botones.
	item.set_cell_mode(0, TreeItem.CELL_MODE_STRING)
	item.set_cell_mode(1, TreeItem.CELL_MODE_STRING)
	item.set_cell_mode(2, TreeItem.CELL_MODE_STRING)

	var display_name := _nombre_visible_nodo(real_node)
	var compact := _layer_view == "compact"
	# Compacta (Pixelmator): sin texto; el nombre va en el tooltip.
	item.set_text(0, "" if compact else display_name)
	item.set_tooltip_text(0, display_name)
	item.set_editable(0, true)
	item.set_icon(0, _icono_de_capa(real_node, type))
	item.set_icon_max_width(0, 14)

	item.set_metadata(1, real_node)   # slot de metadatos del nodo
	item.set_metadata(0, type)        # slot de metadatos del tipo

	# TODAS las filas llevan los MISMOS 3 botones en el MISMO orden:
	#   1 ojo (visibilidad) · 2 candado (bloqueo) · 3 máscara (recorte)
	# Así las columnas quedan alineadas fila a fila. Activo = negro; inactivo =
	# gris casi blanco (igual que las líneas de jerarquía).
	var is_locked : bool = real_node.get_meta("locked", false)
	if is_instance_valid(layer_tree) and layer_tree.columns >= 3:
		item.add_button(2, _ICON_EYE if real_node.visible else _ICON_EYE_OFF, _BTN_VIS, false, "Visibilidad")
		item.add_button(2, _ICON_LOCK if is_locked else _ICON_LOCK_OPEN, _BTN_LOCK, false, "Bloquear")
		item.add_button(2, _CLIP_ICON_OFF, _BTN_CLIP, false, "Máscara de recorte (recortar a los hijos)")
		_tintar_boton_id(item, _BTN_VIS, real_node.visible)
		_tintar_boton_id(item, _BTN_LOCK, is_locked)   # cerrado(locked)=negro, abierto=gris
		_refrescar_boton_clip(item, real_node)

	# Aplicar paleta de color correspondiente (Gris, Azul para grupos, etc.)
	_aplicar_estilo_visibilidad(item, real_node.visible, type)

	# Miniatura (vista previa): la de caché ya, o se pide y llega luego.
	if _layer_view != "icons" and type != "artboard" and is_instance_valid(_thumbs):
		var cached: Texture2D = _thumbs.get_cached(real_node)
		if cached:
			_set_thumb_icon(item, cached, real_node.visible)
		else:
			item.set_icon_max_width(0, int(THUMB_PX[_layer_view]))
			_thumbs.request(real_node)

	# Aviso visual si la figura quedó fuera de los límites de su artboard
	# (arrastrada fuera, o creada con coordenadas fuera de rango).
	if type != "artboard" and _esta_fuera_del_artboard(real_node, artboard_actual):
		item.set_text(0, "⚠" if compact else display_name + "  ⚠ fuera del artboard")
		item.set_tooltip_text(0, "Esta figura está fuera de los límites del artboard")
		if real_node.visible:
			item.set_custom_color(0, Color(0.95, 0.65, 0.15))  # Naranja de aviso

	# Mapear nodo → TreeItem para actualizaciones incrementales
	_node_to_item_map[real_node] = item

	return item

func _tiene_forma_propia(n: Node) -> bool:
	return n is VectorShape or n is Line2D or n is Polygon2D or n is Sprite2D or n is Path2D

func _tiene_hijos_capa(nodo: Node) -> bool:
	for h in nodo.get_children():
		if h is Node2D and _es_capa(h):
			return true
	return false

func _tiene_hijos_dibujables(nodo: Node) -> bool:
	return _tiene_hijos_capa(nodo)

## Color de los botones de fila (ojo/candado/máscara). Los iconos son trazo
## negro y se tiñen: ACTIVO = negro (`PANEL_TEXT`); INACTIVO = gris casi blanco,
## el mismo que las líneas de jerarquía → casi no se ve, pero el hueco queda.
func _color_boton(positivo: bool) -> Color:
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	if not positivo:
		return tm.get_color(S.TEXT_DISABLED) if (tm and S) else Color(0.55, 0.55, 0.58)
	if tm == null or S == null:
		return Color(0.1, 0.1, 0.12)
	return tm.get_color(tm.Slot.PANEL_TEXT)

## Tiñe el botón identificado por `id` en la columna 2 (todos los botones viven ahí).
func _tintar_boton_id(item: TreeItem, id: int, positivo: bool) -> void:
	var idx := _indice_boton(item, 2, id)
	if idx >= 0:
		item.set_button_color(2, idx, _color_boton(positivo))

## Colorea el botón de clip según su estado (acento = activo, atenuado = inactivo).
func _refrescar_boton_clip(item: TreeItem, nodo: Node) -> void:
	var idx := _indice_boton(item, 2, _BTN_CLIP)
	if idx < 0:
		return
	# Activa = recorte directo (figura) O máscara stencil (grupo/texto).
	var activo: bool = int(nodo.clip_children) != 0 or _mascara_activa(nodo)
	# Icono DISTINTO según estado (no solo color): activa = recorte; inactiva =
	# marco vacío. Color: activo = negro, inactivo = gris casi blanco.
	item.set_button(2, idx, _CLIP_ICON if activo else _CLIP_ICON_OFF)
	item.set_button_color(2, idx, _color_boton(activo))

func _indice_boton(item: TreeItem, column: int, id: int) -> int:
	for i in item.get_button_count(column):
		if item.get_button_id(column, i) == id:
			return i
	return -1

## El usuario pulsó un botón de fila del árbol: ojo / candado / máscara.
func _on_tree_button_clicked(item: TreeItem, _column: int, id: int, mouse_button_index: int) -> void:
	var nodo = item.get_metadata(1)
	if not is_instance_valid(nodo):
		return
	# Botón de máscara con clic DERECHO: selector de tipo (relleno / trazo /
	# relleno y trazo).
	if mouse_button_index == MOUSE_BUTTON_RIGHT and id == _BTN_CLIP:
		if not _MaskMode.allowed(nodo).is_empty():
			_abrir_selector_mascara(item, nodo)
		return
	if mouse_button_index != MOUSE_BUTTON_LEFT:
		return

	match id:
		_BTN_VIS:
			_accion_undo("Visibilidad de capa",
				func(): _set_vis(item, nodo, not nodo.visible),
				func(): _set_vis(item, nodo, not nodo.visible))
			return
		_BTN_LOCK:
			var lk := not bool(nodo.get_meta("locked", false))
			_accion_undo("Bloqueo de capa",
				func(): _set_lock(item, nodo, lk),
				func(): _set_lock(item, nodo, not lk))
			return
		_BTN_CLIP:
			if not ("clip_children" in nodo):
				return
			if _es_contenedor_sin_cuerpo(nodo):
				# Grupo o texto: la máscara es STENCIL — la figura de arriba (o
				# las letras del texto) recortan al resto del contenido.
				if _mascara_activa(nodo):
					_desactivar_mascara(item, nodo)
				else:
					_activar_mascara(item, nodo)
				return
			# Figura, trazado o pincel: clic izquierdo = activar / desactivar
			# (con el último tipo usado); el tipo se elige con clic derecho.
			if not _MaskMode.allowed(nodo).is_empty():
				_aplicar_modo_mascara(item, nodo, "" if _MaskMode.mode_of(nodo) != "" else _MaskMode.default_mode(nodo))
				return
			# Figura con geometría propia: recorte directo (recorta a su forma).
			var antes: int = int(nodo.clip_children)
			var despues: int = 0 if antes != 0 else _modo_clip(nodo)
			_accion_undo("Máscara de recorte",
				func(): _set_clip(item, nodo, despues),
				func(): _set_clip(item, nodo, antes))
			return

func _set_vis(item: TreeItem, nodo: Node, v: bool) -> void:
	if not is_instance_valid(nodo): return
	nodo.visible = v
	if is_instance_valid(item):
		var idx := _indice_boton(item, 2, _BTN_VIS)
		if idx >= 0:
			item.set_button(2, idx, _ICON_EYE if v else _ICON_EYE_OFF)
		_tintar_boton_id(item, _BTN_VIS, v)
		_aplicar_estilo_visibilidad(item, v, str(item.get_metadata(0)))
	_repintar_canvas()

func _set_lock(item: TreeItem, nodo: Node, locked: bool) -> void:
	if not is_instance_valid(nodo): return
	nodo.set_meta("locked", locked)
	if is_instance_valid(item):
		var idx := _indice_boton(item, 2, _BTN_LOCK)
		if idx >= 0:
			item.set_button(2, idx, _ICON_LOCK if locked else _ICON_LOCK_OPEN)
		_tintar_boton_id(item, _BTN_LOCK, locked)   # cerrado=negro, abierto=gris

## Modo de recorte de una figura: con relleno se ve (recorta Y se dibuja);
## sin relleno (p. ej. un trazado abierto) solo recorta, como en Illustrator:
## si no, el área implícita se pintaría de blanco.
func _modo_clip(nodo: Node) -> int:
	if "fill_color" in nodo and (nodo.fill_color as Color).a <= 0.0:
		return CanvasItem.CLIP_CHILDREN_ONLY
	return _CLIP_ON

func _set_clip(item: TreeItem, nodo: Node, modo: int) -> void:
	if not is_instance_valid(nodo) or not ("clip_children" in nodo): return
	nodo.clip_children = modo
	if nodo is CanvasItem:
		(nodo as CanvasItem).queue_redraw()   # el área de máscara depende del modo
	nodo.set_meta("clip_mask", modo != 0)
	if is_instance_valid(item):
		_refrescar_boton_clip(item, nodo)
	_repintar_canvas()

# ── MÁSCARA STENCIL para GRUPOS y TEXTO ──────────────────────────────────────
# `clip_children` de Godot recorta a la FORMA que dibuja el nodo. Un grupo
# (Node2D pelado) o un texto (Node2D + Label hijo) no dibujan → el recorte
# quedaría vacío. Solución estilo Illustrator: la figura de ARRIBA del grupo
# (o el Label del texto) es la MÁSCARA; el resto del contenido se mueve DENTRO
# de ella y se le pone `clip_children` → recorta al contenido a esa forma.

## ¿`n` es un contenedor SIN geometría propia (grupo pelado o texto)?
func _es_contenedor_sin_cuerpo(n: Node) -> bool:
	if n is VectorShape or n is Line2D or n is Polygon2D or n is Path2D or n is Sprite2D or n.has_method("get_evaluated_geometry"):
		return false
	return n is Node2D


func _mascara_activa(c: Node) -> bool:
	return is_instance_valid(c) and c.has_meta("clip_mask") and bool(c.get_meta("clip_mask"))

func _es_texto(c: Node) -> bool:
	return c.has_meta("shape_type") and String(c.get_meta("shape_type")).begins_with("text_")

func _sync_mascara_texto(c: Node) -> void:
	var dl := c.get_node_or_null("DisplayLabel") if _es_texto(c) else null
	if dl and dl.has_method("sync_text_mask"):
		dl.sync_text_mask()

## Nodo que hará de máscara: para texto = el propio texto; para grupo = el
## último hijo-figura (Z más alto, "el de arriba").
func _nodo_mascara_de(c: Node) -> CanvasItem:
	# TEXTO: recorta el propio texto con sus letras (las dibuja su etiqueta en
	# el contenedor) y el contenido sigue siendo hijo suyo: se ve en Capas y se
	# puede mover. Antes el contenido iba dentro de la etiqueta (invisible).
	if _es_texto(c):
		return c as CanvasItem
	var ultimo: CanvasItem = null
	for h in c.get_children():
		if h is Node2D and _es_capa(h):
			ultimo = h
	return ultimo

func _activar_mascara(item: TreeItem, c: Node) -> void:
	var m := _nodo_mascara_de(c)
	if not is_instance_valid(m):
		return
	# Contenido a recortar = hijos-capa del contenedor que NO son la máscara.
	var contenido: Array = []
	for h in c.get_children():
		if h is Node2D and _es_capa(h) and h != m:
			contenido.append({"n": h, "i": h.get_index()})
	if contenido.is_empty():
		return   # nada que recortar

	var do_fn := func() -> void:
		for e in contenido:
			var n = e["n"]
			if is_instance_valid(n) and n.get_parent() != m:
				n.reparent(m, true)
		m.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		c.set_meta("clip_mask", true)
		c.set_meta("clip_mask_target", String(m.name))
		_sync_mascara_texto(c)
		if is_instance_valid(item):
			_refrescar_boton_clip(item, c)
		_marcar_arbol_sucio()
		_repintar_canvas()
	var undo_fn := func() -> void:
		m.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
		_sync_mascara_texto(c)
		var e2 := contenido.duplicate()
		e2.sort_custom(func(a, b): return a["i"] < b["i"])
		for e in e2:
			var n = e["n"]
			if is_instance_valid(n) and n.get_parent() != c:
				n.reparent(c, true)
				c.move_child(n, mini(int(e["i"]), c.get_child_count() - 1))
		c.remove_meta("clip_mask")
		c.remove_meta("clip_mask_target")
		if is_instance_valid(item):
			_refrescar_boton_clip(item, c)
		_marcar_arbol_sucio()
		_repintar_canvas()
	_accion_undo("Máscara de recorte", do_fn, undo_fn)

func _desactivar_mascara(item: TreeItem, c: Node) -> void:
	var objetivo := String(c.get_meta("clip_mask_target", ""))
	var m := c.get_node_or_null(NodePath(objetivo)) as CanvasItem
	if _es_texto(c) and int((c as CanvasItem).clip_children) != 0:
		m = c as CanvasItem
	if not is_instance_valid(m):
		# fallback: cualquier hijo con clip_children activo
		for h in c.get_children():
			if h is CanvasItem and int(h.clip_children) != 0:
				m = h
				break
	if not is_instance_valid(m):
		c.remove_meta("clip_mask")
		return
	var contenido: Array = []
	for h in m.get_children():
		if h is Node2D and _es_capa(h):
			contenido.append({"n": h, "i": h.get_index()})

	var do_fn := func() -> void:
		m.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
		_sync_mascara_texto(c)
		for e in contenido:
			var n = e["n"]
			if is_instance_valid(n) and n.get_parent() != c:
				n.reparent(c, true)
		c.remove_meta("clip_mask")
		c.remove_meta("clip_mask_target")
		if is_instance_valid(item):
			_refrescar_boton_clip(item, c)
		_marcar_arbol_sucio()
		_repintar_canvas()
	var undo_fn := func() -> void:
		for e in contenido:
			var n = e["n"]
			if is_instance_valid(n) and n.get_parent() != m:
				n.reparent(m, true)
		m.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		c.set_meta("clip_mask", true)
		c.set_meta("clip_mask_target", String(m.name))
		_sync_mascara_texto(c)
		if is_instance_valid(item):
			_refrescar_boton_clip(item, c)
		_marcar_arbol_sucio()
		_repintar_canvas()
	_accion_undo("Quitar máscara de recorte", do_fn, undo_fn)

func _accion_undo(nombre: String, do_fn: Callable, undo_fn: Callable) -> void:
	var h := _hm()
	if h and h.has_method("register_action"):
		h.register_action(nombre)
		h.add_do(do_fn)
		h.add_undo(undo_fn)
		h.commit()
	do_fn.call()


# =============================================================================
# MENÚ CONTEXTUAL (clic derecho) — Fase 2/3 del panel profesional
# =============================================================================
enum _Ctx {
	SEL, SEL_HIJOS, SEL_DESC, SEL_RAMA, SEL_SIMILARES,
	RENOMBRAR, DUPLICAR, ELIMINAR,
	VISIBILIDAD, BLOQUEO,
	AGRUPAR, DESAGRUPAR,
	AL_FRENTE, ADELANTE, ATRAS, AL_FONDO,
	AL_IZQ, AL_CENTRO_H, AL_DER, AL_ARRIBA, AL_MEDIO, AL_ABAJO,
	DIST_H, DIST_V,
}
var _ctx_menu: PopupMenu = null
var _ctx_align: PopupMenu = null
var _ctx_item: TreeItem = null

func _crear_menu_contextual() -> void:
	_ctx_menu = PopupMenu.new()
	_ctx_menu.name = "LayerContextMenu"
	add_child(_ctx_menu)
	_ctx_menu.id_pressed.connect(_on_ctx_menu_id)

	_ctx_align = PopupMenu.new()
	_ctx_align.name = "AlignSubmenu"
	_ctx_align.add_item("Izquierda", _Ctx.AL_IZQ)
	_ctx_align.add_item("Centro horizontal", _Ctx.AL_CENTRO_H)
	_ctx_align.add_item("Derecha", _Ctx.AL_DER)
	_ctx_align.add_separator()
	_ctx_align.add_item("Arriba", _Ctx.AL_ARRIBA)
	_ctx_align.add_item("Medio vertical", _Ctx.AL_MEDIO)
	_ctx_align.add_item("Abajo", _Ctx.AL_ABAJO)
	_ctx_align.add_separator()
	_ctx_align.add_item("Distribuir horizontal", _Ctx.DIST_H)
	_ctx_align.add_item("Distribuir vertical", _Ctx.DIST_V)
	_ctx_align.id_pressed.connect(_on_ctx_menu_id)
	_ctx_menu.add_child(_ctx_align)

## Objeto que haría de máscara al hacer clic derecho en `nodo`: él mismo si
## tiene capas dentro, o su padre si `nodo` está dentro de una figura.
func _objetivo_mascara(nodo: Node) -> Node:
	if not is_instance_valid(nodo):
		return null
	for cand in [nodo, nodo.get_parent()]:
		if cand == null or _MaskMode.allowed(cand).is_empty():
			continue
		for h in cand.get_children():
			if h is Node2D and _es_capa(h):
				return cand
	return null

## Selector rápido de máscara sobre `nodo` (en la posición del ratón).
var _selector_frame := -1

func _abrir_selector_mascara(item: TreeItem, nodo: Node, more: Callable = Callable()) -> void:
	# el clic derecho del botón también llega como clic derecho de la fila:
	# un solo selector y sin el menú de la capa encima
	if _selector_frame == Engine.get_process_frames() and get_tree().root.get_node_or_null("MaskPicker"):
		return
	_selector_frame = Engine.get_process_frames()
	if is_instance_valid(_ctx_menu) and _ctx_menu.visible:
		_ctx_menu.hide()
	# justo debajo de la fila (bajo el botón de máscara), dentro del panel
	var at := get_tree().root.get_mouse_position() + Vector2(8, 8)
	if is_instance_valid(item) and is_instance_valid(layer_tree):
		var r: Rect2 = layer_tree.get_item_area_rect(item)
		var g: Vector2 = layer_tree.get_global_rect().position
		at = Vector2(g.x + 6.0, g.y + r.end.y + 4.0 - layer_tree.get_scroll().y)
	load("res://script_gdscript/ui/mask_picker.gd").open(self, nodo, at,
		func(mode: String) -> void: _aplicar_modo_mascara(item, nodo, mode), more)

func _aplicar_modo_mascara(item: TreeItem, nodo: Node, mode: String) -> void:
	if not is_instance_valid(nodo):
		return
	var antes: String = _MaskMode.mode_of(nodo)
	if antes == mode:
		return
	var nombre: String = {"fill": "Máscara de relleno", "stroke": "Máscara de trazo", "both": "Máscara de relleno y trazo"}.get(mode, "Quitar máscara de recorte")
	var aplicar := func(m: String) -> void:
		_MaskMode.apply(nodo, m)
		if is_instance_valid(item) and item.get_metadata(1) == nodo:
			_refrescar_boton_clip(item, nodo)
		_repintar_canvas()
	_accion_undo(nombre, func() -> void: aplicar.call(mode), func() -> void: aplicar.call(antes))

func _mostrar_menu_contextual(item: TreeItem, pos: Vector2) -> void:
	if not is_instance_valid(item) or not is_instance_valid(_ctx_menu):
		return
	# Elemento dentro de una figura (o figura con hijos): primero el selector
	# rápido de máscara; «Más opciones…» abre el menú de siempre.
	var obj := _objetivo_mascara(item.get_metadata(1))
	if obj:
		var it_obj := item
		if obj != item.get_metadata(1) and item.get_parent() and item.get_parent().get_metadata(1) == obj:
			it_obj = item.get_parent()
		_abrir_selector_mascara(it_obj, obj, func() -> void: _mostrar_menu_normal(item, pos))
		return
	_mostrar_menu_normal(item, pos)

func _mostrar_menu_normal(item: TreeItem, pos: Vector2) -> void:
	if not is_instance_valid(item) or not is_instance_valid(_ctx_menu):
		return
	if _selector_frame == Engine.get_process_frames():
		return   # este clic derecho ya abrió el selector de máscara
	_ctx_item = item
	var nodo = item.get_metadata(1)
	var tipo := str(item.get_metadata(0))
	# Contenedor = grupo, artboard o una figura con figuras dentro.
	var es_contenedor := tipo == "group" or tipo == "artboard" or item.get_child_count() > 0
	# Asegurar que la fila del clic derecho forma parte de la selección viva
	# (si ya había varias filas seleccionadas, se respetan).
	var sm_ctx := get_node_or_null("/root/SelectionManager")
	if not item.is_selected(0):
		layer_tree.deselect_all()
		item.select(0)
	if sm_ctx and is_instance_valid(nodo) and not sm_ctx.is_selected(nodo):
		_empujar_seleccion_del_arbol()

	_ctx_menu.clear()
	_ctx_menu.add_item("Seleccionar", _Ctx.SEL)
	if es_contenedor:
		_ctx_menu.add_item("Seleccionar hijos", _Ctx.SEL_HIJOS)
		_ctx_menu.add_item("Seleccionar descendientes", _Ctx.SEL_DESC)
		_ctx_menu.add_item("Seleccionar rama", _Ctx.SEL_RAMA)
	else:
		_ctx_menu.add_item("Seleccionar similares", _Ctx.SEL_SIMILARES)
	_ctx_menu.add_separator()
	_ctx_menu.add_item("Renombrar", _Ctx.RENOMBRAR)
	_ctx_menu.add_item("Duplicar", _Ctx.DUPLICAR)
	_ctx_menu.add_item("Eliminar", _Ctx.ELIMINAR)
	_ctx_menu.add_separator()
	var visible_ahora := is_instance_valid(nodo) and bool(nodo.visible)
	_ctx_menu.add_item("Ocultar" if visible_ahora else "Mostrar", _Ctx.VISIBILIDAD)
	var bloqueado := is_instance_valid(nodo) and bool(nodo.get_meta("locked", false))
	_ctx_menu.add_item("Desbloquear" if bloqueado else "Bloquear", _Ctx.BLOQUEO)
	_ctx_menu.add_separator()
	_ctx_menu.add_item("Agrupar selección", _Ctx.AGRUPAR)
	if es_contenedor:
		_ctx_menu.add_item("Desagrupar", _Ctx.DESAGRUPAR)
	_ctx_menu.add_separator()
	_ctx_menu.add_item("Traer al frente", _Ctx.AL_FRENTE)
	_ctx_menu.add_item("Traer adelante", _Ctx.ADELANTE)
	_ctx_menu.add_item("Enviar atrás", _Ctx.ATRAS)
	_ctx_menu.add_item("Enviar al fondo", _Ctx.AL_FONDO)
	# Alinear / distribuir: solo con 2+ figuras seleccionadas.
	var sm0 := get_node_or_null("/root/SelectionManager")
	if sm0 and sm0.count() >= 2:
		_ctx_menu.add_separator()
		_ctx_menu.add_submenu_item("Alinear / distribuir", "AlignSubmenu")

	_tema_menu(_ctx_menu)
	_tema_menu(_ctx_align)
	_ctx_menu.reset_size()
	# Ajustar para que no se salga de la pantalla (Godot no siempre lo hace solo
	# con una posición forzada).
	var scr := DisplayServer.window_get_size()
	var msz := _ctx_menu.get_contents_minimum_size()
	var p := Vector2(pos)
	p.x = clampf(p.x, 4.0, float(scr.x) - msz.x - 4.0)
	p.y = clampf(p.y, 4.0, float(scr.y) - msz.y - 4.0)
	_ctx_menu.position = Vector2i(p)
	_ctx_menu.popup()

## Aplica los tokens del tema (claro por defecto) al PopupMenu — no hereda el
## theme del root de forma fiable para todos sus slots.
func _tema_menu(m: PopupMenu) -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm == null or m == null:
		return
	var S = tm.Slot
	var bg: Color = tm.get_color(S.PANEL_BG)
	var txt: Color = tm.get_color(S.PANEL_TEXT)
	var hov: Color = tm.get_color(S.BUTTON_HOVER)
	var brd: Color = tm.get_color(S.BORDER)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(1)
	sb.border_color = brd
	sb.set_content_margin_all(6)
	m.add_theme_stylebox_override("panel", sb)
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = hov
	hsb.set_corner_radius_all(5)
	m.add_theme_stylebox_override("hover", hsb)
	m.add_theme_color_override("font_color", txt)
	m.add_theme_color_override("font_hover_color", txt)
	m.add_theme_color_override("font_separator_color", tm.get_color(S.TEXT_DISABLED))

func _on_ctx_menu_id(id: int) -> void:
	var sm := get_node_or_null("/root/SelectionManager")
	var nodo = _ctx_item.get_metadata(1) if is_instance_valid(_ctx_item) else null
	match id:
		_Ctx.SEL:
			if sm and is_instance_valid(nodo):
				sm.select(nodo)
		_Ctx.SEL_HIJOS:
			if sm and is_instance_valid(nodo):
				sm.select_children(nodo)
		_Ctx.SEL_DESC:
			if sm and is_instance_valid(nodo):
				sm.select_descendants(nodo)
		_Ctx.SEL_RAMA:
			if sm and is_instance_valid(nodo):
				sm.select_branch(nodo)
		_Ctx.SEL_SIMILARES:
			_seleccionar_similares(nodo)
		_Ctx.RENOMBRAR:
			if is_instance_valid(_ctx_item):
				# Compacta: al renombrar se muestra el nombre actual para editarlo.
				var ed := layer_tree.get_selected()
				if ed and _layer_view == "compact" and is_instance_valid(ed.get_metadata(1)):
					ed.set_text(0, String((ed.get_metadata(1) as Node).name))
				layer_tree.edit_selected(true)
		_Ctx.DUPLICAR:
			_duplicar_seleccion()
		_Ctx.ELIMINAR:
			_eliminar_seleccion()
		_Ctx.VISIBILIDAD:
			if is_instance_valid(_ctx_item) and is_instance_valid(nodo):
				_accion_undo("Visibilidad de capa",
					func(): _set_vis(_ctx_item, nodo, not nodo.visible),
					func(): _set_vis(_ctx_item, nodo, not nodo.visible))
		_Ctx.BLOQUEO:
			if is_instance_valid(_ctx_item) and is_instance_valid(nodo):
				var lk := not bool(nodo.get_meta("locked", false))
				_accion_undo("Bloqueo de capa",
					func(): _set_lock(_ctx_item, nodo, lk),
					func(): _set_lock(_ctx_item, nodo, not lk))
		_Ctx.AGRUPAR:
			_agrupar_seleccion()
		_Ctx.DESAGRUPAR:
			if is_instance_valid(nodo):
				_desagrupar(nodo)
		_Ctx.AL_FRENTE, _Ctx.ADELANTE, _Ctx.ATRAS, _Ctx.AL_FONDO:
			_cambiar_orden_z(id)
		_Ctx.AL_IZQ:      _alinear("left")
		_Ctx.AL_CENTRO_H: _alinear("center_h")
		_Ctx.AL_DER:      _alinear("right")
		_Ctx.AL_ARRIBA:   _alinear("top")
		_Ctx.AL_MEDIO:    _alinear("middle")
		_Ctx.AL_ABAJO:    _alinear("bottom")
		_Ctx.DIST_H:      _distribuir("h")
		_Ctx.DIST_V:      _distribuir("v")

## "Seleccionar similares": todas las figuras del mismo tipo dentro del mismo
## artboard (o entre las sueltas) que `ref`.
func _seleccionar_similares(ref: Node) -> void:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm == null or not is_instance_valid(ref):
		return
	var scr_ref: Variant = ref.get_script()
	var ambito: Node = _encontrar_artboard_ancestro(ref)
	if ambito == null:
		ambito = artboard_container
	var iguales: Array = []
	_recolectar_similares(ambito, ref, scr_ref, iguales)
	if not iguales.is_empty():
		sm.select_many(iguales)

func _recolectar_similares(raiz: Node, ref: Node, scr_ref: Variant, out: Array) -> void:
	for c in raiz.get_children():
		if c is Node2D and _es_capa(c) and not _es_artboard(c):
			var mismo: bool = (c.get_class() == ref.get_class()) and (c.get_script() == scr_ref)
			if mismo and c.has_meta("shape_type") and ref.has_meta("shape_type"):
				mismo = str(c.get_meta("shape_type")) == str(ref.get_meta("shape_type"))
			if mismo:
				out.append(c)
		if c is Node2D:
			_recolectar_similares(c, ref, scr_ref, out)

func _alinear(modo: String) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("align"):
		ic.align(modo)

func _distribuir(eje: String) -> void:
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("distribute"):
		ic.distribute(eje)

## Reenvía una acción a MoveTool (que ya la implementa con undo real).
func _accion_sobre_seleccion(metodo: String) -> void:
	var mt := _move_tool()
	if mt and mt.has_method(metodo):
		mt.call(metodo)

## Duplica la selección en su mismo padre, con un pequeño desplazamiento y
## nombre único. Un Undo. Independiente de la herramienta activa.
func _duplicar_seleccion() -> void:
	var nodos := _seleccion_nodos()
	if nodos.is_empty():
		return
	var clones: Array = []
	var padres: Array = []
	for n in nodos:
		var p: Node = n.get_parent()
		if not is_instance_valid(p):
			continue
		var c: Node = n.duplicate()
		c.name = NameUtils.unique_child_name(p, _nombre_base(String(n.name)))
		if c is Node2D:
			(c as Node2D).position += Vector2(16, 16)
		clones.append(c)
		padres.append(p)
	if clones.is_empty():
		return
	var do_fn := func() -> void:
		for i in clones.size():
			if is_instance_valid(clones[i]) and clones[i].get_parent() == null:
				padres[i].add_child(clones[i])
		var sm := get_node_or_null("/root/SelectionManager")
		if sm:
			sm.set_selection(clones)
		_marcar_arbol_sucio()
	var undo_fn := func() -> void:
		for c in clones:
			if is_instance_valid(c) and c.get_parent():
				c.get_parent().remove_child(c)
		_marcar_arbol_sucio()
	_accion_undo("Duplicar capas", do_fn, undo_fn)

## Elimina la selección del árbol (sin liberar, para poder deshacer). Un Undo.
func _eliminar_seleccion() -> void:
	var nodos := _ObjBrush.with_sources(_seleccion_nodos())
	if nodos.is_empty():
		return
	var estados: Array = []
	for n in nodos:
		var p: Node = n.get_parent()
		if is_instance_valid(p):
			estados.append({"n": n, "p": p, "i": n.get_index()})
	if estados.is_empty():
		return
	var do_fn := func() -> void:
		for e in estados:
			if is_instance_valid(e["n"]) and e["n"].get_parent():
				e["n"].get_parent().remove_child(e["n"])
		var sm := get_node_or_null("/root/SelectionManager")
		if sm:
			sm.clear()
		_marcar_arbol_sucio()
	var undo_fn := func() -> void:
		var e2 := estados.duplicate()
		e2.sort_custom(func(a, b): return a["i"] < b["i"])
		for e in e2:
			if is_instance_valid(e["n"]) and is_instance_valid(e["p"]) and e["n"].get_parent() == null:
				e["p"].add_child(e["n"])
				e["p"].move_child(e["n"], mini(e["i"], e["p"].get_child_count() - 1))
		_marcar_arbol_sucio()
	_accion_undo("Eliminar capas", do_fn, undo_fn)

func _nombre_base(nombre: String) -> String:
	var re := RegEx.new()
	re.compile("^(.*?)[ _]\\d+$")
	var m := re.search(nombre)
	return m.get_string(1) if m else nombre

func _move_tool() -> Node:
	var st := get_tree()
	if st == null:
		return null
	var cv: Node = st.get_first_node_in_group("_vectopen_canvas")
	if cv and cv.has_method("get_current_tool"):
		var t = cv.get_current_tool()
		if t and t.has_method("get_class_name") and t.get_class_name() == "MoveTool":
			return t
	return null

# ── Agrupar / desagrupar / orden Z (con undo real) ──────────────────────────

func _seleccion_nodos() -> Array:
	var out: Array = []
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		for n in sm.get_selected():
			if is_instance_valid(n) and n is Node2D:
				out.append(n)
	# Fallback: la selección VIVA del árbol (por si el envío diferido a
	# SelectionManager aún no corrió cuando se pulsa Ctrl+G justo tras el clic).
	if out.is_empty() and is_instance_valid(layer_tree):
		var it: TreeItem = layer_tree.get_next_selected(null)
		while it != null:
			var m = it.get_metadata(1)
			if is_instance_valid(m) and m is Node2D:
				out.append(m)
			it = layer_tree.get_next_selected(it)
	return out

## Mete las figuras seleccionadas en un grupo nuevo, conservando su transform
## global. El grupo se crea en el padre de la primera figura, en su índice.
func _agrupar_seleccion() -> void:
	var nodos := _seleccion_nodos()
	if nodos.size() < 1:
		return
	# Ordenar por índice de árbol para conservar el orden Z relativo.
	nodos.sort_custom(func(a, b): return a.get_index() < b.get_index())
	var padre: Node = nodos[0].get_parent()
	if not is_instance_valid(padre):
		return
	var idx_destino: int = nodos[0].get_index()
	var grupo := Node2D.new()
	grupo.name = NameUtils.unique_child_name(padre, "Grupo")
	grupo.set_meta("shape_type", "group")

	var estados: Array = []
	for n in nodos:
		estados.append({"n": n, "p": n.get_parent(), "i": n.get_index(),
			"gt": (n as Node2D).global_transform})

	# El grupo se coloca sobre la primera figura (dentro del artboard → sin el
	# aviso "fuera del artboard"). Los hijos conservan su transform global.
	var pos_grupo: Vector2 = (nodos[0] as Node2D).global_position
	var do_fn := func() -> void:
		if grupo.get_parent() == null:
			padre.add_child(grupo)
		padre.move_child(grupo, mini(idx_destino, padre.get_child_count() - 1))
		grupo.global_position = pos_grupo
		for n in nodos:
			if is_instance_valid(n):
				n.reparent(grupo, true)
		_seleccionar_solo(grupo)
		_marcar_arbol_sucio()
	var undo_fn := func() -> void:
		for e in estados:
			var n = e["n"]
			if is_instance_valid(n) and is_instance_valid(e["p"]):
				n.reparent(e["p"], true)
				e["p"].move_child(n, mini(e["i"], e["p"].get_child_count() - 1))
				(n as Node2D).global_transform = e["gt"]
		if is_instance_valid(grupo) and grupo.get_parent():
			grupo.get_parent().remove_child(grupo)
		_marcar_arbol_sucio()
	_accion_undo("Agrupar", do_fn, undo_fn)

## Saca los hijos del grupo a su padre y elimina el grupo.
func _desagrupar(grupo: Node) -> void:
	if not is_instance_valid(grupo):
		return
	var padre: Node = grupo.get_parent()
	if not is_instance_valid(padre):
		return
	# Si el grupo tiene una máscara stencil activa, quitarla antes de desagrupar
	# (si no, el contenido quedaría anidado bajo la figura-máscara).
	if _mascara_activa(grupo):
		var it := _node_to_item_map.get(grupo) as TreeItem
		_desactivar_mascara(it, grupo)
	var g_idx: int = grupo.get_index()
	var hijos: Array = []
	for h in grupo.get_children():
		if h is Node2D and _es_capa(h):
			hijos.append({"n": h, "gt": (h as Node2D).global_transform})

	var do_fn := func() -> void:
		var ins := g_idx
		for e in hijos:
			var n = e["n"]
			if is_instance_valid(n):
				n.reparent(padre, true)
				padre.move_child(n, mini(ins, padre.get_child_count() - 1))
				(n as Node2D).global_transform = e["gt"]
				ins += 1
		if is_instance_valid(grupo) and grupo.get_parent():
			grupo.get_parent().remove_child(grupo)
		_marcar_arbol_sucio()
	var undo_fn := func() -> void:
		if grupo.get_parent() == null:
			padre.add_child(grupo)
			padre.move_child(grupo, mini(g_idx, padre.get_child_count() - 1))
		for e in hijos:
			var n = e["n"]
			if is_instance_valid(n):
				n.reparent(grupo, true)
				(n as Node2D).global_transform = e["gt"]
		_marcar_arbol_sucio()
	_accion_undo("Desagrupar", do_fn, undo_fn)

func _cambiar_orden_z(modo: int) -> void:
	var nodos := _seleccion_nodos()
	if nodos.is_empty():
		return
	nodos.sort_custom(func(a, b): return a.get_index() < b.get_index())
	var previos: Array = []
	for n in nodos:
		previos.append({"n": n, "p": n.get_parent(), "i": n.get_index()})

	var do_fn := func() -> void:
		# Procesar de forma que el orden relativo de la selección se conserve.
		var lista := nodos.duplicate()
		if modo == _Ctx.AL_FRENTE or modo == _Ctx.ADELANTE:
			lista.reverse()
		for n in lista:
			if not is_instance_valid(n) or not is_instance_valid(n.get_parent()):
				continue
			var p: Node = n.get_parent()
			var last: int = p.get_child_count() - 1
			match modo:
				_Ctx.AL_FRENTE: p.move_child(n, last)
				_Ctx.AL_FONDO:  p.move_child(n, 0)
				_Ctx.ADELANTE:  p.move_child(n, mini(n.get_index() + 1, last))
				_Ctx.ATRAS:     p.move_child(n, maxi(n.get_index() - 1, 0))
		_repintar_canvas()
		_marcar_arbol_sucio()
	var undo_fn := func() -> void:
		for e in previos:
			var n = e["n"]
			if is_instance_valid(n) and is_instance_valid(e["p"]) and n.get_parent() == e["p"]:
				e["p"].move_child(n, mini(e["i"], e["p"].get_child_count() - 1))
		_repintar_canvas()
		_marcar_arbol_sucio()
	_accion_undo("Cambiar orden", do_fn, undo_fn)

func _seleccionar_solo(nodo: Node) -> void:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and is_instance_valid(nodo):
		sm.select(nodo)

## Pide una reconstrucción del árbol tras una acción que cambió la jerarquía
## (agrupar / desagrupar / duplicar / eliminar / orden Z). Diferido para
## coalescer varias señales de la misma acción.
## Unas copias internas pasan a ser objetos normales (expandir) o al revés: el
## árbol de nodos no cambia y nadie avisaba, así que no salían en Capas.
## Se llama con call_group(&"_vectopen_layers_panel", "structure_changed").
func structure_changed() -> void:
	_marcar_arbol_sucio()

func _marcar_arbol_sucio() -> void:
	# UNA reconstrucción por fotograma, se pida las veces que se pida (clonar 25
	# textos en curva rehacía el panel entero 25 veces: 0,8 s).
	if _arbol_pendiente:
		return
	_arbol_pendiente = true
	(func() -> void:
		if _arbol_pendiente:
			_arbol_pendiente = false
			sincronizar_arbol_completo()).call_deferred()

var _arbol_pendiente := false

## Un texto en curva entra o sale: solo importa si su texto original está fuera
## (gana o pierde su fila). El de un clon va dentro y nunca tiene fila.
func _original_cambia(linea: Node) -> bool:
	return not linea.has_node(NodePath(_ObjBrush.OWN))

## ¿La capa espera, sin fila, en «Mostrar N más…» o en un grupo cerrado?
func _espera_fila(nodo: Node) -> bool:
	var a := nodo
	while a.get_parent() and not _node_to_item_map.has(a.get_parent()):
		a = a.get_parent()
	if a.get_parent() == null:
		return false
	var it: TreeItem = _node_to_item_map[a.get_parent()]
	if not is_instance_valid(it):
		return false
	if _es_perezoso(it):
		return true
	var n := it.get_child_count()
	var last := it.get_child(n - 1) if n > 0 else null
	if last == null or str(last.get_metadata(0)) != "more":
		return false
	if last.has_meta("more_set"):
		return (last.get_meta("more_set") as Dictionary).has(a)
	return (last.get_meta("more_nodes", []) as Array).has(a)

## Espacio sobre la fila enfocada → alterna visibilidad con undo.
func _on_key_toggle_visibility(item: TreeItem) -> void:
	if not is_instance_valid(item):
		return
	var nodo = item.get_metadata(1)
	if not is_instance_valid(nodo):
		return
	_accion_undo("Visibilidad de capa",
		func(): _set_vis(item, nodo, not nodo.visible),
		func(): _set_vis(item, nodo, not nodo.visible))

## Ctrl+Shift+G → desagrupa el primer grupo/artboard de la selección.
func _desagrupar_seleccion() -> void:
	for n in _seleccion_nodos():
		if is_instance_valid(n) and _tiene_hijos_capa(n):
			_desagrupar(n)
			return


# =============================================================================
# CONTROLADORES DE EVENTOS DE INTERFAZ Y LIENZO
# =============================================================================
func _on_layer_tree_item_edited() -> void:
	if _bloquear_sincronizacion or not is_instance_valid(layer_tree):
		return

	var item_editado = layer_tree.get_edited()
	if not item_editado:
		return

	var nodo_real : Node2D = item_editado.get_metadata(1) as Node2D
	if not is_instance_valid(nodo_real):
		return

	# Solo la columna 0 es editable (renombrar por doble clic).
	var texto : String = item_editado.get_text(0).strip_edges()
	if texto != "":
		nodo_real.name = NameUtils.unique_child_name(nodo_real.get_parent(), texto + _SUF_TRAZADO) if _ObjBrush.is_linked(nodo_real) else texto
	# Compacta: la fila no muestra el nombre (va en el tooltip).
	item_editado.set_text(0, "" if _layer_view == "compact" else _nombre_visible_nodo(nodo_real))
	item_editado.set_tooltip_text(0, _nombre_visible_nodo(nodo_real))


func _on_node_added(nodo: Node) -> void:
	# Se dispara cuando se agrega un nodo
	if _ObjBrush.is_linked(nodo) and _original_cambia(nodo):
		_marcar_arbol_sucio()   # su texto original deja de tener fila
	if nodo is Node2D:
		_pending_changes.append({"node": nodo, "action": "added"})
		_schedule_update()

## Solo las capas que cuelgan MÁS ABAJO de un artboard (los hijos directos
## ya llegan por child_entered_tree / child_exiting_tree).
func _es_subcapa_profunda(nodo: Node) -> bool:
	if not (nodo is Node2D) or not is_instance_valid(artboard_container):
		return false
	var p := nodo.get_parent()
	if p == null or p == artboard_container or _es_artboard(p):
		return false
	if not artboard_container.is_ancestor_of(nodo):
		return false
	return not _es_interno(nodo)

func _on_any_node_added(nodo: Node) -> void:
	if _es_subcapa_profunda(nodo):
		_on_node_added(nodo)

func _on_any_node_removed(nodo: Node) -> void:
	if _es_subcapa_profunda(nodo):
		_on_node_removed(nodo)

func _on_node_removed(nodo: Node) -> void:
	# Se dispara cuando se quita un nodo
	if _ObjBrush.is_linked(nodo) and _original_cambia(nodo):
		_marcar_arbol_sucio()
	if nodo is Node2D:
		# DBG-05: la entrada del mapa se quita YA (el nodo aún es válido); la
		# fila se borra en el lote. Antes, si el nodo se liberaba antes del
		# lote, su entrada quedaba colgando (referencia muerta).
		var item = _node_to_item_map.get(nodo)
		_node_to_item_map.erase(nodo)
		_pending_changes.append({"node": nodo, "action": "removed", "item": item})
		_schedule_update()

func _schedule_update() -> void:
	# (Re)arranca el timer one-shot: cada cambio nuevo reinicia la ventana de
	# 100 ms, así una ráfaga de N figuras se procesa en UN batch, no en N.
	# BUG previo: "and not is_stopped()" -> con el timer parado (lo normal) no
	# arrancaba nunca y los cambios incrementales no se procesaban; todo caía
	# en sincronizar_arbol_completo() = O(N²) al añadir figuras una a una.
	if _update_timer:
		# DBG-05: espera MÁXIMA. Con cambios continuos (desplazar 500 páginas)
		# cada uno reiniciaba la ventana y el lote no llegaba nunca: la cola
		# crecía sin vaciarse. A los 300 ms del primero ya no se reinicia.
		var now := Time.get_ticks_msec()
		if _update_timer.is_stopped():
			_pending_since = now
			_update_timer.start()
		elif now - _pending_since < 300:
			_update_timer.start()

func _setup_update_timer() -> void:
	# Crear timer para actualizaciones batch
	_update_timer = Timer.new()
	_update_timer.wait_time = 0.1  # 100ms de batch
	_update_timer.timeout.connect(_process_pending_changes)
	_update_timer.one_shot = true
	add_child(_update_timer)

	# ── PERRO GUARDIÁN de `_bloquear_sincronizacion` ────────────────────────────
	# Ese flag solo debe estar en `true` DENTRO de una llamada síncrona
	# (sincronizar_arbol_completo / _process_pending_changes). Si un error de
	# ejecución aborta esa función a mitad, el flag se queda en `true` para
	# siempre → el panel de capas NO vuelve a sincronizarse nunca (nada de
	# drag-reparent, agrupar, duplicar…). Cada 0.5 s comprobamos: si sigue
	# bloqueado dos ticks seguidos (imposible en operación normal), lo forzamos
	# a `false` y pedimos una reconstrucción.
	_watchdog_timer = Timer.new()
	_watchdog_timer.wait_time = 0.5
	_watchdog_timer.one_shot = false
	_watchdog_timer.timeout.connect(_watchdog_sincronizacion)
	add_child(_watchdog_timer)
	_watchdog_timer.start()

func _watchdog_sincronizacion() -> void:
	if not _bloquear_sincronizacion:
		_watchdog_ticks_bloqueado = 0
		return
	_watchdog_ticks_bloqueado += 1
	if _watchdog_ticks_bloqueado >= 2:
		push_warning("LayerSystem: _bloquear_sincronizacion atascado — se fuerza el desbloqueo")
		_bloquear_sincronizacion = false
		_watchdog_ticks_bloqueado = 0
		if is_instance_valid(layer_tree) and is_instance_valid(artboard_container):
			sincronizar_arbol_completo.call_deferred()

func _process_pending_changes() -> void:
	if _pending_changes.is_empty():
		return
	if _bloquear_sincronizacion:
		# DBG-05: sincronizando ahora mismo: reintentar luego (antes se salía
		# sin reprogramar y la cola no se vaciaba hasta el siguiente cambio).
		_schedule_update()
		return
	
	_bloquear_sincronizacion = true
	var necesita_full := false

	for change in _pending_changes:
		var nodo = change["node"]
		var action = change["action"]
		if action == "removed" and change.has("item"):
			# Quitado: su fila (guardada al quitarlo) se borra aunque el nodo
			# ya esté liberado.
			# (Si se quitó y se volvió a añadir —mover—, su «added» posterior
			# crea la fila nueva: la antigua se borra igual.)
			var it = change["item"]
			if it is TreeItem and is_instance_valid(it):
				if (it as TreeItem).get_child_count() > 0:
					necesita_full = true
				var pi := (it as TreeItem).get_parent()
				if pi:
					pi.remove_child(it)
			continue
		if not is_instance_valid(nodo):
			# Borrado y ya liberado antes del lote (abrir otro documento,
			# queue_free): su fila seguía en el panel. Reconstruir una vez.
			if action == "removed":
				necesita_full = true
			continue

		if action == "added":
			if _node_to_item_map.has(nodo):
				continue  # ya está en el árbol
			var parent_node = nodo.get_parent()
			if parent_node and _node_to_item_map.has(parent_node) and _es_perezoso(_node_to_item_map[parent_node]):
				continue   # grupo cerrado por demanda: su fila se crea al abrirlo
			if parent_node and _node_to_item_map.has(parent_node):
				# Con TODOS sus hijos (pegar/duplicar un grupo, booleana,
				# vectorizado…): antes solo la fila del propio nodo y el grupo
				# salía vacío.
				if not (nodo is Node2D and _es_capa(nodo)):
					continue
				_anadir_fila_paginada(_node_to_item_map[parent_node], nodo, _encontrar_artboard_ancestro(nodo))
			elif artboard_container and artboard_container == parent_node:
				if _es_artboard(nodo):
					_vincular_senales_artboard(nodo)
					_construir_nodo_recursivo(layer_tree.get_root(), nodo, nodo)
				else:
					# Figura SUELTA (hija directa del contenedor) → grupo "Fuera de artboard".
					_anadir_fila_paginada(_get_sueltos_item(), nodo, null)
			elif not _espera_fila(nodo):
				# Padre no mapeado (anidamiento profundo, orden raro): una
				# reconstrucción completa — O(N) UNA vez, no O(N) por figura.
				necesita_full = true

		elif action == "removed":
			if _node_to_item_map.has(nodo):
				var item: TreeItem = _node_to_item_map[nodo]
				_node_to_item_map.erase(nodo)
				if is_instance_valid(item):
					# Si tenía subelementos, sus entradas del map quedan colgando
					# apuntando a TreeItems que se van a liberar → una
					# reconstrucción completa (O(N) una vez) las purga.
					if item.get_child_count() > 0:
						necesita_full = true
					var padre := item.get_parent()
					if padre:
						padre.remove_child(item)

	_pending_changes.clear()
	_bloquear_sincronizacion = false

	if necesita_full:
		sincronizar_arbol_completo.call_deferred()
	else:
		_repintar_canvas()


# =============================================================================
# ASISTENTES TÉCNICOS Y RECONEXIÓN DINÁMICA
# =============================================================================

## Sube por los padres hasta encontrar el artboard directo de artboard_container
## al que pertenece nodo — usado por la ruta de alta incremental (drag&drop
## nuevo desde otra herramienta) para saber contra qué artboard comprobar
## "fuera de límites".
## Artboard al que pertenece `nodo` por jerarquía. null si es una figura
## SUELTA (hija directa del contenedor, fuera de todo artboard) o no cuelga
## de ningún artboard. Antes devolvía la propia figura suelta como si fuera
## un artboard → el aviso "fuera del artboard" no funcionaba con figuras sueltas.
func _encontrar_artboard_ancestro(nodo: Node) -> Node2D:
	var actual: Node = nodo
	while actual:
		if _es_artboard(actual):
			return actual as Node2D
		actual = actual.get_parent()
	return null

## Un artboard real (ArtboardEditor) o un doble con `artboard_size` (tests).
func _es_artboard(n: Node) -> bool:
	return n is ArtboardEditor or (n is Node2D and "artboard_size" in n)

func _vincular_senales_artboard(artboard: Node2D) -> void:
	# Conecta las señales del Artboard para enterarse de figuras nuevas/borradas
	# DENTRO de él. Va por la ruta incremental (_on_node_added/_removed → batch
	# de 100 ms), no por sincronizar_arbol_completo(): el batch ya difiere lo
	# suficiente para que la posición final de la figura esté asignada cuando
	# se evalúa el indicador "fuera del artboard".
	if not artboard in _artboards_conectados:
		_artboards_conectados.append(artboard)
		if not artboard.child_entered_tree.is_connected(_on_node_added):
			artboard.child_entered_tree.connect(_on_node_added)
		if not artboard.child_exiting_tree.is_connected(_on_node_removed):
			artboard.child_exiting_tree.connect(_on_node_removed)


## Compat: algo externo puede seguir llamando a este nombre. Rutea al batch.
func _on_canvas_structure_changed(nodo: Node) -> void:
	if nodo is Node2D:
		var action := "added" if nodo.is_inside_tree() else "removed"
		_pending_changes.append({"node": nodo, "action": action})
		_schedule_update()

func _aplicar_estilo_visibilidad(item: TreeItem, esta_visible: bool, tipo: String) -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var c_text: Color = tm.get_color(S.PANEL_TEXT) if tm else Color(0.11, 0.11, 0.12)
	var c_dim: Color = tm.get_color(S.TEXT_DISABLED) if tm else Color(0.56, 0.56, 0.58)
	var c_group: Color = tm.get_color(S.ACCENT) if tm else Color(0.04, 0.52, 1.0)
	if not esta_visible:
		item.set_custom_color(0, c_dim)
	elif tipo == "group":
		item.set_custom_color(0, c_group)
	else:
		item.set_custom_color(0, c_text)

	# Icono de tipo (columna 0): mismo estado visible/oculto que el texto.
	# set_icon() por sí solo deja el icono en icon_modulate por defecto
	# (blanco, sin teñir) — sin esto, el icono blanco de _type_icon queda
	# blanco fijo y se vuelve invisible en un tema claro.
	if item.has_meta("thumb"):
		# Miniatura: sus colores reales, atenuada si la capa está oculta.
		item.set_icon_modulate(0, Color(1, 1, 1, 1.0 if esta_visible else 0.35))
	else:
		item.set_icon_modulate(0, c_dim if not esta_visible else c_text)


func _repintar_canvas() -> void:
	if is_instance_valid(artboard_container):
		var raiz_canvas = artboard_container.get_parent()
		if raiz_canvas and raiz_canvas.has_method("queue_redraw"):
			raiz_canvas.queue_redraw()
	_actualizar_contador()


## Cuenta los Node2D dibujables dentro de cada artboard (sin contar el propio
## artboard ni los auxiliares de las herramientas) y lo escribe en el label.
## El contador se compone con números: al cambiar de idioma hay que rehacerlo.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_instance_valid(_contador_label) and is_inside_tree():
		_actualizar_contador.call_deferred()

func _actualizar_contador() -> void:
	if not is_instance_valid(_contador_label) or not is_instance_valid(artboard_container):
		return
	var total := 0
	var artboards := 0
	var sueltos := 0
	for ab in artboard_container.get_children():
		if _es_artboard(ab):
			artboards += 1
			total += _contar_descendientes(ab)
		elif ab is Node2D and ab.name != "Contorno_Stroke":
			sueltos += 1
			total += 1 + _contar_descendientes(ab)
	var txt := tr("%d capas") % total
	if artboards > 1:
		txt += tr(" · %d artboards") % artboards
	if sueltos > 0:
		txt += tr(" · %d fuera") % sueltos
	_contador_label.text = txt


func _contar_descendientes(nodo: Node) -> int:
	var n := 0
	for hijo in nodo.get_children():
		# Las mismas reglas que el árbol: sin nodos internos de render.
		if hijo is Node2D and _es_capa(hijo):
			n += 1
			n += _contar_descendientes(hijo)
	return n


## El botón carpeta de la columna de herramientas (button_capas) mostraba
## un panel vacío de prueba («Selector»). Ahora muestra / oculta ESTE panel
## (Capas · Páginas · Recursos); la columna de herramientas sigue visible.
func _wire_panel_toggle() -> void:
	if not is_inside_tree():
		return
	var btn := get_tree().root.find_child("button_capas", true, false)
	if btn == null or not ("target_node" in btn):
		return
	var n: Node = self
	while n.get_parent() and not n.get_parent().has_node("Herramientas"):
		n = n.get_parent()
	if n.get_parent() == null:
		return
	btn.target_node = n
	if btn is Control:
		(btn as Control).tooltip_text = "Mostrar / ocultar el panel Capas · Páginas · Recursos"
	if btn is BaseButton and not (btn as BaseButton).pressed.is_connected(_on_panel_toggled):
		(btn as BaseButton).pressed.connect(_on_panel_toggled.bind(n))
	# al cambiar de modo con el panel oculto, el gestor de modos lo vuelve a
	# ensanchar: se encoge otra vez
	var gui := get_node_or_null("/root/GlobalUI")
	if gui and gui.has_signal("ui_mode_changed"):
		gui.ui_mode_changed.connect(func(_m: String) -> void:
			if is_instance_valid(n) and not n.visible:
				var fr := n.get_parent()
				while fr and not (fr.get_parent() and fr.get_parent().name == "Layout"):
					fr = fr.get_parent()
				if fr:
					fr.remove_meta("panel_offsets")
				await get_tree().process_frame
				_on_panel_toggled(n))
	# Ajustes del panel (botón ⚙): antes una maqueta sin código.
	var layout_panel := n.get_parent()
	while layout_panel and not (layout_panel.get_parent() and layout_panel.get_parent().name == "Layout"):
		layout_panel = layout_panel.get_parent()
	var gear: Button = layout_panel.get_node_or_null("Control/Button") if layout_panel else null
	var host: Control = layout_panel.get_node_or_null("Control/Configuracion de Capas") if layout_panel else null
	if gear and host:
		LayersSettings.install(gear, host, self)
	LayersSettings.apply(self)
	_style_rename_editor()
	var t := LayersSettings.start_tab()
	if t != _active_left_tab and t in ["capas", "paginas", "recursos"]:
		_switch_left_tab(t)

const LayersSettings = preload("res://script_gdscript/ui/panels/layers_settings.gd")
const _MaskMode = preload("res://script_gdscript/shapes/mask_mode.gd")
const LayerIcons = preload("res://script_gdscript/ui/panels/layer_icons.gd")
const LayerThumbs = preload("res://script_gdscript/ui/panels/layer_thumbs.gd")

# ── Vista de las capas ──────────────────────────────────────────────────────
## "icons": icono de tipo (triángulo, estrella…); "thumbs": miniatura + nombre
## (Affinity / Photoshop); "compact": solo miniatura y 3 botones (Pixelmator).
var _layer_view := "icons"
var _thumbs: Node = null
const THUMB_PX := {"thumbs": 30, "compact": 40}
var _thumb_dirty: Dictionary = {}
var _thumb_timer: Timer = null

func get_layer_view() -> String:
	return _layer_view

func set_layer_view(mode: String) -> void:
	if not (mode in ["icons", "thumbs", "compact"]):
		mode = "icons"
	_ensure_thumbs()
	if mode == _layer_view:
		return
	_layer_view = mode
	if mode != "icons":
		_thumbs.set_size(int(THUMB_PX[mode]) * 2)   # a doble resolución: nítidas
	_apply_view_metrics()
	if is_instance_valid(layer_tree) and is_instance_valid(artboard_container):
		sincronizar_arbol_completo()

## Campo de RENOMBRAR una capa (doble clic): azul de acento suave y
## translúcido, borde fino y esquinas redondeadas, estilo Apple. Antes salía
## el editor por defecto de Godot: fondo negro y texto blanco.
## La ventanita del editor hereda el TEMA (no los overrides) del árbol.
func _style_rename_editor() -> void:
	if not is_instance_valid(layer_tree):
		return
	var th: Theme = layer_tree.theme if layer_tree.theme else Theme.new()
	var tm := get_node_or_null("/root/ThemeManager")
	var acc: Color = tm.get_color(tm.Slot.ACCENT) if tm else Color(0.2, 0.55, 1.0)
	var text: Color = tm.get_color(tm.Slot.PANEL_TEXT) if tm else Color(0.1, 0.1, 0.12)
	var surf: Color = tm.get_color(tm.Slot.PANEL_SURFACE) if tm else Color(0.98, 0.98, 0.99)
	var bg := surf.lerp(acc, 0.14)
	bg.a = 0.96
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(acc, 0.85)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	sb.shadow_color = Color(acc, 0.18)
	sb.shadow_size = 4
	for st in ["normal", "focus", "read_only"]:
		th.set_stylebox(st, "LineEdit", sb)
	th.set_color("font_color", "LineEdit", text)
	th.set_color("font_selected_color", "LineEdit", text)
	th.set_color("selection_color", "LineEdit", Color(acc, 0.35))
	th.set_color("caret_color", "LineEdit", acc)
	# El marco de la ventanita, transparente: solo se ve el campo.
	th.set_stylebox("panel", "PopupPanel", StyleBoxEmpty.new())
	th.set_stylebox("panel", "Popup", StyleBoxEmpty.new())
	th.set_stylebox("embedded_border", "Window", StyleBoxEmpty.new())
	layer_tree.theme = th

## El árbol limita TODOS los iconos a 16 px (tema de Layertree): con
## miniaturas hay que subir ese límite (si no, salían de 14 px).
func _apply_view_metrics() -> void:
	if not is_instance_valid(layer_tree):
		return
	layer_tree.add_theme_constant_override("icon_max_width", int(THUMB_PX.get(_layer_view, 16)))

func _ensure_thumbs() -> void:
	if is_instance_valid(_thumbs):
		return
	_thumbs = LayerThumbs.new()
	_thumbs.name = "LayerThumbs"
	add_child(_thumbs)
	_thumbs.thumb_ready.connect(_on_thumb_ready)
	# Cambios de estilo / transformación: rehacer la miniatura (agrupados).
	_thumb_timer = Timer.new()
	_thumb_timer.one_shot = true
	_thumb_timer.wait_time = 0.3
	_thumb_timer.timeout.connect(_flush_thumb_dirty)
	add_child(_thumb_timer)
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		for sig in ["object_style_changed", "object_transformed"]:
			if ge.has_signal(sig):
				ge.connect(sig, func(_a = null, _b = null) -> void: _mark_selection_thumbs_dirty())

func _mark_selection_thumbs_dirty() -> void:
	if _layer_view == "icons":
		return
	var sm := get_node_or_null("/root/SelectionManager")
	if sm == null:
		return
	for n in sm.get_selected():
		var a: Node = n
		# la capa y sus contenedores (la miniatura del grupo también cambia)
		while is_instance_valid(a) and a != artboard_container and not _es_artboard(a):
			_thumb_dirty[a] = true
			a = a.get_parent()
	if is_instance_valid(_thumb_timer):
		_thumb_timer.start()

func _flush_thumb_dirty() -> void:
	for n in _thumb_dirty.keys():
		if is_instance_valid(n) and is_instance_valid(_thumbs):
			_thumbs.invalidate(n)
	_thumb_dirty.clear()

func _on_thumb_ready(n: Node, tex: Texture2D) -> void:
	if _layer_view == "icons":
		return
	var it: TreeItem = _node_to_item_map.get(n)
	if it and is_instance_valid(it):
		_set_thumb_icon(it, tex, (n as CanvasItem).visible if n is CanvasItem else true)

func _set_thumb_icon(it: TreeItem, tex: Texture2D, visible_now: bool) -> void:
	it.set_icon(0, tex)
	it.set_icon_max_width(0, int(THUMB_PX.get(_layer_view, 14)))
	it.set_meta("thumb", true)
	# La miniatura conserva sus colores; oculta = atenuada.
	it.set_icon_modulate(0, Color(1, 1, 1, 1.0 if visible_now else 0.35))

## Icono de la fila en modo "icons" (o mientras llega la miniatura): el del
## TIPO geométrico si lo hay (triángulo, estrella de N puntas, corazón…).
func _icono_de_capa(real_node: Node, type: String) -> Texture2D:
	if is_instance_valid(real_node) and real_node.has_meta("symbol_id"):
		var ts := LayerIcons.icon_for(real_node)   # componente vinculado (VAL-23)
		if ts:
			return ts
	if type != "artboard" and type != "group" and not String(type).begins_with("text"):
		var t := LayerIcons.icon_for(real_node)
		if t:
			return t
	return _type_icon(_clave_icono(real_node, type))

## Al ocultar el contenido, el MARCO del panel se encoge hasta la columna de
## herramientas (antes quedaba una caja vacía de 476 px); al mostrarlo vuelve
## a su ancho. Flotante a la derecha (Smart) → se mueve el borde izquierdo;
## acoplado a la izquierda (Modern/Pro) → el derecho.
func _on_panel_toggled(content: Control) -> void:
	await get_tree().process_frame   # btn_toggle ya cambió la visibilidad
	var frame := content.get_parent()
	while frame and not (frame.get_parent() and frame.get_parent().name == "Layout"):
		frame = frame.get_parent()
	if not (frame is Control):
		return
	var f := frame as Control
	# Modos acoplados (Modern / Professional): la barra lateral y las reglas
	# las coloca el gestor de modos.
	var adaptive := get_tree().root.find_child("AdaptiveUIManager", true, false)
	var gui := get_node_or_null("/root/GlobalUI")
	if adaptive and adaptive.has_method("set_left_dock_width") and gui and gui.has_method("get_ui_mode") and gui.get_ui_mode() != "smart":
		if content.visible:
			adaptive.set_left_dock_width(-1.0)
		else:
			await get_tree().process_frame
			var tools_d := content.get_parent().get_node_or_null("Herramientas") as Control
			# Modern: sin columna de herramientas, el lateral se cierra del todo
			# (se vuelve a abrir con el botón de Capas de la barra superior).
			if tools_d == null or not tools_d.visible:
				adaptive.set_left_dock_width(0.0)
				return
			var margin_d := maxf(tools_d.get_global_rect().position.x - f.get_global_rect().position.x, 4.0)
			adaptive.set_left_dock_width(tools_d.get_global_rect().size.x + margin_d * 2.0)
		return
	var right_anchored := f.anchor_left >= 0.99
	if not content.visible:
		f.set_meta("panel_offsets", Vector2(f.offset_left, f.offset_right))
		await get_tree().process_frame
		# ancho = columna de herramientas + el mismo margen a cada lado (el
		# «tamaño mínimo» del marco incluía otros hijos, como los ajustes ⚙)
		var tools := content.get_parent().get_node_or_null("Herramientas") as Control
		var w := f.get_combined_minimum_size().x
		if tools:
			@warning_ignore("shadowed_variable_base_class")
			var tr := tools.get_global_rect()
			var margin := maxf(tr.position.x - f.get_global_rect().position.x, 4.0)
			w = tr.size.x + margin * 2.0
		if right_anchored:
			f.offset_left = f.offset_right - w
		else:
			f.offset_right = f.offset_left + w
	elif f.has_meta("panel_offsets"):
		var o: Vector2 = f.get_meta("panel_offsets")
		f.offset_left = o.x
		f.offset_right = o.y
		f.remove_meta("panel_offsets")
