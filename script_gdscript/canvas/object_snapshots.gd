# =============================================================================
# RUTA: res://script_gdscript/canvas/object_snapshots.gd
# IMAGEN COMPARTIDA DE LOS OBJETOS PESADOS (fusión 3D, filtros, shaders,
# efectos, máscaras). Los que nadie está tocando se dibujan con una imagen;
# todos los que son IGUALES —clones— usan la misma. 500 clones de un volumen
# de 61 pasos con filtro pasan de 30 000 mallas y 500 filtros a 500 imágenes.
#
#   · Lo elegido se dibuja siempre de verdad; si se eligen muchos a la vez,
#     siguen con su imagen y se repasan sin parar.
#   · La imagen se hace con una copia, a la nitidez del zoom actual; se rehace
#     sola cuando el objeto cambia o el zoom se detiene.
#   · El documento no se toca: se esconde solo en el servidor de dibujo.
#   · El trabajo va por turnos, unos milisegundos por fotograma.
# Como page_snapshots.gd, pero por objeto y a cualquier zoom.
# =============================================================================
extends Node2D

const ER = preload("res://script_gdscript/system/export_raster.gd")
const BR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const HIDE_BIT := 1 << 11        # objeto con imagen: la vista principal no lo dibuja
const MIN_HEAVY := 6             # con menos, no compensa
const MAX_TEX := 4096.0
const MAX_VRAM := 400_000_000.0  # bytes de imágenes a la vez
const MAX_LIVE := 6              # elegidos que se dibujan de verdad
const BUDGET_US := 5000          # por fotograma
const READY_FRAMES := 7          # texto, fusión, filtros y máscaras de la copia

var enabled := true
var _objs := {}      # id → {node, sig, key, item, off, z, fresh}
var _imgs := {}      # clave → {vp, tex, size, state, frames, users, k, rect}
var _queue: Array = []
var _heavy_ids := {} # id → bool
var _tick := 0
var _zoom := 0.0
var _still := 0
var _mat: CanvasItemMaterial = null
var _recheck := false
var _stale: Array = []
var _ready_ids: Array = []   # su imagen ya está: cambiar a ella por turnos
var _watch := {}     # elegidos que siguen con su imagen

func _ready() -> void:
	name = "ObjectSnapshots"
	_mat = CanvasItemMaterial.new()
	_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	var vp := get_viewport()
	if vp:
		vp.canvas_cull_mask = vp.canvas_cull_mask & ~HIDE_BIT
		load("res://script_gdscript/shapes/filter_fx.gd").editor_view = vp
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_signal("history_changed"):
		hm.history_changed.connect(func(_a = null, _b = null, _c = null, _d = null) -> void:
			_recheck = true
			_stale = _heavy_ids.keys())   # se vuelven a mirar por turnos

func _exit_tree() -> void:
	clear_all()

# ── qué objetos ──────────────────────────────────────────────────────────────
static func _on(v: Variant) -> bool:
	if v is Array:
		for e in v:
			if e is Dictionary and bool(e.get("enabled", true)):
				return true
		return false
	return v is Dictionary and not (v as Dictionary).is_empty()

## ¿Pesado, y sin nada que dependa de lo de fuera o del tiempo?
static func _heavy(n: Node2D) -> bool:
	var heavy := false
	var st: Array = [n]
	while not st.is_empty():
		var c: Node = st.pop_back()
		if String(c.get_meta("shape_type", "")) == "light" or c.is_in_group(ER.VLight.GROUP) or c is VectorModel3D:
			return false
		if ER.Blend.is_blend_material(c) or String(c.get_meta("blend_mode", "Normal")) != "Normal":
			return false
		if c.has_meta("filters") and _on(c.get_meta("filters")):
			heavy = true
			for f in c.get_meta("filters"):
				if f is Dictionary and String(f.get("type", "")) == "glass":
					return false   # el cristal enseña lo que hay detrás
		var cs = c.get_meta("custom_shader", {})
		if _on(cs):
			heavy = true
			if String(cs.get("code", "")).contains("TIME"):
				return false
		var fx = c.get("effects") if "effects" in c else c.get_meta("effects", [])
		if fx is Array and fx.any(func(e) -> bool: return e is Dictionary and bool(e.get("scene_light", false))):
			return false   # sigue a una luz de la página
		if _on(fx) or c.has_meta("blend") or (c is CanvasItem and int((c as CanvasItem).clip_children) != 0):
			heavy = true
		if c is Node2D and (c as Node2D).material is ShaderMaterial and c.has_meta("material_anim"):
			return false
		for k in c.get_children():
			if k is Node2D and not k.has_meta(&"_vectopen_internal"):
				st.append(k)
	return heavy

