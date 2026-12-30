# =============================================================================
# RUTA: res://script_gdscript/ui/recolor_dialog.gd
# RECOLOREAR ILUSTRACIÓN…: los colores de la selección, cada uno con su color
# nuevo, y ajustes de tono / saturación / luminosidad para todos a la vez.
# PALETA (0.3.3): una armonía calculada (palettes.gd) a partir de un color; se
# reparte por claridad, así el dibujo conserva sus luces y sombras.
# Vista previa EN VIVO (se ve en el lienzo mientras se ajusta); Aceptar deja
# un único paso de deshacer; Cancelar lo devuelve todo.
# =============================================================================
extends Window

const _Palettes = preload("res://script_gdscript/shapes/palettes.gd")

var api
var nodes: Array = []
var _rows: Array = []            # [{from: Color, picker: ColorPickerButton}]
var s_hue: HSlider
var s_sat: HSlider
var s_light: HSlider
var pal_kind: OptionButton
var pal_base: ColorPickerButton
var pal_keep: CheckBox
var _pal_strip: HBoxContainer
var _pal_tools: Array = []
var _variant := 0
var _applied := false
var _hm: Node

static func open(tree: SceneTree, sel: Array) -> Window:
	var w: Window = load("res://script_gdscript/ui/recolor_dialog.gd").new()
	var pm := tree.root.get_node_or_null("PluginManager")
	w.api = pm.api if pm else null
	w.nodes = sel.duplicate()
	tree.root.add_child(w)
	var tm := tree.root.get_node_or_null("ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(w.get_node("UiRoot"))
	w.popup_centered(Vector2i(420, 600))
	return w

func _init() -> void:
	title = tr("Recolorear ilustración")
	name = "RecolorDialog"
	transient = true
	wrap_controls = true
	min_size = Vector2i(380, 420)
	close_requested.connect(cancel)

func _ready() -> void:
	_hm = get_node_or_null("/root/HistoryManager")
	var bg := PanelContainer.new()
	bg.name = "UiRoot"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = ProUIStyle.col("PANEL_BG")
	sb.set_content_margin_all(12)
	bg.add_theme_stylebox_override("panel", sb)
	add_child(bg)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	bg.add_child(v)
	var info := Label.new()
	info.name = "Info"
	v.add_child(info)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size.y = 180
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.name = "Colors"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var cols: Array = api.artwork_colors(nodes) if api else []
	info.text = tr("%d colores en %d objeto(s)") % [cols.size(), nodes.size()]
	for e in cols:
		var row := HBoxContainer.new()
		var from := ColorRect.new()
		from.color = e["color"]
		from.custom_minimum_size = Vector2(40, 22)
		row.add_child(from)
		var arrow := Label.new()
		arrow.text = "→"
		row.add_child(arrow)
		var pick := ColorPickerButton.new()
		pick.name = "To_" + (e["color"] as Color).to_html(false)
		pick.color = e["color"]
		pick.edit_alpha = false
		pick.custom_minimum_size = Vector2(80, 22)
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.color_changed.connect(func(_c: Color) -> void: preview())
		row.add_child(pick)
		var cnt := Label.new()
		cnt.text = "×%d" % int(e["count"])
		cnt.add_theme_font_size_override("font_size", 10)
		row.add_child(cnt)
		list.add_child(row)
		_rows.append({"from": e["color"], "picker": pick})
	if not _rows.is_empty():
		_build_palette(v)
	var grid := GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	s_hue = _slider(grid, "Tono", -180, 180, "Hue")
	s_sat = _slider(grid, "Saturación", -100, 100, "Saturation")
	s_light = _slider(grid, "Luminosidad", -100, 100, "Lightness")
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	var reset := Button.new()
	reset.name = "Reset"
	reset.text = tr("Restablecer")
	reset.pressed.connect(func() -> void:
		for r in _rows:
			(r["picker"] as ColorPickerButton).color = r["from"]
		if pal_kind:
			pal_kind.select(0)
			_sync_palette([])
		for s in [s_hue, s_sat, s_light]:
			s.set_value_no_signal(0)
		preview())
	btns.add_child(reset)
	var cancel_b := Button.new()
	cancel_b.name = "Cancel"
	cancel_b.text = tr("Cancelar")
	cancel_b.pressed.connect(cancel)
	btns.add_child(cancel_b)
	var ok := Button.new()
	ok.name = "Ok"
	ok.text = tr("Aceptar")
	ok.pressed.connect(accept)
	btns.add_child(ok)
	v.add_child(btns)
	for b in bg.find_children("*", "Button", true, false):
		if not (b is ColorPickerButton or b is OptionButton or b is CheckBox):
			_pad_button(b)
	for lbl in bg.find_children("*", "Label", true, false):
		(lbl as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))

## Botón con aire a los lados (el del tema va pegado al texto).
func _pad_button(b: Button) -> void:
	for k in ["normal", "hover", "pressed", "disabled"]:
		var sb := b.get_theme_stylebox(k).duplicate() as StyleBox
		sb.content_margin_left = 12.0
		sb.content_margin_right = 12.0
		b.add_theme_stylebox_override(k, sb)

