# ==========================================
# RUTA: res://scripts/canvas/artboard.gd
# ==========================================
extends Node2D
class_name ArtboardEditor

@export var artboard_size := Vector2(794, 1123):  # A4 a 96dpi
	set(v):
		artboard_size = v
		_sync_full_rect_children()
		queue_redraw()

func _sync_full_rect_children() -> void:
	for child in get_children():
		if not is_instance_valid(child):
			continue
		if child.has_meta("anchor_preset") and child.get_meta("anchor_preset") == "full_rect":
			child.global_position = global_position
			if child is VectorShape and child.has_method("set_doc_position") and child.has_method("set_doc_extent"):
				child.set_doc_position(DVec2.new(0, 0))
				child.set_doc_extent(DVec2.from_v2(artboard_size))
			elif "size" in child:
				child.position = Vector2.ZERO
				child.size = artboard_size


var is_selected := false:
	set(v):
		is_selected = v
		queue_redraw()

@export var fill_color: Color = Color(1, 1, 1, 1):
	set(v):
		fill_color = v
		queue_redraw()

var background_color: Color:
	get: return fill_color
	set(v): fill_color = v

# ── Retícula de maquetación (VAL-06) ─────────────────────────────────────────
## Guías que no se imprimen (como InDesign): márgenes, columnas con su
## medianil y sangrado por fuera de la página. En px del documento.
@export var layout_margin: float = 0.0:
	set(v):
		layout_margin = maxf(0.0, v)
		queue_redraw()
@export var layout_columns: int = 1:
	set(v):
		layout_columns = clampi(v, 1, 24)
		queue_redraw()
@export var layout_gutter: float = 0.0:
	set(v):
		layout_gutter = maxf(0.0, v)
		queue_redraw()
@export var bleed: float = 0.0:
	set(v):
		bleed = maxf(0.0, v)
		queue_redraw()

const _BulkGeomA = preload("res://script_gdscript/canvas/bulk_geom.gd")
const COLOR_GUIDE_MARGIN := Color(0.85, 0.2, 0.75, 0.75)   # magenta (márgenes)
const COLOR_GUIDE_COLUMN := Color(0.45, 0.35, 0.95, 0.6)   # violeta (columnas)
const COLOR_GUIDE_BLEED := Color(0.9, 0.2, 0.2, 0.7)       # rojo (sangrado)

## Áreas de las columnas dentro de los márgenes (para guías e imanes).
func column_rects() -> Array:
	var inner := Rect2(Vector2.ONE * layout_margin, artboard_size - Vector2.ONE * layout_margin * 2.0)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return []
	var n := maxi(1, layout_columns)
	var w := (inner.size.x - layout_gutter * (n - 1)) / float(n)
	var out: Array = []
	for i in n:
		out.append(Rect2(inner.position.x + i * (w + layout_gutter), inner.position.y, w, inner.size.y))
	return out

func _draw_layout_guides(lw: float) -> void:
	if bleed > 0.0:
		draw_rect(Rect2(Vector2.ZERO, artboard_size).grow(bleed), COLOR_GUIDE_BLEED, false, lw)
	if layout_margin <= 0.0 and layout_columns <= 1:
		return
	var inner := Rect2(Vector2.ONE * layout_margin, artboard_size - Vector2.ONE * layout_margin * 2.0)
	if layout_margin > 0.0:
		draw_rect(inner, COLOR_GUIDE_MARGIN, false, lw)
	if layout_columns > 1:
		for r in column_rects():
			draw_rect(r, COLOR_GUIDE_COLUMN, false, lw)

const BORDER_MARGIN := 12.0
const HANDLE_SIZE   := 8.0

const COLOR_BG_SHEET      := Color(1, 1, 1, 1)
const COLOR_BORDER_NORMAL := Color(0.71, 0.71, 0.71, 0.5)
const COLOR_BORDER_ACTIVE := Color(0.61, 0.61, 0.61, 1.0)
const COLOR_HANDLE_FILL   := Color(1, 1, 1, 1)
const COLOR_GUIDE_LINES   := Color(0.61, 0.61, 0.61, 0.7)
const COLOR_PILL_BG       := Color(0.14, 0.16, 0.18, 0.85)

# Estados de control interno
var _mode: String            = ""
var _resize_edge: Vector2    = Vector2.ZERO
var _drag_start_mouse: Vector2
var _drag_start_pos: Vector2

# ── STREAMING: dormir/despertar ──────────────────────────────────────────────
# Un artboard DORMIDO no tiene sus figuras instanciadas: las guarda como datos
# (formato de CanvasSerializer). Ahorra memoria y hace la carga O(páginas).
# El ArtboardStreamer las despierta al acercarse el viewport.
const _CS = preload("res://scripts/canvas/canvas_serializer.gd")
## Figuras instanciadas por frame al despertar (amortiza el tirón: 100 figuras
## de golpe = ~110 ms; a WAKE_BUDGET/frame se reparte en varios frames).
const WAKE_BUDGET := 20
var is_dormant: bool = false
var _dormant: Array = []
## Fuente perezosa a nivel de archivo: {"vtc": ruta, "off", "len", "rlen"}. El
## contenido de la página no se lee del .vtc hasta que despierta.
var _lazy_src: Dictionary = {}
var _waking_queue: Array = []
## Cursor de la cola de despertar: lo ya creado es _waking_queue[0.._wake_pos)
## (antes se copiaba la cola entera con slice en cada fotograma).
var _wake_pos: int = 0
## Figuras sencillas por milisegundo al despertar en lotes (se mide y se ajusta)
var _wake_rate: float = 60.0
## Tiempo de despertar por fotograma: la interfaz sigue fluida mientras carga
## (12 ms si se está dibujando/arrastrando; 30 ms en reposo, carga más rápido).
const WAKE_FRAME_MS := 12.0
const WAKE_FRAME_IDLE_MS := 30.0
var _is_edited: bool = false   # tocado desde la última carga (ver streaming/undo)
var _restoring: bool = false   # true mientras wake()/set_dormant reconstruye

