# =============================================================================
# RUTA: res://script_gdscript/ui/panels/patterns/pattern_panel.gd
# PATTERN STUDIO, panel «Patrones» (al lado del panel Efectos). Dos pestañas:
#   · «Patrón»: relleno de patrón NO destructivo (este archivo, patterns.gd).
#   · «Arte procedural»: generadores con semilla (art_panel.gd, art_engine.gd);
#     se carga la primera vez que se abre.
#   · Biblioteca de serie por categorías y patrones del documento, con
#     miniaturas (se dibujan al elegir la categoría, no al arrancar).
#   · Crear: desde la selección (vectorial), desde una imagen (bitmap).
#   · El PATRÓN (recurso): colores, tamaño, grosor, semilla, separación, filas
#     desplazadas y simetría → cambia en todos
#     los objetos que lo usan. Un patrón de serie se copia al documento al
#     editarlo.
#   · Una FOTO: el patrón se funde con ella (es su filtro «Patrón fundido»):
#     modo de fusión, dónde (toda, zonas claras u oscuras, un color), seguir el
#     relieve y respetar luces y sombras.
#   · El OBJETO: escala, giro, desplazamiento, opacidad y cuántas veces se
#     repite a lo ancho y a lo alto (de cada uno).
# Todo con un paso de deshacer. Se construye en código (sin .tscn) y lo usan
# Smart (ventana flotante), Modern (inspector) y Pro (pestaña).
# =============================================================================
extends PanelContainer

const P = preload("res://script_gdscript/shapes/patterns.gd")
const FxUI = preload("res://script_gdscript/ui/panels/effects/fx_ui.gd")
const NumField = preload("res://script_gdscript/ui/pro/pro_num_field.gd")
const FilterStack = preload("res://script_gdscript/shapes/filter_stack.gd")
const _Art = preload("res://script_gdscript/shapes/art_object.gd")

const THUMB := 44
const GROUP := &"vectopen_pattern_panel"

var floating := false            # ventana propia (Smart) con título y cerrar
var _body: VBoxContainer
var _grid_doc: Container
var _lbl_doc_empty: Label
var _sel_info: Label
var _f := {}                     # campos por clave
var _syncing := false
var _current_id := ""            # patrón de la selección (o el último elegido)
var _thumb_buttons := {}         # id → Button
## A qué se aplica el panel: "fill" (relleno) o "stroke" (trazo, 0.2.6).
var _slot := "fill"
var _slot_btns := {}
var _tabs := {}                  # "pattern" / "art" → Button
var _tab := "pattern"
var _page: VBoxContainer         # contenido de la pestaña «Patrón»
var _art: Control                # pestaña «Arte procedural» (al abrirla)
var _cat: OptionButton
var _card_pat: Control            # solo con un patrón elegido
var _card_obj: Control
var _card_lib: Control
var _grid_lib: Container
static var _last_cat := "Geométricos"

func _init() -> void:
	custom_minimum_size = Vector2(300, 0)   # la ventana; Pro lo quita (manda su columna)

func _ready() -> void:
	if String(name) == "":
		name = "PatternPanel"
	add_to_group(GROUP)
	_build()
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		for sig_s in ["selection_changed", "changed"]:
			if sm.has_signal(sig_s):
				sm.connect(sig_s, func(_a = null) -> void:
					_follow_selection()
					_sync_from_selection())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p = null) -> void:
			if is_visible_in_tree():
				_sync_from_selection())
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		for sig in ["undo_performed", "redo_performed"]:
			if hm.has_signal(sig):
				hm.connect(sig, func(_a = null) -> void: _sync_from_selection())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _restyle())
	var lm := get_node_or_null("/root/LanguageManager")
	if lm and lm.has_signal("language_changed"):
		lm.language_changed.connect(func(_l) -> void: _rebuild())
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			if _grid_lib.get_child_count() == 0:
				show_category(_last_cat)
			_refresh_doc()
			_follow_selection()
			_sync_from_selection())
	_restyle()
	_sync_from_selection()

# ── construcción ────────────────────────────────────────────────────────────
## Otro idioma: el panel se monta de nuevo con sus textos.
func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for d in [_f, _slot_btns, _tabs, _thumb_buttons]:
		d.clear()
	_art = null
	_build()
	if is_visible_in_tree():
		show_category(_last_cat)
	_sync_from_selection()

