# =============================================================================
# RUTA: res://script_gdscript/ui/shelves/recent_previews.gd
# VISTAS PREVIAS de los trabajos recientes (PNG pequeños en user://).
#   · Al abrir o guardar un documento se fotografía su primera página tal como
#     está en el lienzo (comparte su mundo: no se vuelve a leer el archivo).
#   · Un reciente sin foto se lee aparte (primera página, modo seguro), solo
#     si el archivo es pequeño: abrir la app nunca se queda esperando.
# =============================================================================
extends Node

signal ready_for(path: String)

const CS = preload("res://scripts/canvas/canvas_serializer.gd")
const DocModel = preload("res://scripts/canvas/document_model.gd")
const DIR := "user://recent_previews"
const PX := Vector2i(320, 200)
const IMAGE_KEYS := ["kind", "name", "pos", "rot", "scale", "visible", "centered", "tex_png_b64", "opacity", "modulate", "z", "locked"]
const FRAME_MS := 5.0
const MAX_UNPACKED := 64 * 1024 * 1024
const SS := 3                       # se dibuja al triple y se reduce: los trazos finos no se pierden
const MAX_READ := 8 * 1024 * 1024   # leer aparte: como mucho este tamaño
const SAVE_EVERY := 8.0             # tras guardar: una foto cada 8 s, no más

var worst_ms := 0.0     # la tanda más larga de la última lectura
var _abort := false
var _timer: Timer
var _busy := false
var _queue: Array[String] = []

func _ready() -> void:
	name = "RecentPreviews"
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_capture_current)
	add_child(_timer)
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.project_loaded.connect(func(_p: String) -> void: _timer.start(1.5))
		sm.project_saved.connect(func(_p: String) -> void:
			if _timer.is_stopped():
				_timer.start(SAVE_EVERY))

static func file_for(path: String) -> String:
	return DIR.path_join(path.md5_text() + ".png")

## ¿Hay foto y es del archivo tal como está ahora?
static func is_fresh(path: String) -> bool:
	var f := file_for(path)
	return FileAccess.file_exists(f) and FileAccess.get_modified_time(f) >= FileAccess.get_modified_time(path)

## Foto guardada (aunque sea algo antigua) o null.
static func texture(path: String) -> Texture2D:
	var f := file_for(path)
	if not FileAccess.file_exists(f):
		return null
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(f)) != OK:
		return null
	return ImageTexture.create_from_image(img)

## Pide las que falten: de una en una y con descanso entre ellas.
func request(paths: Array) -> void:
	for p in paths:
		if is_fresh(p) or p in _queue:
			continue
		var fa := FileAccess.open(p, FileAccess.READ)
		if fa and fa.get_length() <= MAX_READ:
			_queue.append(p)
	_next()

func _next() -> void:
	if _busy or _queue.is_empty() or DisplayServer.get_name() == "headless":
		return
	_busy = true
	var p: String = _queue.pop_front()
	await _build(p)
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.1).timeout
	_busy = false
	_next()

func _new_view() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = PX * SS
	vp.msaa_2d = Viewport.MSAA_4X
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return vp

static func _frame(origin: Vector2, page: Vector2) -> Transform2D:
	var full := Vector2(PX * SS)
	var k := minf(full.x / maxf(page.x, 1.0), full.y / maxf(page.y, 1.0))
	return Transform2D(0.0, Vector2(k, k), 0.0, (full - page * k) * 0.5 - origin * k)

## Lee y monta la primera página SIN parar la interfaz: descomprimir e
## interpretar va en otro hilo; las figuras se crean por tandas de FRAME_MS.
func _build(path: String) -> void:
	_abort = false
	worst_ms = 0.0
	var t0 := Time.get_ticks_usec()
	var model = DocModel.decode_vtc(path)
	if model == null or model.page_count() == 0:
		return
	var src: Dictionary = model.pages[0]["src"]
	var rlen := int(src.get("rlen", 0))
	var bytes: PackedByteArray = CS.read_vtc_chunk_compressed(path, int(src.get("off", 0)), int(src.get("len", 0)))
	_mark(t0)
	var got: Array = [[]]
	if not bytes.is_empty() and rlen > 0 and rlen <= MAX_UNPACKED:
		var task := WorkerThreadPool.add_task(func() -> void:
			var v = JSON.parse_string(bytes.decompress(rlen, CS._COMP).get_string_from_utf8())
			if v is Array:
				for e in v:
					_lighten(e)
				got[0] = v)
		while not WorkerThreadPool.is_task_completed(task):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(task)
	var els: Array = got[0]
	await _warm_fonts(els)
	if _abort:
		return
	t0 = Time.get_ticks_usec()
	model.pages[0]["elements"] = []
	var vp := _new_view()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var page: Node2D = CS.build_page(vp, model, 0, CS.BUILD_ALL)
	if page.is_in_group("artboards"):
		page.remove_from_group("artboards")   # el editor no debe verla
	vp.canvas_transform = _frame(page.position, page.artboard_size)
	var i := 0
	while i < els.size():
		# modo seguro solo dentro de la tanda: no afecta a lo que abra el usuario
		CS.safe_mode = true
		page.set("_restoring", true)
		while i < els.size() and Time.get_ticks_usec() - t0 < FRAME_MS * 1000.0:
			CS.instantiate_elements(page, [els[i]])
			i += 1
		page.set("_restoring", false)
		CS.safe_mode = false
		_mark(t0)
		await get_tree().process_frame
		if _abort or not is_instance_valid(page):
			vp.queue_free()
			return
		t0 = Time.get_ticks_usec()
	await _shoot(vp, path, page.artboard_size)

