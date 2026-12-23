# =============================================================================
# RUTA: res://script_gdscript/ui/print_dialog.gd
# DIÁLOGO IMPRIMIR (Ctrl+P): impresora (o «Guardar como PDF»), copias,
# páginas, papel, orientación, escala (ajustar / 100 % / mosaico), doble cara,
# marcas de corte y sangrado, con una vista previa de cómo cae la página en
# la hoja. Recuerda los últimos ajustes. Imprime con print_service.gd.
# =============================================================================
extends Window

const PS = preload("res://script_gdscript/system/print_service.gd")
const PREFS := "user://vectopen_print.cfg"
const PDF_ITEM := "__pdf__"

var ui_printer: OptionButton
var ui_copies: SpinBox
var ui_collate: CheckBox
var ui_pages: OptionButton
var ui_range: LineEdit
var ui_paper: OptionButton
var ui_orient: OptionButton
var ui_scale: OptionButton
var ui_duplex: OptionButton
var ui_marks: CheckBox
var ui_bleed: CheckBox
var ui_summary: Label
var ui_msg: Label
var ui_print: Button
var preview: Control
var _printers: Array = []
var _tree: SceneTree

static func open(tree: SceneTree) -> Window:
	var w: Window = load("res://script_gdscript/ui/print_dialog.gd").new()
	w._tree = tree
	tree.root.add_child(w)
	var tm := tree.root.get_node_or_null("ThemeManager")
	if tm and tm.has_method("adopt"):
		tm.adopt(w.get_node("UiRoot"))
	w.popup_centered(SIZE)
	return w

## Tamaño fijo (antes crecía hasta 1776 px: el aviso «sin impresoras» con
## ajuste de línea y sin ancho se partía palabra a palabra).
const SIZE := Vector2i(780, 520)
const LABEL_W := 118.0

func _init() -> void:
	title = tr("Imprimir")
	name = "PrintDialog"
	exclusive = false
	transient = true
	wrap_controls = false
	min_size = SIZE
	close_requested.connect(queue_free)