func _build() -> void:
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	if floating:
		# ventana propia: con su barra de desplazamiento
		var sc := ScrollContainer.new()
		sc.name = "Scroll"
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.custom_minimum_size = Vector2(0, 420)
		add_child(sc)
		FxUI.style_scroll(sc)
		sc.add_child(_body)
	else:
		# dentro del inspector (Modern) o del estudio (Pro): usa SU desplazamiento
		add_child(_body)
	if floating:
		var head := HBoxContainer.new()
		var title := Label.new()
		title.text = tr("Patrones")
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		FxUI.style_title(title)
		head.add_child(title)
		var close := Button.new()
		close.name = "Close"
		close.text = "✕"
		close.tooltip_text = tr("Cerrar")
		FxUI.style_icon_button(close, false)
		close.pressed.connect(func() -> void: visible = false)
		head.add_child(close)
		_body.add_child(head)
	# pestañas
	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", 4)
	for spec in [["pattern", "Patrón"], ["art", "Arte procedural"]]:
		var tb := Button.new()
		tb.name = "Tab_" + spec[0]
		tb.text = tr(spec[1])
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(show_tab.bind(String(spec[0])))
		tabs.add_child(tb)
		_tabs[spec[0]] = tb
	_body.add_child(tabs)
	_page = VBoxContainer.new()
	_page.name = "PatternPage"
	_page.add_theme_constant_override("separation", 6)
	_body.add_child(_page)
	_sel_info = Label.new()
	_sel_info.name = "SelInfo"
	_sel_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	FxUI.style_empty(_sel_info)
	_page.add_child(_sel_info)
	# Relleno / Trazo: a qué se aplica el patrón
	var seg := HBoxContainer.new()
	seg.name = "SlotRow"
	seg.add_theme_constant_override("separation", 4)
	for spec in [["fill", "Relleno"], ["stroke", "Trazo"]]:
		var sb := Button.new()
		sb.name = "Slot_" + spec[0]
		sb.text = tr(spec[1])
		sb.toggle_mode = true
		sb.focus_mode = Control.FOCUS_NONE
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = spec[0]
		sb.pressed.connect(func() -> void: set_slot(key))
		seg.add_child(sb)
		_slot_btns[key] = sb
	_page.add_child(seg)
	# acciones
	var acts := HFlowContainer.new()   # en Pro (más estrecho) baja a otra fila
	acts.name = "Actions"
	acts.add_theme_constant_override("h_separation", 4)
	acts.add_theme_constant_override("v_separation", 4)
	for spec in [["FromSelection", "Desde selección", "Crea un patrón vectorial con los objetos seleccionados (el motivo se repite en mosaico)", _from_selection],
			["FromImage", "Desde imagen…", "Crea un patrón con una imagen (PNG, JPG, WebP)", _from_image],
			["Remove", "Quitar", "Quita el patrón: vuelve el relleno que tenía", _remove]]:
		var b := Button.new()
		b.name = spec[0]
		b.text = tr(spec[1])
		b.tooltip_text = tr(spec[2])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		FxUI.style_add_button(b)
		b.pressed.connect(spec[3])
		acts.add_child(b)
	_page.add_child(acts)
	# biblioteca: una categoría cada vez
	var lib := _card("Biblioteca")
	_card_lib = lib
	_cat = OptionButton.new()
	_cat.name = "Category"
	_cat.focus_mode = Control.FOCUS_NONE
	_cat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in P.LIBRARY:
		_cat.add_item(tr(c))
		_cat.set_item_metadata(_cat.item_count - 1, c)
	_cat.item_selected.connect(func(i: int) -> void: show_category(String(_cat.get_item_metadata(i))))
	lib.get_child(0).add_child(_cat)
	_grid_lib = _grid()
	_grid_lib.name = "LibGrid"
	lib.get_child(0).add_child(_grid_lib)
	# patrones del documento
	var doc_card := _card("Del documento")
	_grid_doc = _grid()
	_grid_doc.name = "DocGrid"
	doc_card.get_child(0).add_child(_grid_doc)
	_lbl_doc_empty = Label.new()
	_lbl_doc_empty.text = tr("Aún no hay patrones propios: elige uno de serie o crea uno.")
	_lbl_doc_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	FxUI.style_empty(_lbl_doc_empty)
	doc_card.get_child(0).add_child(_lbl_doc_empty)
	# ajustes del patrón (recurso)
	var pc := _card("Patrón (todos los objetos que lo usan)")
	_card_pat = pc
	var pv: VBoxContainer = pc.get_child(0)
	pv.add_child(_color_row("fg", "Color"))
	pv.add_child(_color_row("bg", "Fondo"))
	pv.add_child(_num_row("size", "Tamaño", 2, 2000, 1, " px"))
	pv.add_child(_num_row("thick", "Grosor", 1, 100, 1, " %"))
	pv.add_child(_num_row("seed", "Variación", 0, 9999, 1, ""))
	pv.add_child(_num_row("gap_x", "Separación X", -500, 2000, 1, " px"))
	pv.add_child(_num_row("gap_y", "Separación Y", -500, 2000, 1, " px"))
	pv.add_child(_num_row("row_shift", "Desplazar filas", 0, 99, 1, " %"))
	pv.add_child(_num_row("col_shift", "Desplazar columnas", 0, 99, 1, " %"))
	pv.add_child(_option_row("symmetry", "Simetría", P._M.SYMMETRY))
	# ajustes del objeto
	var oc := _card("Este objeto")
	_card_obj = oc
	var ov: VBoxContainer = oc.get_child(0)
	# solo con una foto: cómo se funde con ella
	ov.add_child(_option_row("mode", "Modo de fusión", _named("mode")))
	ov.add_child(_num_row("relief", "Seguir el relieve", -100, 100, 1, " %"))
	ov.add_child(_num_row("keep", "Respetar luces y sombras", 0, 100, 1, " %"))
	ov.add_child(_option_row("zone", "Dónde", _named("zone")))
	ov.add_child(_color_row("color", "Color de la zona"))
	ov.add_child(_num_row("range", "Alcance", 1, 100, 1, " %"))
	ov.add_child(_num_row("scale", "Escala", 1, 5000, 1, " %"))
	ov.add_child(_num_row("rot", "Giro", -360, 360, 1, "°"))
	ov.add_child(_num_row("off_x", "Desplazar X", -10000, 10000, 1, " px"))
	ov.add_child(_num_row("off_y", "Desplazar Y", -10000, 10000, 1, " px"))
	ov.add_child(_num_row("reps_x", "Veces a lo ancho", 0.1, 500, 1, ""))
	ov.add_child(_num_row("reps_y", "Veces a lo alto", 0.1, 500, 1, ""))
	ov.add_child(_num_row("opacity", "Opacidad", 0, 100, 1, " %"))
	_refresh_doc()
	show_tab(_tab)