func _ready() -> void:
	add_to_group("artboards")
	_verificar_y_crear_titulo()
	# Cualquier alta/baja de figura marca la página como editada (salvo durante
	# wake/sleep). Sirve para no dormirla mientras su undo siga vivo.
	child_entered_tree.connect(_on_content_changed)
	child_exiting_tree.connect(_on_content_changed)
	queue_redraw()

func _on_content_changed(nodo: Node) -> void:
	if _restoring or nodo.name == "ArtboardTitle":
		return
	_is_edited = true

## Rect del artboard en coordenadas de mundo (sin escala ni rotación).
func world_rect() -> Rect2:
	return Rect2(global_position, artboard_size)

# ── API de streaming ────────────────────────────────────────────────────────
func dormant_content() -> Array:
	if _dormant.is_empty() and not _lazy_src.is_empty():
		_resolve_lazy()
	return _dormant

## Elementos guardados de una página dormida (sin leer el archivo: una página
## aún sin cargar cuenta 0 hasta que se lee).
func dormant_count() -> int:
	return _dormant.size() + _wake_left().size()

func has_pending_wake() -> bool:
	return _wake_pos < _waking_queue.size()

func pending_wake_data() -> Array:
	return _wake_left()

## Lo que falta por despertar (vacía la cola si ya no queda nada).
func _wake_left() -> Array:
	if _wake_pos >= _waking_queue.size():
		if not _waking_queue.is_empty():
			_waking_queue = []
			_wake_pos = 0
		return []
	if _wake_pos > 0:
		_waking_queue = _waking_queue.slice(_wake_pos)
		_wake_pos = 0
	return _waking_queue

## Marca el artboard como dormido con este contenido (usado al CARGAR).
func set_dormant_content(elements: Array) -> void:
	_dormant = elements
	_lazy_src = {}
	is_dormant = true

## Marca el artboard como dormido con una fuente perezosa en el .vtc.
## `loc` = {off, len, rlen}: posición del chunk en la región de datos del .vtc.
func set_lazy_source(vtc_path: String, loc: Dictionary) -> void:
	_lazy_src = {"vtc": vtc_path, "off": int(loc.get("off", 0)),
		"len": int(loc.get("len", 0)), "rlen": int(loc.get("rlen", 0))}
	_dormant = []
	is_dormant = true

## La página no se pudo leer del archivo (bloque dañado). Ver _resolve_lazy.
## Se guardan sus bytes originales para no perderlos al guardar.
var _damaged_raw := PackedByteArray()
var _damaged_rlen := 0
var _damaged := false

func is_damaged() -> bool:
	return _damaged

func damaged_raw() -> PackedByteArray:
	return _damaged_raw

func damaged_rlen() -> int:
	return _damaged_rlen

## Fuente perezosa actual ({} si ya se resolvió o nunca la hubo). CanvasSerializer
## la usa para copiar el chunk byte a byte al guardar si la página nunca despertó.
func get_lazy_source() -> Dictionary:
	return _lazy_src

## Lee (una vez) el contenido de la fuente perezosa a `_dormant`. Un seek directo
## en el .vtc (handle de lectura cacheado por documento) → O(1).
func _resolve_lazy() -> void:
	if _lazy_src.is_empty():
		return
	var path: String = _lazy_src.get("vtc", "")
	var off := int(_lazy_src.get("off", 0))
	var clen := int(_lazy_src.get("len", 0))
	var rlen := int(_lazy_src.get("rlen", 0))
	var _t0 := Time.get_ticks_msec()
	var raw := _CS.read_vtc_chunk_raw(path, off, clen, rlen)
	var _t1 := Time.get_ticks_msec()
	var parsed = null
	if not raw.is_empty():
		parsed = JSON.parse_string(raw.get_string_from_utf8())
	if OS.has_environment("VECTOPEN_PERF"):
		print("[perf] página %s: leer+descomprimir %d ms, JSON %d ms (%d MB)" % [name, _t1 - _t0, Time.get_ticks_msec() - _t1, raw.size() >> 20])
	if parsed is Array:
		_dormant = parsed
	elif clen > 0:
		# Bloque ilegible: NO dejar la página vacía en silencio. Se guardan sus
		# bytes tal cual (al guardar se conservan) y se avisa al usuario.
		_damaged = true
		_damaged_raw = _CS.read_vtc_chunk_compressed(path, off, clen)
		_damaged_rlen = rlen
		_CS._notice("error", "La página «%s» de «%s» está dañada y no se puede mostrar. Se conservará tal cual al guardar; usa «Guardar como» con otro nombre y envía el archivo original para intentar recuperarla." % [name, path.get_file()])
	_lazy_src = {}

func mark_edited() -> void:
	_is_edited = true

func is_edited() -> bool:
	return _is_edited

func clear_edited() -> void:
	_is_edited = false

## Serializa las figuras, las libera y pasa a dormido. No duerme si ya está
## dormido, si está seleccionado, o si alguna figura suya está seleccionada
## (evita liberar un nodo al que MoveTool tiene una referencia viva).
func sleep() -> void:
	if is_dormant or is_selected or _tiene_figura_seleccionada():
		return
	# Si esta página fue editada y todavía hay historial de undo, sus nodos
	# están referenciados por callables de HistoryManager → no dormir (dejaría
	# el undo sin efecto). Al cargar/limpiar historial, can_undo() pasa a false
	# y la página puede dormir de nuevo.
	if _is_edited:
		var h := get_node_or_null("/root/HistoryManager")
		if h and h.has_method("can_undo") and h.can_undo():
			return
	# Contenido = figuras instanciadas + las que aún estaban en cola de wake.
	_dormant = _CS.serialize_elements(self)
	if has_pending_wake():
		_dormant.append_array(_wake_left())
		_waking_queue = []
		_wake_pos = 0
		set_process(false)
	else:
		_waking_queue = []
		_wake_pos = 0
	# Detach inmediato + free diferido: el árbol queda limpio ya (sin choques
	# de nombres al despertar) y la memoria se libera al final del frame.
	for child in get_children():
		if child.name == "ArtboardTitle" or child.name == "Contorno_Stroke":
			continue
		remove_child(child)
		child.queue_free()
	is_dormant = true
	queue_redraw()

