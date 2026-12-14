# =============================================================================
# VECTOPEN — RETÍCULA DE PÁGINA (márgenes, columnas, medianil, sangrado) VAL-06
# RUTA: res://script_gdscript/ui/components/page_layout_section.gd
#
# En la pestaña Páginas había «Sangrado» y «Márgenes» que no estaban conectados
# a nada. Ahora editan la retícula de la página activa (o de todas, como el
# «Configurar documento» de InDesign), con deshacer; las guías se dibujan en la
# página y no se imprimen ni se exportan. Medidas en la MISMA unidad que el
# editor: px por defecto (2026-12-14; antes siempre mm mientras la página y el
# inspector van en px); selector px / mm / cm / m / in / pt / pc junto al
# título (se recuerda).
# =============================================================================
class_name PageLayoutSection
extends VBoxContainer

const PX_PER_MM := 96.0 / 25.4
const CFG := "user://vectopen_ui.cfg"
## px de documento (96 ppp) por cada unidad. "px" es la del editor.
const UNITS := {"px": 1.0, "mm": 96.0 / 25.4, "cm": 96.0 / 2.54, "m": 9600.0 / 2.54,
	"in": 96.0, "pt": 96.0 / 72.0, "pc": 16.0}
const UNIT_NAMES := {"px": "px · píxeles", "mm": "mm · milímetros", "cm": "cm · centímetros",
	"m": "m · metros", "in": "in · pulgadas", "pt": "pt · puntos", "pc": "pc · picas"}
## Unidad mostrada (px por defecto, como el resto del editor).
var unit := "px"
var opt_unit: OptionButton

var f_margin: NumericField
var f_columns: NumericField
var f_gutter: NumericField
var f_bleed: NumericField
var chk_all: CheckBox
var _title: Label
var _labels: Array[Label] = []
var _guard := false
var _tick := 0

func _init() -> void:
	name = "PageLayoutSection"

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		unit = String(cf.get_value("page_layout", "unit", "px"))
		if not UNITS.has(unit):
			unit = "px"
	var head := HBoxContainer.new()
	add_child(head)
	_title = Label.new()
	_title.text = tr("RETÍCULA")
	_title.add_theme_font_size_override("font_size", 10)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	opt_unit = OptionButton.new()
	opt_unit.name = "LayoutUnit"
	opt_unit.tooltip_text = tr("Unidad de la retícula")
	opt_unit.focus_mode = Control.FOCUS_NONE
	var i := 0
	for u in UNITS:
		opt_unit.add_item(u, i)
		opt_unit.set_item_metadata(i, u)
		opt_unit.set_item_tooltip(i, tr(UNIT_NAMES[u]))
		i += 1
	opt_unit.select(UNITS.keys().find(unit))
	opt_unit.add_theme_font_size_override("font_size", 10)
	opt_unit.item_selected.connect(func(idx: int) -> void: set_unit(String(opt_unit.get_item_metadata(idx))))
	head.add_child(opt_unit)
	f_margin = _row(tr("Márgenes"), "", 0.0, 2000.0, 1.0, "LayoutMargin")
	f_columns = _row(tr("Columnas"), "", 1.0, 24.0, 1.0, "LayoutColumns")
	f_columns.decimals = 0
	f_gutter = _row(tr("Medianil"), "", 0.0, 500.0, 0.5, "LayoutGutter")
	f_bleed = _row(tr("Sangrado"), "", 0.0, 500.0, 0.5, "LayoutBleed")
	_apply_unit_ui()
	chk_all = CheckBox.new()
	chk_all.name = "LayoutAllPages"
	chk_all.text = tr("Aplicar a todas las páginas")
	chk_all.button_pressed = true
	chk_all.focus_mode = Control.FOCUS_NONE
	chk_all.add_theme_font_size_override("font_size", 11)
	add_child(chk_all)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _restyle())
	_restyle()
	refresh()

func _row(text: String, suffix: String, mn: float, mx: float, step: float, nm: String) -> NumericField:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 11)
	row.add_child(l)
	_labels.append(l)
	var f := NumericField.new("", suffix, mn, mx, step)
	f.name = nm
	f.decimals = 1
	f.custom_minimum_size = Vector2(84, 24)
	f.value_changed.connect(func(_v: float) -> void: _apply())
	row.add_child(f)
	return f

## px de documento por unidad mostrada.
func factor() -> float:
	return float(UNITS.get(unit, 1.0))

## Cambia la unidad (px / mm), la guarda y vuelve a mostrar los valores.
func set_unit(u: String) -> void:
	unit = u if UNITS.has(u) else "px"
	var cf := ConfigFile.new()
	cf.load(CFG)
	cf.set_value("page_layout", "unit", unit)
	cf.save(CFG)
	if opt_unit:
		opt_unit.select(UNITS.keys().find(unit))
	_apply_unit_ui()
	refresh()

func _apply_unit_ui() -> void:
	var suf := " " + unit
	for f in [f_margin, f_gutter, f_bleed]:
		if f == null:
			continue
		f.suffix = suf
		if f._lbl_suffix:
			f._lbl_suffix.text = suf
			f._lbl_suffix.visible = true
		# Decimales según el tamaño de la unidad (1 m = 3780 px → 3 decimales)
		var k := factor()
		f.decimals = 0 if k <= 1.0 else (1 if k < 10.0 else (2 if k < 100.0 else 3))
		f.step = 1.0 if k <= 1.0 else (0.5 if k < 10.0 else (0.05 if k < 100.0 else 0.001))

func _restyle() -> void:
	load("res://script_gdscript/ui/panels/effects/fx_ui.gd").style_section_title(_title)
	for l in _labels:
		l.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	ProUIStyle.style_check(chk_all)   # interruptor, como en toda la app
	chk_all.add_theme_font_size_override("font_size", 11)

func _active() -> Node:
	var cv = get_tree().get_first_node_in_group("_vectopen_canvas") if is_inside_tree() else null
	var m = cv.get_node_or_null("manager_script") if cv else null
	return m.get_active_artboard() if m and m.has_method("get_active_artboard") else null

func _targets() -> Array:
	if chk_all.button_pressed:
		return get_tree().get_nodes_in_group("artboards").filter(func(ab): return "layout_margin" in ab)
	var a := _active()
	return [a] if a else []

func refresh() -> void:
	var a := _active()
	if a == null or not ("layout_margin" in a):
		return
	_guard = true
	f_margin.set_value_silent(a.layout_margin / factor())
	f_columns.set_value_silent(a.layout_columns)
	f_gutter.set_value_silent(a.layout_gutter / factor())
	f_bleed.set_value_silent(a.bleed / factor())
	_guard = false

func _process(_d: float) -> void:
	_tick += 1
	if _tick % 20 == 0 and is_visible_in_tree():
		refresh()

func _apply() -> void:
	if _guard:
		return
	var fk := factor()
	var want := {"layout_margin": f_margin.value * fk, "layout_columns": int(f_columns.value),
		"layout_gutter": f_gutter.value * fk, "bleed": f_bleed.value * fk}
	var targets := _targets()
	var before: Array = []
	for a in targets:
		var b := {}
		for k in want:
			b[k] = a.get(k)
		before.append(b)
	var do_fn := func() -> void:
		for a in targets:
			if is_instance_valid(a):
				for k in want:
					a.set(k, want[k])
	var undo_fn := func() -> void:
		for i in targets.size():
			if is_instance_valid(targets[i]):
				for k in before[i]:
					targets[i].set(k, before[i][k])
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Retícula de página")
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()
	do_fn.call()
