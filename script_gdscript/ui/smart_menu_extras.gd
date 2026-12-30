extends Node
## Acciones extra del menú contextual Smart (tool_in_mouse.tscn) que dependen de
## la selección: «Texto en trazado» y «Separar texto del trazado».
## Vive como hijo del menú para no tocar clickrigth_nodo.gd.

const _LIST := "PanelContainer/MarginContainer/VBoxContainer/PanelContainer/VBoxContainer/PanelContainer/VBoxContainer"
const _ITEMS := [
	["EditShape", "edit_shape", "Forma de la figura…"],
	["ToBezier", "to_bezier", "Convertir en trazado Bézier"],
	# «Insertar tabla» está en el panel Texto (pedido del usuario: no en el clic derecho)
	["TableAddRow", "table_add_row", "Tabla: añadir fila"],
	["TableAddCol", "table_add_col", "Tabla: añadir columna"],
	["TableDeleteRow", "table_delete_row", "Tabla: borrar fila"],
	["TableDeleteCol", "table_delete_col", "Tabla: borrar columna"],
	["SimplifyPath", "simplify_path", "Simplificar trazado"],
	# La máscara de recorte va en el botón de Capas (pedido del usuario: no
	# repetirla en el clic derecho).
	["MakeSymbol", "make_symbol", "Crear componente vinculado"],
	["DetachSymbol", "detach_symbol", "Desvincular componente"],
	["MakeBlend", "make_blend", "Crear fusión (Blend)"],
	["MakeBlend3D", "make_blend_3d", "Fusión 3D Falso / Interpolación"],
	["TextInShape", "text_in_shape", "Fluir texto dentro de forma"],
	["ReleaseTextInShape", "release_text_in_shape", "Quitar texto de la forma"],
	["UniversalTextOnPath", "universal_text_on_path", "Texto en trazado (Path)"],
	["ReleaseUniversalTextOnPath", "release_universal_text_on_path", "Quitar texto del trazado"],
	["MakeLayout", "make_layout", "Convertir en contenedor (Auto Layout)"],
	["DataMerge", "data_merge", "Combinar datos (CSV)…"],
	["InsertToc", "insert_toc", "Insertar índice de páginas"],
	["ReleaseLayout", "release_layout", "Quitar contenedor"],
	["EditAttachedText", "edit_attached_text", "Editar texto"],
	["ReleaseBlend", "release_blend", "Quitar fusión (conserva los originales)"],
	["ExpandBlend", "expand_blend", "Expandir fusión"],
	["MakeRepeat", "make_repeat", "Repetir"],
	["ReleaseRepeat", "release_repeat", "Quitar repetición (conserva el original)"],
	["ExpandRepeat", "expand_repeat", "Expandir repetición"],
	["ArtPanel", "art_panel", "Arte procedural…"],
	["ArtRandom", "art_random", "Otra semilla al azar"],
	["ExpandArt", "expand_art", "Convertir en trazados"],
	["ArtToImage", "art_to_image", "Convertir en imagen"],
	["OutlineStroke", "outline_stroke", "Contornear trazo"],
	["OffsetPath", "offset_path", "Desplazar trazado…"],
	["SmoothPath", "smooth_options", "Suavizar trazado…"],
	["TrimPaths", "trim_paths", "Recortar trazados"],
	["SmartFill", "smart_fill", "Relleno inteligente"],
	["ExpandShapeFx", "expand_shape_fx", "Expandir efectos de forma"],
	["Recolor", "recolor", "Recolorear ilustración…"],
	["To3D", "to_3d", "Convertir en 3D"],
	["Export3D", "export_3d", "Exportar modelo 3D…"],
	["MakeSlice", "make_slice", "Convertir en sector de exportación"],
	["ExportSlices", "export_slices", "Exportar sectores…"],
]
const _Symbols = preload("res://script_gdscript/shapes/symbols.gd")
const _Table = preload("res://script_gdscript/shapes/table.gd")

@onready var _menu: Control = get_parent() as Control

func _ready() -> void:
	if _menu:
		_menu.visibility_changed.connect(_refresh)
		_refresh()

func _refresh() -> void:
	if _menu == null or not _menu.visible:
		return
	var list := _menu.get_node_or_null(_LIST) as Container
	if list == null:
		return
	for spec in _ITEMS:
		var b := _ensure_button(list, spec)
		if b:
			_match_style(b, list.get_node_or_null("Copy") as Button)
			b.visible = _applies(String(spec[1]))

const _COLORS := ["font_color", "font_hover_color", "font_pressed_color",
	"icon_normal_color", "icon_hover_color", "icon_pressed_color"]
const _BOXES := ["normal", "hover", "pressed"]

## Mismos colores y fondos que «Copy» (el tema puede haber cambiado).
func _match_style(b: Button, ref: Button) -> void:
	if ref == null:
		return
	for k in _COLORS:
		b.add_theme_color_override(k, ref.get_theme_color(k))
	for k in _BOXES:
		b.add_theme_stylebox_override(k, ref.get_theme_stylebox(k))