func _tiene_figura_seleccionada() -> bool:
	for child in get_children():
		if child.get("is_selected") == true:
			return true
	# lo seleccionado de verdad vive en SelectionManager (las figuras no
	# siempre marcan is_selected): ¿algo seleccionado cuelga de esta página?
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("get_selected"):
		for n in sm.get_selected():
			if is_instance_valid(n) and is_ancestor_of(n):
				return true
	return false

## Reinstancia las figuras guardadas (repartido en varios frames) y pasa a
## despierto. `immediate = true` las crea todas de golpe (guardado, tests).
func wake(immediate: bool = false) -> void:
	if not is_dormant:
		return
	if _dormant.is_empty() and not _lazy_src.is_empty():
		_resolve_lazy()   # leer el chunk del .vtc
	is_dormant = false
	if not has_node("ArtboardTitle"):
		_verificar_y_crear_titulo()
	if immediate or _dormant.size() <= WAKE_BUDGET:
		_restoring = true
		_CS.instantiate_elements(self, _dormant)
		_restoring = false
		_dormant = []
		queue_redraw()
		_post_wake()
		return
	# Amortizado: encolar y drenar en _process
	_waking_queue = _dormant
	_wake_pos = 0
	_dormant = []
	set_process(true)

## Página ya cargada: máscaras anidadas (VAL-43) con su recorte propio.
func _post_wake() -> void:
	if is_inside_tree() and not (get_parent() is SubViewport):
		(func() -> void:
			if is_inside_tree():
				load("res://script_gdscript/shapes/master_pages.gd").refresh_all(get_tree())
				load("res://script_gdscript/shapes/nested_masks.gd").refresh_under(self)).call_deferred()

## Fuerza la materialización total AHORA (p.ej. antes de serializar para guardar,
## o al seleccionar contenido de la página).
func wake_now() -> void:
	if is_dormant:
		wake(true)
	elif has_pending_wake():
		_restoring = true
		_CS.instantiate_elements(self, _wake_left())
		_restoring = false
		_waking_queue = []
		_wake_pos = 0
		set_process(false)
		queue_redraw()
		_post_wake()

func _process(_delta: float) -> void:
	if not has_pending_wake():
		_waking_queue = []
		_wake_pos = 0
		set_process(false)
		return
	# Un tramo de figuras sencillas va en LOTES, pero solo las que caben en
	# ~WAKE_FRAME_MS (2026-12-14: tramos fijos de 32 768 congelaban 0,65–1,9 s
	# cada uno; ahora la interfaz sigue fluida mientras se abre el archivo).
	var take := WAKE_BUDGET
	var all_bulk := false
	if _BulkGeomA.enabled:
		var budget := WAKE_FRAME_MS if Input.is_anything_pressed() else WAKE_FRAME_IDLE_MS
		var want := clampi(int(_wake_rate * budget / _BulkGeomA.TILE) * _BulkGeomA.TILE, _BulkGeomA.TILE, 32768)
		var run := _BulkGeomA.run_length(_waking_queue, _wake_pos, want)
		if run >= _BulkGeomA.MIN_RUN:
			take = run
			all_bulk = true
	take = mini(take, _waking_queue.size() - _wake_pos)
	var batch: Array = _waking_queue.slice(_wake_pos, _wake_pos + take)
	_wake_pos += take
	var _t0 := Time.get_ticks_usec()
	_restoring = true
	if all_bulk:   # ya comprobadas: directo a los lotes
		_CS._instantiate_bulk(self, batch, true)
	else:
		_CS.instantiate_elements(self, batch)
	_restoring = false
	var dt_ms := maxf((Time.get_ticks_usec() - _t0) / 1000.0, 0.05)
	if all_bulk:
		# media suave de la velocidad real de esta máquina
		_wake_rate = clampf(lerpf(_wake_rate, take / dt_ms, 0.5), 8.0, 4000.0)
	if OS.has_environment("VECTOPEN_PERF") and all_bulk:
		print("[perf] despertar %d figuras: %.1f ms (t=%d)" % [take, dt_ms, Time.get_ticks_msec()])
	queue_redraw()
	if not has_pending_wake():
		_waking_queue = []
		_wake_pos = 0
		set_process(false)
		_post_wake()

## ¿La herramienta activa es de selección (Mover / Página)? Solo entonces la
## página seleccionada se queda el clic para arrastrarse o redimensionarse.
## VAL-42: buscaba un nodo «Canvas» que no existe (el lienzo es CanvasRoot,
## grupo _vectopen_canvas) y respondía SIEMPRE que sí: con una página
## seleccionada, el pincel, la pluma o el texto no podían empezar dentro de
## ella (el clic arrastraba la página).
func _current_tool() -> Object:
	var canvas: Node = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	return canvas.current_tool if canvas and "current_tool" in canvas else null

func _is_selection_tool() -> bool:
	var canvas: Node = get_tree().get_first_node_in_group("_vectopen_canvas") if get_tree() else null
	if canvas == null or not ("current_tool" in canvas) or canvas.current_tool == null:
		return false
	var scr: Script = canvas.current_tool.get_script()
	if scr == null:
		return false
	var file: String = scr.resource_path.get_file().to_lower()
	return file in ["movetool.gd", "artboardtool.gd"] or "move_tool" in file or "select_tool" in file

