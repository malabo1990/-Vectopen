# =============================================================================
# VECTOPEN — GESTOR DE INTERFAZ ADAPTABLE (ADAPTIVE UI MANAGER)
# RUTA: res://script_gdscript/ui/adaptive_ui_manager.gd
# Coordina la disposicion reactiva de paneles segun el modo activo:
#   - smart: Canvas First (Canvas maximo, inspector dockeado oculto, menu contextual)
#   - modern: Inspector First & Bottom Toolbar (Figma UI3 style: Top Bar, Nav Rail,
#             Bottom Toolbar flotante, Docked Inspector, Ctrl+K Command Palette, Tab Focus Canvas)
#   - professional: Full Panels (Alta densidad, herramientas y capas a la izquierda, inspector completo a la derecha)
# =============================================================================
class_name AdaptiveUIManager
extends Node

const _ProContextBar = preload("res://script_gdscript/ui/pro/pro_context_bar.gd")
const _ProStatusBar = preload("res://script_gdscript/ui/pro/pro_status_bar.gd")

@export var docked_inspector: Control
@export var layout_node: Control
@export var tool_in_mouse: Control

# Componentes dedicados de Modern UI (Figma UI3 style)
@export var modern_bottom_toolbar: Control
@export var modern_top_bar: Control
@export var modern_nav_rail: Control
@export var command_palette: Control

# Componentes dedicados de Professional UI
@export var pro_studio: Control
@export var pro_top_bar: Control
@export var pro_context_bar: Control
@export var pro_status_bar: Control

# Professional layout metrics: compact docked panels under a full-width top bar
const PRO_TOP_H := 34.0
const PRO_CTX_H := 30.0
const PRO_STATUS_H := 24.0
const PRO_LEFT_W := 320.0
const PRO_RIGHT_W := 272.0

func pro_top_bar_height() -> float:
	return ProUIStyle.bar_height()

func pro_chrome_top() -> float:
	return pro_top_bar_height() + _ProContextBar.bar_height()
# Modern layout: layers drawer docked flush to the left edge (no side rail)
const MODERN_LEFT_W := 260.0
## Separación estándar entre paneles flotantes y bordes / barras.
const EDGE_GAP := 10.0

# Paneles flotantes de herramienta (hijos de Herramientas) que en Modern se
# acoplan al DockedInspector en lugar de flotar junto al lienzo.
const TOOL_PANEL_NAMES := ["polygon", "text", "Selector", "bezier", "brush", "light", "blend", "repeat", "layout", "table", "model3d", "mesh", "smartfill", "cad", "artboard"]

# Elementos existentes de main.tscn a armonizar
@export var barra_visual_panel: Control
@export var logo_node: Control
@export var windows_regla: Control
@export var keyboard_node: Control
@export var control2_node: Control
@export var manager_windws_regla: Control

# Posiciones y anclajes por defecto de Layout para restaurar fielmente
var _default_layout_anchor_left: float = 1.0
var _default_layout_anchor_right: float = 1.0
var _default_layout_anchor_top: float = 0.5
var _default_layout_anchor_bottom: float = 0.5
var _default_layout_offset_left: float = -106.0
var _default_layout_offset_right: float = 0.0
var _default_layout_offset_top: float = -20.0
var _default_layout_offset_bottom: float = 20.0
var _default_layout_grow_horizontal: int = Control.GROW_DIRECTION_BEGIN

# Posiciones y anclajes por defecto del PanelContainer interno de Layout
var _default_inner_anchor_left: float = 1.0
var _default_inner_anchor_right: float = 1.0
var _default_inner_anchor_top: float = 0.5
var _default_inner_anchor_bottom: float = 0.5
var _default_inner_offset_left: float = -476.0
var _default_inner_offset_right: float = 0.0
var _default_inner_offset_top: float = -150.0
var _default_inner_offset_bottom: float = 300.0
var _default_inner_min_size: Vector2 = Vector2(0, 450)
var _default_inner_stylebox: StyleBox = null
var _default_margin_container_margins: Dictionary = {}

var _has_stored_defaults: bool = false

# Estado de modo Focus Canvas (Tab)
var _focus_canvas_active: bool = false
var _pre_focus_states: Dictionary = {}

# Smart UI: Controles de zoom compactos en BARRA_VISUAL
var _smart_btn_zoom_out: Button = null
var _smart_lbl_zoom: Label = null
var _smart_btn_zoom_in: Button = null
var _smart_cached_canvas = null
var _smart_last_synced_zoom: float = -1.0

func _process(_delta: float) -> void:
	_sync_smart_zoom_from_canvas()

func _ready() -> void:
	add_to_group("adaptive_ui_manager")
	_resolve_nodes()
	_store_defaults()
	_ensure_cad_panel_and_button()
	_connect_events()
	_ensure_edge_resizer.call_deferred()
	# Live keyboard / mouse chip (bottom-left, Smart mode)
	if is_instance_valid(keyboard_node) and keyboard_node.find_children("", "InputHud", false, false).is_empty():
		var hud := InputHud.new()
		hud.name = "InputHud"
		keyboard_node.add_child(hud)
	
	# Aplicar el modo actual configurado en GlobalUI
	var gui = get_node_or_null("/root/GlobalUI")
	var current_mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	apply_ui_mode(current_mode)
	_connect_icon_scale.call_deferred()
	if get_viewport() and not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)

func _on_viewport_resized() -> void:
	if _ui_mode() == "smart" and not _smart_user_dragged:
		_position_smart_visual_bar()
		_fit_smart_panel_height.call_deferred()

func _connect_icon_scale() -> void:
	var sc := get_tree().root.get_node_or_null("UIScaleService") if get_tree() else null
	if sc and sc.has_signal("icon_scale_changed") and not sc.icon_scale_changed.is_connected(_on_icon_scale_changed):
		sc.icon_scale_changed.connect(_on_icon_scale_changed)

func _on_icon_scale_changed(_s: float) -> void:
	var gui = get_node_or_null("/root/GlobalUI")
	if is_instance_valid(gui) and gui.get_ui_mode() == "professional":
		var top_h := pro_top_bar_height()
		var chrome_top := pro_chrome_top()
		if is_instance_valid(pro_top_bar):
			pro_top_bar.offset_bottom = top_h
		if is_instance_valid(pro_context_bar):
			pro_context_bar.offset_top = top_h
			pro_context_bar.offset_bottom = chrome_top
		if is_instance_valid(windows_regla):
			windows_regla.offset_top = chrome_top
		if is_instance_valid(pro_studio) and not _inspector_floating:
			pro_studio.offset_top = chrome_top
		if is_instance_valid(layout_node):
			layout_node.offset_top = chrome_top

func _resolve_nodes() -> void:
	var parent := get_parent()
	if not is_instance_valid(parent):
		return
	
	if not is_instance_valid(docked_inspector):
		docked_inspector = parent.find_child("DockedInspector", true, false) as Control
	if not is_instance_valid(layout_node):
		layout_node = parent.find_child("Layout", true, false) as Control
	if not is_instance_valid(tool_in_mouse):
		tool_in_mouse = parent.find_child("tool_in_Mouse", true, false) as Control
	if not is_instance_valid(modern_bottom_toolbar):
		modern_bottom_toolbar = parent.find_child("ModernBottomToolbar", true, false) as Control
	if not is_instance_valid(modern_top_bar):
		modern_top_bar = parent.find_child("ModernTopBar", true, false) as Control
	if not is_instance_valid(modern_nav_rail):
		modern_nav_rail = parent.find_child("ModernNavRail", true, false) as Control
	if not is_instance_valid(command_palette):
		command_palette = parent.find_child("CommandPalette", true, false) as Control
	if not is_instance_valid(pro_studio):
		pro_studio = parent.find_child("ProStudio", true, false) as Control
		# MEMORIA: el lateral de Pro (~1100 nodos, ~15 MB) solo se crea al
		# entrar en Pro (_ensure_pro_studio), no en Smart ni en Modern.
		if not is_instance_valid(pro_studio) and _ui_mode() == "professional":
			_ensure_pro_studio()
	if not is_instance_valid(pro_top_bar):
		pro_top_bar = parent.find_child("ProTopBar", true, false) as Control
		if not is_instance_valid(pro_top_bar):
			pro_top_bar = ProTopBar.new()
			pro_top_bar.name = "ProTopBar"
			pro_top_bar.visible = false
			parent.add_child.call_deferred(pro_top_bar)
	if not is_instance_valid(pro_context_bar):
		pro_context_bar = parent.find_child("ProContextBar", true, false) as Control
		if not is_instance_valid(pro_context_bar):
			pro_context_bar = _ProContextBar.new()
			pro_context_bar.name = "ProContextBar"
			pro_context_bar.visible = false
			parent.add_child.call_deferred(pro_context_bar)
	if not is_instance_valid(pro_status_bar):
		pro_status_bar = parent.find_child("ProStatusBar", true, false) as Control
		if not is_instance_valid(pro_status_bar):
			pro_status_bar = _ProStatusBar.new()
			pro_status_bar.name = "ProStatusBar"
			pro_status_bar.visible = false
			parent.add_child.call_deferred(pro_status_bar)

	if not is_instance_valid(logo_node):
		logo_node = parent.find_child("Logo", true, false) as Control
	if not is_instance_valid(windows_regla):
		windows_regla = parent.find_child("windows_ recla", true, false) as Control
	if not is_instance_valid(keyboard_node):
		keyboard_node = parent.find_child("keyboard", true, false) as Control
	if not is_instance_valid(control2_node):
		control2_node = parent.find_child("Control2", true, false) as Control
	if not is_instance_valid(manager_windws_regla):
		manager_windws_regla = parent.find_child("MANAGER WINDWS_REGLA", true, false) as Control

	if not is_instance_valid(barra_visual_panel):
		var bv = parent.find_child("BARRA_VISUAL", true, false)
		if bv and bv.get_parent() and bv.get_parent().get_parent() is PanelContainer:
			barra_visual_panel = bv.get_parent().get_parent() as Control

func _store_defaults() -> void:
	if is_instance_valid(layout_node) and not _has_stored_defaults:
		_default_layout_anchor_left = layout_node.anchor_left
		_default_layout_anchor_right = layout_node.anchor_right
		_default_layout_anchor_top = layout_node.anchor_top
		_default_layout_anchor_bottom = layout_node.anchor_bottom
		_default_layout_offset_left = layout_node.offset_left
		_default_layout_offset_right = layout_node.offset_right
		_default_layout_offset_top = layout_node.offset_top
		_default_layout_offset_bottom = layout_node.offset_bottom
		_default_layout_grow_horizontal = layout_node.grow_horizontal

		var inner = layout_node.get_node_or_null("PanelContainer") as Control
		if inner:
			_default_inner_anchor_left = inner.anchor_left
			_default_inner_anchor_right = inner.anchor_right
			_default_inner_anchor_top = inner.anchor_top
			_default_inner_anchor_bottom = inner.anchor_bottom
			_default_inner_offset_left = inner.offset_left
			_default_inner_offset_right = inner.offset_right
			_default_inner_offset_top = inner.offset_top
			_default_inner_offset_bottom = inner.offset_bottom
			_default_inner_min_size = inner.custom_minimum_size
			if inner.has_theme_stylebox_override("panel"):
				_default_inner_stylebox = inner.get_theme_stylebox("panel")
			else:
				_default_inner_stylebox = null

			var margin_container = inner.get_node_or_null("MarginContainer") as MarginContainer
			if margin_container:
				_default_margin_container_margins = {
					"left": margin_container.get_theme_constant("margin_left"),
					"top": margin_container.get_theme_constant("margin_top"),
					"right": margin_container.get_theme_constant("margin_right"),
					"bottom": margin_container.get_theme_constant("margin_bottom")
				}

		_has_stored_defaults = true

func _connect_events() -> void:
	var gui = get_node_or_null("/root/GlobalUI")
	if is_instance_valid(gui):
		if gui.has_signal("ui_mode_changed") and not gui.ui_mode_changed.is_connected(_on_ui_mode_changed):
			gui.ui_mode_changed.connect(_on_ui_mode_changed)
		if gui.has_signal("layout_prefs_changed") and not gui.layout_prefs_changed.is_connected(_on_layout_prefs_changed):
			gui.layout_prefs_changed.connect(_on_layout_prefs_changed)

	var ge = get_node_or_null("/root/GlobalEvents")
	if is_instance_valid(ge) and ge.has_signal("request_settings_dialog"):
		if not ge.request_settings_dialog.is_connected(_on_request_settings_dialog):
			ge.request_settings_dialog.connect(_on_request_settings_dialog)
	if is_instance_valid(ge) and ge.has_signal("request_floating_panel"):
		if not ge.request_floating_panel.is_connected(_on_request_floating_panel):
			ge.request_floating_panel.connect(_on_request_floating_panel)
	if is_instance_valid(ge) and ge.has_signal("request_tool_panel"):
		if not ge.request_tool_panel.is_connected(_on_request_tool_panel):
			ge.request_tool_panel.connect(_on_request_tool_panel)

	_connect_nav_rail()

	# Arranque por fases: paneles que llegan después del primer fotograma.
	var phases := get_parent().get_node_or_null("StartupPhases") if get_parent() else null
	if phases and phases.has_signal("panel_added") and not phases.panel_added.is_connected(_on_phase_panel_added):
		phases.panel_added.connect(_on_phase_panel_added)

	var tm = get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_mode):
			var g = get_node_or_null("/root/GlobalUI")
			var cur_mode: String = g.get_ui_mode() if is_instance_valid(g) else "smart"
			apply_ui_mode(cur_mode)
		)

	var lm = get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed"):
		lm.language_changed.connect(func(_loc):
			if is_instance_valid(_smart_btn_zoom_out) and _smart_btn_zoom_out.has_meta("tooltip_key"):
				_smart_btn_zoom_out.tooltip_text = tr(String(_smart_btn_zoom_out.get_meta("tooltip_key")))
			if is_instance_valid(_smart_btn_zoom_in) and _smart_btn_zoom_in.has_meta("tooltip_key"):
				_smart_btn_zoom_in.tooltip_text = tr(String(_smart_btn_zoom_in.get_meta("tooltip_key")))
			if is_instance_valid(_smart_lbl_zoom) and _smart_lbl_zoom.has_meta("tooltip_key"):
				_smart_lbl_zoom.tooltip_text = tr(String(_smart_lbl_zoom.get_meta("tooltip_key")))
			if is_instance_valid(barra_visual_panel):
				var bv = barra_visual_panel.find_child("BARRA_VISUAL", true, false)
				if is_instance_valid(bv):
					for btn_name: String in ["Button", "Button2", "BUTTON_PEWVIEW"]:
						var b = bv.get_node_or_null(btn_name) as Button
						if is_instance_valid(b) and b.has_meta("tooltip_key"):
							b.tooltip_text = tr(String(b.get_meta("tooltip_key")))
		)

func _on_nav_rail_left_panel_toggled(is_open: bool) -> void:
	var gui = get_node_or_null("/root/GlobalUI")
	var is_modern: bool = is_instance_valid(gui) and gui.has_method("is_modern_mode") and gui.is_modern_mode()
	if is_modern and is_instance_valid(layout_node):
		layout_node.visible = is_open
		_update_modern_rulers(is_open)

func _on_nav_rail_section_selected(section_id: String) -> void:
	var gui = get_node_or_null("/root/GlobalUI")
	var is_modern: bool = is_instance_valid(gui) and gui.has_method("is_modern_mode") and gui.is_modern_mode()
	if not is_modern:
		return
	if section_id == "canvas":
		if is_instance_valid(layout_node):
			layout_node.visible = false
		_update_modern_rulers(false)
	elif section_id == "layers" or section_id == "assets":
		if is_instance_valid(layout_node):
			layout_node.visible = true
		_update_modern_rulers(true)
	elif section_id == "settings":
		_on_request_settings_dialog()

func _connect_nav_rail() -> void:
	if not is_instance_valid(modern_nav_rail):
		return
	if modern_nav_rail.has_signal("left_panel_toggled"):
		if not modern_nav_rail.left_panel_toggled.is_connected(_on_nav_rail_left_panel_toggled):
			modern_nav_rail.left_panel_toggled.connect(_on_nav_rail_left_panel_toggled)
	if modern_nav_rail.has_signal("section_selected"):
		if not modern_nav_rail.section_selected.is_connected(_on_nav_rail_section_selected):
			modern_nav_rail.section_selected.connect(_on_nav_rail_section_selected)

