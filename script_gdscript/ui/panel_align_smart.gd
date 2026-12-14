# =============================================================================
# RUTA: res://script_gdscript/ui/panel_align_smart.gd
# Smart: el panel «Selector» (antes vacío) es ALINEAR Y DISTRIBUIR. Antes se abría
# solo al seleccionar 2 o más objetos (desactivado 2026-12-14, AUTO_OPEN) (como Tabla / Luz / Fusión con los
# suyos) y se cierra al bajar de 2 si se abrió solo.
# =============================================================================
extends PanelContainer

var _auto_opened := false
const AUTO_OPEN := false

func _ready() -> void:
	var box := get_node_or_null("MarginContainer/BoxContainer") as BoxContainer
	if box:
		for c in box.get_children():
			if c is GridContainer:
				c.queue_free()
		var title := box.get_node_or_null("Label") as Label
		if title:
			title.text = tr("Alinear y distribuir")
			title.add_theme_font_size_override("font_size", 13)
		box.add_child(preload("res://script_gdscript/ui/components/align_panel.gd").new())
	custom_minimum_size = Vector2(284, 0)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and not ic.changed.is_connected(_on_props):
		ic.changed.connect(_on_props)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	_apply_theme()

## Tema propio: la barra de herramientas de Smart salta los paneles que lo
## tienen (si no, su estilo genérico pisaba el del panel: el botón activo de
## «Alinear a» quedaba gris con letra blanca).
func _apply_theme() -> void:
	_restyle_title()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm:
		var sb := StyleBoxFlat.new()
		sb.bg_color = tm.get_color(tm.Slot.PANEL_SURFACE)
		sb.border_color = tm.get_color(tm.Slot.BORDER)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(10)
		sb.shadow_color = Color(0, 0, 0, 0.3) if sb.bg_color.get_luminance() < 0.5 else Color(0, 0, 0, 0.1)
		sb.shadow_size = 10
		add_theme_stylebox_override("panel", sb)
	var ap := find_child("AlignPanel", true, false)
	if ap and ap.has_method("_restyle"):
		ap._restyle()
	# títulos de sección como el resto de paneles de Smart («Alinear a»,
	# «Distribuir»; en Pro siguen en versalitas, como su inspector)
	if ap and tm:
		for l in ap.find_children("*", "Label", true, false):
			var t := (l as Label).text.strip_edges()
			if t.length() > 2 and t == t.to_upper() and t != t.to_lower():
				l.text = t.substr(0, 1) + t.substr(1).to_lower()
				l.uppercase = false
				l.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
				l.add_theme_color_override("font_color", tm.get_color(tm.Slot.PANEL_TEXT))

func _restyle_title() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	var title := get_node_or_null("MarginContainer/BoxContainer/Label") as Label
	if tm and title:
		title.add_theme_color_override("font_color", tm.get_color(tm.Slot.PANEL_TEXT))

func _is_smart() -> bool:
	var gui := get_node_or_null("/root/GlobalUI")
	return gui != null and gui.has_method("is_smart_mode") and gui.is_smart_mode()

func _on_props(_p = null) -> void:
	if not _is_smart():
		return
	var ic := get_node_or_null("/root/InspectorCore")
	var n: int = ic.selection().size() if ic else 0
	# solo con la herramienta Mover: con otra (pincel, texto…) su panel manda y
	# no se tapa al seleccionar varias figuras desde ella
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas")
	var tool = cv.get("current_tool") if cv else null
	var moving: bool = tool == null or (tool.has_method("get_class_name") and String(tool.get_class_name()) == "MoveTool")
	# No secuestrar CAD Paramétrico ni otros paneles explícitamente abiertos por el usuario
	var cad_open := false
	if get_parent() != null:
		var cp := get_parent().get_node_or_null("cad") as Control
		cad_open = is_instance_valid(cp) and cp.visible
	# 2026-12-14: ya NO se abre solo al seleccionar varios (petición del
	# usuario): alinear y distribuir están en la tarjeta de acceso rápido
	# (clic derecho). Se puede abrir a mano igual que antes.
	if AUTO_OPEN and n >= 2 and not visible and moving and not cad_open:
		var ge := get_node_or_null("/root/GlobalEvents")
		if ge and ge.has_method("emit_safe"):
			ge.emit_safe("request_tool_panel", "Selector")
		visible = true
		_auto_opened = true
	elif n < 2 and visible and _auto_opened:
		visible = false
		_auto_opened = false