func _ready() -> void:
	if _tree == null:
		_tree = get_tree()
	var bg := PanelContainer.new()
	bg.name = "UiRoot"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = ProUIStyle.col("PANEL_BG")
	sb.set_content_margin_all(0)
	bg.add_theme_stylebox_override("panel", sb)
	add_child(bg)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	bg.add_child(h)
	# ── izquierda: ajustes en secciones (como la Configuración) ──
	var lm := MarginContainer.new()
	lm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["margin_left", "margin_top", "margin_bottom"]:
		lm.add_theme_constant_override(k, 20)
	lm.add_theme_constant_override("margin_right", 18)
	h.add_child(lm)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 6)
	lm.add_child(left)
	_form = left
	_section("Impresora")
	ui_printer = _opt(left, "Impresora", [])
	ui_printer.name = "Printer"
	var cp := HBoxContainer.new()
	cp.add_theme_constant_override("separation", 10)
	ui_copies = SpinBox.new()
	ui_copies.name = "Copies"
	ui_copies.min_value = 1
	ui_copies.max_value = 999
	ui_copies.value = 1
	ui_copies.custom_minimum_size.x = 90
	cp.add_child(ui_copies)
	ui_collate = CheckBox.new()
	ui_collate.name = "Collate"
	ui_collate.text = tr("Intercaladas")
	ui_collate.button_pressed = true
	cp.add_child(ui_collate)
	_row(left, "Copias", cp)
	_section("Páginas y papel")
	var pg := HBoxContainer.new()
	pg.add_theme_constant_override("separation", 6)
	ui_pages = OptionButton.new()
	ui_pages.name = "Pages"
	ui_pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Todas", "Página actual", "Rango"]:
		ui_pages.add_item(tr(t))
	pg.add_child(ui_pages)
	ui_range = LineEdit.new()
	ui_range.name = "Range"
	ui_range.placeholder_text = "1-3, 5"
	ui_range.custom_minimum_size.x = 90
	ui_range.editable = false
	pg.add_child(ui_range)
	_row(left, "Páginas", pg)
	ui_paper = _opt(left, "Papel", ["Tamaño del documento", "A4", "A3", "A5", "Letter", "Legal", "Tabloid"])
	ui_paper.name = "Paper"
	ui_orient = _opt(left, "Orientación", ["Automática", "Vertical", "Horizontal"])
	ui_orient.name = "Orientation"
	ui_scale = _opt(left, "Escala", ["Ajustar al papel", "Tamaño real (100 %)", "Mosaico (cartel en varias hojas)"])
	ui_scale.name = "Scale"
	_section("Acabado")
	ui_duplex = _opt(left, "Doble cara", ["No", "Borde largo", "Borde corto"])
	ui_duplex.name = "Duplex"
	var mk := HBoxContainer.new()
	mk.add_theme_constant_override("separation", 16)
	ui_marks = CheckBox.new()
	ui_marks.name = "Marks"
	ui_marks.text = tr("Marcas de corte")
	mk.add_child(ui_marks)
	ui_bleed = CheckBox.new()
	ui_bleed.name = "Bleed"
	ui_bleed.text = tr("Con sangrado")
	mk.add_child(ui_bleed)
	_row(left, "Imprenta", mk)
	ui_msg = Label.new()
	ui_msg.name = "Message"
	ui_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_msg.custom_minimum_size.x = 300   # sin esto la ventana crecía a lo alto
	ui_msg.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	ui_msg.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	left.add_child(gap)
	left.add_child(ui_msg)
	# ── derecha: vista previa en una tarjeta + botones ──
	var side := PanelContainer.new()
	side.name = "Side"
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = ProUIStyle.col("PANEL_SURFACE").darkened(0.03)
	ssb.border_color = ProUIStyle.col("BORDER")
	ssb.border_width_left = 1
	ssb.set_content_margin_all(18)
	side.add_theme_stylebox_override("panel", ssb)
	side.custom_minimum_size.x = 290
	h.add_child(side)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	side.add_child(right)
	var pt := Label.new()
	pt.text = tr("Vista previa")
	pt.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 1)
	pt.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	right.add_child(pt)
	preview = SheetPreview.new()
	preview.name = "Preview"
	preview.custom_minimum_size = Vector2(250, 300)
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(preview)
	ui_summary = Label.new()
	ui_summary.name = "Summary"
	ui_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_summary.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	ui_summary.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	right.add_child(ui_summary)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 8)
	var cancel := Button.new()
	cancel.name = "Cancel"
	cancel.text = tr("Cancelar")
	cancel.custom_minimum_size = Vector2(96, 30)
	cancel.pressed.connect(queue_free)
	btns.add_child(cancel)
	ui_print = Button.new()
	ui_print.name = "Print"
	ui_print.text = tr("Imprimir")
	ui_print.custom_minimum_size = Vector2(110, 30)
	ui_print.pressed.connect(do_print)
	btns.add_child(ui_print)
	right.add_child(btns)
	_style_controls(bg, cancel)
	_fill_printers()
	_load_prefs()
	for o in [ui_printer, ui_pages, ui_paper, ui_orient, ui_scale, ui_duplex]:
		(o as OptionButton).item_selected.connect(func(_i: int) -> void: _refresh())
	for c in [ui_marks, ui_bleed, ui_collate]:
		(c as CheckBox).toggled.connect(func(_b: bool) -> void: _refresh())
	ui_range.text_changed.connect(func(_t: String) -> void: _refresh())
	ui_copies.value_changed.connect(func(_v: float) -> void: _refresh())
	_refresh()

var _form: VBoxContainer

func _section(text: String) -> void:
	var l := Label.new()
	l.text = tr(text)
	l.custom_minimum_size.y = 28 if _form.get_child_count() > 0 else 18
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE + 1)
	l.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	_form.add_child(l)

## Fila «etiqueta · control» con la etiqueta de ancho fijo (todo alineado).
func _row(parent: Control, label: String, c: Control) -> void:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var l := Label.new()
	l.text = tr(label)
	l.custom_minimum_size.x = LABEL_W
	l.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	l.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	r.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(c)
	parent.add_child(r)

func _opt(parent: Control, label: String, items: Array) -> OptionButton:
	var o := OptionButton.new()
	for t in items:
		o.add_item(tr(String(t)))
	_row(parent, label, o)
	return o