## StartupPhases añadió un panel (fase 2/3): localizarlo. En modo Smart todos
## llegan ocultos, igual que los dejaba _apply_smart_mode.
func _on_phase_panel_added(panel: Control) -> void:
	_resolve_nodes()
	_connect_nav_rail()
	# El DockedInspector llega en la fase 2 (después del _ready de este nodo),
	# así que si arrancamos en Modern hay que acoplar los paneles ahora.
	# (ProStudio también llega por fases: lo mismo en Pro.)
	_ensure_tool_panels_hosted()
	# los paneles de la barra de arriba (color, efectos, patrones, vista previa) llegan en la fase 2
	if String(panel.name) in ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW"]:
		_hook_smart_bar_panel(panel)
		if _ui_mode() == "smart":
			_place_under_bar(panel)

func _hook_smart_bar_panel(p: Control) -> void:
	if not is_instance_valid(p):
		return
	if not p.visibility_changed.is_connected(_on_smart_bar_panel_visibility):
		p.visibility_changed.connect(_on_smart_bar_panel_visibility.bind(p))

var _switching_smart_bar := false
const SMART_BAR_PANELS := ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW"]

func _on_smart_bar_panel_visibility(p: Control) -> void:
	if _switching_smart_bar or not is_instance_valid(p) or not p.visible or _ui_mode() != "smart":
		return
	# Exclusividad total en la barra superior de Smart (Color / Efectos / Patrones / Vista previa):
	# abrir uno cierra los demás y apaga sus botones de palanca en BARRA_VISUAL.
	_switching_smart_bar = true
	var par := get_parent()
	if is_instance_valid(par):
		for pname in SMART_BAR_PANELS:
			if pname == String(p.name):
				continue
			var other := par.find_child(pname, true, false) as Control
			if is_instance_valid(other) and other.visible:
				other.visible = false
		if is_instance_valid(barra_visual_panel):
			var bv := barra_visual_panel.find_child("BARRA_VISUAL", true, false)
			if is_instance_valid(bv):
				for b in bv.get_children():
					if b is BaseButton and (b as BaseButton).toggle_mode:
						var tp = b.get("target_panel") if "target_panel" in b else null
						if tp is Control and tp != p:
							(b as BaseButton).set_pressed_no_signal(false)
	_switching_smart_bar = false
	p.move_to_front()
	_place_under_bar.call_deferred(p)

## Panel de la barra superior (Smart): justo DEBAJO de BARRA_VISUAL alineado con
## su posición actual (Izquierda, Centro o Derecha), sin pisar el panel Capas.
func _place_under_bar(p: Control) -> void:
	if not is_instance_valid(p):
		return
	var bar_bottom := 66.0
	if is_instance_valid(barra_visual_panel) and barra_visual_panel.is_inside_tree():
		bar_bottom = barra_visual_panel.get_global_rect().end.y
	var min_sz := p.get_combined_minimum_size()
	var w := maxf(min_sz.x, absf(p.offset_right - p.offset_left))
	var h := maxf(min_sz.y, absf(p.offset_bottom - p.offset_top))
	if w < 120.0:
		w = maxf(280.0, p.size.x)
	if h < 120.0:
		h = maxf(300.0, p.size.y)
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	h = minf(h, maxf(180.0, vp.y - bar_bottom - EDGE_GAP * 2.0))
	p.anchor_top = 0.0
	p.anchor_bottom = 0.0
	p.offset_top = bar_bottom + EDGE_GAP
	p.offset_bottom = p.offset_top + h
	var smart_pos := _smart_bar_pos()
	if smart_pos == "left":
		p.anchor_left = 0.0
		p.anchor_right = 0.0
		p.grow_horizontal = Control.GROW_DIRECTION_END
		p.offset_left = 24.0 + EDGE_GAP
		p.offset_right = p.offset_left + w
	elif smart_pos == "center":
		p.anchor_left = 0.5
		p.anchor_right = 0.5
		p.grow_horizontal = Control.GROW_DIRECTION_BOTH
		p.offset_left = -w * 0.5
		p.offset_right = w * 0.5
	else:
		p.anchor_left = 1.0
		p.anchor_right = 1.0
		p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		p.offset_right = -16.0
		p.offset_left = -16.0 - w

func _on_request_settings_dialog() -> void:
	if not is_instance_valid(manager_windws_regla):
		_resolve_nodes()
	if not is_instance_valid(manager_windws_regla):
		# Abierto antes de la fase 3: crear ya la ventana de ajustes.
		var phases := get_parent().get_node_or_null("StartupPhases") if get_parent() else null
		if phases and phases.has_method("ensure"):
			phases.ensure("MANAGER WINDWS_REGLA")
			_resolve_nodes()
	if is_instance_valid(manager_windws_regla):
		if manager_windws_regla.has_method("toggle_settings"):
			if not manager_windws_regla.visible:
				_position_settings_dialog()
			manager_windws_regla.toggle_settings()
		else:
			manager_windws_regla.visible = !manager_windws_regla.visible
			if manager_windws_regla.visible:
				_position_settings_dialog()
				manager_windws_regla.move_to_front()

func _position_settings_dialog() -> void:
	if not is_instance_valid(manager_windws_regla):
		return
	var dialog_w: float = ManagerWindowsRegla.WIN_SIZE.x
	var dialog_h: float = ManagerWindowsRegla.WIN_SIZE.y
	if manager_windws_regla.get("user_resized"):
		dialog_w = clampf(manager_windws_regla.offset_right - manager_windws_regla.offset_left, ManagerWindowsRegla.MIN_WIN_SIZE.x, ManagerWindowsRegla.MAX_WIN_SIZE.x)
		dialog_h = clampf(manager_windws_regla.offset_bottom - manager_windws_regla.offset_top, ManagerWindowsRegla.MIN_WIN_SIZE.y, ManagerWindowsRegla.MAX_WIN_SIZE.y)
	# si el usuario la arrastró, se queda donde la dejó
	if manager_windws_regla.get("user_moved"):
		return
	# centrada en la ventana, como las preferencias de Blender / Godot
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	dialog_w = minf(dialog_w, minf(ManagerWindowsRegla.MAX_WIN_SIZE.x, vp.x - 32.0))
	dialog_h = minf(dialog_h, minf(ManagerWindowsRegla.MAX_WIN_SIZE.y, vp.y - 48.0))
	# centro de la PANTALLA (el contenedor de Pro/Modern empieza bajo la barra)
	var origin := Vector2.ZERO
	var par := manager_windws_regla.get_parent() as Control
	if par:
		origin = par.global_position
	var x := roundf((vp.x - dialog_w) / 2.0 - origin.x)
	var y := roundf(maxf(16.0, (vp.y - dialog_h) / 2.0) - origin.y)
	manager_windws_regla.offset_left = x
	manager_windws_regla.offset_right = x + dialog_w
	manager_windws_regla.offset_top = y
	manager_windws_regla.offset_bottom = y + dialog_h

func _on_ui_mode_changed(new_mode: String) -> void:
	apply_ui_mode(new_mode)

func _on_layout_prefs_changed() -> void:
	apply_ui_mode(_ui_mode())

func _is_mirrored() -> bool:
	var gui := get_node_or_null("/root/GlobalUI")
	return is_instance_valid(gui) and gui.has_method("is_layout_mirrored") and gui.is_layout_mirrored()

func _smart_bar_pos() -> String:
	var gui := get_node_or_null("/root/GlobalUI")
	if is_instance_valid(gui) and gui.has_method("get_smart_bar_position"):
		return String(gui.get_smart_bar_position())
	return "right"

func _smart_panel_side() -> String:
	var gui := get_node_or_null("/root/GlobalUI")
	if is_instance_valid(gui) and gui.has_method("get_smart_panel_side"):
		return String(gui.get_smart_panel_side())
	return "right"

func _is_smart_layers_draggable() -> bool:
	var gui := get_node_or_null("/root/GlobalUI")
	return is_instance_valid(gui) and gui.has_method("is_smart_layers_draggable") and gui.is_smart_layers_draggable()

## Regla moderna / minimalista (sin barra, 2026-12-14): la barra superior
## Smart va a 10 px del borde de arriba de la pantalla y la del teclado a
## 10 px del borde izquierdo, aprovechando el sitio de la barra de la regla.
## Con la clásica vuelven a su sitio de siempre (34 px / 41 px).
const SCREEN_GAP := 10.0
func apply_ruler_gap() -> void:
	var flush := false
	var regla = windows_regla
	if regla and "estilo" in regla and String(regla.estilo) != "clasica":
		flush = true
	if is_instance_valid(barra_visual_panel):
		barra_visual_panel.offset_top = SCREEN_GAP if flush else 34.0
		barra_visual_panel.offset_bottom = barra_visual_panel.offset_top + 26.0
	if is_instance_valid(keyboard_node):
		if not keyboard_node.has_meta("base_offset_lr"):
			keyboard_node.set_meta("base_offset_lr", Vector2(keyboard_node.offset_left, keyboard_node.offset_right))
		var b: Vector2 = keyboard_node.get_meta("base_offset_lr")
		var left: float = SCREEN_GAP if flush else b.x
		keyboard_node.offset_left = left
		keyboard_node.offset_right = left + (b.y - b.x)

## Posiciona la barra superior Smart (Color, Efectos, Patrones, Vista previa, Zoom)
## a la izquierda, centro o derecha y sitúa el Logo en el lado contrario.
func _position_smart_visual_bar() -> void:
	var smart_pos := _smart_bar_pos()
	if is_instance_valid(barra_visual_panel):
		var bv_w: float = maxf(215.0, barra_visual_panel.get_combined_minimum_size().x)
		if smart_pos == "left":
			barra_visual_panel.anchor_left = 0.0
			barra_visual_panel.anchor_right = 0.0
			barra_visual_panel.offset_left = 24.0 + EDGE_GAP
			barra_visual_panel.offset_right = 24.0 + EDGE_GAP + bv_w
			barra_visual_panel.grow_horizontal = Control.GROW_DIRECTION_END
		elif smart_pos == "center":
			barra_visual_panel.anchor_left = 0.5
			barra_visual_panel.anchor_right = 0.5
			barra_visual_panel.offset_left = -bv_w * 0.5
			barra_visual_panel.offset_right = bv_w * 0.5
			barra_visual_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		else:
			barra_visual_panel.anchor_left = 1.0
			barra_visual_panel.anchor_right = 1.0
			barra_visual_panel.offset_right = -16.0
			barra_visual_panel.offset_left = -16.0 - bv_w
			barra_visual_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	if is_instance_valid(logo_node):
		if not logo_node.has_meta("default_logo_rect"):
			logo_node.set_meta("default_logo_rect", [
				logo_node.anchor_left, logo_node.anchor_right,
				logo_node.offset_left, logo_node.offset_right,
				logo_node.grow_horizontal
			])
		var ld: Array = logo_node.get_meta("default_logo_rect")
		var logo_w: float = maxf(48.0, logo_node.size.x if logo_node.size.x > 1.0 else absf(float(ld[3]) - float(ld[2])))
		if smart_pos == "left":
			logo_node.anchor_left = 1.0
			logo_node.anchor_right = 1.0
			logo_node.offset_right = -EDGE_GAP
			logo_node.offset_left = -EDGE_GAP - logo_w
			logo_node.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		else:
			logo_node.anchor_left = float(ld[0])
			logo_node.anchor_right = float(ld[1])
			logo_node.offset_left = float(ld[2])
			logo_node.offset_right = float(ld[3])
			logo_node.grow_horizontal = int(ld[4]) as Control.GrowDirection
	var par := get_parent()
	if is_instance_valid(par):
		for pname in ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW"]:
			var fp := par.find_child(pname, true, false) as Control
			if is_instance_valid(fp):
				_hook_smart_bar_panel(fp)
				if fp.visible and _ui_mode() == "smart":
					_place_under_bar(fp)

## MEMORIA: el lateral de un modo que ya no se usa (Modern ~1250 nodos, Pro
## ~1100) se libera RELEASE_AFTER s después de salir de él; al volver se crea
## otra vez (~0,3 s). Alternar de modo mientras se trabaja no lo destruye.
const RELEASE_AFTER := 180.0
var _release_timer: Timer = null

func _schedule_panel_release() -> void:
	if not _has_unused_panels():
		return
	if _release_timer == null:
		_release_timer = Timer.new()
		_release_timer.one_shot = true
		_release_timer.timeout.connect(release_unused_panels)
		add_child(_release_timer)
	if _release_timer.is_inside_tree():
		_release_timer.start(RELEASE_AFTER)

func _has_unused_panels() -> bool:
	var mode := _ui_mode()
	return (mode != "modern" and is_instance_valid(docked_inspector)) \
		or (mode != "professional" and is_instance_valid(pro_studio) and not _inspector_floating)

func release_unused_panels() -> void:
	if not _has_unused_panels():
		return
	if Input.is_anything_pressed():   # nunca a mitad de un gesto
		_release_timer.start(2.0)
		return
	var mode := _ui_mode()
	var tools: Control = null
	if is_instance_valid(layout_node):
		tools = layout_node.find_child("Herramientas", true, false) as Control
	var gone: Array[Control] = []
	if mode != "modern" and is_instance_valid(docked_inspector):
		gone.append(docked_inspector)
		docked_inspector = null
	if mode != "professional" and is_instance_valid(pro_studio) and not _inspector_floating:
		gone.append(pro_studio)
		pro_studio = null
	for p in gone:
		if p.has_method("release_tool_panels"):
			p.release_tool_panels(tools)   # los de herramienta son de todos los modos
		if p.get_parent():
			p.get_parent().remove_child(p)   # el nombre queda libre ya
		p.queue_free()
	if is_instance_valid(_right_resizer):
		_right_resizer.target = _right_panel()

## Crea el lateral de Pro la primera vez que hace falta.
func _ensure_pro_studio() -> void:
	if is_instance_valid(pro_studio):
		return
	var parent := get_parent()
	var scene := load("res://scenes/ui/pro/pro_studio.tscn") as PackedScene
	if parent == null or scene == null:
		return
	pro_studio = scene.instantiate() as Control
	pro_studio.name = "ProStudio"
	pro_studio.visible = false
	# Durante el montaje de main no se le pueden añadir hijos todavía.
	if parent.is_node_ready():
		parent.add_child(pro_studio)
	else:
		parent.add_child.call_deferred(pro_studio)

func apply_ui_mode(mode: String) -> void:
	_resolve_nodes()
	if mode == "professional":
		_ensure_pro_studio()
	elif mode == "modern" and not is_instance_valid(docked_inspector):
		var phases := get_tree().get_first_node_in_group(StartupPhases.GROUP) if is_inside_tree() else null
		if phases and phases.has_method("ensure") and get_parent().is_node_ready():
			docked_inspector = phases.ensure("DockedInspector")
	_store_defaults()
	_ensure_cad_panel_and_button()

	# Si estaba activo el modo Focus Canvas, restaurarlo
	if _focus_canvas_active:
		_focus_canvas_active = false
	# El lateral flotante de Pro vuelve a su sitio al salir de Pro.
	if _inspector_floating and mode != "professional":
		set_inspector_floating(false)

	match mode:
		"smart":
			_apply_smart_mode()
		"modern":
			_apply_modern_mode()
		"professional":
			_apply_professional_mode()
		_:
			_apply_smart_mode()
	# Cada modo tiene SUS paneles: al cambiar, los flotantes del modo anterior
	# se cierran (antes el selector de color de Smart seguía abierto en Pro,
	# tapado por la regla). Solo si el modo cambia de verdad.
	if _applied_mode != "" and _applied_mode != mode:
		_close_floating_panels()
	_applied_mode = mode
	_schedule_panel_release()
	_sync_edge_resizer.call_deferred()
	_ensure_right_resizer.call_deferred()

