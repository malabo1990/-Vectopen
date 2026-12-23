# =============================================================================
# RUTA: res://script_gdscript/ui/panel_artboard.gd
# PANEL «MESA DE TRABAJO Y DISEÑO RESPONSIVO» — Panel dedicado del botón
# Artboard (Smart, Modern y Pro):
#   · Mesa de trabajo actual: dimensiones en vivo y rotación Vertical ↔ Horizontal
#   · Formatos adaptativos responsivos (Móvil, Tablet, A4, A3, 16:9, Cartel):
#     adapta tamaño y recoloca/escala/oculta objetos según reglas
#   · Reglas del objeto seleccionado: anclajes Izq/Der/Arr/Abj + Prioridad
# =============================================================================
extends PanelContainer
const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const Responsive = preload("res://script_gdscript/shapes/responsive_layout.gd")

var _title: Label
var _info: Label
var _size_lbl: Label
var _pins := {}
var _prio: OptionButton
var _sections: Array = []
var _cards: Array = []
var _icon_btns: Array = []   # [Button, svg_path]
var _action_btns: Array = []
var _syncing := false

func _ready() -> void:
	name = "artboard"
	custom_minimum_size = Vector2(280, 0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build()
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p) -> void:
			if is_visible_in_tree():
				sync())
	visibility_changed.connect(func() -> void:
		if visible:
			_apply_theme()
			sync())
	if is_visible_in_tree():   # oculto: se pinta y se pone al día al abrirse
		_apply_theme()
		sync()

func _build() -> void:
	var margin := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(k, 8)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	margin.add_child(vb)

	# ── Cabecera ─────────────────────────────────────────────────────────────
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	_title = Label.new()
	_title.text = tr("Mesa de trabajo y Responsivo")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	vb.add_child(head)

	_info = Label.new()
	_info.text = tr("Arrastra en el lienzo para crear o elige un formato adaptativo.")
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", 11)
	vb.add_child(_info)

	# ── Tarjeta 1: Mesa de trabajo actual ────────────────────────────────────
	var acard := _card(vb, tr("MESA ACTUAL"))
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 6)
	_size_lbl = Label.new()
	_size_lbl.text = "794 × 1123 px"
	_size_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_size_lbl.add_theme_font_size_override("font_size", 11)
	arow.add_child(_size_lbl)

	var b_orient := Button.new()
	b_orient.text = tr("Rotar ↕↔")
	b_orient.tooltip_text = tr("Cambiar orientación Vertical ↔ Horizontal adaptando el diseño")
	b_orient.focus_mode = Control.FOCUS_NONE
	b_orient.custom_minimum_size = Vector2(78, 24)
	b_orient.add_theme_font_size_override("font_size", 10)
	b_orient.pressed.connect(_on_toggle_orientation)
	_action_btns.append(b_orient)
	arow.add_child(b_orient)
	acard.add_child(arow)

	# ── Tarjeta 2: Formatos Responsivos Adaptativos ──────────────────────────
	var rcard := _card(vb, tr("FORMATOS ADAPTATIVOS"))
	var rgrid := GridContainer.new()
	rgrid.columns = 3
	rgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rgrid.add_theme_constant_override("h_separation", 4)
	rgrid.add_theme_constant_override("v_separation", 4)
	rcard.add_child(rgrid)

	for rspec in [
		["mobile", "Móvil", "res://icon/UI/menu/resp_mobile.svg", "Móvil (390×844) — reorganiza a 1 columna y oculta elementos decorativos"],
		["tablet", "Tablet", "res://icon/UI/menu/resp_tablet.svg", "Tablet (768×1024) — mantiene márgenes y proporciones"],
		["a4", "A4", "res://icon/UI/menu/resp_a4.svg", "A4 Editorial (595×842)"],
		["a3", "A3", "res://icon/UI/menu/resp_a4.svg", "A3 Póster (842×1191)"],
		["widescreen", "16:9", "res://icon/UI/menu/resp_widescreen.svg", "Pantalla panorámica 16:9 (1920×1080)"],
		["billboard", "Cartel", "res://icon/UI/menu/resp_billboard.svg", "Cartel publicitario panorámico (2400×900)"],
	]:
		var rb := Button.new()
		rb.text = tr(String(rspec[1]))
		rb.tooltip_text = tr(String(rspec[3]))
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.custom_minimum_size = Vector2(0, 28)
		rb.focus_mode = Control.FOCUS_NONE
		rb.add_theme_font_size_override("font_size", 10)
		var rk := String(rspec[0])
		rb.pressed.connect(func() -> void: _apply_responsive(rk))
		rgrid.add_child(rb)
		_action_btns.append(rb)
		_icon_btns.append([rb, String(rspec[2])])

	# ── Tarjeta 3: Reglas Responsivas del Objeto Seleccionado ────────────────
	var ocard := _card(vb, tr("REGLAS DEL OBJETO"))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 4)
	for ps in [["pin_left", "Izq"], ["pin_right", "Der"], ["pin_top", "Arr"], ["pin_bottom", "Abj"]]:
		var pb := Button.new()
		pb.text = tr(String(ps[1]))
		pb.toggle_mode = true
		pb.focus_mode = Control.FOCUS_NONE
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.custom_minimum_size = Vector2(0, 24)
		pb.add_theme_font_size_override("font_size", 10)
		var pkey := String(ps[0])
		pb.toggled.connect(func(on: bool) -> void: _set_rule_prop(pkey, on))
		prow.add_child(pb)
		_pins[pkey] = pb
	ocard.add_child(prow)

	_prio = OptionButton.new()
	_prio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prio.custom_minimum_size = Vector2(0, 24)
	_prio.focus_mode = Control.FOCUS_NONE
	_prio.add_theme_font_size_override("font_size", 11)
	for it in [["primary", "Prioridad: Primaria"], ["secondary", "Prioridad: Secundaria"], ["decorative", "Decorativa (oculta en móvil)"]]:
		_prio.add_item(tr(String(it[1])))
		_prio.set_item_metadata(_prio.item_count - 1, String(it[0]))
	_prio.item_selected.connect(func(idx: int) -> void:
		_set_rule_prop("priority", String(_prio.get_item_metadata(idx))))
	ocard.add_child(_prio)