## Mismo aspecto que la Configuración: desplegables, campos y casillas del
## tema; Cancelar neutro e Imprimir botón principal (acento).
func _style_controls(root_node: Control, cancel: Button) -> void:
	for n in root_node.find_children("*", "", true, false):
		if n is OptionButton:
			ProUIStyle.style_option(n)
		elif n is CheckBox:
			ProUIStyle.style_check(n)
			for st in ["normal", "hover", "pressed", "hover_pressed"]:
				n.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		elif n is SpinBox:
			ProUIStyle.style_line_edit((n as SpinBox).get_line_edit())
		elif n is LineEdit and not (n.get_parent() is SpinBox):
			ProUIStyle.style_line_edit(n)
	load("res://script_gdscript/ui/components/tool_panel_style.gd").style_action(cancel)
	cancel.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	var acc := ProUIStyle.col("ACCENT")
	for st in ["normal", "hover", "pressed", "disabled"]:
		var c := acc
		match st:
			"hover": c = acc.lightened(0.08)
			"pressed": c = acc.darkened(0.12)
			"disabled": c = Color(acc, 0.45)
		var b := ProUIStyle.flat(c, 6, c, 12, 4)
		ui_print.add_theme_stylebox_override(st, b)
	ui_print.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		ui_print.add_theme_color_override(k, Color.WHITE)
	ui_print.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)

func _fill_printers() -> void:
	var info := PS.printers()
	_printers = info["list"]
	ui_printer.clear()
	for p in _printers:
		ui_printer.add_item(String(p))
		ui_printer.set_item_metadata(ui_printer.item_count - 1, String(p))
	ui_printer.add_item(tr("Guardar como PDF…"))
	ui_printer.set_item_metadata(ui_printer.item_count - 1, PDF_ITEM)
	var def := String(info["default"])
	ui_printer.select(maxi(0, _printers.find(def)) if def != "" else ui_printer.item_count - 1)
	if _printers.is_empty():
		ui_msg.text = tr("No hay impresoras instaladas (%s). Puedes guardar un PDF para imprimirlo después.") % (String(info["error"]) if String(info["error"]) != "" else tr("ninguna en el sistema"))

## Ajustes elegidos, en el formato de print_service.
func settings() -> Dictionary:
	var papers := ["document", "A4", "A3", "A5", "Letter", "Legal", "Tabloid"]
	return {
		"copies": int(ui_copies.value),
		"collate": ui_collate.button_pressed,
		"pages": ["all", "current", "range"][ui_pages.selected],
		"range": ui_range.text,
		"paper": papers[maxi(ui_paper.selected, 0)],
		"orientation": ["auto", "portrait", "landscape"][maxi(ui_orient.selected, 0)],
		"scale": ["fit", "actual", "tile"][maxi(ui_scale.selected, 0)],
		"duplex": ["", "long", "short"][maxi(ui_duplex.selected, 0)],
		"marks": ui_marks.button_pressed,
		"bleed": ui_bleed.button_pressed,
		"title": _doc_title(),
	}

func printer() -> String:
	var m = ui_printer.get_item_metadata(ui_printer.selected) if ui_printer.selected >= 0 else PDF_ITEM
	return String(m)

func _doc_title() -> String:
	var sm := _tree.root.get_node_or_null("SaveManager") if _tree else null
	var p := String(sm.get("current_path")) if sm and "current_path" in sm else ""
	return p.get_file().get_basename() if p != "" else "Vectopen"

func _pages_all() -> Array:
	var mgr := ArtboardManager.find(_tree) if _tree else null
	return mgr.all_artboards() if mgr else []

func _current_page() -> Node:
	var mgr := ArtboardManager.find(_tree) if _tree else null
	return mgr.active_artboard if mgr else null

func pages() -> Array:
	return PS.pick_pages(_pages_all(), _current_page(), settings())