func _apply_smart_mode() -> void:
	# Smart Panel: Canvas First. Ocultar chrome de Modern UI y Docked Inspector
	_set_modern_ui_visible(false)
	
	if is_instance_valid(docked_inspector):
		docked_inspector.visible = false

	if is_instance_valid(pro_studio):
		pro_studio.visible = false
	if is_instance_valid(pro_top_bar):
		pro_top_bar.visible = false
	if is_instance_valid(pro_context_bar):
		pro_context_bar.visible = false
	if is_instance_valid(pro_status_bar):
		pro_status_bar.visible = false
	
	var panel_side := _smart_panel_side()
	if is_instance_valid(barra_visual_panel):
		barra_visual_panel.visible = true
	if is_instance_valid(logo_node):
		logo_node.visible = true
	_position_smart_visual_bar()

	if is_instance_valid(keyboard_node):
		keyboard_node.visible = true

	if is_instance_valid(control2_node):
		control2_node.visible = true

	if is_instance_valid(windows_regla):
		windows_regla.offset_top = 0.0
		var regla_v = windows_regla.get_node_or_null("regla vertical") as Control
		if regla_v:
			regla_v.offset_left = 0.0
			regla_v.offset_right = 24.0
			regla_v.offset_top = 0.0
			regla_v.offset_bottom = 0.0
		var btn_settings = windows_regla.get_node_or_null("Button") as Control
		if btn_settings:
			btn_settings.offset_left = 0.0
			btn_settings.offset_right = 24.0
			btn_settings.offset_top = 0.0
			btn_settings.offset_bottom = 24.0
			btn_settings.custom_minimum_size = Vector2(24, 24)
			btn_settings.visible = true
			# Mismo icono de configuración (engranaje) que Modern y Pro.
			if btn_settings is Button:
				var tmi = get_node_or_null("/root/ThemeManager")
				var icol: Color = tmi.get_color(tmi.Slot.ICON_PRIMARY) if tmi else Color.WHITE
				(btn_settings as Button).icon = ProUIStyle.icon("res://icon/UI/settings.svg", icol, 16)
				(btn_settings as Button).expand_icon = false
				(btn_settings as Button).icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				(btn_settings as Button).vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
				(btn_settings as Button).tooltip_text = tr("Configuración")
				if windows_regla.has_method("_aplicar_estilo_tema"):
					windows_regla._aplicar_estilo_tema.call_deferred()
		var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
		if regla_h:
			regla_h.offset_left = 0.0
			regla_h.offset_right = 0.0
		if is_instance_valid(manager_windws_regla):
			manager_windws_regla.offset_left = 24.0
			manager_windws_regla.offset_top = 24.0

	# Restaurar Layout y su PanelContainer en Smart (solo izquierda o derecha)
	if is_instance_valid(layout_node) and _has_stored_defaults:
		layout_node.visible = true
		layout_node.anchor_top = _default_layout_anchor_top
		layout_node.anchor_bottom = _default_layout_anchor_bottom
		layout_node.offset_top = _default_layout_offset_top
		layout_node.offset_bottom = _default_layout_offset_bottom
		if panel_side == "left":
			layout_node.anchor_left = 0.0
			layout_node.anchor_right = 0.0
			layout_node.offset_left = 0.0
			layout_node.offset_right = 106.0
			layout_node.grow_horizontal = Control.GROW_DIRECTION_END
		else:
			layout_node.anchor_left = _default_layout_anchor_left
			layout_node.anchor_right = _default_layout_anchor_right
			layout_node.offset_left = _default_layout_offset_left
			layout_node.offset_right = _default_layout_offset_right
			layout_node.grow_horizontal = _default_layout_grow_horizontal as Control.GrowDirection

		var inner = layout_node.get_node_or_null("PanelContainer") as Control
		if inner:
			inner.anchor_top = _default_inner_anchor_top
			inner.anchor_bottom = _default_inner_anchor_bottom
			var smart_w := _saved_panel_width("smart")
			var panel_w: float = smart_w if smart_w > 0.0 else absf(_default_inner_offset_left - _default_inner_offset_right)
			if panel_side == "left":
				inner.anchor_left = 0.0
				inner.anchor_right = 0.0
				inner.offset_left = 24.0 + EDGE_GAP
				inner.offset_right = inner.offset_left + panel_w
				inner.grow_horizontal = Control.GROW_DIRECTION_END
			else:
				inner.anchor_left = _default_inner_anchor_left
				inner.anchor_right = _default_inner_anchor_right
				# 10 px de aire con el borde derecho de la ventana (antes tocaba)
				inner.offset_right = -EDGE_GAP
				inner.offset_left = inner.offset_right - panel_w
				inner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			inner.offset_top = _default_inner_offset_top
			inner.offset_bottom = _default_inner_offset_bottom
			inner.custom_minimum_size = _default_inner_min_size

			# Estilo de Capas en Smart mode con radio redondeado y color de tema reactivo
			var tm = get_node_or_null("/root/ThemeManager")
			var S = tm.Slot if tm else null
			var sb := StyleBoxFlat.new()
			if tm and S:
				sb.bg_color = tm.get_color(S.PANEL_SURFACE)
				sb.border_color = tm.get_color(S.BORDER)
			else:
				sb.bg_color = Color(0.98, 0.98, 0.99, 1.0)
			if _default_inner_stylebox is StyleBoxFlat:
				sb.corner_radius_top_left = (_default_inner_stylebox as StyleBoxFlat).corner_radius_top_left
				sb.corner_radius_top_right = (_default_inner_stylebox as StyleBoxFlat).corner_radius_top_right
				sb.corner_radius_bottom_right = (_default_inner_stylebox as StyleBoxFlat).corner_radius_bottom_right
				sb.corner_radius_bottom_left = (_default_inner_stylebox as StyleBoxFlat).corner_radius_bottom_left
			else:
				sb.set_corner_radius_all(10)
			sb.set_border_width_all(1)
			inner.add_theme_stylebox_override("panel", sb)

			var margin_container = inner.get_node_or_null("MarginContainer") as MarginContainer
			if margin_container and not _default_margin_container_margins.is_empty():
				margin_container.add_theme_constant_override("margin_left", _default_margin_container_margins.get("left", 10))
				margin_container.add_theme_constant_override("margin_right", _default_margin_container_margins.get("right", 10))
				margin_container.add_theme_constant_override("margin_top", _default_margin_container_margins.get("top", 10))
				margin_container.add_theme_constant_override("margin_bottom", _default_margin_container_margins.get("bottom", 10))

			# Restaurar radios y tema en el panel de LayersSystem
			var layers_panel = inner.find_child("Panel", true, false) as Panel
			if layers_panel:
				var lsb := StyleBoxFlat.new()
				if tm and S:
					lsb.bg_color = tm.get_color(S.PANEL_SURFACE)
					lsb.border_color = tm.get_color(S.BORDER)
				else:
					lsb.bg_color = Color(0.98, 0.98, 0.99, 1.0)
					lsb.border_color = Color(0.88, 0.88, 0.90, 1.0)
				lsb.set_corner_radius_all(14)
				lsb.set_border_width_all(0)
				layers_panel.add_theme_stylebox_override("panel", lsb)

			var tools = inner.find_child("Herramientas", true, false) as Control
			if tools:
				tools.visible = true
			var toggle_ctrl = inner.get_node_or_null("Control") as Control
			if toggle_ctrl:
				toggle_ctrl.visible = true
				_place_layers_gear(toggle_ctrl, panel_side == "left")
			_sync_smart_layers_drag(inner, true)

	_release_tool_panels()
	_update_toolbar_subpanels_direction(false)
	_theme_smart_floating_controls()
	_fit_smart_panel_height.call_deferred()

var _smart_drag_active: bool = false
var _smart_user_dragged: bool = false
var _smart_drag_offset: Vector2 = Vector2.ZERO

## Barra discreta superior para arrastrar libremente el panel Capas en modo Smart
## cuando el usuario activa la opción en Configuración.
func _sync_smart_layers_drag(inner: Control, in_smart: bool) -> void:
	if not is_instance_valid(inner):
		return
	var grip := inner.get_node_or_null("SmartLayersDragHandle") as Control
	var enabled := in_smart and _is_smart_layers_draggable()
	if not enabled:
		if is_instance_valid(grip):
			grip.visible = false
		_smart_drag_active = false
		_smart_user_dragged = false
		return
	if grip == null:
		grip = Panel.new()
		grip.name = "SmartLayersDragHandle"
		grip.mouse_filter = Control.MOUSE_FILTER_STOP
		grip.mouse_default_cursor_shape = Control.CURSOR_MOVE
		grip.tooltip_text = tr("Arrastra para mover el panel de Capas")
		grip.z_index = 20
		grip.set_anchors_preset(Control.PRESET_TOP_WIDE)
		grip.offset_left = 36.0
		grip.offset_right = -36.0
		grip.offset_top = 0.0
		grip.offset_bottom = 14.0
		var pill := ColorRect.new()
		pill.name = "GripPill"
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.set_anchors_preset(Control.PRESET_CENTER)
		pill.offset_left = -22.0
		pill.offset_right = 22.0
		pill.offset_top = -2.0
		pill.offset_bottom = 2.0
		grip.add_child(pill)
		grip.gui_input.connect(_on_smart_layers_drag_input.bind(inner))
		inner.add_child(grip)
	var empty_sb := StyleBoxEmpty.new()
	grip.add_theme_stylebox_override("panel", empty_sb)
	var tm := get_node_or_null("/root/ThemeManager")
	var pill_node := grip.get_node_or_null("GripPill") as ColorRect
	if pill_node:
		pill_node.color = tm.get_color(tm.Slot.BORDER_STRONG) if tm else Color(0.5, 0.5, 0.5, 0.6)
	grip.visible = true
	grip.move_to_front()

func _on_smart_layers_drag_input(event: InputEvent, inner: Control) -> void:
	if not is_instance_valid(inner) or not _is_smart_layers_draggable() or _ui_mode() != "smart":
		_smart_drag_active = false
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_smart_drag_active = true
			_smart_drag_offset = inner.get_global_mouse_position() - inner.global_position
		else:
			_smart_drag_active = false
			if is_instance_valid(layout_node):
				var tools := layout_node.find_child("Herramientas", true, false) as Control
				if is_instance_valid(tools):
					for sub_name in TOOL_PANEL_NAMES:
						var sp := tools.get_node_or_null(sub_name) as Control
						if is_instance_valid(sp) and sp.is_visible_in_tree():
							_align_subpanel.call_deferred(sp)
	elif event is InputEventMouseMotion and _smart_drag_active:
		var vp := get_viewport().get_visible_rect().size
		var target := inner.get_global_mouse_position() - _smart_drag_offset
		target.x = clampf(target.x, 24.0, maxf(24.0, vp.x - inner.size.x))
		target.y = clampf(target.y, 24.0, maxf(24.0, vp.y - minf(inner.size.y, 80.0)))
		inner.global_position = target
		_smart_user_dragged = true

## Smart mode: ajusta la altura del panel flotante de Capas+Herramientas y lo
## CENTRA VERTICALMENTE dentro del área libre entre la barra superior y el borde
## inferior (evitando que se corte o solape en cualquier resolución de pantalla).
func _fit_smart_panel_height() -> void:
	if is_inside_tree():
		await get_tree().process_frame
	var gui = get_node_or_null("/root/GlobalUI")
	if is_instance_valid(gui) and gui.get_ui_mode() != "smart":
		return
	if not is_instance_valid(layout_node):
		return
	var inner = layout_node.get_node_or_null("PanelContainer") as Control
	if inner == null:
		return
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	var top_limit := 74.0
	if is_instance_valid(barra_visual_panel) and barra_visual_panel.is_visible_in_tree():
		top_limit = maxf(top_limit, barra_visual_panel.get_global_rect().end.y + EDGE_GAP)
	if is_instance_valid(logo_node) and logo_node.is_visible_in_tree():
		top_limit = maxf(top_limit, logo_node.get_global_rect().end.y + EDGE_GAP)
	var bottom_limit := vp.y - EDGE_GAP
	if _smart_panel_side() == "left" and is_instance_valid(keyboard_node) and keyboard_node.is_visible_in_tree():
		bottom_limit = minf(bottom_limit, keyboard_node.get_global_rect().position.y - EDGE_GAP)
	var avail_h := maxf(260.0, bottom_limit - top_limit)

	var needed := _default_inner_min_size.y
	var tools = inner.find_child("Herramientas", true, false) as Control
	if tools and tools.visible:
		var bottom := tools.get_global_rect().end.y
		for c in tools.get_children():
			if c is Control and c.visible:
				bottom = maxf(bottom, (c as Control).get_global_rect().end.y)
		var margin_bottom := 0.0
		var mc = inner.get_node_or_null("MarginContainer") as MarginContainer
		if mc:
			margin_bottom = float(mc.get_theme_constant("margin_bottom"))
		var sb := inner.get_theme_stylebox("panel")
		if sb:
			margin_bottom += sb.get_margin(SIDE_BOTTOM)
		needed = maxf(needed, bottom - inner.global_position.y + margin_bottom)

	var target_h := clampf(needed, minf(260.0, avail_h), avail_h)
	var center_y := (top_limit + bottom_limit) * 0.5
	var top_global := clampf(center_y - target_h * 0.5, top_limit, maxf(top_limit, bottom_limit - target_h))
	var parent_top := layout_node.get_global_rect().position.y
	inner.custom_minimum_size.y = target_h
	inner.anchor_top = 0.0
	inner.anchor_bottom = 0.0
	inner.offset_top = top_global - parent_top
	inner.offset_bottom = inner.offset_top + target_h