func _unhandled_input(event: InputEvent) -> void:
	# El manejo general del ratón global para deseleccionar o arrastrar si ya está activo
	# Posición del PROPIO evento (no la del cursor del sistema: con tableta o
	# eventos encadenados podía ir un paso por detrás y un clic sobre una
	# figura se tomaba como clic en un hueco de la página → la arrastraba).
	var global_mouse := get_global_mouse_position()
	if event is InputEventMouse:
		global_mouse = get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
	var local_mouse := to_local(global_mouse)
	var total_rect := Rect2(Vector2.ZERO, artboard_size)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			# Un TIRADOR de la herramienta (luz, tabla, texto en trazado) bajo el
			# clic manda: la página no se lo queda (antes, al clicar el tirador
			# del alcance de una luz sobre un hueco, la página se seleccionaba y
			# la luz se deseleccionaba).
			var ht = _current_tool()
			if ht and ht.has_method("wants_click_at") and ht.wants_click_at(global_mouse):
				return
			# Si está seleccionado y se usan herramientas de selección, permitimos arrastre/redimensionado
			if is_selected and _is_selection_tool():
				if is_on_handle(local_mouse):
					var edge := get_resize_edge(local_mouse)
					if edge != Vector2.ZERO:
						_mode = "resize"
						_resize_edge = edge
						get_viewport().set_input_as_handled()
						return
				
				if total_rect.has_point(local_mouse):
					# VAL-46: con Mover, un clic sobre un OBJETO de la página lo
					# selecciona (como Figma); la página solo se arrastra desde un
					# hueco vacío (o con la herramienta Página). Antes, con la
					# página activa, el primer clic sobre una figura arrastraba la
					# página y no se podía seleccionar nada dentro.
					var tool = _current_tool()
					if tool and tool.has_method("_shape_at") and not String(tool.get_script().resource_path).to_lower().ends_with("artboardtool.gd") \
							and tool._shape_at(global_mouse) != null:
						is_selected = false
						return
					_mode = "drag"
					_drag_start_mouse = global_mouse
					_drag_start_pos = global_position
					get_viewport().set_input_as_handled()
					return
			
			# REGLA: Si hace click fuera del cuerpo del Artboard y sus márgenes, se DESACTIVAS automáticamente
			if not total_rect.grow(BORDER_MARGIN).has_point(local_mouse):
				if is_selected:
					is_selected = false
					_mode = ""
		else:
			if _mode != "":
				_handle_release()
				get_viewport().set_input_as_handled()

	if event is InputEventMouseMotion and _mode != "":
		_handle_motion(global_mouse)
		get_viewport().set_input_as_handled()

# ─────────────────────────────────────────────────────────────────────────────
# Activación por Doble Clic en el Título
# ─────────────────────────────────────────────────────────────────────────────
func _on_title_gui_input(event: InputEvent) -> void:
	# Captura el click o doble click específico en el Label del título
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var manager = ArtboardManager.find(get_tree()) if get_tree() else null
		if manager and manager.has_method("set_active_artboard"):
			manager.set_active_artboard(self)
		else:
			is_selected = true
		var sm = get_node_or_null("/root/SelectionManager")
		if sm and sm.has_method("set_selection"):
			sm.set_selection([self])
		var ge = get_node_or_null("/root/GlobalEvents")
		if is_instance_valid(ge) and ge.has_signal("selection_changed"):
			ge.selection_changed.emit([self])
		get_viewport().set_input_as_handled()

func _handle_release() -> void:
	_mode = ""
	_resize_edge = Vector2.ZERO

func _handle_motion(global_mouse: Vector2) -> void:
	match _mode:
		"drag":
			global_position = _drag_start_pos + (global_mouse - _drag_start_mouse)
		"resize":
			_apply_resize(_resize_edge, global_mouse)

func _apply_resize(edge: Vector2, new_global_mouse: Vector2) -> void:
	var new_w := artboard_size.x
	var new_h := artboard_size.y

	if edge.x > 0:
		new_w = max(100.0, to_local(new_global_mouse).x)
	elif edge.x < 0:
		var delta_x := new_global_mouse.x - global_position.x
		var pot_w   := artboard_size.x - delta_x
		if pot_w >= 100.0:
			new_w = pot_w
			global_position.x = new_global_mouse.x

	if edge.y > 0:
		new_h = max(100.0, to_local(new_global_mouse).y)
	elif edge.y < 0:
		var delta_y := new_global_mouse.y - global_position.y
		var pot_h   := artboard_size.y - delta_y
		if pot_h >= 100.0:
			new_h = pot_h
			global_position.y = new_global_mouse.y

	artboard_size = Vector2(new_w, new_h)

# ─────────────────────────────────────────────────────────────────────────────
# Métodos Auxiliares y Renderizado
# ─────────────────────────────────────────────────────────────────────────────
func get_handle_positions() -> Array[Vector2]:
	var w := artboard_size.x
	var h := artboard_size.y
	return [
		Vector2(0,   0), Vector2(w/2, 0), Vector2(w,   0),
		Vector2(0, h/2),                  Vector2(w, h/2),
		Vector2(0,   h), Vector2(w/2, h), Vector2(w,   h)
	]

func get_resize_edge(local_pos: Vector2) -> Vector2:
	var edge := Vector2.ZERO
	if   abs(local_pos.x - artboard_size.x) < BORDER_MARGIN: edge.x =  1.0
	elif abs(local_pos.x)                   < BORDER_MARGIN: edge.x = -1.0
	if   abs(local_pos.y - artboard_size.y) < BORDER_MARGIN: edge.y =  1.0
	elif abs(local_pos.y)                   < BORDER_MARGIN: edge.y = -1.0
	return edge

func is_on_handle(local_pos: Vector2) -> bool:
	for hp in get_handle_positions():
		if local_pos.distance_to(hp) < HANDLE_SIZE * 1.6:
			return true
	return false

func _get_zoom_scale() -> float:
	var vp := get_viewport()
	var cam_s: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var self_s: float = get_global_transform().get_scale().x
	return maxf(cam_s * self_s, 0.0001)

static func _zoom_comp(zoom: float) -> float:
	return 1.0 / clampf(zoom, 0.0002, 100000.0)

