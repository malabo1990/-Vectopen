# =============================================================================
# RUTA: res://script_gdscript/ui/unsaved_changes_dialog.gd
# Diálogo «Cambios sin guardar» con el estilo de Vectopen (antes, el
# ConfirmationDialog de Godot: barra de título del sistema y botones grises).
#
# · Tarjeta con los colores del TEMA (claro / oscuro), esquinas redondeadas,
#   sombra y fondo atenuado detrás.
# · Guardar = VERDE macizo (Intro) · No guardar = ROJO macizo, separado a la
#   izquierda · Cancelar = neutro (Esc). Texto blanco con contraste AA, sin
#   anillo de foco doble. Icono: el logo de Vectopen.
# =============================================================================
extends CanvasLayer

signal save_chosen
signal discard_chosen
signal cancel_chosen


var _card: PanelContainer
var _title: Label
var _msg: Label

func _init() -> void:
	layer = 120
	name = "UnsavedChangesDialog"

## Muestra el diálogo para el documento `doc_name`.
func open(doc_name: String) -> void:
	if _card == null:
		_build()
	_title.text = tr("¿Guardar los cambios?")
	_msg.text = tr("«%s» tiene cambios sin guardar. Si sales sin guardar, se perderán.") % doc_name
	_apply_theme()
	visible = true
	var b := find_child("BtnSave", true, false) as Button
	if b:
		b.grab_focus.call_deferred()

func close() -> void:
	visible = false

func _build() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_card = PanelContainer.new()
	_card.name = "Card"
	_card.custom_minimum_size = Vector2(440, 0)
	center.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 20)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(36, 36)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# reducido con mipmaps: el logo (200 px) se ve nítido a 22–36 px
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if ResourceLoader.exists("res://icon/logo/logo_vectopen.png"):
		icon.texture = load("res://icon/logo/logo_vectopen.png")
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(icon)
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 6)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(texts)
	_title = Label.new()
	_title.name = "Title"
	_title.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 2)
	texts.add_child(_title)
	_msg = Label.new()
	_msg.name = "Message"
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size = Vector2(340, 0)
	_msg.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	texts.add_child(_msg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var discard := _button("BtnDiscard", tr("No guardar"))
	discard.tooltip_text = tr("Salir y perder los cambios")
	discard.pressed.connect(func() -> void:
		close()
		discard_chosen.emit())
	row.add_child(discard)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var cancel := _button("BtnCancel", tr("Cancelar"))
	cancel.tooltip_text = tr("Volver al documento (Esc)")
	cancel.pressed.connect(func() -> void:
		close()
		cancel_chosen.emit())
	row.add_child(cancel)
	var save := _button("BtnSave", tr("Guardar"))
	save.tooltip_text = tr("Guardar y salir (Intro)")
	save.pressed.connect(func() -> void:
		close()
		save_chosen.emit())
	row.add_child(save)

func _button(n: String, text: String) -> Button:
	var b := Button.new()
	b.name = n
	b.text = text
	b.custom_minimum_size = Vector2(96, 28)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	return b

## Un estilo para los tres botones; solo cambia el color.
## `primary`: relleno de acento y texto blanco. El foco (teclado) es un borde
## fino de acento DENTRO del botón: sin anillo doble.
const GREEN := Color("1e7d45")   # blanco encima: contraste 5,2 (WCAG AA)
const RED := Color("c53030")     # blanco encima: contraste 5,5

## `fill`: color de relleno del botón (transparente = neutro).
func _style_button(b: Button, primary: bool, hover_fg: Color = Color(0, 0, 0, 0), fill: Color = Color(0, 0, 0, 0)) -> void:
	var accent: Color = fill if fill.a > 0.0 else ProUIStyle.col("ACCENT")
	var bg := ProUIStyle.col("BUTTON_BG")
	var border := ProUIStyle.col("BORDER")
	var text := ProUIStyle.col("PANEL_TEXT")
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(5)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		sb.set_border_width_all(1)
		if primary:
			sb.bg_color = accent
			sb.border_color = accent
		else:
			sb.bg_color = bg
			sb.border_color = border
		match st:
			"hover":
				sb.bg_color = accent.lightened(0.08) if primary else ProUIStyle.col("BUTTON_HOVER")
			"pressed":
				sb.bg_color = accent.darkened(0.15) if primary else ProUIStyle.col("BUTTON_PRESSED")
			"focus":
				sb.draw_center = false
				sb.border_color = accent.lightened(0.35) if primary else accent
		b.add_theme_stylebox_override(st, sb)
	var fg := Color.WHITE if primary else text
	for k in ["font_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, fg)
	b.add_theme_color_override("font_hover_color", hover_fg if hover_fg.a > 0.0 else fg)

func _apply_theme() -> void:
	var bg := ProUIStyle.col("PANEL_BG")
	var text := ProUIStyle.col("PANEL_TEXT")
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.border_color = ProUIStyle.col("BORDER")
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 24
	sb.shadow_offset = Vector2(0, 8)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 20
	sb.content_margin_bottom = 18
	_card.add_theme_stylebox_override("panel", sb)
	_title.add_theme_color_override("font_color", text)
	_msg.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	(get_node("Dim") as ColorRect).color = Color(0, 0, 0, 0.40)
	# Guardar = verde macizo · No guardar = rojo macizo · Cancelar = neutro
	_style_button(find_child("BtnSave", true, false), true, Color(0, 0, 0, 0), GREEN)
	_style_button(find_child("BtnCancel", true, false), false)
	_style_button(find_child("BtnDiscard", true, false), true, Color(0, 0, 0, 0), RED)

func _input(event: InputEvent) -> void:   # modal: con prioridad sobre el lienzo y los paneles
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		cancel_chosen.emit()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") and not (get_viewport().gui_get_focus_owner() is Button):
		close()
		save_chosen.emit()
		get_viewport().set_input_as_handled()