func _apply_modern_mode() -> void:
	# Modern Panel: Figma UI3 style.
	# Activar Top Bar, Nav Rail, Bottom Toolbar y Docked Inspector
	_set_modern_ui_visible(true)

	if is_instance_valid(pro_studio):
		pro_studio.visible = false
	if is_instance_valid(pro_top_bar):
		pro_top_bar.visible = false
	if is_instance_valid(pro_context_bar):
		pro_context_bar.visible = false
	if is_instance_valid(pro_status_bar):
		pro_status_bar.visible = false

	if is_instance_valid(barra_visual_panel):
		barra_visual_panel.visible = false

	if is_instance_valid(logo_node):
		logo_node.visible = false

	# Ocultar widgets flotantes de Smart UI (ej. chip de teclado abajo a la izquierda)
	if is_instance_valid(keyboard_node):
		keyboard_node.visible = false

	if is_instance_valid(control2_node):
		control2_node.visible = false

	var mirrored := _is_mirrored()
	if is_instance_valid(docked_inspector):
		docked_inspector.visible = true
		if docked_inspector.has_method("set_density"):
			docked_inspector.set_density(false)
		var insp_w := right_dock_width("modern")
		if mirrored:
			docked_inspector.set_anchors_preset(Control.PRESET_LEFT_WIDE)
			docked_inspector.grow_horizontal = Control.GROW_DIRECTION_END
			docked_inspector.anchor_left = 0.0
			docked_inspector.anchor_right = 0.0
			docked_inspector.offset_left = 0.0
			docked_inspector.offset_right = insp_w
		else:
			docked_inspector.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
			docked_inspector.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			docked_inspector.anchor_left = 1.0
			docked_inspector.anchor_right = 1.0
			docked_inspector.offset_left = -insp_w
			docked_inspector.offset_right = 0.0
		docked_inspector.grow_vertical = Control.GROW_DIRECTION_BOTH
		docked_inspector.anchor_top = 0.0
		docked_inspector.anchor_bottom = 1.0
		docked_inspector.offset_top = 36.0 # Bajo la ModernTopBar
		docked_inspector.offset_bottom = 0.0

	# Ajustar regla para que acompañe dinámicamente al sidebar y no se solape
	if is_instance_valid(windows_regla):
		windows_regla.offset_top = 36.0
		_update_modern_rulers(true)

	# Mover Layout / Capas al lateral izquierdo (o derecho si está invertido para zurdos)
	if is_instance_valid(layout_node):
		layout_node.visible = true
		layout_node.anchor_top = 0.0
		layout_node.anchor_bottom = 1.0
		layout_node.offset_top = 36.0
		layout_node.offset_bottom = 0.0
		if mirrored:
			layout_node.anchor_left = 1.0
			layout_node.anchor_right = 1.0
			layout_node.offset_left = -MODERN_LEFT_W
			layout_node.offset_right = 0.0
			layout_node.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		else:
			layout_node.anchor_left = 0.0
			layout_node.anchor_right = 0.0
			layout_node.offset_left = 0.0
			layout_node.offset_right = MODERN_LEFT_W
			layout_node.grow_horizontal = Control.GROW_DIRECTION_END

		var inner = layout_node.get_node_or_null("PanelContainer") as Control
		if inner:
			inner.anchor_left = 0.0
			inner.anchor_right = 1.0
			inner.anchor_top = 0.0
			inner.anchor_bottom = 1.0
			inner.offset_left = 0.0
			inner.offset_right = 0.0
			inner.offset_top = 0.0
			inner.offset_bottom = 0.0
			inner.custom_minimum_size = Vector2(MODERN_LEFT_W, 0)

			# Capas en modo moderno: sin radios las esquinas (docking flat estilo Figma UI3)
			var sb := StyleBoxFlat.new()
			var tm = get_node_or_null("/root/ThemeManager")
			var S = tm.Slot if tm else null
			if tm and S:
				sb.bg_color = tm.get_color(S.PANEL_SURFACE)
				sb.border_color = tm.get_color(S.BORDER)
			else:
				sb.bg_color = Color(0.98, 0.98, 0.99, 1.0)
				sb.border_color = Color(0.88, 0.88, 0.90, 1.0)
			sb.set_corner_radius_all(0)
			sb.border_width_right = 0 if mirrored else 1
			sb.border_width_left = 1 if mirrored else 0
			sb.border_width_top = 0
			sb.border_width_bottom = 0
			sb.content_margin_left = 0
			sb.content_margin_right = 0
			sb.content_margin_top = 0
			sb.content_margin_bottom = 0
			inner.add_theme_stylebox_override("panel", sb)

			var margin_container = inner.get_node_or_null("MarginContainer") as MarginContainer
			if margin_container:
				margin_container.add_theme_constant_override("margin_left", 6)
				margin_container.add_theme_constant_override("margin_right", 6)
				margin_container.add_theme_constant_override("margin_top", 6)
				margin_container.add_theme_constant_override("margin_bottom", 6)

			# Quitar radios y aplicar tema en el panel interno de capas
			var layers_panel = inner.find_child("Panel", true, false) as Panel
			if layers_panel:
				var lsb := StyleBoxFlat.new()
				if tm and S:
					lsb.bg_color = tm.get_color(S.PANEL_SURFACE)
					lsb.border_color = tm.get_color(S.BORDER)
				else:
					lsb.bg_color = Color(0.98, 0.98, 0.99, 1.0)
					lsb.border_color = Color(0.88, 0.88, 0.90, 1.0)
				lsb.set_corner_radius_all(0)
				lsb.set_border_width_all(0)
				layers_panel.add_theme_stylebox_override("panel", lsb)

			# Modern: UNA sola barra de herramientas, la inferior. La columna
			# vertical de Smart duplicaba las mismas herramientas a la
			# izquierda (pedido del usuario: "hay dos barras… izquierda
			# quitarlo"). Sus paneles se acoplan en el inspector igualmente.
			var tools = inner.find_child("Herramientas", true, false) as Control
			if tools:
				tools.visible = false
			# Ocultar boton flotante de toggle original
			# ⚙ Ajustes de Capas: antes se ocultaba en Modern/Pro (sin forma de
			# llegar a ellos). Ahora arriba a la derecha del panel, y la
			# ventanita se abre hacia el lienzo.
			var toggle_ctrl = inner.get_node_or_null("Control") as Control
			if toggle_ctrl:
				toggle_ctrl.visible = true
				_place_layers_gear(toggle_ctrl, not mirrored)
			_sync_smart_layers_drag(inner, false)

	_ensure_tool_panels_hosted()
	# El inspector se crea en la fase 2: reintentar tras el frame por si aún no existe.
	_ensure_tool_panels_hosted.call_deferred()
	_update_toolbar_subpanels_direction(false, true)
	# ancho real de la barra (contenido) y reglas a su lado
	set_left_dock_width.call_deferred(-1.0)

func _apply_professional_mode() -> void:
	# Professional Panel: dense docked panels under a compact full-width top bar.
	# Ocultar la barra inferior de Modern UI
	_set_modern_ui_visible(false)

	if is_instance_valid(barra_visual_panel):
		barra_visual_panel.visible = false

	# The top bar replaces the floating logo in this mode
	if is_instance_valid(logo_node):
		logo_node.visible = false

	var pro_h := pro_top_bar_height()
	var chrome_top := pro_chrome_top()
	if is_instance_valid(pro_top_bar):
		pro_top_bar.visible = true
		pro_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		pro_top_bar.offset_left = 0.0
		pro_top_bar.offset_right = 0.0
		pro_top_bar.offset_top = 0.0
		pro_top_bar.offset_bottom = pro_h
		pro_top_bar.move_to_front()

	if is_instance_valid(pro_context_bar):
		pro_context_bar.visible = true
		pro_context_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		pro_context_bar.offset_left = 0.0
		pro_context_bar.offset_right = 0.0
		pro_context_bar.offset_top = pro_h
		pro_context_bar.offset_bottom = chrome_top
		pro_context_bar.move_to_front()

	if is_instance_valid(pro_status_bar):
		pro_status_bar.visible = true
		pro_status_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		pro_status_bar.offset_left = 0.0
		pro_status_bar.offset_right = 0.0
		pro_status_bar.offset_top = -PRO_STATUS_H
		pro_status_bar.offset_bottom = 0.0
		pro_status_bar.move_to_front()

	if is_instance_valid(keyboard_node):
		keyboard_node.visible = false

	if is_instance_valid(control2_node):
		control2_node.visible = false

	var mirrored := _is_mirrored()
	var studio_w: float = right_dock_width("professional")
	if is_instance_valid(windows_regla):
		windows_regla.offset_top = chrome_top
		windows_regla.offset_bottom = -PRO_STATUS_H
		var left_x: float = (studio_w if (is_instance_valid(pro_studio) and not _inspector_floating) else 0.0) if mirrored else PRO_LEFT_W
		var regla_v = windows_regla.get_node_or_null("regla vertical") as Control
		if regla_v:
			regla_v.offset_left = left_x
			regla_v.offset_right = left_x + 24.0
			regla_v.offset_top = 24.0
			regla_v.offset_bottom = 0.0
		var btn_settings = windows_regla.get_node_or_null("Button") as Control
		if btn_settings:
			btn_settings.offset_left = left_x
			btn_settings.offset_right = left_x + 24.0
			btn_settings.offset_top = 0.0
			btn_settings.offset_bottom = 24.0
			btn_settings.custom_minimum_size = Vector2(24, 24)
			# Settings are reached from the top bar in this mode
			btn_settings.visible = false
		var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
		if regla_h:
			regla_h.offset_left = left_x + 24.0
			var right_offset: float = -PRO_LEFT_W if mirrored else (-studio_w if is_instance_valid(pro_studio) and not _inspector_floating else 0.0)
			regla_h.offset_right = right_offset
		if windows_regla.has_method("_aplicar_estilo_tema"):
			windows_regla._aplicar_estilo_tema()

	# Ocultar inspector de Modern UI
	if is_instance_valid(docked_inspector):
		docked_inspector.visible = false

	# Activar ProStudio (derecha en estándar, izquierda si está invertido para zurdos)
	if is_instance_valid(pro_studio) and not _inspector_floating:
		pro_studio.visible = true
		if mirrored:
			pro_studio.set_anchors_preset(Control.PRESET_LEFT_WIDE)
			pro_studio.grow_horizontal = Control.GROW_DIRECTION_END
			pro_studio.anchor_left = 0.0
			pro_studio.anchor_right = 0.0
			pro_studio.offset_left = 0.0
			pro_studio.offset_right = studio_w
		else:
			pro_studio.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
			pro_studio.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			pro_studio.anchor_left = 1.0
			pro_studio.anchor_right = 1.0
			pro_studio.offset_left = -studio_w
			pro_studio.offset_right = 0.0
		pro_studio.grow_vertical = Control.GROW_DIRECTION_BOTH
		pro_studio.anchor_top = 0.0
		pro_studio.anchor_bottom = 1.0
		pro_studio.custom_minimum_size.x = studio_w
		pro_studio.offset_top = chrome_top
		pro_studio.offset_bottom = -PRO_STATUS_H

	# Barra de herramientas y capas acopladas (izquierda en estándar, derecha en invertido)
	if is_instance_valid(layout_node):
		layout_node.visible = true
		layout_node.anchor_top = 0.0
		layout_node.anchor_bottom = 1.0
		layout_node.offset_top = chrome_top
		layout_node.offset_bottom = -PRO_STATUS_H
		if mirrored:
			layout_node.anchor_left = 1.0
			layout_node.anchor_right = 1.0
			layout_node.offset_left = -PRO_LEFT_W
			layout_node.offset_right = 0.0
			layout_node.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		else:
			layout_node.anchor_left = 0.0
			layout_node.anchor_right = 0.0
			layout_node.offset_left = 0.0
			layout_node.offset_right = PRO_LEFT_W
			layout_node.grow_horizontal = Control.GROW_DIRECTION_END

		var inner = layout_node.get_node_or_null("PanelContainer") as Control
		if inner:
			inner.anchor_left = 0.0
			inner.anchor_right = 1.0
			inner.anchor_top = 0.0
			inner.anchor_bottom = 1.0
			inner.offset_left = 0.0
			inner.offset_right = 0.0
			inner.offset_top = 0.0
			inner.offset_bottom = 0.0
			inner.custom_minimum_size = Vector2(PRO_LEFT_W, 0)

			# Same flat PANEL_BG as the Studio and top bar so the chrome reads as one frame
			var sb := StyleBoxFlat.new()
			var tm = get_node_or_null("/root/ThemeManager")
			var S = tm.Slot if tm else null
			if tm and S:
				sb.bg_color = tm.get_color(S.PANEL_BG)
				sb.border_color = tm.get_color(S.BORDER)
			else:
				sb.bg_color = Color(0.14, 0.14, 0.16, 1.0)
				sb.border_color = Color(0.24, 0.24, 0.26, 1.0)
			sb.set_corner_radius_all(0)
			sb.border_width_right = 0 if mirrored else 1
			sb.border_width_left = 1 if mirrored else 0
			sb.border_width_top = 0
			sb.border_width_bottom = 0
			sb.content_margin_left = 0
			sb.content_margin_right = 0
			sb.content_margin_top = 0
			sb.content_margin_bottom = 0
			inner.add_theme_stylebox_override("panel", sb)

			# Tight margins: tools column + layers list must fit the docked width
			var margin_container = inner.get_node_or_null("MarginContainer") as MarginContainer
			if margin_container:
				for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
					margin_container.add_theme_constant_override(side, 4)

			var layers_panel = inner.find_child("Panel", true, false) as Panel
			if layers_panel:
				var lsb := StyleBoxFlat.new()
				if tm and S:
					lsb.bg_color = tm.get_color(S.PANEL_SURFACE)
					lsb.border_color = tm.get_color(S.BORDER)
				else:
					lsb.bg_color = Color(0.14, 0.14, 0.16, 1.0)
					lsb.border_color = Color(0.24, 0.24, 0.26, 1.0)
				lsb.set_corner_radius_all(0)
				lsb.set_border_width_all(0)
				layers_panel.add_theme_stylebox_override("panel", lsb)

			var tools = inner.find_child("Herramientas", true, false) as Control
			if tools:
				tools.visible = true
			# ⚙ Ajustes de Capas: antes se ocultaba en Modern/Pro (sin forma de
			# llegar a ellos). Ahora arriba a la derecha del panel, y la
			# ventanita se abre hacia el lienzo.
			var toggle_ctrl = inner.get_node_or_null("Control") as Control
			if toggle_ctrl:
				toggle_ctrl.visible = true
				_place_layers_gear(toggle_ctrl, not mirrored)
			_sync_smart_layers_drag(inner, false)

	# En modo Pro los paneles de herramienta flotan a la izquierda junto a Capas
	# (como Affinity), sin meterse en ProStudio a la derecha (eso queda solo en Modern).
	_release_tool_panels()
	_update_toolbar_subpanels_direction(true)
	# ancho real de la barra (contenido) y reglas a su lado
	set_left_dock_width.call_deferred(-1.0)

func _update_toolbar_subpanels_direction(is_pro: bool, is_modern: bool = false) -> void:
	if not is_instance_valid(layout_node):
		return
	var tools = layout_node.find_child("Herramientas", true, false) as Control
	if not is_instance_valid(tools):
		return

	var is_docked_left: bool = ((is_pro or is_modern) and not _is_mirrored()) or (not is_pro and not is_modern and _smart_panel_side() == "left")
	var left_base: float = (PRO_LEFT_W + 5.0) if is_pro else ((MODERN_LEFT_W + 5.0) if is_modern else 330.0)

	var poly = tools.get_node_or_null("polygon") as Control
	if is_instance_valid(poly):
		poly.z_index = 100
		if is_docked_left:
			poly.offset_left = left_base
			poly.offset_right = left_base + 296.0
		else:
			poly.offset_left = -325.0
			poly.offset_right = -29.0

	var txt = tools.get_node_or_null("text") as Control
	if is_instance_valid(txt):
		_ensure_text_table_button(txt)
		txt.z_index = 100
		if is_docked_left:
			txt.offset_left = left_base
			txt.offset_right = left_base + 310.0
		else:
			txt.offset_left = -325.0
			txt.offset_right = -15.0

	var sel = tools.get_node_or_null("Selector") as Control
	if is_instance_valid(sel):
		sel.z_index = 100
		if is_docked_left:
			sel.offset_left = left_base
			sel.offset_right = left_base + 300.0
		else:
			sel.offset_left = -315.0
			sel.offset_right = -27.0

	var bez = tools.get_node_or_null("bezier") as Control
	if is_instance_valid(bez):
		bez.z_index = 100
		if is_docked_left:
			bez.offset_left = left_base
			bez.offset_right = left_base + 310.0
		else:
			bez.offset_left = -325.0
			bez.offset_right = -15.0

	for pname in ["brush", "light", "blend", "repeat", "layout", "table", "model3d", "mesh", "smartfill", "cad", "artboard"]:
		var bru = tools.get_node_or_null(pname) as Control
		if is_instance_valid(bru):
			bru.z_index = 100
			if is_docked_left:
				bru.offset_left = left_base
				bru.offset_right = left_base + 310.0
			else:
				bru.offset_left = -325.0
				bru.offset_right = -15.0

	# Ajuste final con la geometría REAL: cada subpanel queda a EDGE_GAP del
	# borde exterior del panel de capas (antes: polígonos pegado, texto a 4
	# px, selector a 27…), también cada vez que se abre.
	for sub_name in ["polygon", "text", "Selector", "bezier", "brush", "light", "blend", "repeat", "layout", "table", "model3d", "mesh", "smartfill", "cad", "artboard"]:
		var sp = tools.get_node_or_null(sub_name) as Control
		if is_instance_valid(sp):
			_hook_tool_panel_exclusivity(sp)
			if not sp.visibility_changed.is_connected(_align_subpanel):
				sp.visibility_changed.connect(_align_subpanel.bind(sp))
			if sp.visible:
				_align_subpanel.call_deferred(sp)

var _switching_tool_panel := false

## Garantiza exclusividad total entre paneles de la barra de herramientas
## (Smart, Modern y Pro): abrir CUALQUIER panel (Bézier, CAD, 3D, Polígonos,
## Pincel, Texto…) cierra automáticamente cualquier otro panel de herramienta
## que estuviera abierto, sin importar qué botón o señal lo abrió.
func _hook_tool_panel_exclusivity(sp: Control) -> void:
	if not is_instance_valid(sp):
		return
	if not sp.visibility_changed.is_connected(_on_tool_panel_exclusivity):
		sp.visibility_changed.connect(_on_tool_panel_exclusivity.bind(sp))

func _on_tool_panel_exclusivity(sp: Control) -> void:
	if _switching_tool_panel or not is_instance_valid(sp) or not sp.visible:
		return
	_switching_tool_panel = true
	var tools: Control = layout_node.find_child("Herramientas", true, false) as Control if is_instance_valid(layout_node) else null
	for n in TOOL_PANEL_NAMES:
		var other := _get_tool_panel(n)
		if other == null and is_instance_valid(tools):
			other = tools.get_node_or_null(n) as Control
		if is_instance_valid(other) and other != sp and other.visible:
			other.visible = false
	_switching_tool_panel = false
	if not _is_docked_tool_panel(sp):
		if _tool_panel_host() != null:
			_dock_when_open.call_deferred(sp)
			return
		sp.z_index = 100
		sp.move_to_front()
		_align_subpanel.call_deferred(sp)