func _selected() -> Dictionary:
	var out := {}
	var sm := get_node_or_null("/root/SelectionManager")
	if sm:
		for n in sm.get_selected():
			var p: Node = n
			while p is Node2D and not ("artboard_size" in p):
				out[p.get_instance_id()] = true
				p = p.get_parent()
	return out

# ── firma del aspecto (sin sitio, nombre ni enlaces) ─────────────────────────
const _SKIP := ["name", "pos", "id", "brush_ref", "locked", "_blend_end", "uid"]

static func _norm(v: Variant) -> Variant:
	if v is Dictionary:
		var h: Array = []
		for k in v:
			if k in _SKIP:
				continue
			h.append(hash(k))
			h.append(BR._obj_hash(v[k]) if String(k) == "brush_obj" and v[k] is Dictionary else _norm(v[k]))
		return hash(h)
	if v is Array and not (v as Array).is_empty() and ((v as Array)[0] is Dictionary):
		return hash((v as Array).map(_norm))
	return hash(v)

static func signature(n: Node2D) -> Array:
	var d: Dictionary = load("res://scripts/canvas/canvas_serializer.gd")._serialize_element(n)
	if d.is_empty():
		return []
	# dos mitades: una firma de 32 bits sola podría confundir objetos distintos
	return [_norm(d), d.size(), int(_norm([d, n.scale, n.rotation, n.skew])), n.get_child_count()]

# ── ciclo ────────────────────────────────────────────────────────────────────
func _process(_d: float) -> void:
	_tick += 1
	var z := _px_scale()
	_still = _still + 1 if is_equal_approx(z, _zoom) else 0
	_zoom = z
	_follow()
	_cook()
	_reheavy()
	if _tick % 6 == 0 and enabled:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_scan()
		if _queue.is_empty():   # muchos elegidos: ver si se están cambiando
			for id in _watch:
				if _objs.has(id) and not _objs[id]["todo"]:
					_objs[id]["todo"] = true
					_queue.append(id)
	_work()

func _reheavy() -> void:
	var t0 := Time.get_ticks_usec()
	while not _stale.is_empty() and Time.get_ticks_usec() - t0 < 1000:
		var id: int = _stale.pop_back()
		var n = instance_from_id(id)
		if n is Node2D and (n as Node2D).is_inside_tree():
			_heavy_ids[id] = _heavy(n)
		else:
			_heavy_ids.erase(id)

func _px_scale() -> float:
	var vp := get_viewport()
	return (vp.get_final_transform() * vp.get_canvas_transform()).get_scale().x if vp else 1.0

func _scan() -> void:
	var sel := _selected()
	var want := {}
	for page in get_tree().get_nodes_in_group("artboards"):
		if not (page is Node2D) or not (page as Node2D).is_visible_in_tree() or bool(page.get("is_dormant")):
			continue
		if page.get_children().any(func(c): return c.is_in_group(ER.VLight.GROUP)):
			continue
		for n in page.get_children():
			if not (n is Node2D) or not (n as Node2D).visible or n.has_meta(&"_vectopen_internal") or String(n.name).begins_with("_"):
				continue
			var id := n.get_instance_id()
			if not _heavy_ids.has(id):
				_heavy_ids[id] = _heavy(n)
			if _heavy_ids[id]:
				want[id] = n
	if want.size() < MIN_HEAVY:
		want = {}
	_watch = {}
	for id in sel.keys():
		if want.has(id):
			_watch[id] = true
	if _watch.size() > MAX_LIVE:
		sel = {}
	else:
		_watch = {}
	for id in _objs.keys():
		if not want.has(id) or sel.has(id) or not is_instance_valid(_objs[id]["node"]):
			release(id)
	for id in want:
		if sel.has(id):
			continue
		if not _objs.has(id):
			_objs[id] = {"node": want[id], "sig": [], "key": "", "item": RID(), "off": Transform2D(), "z": 0.0, "xf": null, "idx": -1, "todo": true}
			_queue.append(id)
		elif _recheck or (_still > 12 and not is_equal_approx(_objs[id]["z"], _zoom)):
			if not _objs[id]["todo"]:
				_objs[id]["todo"] = true
				_queue.append(id)
	_recheck = false