func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	parent.add_child(pc)
	_cards.append(pc)
	var inner := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		inner.add_theme_constant_override(k, 6)
	pc.add_child(inner)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	inner.add_child(v)
	var l := Label.new()
	l.text = title
	v.add_child(l)
	_sections.append(l)
	return v

func _doc_root() -> Node:
	return ContextMenuActions._doc_root_for(self)

func _set_rule_prop(key: String, val: Variant) -> void:
	if _syncing:
		return
	for n in ContextMenuActions.selection(self):
		if n is Node2D:
			Responsive.set_rule(n as Node2D, {key: val})

func _on_toggle_orientation() -> void:
	var root_n := _doc_root()
	if root_n == null or not ("artboard_size" in root_n):
		return
	var cur: Vector2 = root_n.get("artboard_size")
	var swapped := Vector2(cur.y, cur.x)
	var res := _adapt_with_undo(root_n, "custom", swapped, tr("Cambiar orientación"))
	_info.text = tr("Orientación → %.0f × %.0f (%d adaptados)") % [swapped.x, swapped.y, int(res.get("adapted", 0))]
	_redraw_canvas()
	sync()

func _apply_responsive(preset_key: String) -> void:
	var root_n := _doc_root()
	if root_n == null:
		return
	var res := _adapt_with_undo(root_n, preset_key, Vector2.ZERO, tr("Adaptar a %s") % preset_key)
	_info.text = tr("Adaptado a %s (%d objetos, %d ocultos)") % [preset_key, int(res.get("adapted", 0)), int(res.get("hidden", 0))]
	_redraw_canvas()
	sync()

## Adapta la composición y, si el contenedor es una página, le da el tamaño
## nuevo (antes la página se quedaba igual: los objetos se reordenaban para
## otro tamaño y «Cambiar orientación» siempre calculaba el mismo giro). Todo
## en UN paso de Ctrl+Z (antes no se podía deshacer).
func _adapt_with_undo(root_n: Node, preset_key: String, custom: Vector2, action_name: String) -> Dictionary:
	var before := _layout_snapshot(root_n)
	var res := Responsive.apply_preset(root_n, preset_key, custom)
	if "artboard_size" in root_n and res.has("size"):
		root_n.set("artboard_size", res["size"])
	HandleUndo.commit(action_name, before, _layout_snapshot(root_n), func() -> void:
		_redraw_canvas()
		sync())
	return res

func _layout_snapshot(root_n: Node) -> Array:
	var kids: Array = []
	for c in root_n.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal"):
			kids.append(c)
	return HandleUndo.snapshot([root_n], [Responsive.DOC_META], false, ["artboard_size"]) \
		+ HandleUndo.snapshot(kids, [Responsive.BASE_META, Responsive.RULE_META, "font_size", "width", "height"], true, ["visible"])

func _redraw_canvas() -> void:
	if not is_inside_tree():
		return
	var cv := get_tree().get_first_node_in_group("_vectopen_canvas")
	if is_instance_valid(cv):
		cv.queue_redraw()

func sync() -> void:
	if not is_inside_tree():
		return
	_syncing = true
	var root_n := _doc_root()
	if root_n != null and "artboard_size" in root_n:
		var sz: Vector2 = root_n.get("artboard_size")
		_size_lbl.text = "%.0f × %.0f px" % [sz.x, sz.y]
	var sel := ContextMenuActions.selection(self)
	if not sel.is_empty() and sel[0] is Node2D:
		var rule := Responsive.get_rule(sel[0] as Node2D)
		for pk in _pins.keys():
			var pb: Button = _pins[pk]
			var on := bool(rule.get(pk, false))
			pb.set_pressed_no_signal(on)
			TPS.style_toggle(pb, on)
		var pr := String(rule.get("priority", "primary"))
		for i in _prio.item_count:
			if String(_prio.get_item_metadata(i)) == pr:
				_prio.select(i)
	_syncing = false

func _apply_theme() -> void:
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(self)
	TPS.apply_frame(self)
	TPS.style_title(_title)
	TPS.style_muted(_info)
	TPS.style_text(_size_lbl)
	for s in _sections:
		TPS.style_section_label(s)
	for pc in _cards:
		TPS.style_card(pc)
	for b in _action_btns:
		TPS.style_action(b)
	for pk in _pins.keys():
		var pb: Button = _pins[pk]
		TPS.style_toggle(pb, pb.button_pressed)
	for pair in _icon_btns:
		var btn: Button = pair[0]
		var path: String = pair[1]
		if is_instance_valid(btn) and ResourceLoader.exists(path):
			var raw: Texture2D = load(path)
			btn.icon = tm.make_white_icon(raw, 14) if (tm and tm.has_method("make_white_icon")) else raw