## Coloca un subpanel de herramientas a EDGE_GAP del panel de capas: a su
## izquierda en Smart (flotante a la derecha), a su derecha si está acoplado.
func _align_subpanel(sp: Control) -> void:
	if not is_instance_valid(sp) or not sp.is_visible_in_tree() or not is_instance_valid(layout_node):
		return
	await get_tree().process_frame   # tamaño final ya calculado
	if not is_instance_valid(sp) or _is_docked_tool_panel(sp):
		return
	var frame := layout_node.get_node_or_null("PanelContainer") as Control
	if frame == null:
		return
	var fr := frame.get_global_rect()
	var r := sp.get_global_rect()
	var docked_left := frame.get_global_rect().position.x < get_viewport().get_visible_rect().size.x * 0.5
	var ruler_w := 0.0
	if docked_left and is_instance_valid(windows_regla):
		var rv := windows_regla.get_node_or_null("regla vertical") as Control
		if rv and rv.is_visible_in_tree():
			ruler_w = rv.get_global_rect().size.x
	# en Smart (árabe) layout_node no mide lo que su panel: manda el más ancho
	var dock_right := maxf(layout_node.get_global_rect().end.x, fr.end.x)
	var delta: float = (dock_right + ruler_w + EDGE_GAP - r.position.x) if docked_left else (fr.position.x - EDGE_GAP - r.end.x)
	if docked_left and sp.name == &"repeat":
		delta = _clear_of_selection(r, delta)
	if sp.is_layout_rtl():   # árabe: Godot refleja los márgenes y el panel se iba fuera de la pantalla
		delta = -delta
	if absf(delta) > 0.5:
		sp.offset_left += delta
		sp.offset_right += delta
	# Limitar también en vertical para que ningún subpanel quede tapado arriba o abajo
	var vp := get_viewport().get_visible_rect().size
	# arriba: a EDGE_GAP del borde REAL de la regla horizontal (antes «barra +
	# 28 px» = 92 y la regla acaba en 88: el panel quedaba pegado a 4 px)
	var top_min := 74.0
	if _ui_mode() != "smart":
		top_min = (pro_chrome_top() if _ui_mode() == "professional" else 36.0) + EDGE_GAP
		if is_instance_valid(windows_regla) and windows_regla.is_visible_in_tree():
			var rh := windows_regla.get_node_or_null("regla horizontal") as Control
			if rh and rh.is_visible_in_tree():
				top_min = maxf(top_min, rh.get_global_rect().end.y + EDGE_GAP)
	var bot_max := vp.y - (PRO_STATUS_H + EDGE_GAP if _ui_mode() == "professional" else EDGE_GAP)
	var dy := 0.0
	if r.end.y > bot_max:
		dy = bot_max - r.end.y
	if r.position.y + dy < top_min:
		dy = top_min - r.position.y
	if absf(dy) > 0.5:
		sp.offset_top += dy
		sp.offset_bottom += dy

## Pro: un panel que se abre SOLO al seleccionar no debe tapar lo seleccionado.
## Si junto a Capas lo tapa, va al borde derecho del lienzo (si ahí no lo tapa).
func _clear_of_selection(r: Rect2, delta: float) -> float:
	var ic := get_node_or_null("/root/InspectorCore")
	var sel: Array = ic.selection() if ic else []
	var mt = ic._mt if ic else null
	if sel.size() != 1 or not is_instance_valid(sel[0]) or mt == null:
		return delta
	var box: Rect2 = (sel[0] as Node2D).get_viewport().get_canvas_transform() * (mt._global_rect(sel[0]) as Rect2)
	box = box.grow(30.0)
	var edge := get_viewport().get_visible_rect().size.x
	if is_instance_valid(pro_studio) and pro_studio.is_visible_in_tree():
		edge = pro_studio.get_global_rect().position.x
	var right: float = edge - EDGE_GAP - r.end.x
	var here := Rect2(r.position + Vector2(delta, 0), r.size)
	var there := Rect2(r.position + Vector2(right, 0), r.size)
	return right if here.position.x < box.end.x and here.end.x > box.position.x and there.position.x >= box.end.x else delta

## Acoplado en el inspector (Modern/Pro): lo coloca su contenedor, no se mueve.
func _is_docked_tool_panel(sp: Control) -> bool:
	var p := sp.get_parent()
	return p != null and p.get_parent() is ToolPanelDock

## Botón ⚙ de Capas y su ventanita de ajustes. Smart: panel a la derecha de
## la pantalla → ⚙ arriba a la izquierda y ajustes hacia la izquierda.
## Modern/Pro: panel acoplado a la izquierda → ⚙ arriba a la derecha y
## ajustes abiertos hacia la derecha (sobre el lienzo).
func _place_layers_gear(ctrl: Control, docked_left: bool) -> void:
	# El contenedor nunca captura clics (solo aloja el ⚙ y sus ajustes); en
	# los modos acoplados ocupa el ancho del panel para anclar el ⚙ a la
	# derecha (con tamaño 0 el ⚙ quedaba fuera del panel).
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.size_flags_horizontal = Control.SIZE_FILL if docked_left else 0
	var gear := ctrl.get_node_or_null("Button") as Control
	var host := ctrl.get_node_or_null("Configuracion de Capas") as Control
	if gear:
		var a := 1.0 if docked_left else 0.0
		gear.anchor_left = a
		gear.anchor_right = a
		gear.offset_left = -31.0 if docked_left else 9.0
		gear.offset_right = -9.0 if docked_left else 31.0
		gear.offset_top = 9.0
		gear.offset_bottom = 31.0
	if host:
		_layers_settings_docked = docked_left
		# Smart: dentro del panel, como siempre. Modern / Pro: por ENCIMA de
		# todo y en el hueco libre (a la derecha de la regla vertical y bajo
		# la horizontal). Antes quedaba debajo de las reglas: la horizontal
		# tapaba el título y la vertical cortaba el borde izquierdo.
		host.top_level = docked_left
		host.z_index = 120 if docked_left else 0
		if not docked_left:
			host.anchor_left = 0.0
			host.anchor_right = 0.0
			host.offset_left = -394.0
			host.offset_right = host.offset_left + 379.0
			host.offset_top = -1.5
			host.offset_bottom = 304.5
		if not host.visibility_changed.is_connected(_place_layers_settings):
			host.visibility_changed.connect(_place_layers_settings.bind(host))
		_place_layers_settings(host)

var _layers_settings_docked := false

## Ventanita de Ajustes de Capas en Modern / Pro: en el hueco libre del lienzo.
func _place_layers_settings(host: Control) -> void:
	if not _layers_settings_docked or not is_instance_valid(host) or not host.visible:
		return
	var inner := layout_node.get_node_or_null("PanelContainer") as Control if is_instance_valid(layout_node) else null
	if inner == null:
		return
	var r := inner.get_global_rect()
	var ruler := 24.0
	var rv := windows_regla.get_node_or_null("regla vertical") as Control if is_instance_valid(windows_regla) else null
	if rv and rv.is_visible_in_tree():
		ruler = rv.get_global_rect().size.x
	host.size = Vector2(379.0, maxf(host.get_combined_minimum_size().y, 306.0))
	host.global_position = Vector2(r.end.x + ruler + EDGE_GAP, r.position.y + ruler + EDGE_GAP)
	host.move_to_front()

func _is_modern_mode_active() -> bool:
	var gui := get_node_or_null("/root/GlobalUI")
	return is_instance_valid(gui) and gui.get_ui_mode() == "modern"

## Modern: los paneles de herramienta de la columna Herramientas se acoplan en
## DockedInspector. En Pro y Smart flotan junto al panel de Capas (no en ProStudio).
func _tool_panel_host() -> Node:
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	if mode == "modern":
		return docked_inspector if is_instance_valid(docked_inspector) else null
	return null

## TABLA en el panel de Texto (pedido del usuario: «tabla en texto»; antes
## solo con clic derecho ▸ «Insertar tabla»). Botón creado aquí: las escenas
## .tscn no se editan a mano.
func _ensure_text_table_button(txt: Control) -> void:
	var grid := txt.find_child("GridContainer", true, false) as GridContainer
	if grid == null or grid.get_node_or_null("TableButton") != null:
		return
	# MISMO aspecto que «Texto» y «Párrafo» (icono + nombre, mismo estilo) y en
	# su misma fila; antes era un icono suelto, gris y sin texto
	# el estilo (como Texto / Párrafo) lo pone panel_paragraph._style_tool_buttons
	var b := Button.new()
	b.name = "TableButton"
	b.text = tr("Tabla")
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tr("Tabla: inserta una tabla en la página (doble clic en una celda para escribir)")
	grid.columns = 3
	b.pressed.connect(func() -> void:
		var host := get_tree().current_scene
		load("res://script_gdscript/ui/context_menu_actions.gd").execute("insert_table", host))
	grid.add_child(b)
	for n in txt.find_children("*", "", true, false):
		if n.has_method("_style_tool_buttons"):
			n._style_tool_buttons()
			break

## PANEL PATRONES (Smart): ventana flotante como la de Efectos y su botón en
## la barra de arriba, justo después del de Efectos. Creados aquí (las escenas
## .tscn no se editan a mano).

var _pattern_panel: Control = null

func _ensure_patterns_panel(bv: Node, main_root: Node) -> void:
	if not is_instance_valid(main_root):
		return
	var panel := main_root.find_child("panel__patterns", true, false) as Control
	if panel == null and is_instance_valid(_pattern_panel):
		panel = _pattern_panel   # creado y pendiente de entrar en el árbol
	if panel == null:
		panel = load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").new()
		panel.set("floating", true)
		panel.name = "panel__patterns"
		panel.visible = false
		panel.z_index = 10
		_hook_smart_bar_panel(panel)
		# mismo sitio y tamaño que el panel Efectos (arriba a la derecha)
		panel.anchor_left = 1.0
		panel.anchor_right = 1.0
		panel.offset_left = -336.0
		panel.offset_right = -16.0
		panel.offset_top = 66.0
		panel.offset_bottom = 66.0 + 560.0
		# diferido: esto corre mientras main monta a sus hijos (add_child
		# directo falla con «parent node is busy» y el panel quedaba fuera)
		# (solo si nadie lo ha añadido antes: abrirlo justo al arrancar lo
		# añadía dos veces → «already has a parent»)
		var mr := main_root
		(func() -> void:
			if is_instance_valid(panel) and panel.get_parent() == null and is_instance_valid(mr):
				mr.add_child(panel)).call_deferred()
		_pattern_panel = panel
	if not is_instance_valid(bv) or bv.get_node_or_null("ButtonPatterns") != null:
		return
	var fx_btn := bv.get_node_or_null("Button2") as Button
	if fx_btn == null:
		return
	# botón NUEVO con el mismo script (duplicar el de Efectos copiaba también
	# sus conexiones: abría Efectos a la vez)
	var b := Button.new()
	b.set_script(fx_btn.get_script())
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = fx_btn.custom_minimum_size
	b.tooltip_text = tr("Patterns")
	b.name = "ButtonPatterns"
	b.icon = load("res://icon/UI/pattern.svg")
	if "target_panel" in b:
		b.set("target_panel", panel)
	b.button_pressed = false
	bv.add_child(b)
	bv.move_child(b, fx_btn.get_index() + 1)

func _ensure_cad_panel_and_button() -> void:
	var tools := layout_node.find_child("Herramientas", true, false) as Control if is_instance_valid(layout_node) else null
	if not is_instance_valid(tools):
		return
	var cp := _get_tool_panel("cad")
	if cp == null:
		var CadScript = load("res://script_gdscript/ui/panel_cad.gd")
		if CadScript != null:
			cp = CadScript.new()
			cp.name = "cad"
			cp.visible = false
			cp.z_index = 100
			cp.offset_left = -325.0
			cp.offset_top = 21.0
			cp.offset_right = -15.0
			cp.offset_bottom = 420.0
			cp.custom_minimum_size = Vector2(280, 0)
			tools.add_child(cp)
			_tool_panels["cad"] = cp
	if is_instance_valid(cp):
		_hook_tool_panel_exclusivity(cp)
		if not cp.visibility_changed.is_connected(_align_subpanel):
			cp.visibility_changed.connect(_align_subpanel.bind(cp))
	# 0.3.3: Repetir (se abre al seleccionar una repetición) y Relleno
	# inteligente (con su herramienta)
	for it in [["repeat", "panel_repeat"], ["smartfill", "panel_smart_fill"]]:
		var rp := _get_tool_panel(it[0])
		if rp == null:
			rp = load("res://script_gdscript/ui/%s.gd" % it[1]).new()
			rp.name = it[0]
			rp.visible = false
			rp.z_index = 100
			rp.offset_left = -325.0
			rp.offset_top = 21.0
			rp.offset_right = -15.0
			rp.offset_bottom = 420.0
			tools.add_child(rp)
			_tool_panels[it[0]] = rp
		if is_instance_valid(rp):
			_hook_tool_panel_exclusivity(rp)
			if not rp.visibility_changed.is_connected(_align_subpanel):
				rp.visibility_changed.connect(_align_subpanel.bind(rp))
	# Panel dedicado para el botón Artboard (Mesa de trabajo + Diseño Responsivo)
	var ap := _get_tool_panel("artboard")
	if ap == null:
		var AbScript = load("res://script_gdscript/ui/panel_artboard.gd")
		if AbScript != null:
			ap = AbScript.new()
			ap.name = "artboard"
			ap.visible = false
			ap.z_index = 100
			ap.offset_left = -325.0
			ap.offset_top = 21.0
			ap.offset_right = -15.0
			ap.offset_bottom = 420.0
			ap.custom_minimum_size = Vector2(280, 0)
			tools.add_child(ap)
			_tool_panels["artboard"] = ap
	if is_instance_valid(ap):
		_hook_tool_panel_exclusivity(ap)
		if not ap.visibility_changed.is_connected(_align_subpanel):
			ap.visibility_changed.connect(_align_subpanel.bind(ap))
	# Añadir el botón CAD directamente en la barra vertical de herramientas
	# (`ToolbarContainer_button_tool`), usada tanto en Smart como en Pro!
	var tb := tools.find_child("ToolbarContainer_button_tool", true, false) as Container
	if not is_instance_valid(tb) or tb.get_node_or_null("button_toolcad") != null:
		return
	var ref_btn := tb.get_node_or_null("button_tool3d") as Button
	var bc := Button.new()
	bc.name = "button_toolcad"
	bc.toggle_mode = false
	bc.flat = true
	bc.focus_mode = Control.FOCUS_NONE
	bc.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bc.custom_minimum_size = ref_btn.custom_minimum_size if ref_btn != null else Vector2(34, 34)
	bc.tooltip_text = tr("CAD Paramétrico y Diseño Responsivo")
	var tm := get_node_or_null("/root/ThemeManager")
	var raw_cad: Texture2D = load("res://icon/UI/cad.svg") if ResourceLoader.exists("res://icon/UI/cad.svg") else null
	if raw_cad != null:
		bc.icon = tm.make_white_icon(raw_cad, 18) if (tm and tm.has_method("make_white_icon")) else raw_cad
	if tm != null and tm.has_method("style_button"):
		tm.style_button(bc, false, 6)
	bc.pressed.connect(func() -> void:
		var p_cad := _get_tool_panel("cad")
		if is_instance_valid(p_cad) and p_cad.visible:
			p_cad.visible = false
			return
		_prepare_tool_for_cad()
		var ge := get_node_or_null("/root/GlobalEvents")
		if is_instance_valid(ge) and ge.has_signal("request_tool_panel"):
			ge.emit_safe("request_tool_panel", "cad"))
	tb.add_child(bc)
	if ref_btn != null:
		tb.move_child(bc, mini(ref_btn.get_index() + 1, tb.get_child_count() - 1))

