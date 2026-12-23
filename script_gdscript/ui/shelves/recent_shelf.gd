# =============================================================================
# RUTA: res://script_gdscript/ui/shelves/recent_shelf.gd
# TRABAJOS RECIENTES al iniciar: una fila abajo con la vista previa, el nombre
# y la fecha de cada documento; un clic lo abre. Se quita sola al empezar a
# trabajar (abrir, dibujar, elegir otra herramienta) o con la ×. «Abrir…» busca
# cualquier otro archivo del disco.
# =============================================================================
extends "res://script_gdscript/ui/shelves/bottom_shelf.gd"

const Previews = preload("res://script_gdscript/ui/shelves/recent_previews.gd")
const DOC_EXTS := ["vtp", "vtc", "vectopen"]
const MAX_CARDS := 10
const CARD := Vector2(136, 116)

var previews: Previews
var _cards := {}   # ruta → Button
var _title: Label
var _btn_close: Button
var _btn_open: Button
var _dialog: FileDialog

func _build() -> void:
	name = "RecentShelf"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_title = Label.new()
	_title.name = "Title"
	_title.text = tr("Trabajos recientes")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_theme_constant_override("separation", 6)
	_btn_open = small_button("Open", "res://icon/UI/folder.svg", "Abrir un archivo del disco")
	_btn_open.text = tr("Abrir…")
	_btn_open.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_btn_open.add_theme_font_size_override("font_size", 11)
	_btn_open.pressed.connect(func() -> void: browse())
	head.add_child(_btn_open)
	_btn_close = small_button("Close", "res://icon/UI/close.svg", "Cerrar")
	_btn_close.pressed.connect(close)
	head.add_child(_btn_close)
	col.add_child(scroll)
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge:
		ge.data_tool_changed.connect(func(t: String) -> void:
			if not (t in ["move", "select", "hand"]):
				close())
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.save_state_changed.connect(func(_m: bool) -> void: close())
		sm.project_loaded.connect(func(_p: String) -> void: close())
	if previews:
		previews.ready_for.connect(_on_preview)

## Documentos recientes que existen ahora mismo (un disco sin montar no borra
## nada de la lista: solo no se enseña).
static func recent_docs() -> Array:
	var out: Array = []
	var rf := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("RecentFilesManager")
	if rf == null:
		return out
	for f in rf.get_files():
		var p := String(f.get("path", ""))
		if p.get_extension().to_lower() in DOC_EXTS and FileAccess.file_exists(p):
			out.append(p)
			if out.size() >= MAX_CARDS:
				break
	return out

func open_shelf() -> void:
	var docs := recent_docs()
	if docs.is_empty():
		return
	for p in docs:
		_add_card(p)
	apply_theme()
	visible = true
	if previews:
		var all: Array = get_node("/root/RecentFilesManager").get_files().map(func(f) -> String: return String(f.get("path", "")))
		Previews.prune(all)
		previews.request(docs)

func close() -> void:
	if not visible:
		return
	visible = false
	if previews:
		previews.cancel()
	for c in row.get_children():   # las imágenes no se quedan en memoria
		c.queue_free()
	_cards.clear()

func _add_card(path: String) -> void:
	var b := Button.new()
	b.name = "Recent_%d" % _cards.size()
	b.custom_minimum_size = CARD
	b.focus_mode = Control.FOCUS_ACCESSIBILITY
	b.tooltip_text = path
	b.accessibility_name = path.get_file().get_basename()
	b.pressed.connect(func() -> void: open_doc(path))
	var pic := TextureRect.new()
	pic.name = "Preview"
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 6
	pic.offset_top = 6
	pic.offset_right = -6
	pic.offset_bottom = -38
	pic.texture = Previews.texture(path)
	b.add_child(pic)
	var mt := FileAccess.get_modified_time(path) + int(Time.get_time_zone_from_system()["bias"]) * 60
	var d := Time.get_datetime_dict_from_unix_time(mt)
	_card_label(b, "Name", path.get_file().get_basename(), -36, 11)
	_card_label(b, "Date", "%02d/%02d/%d" % [d["day"], d["month"], d["year"]], -20, 10)
	row.add_child(b)
	_cards[path] = b

func _card_label(b: Button, node_name: String, text: String, top: float, font: int) -> void:
	var l := Label.new()
	l.name = node_name
	l.text = text
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font)
	l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_left = 6
	l.offset_right = -6
	l.offset_top = top
	l.offset_bottom = top + 16
	b.add_child(l)

func _on_preview(path: String) -> void:
	if _cards.has(path):
		(_cards[path].get_node("Preview") as TextureRect).texture = Previews.texture(path)
		_style(_cards[path])

## «Abrir…»: diálogo de archivos, en la carpeta del documento más reciente.
func browse(show_it := true) -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	var iem := get_node_or_null("/root/ImportExportManager")
	if iem == null:
		return
	var fd := FileDialog.new()
	_dialog = fd
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.title = tr("Abrir…")
	fd.add_filter("*." + ", *.".join(PackedStringArray(iem.IMPORT_EXTS)), tr("Todos los archivos compatibles"))
	fd.add_filter("*." + ", *.".join(PackedStringArray(DOC_EXTS)), tr("Documentos de Vectopen"))
	var docs := recent_docs()
	fd.current_dir = String(docs[0]).get_base_dir() if not docs.is_empty() else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	fd.file_selected.connect(func(p: String) -> void:
		fd.queue_free()
		open_doc(p))
	fd.canceled.connect(fd.queue_free)
	get_tree().root.add_child(fd)   # fuera de la barra: sigue ahí si esta se cierra
	if show_it:   # (las pruebas no abren ventanas)
		fd.popup_centered(Vector2i(800, 600))

func open_doc(path: String) -> void:
	# mismo camino que Archivo ▸ Abrir (copia de seguridad si hay cambios)
	var iem := get_node_or_null("/root/ImportExportManager")
	if iem == null:
		return
	close()
	_open_now.call_deferred(iem, path)

## Un documento se abre; una imagen, SVG, PDF… se coloca en la página activa.
static func _open_now(iem: Node, path: String) -> void:
	var mgr := ArtboardManager.find(iem.get_tree())
	var res: Dictionary = iem.import_any(path, mgr.get_active_artboard() if mgr else null)
	if not res["ok"]:
		GlobalEvents.emit_safe("import_error", path.get_extension(), String(res["error"]))

func apply_theme() -> void:
	super()
	if _title:
		TPS.style_section_label(_title)
		style_small(_btn_close)
		style_small(_btn_open)
		for k in ["normal", "hover", "pressed"]:   # con texto: superficie propia y aire
			var sb := _btn_open.get_theme_stylebox(k) as StyleBoxFlat
			sb.content_margin_left = 8
			sb.content_margin_right = 10
			if k == "normal":
				sb.bg_color = ProUIStyle.col("PANEL_SURFACE")
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			_btn_open.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT"))
	for p in _cards:
		_style(_cards[p])

func _style(b: Button) -> void:
	style_card(b, false)
	(b.get_node("Name") as Label).add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	(b.get_node("Date") as Label).add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	var pic := b.get_node("Preview") as TextureRect
	if pic.texture == null:   # todavía sin foto
		pic.texture = ProUIStyle.icon("res://icon/UI/media-image.svg", ProUIStyle.col("TEXT_SECONDARY"), 28)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	elif pic.texture is ImageTexture and pic.texture.get_height() > 64 or pic.texture.get_width() > 64:
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
