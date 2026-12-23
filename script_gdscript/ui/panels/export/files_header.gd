# =============================================================================
# RUTA: res://script_gdscript/ui/panels/export/files_header.gd
# CABECERA DEL PANEL DE ARCHIVOS en UNA línea: atrás · adelante · subir ·
# título · buscador · lista / iconos · tamaño. Antes eran tres filas y le
# quitaban sitio a los archivos. Aquí solo se viste; las acciones siguen en
# FileFlowLayout.
# =============================================================================
extends RefCounted

const H := 28.0
const ICONS := {
	"BtnBack": ["res://icon/UI/nav-arrow-left.svg", "Atrás"],
	"BtnForward": ["res://icon/UI/nav-arrow-right.svg", "Adelante"],
	"BtnUp": ["res://icon/UI/nav-arrow-up.svg", "Subir una carpeta"],
	"detalles": ["res://icon/UI/view-list.svg", "Ver como lista"],
	"icono": ["res://icon/UI/view-grid.svg", "Ver como iconos"],
}

static func dress(bar: PanelContainer) -> void:
	if bar == null:
		return
	var row := bar.get_node("HBoxContainer") as HBoxContainer
	row.add_theme_constant_override("separation", 4)
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = 4
	pad.content_margin_right = 4
	pad.content_margin_top = 2
	pad.content_margin_bottom = 2
	bar.add_theme_stylebox_override("panel", pad)
	for n in ICONS:
		var b := row.get_node_or_null(NodePath(String(n))) as Button
		if b == null:
			continue
		b.text = ""
		b.expand_icon = false
		b.custom_minimum_size = Vector2(H, H)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.icon = ProUIStyle.icon(ICONS[n][0], ProUIStyle.col("PANEL_TEXT"), 16)
		b.tooltip_text = b.tr(ICONS[n][1])
		b.accessibility_name = b.tooltip_text
		var none := Color(0, 0, 0, 0)
		b.add_theme_stylebox_override("normal", ProUIStyle.flat(none, 6))
		b.add_theme_stylebox_override("disabled", ProUIStyle.flat(none, 6))
		b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 6))
		var on := ProUIStyle.flat(ProUIStyle.col("ACCENT_SOFT") if b.toggle_mode else ProUIStyle.col("BUTTON_PRESSED"), 6,
				ProUIStyle.col("ACCENT") if b.toggle_mode else none)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_stylebox_override("hover_pressed", on)
		b.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.35))
	var title := row.get_node_or_null("ViewLabel") as Label
	if title:
		title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var air := StyleBoxEmpty.new()
		air.content_margin_left = 6
		air.content_margin_right = 8
		title.add_theme_stylebox_override("normal", air)
		title.add_theme_font_size_override("font_size", 13)
		title.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	var find := row.get_node_or_null("SearchBar") as LineEdit
	if find:
		ProUIStyle.style_line_edit(find)
		find.custom_minimum_size = Vector2(120, H)
		find.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		find.clear_button_enabled = true
		find.accessibility_name = find.placeholder_text
	var zoom := row.get_node_or_null("ZoomSlider") as HSlider
	if zoom:
		zoom.custom_minimum_size = Vector2(96, 0)
		zoom.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		zoom.tooltip_text = zoom.tr("Tamaño de los iconos")
		zoom.accessibility_name = zoom.tooltip_text