func _ensure_tool_panels_hosted() -> void:
	var host := _tool_panel_host()
	if host == null or not host.has_method("host_tool_panel"):
		return
	if not is_instance_valid(layout_node):
		return
	var tools := layout_node.find_child("Herramientas", true, false) as Control
	if not is_instance_valid(tools):
		return
	# Si estaban en el lateral del otro modo, volver primero a la columna.
	for other in [docked_inspector, pro_studio]:
		if is_instance_valid(other) and other != host and other.has_method("release_tool_panels"):
			other.release_tool_panels(tools)
	for panel_name in TOOL_PANEL_NAMES:
		var panel := tools.get_node_or_null(panel_name) as Control
		if is_instance_valid(panel):
			_tool_panels[panel_name] = panel
		else:
			panel = _get_tool_panel(panel_name)
		if is_instance_valid(panel):
			_hook_tool_panel_exclusivity(panel)
			# RENDIMIENTO: los ocultos se acoplan al abrirse (_dock_when_open).
			# Mover los 13 de golpe congelaba ~450 ms cada cambio de modo.
			if panel.visible:
				host.host_tool_panel(panel)

## Panel de herramienta recién abierto en Modern: al lateral, antes de que se
## dibuje el fotograma.
func _dock_when_open(sp: Control) -> void:
	var host := _tool_panel_host()
	if host and is_instance_valid(sp) and sp.visible and host.has_method("host_tool_panel"):
		host.host_tool_panel(sp)

## Al abrir el panel CAD, si la herramienta activa es de dibujo (Pluma Bézier,
## Pincel, Formas…), cambia limpiamente a Selección (o Nodos si hay un Bézier
## recién dibujado) para que el usuario pueda seleccionar y restringir sin
## dibujar trazos accidentales ni reabrir el panel Bézier.
func _prepare_tool_for_cad() -> void:
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	if not is_instance_valid(cv) or not ("current_tool" in cv) or not is_instance_valid(cv.current_tool):
		return
	var ct = cv.current_tool
	var cname: String = ct.get_class_name() if ct.has_method("get_class_name") else ""
	if cname == "MoveTool" or cname == "NodeSelectionTool":
		return
	if cv.has_method("switch_tool"):
		cv.switch_tool("select")

# ── Paneles flotantes de Smart también en Modern / Pro ──────────────────────
## Smart los abre desde su barra de arriba (color, efectos con Filtros /
## Vectorizar / Shader / Script, vista previa), el clic derecho (Tipografía)
## y el chip de abajo (exportar). Modern y Pro no tenían acceso a ellos.
## Pedido del usuario: "en modern y pro falta muchos: filtro, effects,
## script, vectorizar y texto completo... en smart ya tiene todos".

func _find_floating(panel_name: String) -> Control:
	var main := layout_node.get_parent() if is_instance_valid(layout_node) else null
	var p: Control = main.find_child(panel_name, true, false) as Control if main else null
	if p == null and panel_name == "panel__patterns" and main:
		# Modern / Pro lo abren con el botón de su barra: crearlo al pedirlo
		_ensure_patterns_panel(null, main)
		p = _pattern_panel if is_instance_valid(_pattern_panel) else null
		if p and p.get_parent() == null:
			main.add_child(p)   # aquí main ya no está ocupado
	if p == null:
		var phases := get_parent().get_node_or_null("StartupPhases") if get_parent() else null
		if phases and phases.has_method("ensure"):
			phases.ensure(panel_name)
			p = main.find_child(panel_name, true, false) as Control if main else null
	return p

## Abre (o cierra si ya está abierto) el panel `panel_name`.
func _on_request_floating_panel(panel_name: String) -> void:
	var p := _find_floating(panel_name)
	if p == null:
		return
	if p.visible:
		p.visible = false
		return
	p.visible = true
	_place_floating(p)
	p.move_to_front()

## Sitio libre de los modos acoplados: debajo de la barra superior y a la
## izquierda del lateral derecho (inspector de Modern / estudio de Pro).
func _docked_free_area() -> Rect2:
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	var top := 40.0
	var bottom := vp.y
	var left := 0.0
	var right := vp.x
	var bar: Control = modern_top_bar if mode == "modern" else pro_top_bar
	var side: Control = docked_inspector if mode == "modern" else pro_studio
	if is_instance_valid(bar) and bar.is_visible_in_tree():
		top = bar.get_global_rect().end.y
	if mode == "professional" and is_instance_valid(pro_context_bar) and pro_context_bar.is_visible_in_tree():
		top = maxf(top, pro_context_bar.get_global_rect().end.y)
	if is_instance_valid(windows_regla) and windows_regla.is_visible_in_tree():
		var rh := windows_regla.get_node_or_null("regla horizontal") as Control
		if rh and rh.is_visible_in_tree():
			top = maxf(top, rh.get_global_rect().end.y)
	if mode == "professional" and is_instance_valid(pro_status_bar) and pro_status_bar.is_visible_in_tree():
		bottom = minf(bottom, pro_status_bar.get_global_rect().position.y)
	if _is_mirrored():
		if is_instance_valid(side) and side.is_visible_in_tree():
			left = side.get_global_rect().end.x + 24.0
		if is_instance_valid(layout_node) and layout_node.is_visible_in_tree():
			right = layout_node.get_global_rect().position.x
	else:
		if is_instance_valid(side) and side.is_visible_in_tree():
			right = side.get_global_rect().position.x
		# a la izquierda: tras la columna de herramientas / Capas y la regla
		# vertical (un panel ancho como Exportar se metía debajo)
		if is_instance_valid(layout_node) and layout_node.is_visible_in_tree():
			left = maxf(left, layout_node.get_global_rect().end.x)
	if is_instance_valid(windows_regla) and windows_regla.is_visible_in_tree():
		var rv := windows_regla.get_node_or_null("regla vertical") as Control
		if rv and rv.is_visible_in_tree():
			var rvr := rv.get_global_rect()
			if _is_mirrored():
				right = minf(right, rvr.position.x)
			else:
				left = maxf(left, rvr.end.x)
	return Rect2(Vector2(left, top), Vector2(maxf(120.0, right - left), maxf(100.0, bottom - top)))

## Ventanitas que se colocan solas (Tamaño de página, Tonos del color…): en
## Modern / Pro las mete en el hueco libre, a EDGE_GAP de las reglas, la barra
## y el lateral (antes tapaban la regla o quedaban pegadas al lateral). `r` es
## el rectángulo global que el panel quiere ocupar; devuelve el corregido.
func fit_floating_rect(r: Rect2) -> Rect2:
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	if mode == "smart":
		return r
	var free := _docked_free_area().grow(-EDGE_GAP)
	var pos := r.position
	pos.x = clampf(pos.x, free.position.x, maxf(free.position.x, free.end.x - r.size.x))
	pos.y = clampf(pos.y, free.position.y, maxf(free.position.y, free.end.y - r.size.y))
	return Rect2(pos, r.size)

## Atajo para los paneles: corrige la posición global de `panel_rect` sin
## conocer al gestor (si no existe, no cambia nada).
static func fit_floating(node: Node, r: Rect2) -> Rect2:
	if node == null or not node.is_inside_tree():
		return r
	var m := node.get_tree().get_first_node_in_group("adaptive_ui_manager")
	return m.fit_floating_rect(r) if m != null else r

func _place_floating(p: Control) -> void:
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	if mode == "smart":
		_restore_floating(p)
		if String(p.name) in ["pickr_color_windows", "panel__effects", "panel__patterns"]:
			_place_under_bar(p)
		return
	if not p.has_meta("smart_layout"):
		p.set_meta("smart_layout", [p.anchor_left, p.anchor_top, p.anchor_right, p.anchor_bottom,
			p.offset_left, p.offset_top, p.offset_right, p.offset_bottom])
	var free := _docked_free_area()
	var vp := get_viewport().get_visible_rect().size
	var w := maxf(p.size.x, p.get_combined_minimum_size().x)
	# Paneles que en Smart se estiran (Exportar): en Modern / Pro, a lo ancho
	# del sitio libre como mucho; ninguno pasa del área libre (sin taparse con
	# las reglas, las herramientas o el lateral)
	var sl: Array = p.get_meta("smart_layout")
	if not is_equal_approx(float(sl[0]), float(sl[2])):
		w = maxf(p.get_combined_minimum_size().x, 640.0)
	w = minf(w, free.size.x - EDGE_GAP * 2.0)
	# crece hacia la IZQUIERDA desde el borde del lateral (si su mínimo es mayor
	# que lo pedido, no se reparte hacia los dos lados tapando el lateral)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var h := minf(maxf(float(p.get_meta("user_height", p.size.y)), p.get_combined_minimum_size().y), free.size.y - EDGE_GAP * 2.0)
	# Anclado a la DERECHA: el panel de efectos ensancha hacia la izquierda
	# con el borde derecho fijo (pestaña Shader), igual que en Smart.
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 0.0
	p.anchor_bottom = 0.0
	p.offset_right = -(vp.x - free.end.x) - EDGE_GAP
	p.offset_left = p.offset_right - w
	p.offset_top = free.position.y + EDGE_GAP
	p.offset_bottom = p.offset_top + h
	# Ajuste final con la geometría REAL en pantalla: el padre del panel no
	# siempre mide lo mismo que la ventana (quedaba a 9 px del lateral)
	_snap_floating_gap.call_deferred(p)

func _snap_floating_gap(p: Control) -> void:
	await get_tree().process_frame   # tamaño y posición finales ya calculados
	if not is_instance_valid(p) or not p.is_visible_in_tree() or _ui_mode() == "smart":
		return
	var free := _docked_free_area().grow(-EDGE_GAP)
	var r := p.get_global_rect()
	var dx := 0.0
	var dy := 0.0
	if r.end.x > free.end.x:
		dx = free.end.x - r.end.x
	elif r.position.x < free.position.x:
		dx = free.position.x - r.position.x
	# en vertical solo se sube / baja dentro del hueco (nunca fuera de él)
	if r.position.y < free.position.y:
		dy = free.position.y - r.position.y
	elif r.end.y > free.end.y:
		dy = maxf(free.end.y - r.end.y, free.position.y - r.position.y)
	dy = clampf(dy, -absf(r.size.y), absf(r.size.y)) if r.size.y < free.size.y + 1.0 else 0.0
	if absf(dx) > 0.25:
		p.offset_left += dx
		p.offset_right += dx
	if absf(dy) > 0.25:
		p.offset_top += dy
		p.offset_bottom += dy

func _restore_floating(p: Control) -> void:
	if not p.has_meta("smart_layout"):
		return
	var l: Array = p.get_meta("smart_layout")
	p.anchor_left = l[0]
	p.anchor_top = l[1]
	p.anchor_right = l[2]
	p.anchor_bottom = l[3]
	p.offset_left = l[4]
	p.offset_top = l[5]
	p.offset_right = l[6]
	p.offset_bottom = l[7]
	p.remove_meta("smart_layout")

## Al cambiar de modo: los paneles abiertos se recolocan; en Smart vuelven
## a su sitio de siempre.
var _applied_mode := ""

## Paneles flotantes que pertenecen a UN modo (no la ventana de Configuración,
## desde la que se cambia de modo).
const FLOATING_PANELS := ["pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW", "Panel_export"]

func _close_floating_panels() -> void:
	var main := layout_node.get_parent() if is_instance_valid(layout_node) else null
	if main == null:
		return
	var closed: Array = []
	for n in FLOATING_PANELS:
		var p: Control = main.find_child(n, true, false) as Control
		if p == null:
			continue
		p.visible = false
		_restore_floating(p)
		closed.append(p)
	# El panel del clic derecho de Smart (su "inspector" flotante).
	var tim: Control = tool_in_mouse if is_instance_valid(tool_in_mouse) else main.find_child("tool_in_Mouse", true, false) as Control
	if tim:
		var tgt = tim.get("target_node")
		if tgt is Control:
			(tgt as Control).visible = false
	# Los botones que los abrían dejan de verse pulsados.
	for b in main.find_children("*", "BaseButton", true, false):
		var t = b.get("target_panel") if "target_panel" in b else null
		if t is Control and t in closed and (b as BaseButton).toggle_mode:
			(b as BaseButton).set_pressed_no_signal(false)

## Paneles de herramienta por nombre. Se guardan al encontrarlos porque en
## Modern/Pro ya no cuelgan de la columna Herramientas (están en el lateral).
var _tool_panels: Dictionary = {}

func _get_tool_panel(panel_name: String) -> Control:
	var p: Control = _tool_panels.get(panel_name) as Control
	if is_instance_valid(p):
		return p
	if is_instance_valid(layout_node):
		var tools := layout_node.find_child("Herramientas", true, false) as Control
		if is_instance_valid(tools):
			p = tools.get_node_or_null(panel_name) as Control
	if is_instance_valid(p):
		_tool_panels[panel_name] = p
	return p

## Barra inferior de Modern: cada herramienta muestra SU panel en el
## lateral y oculta los demás (como Figma: una herramienta, unas opciones).
## Solo en Modern/Pro; en Smart los paneles los abren sus propios botones.
func _on_request_tool_panel(panel_name: String) -> void:
	if _tool_panel_host() == null:
		# Smart: los paneles viven en la columna «Herramientas»; el pedido deja
		# visible SOLO el pedido (antes no hacía nada y, p. ej., «Bézier y
		# nodos» se quedaba encima del panel Tabla).
		var tools: Control = layout_node.find_child("Herramientas", true, false) as Control if is_instance_valid(layout_node) else null
		if tools:
			for n in TOOL_PANEL_NAMES:
				var p := tools.get_node_or_null(n) as Control
				if is_instance_valid(p) and n != panel_name:
					p.visible = false
			var want := tools.get_node_or_null(panel_name) as Control
			if is_instance_valid(want):
				want.z_index = 100
				want.visible = true
				_align_subpanel.call_deferred(want)
		return
	_ensure_tool_panels_hosted()
	var asked := _get_tool_panel(panel_name)
	if is_instance_valid(asked):
		_tool_panel_host().host_tool_panel(asked)
	_switching_tool_panel = true
	for n in TOOL_PANEL_NAMES:
		var p := _get_tool_panel(n)
		if is_instance_valid(p):
			p.visible = (n == panel_name)
	_switching_tool_panel = false

## Devuelve los paneles acoplados a la columna Herramientas (Smart).
func _release_tool_panels() -> void:
	var tools: Control = null
	if is_instance_valid(layout_node):
		tools = layout_node.find_child("Herramientas", true, false) as Control
	for host in [docked_inspector, pro_studio]:
		if is_instance_valid(host) and host.has_method("release_tool_panels"):
			host.release_tool_panels(tools)

func _set_modern_ui_visible(show: bool) -> void:
	if is_instance_valid(modern_bottom_toolbar):
		modern_bottom_toolbar.visible = show
	if is_instance_valid(modern_top_bar):
		modern_top_bar.visible = show
	# The side rail was removed from Modern: settings live in the top bar and
	# the layers drawer is always docked.
	if is_instance_valid(modern_nav_rail):
		modern_nav_rail.visible = false

func _update_modern_rulers(sidebar_open: bool) -> void:
	if not is_instance_valid(windows_regla):
		return

	var mirrored := _is_mirrored()
	var left_x: float
	if mirrored:
		left_x = right_dock_width("modern") if (is_instance_valid(docked_inspector) and docked_inspector.visible) else 0.0
	else:
		left_x = MODERN_LEFT_W if sidebar_open else 0.0

	var regla_v = windows_regla.get_node_or_null("regla vertical") as Control
	if regla_v:
		regla_v.offset_left = left_x
		regla_v.offset_right = left_x + 24.0
		regla_v.offset_top = 24.0
		regla_v.offset_bottom = 0.0

	var btn_settings = windows_regla.get_node_or_null("Button") as Control
	if btn_settings:
		btn_settings.offset_left = left_x
		btn_settings.offset_right = left_x + 24.0
		btn_settings.offset_top = 0.0
		btn_settings.offset_bottom = 24.0
		btn_settings.custom_minimum_size = Vector2(24, 24)
		btn_settings.visible = false

	var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
	if regla_h:
		regla_h.offset_left = left_x + 24.0
		var right_offset: float = 0.0
		if mirrored:
			right_offset = -_current_panel_width() if sidebar_open else 0.0
		elif is_instance_valid(pro_studio) and pro_studio.visible and not _inspector_floating:
			right_offset = -right_dock_width("professional")
		elif is_instance_valid(docked_inspector) and docked_inspector.visible:
			right_offset = -right_dock_width("modern")
		regla_h.offset_right = right_offset

	if is_instance_valid(manager_windws_regla) and manager_windws_regla.visible:
		_position_settings_dialog()

	if windows_regla.has_method("_aplicar_estilo_tema"):
		windows_regla._aplicar_estilo_tema()
	if windows_regla.has_method("queue_redraw"):
		windows_regla.queue_redraw()
	if regla_v and regla_v.has_method("queue_redraw"):
		regla_v.queue_redraw()
	if regla_h and regla_h.has_method("queue_redraw"):
		regla_h.queue_redraw()