func _draw() -> void:
	var w := artboard_size.x
	var h := artboard_size.y
	var inv: float = _zoom_comp(_get_zoom_scale())

	# Sombra. Con papel opaco solo se ve el anillo de fuera: pintar 4 tiras
	# en vez de 4 rectángulos del tamaño de la mesa ahorra 4 capas de píxeles
	# a pantalla completa (en gráficos flojos o por software, ~15 ms cada una).
	var paper := Rect2(Vector2.ZERO, artboard_size)
	for i in range(4, 0, -1):
		var o := Rect2(Vector2(0, i * 0.5), artboard_size).grow(i * 0.3 * inv)
		var col := Color(0, 0, 0, 0.01 * (5 - i))
		if fill_color.a < 0.999:
			draw_rect(o, col, true)
			continue
		_draw_ring(o, paper, col)

	# Papel Base
	draw_rect(Rect2(Vector2.ZERO, artboard_size), fill_color, true)

	var lw: float = maxf(1.0 * inv, 0.5)
	var hs: float = HANDLE_SIZE * inv
	_draw_layout_guides(lw)

	if is_selected and _is_selection_tool():
		draw_rect(Rect2(Vector2.ZERO, artboard_size), COLOR_BORDER_ACTIVE, false, lw)
		_draw_corner_guides(w, h, inv)
		for hp in get_handle_positions():
			var hr := Rect2(hp - Vector2(hs, hs) * 0.5, Vector2(hs, hs))
			draw_rect(hr, COLOR_HANDLE_FILL, true)
			draw_rect(hr, COLOR_BORDER_ACTIVE, false, lw)
	else:
		draw_rect(Rect2(Vector2.ZERO, artboard_size), COLOR_BORDER_NORMAL, false, lw)

	_draw_dimension_pill(w, h, inv)

## Pinta la parte de `o` que queda fuera de `p` (hasta 4 tiras sin solaparse).
func _draw_ring(o: Rect2, p: Rect2, col: Color) -> void:
	var top := p.position.y - o.position.y
	if top > 0.0:
		draw_rect(Rect2(o.position, Vector2(o.size.x, top)), col, true)
	var bot := o.end.y - p.end.y
	if bot > 0.0:
		draw_rect(Rect2(Vector2(o.position.x, p.end.y), Vector2(o.size.x, bot)), col, true)
	var y0 := maxf(o.position.y, p.position.y)
	var y1 := minf(o.end.y, p.end.y)
	if y1 > y0:
		var left := p.position.x - o.position.x
		if left > 0.0:
			draw_rect(Rect2(Vector2(o.position.x, y0), Vector2(left, y1 - y0)), col, true)
		var right := o.end.x - p.end.x
		if right > 0.0:
			draw_rect(Rect2(Vector2(p.end.x, y0), Vector2(right, y1 - y0)), col, true)

func _draw_corner_guides(w: float, h: float, inv: float) -> void:
	var gl := 14.0 * inv
	var go := 6.0 * inv
	var lw := maxf(1.0 * inv, 0.5)
	draw_line(Vector2(-go - gl, 0),  Vector2(-go, 0),         COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(0, -go - gl),  Vector2(0, -go),         COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(w + go, 0),    Vector2(w + go + gl, 0),  COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(w, -go - gl),  Vector2(w, -go),         COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(-go - gl, h),  Vector2(-go, h),         COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(0, h + go),    Vector2(0, h + go + gl),  COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(w + go, h),    Vector2(w + go + gl, h),  COLOR_GUIDE_LINES, lw)
	draw_line(Vector2(w, h + go),    Vector2(w, h + go + gl),  COLOR_GUIDE_LINES, lw)

## Se dibuja en píxeles de pantalla (escala `inv`): con la letra agrandada y
## luego encogida por el zoom, las cifras salían aplastadas.
func _draw_dimension_pill(w: float, h: float, inv: float) -> void:
	var font      := ThemeDB.fallback_font
	var font_size := 11
	var label     := "%d × %d" % [w, h]
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).ceil()
	var padding   := Vector2(10, 4)
	var pill_size := text_size + padding * 2.0
	draw_set_transform(Vector2(w / 2.0, h + 14.0 * inv), 0.0, Vector2(inv, inv))
	var pill_pos  := Vector2(-roundf(pill_size.x / 2.0), 0.0)
	draw_rect(Rect2(pill_pos, pill_size), COLOR_PILL_BG, true)
	draw_string(font, pill_pos + padding + Vector2(0, roundf(font.get_ascent(font_size))),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.95, 0.95, 0.97))
	draw_set_transform(Vector2.ZERO)

# ─────────────────────────────────────────────────────────────────────────────
# Exportación (llamado por ImportExportManager — antes NO EXISTÍA, causaba
# "Nonexistent function 'export_to_svg'/'export_to_png'" al exportar SVG/PNG)
# ─────────────────────────────────────────────────────────────────────────────

## Documento SVG del artboard (motor común con PDF/EPS: vector_export.gd).
## Con `path` lo escribe además en disco.
func export_to_svg(path: String, transparent: bool = false) -> String:
	var VE = _vexp()
	var svg: String = VE.to_svg(VE.collect(self, transparent))
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_string(svg)
			file.close()
		else:
			push_error("Artboard.export_to_svg: no se pudo abrir %s para escritura" % path)
	return svg

static func _vexp():   # exportador bajo demanda (no se compila al arrancar)
	return load("res://script_gdscript/system/vector_export.gd")

