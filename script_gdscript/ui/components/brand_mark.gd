# =============================================================================
# RUTA: res://script_gdscript/ui/components/brand_mark.gd
# MARCA de Vectopen (logo + nombre) para las barras de arriba. UN solo
# componente para Modern y Pro: mismo tamaño de logo, misma letra, mismo
# color y misma separación (antes cada barra lo hacía a su manera y no se
# parecían). Clic en el logo: Acerca de · comunidad · actualizaciones.
# =============================================================================
class_name BrandMark
extends HBoxContainer

const LOGO := "res://icon/logo/logo_vectopen.png"
const LOGO_SIZE := Vector2(22, 22)
const NAME_FONT := 12

var logo: TextureRect
var name_label: Label

func _init() -> void:
	name = "BrandMark"
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	logo = TextureRect.new()
	logo.name = "BrandLogo"
	logo.custom_minimum_size = LOGO_SIZE
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# reducido con mipmaps: el logo (200 px) se ve nítido a 22–36 px
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if ResourceLoader.exists(LOGO):
		logo.texture = load(LOGO)
	logo.tooltip_text = "Acerca de Vectopen"
	add_child(logo)
	name_label = Label.new()
	name_label.name = "BrandName"
	name_label.text = "Vectopen"
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", NAME_FONT)
	add_child(name_label)

func _ready() -> void:
	AboutPanel.register_anchor(logo)
	apply_theme()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: apply_theme())

func apply_theme() -> void:
	name_label.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
