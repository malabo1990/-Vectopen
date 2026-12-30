# =============================================================================
# RUTA: res://script_gdscript/ui/panels/patterns/pattern_menu.gd
# Botón que enseña un patrón y deja elegir otro: menú con los del documento y un
# submenú por categoría de la biblioteca (con su dibujo). Los dibujos se crean
# al abrir cada submenú, no antes. Lo usa el filtro «Patrón fundido».
# =============================================================================
extends RefCounted

const P = preload("res://script_gdscript/shapes/patterns.gd")
const FxUI = preload("res://script_gdscript/ui/panels/effects/fx_ui.gd")
const ICON := 20

static func button(id: String, on_pick: Callable) -> Button:
	var b := Button.new()
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(FxUI.FIELD_W + 20, 24)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.clip_text = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_constant_override("icon_max_width", ICON - 4)
	b.add_theme_font_size_override("font_size", FxUI.FS_ROW)
	b.add_theme_stylebox_override("normal", FxUI.flat(FxUI.c("INPUT_BG"), 4, FxUI.c("INPUT_BORDER"), 5, 1))
	b.add_theme_stylebox_override("hover", FxUI.flat(FxUI.c("INPUT_BG"), 4, FxUI.c("BORDER_STRONG"), 5, 1))
	b.add_theme_stylebox_override("pressed", FxUI.flat(FxUI.c("BUTTON_PRESSED"), 4, FxUI.c("BORDER_STRONG"), 5, 1))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, FxUI.c("PANEL_TEXT"))
	for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(k, Color.WHITE)   # el dibujo, en su color
	_show(b, id)
	b.pressed.connect(func() -> void: _open(b, on_pick))
	return b

static func name_of(id: String) -> String:
	return String(TranslationServer.translate(String(P.get_def(id).get("name", id))))

static func _show(b: Button, id: String) -> void:
	b.text = name_of(id)
	b.tooltip_text = b.text
	b.icon = _icon(id)

static func _icon(id: String) -> Texture2D:
	return load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").thumb_texture(id)

static func _open(b: Button, on_pick: Callable) -> void:
	var pm := _menu("Menu")
	b.add_child(pm)
	var pick := func(id: String) -> void:
		_show(b, id)
		on_pick.call(id)
	var own := P.order()
	if not own.is_empty():
		var sub := _menu("Doc")
		_lazy(sub, own, pick)
		pm.add_submenu_node_item(String(TranslationServer.translate("Del documento")), sub)
		pm.add_separator()
	for cat in P.LIBRARY:
		var s := _menu("Cat_%d" % pm.item_count)
		_lazy(s, (P.LIBRARY[cat] as Array).map(func(e) -> String: return "lib:" + String(e)), pick)
		pm.add_submenu_node_item(String(TranslationServer.translate(cat)), s)
	pm.popup_hide.connect(func() -> void: pm.queue_free.call_deferred(), CONNECT_ONE_SHOT)
	pm.position = Vector2i(b.get_screen_position() + Vector2(0, b.size.y))
	pm.popup()

static func _menu(nm: String) -> PopupMenu:
	var m := PopupMenu.new()
	m.name = nm
	m.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ProUIStyle.style_popup(m)
	return m

static func _lazy(m: PopupMenu, ids: Array, pick: Callable) -> void:
	m.about_to_popup.connect(func() -> void:
		if m.item_count > 0:
			return
		for id in ids:
			m.add_icon_item(_icon(String(id)), name_of(String(id)))
			m.set_item_icon_max_width(m.item_count - 1, ICON)
			m.set_item_metadata(m.item_count - 1, id))
	m.index_pressed.connect(func(i: int) -> void: pick.call(String(m.get_item_metadata(i))))