## Por turnos: firma de cada objeto y su imagen (la de un igual, si la hay).
func _work() -> void:
	if _queue.is_empty() and _ready_ids.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not _ready_ids.is_empty() and Time.get_ticks_usec() - t0 < BUDGET_US:
		var o: Dictionary = _objs.get(_ready_ids.pop_back(), {})
		if not o.is_empty() and _imgs.has(o["key"]) and _imgs[o["key"]]["state"] == 2:
			_show(o, true)
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < BUDGET_US:
		var id: int = _queue.pop_front()
		if not _objs.has(id):
			continue
		var o: Dictionary = _objs[id]
		o["todo"] = false
		var n = o["node"]
		if not is_instance_valid(n) or not n.is_inside_tree():
			release(id)
			continue
		var sig := signature(n)
		if sig.is_empty():
			continue
		o["sig"] = sig
		o["z"] = _zoom
		var key := "%s@%.4f" % [str(sig), _zoom]
		if key == o["key"] and _imgs.has(key):
			continue
		if not _imgs.has(key):
			if _still < 3 or not _start(key, n):
				o["z"] = -1.0   # más tarde; mientras, sigue como está
				continue
		_use(o, key)

func _use(o: Dictionary, key: String) -> void:
	if o["key"] != key:
		if o["item"] != RID() and _imgs.get(o["key"], {}).get("state", 0) == 2:
			_drop_user(o, "old")
			o["old"] = o["key"]     # la imagen anterior sigue a la vista mientras tanto
			o["key"] = ""
		else:
			_drop_user(o, "key")
		o["key"] = key
		_imgs[key]["users"] += 1
	if _imgs[key]["state"] == 2:
		_show(o, true)

func _drop_user(o: Dictionary, field: String) -> void:
	var k: String = o.get(field, "")
	o[field] = ""
	if k == "" or not _imgs.has(k):
		return
	_imgs[k]["users"] -= 1
	if _imgs[k]["users"] <= 0:
		if is_instance_valid(_imgs[k]["vp"]):
			_imgs[k]["vp"].queue_free()
		_imgs.erase(k)

## Empieza a dibujar la copia. false = no cabe ahora.
func _start(key: String, n: Node2D) -> bool:
	var cooking := 0
	var bytes := 0.0
	for i in _imgs.values():
		cooking += int(i["state"] == 1)
		bytes += i["size"].x * i["size"].y * 4.0
	if cooking >= 3 or bytes > MAX_VRAM:
		return false
	var par := n.get_parent() as Node2D
	var r := _box(n, par)
	if not r.has_area():
		return false
	r = r.grow(4.0)
	var k := _zoom * par.get_global_transform().get_scale().x
	if maxf(r.size.x, r.size.y) * k * 2.0 <= 1024.0:
		k *= 2.0            # pequeña: el doble de nítida, sin apenas coste
	k = minf(k, MAX_TEX / maxf(r.size.x, r.size.y))
	var vp := SubViewport.new()
	vp.name = "_ObjectSnap"
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.size = Vector2i((r.size * k).ceil()).max(Vector2i.ONE)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var root := Node2D.new()
	root.scale = Vector2(k, k)
	root.position = -r.position * k
	vp.add_child(root)
	add_child(vp)
	ER.add_copy(root, n, par, true)
	load("res://script_gdscript/shapes/nested_masks.gd").refresh_under(root, vp)
	_imgs[key] = {"vp": vp, "size": Vector2(vp.size), "state": 1, "frames": 0, "users": 0, "k": k, "off": n.transform.affine_inverse() * Transform2D(0.0, r.position), "drawn": Engine.get_frames_drawn()}
	return true

## Lo que ocupa. Un volumen de texto en curva, por sus mallas ya hechas:
## recoger los contornos de sus 61 pasos costaba cerca de un segundo.
static func _box(n: Node2D, par: Node2D) -> Rect2:
	var r := Rect2()
	for c in n.get_children():
		if not c.has_meta(BR.ObjectBrush.TINT) and not c.has_meta("_blend_end"):
			continue
		var sr: Node = BR.of(c)
		var b: Rect2 = sr.visual_bounds() if sr else Rect2()
		if not b.has_area():
			return ER._extent(n, par)
		b = n.transform * ((c as Node2D).transform * b)
		r = b if not r.has_area() else r.merge(b)
	if not r.has_area():
		return ER._extent(n, par)
	return r.grow(ER._margin(n) * maxf(absf(n.scale.x), absf(n.scale.y)) + 4.0)