## `transparent`: sin el fondo del artboard (PNG/WEBP con alfa).
## `only` + `crop`: solo esos objetos (hijos directos), recortados a `crop`
## (coordenadas del artboard) — exportar un elemento suelto.
func render_to_image(img_scale: float = 1.0, transparent: bool = false, only: Array = [], crop: Rect2 = Rect2()) -> Image:
	var area := crop if crop.has_area() else Rect2(Vector2.ZERO, artboard_size)
	var ER = load("res://script_gdscript/system/export_raster.gd")
	var sub_viewport := SubViewport.new()
	var out_size := Vector2i((area.size * img_scale).round()).max(Vector2i.ONE)
	var ss: int = ER.oversample(out_size)
	img_scale *= ss
	sub_viewport.size = out_size * ss
	ER.smooth(sub_viewport)
	sub_viewport.transparent_bg = transparent
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	# La copia se RECONSTRUYE con el serializador del proyecto (duplicate()
	# no copiaba el contenido del texto nativo: los textos salían en blanco)
	# en un contenedor simple, no en otro artboard (no se registra como tal).
	var artboard_copy := Node2D.new()
	artboard_copy.scale = Vector2(img_scale, img_scale)
	artboard_copy.position = -area.position * img_scale
	if not transparent and fill_color.a > 0.0:
		var bg := ColorRect.new()
		bg.color = fill_color
		bg.size = artboard_size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		artboard_copy.add_child(bg)
	var Ser = load("res://scripts/canvas/canvas_serializer.gd")
	var elements: Array = []
	if not only.is_empty():
		for n in only:   # también objetos dentro de grupos (antes salían vacíos)
			if is_instance_valid(n) and is_ancestor_of(n):
				ER.add_copy(artboard_copy, n, self)
	else:
		elements = dormant_content() if is_dormant else Ser.serialize_elements(self)
		elements = elements.filter(func(e) -> bool: return not e.has("export_slice"))   # sectores
	Ser.instantiate_elements(artboard_copy, elements)
	if only.is_empty():   # página maestra debajo del contenido (informe §5)
		load("res://script_gdscript/shapes/master_pages.gd").attach_to_copy(self, artboard_copy)

	sub_viewport.add_child(artboard_copy)
	add_child(sub_viewport)
	# VAL-43: máscaras anidadas también en la imagen exportada
	load("res://script_gdscript/shapes/nested_masks.gd").refresh_under(artboard_copy, sub_viewport)

	if is_inside_tree():
		# 3 fotogramas: texto nativo y capas de efectos/shaders necesitan uno más.
		for i in 3:
			await get_tree().process_frame
			if i == 0 and is_instance_valid(artboard_copy):
				# VAL-25: los textos de la copia ajustan su nitidez solo si los
				# ve la cámara del lienzo; aquí se fija a la escala del PNG
				# (si no, los que estaban fuera de pantalla salían borrosos).
				ER.sharpen(artboard_copy)
			if not is_inside_tree():
				# la mesa se quitó a mitad (cerrar documento, pruebas): sin imagen
				if is_instance_valid(sub_viewport):
					sub_viewport.queue_free()
				return Image.new()

		if transparent and DisplayServer.get_name() != "headless":
			# color sin multiplicar por el alfa (si no, bordes y sombras oscuros)
			var straight: Array = await ER.straight_images(sub_viewport, [sub_viewport], get_tree(), ss)
			if is_instance_valid(sub_viewport):
				sub_viewport.queue_free()
			return straight[0] if not straight.is_empty() and straight[0] else Image.new()

	var image: Image = sub_viewport.get_texture().get_image()
	sub_viewport.queue_free()
	if ss > 1 and image and not image.is_empty():
		image.shrink_x2()
	return image

func export_to_png(path: String, png_scale: float = 1.0, transparent: bool = false) -> Error:
	var image: Image = await render_to_image(png_scale, transparent)
	return _save_image_safely(image, path, "png") if image else FAILED

func export_to_jpeg(path: String, scale_val: float = 1.0, quality: float = 90.0) -> Error:
	var image: Image = await render_to_image(scale_val, false)
	return _save_image_safely(image, path, "jpg", clampf(quality / 100.0, 0.1, 1.0)) if image else FAILED

func export_to_webp(path: String, scale_val: float = 1.0, quality: float = 90.0, transparent: bool = false) -> Error:
	var image: Image = await render_to_image(scale_val, transparent)
	if image == null:
		return FAILED
	# calidad 100 = sin pérdida
	return _save_image_safely(image, path, "webp", clampf(quality / 100.0, 0.1, 1.0), quality < 100.0)

func export_to_svg_string() -> String:
	return export_to_svg("")

## Crea y agrega una nueva Layer vacía a este artboard. Usado por
## Layer.copy_to() (scripts/ui/layer.gd) — antes no existía, esa llamada
## está protegida con has_method() así que no crasheaba, pero copiar una
## capa a otro artboard no hacía nada silenciosamente.
func create_layer(layer_display_name: String) -> Layer:
	var layer := Layer.new()
	layer.layer_id = "layer_%d_%d" % [Time.get_ticks_msec(), get_child_count()]
	layer.layer_name = layer_display_name
	add_child(layer)
	GlobalEvents.layer_created.emit()
	return layer

## Estado serializable del artboard y su contenido, para export JSON.
func get_state() -> Dictionary:
	var shapes: Array = []
	for child in get_children():
		if child.has_method("get_state"):
			shapes.append(child.get_state())
	return {
		"type": "artboard",
		"size": {"x": artboard_size.x, "y": artboard_size.y},
		"position": {"x": position.x, "y": position.y},
		"shapes": shapes,
	}

# ─────────────────────────────────────────────────────────────────────────────
# Importación (llamado por ImportExportManager — antes NO EXISTÍA, mismo bug
# que export_to_svg/export_to_png: "Nonexistent function" al importar)
# ─────────────────────────────────────────────────────────────────────────────

## Parser SVG con XMLParser (nativo de Godot, sin dependencias externas).
## Cubre rect/ellipse/circle/polygon/polyline/path — soporta round-trip
## completo de lo que produce nuestro propio export_to_svg. Un SVG externo
## complejo (gradientes, transforms anidados, curvas bezier reales en <path>)
## no se importa fielmente — ver _parse_svg_path_d.
func import_svg(file_path: String) -> void:
	var parser := XMLParser.new()
	var err := parser.open(file_path)
	if err != OK:
		push_error("Artboard.import_svg: no se pudo abrir %s (error %d)" % [file_path, err])
		return

	while parser.read() == OK:
		if parser.get_node_type() != XMLParser.NODE_ELEMENT:
			continue
		var attrs := _read_svg_attributes(parser)
		match parser.get_node_name():
			"rect":
				_import_svg_rect(attrs)
			"ellipse":
				_import_svg_ellipse(attrs)
			"circle":
				_import_svg_circle(attrs)
			"path":
				_import_svg_path(attrs)
			"polygon":
				_import_svg_polygon(attrs, true)
			"polyline":
				_import_svg_polygon(attrs, false)
			"text":
				_import_svg_text(attrs, parser)
	queue_redraw()

func _read_svg_attributes(parser: XMLParser) -> Dictionary:
	var attrs := {}
	for i in range(parser.get_attribute_count()):
		attrs[parser.get_attribute_name(i)] = parser.get_attribute_value(i)
	return attrs

func _svg_color(attrs: Dictionary, key: String, default_color: Color) -> Color:
	if not attrs.has(key):
		return default_color
	var value: String = attrs[key]
	if value.is_empty() or value == "none":
		return Color(0, 0, 0, 0)
	return Color(value)