## [valor, nombre] de las opciones del filtro «Patrón fundido».
static func _named(key: String) -> Array:
	return (FilterStack.DEFS["pattern"]["opts"][key] as Array).map(func(v) -> Array: return [v, FilterStack.opt_name(key, String(v))[1]])

## Al elegir un dibujo procedural, su pestaña.
func _follow_selection() -> void:
	if _tab == "art" or not is_visible_in_tree():
		return
	var sel := _selected()
	if sel.size() == 1 and _Art.is_art(sel[0]):
		show_tab("art")

## Abre el panel (en Pro, su pestaña del estudio) por `tab`.
static func reveal(tab: String) -> void:
	var t := Engine.get_main_loop() as SceneTree
	var gui := t.root.get_node_or_null("GlobalUI")
	var pro: bool = gui != null and String(gui.get_ui_mode()) == "professional"
	for p in t.get_nodes_in_group(GROUP):
		if pro and not p.floating:
			var st: Node = p
			while st and not st.has_method("_select_tab_b"):
				st = st.get_parent()
			if st:
				st._select_tab_b((st.TAB_TITLES["b"] as Array).find("Patrones"))
				p.show_tab(tab)
				return
	if pro:
		return
	var shown := t.get_nodes_in_group(GROUP).filter(func(p) -> bool: return p.floating and p.is_visible_in_tree())
	if shown.is_empty():
		var ge := t.root.get_node_or_null("GlobalEvents")
		if ge:
			ge.emit_safe("request_floating_panel", "panel__patterns")
	for p in t.get_nodes_in_group(GROUP):
		if p.floating:
			p.show_tab(tab)

## Pestaña "pattern" o "art".
func show_tab(id: String) -> void:
	_tab = id
	if id == "art" and _art == null:
		_art = load("res://script_gdscript/ui/panels/patterns/art_panel.gd").new()
		_body.add_child(_art)
	_page.visible = id != "art"
	if _art:
		_art.visible = id == "art"
	_restyle()

## Enseña una categoría de la biblioteca (sus miniaturas se crean ahora).
func show_category(cat: String) -> void:
	if not P.LIBRARY.has(cat):
		cat = "Geométricos"
	_last_cat = cat
	for i in _cat.item_count:
		if _cat.get_item_metadata(i) == cat:
			_cat.select(i)
	for c in _grid_lib.get_children():
		_thumb_buttons.erase(String(c.get_meta("pattern_id", "")))
		_grid_lib.remove_child(c)
		c.queue_free()
	for e in P.LIBRARY[cat]:
		_grid_lib.add_child(_thumb("lib:" + String(e), P.library_name("lib:" + String(e))))
	_restyle()