func _refresh() -> void:
	ui_range.editable = ui_pages.selected == 2
	var st := settings()
	var pgs := pages()
	var n_sheets := 0
	var first: Dictionary = {}
	for ab in pgs:
		var page_sz: Vector2 = ab.artboard_size
		var d := {"size": page_sz, "items": []}
		var sh := PS.sheets_for(d, st)
		if first.is_empty() and not sh.is_empty():
			first = {"page": page_sz, "sheet": sh[0]["size"], "n": sh.size(), "trim": sh[0].get("trim")}
		n_sheets += sh.size()
	var copies := int(ui_copies.value)
	ui_summary.text = tr("%d página(s) · %d hoja(s) × %d copia(s)") % [pgs.size(), n_sheets, copies]
	ui_print.disabled = pgs.is_empty()
	ui_print.text = tr("Guardar PDF") if printer() == PDF_ITEM else tr("Imprimir")
	preview.set("info", first)
	preview.set("tile", String(st["scale"]) == "tile")
	preview.set("tex", _sheet_texture(pgs, st))
	preview.queue_redraw()

var _tex_key := ""
var _fx := {}         # página → efectos ya dibujados (a baja resolución)
var _tex: Texture2D = null

## Miniatura de la PRIMERA HOJA tal como se imprimirá (mismo código que el
## PDF: papel, escala, mosaico, marcas). Antes la vista previa era un
## rectángulo azul vacío.
func _sheet_texture(pgs: Array, st: Dictionary) -> Texture2D:
	if pgs.is_empty():
		return null
	var ab: Node2D = pgs[0]
	var key := "%s|%s|%s" % [ab.get_instance_id(), str(st), ab.get_child_count()]
	if key == _tex_key:
		return _tex
	_tex_key = key
	_tex = null
	if ab.has_method("wake_now"):
		ab.wake_now()
	var VE = load("res://script_gdscript/system/vector_export.gd")
	var id := ab.get_instance_id()
	if not _fx.has(id):
		_fx[id] = {}
		_load_fx(ab)   # sin await: llega un instante después y repinta
	var pd: Dictionary = VE.collect(ab, false, [], _fx[id])
	var st2 := st.duplicate()
	if "bleed" in ab and not st2.has("bleed_px"):
		st2["bleed_px"] = float(ab.bleed)
	var sh: Array = PS.sheets_for(pd, st2)
	if sh.is_empty():
		return null
	var sheet: Dictionary = sh[0].duplicate()
	# el motor SVG de Godot no pinta <pattern>: en la VISTA PREVIA la figura
	# lleva el color medio de su patrón (el PDF / la impresión sí lo llevan)
	var items: Array = []
	for it in sheet["items"]:
		if it is Dictionary and it.has("pattern"):
			var c: Dictionary = it.duplicate()
			c.erase("pattern")
			items.append(c)
		else:
			items.append(it)
	sheet["items"] = items
	var sz: Vector2 = sheet["size"]
	var img := Image.new()
	var k := 520.0 / maxf(sz.x, sz.y)
	# texto → contornos: el motor SVG de Godot no dibuja <text>
	if img.load_svg_from_string(VE.to_svg(VE.texts_to_curves(sheet)), k) == OK:
		_tex = ImageTexture.create_from_image(img)
	return _tex

## Efectos, filtros y 3D de la hoja en la vista previa (la impresión los
## vuelve a dibujar a su resolución).
func _load_fx(ab: Node2D) -> void:
	var sz: Vector2 = ab.artboard_size
	var k := clampf(520.0 / maxf(sz.x, sz.y), 0.05, 1.0)
	var r: Dictionary = await load("res://script_gdscript/system/export_raster.gd").prepare(ab, [], "PDF", {"effects_scale": k})
	if not r.is_empty() and is_instance_valid(ab):
		_fx[ab.get_instance_id()] = r
		_tex_key = ""
		_refresh()

func do_print() -> void:
	var st := settings()
	var pgs := pages()
	if pgs.is_empty():
		ui_msg.text = tr("No hay páginas que imprimir (revisa el rango).")
		return
	_save_prefs()
	if printer() == PDF_ITEM:
		var fd := FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.filters = PackedStringArray(["*.pdf ; PDF"])
		fd.current_file = _doc_title() + ".pdf"
		add_child(fd)
		fd.file_selected.connect(func(p: String) -> void:
			save_pdf(p)
			fd.queue_free())
		fd.canceled.connect(fd.queue_free)
		fd.popup_centered(Vector2i(800, 520))
		return
	var r := PS.print_document(pgs, printer(), st, await PS.prepare(pgs))
	_notice("info" if r["ok"] else "error", (tr("Enviado a %s") % printer()) if r["ok"] else (tr("No se pudo imprimir: %s") % String(r["message"])))
	if r["ok"]:
		queue_free()
	else:
		ui_msg.text = tr("No se pudo imprimir: %s") % String(r["message"])