func _import_svg_rect(attrs: Dictionary) -> void:
	var x := float(attrs.get("x", "0"))
	var y := float(attrs.get("y", "0"))
	var w := float(attrs.get("width", "0"))
	var h := float(attrs.get("height", "0"))
	if w <= 0.0 or h <= 0.0:
		return
	var poly := Polygon2D.new()
	poly.name = "Rect_Importado_%d" % get_child_count()
	poly.polygon = PackedVector2Array([
		Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)
	])
	poly.color = _svg_color(attrs, "fill", Color.WHITE)
	add_child(poly)

func _import_svg_ellipse(attrs: Dictionary) -> void:
	_add_ellipse_polygon(
		float(attrs.get("cx", "0")), float(attrs.get("cy", "0")),
		float(attrs.get("rx", "0")), float(attrs.get("ry", "0")),
		_svg_color(attrs, "fill", Color.WHITE)
	)

func _import_svg_circle(attrs: Dictionary) -> void:
	var r := float(attrs.get("r", "0"))
	_add_ellipse_polygon(
		float(attrs.get("cx", "0")), float(attrs.get("cy", "0")), r, r,
		_svg_color(attrs, "fill", Color.WHITE)
	)

func _add_ellipse_polygon(cx: float, cy: float, rx: float, ry: float, fill: Color) -> void:
	if rx <= 0.0 or ry <= 0.0:
		return
	const SEGMENTS := 64
	var pts := PackedVector2Array()
	for i in range(SEGMENTS):
		var angle: float = TAU * float(i) / float(SEGMENTS)
		pts.append(Vector2(cx + cos(angle) * rx, cy + sin(angle) * ry))
	var poly := Polygon2D.new()
	poly.name = "Ellipse_Importada_%d" % get_child_count()
	poly.polygon = pts
	poly.color = fill
	add_child(poly)

func _import_svg_polygon(attrs: Dictionary, closed: bool) -> void:
	if not attrs.has("points"):
		return
	var pts := _parse_svg_points(attrs["points"])
	if pts.size() < 2:
		return
	if closed:
		var poly := Polygon2D.new()
		poly.name = "Polygon_Importado_%d" % get_child_count()
		poly.polygon = pts
		poly.color = _svg_color(attrs, "fill", Color.WHITE)
		add_child(poly)
	else:
		var line := Line2D.new()
		line.name = "Polyline_Importada_%d" % get_child_count()
		line.points = pts
		line.default_color = _svg_color(attrs, "stroke", Color.BLACK)
		line.width = float(attrs.get("stroke-width", "2"))
		add_child(line)

func _parse_svg_points(points_str: String) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cleaned := points_str.strip_edges().replace(",", " ")
	var parts := cleaned.split(" ", false)
	var i := 0
	while i + 1 < parts.size():
		pts.append(Vector2(float(parts[i]), float(parts[i + 1])))
		i += 2
	return pts

func _import_svg_path(attrs: Dictionary) -> void:
	if not attrs.has("d"):
		return
	var pts := _parse_svg_path_d(attrs["d"])
	if pts.size() < 2:
		return
	var line := Line2D.new()
	line.name = "Path_Importado_%d" % get_child_count()
	line.points = pts
	line.default_color = _svg_color(attrs, "stroke", Color.BLACK)
	var stroke_width_str: String = attrs.get("stroke-width", "2")
	line.width = float(stroke_width_str) if not stroke_width_str.is_empty() else 2.0
	add_child(line)

func _import_svg_text(attrs: Dictionary, parser: XMLParser) -> void:
	var x: float = float(attrs.get("x", "0"))
	var y: float = float(attrs.get("y", "0"))
	var font_size: int = int(float(attrs.get("font-size", "24")))
	if font_size <= 0:
		font_size = 24
	var fill: Color = _svg_color(attrs, "fill", Color.BLACK)
	var family: String = String(attrs.get("font-family", "Inter"))

	var text_content := ""
	while parser.read() == OK:
		var ntype := parser.get_node_type()
		if ntype == XMLParser.NODE_TEXT:
			text_content += parser.get_node_data()
		elif ntype == XMLParser.NODE_ELEMENT_END:
			if parser.get_node_name() == "text":
				break
		elif ntype == XMLParser.NODE_ELEMENT and parser.get_node_name() == "tspan":
			continue

	text_content = text_content.strip_edges()
	if text_content.is_empty():
		return

	var cont := Node2D.new()
	cont.name = "Texto_Importado_%d" % get_child_count()
	cont.position = Vector2(x, y)
	cont.set_meta("shape_type", "text_title")
	cont.set_meta("text", text_content)
	cont.set_meta("font_size", font_size)
	cont.set_meta("font_family", family)
	cont.set_meta("text_color", fill)

	var label := WorldTextLabel.new()
	label.name = "DisplayLabel"
	label.base_font_size = font_size
	label.text = text_content
	label.add_theme_color_override("font_color", fill)
	label.add_theme_font_size_override("font_size", font_size)
	cont.add_child(label)

	add_child(cont)

## Soporta M/L/Z — exactamente lo que produce nuestro propio export_to_svg
## (ver _node_to_svg). NO soporta curvas C/Q/A: un <path> con curvas bezier
## reales de un SVG externo (vectorial, estándar, etc.) se importaría
## como los segmentos rectos entre los puntos de control listados, no como
## una traza fiel de la curva — suficiente para round-trip propio, no para
## import general de SVGs arbitrarios.
func _parse_svg_path_d(d: String) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var tokens := d.strip_edges().split(" ", false)
	var i := 0
	while i < tokens.size():
		var token: String = tokens[i]
		if token == "M" or token == "L":
			i += 1
			if i < tokens.size():
				var coords := tokens[i].split(",")
				if coords.size() == 2:
					pts.append(Vector2(float(coords[0]), float(coords[1])))
		i += 1
	return pts