## El primer texto de cada familia carga de golpe todas sus variantes: se
## cargan antes en otro hilo y FontCore las encuentra ya listas en la caché.
var _fonts: Array = []

func _warm_fonts(els: Array) -> void:
	var fc := get_node_or_null("/root/FontCore")
	if fc == null:
		return
	var fams := {}
	var todo := els.duplicate()
	while not todo.is_empty():
		var e = todo.pop_back()
		if e is Dictionary:
			if e.get("kind") == "text":
				fams[String(e.get("font_family", fc.DEFAULT_FAMILY))] = true
			if e.get("children") is Array:
				todo.append_array(e["children"])
	var paths := {}
	for fam in fams:
		for w in range(100, 1000, 100):
			for it in [false, true]:
				var fp: String = fc.static_font_path(fam, w, it)
				if fp.begins_with("res://") and ResourceLoader.exists(fp) and not ResourceLoader.has_cached(fp):
					paths[fp] = true
	_fonts.clear()
	for fp in paths:
		if ResourceLoader.load_threaded_request(fp) != OK:
			continue
		while ResourceLoader.load_threaded_get_status(fp) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		_fonts.append(ResourceLoader.load_threaded_get(fp))

## Imagen incrustada grande → reducida al tamaño que necesita la foto (en el
## hilo: descomprimirla entera en la interfaz eran ~100 ms).
static func _lighten(e: Variant) -> void:
	if not (e is Dictionary) or e.get("kind") != "image" or String(e.get("tex_png_b64", "")).length() < 200000:
		return
	var sc: Array = e.get("scale", [1, 1])
	for k in e:
		if not (String(k) in IMAGE_KEYS):
			return   # recorte, efectos…: tal cual
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(e["tex_png_b64"])) != OK:
		return
	var old := Vector2(img.get_size())
	var k := 640.0 / maxf(old.x, old.y)
	if k >= 1.0 or sc.size() < 2:
		return
	img.resize(maxi(1, int(old.x * k)), maxi(1, int(old.y * k)), Image.INTERPOLATE_BILINEAR)
	e["scale"] = [float(sc[0]) * old.x / img.get_width(), float(sc[1]) * old.y / img.get_height()]
	e["tex_png_b64"] = Marshalls.raw_to_base64(img.save_png_to_buffer())

func _mark(t0: int) -> void:
	worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t0) / 1000.0)

## Deja de preparar fotos (el usuario ya está trabajando).
func cancel() -> void:
	_queue.clear()
	_abort = true

func _shoot(vp: SubViewport, path: String, page_size: Vector2) -> void:
	# Varios fotogramas: textos y máscaras terminan en el segundo. No se espera
	# a frame_post_draw: en reposo la app no dibuja y no llegaría nunca.
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 4:
		var ly := get_parent().get_parent() as CanvasItem
		if ly:
			ly.queue_redraw()
		await get_tree().process_frame
		if not is_instance_valid(vp):
			return
	var img := vp.get_texture().get_image()
	vp.queue_free()
	_fonts.clear()
	if img == null or img.is_empty():
		return
	# solo la página (fuera quedaba su título)
	var k := minf(PX.x / maxf(page_size.x, 1.0), PX.y / maxf(page_size.y, 1.0))
	var sz := Vector2i((page_size * k).round()).clamp(Vector2i.ONE, PX)
	img = img.get_region(Rect2i((PX - sz) * SS / 2, sz * SS))
	img.resize(sz.x, sz.y, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(DIR)
	if img.save_png(file_for(path)) == OK:
		ready_for.emit(path)

## Foto del documento abierto, desde el propio lienzo.
func _capture_current() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or sm.current_path == "" or DisplayServer.get_name() == "headless":
		return
	if _busy or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_timer.start(1.0)
		return
	var pages := get_tree().get_nodes_in_group("artboards")
	if pages.is_empty():
		return
	var page := pages[0] as Node2D
	if page.has_method("has_pending_wake") and page.has_pending_wake():
		_timer.start(1.0)
		return
	if bool(page.get("is_dormant")) or not page.is_visible_in_tree():
		return
	_busy = true
	var vp := _new_view()
	vp.world_2d = get_viewport().world_2d
	vp.canvas_cull_mask = 0xFFFFF & ~load("res://script_gdscript/canvas/page_snapshots.gd").SPRITE_BIT \
		& ~load("res://script_gdscript/shapes/nested_masks.gd").HIDE_BIT & ~load("res://script_gdscript/canvas/object_snapshots.gd").HIDE_BIT
	add_child(vp)
	vp.canvas_transform = _frame(page.global_position, page.artboard_size)
	await _shoot(vp, sm.current_path, page.artboard_size)
	_busy = false
	_next()

## Borra las fotos de documentos que ya no están en la lista.
static func prune(paths: Array) -> void:
	if not DirAccess.dir_exists_absolute(DIR):
		return
	var keep := {}
	for p in paths:
		keep[file_for(p).get_file()] = true
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".png") and not keep.has(f):
			DirAccess.remove_absolute(DIR.path_join(f))