## Guarda el PDF de impresión (mismas hojas que se imprimirían).
func save_pdf(path: String) -> bool:
	var pgs := pages()
	var bytes := PS.build_pdf(pgs, settings(), await PS.prepare(pgs))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		ui_msg.text = tr("No se pudo guardar el PDF.")
		return false
	f.store_buffer(bytes)
	f.close()
	_notice("info", tr("PDF guardado: %s") % path.get_file())
	return true

func _notice(level: String, msg: String) -> void:
	var un := _tree.root.get_node_or_null("UserNotices") if _tree else null
	if un and un.has_method("show_notice"):
		un.show_notice(level, msg)

func _save_prefs() -> void:
	var cfg := ConfigFile.new()
	var st := settings()
	for k in st:
		if k != "title" and k != "range":
			cfg.set_value("print", k, st[k])
	cfg.set_value("print", "printer", printer())
	cfg.save(PREFS)

func _load_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS) != OK:
		return
	var p := String(cfg.get_value("print", "printer", ""))
	for i in ui_printer.item_count:
		if String(ui_printer.get_item_metadata(i)) == p:
			ui_printer.select(i)
	ui_copies.value = int(cfg.get_value("print", "copies", 1))
	ui_collate.button_pressed = bool(cfg.get_value("print", "collate", true))
	ui_paper.select(maxi(0, ["document", "A4", "A3", "A5", "Letter", "Legal", "Tabloid"].find(String(cfg.get_value("print", "paper", "document")))))
	ui_orient.select(maxi(0, ["auto", "portrait", "landscape"].find(String(cfg.get_value("print", "orientation", "auto")))))
	ui_scale.select(maxi(0, ["fit", "actual", "tile"].find(String(cfg.get_value("print", "scale", "fit")))))
	ui_duplex.select(maxi(0, ["", "long", "short"].find(String(cfg.get_value("print", "duplex", "")))))
	ui_marks.button_pressed = bool(cfg.get_value("print", "marks", false))
	ui_bleed.button_pressed = bool(cfg.get_value("print", "bleed", false))


## Vista previa: la hoja, la página encima (escala / mosaico) y la línea de corte.
class SheetPreview extends Control:
	var info: Dictionary = {}
	var tile := false
	var tex: Texture2D = null

	func _draw() -> void:
		var r := Rect2(Vector2(10, 10), size - Vector2(20, 20))
		if info.is_empty():
			draw_string(ThemeDB.fallback_font, r.get_center() - Vector2(40, 0), "—", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ProUIStyle.col("TEXT_SECONDARY"))
			return
		var sheet: Vector2 = info["sheet"]
		var k := minf(r.size.x / sheet.x, r.size.y / sheet.y)
		var sr := Rect2(r.position + (r.size - sheet * k) * 0.5, sheet * k)
		draw_rect(Rect2(sr.position + Vector2(3, 3), sr.size), Color(0, 0, 0, 0.25))
		draw_rect(sr, Color.WHITE)
		draw_rect(sr, ProUIStyle.col("BORDER"), false, 1.0)
		if tile:
			var n := int(info.get("n", 1))
			draw_string(ThemeDB.fallback_font, sr.position + Vector2(8, 18), "1 / %d" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.3, 0.3, 0.35))
		if tex:
			draw_texture_rect(tex, sr, false)
			if tile:
				var n2 := int(info.get("n", 1))
				draw_string(ThemeDB.fallback_font, sr.position + Vector2(8, 18), "1 / %d" % n2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.3, 0.3, 0.35))
			draw_rect(sr, ProUIStyle.col("BORDER"), false, 1.0)
			return
		var t = info.get("trim")
		if t is Rect2:
			var tr2 := Rect2(sr.position + (t as Rect2).position * k, (t as Rect2).size * k)
			draw_rect(tr2, Color(0.85, 0.87, 0.95), true)
			draw_rect(tr2, Color(0.35, 0.4, 0.6), false, 1.0)
		else:
			draw_rect(sr.grow(-4), Color(0.85, 0.87, 0.95), true)