func _card(title: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "Card_" + title.replace(" ", "_").left(24)
	FxUI.style_card(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var l := Label.new()
	l.text = tr(title)
	l.add_theme_font_size_override("font_size", FxUI.FS_TITLE)
	l.add_theme_color_override("font_color", FxUI.c("PANEL_TEXT"))
	v.add_child(l)
	_page.add_child(card)
	return card

## Miniaturas en filas; caben las que quepan (5 en la ventana, 4-5 en Pro).
func _grid() -> Container:
	var g := HFlowContainer.new()
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	return g

func _thumb(id: String, title: String) -> Button:
	var b := Button.new()
	b.name = "Pat_" + id.replace(":", "_")
	b.custom_minimum_size = Vector2(THUMB, THUMB)
	b.tooltip_text = tr(title)
	b.focus_mode = Control.FOCUS_NONE
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.set_meta("pattern_id", id)
	b.icon = thumb_texture(id)
	b.pressed.connect(func() -> void: _choose(id))
	_thumb_buttons[id] = b
	_style_thumb(b, false)
	return b

## Miniatura cuadrada con el mosaico repetido (se ve que es un patrón).
static func thumb_texture(id: String) -> Texture2D:
	var def := P.get_def(id)
	if def.is_empty():
		return null
	var t := P.tile_size(def)
	var tex := P.texture(id, float(THUMB) / 2.0 / maxf(maxf(t.x, t.y), 1.0))
	if tex == null:
		return null
	var src := tex.get_image()
	if src == null:
		return tex
	src = src.duplicate()
	src.clear_mipmaps()
	if src.is_compressed():
		return tex
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var side := maxi(w, h) * 2   # el lado corto se repite más veces
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for y in range(0, side, h):
		for x in range(0, side, w):
			img.blit_rect(src, Rect2i(0, 0, w, h), Vector2i(x, y))
	return ImageTexture.create_from_image(img)

func _style_thumb(b: Button, active: bool) -> void:
	# activo como las pestañas de Capas: borde fino, sin azul (UI_DESIGN regla 5)
	var bd := FxUI.c("ICON_PRIMARY") if active else FxUI.c("BORDER")
	b.add_theme_stylebox_override("normal", FxUI.flat(FxUI.c("INPUT_BG"), 5, bd, 2, 2))
	b.add_theme_stylebox_override("hover", FxUI.flat(FxUI.c("BUTTON_HOVER"), 5, FxUI.c("BORDER_STRONG"), 2, 2))
	b.add_theme_stylebox_override("pressed", FxUI.flat(FxUI.c("BUTTON_PRESSED"), 5, FxUI.c("ICON_PRIMARY"), 2, 2))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# la miniatura es el patrón EN COLOR: sin teñir (el tema de Pro tiñe los
	# iconos de los botones y las oscurecía)
	for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
		b.add_theme_color_override(k, Color.WHITE)

func _row(label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.custom_minimum_size = Vector2(0, FxUI.ROW_H)
	var l := Label.new()
	l.text = tr(label)
	FxUI.style_row_label(l)
	r.add_child(l)
	return r

func _num_row(key: String, label: String, mn: float, mx: float, st: float, suffix: String) -> Control:
	var r := _row(label)
	r.name = "Row_" + key
	var nf: Control = NumField.new("", "", "")
	nf.name = "F_" + key
	nf.min_value = mn
	nf.max_value = mx
	nf.step = st
	nf.suffix = suffix
	FxUI.compact_field(nf)
	nf.value_changed.connect(func(v: float) -> void: _on_field(key, v, true))
	nf.scrub_changed.connect(func(v: float) -> void: _on_field(key, v, false))
	r.add_child(nf)
	_f[key] = nf
	return r

func _option_row(key: String, label: String, items: Array) -> Control:
	var r := _row(label)
	r.name = "Row_" + key
	var ob := OptionButton.new()
	ob.name = "F_" + key
	ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.size_flags_stretch_ratio = 1.6
	ob.clip_text = true
	for it in items:
		ob.add_item(tr(String(it[1])))
		ob.set_item_metadata(ob.item_count - 1, it[0])
	ob.item_selected.connect(func(i: int) -> void: _on_field(key, ob.get_item_metadata(i), true))
	r.add_child(ob)
	_f[key] = ob
	return r

func _color_row(key: String, label: String) -> Control:
	var r := _row(label)
	r.name = "Row_" + key
	var cp := ColorPickerButton.new()
	cp.name = "F_" + key
	cp.edit_alpha = true
	FxUI.style_swatch(cp)
	cp.color_changed.connect(func(c: Color) -> void: _on_field(key, c, false))
	cp.popup_closed.connect(func() -> void: _on_field(key, cp.color, true))
	r.add_child(cp)
	_f[key] = cp
	return r

## Cambia a qué se aplica el panel (relleno o trazo).
func set_slot(slot: String) -> void:
	_slot = "stroke" if slot == "stroke" else "fill"
	_sync_from_selection()

func _restyle() -> void:
	add_theme_stylebox_override("panel", FxUI.flat(FxUI.c("PANEL_BG"), 12 if floating else 0, FxUI.c("BORDER") if floating else Color(0, 0, 0, 0), 10, 8))
	for k in _slot_btns:
		var b: Button = _slot_btns[k]
		if is_instance_valid(b):
			b.set_pressed_no_signal(k == _slot)
			ProUIStyle.style_toggle(b, k == _slot)
			b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
			b.custom_minimum_size.y = 26
	for k in _tabs:
		var t: Button = _tabs[k]
		t.set_pressed_no_signal(k == _tab)
		ProUIStyle.style_toggle(t, k == _tab)
		t.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
		t.custom_minimum_size.y = 28
	for ob in [_cat, _f.get("symmetry"), _f.get("mode"), _f.get("zone")]:
		if ob:
			ProUIStyle.style_option(ob)
	for id in _thumb_buttons:
		if is_instance_valid(_thumb_buttons[id]):
			_style_thumb(_thumb_buttons[id], id == _current_id)

# ── selección ───────────────────────────────────────────────────────────────
func _selected() -> Array:
	var sm := get_node_or_null("/root/SelectionManager")
	return sm.get_selected() if sm and sm.has_method("get_selected") else []

## Figuras que admiten relleno de patrón (dentro de grupos también).
static func targets(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		_collect(n, out)
	return out

## Texto (título o párrafo): el patrón se pinta en sus letras (text_fx.gd).
static func _is_text(n) -> bool:
	return n is Node2D and String((n as Node).get_meta("shape_type", "")).begins_with("text_") \
		and (n as Node).get_node_or_null("DisplayLabel") != null

static func _collect(n, out: Array) -> void:
	if not is_instance_valid(n):
		return
	if (n is VectorShape and not String((n as Node).get_meta("shape_type", "")).begins_with("text")) \
			or (n is Path2D and n.get_script() and String(n.get_script().resource_path).ends_with("VectorPath.gd")) \
			or n is Line2D \
			or (n is Sprite2D and (n as Sprite2D).texture != null and not n.has_meta(&"_vectopen_internal") and not String((n as Node).name).begins_with("_")) \
			or _is_text(n):
		out.append(n)
	if n is Node2D and (String(n.get_meta("shape_type", "")) == "group" or n is VectorShape):
		for c in (n as Node).get_children():
			if c is Node2D and not c.has_meta(&"_vectopen_internal"):
				_collect(c, out)

func _sync_from_selection() -> void:
	if not is_inside_tree():
		return
	var ts := targets(_selected())
	var n_sel := ts.size()
	var withp := ts.filter(func(n): return P.has_fill(n, _slot))
	var photos := ts.filter(func(n): return P.is_photo(n))
	var only_photos := n_sel > 0 and photos.size() == n_sel
	(_slot_btns["fill"] as Control).get_parent().visible = not only_photos
	if n_sel == 0:
		_sel_info.text = tr("Selecciona una o más figuras, o una foto, para ponerles un patrón.")
	elif only_photos and withp.is_empty():
		_sel_info.text = tr("Foto: elige un patrón para fundirlo con ella.")
	elif only_photos:
		_sel_info.text = tr("Patrón fundido con la foto: no la cambia y se quita cuando quieras.")
	elif withp.is_empty():
		_sel_info.text = tr("%d figura(s): elige un patrón para rellenarlas.") % n_sel
	else:
		_sel_info.text = tr("%d figura(s), %d con patrón.") % [n_sel, withp.size()]
	if not withp.is_empty():
		_current_id = String(P.fill_of(withp[0], _slot)["id"])
	_syncing = true
	var def := P.get_def(_current_id)
	if not def.is_empty():
		(_f["fg"] as ColorPickerButton).color = P._col(def.get("fg"), Color.BLACK)
		(_f["bg"] as ColorPickerButton).color = P._col(def.get("bg"), Color(1, 1, 1, 0))
		_f["size"].set_value_no_signal(P.motif_size(def).x if def.has("tile") else float(def.get("size", 40.0)))
		_f["thick"].set_value_no_signal(float(def.get("thick", 0.5)) * 100.0)
		_f["seed"].set_value_no_signal(float(def.get("seed", 7)))
		for k in ["gap_x", "gap_y"]:
			_f[k].set_value_no_signal(float(def.get(k, 0.0)))
		for k in ["row_shift", "col_shift"]:
			_f[k].set_value_no_signal(float(def.get(k, 0.0)) * 100.0)
		for i in (_f["symmetry"] as OptionButton).item_count:
			if _f["symmetry"].get_item_metadata(i) == String(def.get("symmetry", "none")):
				_f["symmetry"].select(i)
	var fill := P.fill_of(withp[0], _slot) if not withp.is_empty() else {}
	_f["scale"].set_value_no_signal(float(fill.get("scale", 1.0)) * 100.0)
	_f["rot"].set_value_no_signal(float(fill.get("rot", 0.0)))
	var off = fill.get("off", [0.0, 0.0])
	_f["off_x"].set_value_no_signal(float(off[0]) if off is Array else 0.0)
	_f["off_y"].set_value_no_signal(float(off[1]) if off is Array else 0.0)
	_f["opacity"].set_value_no_signal(float(fill.get("opacity", 1.0)) * 100.0)
	var with_photo := withp.filter(func(n): return P.is_photo(n))
	var ph := P.fill_of(with_photo[0]) if not with_photo.is_empty() else {}
	var zone := String(ph.get("zone", "all"))
	for k in P.PHOTO_KEYS:
		(_f[k] as Control).get_parent().visible = not ph.is_empty()
		if _f[k] is OptionButton:
			for i in (_f[k] as OptionButton).item_count:
				if _f[k].get_item_metadata(i) == String(ph.get(k, "")):
					_f[k].select(i)
		elif _f[k] is ColorPickerButton:
			(_f[k] as ColorPickerButton).color = P._col(ph.get(k), Color.WHITE)
		else:
			_f[k].set_value_no_signal(float(ph.get(k, 0.0)))
	# con una foto manda cómo se funde: su tarjeta, justo debajo de la biblioteca
	_page.move_child(_card_obj, (_card_lib.get_index() + 1) if not ph.is_empty() else -1)
	(_f["color"] as Control).get_parent().visible = zone == "color"
	(_f["range"] as Control).get_parent().visible = zone != "all"
	var reps := repeats(withp[0], fill) if not withp.is_empty() else Vector2.ZERO
	_f["reps_x"].set_value_no_signal(snappedf(reps.x, 0.01))
	_f["reps_y"].set_value_no_signal(snappedf(reps.y, 0.01))
	var proc_def := String(def.get("kind", "")) == "procedural"
	for k in ["gap_x", "gap_y", "row_shift", "col_shift", "symmetry"]:
		(_f[k] as Control).get_parent().visible = not def.is_empty()
	for k in ["fg", "bg", "thick", "seed"]:
		(_f[k] as Control).get_parent().visible = proc_def
	# la semilla solo donde cambia algo
	if proc_def and not (P.is_raster(def) or String(def.get("proc", "")) == "confetti"):
		(_f["seed"] as Control).get_parent().visible = false
	(_f["size"] as Control).get_parent().visible = not def.is_empty()
	_card_pat.visible = not def.is_empty()
	_card_obj.visible = not withp.is_empty()
	_syncing = false
	_restyle()

func _refresh_doc() -> void:
	if _grid_doc == null:
		return
	for c in _grid_doc.get_children():
		_thumb_buttons.erase(String(c.get_meta("pattern_id", "")))
		_grid_doc.remove_child(c)   # fuera YA: las nuevas usan el mismo nombre
		c.queue_free()
	var ids := P.order()
	for id in ids:
		_grid_doc.add_child(_thumb(String(id), String(P.get_def(id).get("name", id))))
	_lbl_doc_empty.visible = ids.is_empty()

# ── acciones (con deshacer) ─────────────────────────────────────────────────
func _choose(id: String) -> void:
	_current_id = id
	var ts := targets(_selected())
	if not ts.is_empty():
		apply_with_undo(ts, id, {}, _slot)
	_sync_from_selection()

## Pone el patrón en `nodes` (un paso de deshacer).
static func apply_with_undo(nodes: Array, id: String, params: Dictionary, slot: String = "fill") -> void:
	var before := nodes.map(func(n): return P.fill_of(n, slot).duplicate(true))
	# TEXTO sin trazo: un patrón de trazo necesita uno para verse
	var ic: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("InspectorCore")
	var bare: Array = []
	if slot == "stroke" and ic:
		bare = nodes.filter(func(n) -> bool: return (_is_text(n) or ic.path_text_source(n) != null) and float(_num(ic._read(n, "stroke_width"))) <= 0.0)
	var doit := func() -> void:
		for n in bare:
			if is_instance_valid(n):
				ic._write(n, "stroke_width", maxf(2.0, roundf(_num(ic._read(n, "font_size")) * 0.08)))
		for n in nodes:
			if is_instance_valid(n):
				P.apply(n, id, params, slot)
	var undo := func() -> void:
		for i in nodes.size():
			if not is_instance_valid(nodes[i]):
				continue
			var b: Dictionary = before[i]
			if b.is_empty():
				P.clear(nodes[i], slot)
			else:
				P.apply(nodes[i], String(b["id"]), b, slot)
		for n in bare:
			if is_instance_valid(n):
				ic._write(n, "stroke_width", 0.0)
	_commit("Patrón", doit, undo)

static func _num(v) -> float:
	return float(v) if v is float or v is int else 0.0

static func _commit(action: String, doit: Callable, undo: Callable) -> void:
	var t := Engine.get_main_loop() as SceneTree
	var hm := t.root.get_node_or_null("HistoryManager") if t else null
	if hm and hm.has_method("register_action"):
		hm.register_action(action)
		hm.add_do(doit)
		hm.add_undo(undo)
		hm.commit()
	doit.call()
	var ge := t.root.get_node_or_null("GlobalEvents") if t else null
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")

func _remove() -> void:
	var slot := _slot
	var ts := targets(_selected()).filter(func(n): return P.has_fill(n, slot))
	if ts.is_empty():
		return
	var before := ts.map(func(n): return P.fill_of(n, slot).duplicate(true))
	_commit("Quitar patrón", func() -> void:
		for n in ts:
			if is_instance_valid(n):
				P.clear(n, slot),
		func() -> void:
			for i in ts.size():
				if is_instance_valid(ts[i]):
					P.apply(ts[i], String(before[i]["id"]), before[i], slot))
	_sync_from_selection()

## Patrón vectorial con los objetos seleccionados (su SVG es el motivo).
func _from_selection() -> void:
	var sel := _selected()
	if sel.is_empty():
		return
	var id := create_from_nodes(sel)
	if id != "":
		_current_id = id
		_refresh_doc()
		_sync_from_selection()

static func create_from_nodes(sel: Array, gap: float = 0.0) -> String:
	var ab: Node2D = null
	for n in sel:
		var p: Node = n
		while p and not (p is ArtboardEditor):
			p = p.get_parent()
		if p:
			ab = p
			break
	if ab == null:
		return ""
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var data: Dictionary = VE.collect(ab, true, sel)
	var b: Rect2 = VE.bounds(data)
	if b.size.x < 0.5 or b.size.y < 0.5:
		return ""
	var tile := b.size + Vector2.ONE * gap
	var d2: Dictionary = VE.offset(data, -b.position + Vector2.ONE * gap * 0.5, tile)
	d2["bg"] = null
	var svg: String = VE.to_svg(d2)
	return P.put({"kind": "vector", "name": TranslationServer.translate("Patrón %d") % (P.order().size() + 1), "svg": svg, "tile": [tile.x, tile.y]})

func _from_image() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Imágenes"])
	fd.title = tr("Patrón desde imagen")
	fd.file_selected.connect(func(path: String) -> void:
		var id := create_from_image(path)
		if id != "":
			_current_id = id
			_refresh_doc()
			var ts := targets(_selected())
			if not ts.is_empty():
				apply_with_undo(ts, id, {})
			_sync_from_selection()
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	get_tree().root.add_child(fd)
	fd.popup_centered_ratio(0.6)

static func create_from_image(path: String) -> String:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return ""
	if maxi(img.get_width(), img.get_height()) > 2048:
		var sc := 2048.0 / maxi(img.get_width(), img.get_height())
		img.resize(int(img.get_width() * sc), int(img.get_height() * sc), Image.INTERPOLATE_LANCZOS)
	return P.put({"kind": "bitmap", "name": path.get_file().get_basename(), "png": Marshalls.raw_to_base64(img.save_png_to_buffer()),
		"tile": [img.get_width(), img.get_height()]})

## Campo cambiado. `commit` = un paso de deshacer (al soltar / confirmar).
func _on_field(key: String, v, commit: bool) -> void:
	if _syncing:
		return
	if key in ["fg", "bg", "size", "thick", "seed", "gap_x", "gap_y", "row_shift", "col_shift", "symmetry"]:
		_edit_pattern(key, v, commit)
	else:
		_edit_object(key, v, commit)
	if commit:
		_sync_from_selection()   # un campo cambia otros (veces ↔ escala, filas ↔ columnas)

var _live_before := {}

## Edita el RECURSO: cambia en todos los objetos que lo usan. Uno de serie se
## copia antes al documento (y la selección pasa a usar la copia).
func _edit_pattern(key: String, v, commit: bool) -> void:
	if _current_id == "":
		return
	if _current_id.begins_with("lib:"):
		var copy := P.get_def(_current_id).duplicate(true)
		var new_id := P.put(copy)
		var ts := targets(_selected()).filter(func(n): return String(P.fill_of(n, _slot).get("id", "")) == _current_id)
		for n in ts:
			P.apply(n, new_id, P.fill_of(n, _slot), _slot)
		_current_id = new_id
		_refresh_doc()
	var id := _current_id
	if not _live_before.has(id):
		_live_before[id] = P.get_def(id).duplicate(true)
	var def := P.get_def(id).duplicate(true)
	match key:
		"fg", "bg":
			def[key] = P._hex(v)
		"size":
			if def.has("tile"):
				var t := P.motif_size(def)
				var k := float(v) / maxf(t.x, 0.001)
				def["tile"] = [t.x * k, t.y * k]
				def["svg_scale"] = float(def.get("svg_scale", 1.0)) * k
			else:
				def["size"] = float(v)
		"thick":
			def["thick"] = float(v) / 100.0
		"seed":
			def["seed"] = int(v)
		"gap_x", "gap_y":
			def[key] = float(v)
		"row_shift", "col_shift":
			def[key] = float(v) / 100.0
			def["col_shift" if key == "row_shift" else "row_shift"] = 0.0   # filas o columnas
		"symmetry":
			def[key] = String(v)
	P.put(def, id)
	if commit:
		var before: Dictionary = _live_before[id]
		_live_before.erase(id)
		var after := def.duplicate(true)
		_commit("Editar patrón", func() -> void: P.put(after, id), func() -> void: P.put(before, id))
		_refresh_doc()

const _Solver = preload("res://script_gdscript/cad/parametric_solver.gd")

## Cuántos mosaicos caben a lo ancho y a lo alto del objeto.
static func repeats(n: Node2D, f: Dictionary) -> Vector2:
	var b: Rect2 = _Solver.local_bounds(n)
	var t := P.tile_size(P.get_def(String(f.get("id", ""))))
	var k := maxf(float(f.get("scale", 1.0)), 0.001)
	return b.size / (t * Vector2(k, k * float(f.get("sy", 1.0))))

## Encaja `count` repeticiones exactas, desde la esquina del objeto. A lo ancho
## cambia la escala (sin deformar); a lo alto, solo el alto.
static func with_repeats(n: Node2D, f: Dictionary, key: String, count: float) -> Dictionary:
	var out := f.duplicate(true)
	var b: Rect2 = _Solver.local_bounds(n)
	var t := P.tile_size(P.get_def(String(f.get("id", ""))))
	count = maxf(count, 0.05)
	if key == "reps_x":
		out["scale"] = b.size.x / (t.x * count)
	else:
		out["sy"] = b.size.y / (t.y * count * maxf(float(out.get("scale", 1.0)), 0.001))
	out["off"] = [b.position.x, b.position.y]
	return out

## Edita el uso en los OBJETOS seleccionados (escala, giro…).
func _edit_object(key: String, v, commit: bool) -> void:
	var slot := _slot
	var ts := targets(_selected()).filter(func(n): return P.has_fill(n, slot))
	if ts.is_empty():
		return
	if _live_before.is_empty() or not _live_before.has("_obj"):
		_live_before["_obj"] = ts.map(func(n): return P.fill_of(n, slot).duplicate(true))
	for n in ts:
		var f := P.fill_of(n, slot).duplicate(true)
		match key:
			"scale":
				f["scale"] = maxf(float(v) / 100.0, 0.001)
			"rot":
				f["rot"] = float(v)
			"off_x":
				f["off"] = [float(v), float((f.get("off", [0, 0]) as Array)[1])]
			"off_y":
				f["off"] = [float((f.get("off", [0, 0]) as Array)[0]), float(v)]
			"opacity":
				f["opacity"] = clampf(float(v) / 100.0, 0.0, 1.0)
			"mode", "zone":
				f[key] = String(v)
				if key == "zone" and String(v) == "color" and f.get("color") == FilterStack.DEFS["pattern"]["def"]["color"]:
					f["color"] = P.photo_color(n)
			"color":
				f[key] = v
			"relief", "keep", "range":
				f[key] = float(v)
			"reps_x", "reps_y":
				f = with_repeats(n, f, key, float(v))
		P.apply(n, String(f["id"]), f, slot)
	if commit:
		var before: Array = _live_before["_obj"]
		_live_before.erase("_obj")
		var after := ts.map(func(n): return P.fill_of(n, slot).duplicate(true))
		_commit("Ajustar patrón", func() -> void:
			for i in ts.size():
				if is_instance_valid(ts[i]):
					P.apply(ts[i], String(after[i]["id"]), after[i], slot),
			func() -> void:
				for i in ts.size():
					if is_instance_valid(ts[i]):
						P.apply(ts[i], String(before[i]["id"]), before[i], slot))