## Las copias en marcha: cuando ya se han dibujado enteras, se quedan en imagen.
func _cook() -> void:
	for key in _imgs.keys():
		var i: Dictionary = _imgs[key]
		if i["state"] != 1:
			continue
		queue_redraw()   # en reposo Godot no dibuja: hace falta para la copia
		if Engine.get_frames_drawn() == i["drawn"]:
			continue
		i["drawn"] = Engine.get_frames_drawn()
		i["frames"] += 1
		if i["frames"] == 1:
			ER.sharpen(i["vp"])
		if i["frames"] < READY_FRAMES:
			continue
		i["state"] = 2
		var vp: SubViewport = i["vp"]
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		for c in vp.get_children():
			c.queue_free()
		for id in _objs:
			if _objs[id]["key"] == key:
				_ready_ids.append(id)

func _draw() -> void:
	pass

## Cambia un objeto entre su imagen y su dibujo de verdad.
func _show(o: Dictionary, img: bool) -> void:
	var n = o["node"]
	if o["item"] != RID():
		RenderingServer.free_rid(o["item"])
		o["item"] = RID()
	if not is_instance_valid(n):
		return
	if not img:
		if o.get("hid", false):
			o["hid"] = false
			_hide(n, false)
			_filters(n, false)
		return
	_drop_user(o, "old")
	var i: Dictionary = _imgs[o["key"]]
	var it := RenderingServer.canvas_item_create()
	o["item"] = it
	RenderingServer.canvas_item_set_parent(it, (n.get_parent() as CanvasItem).get_canvas_item())
	RenderingServer.canvas_item_set_material(it, _mat.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(it, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_add_texture_rect(it, Rect2(Vector2.ZERO, i["size"] / float(i["k"])), i["vp"].get_texture().get_rid())
	o["off"] = i["off"]
	o["xf"] = null
	o["idx"] = -1
	if not o.get("hid", false):
		o["hid"] = true
		_hide(n, true)
		_filters(n, true)
	_place(o)

## Se esconde solo en el servidor de dibujo: la propiedad del nodo no cambia y
## no pasa a sus copias (un clon nacía escondido, con sus filtros despiertos).
func _hide(n: CanvasItem, on: bool) -> void:
	var all: Array = [n]
	if int(n.clip_children) != 0 and n.get_parent():   # el borde y el fondo de una máscara van a su lado
		for k in ["_MaskStroke_", "_TextFxBackHost_"]:
			var c = n.get_parent().get_node_or_null(k + str(n.get_instance_id()))
			if c is CanvasItem:
				all.append(c)
	for c: CanvasItem in all:
		RenderingServer.canvas_item_set_visibility_layer(c.get_canvas_item(), HIDE_BIT if on else c.visibility_layer)

func _filters(n: Node, asleep: bool) -> void:
	for f in n.find_children("FilterFx", "", true, false):
		if f.has_method("set_asleep"):
			f.set_asleep(asleep)
	for m in n.find_children("_MaskStroke_*", "", true, false):
		m.set_process(not asleep)

## Las imágenes siguen a su objeto (moverlo no la rehace).
func _follow() -> void:
	for id in _objs:
		var o: Dictionary = _objs[id]
		if o["item"] != RID():
			_place(o)

func _place(o: Dictionary) -> void:
	var n = o["node"]
	if not is_instance_valid(n) or not n.is_inside_tree():
		RenderingServer.canvas_item_set_visible(o["item"], false)
		return
	if o["xf"] == null or n.transform != o["xf"]:
		o["xf"] = n.transform
		RenderingServer.canvas_item_set_transform(o["item"], n.transform * o["off"])
	var ix: int = n.get_index()
	if ix != o["idx"]:
		o["idx"] = ix
		RenderingServer.canvas_item_set_draw_index(o["item"], ix)
		RenderingServer.canvas_item_set_z_index(o["item"], n.z_index)

func release(id: int) -> void:
	if not _objs.has(id):
		return
	var o: Dictionary = _objs[id]
	_show(o, false)
	_drop_user(o, "old")
	_drop_user(o, "key")
	_objs.erase(id)

func clear_all() -> void:
	for id in _objs.keys():
		release(id)
	_queue.clear()

func is_cached(n: Node) -> bool:
	return _objs.has(n.get_instance_id()) and _objs[n.get_instance_id()]["item"] != RID()

func image_count() -> int:
	return _imgs.size()