# ── paleta ──────────────────────────────────────────────────────────────────
func _build_palette(v: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var l := Label.new()
	l.text = tr("Paleta")
	row.add_child(l)
	pal_kind = OptionButton.new()
	pal_kind.name = "PaletteKind"
	pal_kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_kind.clip_text = true
	pal_kind.add_item(tr("Sin cambiar"))
	for k in _Palettes.KINDS:
		pal_kind.add_item(tr(String(k[1])))
	pal_kind.item_selected.connect(func(_i: int) -> void:
		_variant = 0
		apply_palette())
	row.add_child(pal_kind)
	pal_base = ColorPickerButton.new()
	pal_base.name = "PaletteBase"
	pal_base.edit_alpha = false
	pal_base.custom_minimum_size = Vector2(44, 22)
	pal_base.tooltip_text = tr("Color de partida de la paleta")
	# de partida, el color que más se usa y no es blanco, negro ni gris
	pal_base.color = _rows[0]["from"]
	for r in _rows:
		if not _Palettes.is_neutral(r["from"]):
			pal_base.color = r["from"]
			break
	pal_base.color_changed.connect(func(_c: Color) -> void: apply_palette())
	row.add_child(pal_base)
	var more := Button.new()
	more.name = "PaletteShuffle"
	more.text = tr("Otra variante")
	more.pressed.connect(func() -> void:
		_variant += 1
		apply_palette())
	row.add_child(more)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	v.add_child(row2)
	_pal_strip = HBoxContainer.new()
	_pal_strip.name = "PaletteStrip"
	_pal_strip.add_theme_constant_override("separation", 0)
	_pal_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pal_strip.custom_minimum_size.y = 22
	row2.add_child(_pal_strip)
	var save := Button.new()
	save.name = "PaletteSave"
	save.text = tr("Guardar en muestras")
	save.pressed.connect(func() -> void:
		var list := PaletteSaveGrid.load_entries()
		for c in palette():
			if not list.any(func(e) -> bool: return e is Color and (e as Color).is_equal_approx(c)):
				list.append(c)
		PaletteSaveGrid._commit_static(get_tree(), list)
		save.disabled = true)
	row2.add_child(save)
	pal_keep = CheckBox.new()
	pal_keep.name = "PaletteKeep"
	pal_keep.text = tr("Conservar blanco, negro y grises")
	pal_keep.button_pressed = true
	pal_keep.toggled.connect(func(_on: bool) -> void: apply_palette())
	v.add_child(pal_keep)
	_pal_tools = [more, save, pal_keep, row2]
	_sync_palette([])

## La paleta elegida ([] = sin cambiar): un color por cada color a cambiar.
func palette() -> Array:
	var i := pal_kind.selected - 1 if pal_kind else -1
	if i < 0:
		return []
	var n := 0
	for r in _rows:
		n += int(not (pal_keep.button_pressed and _Palettes.is_neutral(r["from"])))
	return _Palettes.make(String(_Palettes.KINDS[i][0]), pal_base.color, clampi(n, 3, 24), _variant)

func apply_palette() -> void:
	var pal := palette()
	var map: Dictionary = _Palettes.assign(_rows.map(func(r) -> Color: return r["from"]), pal, pal_keep.button_pressed)
	for r in _rows:
		(r["picker"] as ColorPickerButton).color = map.get((r["from"] as Color).to_html(false), r["from"])
	_sync_palette(pal)
	preview()

func _sync_palette(pal: Array) -> void:
	for c in _pal_strip.get_children():
		_pal_strip.remove_child(c)
		c.queue_free()
	for c in pal:
		var cr := ColorRect.new()
		cr.color = c
		cr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pal_strip.add_child(cr)
	for t in _pal_tools:
		if t is BaseButton and t.name == "PaletteSave":
			t.disabled = false
		(t as Control).visible = not pal.is_empty()

func _slider(grid: GridContainer, label: String, lo: float, hi: float, nm: String) -> HSlider:
	var l := Label.new()
	l.text = tr(label)
	grid.add_child(l)
	var s := HSlider.new()
	s.name = nm
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.custom_minimum_size.x = 220
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER   # alineada con su rótulo
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v: float) -> void: preview())
	grid.add_child(s)
	return s

func mapping() -> Dictionary:
	var m := {}
	for r in _rows:
		var to: Color = (r["picker"] as ColorPickerButton).color
		if not to.is_equal_approx(r["from"]):
			m[(r["from"] as Color).to_html(false)] = to
	return m

func adjust() -> Dictionary:
	return {"hue": s_hue.value, "saturation": s_sat.value, "lightness": s_light.value}

## Vista previa: deshace la anterior y aplica la actual (un solo paso vivo).
func preview() -> void:
	if api == null:
		return
	if _applied and _hm:
		_hm.undo()
		_applied = false
	var n: int = api.recolor(nodes, mapping(), adjust())
	_applied = n > 0

func accept() -> void:
	_applied = false   # se queda (un paso de deshacer en el historial)
	queue_free()

func cancel() -> void:
	if _applied and _hm:
		_hm.undo()
	_applied = false
	queue_free()