# ── Atajos Globales de Teclado (Ctrl + K y Tab) ──────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return

	# Si el foco esta en un editor de texto editable, no interceptar
	var viewport := get_viewport()
	if is_instance_valid(viewport):
		var focus_owner = viewport.gui_get_focus_owner()
		if focus_owner is LineEdit or focus_owner is TextEdit:
			return

	# Escape: Cerrar ventana de configuración si está abierta
	if event.keycode == KEY_ESCAPE:
		if is_instance_valid(manager_windws_regla) and manager_windws_regla.visible:
			if manager_windws_regla.has_method("close_settings"):
				manager_windws_regla.close_settings()
			else:
				manager_windws_regla.visible = false
			if is_instance_valid(viewport):
				viewport.set_input_as_handled()
			return

	# 1. Ctrl + K: Abrir/Cerrar Command Palette
	if event.keycode == KEY_K and (event.ctrl_pressed or event.meta_pressed):
		_toggle_command_palette()
		viewport.set_input_as_handled()
		return

	# 2. Tab: Alternar modo Focus Canvas (despejar interfaz)
	if event.keycode == KEY_TAB and not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed:
		_toggle_focus_canvas()
		viewport.set_input_as_handled()
		return

func _toggle_command_palette() -> void:
	if not is_instance_valid(command_palette):
		_resolve_nodes()
	if is_instance_valid(command_palette):
		if command_palette.visible:
			if command_palette.has_method("close_palette"):
				command_palette.close_palette()
			else:
				command_palette.visible = false
		else:
			if command_palette.has_method("open_palette"):
				command_palette.open_palette()
			else:
				command_palette.visible = true

func _toggle_focus_canvas() -> void:
	_resolve_nodes()
	_focus_canvas_active = !_focus_canvas_active

	var ui_elements := [
		docked_inspector,
		pro_studio,
		pro_top_bar,
		pro_context_bar,
		pro_status_bar,
		layout_node,
		modern_bottom_toolbar,
		modern_top_bar,
		modern_nav_rail,
		barra_visual_panel,
		logo_node,
		windows_regla,
		keyboard_node,
		control2_node,
		manager_windws_regla
	]

	if _focus_canvas_active:
		# Guardar visibilidad previa y ocultar todo
		_pre_focus_states.clear()
		for elem in ui_elements:
			if is_instance_valid(elem):
				_pre_focus_states[elem] = elem.visible
				elem.visible = false
	else:
		# Restaurar visibilidad previa
		for elem in ui_elements:
			if is_instance_valid(elem) and _pre_focus_states.has(elem):
				elem.visible = _pre_focus_states[elem]
		_pre_focus_states.clear()

func _theme_smart_floating_controls() -> void:
	var tm = get_node_or_null("/root/ThemeManager")
	if not tm:
		return
	var S = tm.Slot
	var surface_col: Color = tm.get_color(S.PANEL_SURFACE)
	var border_col: Color = tm.get_color(S.BORDER)
	var text_col: Color = tm.get_color(S.PANEL_TEXT)
	var icon_primary: Color = tm.get_color(S.ICON_PRIMARY)

	var input_hud: Node = null
	if is_instance_valid(keyboard_node):
		var huds := keyboard_node.find_children("", "InputHud", false, false)
		input_hud = huds[0] if not huds.is_empty() else null
	if is_instance_valid(input_hud) and input_hud.has_method("_apply_theme"):
		# The live input chip styles itself (key caps, drawn mouse, icons)
		input_hud._apply_theme()
	if is_instance_valid(keyboard_node) and not is_instance_valid(input_hud):
		var pc = keyboard_node.get_node_or_null("PanelContainer") as PanelContainer
		if pc:
			var ksb := StyleBoxFlat.new()
			ksb.bg_color = surface_col
			ksb.border_color = border_col
			ksb.set_border_width_all(1)
			ksb.set_corner_radius_all(13)
			ksb.shadow_color = Color(0, 0, 0, 0.2) if surface_col.get_luminance() < 0.5 else Color(0, 0, 0, 0.08)
			ksb.shadow_size = 6
			pc.add_theme_stylebox_override("panel", ksb)
		for lbl in keyboard_node.find_children("", "Label", true, false):
			(lbl as Label).add_theme_color_override("font_color", text_col)
		var k_hov := StyleBoxFlat.new()
		k_hov.bg_color = tm.get_color(S.BUTTON_HOVER)
		k_hov.set_corner_radius_all(6)
		var k_prs := StyleBoxFlat.new()
		k_prs.bg_color = tm.get_color(S.BUTTON_PRESSED)
		k_prs.set_corner_radius_all(6)
		for btn in keyboard_node.find_children("", "Button", true, false):
			var b := btn as Button
			if b.icon and tm.has_method("make_white_icon"):
				b.icon = tm.make_white_icon(b.icon, 16)
			b.modulate = Color.WHITE
			b.add_theme_color_override("icon_normal_color", icon_primary)
			b.add_theme_color_override("icon_hover_color", text_col)
			b.add_theme_color_override("icon_pressed_color", tm.get_color(S.ACCENT))
			b.add_theme_color_override("icon_focus_color", icon_primary)
			b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
			b.add_theme_stylebox_override("hover", k_hov)
			b.add_theme_stylebox_override("pressed", k_prs)
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	if is_instance_valid(keyboard_node):
		var panel_kb = keyboard_node.find_child("Panel_keyboard", true, false) as PanelContainer
		if panel_kb:
			var pkb_sb := StyleBoxFlat.new()
			pkb_sb.bg_color = surface_col
			pkb_sb.border_color = border_col
			pkb_sb.set_border_width_all(1)
			pkb_sb.set_corner_radius_all(12)
			pkb_sb.shadow_color = Color(0, 0, 0, 0.35) if surface_col.get_luminance() < 0.5 else Color(0, 0, 0, 0.12)
			pkb_sb.shadow_size = 16
			pkb_sb.shadow_offset = Vector2(0, 6)
			panel_kb.add_theme_stylebox_override("panel", pkb_sb)
			for le in panel_kb.find_children("", "LineEdit", true, false):
				var edit := le as LineEdit
				var le_sb := StyleBoxFlat.new()
				le_sb.bg_color = tm.get_color(S.INPUT_BG)
				le_sb.border_color = border_col
				le_sb.set_border_width_all(1)
				le_sb.set_corner_radius_all(6)
				le_sb.content_margin_left = 6
				le_sb.content_margin_right = 6
				edit.add_theme_stylebox_override("normal", le_sb)
				edit.add_theme_color_override("font_color", text_col)

	if is_instance_valid(barra_visual_panel):
		_setup_smart_zoom_controls()

		# Disposición compacta y minimalista (respeta Izquierda / Centro / Derecha)
		barra_visual_panel.custom_minimum_size = Vector2(0, 32)
		barra_visual_panel.offset_top = 34.0
		barra_visual_panel.offset_bottom = 60.0
		barra_visual_panel.z_index = 100
		_position_smart_visual_bar()
		apply_ruler_gap()

		var margin_container = barra_visual_panel.get_node_or_null("MarginContainer") as MarginContainer
		if margin_container:
			margin_container.add_theme_constant_override("margin_left", 6)
			margin_container.add_theme_constant_override("margin_right", 6)
			margin_container.add_theme_constant_override("margin_top", 2)
			margin_container.add_theme_constant_override("margin_bottom", 2)

		var bv = barra_visual_panel.find_child("BARRA_VISUAL", true, false) as BoxContainer
		if bv:
			bv.add_theme_constant_override("separation", 3)

		var bsb := StyleBoxFlat.new()
		bsb.bg_color = surface_col
		bsb.border_color = border_col
		bsb.set_border_width_all(1)
		bsb.set_corner_radius_all(13) # Altura 26px -> radio 13px = píldora suave
		bsb.shadow_color = Color(0, 0, 0, 0.25) if surface_col.get_luminance() < 0.5 else Color(0, 0, 0, 0.08)
		bsb.shadow_size = 6
		bsb.shadow_offset = Vector2(0, 2)
		barra_visual_panel.add_theme_stylebox_override("panel", bsb)

		var hov_sb := StyleBoxFlat.new()
		hov_sb.bg_color = tm.get_color(S.BUTTON_HOVER)
		hov_sb.set_corner_radius_all(4)

		var prs_sb := StyleBoxFlat.new()
		prs_sb.bg_color = tm.get_color(S.BUTTON_PRESSED)
		prs_sb.border_color = tm.get_color(S.ACCENT)
		prs_sb.set_border_width_all(1)
		prs_sb.set_corner_radius_all(4)

		var hov_prs_sb := StyleBoxFlat.new()
		hov_prs_sb.bg_color = tm.get_color(S.BUTTON_HOVER)
		hov_prs_sb.border_color = tm.get_color(S.ACCENT)
		hov_prs_sb.set_border_width_all(1)
		hov_prs_sb.set_corner_radius_all(4)

		# Botones visuales preexistentes (Color Picker, Efectos, Vista Previa)
		var btn_configs: Dictionary = {
			"Button": {
				"key": "Color Picker",
				"target_name": "pickr_color_windows",
			},
			"Button2": {
				"key": "Effects",
				"target_name": "panel__effects",
			},
			"BUTTON_PEWVIEW": {
				"key": "Preview",
				"target_name": "Panel_PREVIEW",
			},
			"ButtonPatterns": {
				"key": "Patterns",
				"target_name": "panel__patterns",
			}
		}

		var main_root = barra_visual_panel.get_parent()
		_ensure_patterns_panel(bv, main_root)
		for btn_name: String in btn_configs:
			var cfg: Dictionary = btn_configs[btn_name]
			var b = bv.get_node_or_null(btn_name) as Button if bv else null
			if b:
				b.toggle_mode = true
				b.set_meta("tooltip_key", cfg["key"])
				b.tooltip_text = tr(String(cfg["key"]))
				if "target_panel" in b and (b.target_panel == null or not is_instance_valid(b.target_panel)):
					if is_instance_valid(main_root):
						var target = main_root.find_child(String(cfg["target_name"]), true, false) as Control
						if is_instance_valid(target):
							b.target_panel = target
				if "target_panel" in b and is_instance_valid(b.target_panel):
					b.button_pressed = b.target_panel.visible
					_place_under_bar(b.target_panel)

				# Same visual size and centering for every icon in the bar
				b.custom_minimum_size = Vector2(26, 26)
				b.expand_icon = false
				b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
				b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				if b.icon and tm.has_method("make_white_icon"):
					b.icon = tm.make_white_icon(b.icon, 16)
				b.modulate = Color.WHITE
				b.add_theme_color_override("icon_normal_color", icon_primary)
				b.add_theme_color_override("icon_hover_color", text_col)
				b.add_theme_color_override("icon_pressed_color", tm.get_color(S.ACCENT))
				b.add_theme_color_override("icon_focus_color", icon_primary)
				b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
				b.add_theme_stylebox_override("hover", hov_sb)
				b.add_theme_stylebox_override("pressed", prs_sb)
				b.add_theme_stylebox_override("hover_pressed", hov_prs_sb)

		# Aplicar tema a Panel_PREVIEW si existe
		var prev_panel = main_root.find_child("Panel_PREVIEW", true, false) as Panel if is_instance_valid(main_root) else null
		if is_instance_valid(prev_panel):
			var psb := StyleBoxFlat.new()
			psb.bg_color = surface_col
			psb.border_color = border_col
			psb.set_border_width_all(1)
			psb.set_corner_radius_all(10)
			psb.shadow_color = Color(0, 0, 0, 0.2) if surface_col.get_luminance() < 0.5 else Color(0, 0, 0, 0.08)
			psb.shadow_size = 8
			prev_panel.add_theme_stylebox_override("panel", psb)
			for plbl in prev_panel.find_children("", "Label", true, false):
				(plbl as Label).add_theme_color_override("font_color", text_col)

		# Separador vertical
		var sep = bv.get_node_or_null("SmartZoomSep") as VSeparator if bv else null
		if sep:
			var sep_sb := StyleBoxFlat.new()
			sep_sb.bg_color = border_col
			sep_sb.border_width_left = 1
			sep_sb.border_color = border_col
			sep.add_theme_stylebox_override("separator", sep_sb)

		# Botones − y +
		var zoom_btns: Array[Button] = [_smart_btn_zoom_out, _smart_btn_zoom_in]
		for zbtn: Button in zoom_btns:
			if is_instance_valid(zbtn):
				zbtn.custom_minimum_size = Vector2(20, 20)
				zbtn.add_theme_color_override("font_color", text_col)
				zbtn.add_theme_color_override("font_hover_color", text_col)
				zbtn.add_theme_color_override("font_pressed_color", tm.get_color(S.ACCENT))
				zbtn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
				zbtn.add_theme_stylebox_override("hover", hov_sb)
				zbtn.add_theme_stylebox_override("pressed", prs_sb)

		# Etiqueta / chip del valor del zoom
		if is_instance_valid(_smart_lbl_zoom):
			_smart_lbl_zoom.custom_minimum_size = Vector2(38, 20)
			_smart_lbl_zoom.add_theme_color_override("font_color", text_col)
			var chip_bg: Color = tm.get_color(S.INPUT_BG) if S else Color(0.93, 0.93, 0.95, 0.8)
			var lsb := StyleBoxFlat.new()
			lsb.bg_color = chip_bg
			lsb.set_corner_radius_all(4)
			lsb.content_margin_left = 3
			lsb.content_margin_right = 3
			_smart_lbl_zoom.add_theme_stylebox_override("normal", lsb)

func _setup_smart_zoom_controls() -> void:
	if not is_instance_valid(barra_visual_panel):
		return
	var bv = barra_visual_panel.find_child("BARRA_VISUAL", true, false) as BoxContainer
	if not is_instance_valid(bv):
		return

	if bv.get_node_or_null("SmartZoomSep") != null:
		return

	var sep := VSeparator.new()
	sep.name = "SmartZoomSep"
	sep.custom_minimum_size = Vector2(4, 14)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bv.add_child(sep)

	var btn_out := Button.new()
	btn_out.name = "SmartZoomOut"
	btn_out.text = "−"
	btn_out.tooltip_text = tr("Reducir zoom")
	btn_out.set_meta("tooltip_key", "Reducir zoom")
	btn_out.custom_minimum_size = Vector2(20, 20)
	btn_out.focus_mode = Control.FOCUS_NONE
	btn_out.add_theme_font_size_override("font_size", 12)
	btn_out.pressed.connect(_on_smart_zoom_out_pressed)
	bv.add_child(btn_out)
	_smart_btn_zoom_out = btn_out

	var lbl := Label.new()
	lbl.name = "SmartZoomLabel"
	lbl.text = "100%"
	lbl.custom_minimum_size = Vector2(38, 20)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.tooltip_text = tr("Arrastra para hacer zoom · Doble clic: 100%")
	lbl.set_meta("tooltip_key", "Arrastra para hacer zoom · Doble clic: 100%")
	lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	lbl.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	lbl.gui_input.connect(_on_smart_zoom_label_gui_input)
	bv.add_child(lbl)
	_smart_lbl_zoom = lbl

	var btn_in := Button.new()
	btn_in.name = "SmartZoomIn"
	btn_in.text = "+"
	btn_in.tooltip_text = tr("Aumentar zoom")
	btn_in.set_meta("tooltip_key", "Aumentar zoom")
	btn_in.custom_minimum_size = Vector2(20, 20)
	btn_in.focus_mode = Control.FOCUS_NONE
	btn_in.add_theme_font_size_override("font_size", 12)
	btn_in.pressed.connect(_on_smart_zoom_in_pressed)
	bv.add_child(btn_in)
	_smart_btn_zoom_in = btn_in