## NO es un trazado vectorial real (sin detección de contornos/edge-tracing)
## — carga la imagen como Sprite2D para que el import no falle, y avisa
## claramente que no se vectorizó de verdad. Implementar tracing real
## (vectorial "Image Trace") es un algoritmo aparte, fuera de alcance aquí.
func vectorize_image(file_path: String) -> void:
	var image := Image.new()
	var err := image.load(file_path)
	if err != OK:
		push_error("Artboard.vectorize_image: no se pudo cargar %s (error %d)" % [file_path, err])
		return

	var texture := ImageTexture.create_from_image(image)
	var sprite := Sprite2D.new()
	var base_name := file_path.get_file().get_basename()
	if base_name.begins_with("_clipboard_paste"):
		sprite.name = "Captura_Portapapeles_%d" % get_child_count()
	elif not base_name.is_empty():
		sprite.name = "Foto_" + base_name
	else:
		sprite.name = "Foto_Importada_%d" % get_child_count()
	sprite.texture = texture
	sprite.centered = false
	add_child(sprite)

	var hm = get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if is_instance_valid(hm) and hm.has_method("register_action"):
		hm.register_action("Importar Foto/Imagen")
		hm.add_do(self.add_child.bind(sprite))
		hm.add_undo(self.remove_child.bind(sprite))
		hm.commit()

	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if is_instance_valid(sm) and sm.has_method("set_selection"):
		sm.set_selection([sprite])
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if is_instance_valid(ge) and ge.has_signal("selection_changed"):
		ge.selection_changed.emit([sprite])

func import_image_from_buffer(buffer: PackedByteArray, name_hint: String = "Foto_Web") -> Sprite2D:
	if buffer.is_empty():
		return null
	var image := Image.new()
	var err := image.load_png_from_buffer(buffer)
	if err != OK: err = image.load_jpg_from_buffer(buffer)
	if err != OK: err = image.load_webp_from_buffer(buffer)
	if err != OK: err = image.load_bmp_from_buffer(buffer)
	if err != OK:
		push_error("Artboard: no se pudo decodificar el buffer de imagen")
		return null

	var texture := ImageTexture.create_from_image(image)
	var sprite := Sprite2D.new()
	sprite.name = name_hint
	sprite.texture = texture
	sprite.centered = false
	add_child(sprite)

	var hm = get_node_or_null("/root/HistoryManager") if is_inside_tree() else null
	if is_instance_valid(hm) and hm.has_method("register_action"):
		hm.register_action("Importar Imagen Web")
		hm.add_do(self.add_child.bind(sprite))
		hm.add_undo(self.remove_child.bind(sprite))
		hm.commit()

	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if is_instance_valid(sm) and sm.has_method("set_selection"):
		sm.set_selection([sprite])
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if is_instance_valid(ge) and ge.has_signal("selection_changed"):
		ge.selection_changed.emit([sprite])

	return sprite

static var _title_script: GDScript = null
static func _get_title_script() -> GDScript:
	if _title_script == null:
		var scr := GDScript.new()
		scr.source_code = """extends WorldTextLabel
var _title_last_zoom: float = -1.0

func _process(_delta: float) -> void:
	var vp := get_viewport()
	if not vp: return
	var zoom: float = vp.get_canvas_transform().get_scale().x
	if zoom <= 0.0001: return
	if is_equal_approx(zoom, _title_last_zoom): return
	_title_last_zoom = zoom
	var inv: float = 1.0 / clampf(zoom, 0.0002, 100000.0)
	scale = Vector2(inv, inv)
	position = Vector2(0.0, -22.0 * inv)
"""
		scr.reload()
		_title_script = scr
	return _title_script

func _on_artboard_renamed() -> void:
	var label := get_node_or_null("ArtboardTitle") as Label
	if label:
		label.text = String(name)

## Título legible sobre el fondo REAL del lienzo (no el del tema: con tema claro
## el lienzo sigue siendo gris oscuro y el nombre no se leía). El color del
## lienzo se puede cambiar en la tarjeta rápida: vuelve a llamar por el grupo.
func _tint_title(label: Label) -> void:
	var dark := RenderingServer.get_default_clear_color().get_luminance() < 0.5
	label.add_theme_color_override("font_color", Color(0.94, 0.94, 0.96) if dark else Color(0.16, 0.17, 0.2))

func _on_theme_title(_m: String = "") -> void:
	var label := get_node_or_null("ArtboardTitle") as Label
	if label:
		_tint_title(label)

func _verificar_y_crear_titulo() -> void:
	var label := get_node_or_null("ArtboardTitle") as Label
	if not label:
		label = WorldTextLabel.new()
		label.name = "ArtboardTitle"
		label.visibility_layer = 2   # solo editor: la vista previa no lo dibuja
		label.set_script(_get_title_script())
		add_child(label)
	elif label.get_script() == null:
		label.set_script(_get_title_script())

	# El nombre REAL de la mesa (antes siempre «Artboard»), y al renombrarla.
	add_to_group(&"canvas_color_changed")
	label.text = String(name)
	if not renamed.is_connected(_on_artboard_renamed):
		renamed.connect(_on_artboard_renamed)
	_tint_title(label)
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed") and not tm.theme_changed.is_connected(_on_theme_title):
		tm.theme_changed.connect(_on_theme_title)
	label.add_theme_font_size_override("font_size", 12)
	label.position = Vector2(0, -22)

	# Habilitamos la interactividad en el Label para capturar el click
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	if not label.gui_input.is_connected(_on_title_gui_input):
		label.gui_input.connect(_on_title_gui_input)


## Guarda la imagen en un temporal y reemplaza el destino solo si salió bien
## (no deja un PNG/JPEG/WEBP cortado si algo falla a medias).
static func _save_image_safely(image: Image, path: String, fmt: String, q: float = 0.9, lossy: bool = true) -> Error:
	var tmp := path + ".tmp." + fmt
	var err: Error
	match fmt:
		"png": err = image.save_png(tmp)
		"jpg": err = image.save_jpg(tmp, q)
		_: err = image.save_webp(tmp, lossy, q)
	if err != OK or not FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
		return err if err != OK else ERR_FILE_CANT_WRITE
	err = _CS._replace_file(tmp, path)
	if err != OK:
		DirAccess.remove_absolute(tmp)
	return err
