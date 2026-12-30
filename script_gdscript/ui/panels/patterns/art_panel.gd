# =============================================================================
# RUTA: res://script_gdscript/ui/panels/patterns/art_panel.gd
# PATTERN STUDIO, pestaña «Arte procedural» (art_engine.gd, art_object.gd).
#   · Galería por categorías: un clic crea el dibujo en la página, dentro de
#     la figura elegida o con el tono de la imagen elegida; con un dibujo
#     seleccionado, le cambia el generador (y conserva semilla y colores).
#   · Solo se ven los ajustes que cambian algo en ese generador.
#   · Arrastrar un campo dibuja en vivo (en un hilo); soltar = un deshacer.
#   · Semilla al azar, paletas de serie, colores sueltos y armonía al azar.
#   · Convertir en trazados o en imagen.
# =============================================================================
extends VBoxContainer

const Art = preload("res://script_gdscript/shapes/art_object.gd")
const Gen = preload("res://script_gdscript/shapes/art_engine.gd")
const FxUI = preload("res://script_gdscript/ui/panels/effects/fx_ui.gd")
const NumField = preload("res://script_gdscript/ui/pro/pro_num_field.gd")

const THUMB := 62
const MAX_COLORS := 8

static var _thumbs := {}          # id → Texture2D (se hacen una vez)
static var _last_cat := 0

var _info: Label
var _cat: OptionButton
var _gallery: HFlowContainer
var _buttons := {}                # id → Button
var _title: Label
var _controls: VBoxContainer
var _card_set: PanelContainer
var _card_col: PanelContainer
var _card_out: PanelContainer
var _swatches: HFlowContainer
var _palettes: HFlowContainer
var _f := {}                      # campos por clave
var _shown := ""                  # ajustes que hay montados ahora
var _before := {}                 # ajustes de antes de arrastrar
var _syncing := false

func _ready() -> void:
	name = "ArtPage"
	add_theme_constant_override("separation", 6)
	_info = Label.new()
	_info.name = "ArtInfo"
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	FxUI.style_empty(_info)
	add_child(_info)
	# galería
	var lib := _card("Generadores")
	_cat = OptionButton.new()
	_cat.name = "ArtCategory"
	_cat.focus_mode = Control.FOCUS_NONE
	_cat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in Gen.CATEGORIES:
		_cat.add_item(tr(c))
	_cat.item_selected.connect(show_category)
	lib.get_child(0).add_child(_cat)
	_gallery = _flow("ArtGallery")
	lib.get_child(0).add_child(_gallery)
	# ajustes del generador
	_card_set = _card("Ajustes")
	_title = _card_set.get_child(0).get_child(0)
	_controls = VBoxContainer.new()
	_controls.name = "ArtControls"
	_controls.add_theme_constant_override("separation", 4)
	_card_set.get_child(0).add_child(_controls)
	# colores
	_card_col = _card("Colores")
	var cv: VBoxContainer = _card_col.get_child(0)
	_swatches = _flow("ArtSwatches")
	cv.add_child(_swatches)
	var tools := HBoxContainer.new()
	tools.name = "ArtColorTools"
	tools.add_theme_constant_override("separation", 4)
	cv.add_child(tools)
	_palettes = _flow("ArtPalettes")
	for e in Gen.PALETTES:
		var b := Button.new()
		b.name = "Pal_" + String(e[0])
		b.custom_minimum_size = Vector2(62, 22)
		b.tooltip_text = tr(String(e[0]))
		b.focus_mode = Control.FOCUS_NONE
		b.icon = _strip(e)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_pic(b, false)
		b.pressed.connect(func() -> void: _put({"bg": "#" + String(e[1]), "colors": (e[2] as Array).map(func(c) -> String: return "#" + String(c))}))
		_palettes.add_child(b)
	cv.add_child(_palettes)
	cv.add_child(_action("ArtHarmony", "Armonía al azar", "Colores nuevos que combinan entre sí", func() -> void:
		var g := current()
		if g:
			_put(Gen.random_palette(maxi((Art.params(g)["colors"] as Array).size(), 1), randi() % 100000))))
	# salida
	_card_out = _card("Convertir")
	var row := HFlowContainer.new()
	row.name = "ArtOutput"
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	row.add_child(_action("ArtExpand", "En trazados", "Queda un grupo normal: cada color, un trazado editable", func() -> void:
		var g := current()
		if g:
			Art.expand(g)
			sync()))
	row.add_child(_action("ArtRaster", "En imagen", "Cambia el dibujo por una imagen al doble de resolución", func() -> void:
		var g := current()
		if g:
			var sp := Art.to_image(g)
			if sp:
				_pick(sp)))
	_card_out.get_child(0).add_child(row)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			sync())
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_signal("changed"):
		sm.changed.connect(func(_a = null) -> void: sync())
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		for s in ["undo_performed", "redo_performed"]:
			if hm.has_signal(s):
				hm.connect(s, func(_a = null) -> void: sync())
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("changed"):
		ic.changed.connect(func(_p = null) -> void: sync())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: restyle())
	_cat.select(_last_cat)
	show_category(_last_cat)
	sync()