func _find_smart_canvas():
	if is_instance_valid(_smart_cached_canvas):
		return _smart_cached_canvas
	if get_tree():
		_smart_cached_canvas = get_tree().get_first_node_in_group("_vectopen_canvas")
	return _smart_cached_canvas

func _on_smart_zoom_out_pressed() -> void:
	var c = _find_smart_canvas()
	if is_instance_valid(c):
		if c.has_method("zoom_at_point") and is_instance_valid(c.camera):
			c.zoom_at_point(0.8, c.camera.position)
		elif "zoom_percentage" in c:
			c.zoom_percentage = clampf(float(c.zoom_percentage) - 25.0, 10.0, 5000.0)
	_sync_smart_zoom_from_canvas()

func _on_smart_zoom_in_pressed() -> void:
	var c = _find_smart_canvas()
	if is_instance_valid(c):
		if c.has_method("zoom_at_point") and is_instance_valid(c.camera):
			c.zoom_at_point(1.25, c.camera.position)
		elif "zoom_percentage" in c:
			c.zoom_percentage = clampf(float(c.zoom_percentage) + 25.0, 10.0, 5000.0)
	_sync_smart_zoom_from_canvas()

var _smart_zoom_dragging: bool = false

## Same gesture as the Modern toolbar: double-click resets, drag zooms smoothly.
func _on_smart_zoom_label_gui_input(event: InputEvent) -> void:
	var c = _find_smart_canvas()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_smart_zoom_dragging = event.pressed and not event.double_click
		if event.double_click and is_instance_valid(c):
			if c.has_method("_reset_camera"):
				c._reset_camera()
			elif "zoom_percentage" in c:
				c.zoom_percentage = 100.0
			if is_instance_valid(_smart_lbl_zoom):
				_smart_lbl_zoom.text = "100%"
			_smart_last_synced_zoom = 100.0
	elif event is InputEventMouseMotion and _smart_zoom_dragging and is_instance_valid(c):
		var factor := exp(float(event.relative.x) * ModernBottomToolbar.ZOOM_DRAG_SENSITIVITY)
		if c.has_method("zoom_at_point") and "camera" in c and is_instance_valid(c.camera):
			c.zoom_at_point(factor, c.camera.position)
		elif "zoom_percentage" in c:
			c.zoom_percentage = clampf(c.zoom_percentage * factor, 10.0, 5000.0)

func _sync_smart_zoom_from_canvas() -> void:
	if not is_instance_valid(_smart_lbl_zoom) or not is_instance_valid(barra_visual_panel) or not barra_visual_panel.visible:
		return
	var c = _find_smart_canvas()
	if is_instance_valid(c) and "zoom_percentage" in c:
		var cur: float = roundf(float(c.zoom_percentage))
		if cur != _smart_last_synced_zoom:
			_smart_last_synced_zoom = cur
			_smart_lbl_zoom.text = "%d%%" % int(cur)

func is_focus_canvas_active() -> bool:
	return _focus_canvas_active

## Modos con la barra de capas ACOPLADA a la izquierda (Modern, Professional):
## cambia su ancho y mueve las reglas con ella, para que el lienzo ocupe el
## hueco (botón carpeta: ocultar el contenido del panel). w < 0 = ancho normal.
# ── Ancho del panel de Capas arrastrando su borde ───────────────────────────
## Smart: borde IZQUIERDO (el panel está a la derecha de la pantalla).
## Modern / Pro: borde DERECHO, entre el panel y la regla (la regla y el
## lienzo se apartan, como al plegar Capas). Se guarda por modo.
const PANEL_MIN_W := {"smart": 300.0, "modern": 220.0, "professional": 240.0}
const PANEL_MAX_W := 640.0
var _edge_resizer: Control = null

func _saved_panel_width(mode: String) -> float:
	var LS = load("res://script_gdscript/ui/panels/layers_settings.gd")
	var cfg := ConfigFile.new()
	cfg.load(LS.CFG)
	return float(cfg.get_value("panel", "width_" + mode, 0.0))

func _ensure_edge_resizer() -> void:
	if is_instance_valid(_edge_resizer) or not is_instance_valid(layout_node):
		return
	var host := layout_node.get_parent()
	if host == null:
		return
	_edge_resizer = load("res://script_gdscript/ui/components/panel_edge_resizer.gd").new()
	_edge_resizer.name = "LayersEdgeResizer"
	host.add_child(_edge_resizer)
	_edge_resizer.dragged.connect(_on_panel_edge_dragged)
	_edge_resizer.released.connect(_on_panel_edge_released)
	_sync_edge_resizer()

## Qué borde y de qué panel, según el modo y si está invertido (zurdo).
func _sync_edge_resizer() -> void:
	if not is_instance_valid(_edge_resizer) or not is_instance_valid(layout_node):
		return
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	_edge_resizer.target = layout_node.get_node_or_null("PanelContainer") as Control
	if mode == "smart":
		_edge_resizer.edge_left = _smart_panel_side() == "right"
	else:
		_edge_resizer.edge_left = _is_mirrored()
	_edge_resizer.get_parent().move_child(_edge_resizer, -1)

func _current_panel_width() -> float:
	var inner := layout_node.get_node_or_null("PanelContainer") as Control if is_instance_valid(layout_node) else null
	return inner.size.x if inner else 0.0

func _on_panel_edge_dragged(dx: float) -> void:
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	var inner := layout_node.get_node_or_null("PanelContainer") as Control
	if inner == null:
		return
	var lo: float = PANEL_MIN_W.get(mode, 240.0)
	if mode == "smart":
		var sside := _smart_panel_side()
		if sside == "left":
			var w_l := clampf(inner.size.x + dx, lo, PANEL_MAX_W)
			inner.offset_right = inner.offset_left + w_l
		else:
			# Borde izquierdo: hacia la izquierda = más ancho.
			var w := clampf(inner.size.x - dx, lo, PANEL_MAX_W)
			inner.offset_left = inner.offset_right - w
	else:
		var delta_w := -dx if _is_mirrored() else dx
		var w2 := clampf(inner.size.x + delta_w, lo, PANEL_MAX_W)
		set_left_dock_width(w2)
		var host := layout_node.find_child("Configuracion de Capas", true, false) as Control
		if host and host.visible:
			_place_layers_settings.call_deferred(host)

func _on_panel_edge_released() -> void:
	var gui := get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if is_instance_valid(gui) else "smart"
	var LS = load("res://script_gdscript/ui/panels/layers_settings.gd")
	LS.save_value("width_" + mode, roundf(_current_panel_width()))

func set_left_dock_width(w: float) -> void:
	var gui = get_node_or_null("/root/GlobalUI")
	var mode: String = gui.get_ui_mode() if gui and gui.has_method("get_ui_mode") else "smart"
	if mode == "smart" or not is_instance_valid(layout_node):
		return
	var mirrored := _is_mirrored()
	var full: float = PRO_LEFT_W if mode == "professional" else MODERN_LEFT_W
	# Ancho elegido por el usuario arrastrando el borde (si lo hay).
	var saved := _saved_panel_width(mode)
	if saved > 0.0:
		full = saved
	var inner = layout_node.get_node_or_null("PanelContainer") as Control
	var width: float = full if w < 0.0 else w
	if inner:
		inner.grow_horizontal = Control.GROW_DIRECTION_BEGIN if mirrored else Control.GROW_DIRECTION_END
		inner.custom_minimum_size.x = 0.0
		if w < 0.0:
			width = maxf(full, inner.get_combined_minimum_size().x)
		inner.custom_minimum_size.x = width
	if mirrored:
		layout_node.offset_left = -width
		layout_node.offset_right = 0.0
		if is_instance_valid(windows_regla):
			var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
			if regla_h:
				regla_h.offset_right = -width
				regla_h.queue_redraw()
	else:
		layout_node.offset_right = layout_node.offset_left + width
		if is_instance_valid(windows_regla):
			var regla_v = windows_regla.get_node_or_null("regla vertical") as Control
			if regla_v:
				regla_v.offset_left = width
				regla_v.offset_right = width + 24.0
			var btn_settings = windows_regla.get_node_or_null("Button") as Control
			if btn_settings:
				btn_settings.offset_left = width
				btn_settings.offset_right = width + 24.0
			var corner = windows_regla.get_node_or_null("RulerCorner") as Control
			if corner:
				corner.offset_left = width
				corner.offset_right = width + 24.0
			var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
			if regla_h:
				regla_h.offset_left = width + 24.0
	if mode == "professional":
		var tools := layout_node.find_child("Herramientas", true, false) as Control
		if is_instance_valid(tools):
			for sub_name in TOOL_PANEL_NAMES:
				var sp := tools.get_node_or_null(sub_name) as Control
				if is_instance_valid(sp) and sp.is_visible_in_tree():
					_align_subpanel.call_deferred(sp)

# ── Ancho del Inspector (lateral DERECHO) arrastrando su borde (UX-14) ──────
## Modern: Inspector · Pro: barra lateral. Borde IZQUIERDO del panel (el
## lienzo y la regla se apartan). Doble clic = ancho por defecto. Se guarda
## por modo. En Pro el lateral además puede flotar en su propia ventana.
## MISMO ANCHO en Modern y Pro (inspector / Studio): 280 px por defecto y el
## que elija el usuario vale para los dos (antes 268 y 272, y el de Modern
## crecía con su contenido y tapaba los paneles flotantes ya abiertos).
const SIDE_W := 280.0
const RIGHT_DEFAULT_W := {"modern": SIDE_W, "professional": SIDE_W}
const RIGHT_MIN_W := 240.0
var _right_resizer: Control = null
var _inspector_floating := false
var _inspector_window: Window = null
var _float_size := Vector2i.ZERO

func _ui_mode() -> String:
	var gui := get_node_or_null("/root/GlobalUI")
	return gui.get_ui_mode() if is_instance_valid(gui) and gui.has_method("get_ui_mode") else "smart"

## Ancho del lateral derecho en `mode`: el guardado o el de por defecto.
func right_dock_width(mode: String) -> float:
	var LS = load("res://script_gdscript/ui/panels/layers_settings.gd")
	var cfg := ConfigFile.new()
	cfg.load(LS.CFG)
	var w := float(cfg.get_value("panel", "inspector_width", 0.0))
	if w <= 0.0:
		w = float(RIGHT_DEFAULT_W.get(mode, 268.0))
	return clampf(w, RIGHT_MIN_W, _right_max_w())

func _right_max_w() -> float:
	var vp := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1920, 1080)
	return maxf(RIGHT_MIN_W + 40.0, vp.x * 0.6)

func _right_panel() -> Control:
	match _ui_mode():
		"modern": return docked_inspector
		"professional": return null if _inspector_floating else pro_studio
	return null

## Aplica el ancho `w` al lateral del inspector del modo actual y aparta las reglas.
func set_right_dock_width(w: float) -> void:
	var mode := _ui_mode()
	var mirrored := _is_mirrored()
	w = clampf(w, RIGHT_MIN_W, _right_max_w())
	var p := _right_panel()
	if p == null:
		return
	if mode == "professional":
		p.custom_minimum_size.x = w
	if mirrored:
		p.offset_left = 0.0
		p.offset_right = w
		if is_instance_valid(windows_regla):
			var regla_v = windows_regla.get_node_or_null("regla vertical") as Control
			if regla_v:
				regla_v.offset_left = w
				regla_v.offset_right = w + 24.0
			var corner = windows_regla.get_node_or_null("RulerCorner") as Control
			if corner:
				corner.offset_left = w
				corner.offset_right = w + 24.0
			var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control
			if regla_h:
				regla_h.offset_left = w + 24.0
				regla_h.queue_redraw()
	else:
		p.offset_left = -w
		p.offset_right = 0.0
		var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control if is_instance_valid(windows_regla) else null
		if regla_h:
			regla_h.offset_right = -w
			regla_h.queue_redraw()
	_replace_open_floating.call_deferred()

## Los paneles flotantes abiertos siguen al borde del lateral (al cambiar su
## ancho no quedan tapados).
func _replace_open_floating() -> void:
	var main := layout_node.get_parent() if is_instance_valid(layout_node) else null
	if main == null or _ui_mode() == "smart":
		return
	for n in FLOATING_PANELS:
		var fp := main.find_child(n, true, false) as Control
		if fp and fp.visible and fp.has_meta("smart_layout"):
			_place_floating(fp)

func _ensure_right_resizer() -> void:
	if not is_instance_valid(_right_resizer):
		var host := docked_inspector.get_parent() if is_instance_valid(docked_inspector) else (pro_studio.get_parent() if is_instance_valid(pro_studio) else null)
		if host == null:
			return
		_right_resizer = load("res://script_gdscript/ui/components/panel_edge_resizer.gd").new()
		_right_resizer.name = "InspectorEdgeResizer"
		_right_resizer.edge_left = not _is_mirrored()
		host.add_child(_right_resizer)
		_right_resizer.dragged.connect(func(dx: float) -> void:
			@warning_ignore("confusable_local_declaration")
			var p := _right_panel()
			if p:
				var delta_w := dx if _is_mirrored() else -dx
				set_right_dock_width(p.size.x + delta_w))
		_right_resizer.released.connect(func() -> void:
			@warning_ignore("confusable_local_declaration")
			var p := _right_panel()
			if p:
				load("res://script_gdscript/ui/panels/layers_settings.gd").save_value("inspector_width", roundf(p.size.x)))
		_right_resizer.reset_requested.connect(func() -> void:
			var mode := _ui_mode()
			load("res://script_gdscript/ui/panels/layers_settings.gd").save_value("inspector_width", 0.0)
			set_right_dock_width(float(RIGHT_DEFAULT_W.get(mode, 268.0))))
	_right_resizer.edge_left = not _is_mirrored()
	_right_resizer.target = _right_panel()
	_right_resizer.get_parent().move_child(_right_resizer, -1)
	var p := _right_panel()
	if p:
		set_right_dock_width(right_dock_width(_ui_mode()))

# ── Pro: barra lateral FLOTANTE ─────────────────────────────────────────────
## Saca el lateral de Pro a una ventana propia (movible y redimensionable) y
## lo vuelve a acoplar al cerrarla. Es el MISMO nodo (no se recrea): conserva
## pestaña, desplazamiento y estado; la ventana recuerda su tamaño.
func is_inspector_floating() -> bool:
	return _inspector_floating

func set_inspector_floating(on: bool) -> void:
	if on == _inspector_floating or not is_instance_valid(pro_studio):
		return
	if on and _ui_mode() != "professional":
		return
	var vp := get_viewport().get_visible_rect().size
	if on:
		var w := int(right_dock_width("professional"))
		var win := Window.new()
		win.name = "InspectorWindow"
		win.title = tr("Inspector")
		win.min_size = Vector2i(int(RIGHT_MIN_W), 320)
		win.size = _float_size if _float_size != Vector2i.ZERO else Vector2i(w, int(vp.y * 0.8))
		win.position = Vector2i(int(vp.x) - win.size.x - 40, int(PRO_TOP_H) + 24)
		win.wrap_controls = false
		win.close_requested.connect(func() -> void: set_inspector_floating(false))
		pro_studio.get_parent().add_child(win)
		_inspector_window = win
		_float_home = [pro_studio.get_parent(), pro_studio.get_index()]
		pro_studio.reparent(win, false)
		pro_studio.custom_minimum_size.x = 0.0
		pro_studio.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_inspector_floating = true
		var regla_h = windows_regla.get_node_or_null("regla horizontal") as Control if is_instance_valid(windows_regla) else null
		if regla_h:
			regla_h.offset_right = 0.0
		win.popup()
	else:
		var win := _inspector_window
		if is_instance_valid(win):
			_float_size = win.size
		var home: Array = _float_home
		_inspector_floating = false
		if home.size() == 2 and is_instance_valid(home[0]):
			pro_studio.reparent(home[0], false)
			(home[0] as Node).move_child(pro_studio, mini(int(home[1]), (home[0] as Node).get_child_count() - 1))
		if is_instance_valid(win):
			win.queue_free()
		_inspector_window = null
		if _ui_mode() == "professional":
			_apply_professional_mode()
		else:
			pro_studio.visible = false
	inspector_floating_changed.emit(_inspector_floating)
	_ensure_right_resizer.call_deferred()

var _float_home: Array = []
signal inspector_floating_changed(on: bool)

