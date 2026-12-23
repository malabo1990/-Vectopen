# =============================================================================
# RUTA: res://script_gdscript/canvas/page_snapshots.gd
# CACHÉ DE DIBUJO AL ALEJAR: con zoom pequeño, una página con muchas figuras
# se dibuja UNA vez en una textura y se muestra esa textura (desplazar y hacer
# zoom ya no redibuja miles de figuras: Godot hacía 2 llamadas de dibujo por
# figura sin agruparlas).
#
# Cómo, sin tocar el documento: Godot dibuja un objeto solo si ÉL Y TODOS SUS
# PADRES comparten capa de visibilidad con la vista. Se cambia UNA propiedad
# de la página (visibility_layer → solo CACHE_BIT) y la vista principal deja
# de dibujarla; un SubViewport que comparte el mismo mundo (y sí incluye
# CACHE_BIT) la dibuja en la textura. Las figuras no cambian (visible, capas
# ocultas, guardar… siguen igual).
#
# Se usa con zoom < ZOOM_MAX y páginas de MIN_ITEMS objetos o más; se quita
# al acercarse, al seleccionar algo de la página o mientras se edita (gesto
# en curso); se rehace tras cada paso del historial.
# =============================================================================
extends Node2D

const ZOOM_MAX := 0.5
const MIN_ITEMS := 600
const CACHE_BIT := 1 << 9           # capa de visibilidad 10
const SPRITE_BIT := 1 << 10         # la textura: solo en la vista principal
const MAX_TEX := 4096
const SCAN_FRAMES := 6

var canvas: Node2D = null
var enabled := true
var _snaps := {}                    # página → {vp, sprite, zoom, layer, ready}
var _tick := 0
var _dirty := false

func _ready() -> void:
	name = "PageSnapshots"
	z_index = 0
	var vp := get_viewport()
	if vp:
		# la vista principal no dibuja las páginas en caché (CACHE_BIT)
		vp.canvas_cull_mask = vp.canvas_cull_mask & ~CACHE_BIT
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("history_changed"):
		hm.history_changed.connect(func(_a = null, _b = null, _c = null, _d = null) -> void: _dirty = true)

func _zoom() -> float:
	var vp := get_viewport()
	return vp.get_canvas_transform().get_scale().x if vp else 1.0

func _busy() -> bool:
	# un gesto en curso (arrastrar, dibujar…): no cambiar de modo a mitad
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)

func _has_selection_in(page: Node) -> bool:
	var sm := get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("get_selected"):
		for n in sm.get_selected():
			if is_instance_valid(n) and (n == page or page.is_ancestor_of(n)):
				return true
	return false

func _eligible(page: Node2D, z: float) -> bool:
	if not enabled or z >= ZOOM_MAX or not page.is_visible_in_tree():
		return false
	if bool(page.get("is_dormant")):
		return false
	if page.get_child_count() < MIN_ITEMS:
		return false
	return not _has_selection_in(page)

func _process(_d: float) -> void:
	_tick += 1
	if _tick % SCAN_FRAMES != 0 or _busy():
		return
	var z := _zoom()
	var pages: Array = get_tree().get_nodes_in_group("artboards")
	for page in pages:
		if not (page is Node2D) or not is_instance_valid(page):
			continue
		var want := _eligible(page, z)
		if want and not _snaps.has(page):
			_start(page, z)
		elif not want and _snaps.has(page):
			_stop(page)
		elif want:
			var s: Dictionary = _snaps[page]
			# zoom muy distinto o contenido cambiado: volver a dibujar
			if _dirty or absf(z / float(s["zoom"]) - 1.0) > 0.35:
				_render(page, s, z)
	_dirty = false
	for page in _snaps.keys():
		if not is_instance_valid(page):
			_drop(page)

## Tamaño de la página en mundo.
func _rect(page: Node2D) -> Rect2:
	var sz: Vector2 = page.artboard_size if "artboard_size" in page else Vector2(800, 600)
	return Rect2(page.global_position, sz)

func _start(page: Node2D, z: float) -> void:
	var vp := SubViewport.new()
	vp.name = "_PageSnap"
	vp.world_2d = get_viewport().world_2d
	vp.transparent_bg = true
	# lo mismo que ve la vista principal (sin las texturas de caché ni el
	# contenido que las máscaras anidadas esconden con su HIDE_BIT)
	vp.canvas_cull_mask = 0xFFFFF & ~SPRITE_BIT & ~load("res://script_gdscript/shapes/nested_masks.gd").HIDE_BIT & ~load("res://script_gdscript/canvas/object_snapshots.gd").HIDE_BIT
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var sp := Sprite2D.new()
	sp.name = "_PageSnapSprite"
	sp.centered = false
	sp.visibility_layer = SPRITE_BIT | 1
	sp.texture = vp.get_texture()
	sp.visible = false
	add_child(sp)
	var s := {"vp": vp, "sprite": sp, "zoom": z, "layer": page.visibility_layer, "ready": false}
	_snaps[page] = s
	_render(page, s, z)

## Dibuja la página en la textura (a la resolución del zoom actual) y, cuando
## está lista, deja de dibujarse en la vista principal.
func _render(page: Node2D, s: Dictionary, z: float) -> void:
	var r := _rect(page)
	var k := clampf(z, 0.01, 1.0)
	var size := (r.size * k).ceil()
	if size.x > MAX_TEX or size.y > MAX_TEX:
		k *= minf(MAX_TEX / size.x, MAX_TEX / size.y)
		size = (r.size * k).ceil()
	var vp: SubViewport = s["vp"]
	vp.size = Vector2i(maxi(1, int(size.x)), maxi(1, int(size.y)))
	vp.canvas_transform = Transform2D(0.0, Vector2(k, k), 0.0, -r.position * k)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	s["zoom"] = z
	var sp: Sprite2D = s["sprite"]
	sp.position = r.position
	sp.scale = Vector2.ONE / k
	# mientras se dibuja, la página sigue viéndose normal; luego se cambia
	page.visibility_layer = int(s["layer"]) | CACHE_BIT
	(func() -> void:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if is_instance_valid(page) and _snaps.get(page) == s:
			sp.visible = true
			page.visibility_layer = CACHE_BIT   # la vista principal ya no la dibuja
			s["ready"] = true).call()

func _stop(page: Node2D) -> void:
	var s: Dictionary = _snaps[page]
	if is_instance_valid(page):
		page.visibility_layer = int(s["layer"])
	_drop(page)

func _drop(page) -> void:
	var s: Dictionary = _snaps.get(page, {})
	_snaps.erase(page)
	for k in ["vp", "sprite"]:
		if is_instance_valid(s.get(k)):
			(s[k] as Node).queue_free()

## Quita todas las cachés (exportar, guardar a imagen… o al apagar).
func clear_all() -> void:
	for page in _snaps.keys():
		_stop(page)

func is_cached(page: Node) -> bool:
	return _snaps.has(page) and bool(_snaps[page].get("ready", false))