# ── construcción ────────────────────────────────────────────────────────────
func _card(title: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "ArtCard_" + title
	FxUI.style_card(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var l := Label.new()
	l.text = tr(title)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", FxUI.FS_TITLE)
	l.add_theme_color_override("font_color", FxUI.c("PANEL_TEXT"))
	v.add_child(l)
	add_child(card)
	return card

func _flow(id: String) -> HFlowContainer:
	var g := HFlowContainer.new()
	g.name = id
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	return g

func _action(id: String, text: String, tip: String, fn: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = tr(text)
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	FxUI.style_add_button(b)
	b.pressed.connect(fn)
	return b

## Botón que es un dibujo: sin teñir (Pro tiñe los iconos) y borde si es el actual.
func _style_pic(b: Button, active: bool) -> void:
	var bd := FxUI.c("ICON_PRIMARY") if active else FxUI.c("BORDER")
	b.add_theme_stylebox_override("normal", FxUI.flat(FxUI.c("INPUT_BG"), 5, bd, 2, 2))
	b.add_theme_stylebox_override("hover", FxUI.flat(FxUI.c("BUTTON_HOVER"), 5, FxUI.c("BORDER_STRONG"), 2, 2))
	b.add_theme_stylebox_override("pressed", FxUI.flat(FxUI.c("BUTTON_PRESSED"), 5, FxUI.c("ICON_PRIMARY"), 2, 2))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
		b.add_theme_color_override(k, Color.WHITE)

static func _strip(e: Array) -> Texture2D:
	var cols: Array = [e[1]] + (e[2] as Array)
	var img := Image.create(112, 32, false, Image.FORMAT_RGBA8)
	for i in cols.size():
		@warning_ignore("integer_division")
		var x := 112 * i / cols.size()
		@warning_ignore("integer_division")
		img.fill_rect(Rect2i(x, 0, 112 * (i + 1) / cols.size() - x, 32), Color("#" + String(cols[i])))
	return ImageTexture.create_from_image(img)

## Una categoría de la galería. Las miniaturas que falten se dibujan de una en
## una, un fotograma cada vez: el panel se abre al instante.
func show_category(i: int) -> void:
	_last_cat = clampi(i, 0, Gen.CATEGORIES.size() - 1)
	if _cat.selected != _last_cat:
		_cat.select(_last_cat)
	for c in _gallery.get_children():
		_gallery.remove_child(c)
		c.queue_free()
	_buttons.clear()
	for id in Gen.ids(_last_cat):
		var b := Button.new()
		b.name = "Gen_" + String(id)
		b.custom_minimum_size = Vector2(THUMB, THUMB)
		b.tooltip_text = tr(Gen.title(id))
		b.focus_mode = Control.FOCUS_NONE
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.icon = _thumbs.get(id)
		b.pressed.connect(choose.bind(id))
		_gallery.add_child(b)
		_buttons[id] = b
	restyle()
	_fill_thumbs(_last_cat)

func _fill_thumbs(cat: int) -> void:
	for id in Gen.ids(cat):
		if _thumbs.has(id):
			continue
		await get_tree().process_frame
		if not is_inside_tree() or cat != _last_cat:
			return
		var img: Image = Gen.thumb(id, THUMB * 2)
		if img:
			_thumbs[id] = ImageTexture.create_from_image(img)
			if is_instance_valid(_buttons.get(id)):
				_buttons[id].icon = _thumbs[id]

func _row(key: String, label: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.name = "Row_" + key
	r.custom_minimum_size = Vector2(0, FxUI.ROW_H)
	var l := Label.new()
	l.text = tr(label)
	FxUI.style_row_label(l)
	r.add_child(l)
	return r

func _mount_controls(id: String, p: Dictionary) -> void:
	var list := Gen.controls(id, p)
	var want := id + str(list.map(func(c) -> String: return c["key"])) + str(p.has("image"))
	if want == _shown:
		return
	_shown = want
	for c in _controls.get_children():
		_controls.remove_child(c)
		c.queue_free()
	_f.clear()
	for c in list:
		var key: String = c["key"]
		var r := _row(key, String(c["label"]))
		if c.has("options"):
			var ob := OptionButton.new()
			ob.name = "F_" + key
			ob.focus_mode = Control.FOCUS_NONE
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ob.size_flags_stretch_ratio = 1.6
			ob.clip_text = true
			for o in c["options"]:
				if o[0] == "image" and not p.has("image"):
					continue   # sin foto no hay tono de foto
				ob.add_item(tr(String(o[1])))
				ob.set_item_metadata(ob.item_count - 1, o[0])
			ob.item_selected.connect(func(i: int) -> void: _put({key: ob.get_item_metadata(i)}))
			ProUIStyle.style_option(ob)
			r.add_child(ob)
			_f[key] = ob
		else:
			var nf: Control = NumField.new("", "", "")
			nf.name = "F_" + key
			nf.min_value = c["min"]
			nf.max_value = c["max"]
			nf.step = c["step"]
			nf.suffix = c["suffix"]
			FxUI.compact_field(nf)
			nf.value_changed.connect(func(v: float) -> void: _put({key: v}))
			nf.scrub_changed.connect(func(v: float) -> void: _live({key: v}))
			r.add_child(nf)
			_f[key] = nf
		_controls.add_child(r)
		if key == "seed":
			_controls.add_child(_action("ArtRandom", "Otra semilla al azar", "El mismo generador con otro reparto", func() -> void:
				_put({"seed": randi() % 100000})))
	if list.any(func(c) -> bool: return c["key"] == "tone"):
		var inv := CheckBox.new()
		inv.name = "F_invert"
		inv.text = tr("Invertir el tono")
		inv.focus_mode = Control.FOCUS_NONE
		FxUI._dress_check(inv)
		inv.toggled.connect(func(on: bool) -> void:
			if not _syncing:
				_put({"invert": on}))
		_controls.add_child(inv)
		_f["invert"] = inv

func _mount_swatches(p: Dictionary) -> void:
	var cols: Array = p["colors"]
	var has_bg := String(p.get("bg", "")) != ""
	var have := _swatches.get_children().filter(func(c) -> bool: return c is ColorPickerButton)
	if have.size() != cols.size() + 1 or bool(_swatches.get_meta("bg", false)) != has_bg:
		for c in _swatches.get_children():
			_swatches.remove_child(c)
			c.queue_free()
		_swatches.set_meta("bg", has_bg)
		have = []
		for i in cols.size() + 1:
			var cp := ColorPickerButton.new()
			cp.name = "Bg" if i == 0 else "Col_%d" % i
			cp.edit_alpha = true
			FxUI.style_swatch(cp)
			cp.size_flags_horizontal = Control.SIZE_FILL
			cp.custom_minimum_size = Vector2(34, 26)
			cp.tooltip_text = tr("Fondo") if i == 0 else tr("Color %d") % i
			var k := i
			cp.color_changed.connect(func(c: Color) -> void: _live(_color_opts(k, c)))
			cp.popup_closed.connect(func() -> void:
				if not _before.is_empty():
					_put(_color_opts(k, cp.color)))
			_swatches.add_child(cp)
			have.append(cp)
		var tools: HBoxContainer = _swatches.get_parent().get_node("ArtColorTools")
		for c in tools.get_children():
			tools.remove_child(c)
			c.queue_free()
		for spec in [["ArtLess", "−", "Quitar el último color", cols.size() > 1, func() -> void: _put({"colors": _colors().slice(0, -1)})],
				["ArtMore", "+", "Añadir un color", cols.size() < MAX_COLORS, func() -> void: _put({"colors": _colors() + [_next_color()]})],
				["ArtNoBg", "Sin fondo", "Quita o pone el fondo", true, func() -> void:
					var g := current()
					if g:
						_put({"bg": "" if String(Art.params(g).get("bg", "")) != "" else "#ffffff"})]]:
			var b := _action(spec[0], spec[1], spec[2], spec[4])
			b.size_flags_horizontal = Control.SIZE_FILL
			b.custom_minimum_size = Vector2(28, 26)
			b.disabled = not spec[3]
			if spec[0] == "ArtNoBg" and not has_bg:
				b.text = tr("Con fondo")
			tools.add_child(b)
	(have[0] as ColorPickerButton).color = Color(String(p["bg"])) if has_bg else Color(1, 1, 1, 0)
	for i in cols.size():
		(have[i + 1] as ColorPickerButton).color = Color(String(cols[i]))

func _color_opts(i: int, c: Color) -> Dictionary:
	if i == 0:
		return {"bg": c}
	var cols := _colors()
	if i <= cols.size():
		cols[i - 1] = "#" + c.to_html(c.a < 1.0)
	return {"colors": cols}

func _colors() -> Array:
	var g := current()
	return (Art.params(g)["colors"] as Array).duplicate() if g else []

func _next_color() -> String:
	var cols := _colors()
	var o: Vector3 = Gen.Palettes.to_lch(Color(String(cols[-1])))
	return "#" + (Gen.Palettes.from_lch(clampf(o.x + (0.18 if o.x < 0.6 else -0.18), 0.15, 0.95), maxf(o.y, 0.09), o.z + 55.0) as Color).to_html(false)

func restyle() -> void:
	ProUIStyle.style_option(_cat)
	var g := current()
	var id := String(Art.params(g)["type"]) if g else ""
	for k in _buttons:
		if is_instance_valid(_buttons[k]):
			_style_pic(_buttons[k], k == id)

# ── selección ───────────────────────────────────────────────────────────────
func _selected() -> Array:
	var sm := get_node_or_null("/root/SelectionManager")
	return sm.get_selected() if sm else []

## El dibujo elegido (o el que contiene la pieza elegida).
func current() -> Node2D:
	var sel := _selected()
	return Art.art_of(sel[0]) if sel.size() == 1 else null

func _pick(n: Node2D) -> void:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		sm.set_selection([n])

func sync() -> void:
	if not is_visible_in_tree() or not _before.is_empty():
		return
	var g := current()
	for c in [_card_set, _card_col, _card_out]:
		c.visible = g != null
	if g == null:
		_info.text = tr("Elige un dibujo: llena la página, o la figura seleccionada. Con una imagen seleccionada, usa sus luces y sombras.")
		restyle()
		return
	_syncing = true
	var p := Art.params(g)
	p.merge(Art.harvest(g), true)
	var id := String(p["type"])
	p = Gen.limited(id, p, Art.size_of(p))   # con separaciones diminutas, la que se dibuja
	_info.text = tr("Un clic en otro dibujo cambia el que tienes seleccionado.")
	_title.text = tr(Gen.title(id))
	_mount_controls(id, p)
	for k in _f:
		if _f[k] is OptionButton:
			for i in _f[k].item_count:
				if String(_f[k].get_item_metadata(i)) == String(p.get(k, "")):
					_f[k].select(i)
		elif _f[k] is CheckBox:
			_f[k].set_pressed_no_signal(bool(p.get(k, false)))
		else:
			_f[k].set_value_no_signal(snappedf(float(p.get(k, 0.0)), 0.01))
	_mount_swatches(p)
	_syncing = false
	restyle()

# ── acciones ────────────────────────────────────────────────────────────────
## Clic en la galería: crea, o cambia el generador del dibujo elegido.
func choose(id: String) -> void:
	var g := current()
	if g:
		if String(Art.params(g)["type"]) != id:
			Art.retype(g, id)
		sync()
		return
	var sel := _selected()
	var at := Art.frame_for(sel[0]) if sel.size() == 1 else {}
	if at.is_empty():
		at = Art.frame_for(_page())
	if at.is_empty():
		return
	var made := Art.make(id, at)
	if made:
		_pick(made)
	sync()

func _page() -> Node2D:
	var sel := _selected()
	var n: Node = sel[0] if not sel.is_empty() else null
	while n and not ("artboard_size" in n):
		n = n.get_parent()
	if n:
		return n as Node2D
	var m := ArtboardManager.find(get_tree())
	return m.get_active_artboard() if m else null

## Un ajuste ya decidido: un paso de deshacer.
func _put(opts: Dictionary) -> void:
	var g := current()
	if g == null or _syncing:
		return
	Art.set_params(g, opts, _before)
	_before = {}
	sync()

## Mientras se arrastra: se ve, sin historial.
func _live(opts: Dictionary) -> void:
	var g := current()
	if g == null or _syncing:
		return
	if _before.is_empty():
		_before = Art.harvest(g)
	var p: Dictionary = (g.get_meta(Art.META) as Dictionary).duplicate(true)
	p.merge(Art.clean(String(p["type"]), opts), true)
	Art.write(g, p, true)