func _applies(action: String) -> bool:
	var sel := ContextMenuActions.selection(_menu)
	if action == "simplify_path":
		return sel.any(func(n) -> bool: return n is VectorPath or n.find_children("*", "VectorPath", true, false).size() > 0)
	if action == "insert_table":
		return sel.is_empty()
	if action.begins_with("table_"):
		return sel.size() == 1 and _Table.table_of(sel[0]) != null
	if action == "to_bezier":
		return ContextMenuActions.can_to_bezier(_menu)
	if action == "edit_shape":
		return sel.size() == 1 and ("shape_mode" in sel[0] or "sides" in sel[0] or "points_count" in sel[0] or "drop_curvature" in sel[0])
	if action == "data_merge":
		return ContextMenuActions.can_data_merge(_menu)
	if action == "insert_toc":
		return sel.is_empty()
	if action == "make_layout":
		return ContextMenuActions.can_make_layout(_menu)
	if action == "release_layout":
		return ContextMenuActions.is_layout_selected(_menu)
	if action == "make_blend":
		return not ContextMenuActions.blend_parts(_menu).is_empty()
	if action == "make_repeat":
		return not ContextMenuActions.repeat_parts(_menu).is_empty() and not ContextMenuActions.is_repeat_selected(_menu)
	if action in ["expand_repeat", "release_repeat"]:
		return ContextMenuActions.is_repeat_selected(_menu)
	if action == "art_panel":
		return ContextMenuActions.can_art(_menu)
	if action in ["art_random", "expand_art", "art_to_image"]:
		return ContextMenuActions.art_selected(_menu) != null
	if action == "make_blend_3d":
		return ContextMenuActions.can_make_blend_3d(_menu)
	if action == "text_in_shape":
		return not ContextMenuActions.text_in_shape_pair(_menu).is_empty() or (sel.size() == 1 and not String(sel[0].get_meta("shape_type", "")).begins_with("text") and not ContextMenuActions.is_area_text_selected(_menu))
	if action == "release_text_in_shape":
		return ContextMenuActions.is_area_text_selected(_menu)
	if action == "universal_text_on_path":
		return not ContextMenuActions.text_on_path_pair(_menu).is_empty() or (sel.size() == 1 and not String(sel[0].get_meta("shape_type", "")).begins_with("text") and not sel[0].has_meta("brush_ref") and not ContextMenuActions.is_universal_path_text_selected(_menu))
	if action == "release_universal_text_on_path":
		return ContextMenuActions.is_universal_path_text_selected(_menu)
	if action == "edit_attached_text":
		return sel.size() == 1 and sel[0] is Line2D and sel[0].has_meta("brush_ref")
	if action in ["expand_blend", "release_blend"]:
		return ContextMenuActions.is_blend_selected(_menu)
	if action == "recolor":
		return not sel.is_empty()
	if action == "make_slice":
		return ContextMenuActions.can_make_slice(_menu)
	if action == "export_slices":
		return sel.is_empty() and ContextMenuActions.has_slices(_menu)
	if action == "export_3d":
		return ContextMenuActions.can_export_3d(_menu)
	if action == "to_3d":
		return ContextMenuActions.can_to_3d(_menu)
	if action == "outline_stroke":
		return ContextMenuActions.can_outline_stroke(_menu)
	if action in ["offset_path", "trim_paths", "smart_fill"]:
		return ContextMenuActions.can_edit_paths(_menu)
	if action == "smooth_options":
		return ContextMenuActions.can_smooth(_menu)
	if action == "expand_shape_fx":
		return ContextMenuActions.has_shape_fx(_menu)
	if action == "make_symbol":
		return not sel.is_empty() and not sel.any(func(n) -> bool: return _Symbols.instance_of(n) != null)
	if action == "detach_symbol":
		return sel.any(func(n) -> bool: return _Symbols.instance_of(n) != null)
	return sel.size() == 1 and sel[0] is Line2D and sel[0].has_meta("brush_ref")

## Copia el estilo del botón «Copy» para que encaje con el resto del menú.
func _ensure_button(list: Container, spec: Array) -> Button:
	var b := list.get_node_or_null(String(spec[0])) as Button
	if b:
		return b
	var ref := list.get_node_or_null("Copy") as Button
	b = (ref.duplicate(0) as Button) if ref else Button.new()
	b.name = String(spec[0])
	b.text = tr(String(spec[2]))
	# Icono PROPIO de cada acción (icon/UI/menu/<acción>.svg; antes todas
	# llevaban la misma curva). En blanco: el tema lo tiñe como al resto.
	var own := "res://icon/UI/menu/%s.svg" % String(spec[1])
	if not ResourceLoader.exists(own):
		own = load("res://script_gdscript/ui/quick_access/quick_access.gd").icon_path(String(spec[1]))
	var raw: Texture2D = load(own) if ResourceLoader.exists(own) else load("res://icon/UI/stroke_curve.svg")
	var tm := get_node_or_null("/root/ThemeManager")
	b.icon = tm.make_white_icon(raw, 16) if tm and tm.has_method("make_white_icon") else raw
	# textos largos: con «…» (si no, el icono se salía por la izquierda) y
	# el texto completo al pasar el ratón
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.clip_text = true
	b.tooltip_text = tr(String(spec[2]))
	for c in b.get_children():
		c.queue_free()   # sin atajo de teclado
	var action: String = spec[1]
	b.pressed.connect(func():
		ContextMenuActions.execute(action, _menu)
		_menu.visible = false)
	list.add_child(b)
	return b
