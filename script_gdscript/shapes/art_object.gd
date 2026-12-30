# =============================================================================
# RUTA: res://script_gdscript/shapes/art_object.gd
# ARTE PROCEDURAL en el lienzo (0.3.3): un grupo VIVO con el generador y sus
# ajustes en la meta "art_gen"; dentro, un trazado (con muchas partes) por
# color y el fondo. Lo dibuja art_engine.gd.
#
#   · Cambiar un ajuste = rehacer la geometría de esos mismos trazados: los
#     efectos, la opacidad o la fusión puestos a mano se conservan, y un color
#     cambiado en el lienzo pasa a la paleta del dibujo.
#   · `rebuild` al momento; `rebuild_soon` en un hilo mientras se arrastra (se
#     estira lo que hay y solo cuenta el último cambio).
#   · Deshacer guarda ajustes, no geometría: misma semilla, mismo dibujo.
#   · «Convertir en trazados» = quitar la meta: queda un grupo normal.
# =============================================================================
extends RefCounted

const Engine_ = preload("res://script_gdscript/shapes/art_engine.gd")
const META := &"art_gen"        # {type, size: [w, h], clip, …ajustes}
const LAYER := &"art_layer"     # nº de capa del trazado (el fondo, −1)
const WAS := &"art_was"         # lo último que escribió el motor: [tinta, color, exacto, grosor, estilo]

const _Blend = preload("res://script_gdscript/shapes/blend.gd")
const _Modes = preload("res://script_gdscript/shapes/blend_modes.gd")

static var recorder: Callable = Callable()
static var _jobs := {}

static func is_art(n: Variant) -> bool:
	return is_instance_valid(n) and n is Node2D and (n as Node).has_meta(META)

## El dibujo que contiene a `n` (o `n` mismo).
static func art_of(n: Variant) -> Node2D:
	var p: Node = n if is_instance_valid(n) and n is Node else null
	while p and not ("artboard_size" in p):
		if is_art(p):
			return p
		p = p.get_parent()
	return null

static func size_of(p: Dictionary) -> Vector2:
	var s: Array = p.get("size_px", [100, 100])
	return Vector2(float(s[0]), float(s[1]))

## Todos los ajustes, con los de fábrica donde falten.
static func params(g: Node) -> Dictionary:
	var m: Dictionary = g.get_meta(META, {})
	var id := String(m.get("type", "ht_classic"))
	var p := Engine_.defaults(id, size_of(m))
	p.merge(m, true)
	return p

static func layers_of(g: Node) -> Array:
	return g.get_children().filter(func(c) -> bool: return c is VectorPath and c.has_meta(LAYER))

# ── dónde ───────────────────────────────────────────────────────────────────
## Marco para un dibujo nuevo: {parent, xf, size, clip, image}. Una figura
## cerrada → su contorno; una imagen → su tamaño y su tono; nada → la página.
static func frame_for(n: Node2D) -> Dictionary:
	if not is_instance_valid(n):
		return {}
	if "artboard_size" in n:
		return {"parent": n, "xf": Transform2D(0.0, n.artboard_size * 0.5), "size": n.artboard_size}
	var rot := n.rotation
	if n is Sprite2D:
		var r := (n as Sprite2D).get_rect()
		return {"parent": n.get_parent(), "xf": Transform2D(rot, n.transform * r.get_center()), "size": r.size * n.scale.abs(), "image": photo(n), "above": n}
	var pts := _outline(n)
	if pts.size() < 3:
		return {}
	var inv := Transform2D(-rot, Vector2.ZERO)
	var box := Rect2(inv * pts[0], Vector2.ZERO)
	var loc := PackedVector2Array()
	for q in pts:
		loc.append(inv * q)
		box = box.expand(loc[loc.size() - 1])
	if box.size.x < 2.0 or box.size.y < 2.0:
		return {}
	var clip := PackedVector2Array()
	for q in loc:
		clip.append(q - box.position)
	if clip.size() > 160:
		clip = load("res://script_gdscript/system/vector_export.gd")._simplify_ring(clip, maxf(box.size.length() * 0.0002, 0.05))
	var out := {"parent": n.get_parent(), "xf": Transform2D(rot, Transform2D(rot, Vector2.ZERO) * box.get_center()), "size": box.size, "above": n}
	if not _is_box(clip, box.size):
		out["clip"] = Engine_.flat_points(clip)
	return out

static func _outline(n: Node2D) -> PackedVector2Array:
	if n is Line2D or (n is VectorPath and not n.closed) or String(n.get_meta("shape_type", "")) in ["group", "light", "text_title", "text_paragraph"]:
		return PackedVector2Array()
	return _Blend.outline(n)

static func _is_box(pts: PackedVector2Array, size: Vector2) -> bool:
	for q in pts:
		if minf(minf(absf(q.x), absf(q.x - size.x)), minf(absf(q.y), absf(q.y - size.y))) > 0.05:
			return false
	return true

## La foto, pequeña y dentro de los ajustes: basta para el tono.
static func photo(s: Sprite2D) -> String:
	var img: Image = s.texture.get_image() if s.texture else null
	if img == null or img.is_empty():
		return ""
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	if s.region_enabled:
		img = img.get_region(Rect2i(s.region_rect))
	if s.flip_h:
		img.flip_x()
	if s.flip_v:
		img.flip_y()
	img.convert(Image.FORMAT_RGBA8)
	var k := 320.0 / maxi(img.get_width(), img.get_height())
	if k < 1.0:
		img.resize(maxi(int(img.get_width() * k), 1), maxi(int(img.get_height() * k), 1), Image.INTERPOLATE_LANCZOS)
	return Marshalls.raw_to_base64(img.save_png_to_buffer())

# ── geometría → trazados ────────────────────────────────────────────────────
## Capas con los nodos ya alrededor del centro (vale para un hilo).
static func geometry(p: Dictionary) -> Array:
	var size := size_of(p)
	var out: Array = Engine_.build(String(p.get("type", "")), p, size)
	for l in out:
		l["parts"] = (l["parts"] as Array).map(func(q: PackedVector2Array) -> PackedVector2Array:
			var part := q.duplicate()
			for i in range(2, part.size(), 3):
				part[i] -= size * 0.5
			return part)
	return out

static func rebuild(g: Node2D) -> void:
	if not is_art(g):
		return
	if _jobs.has(g.get_instance_id()):
		_jobs[g.get_instance_id()]["stale"] = true
	var p := params(g)
	_apply(g, geometry(p), p)

static func _apply(g: Node2D, layers: Array, p: Dictionary) -> void:
	var have := {}
	for c in layers_of(g):
		have[int(c.get_meta(LAYER))] = c
	var had_none := have.is_empty()
	var at := 0
	var n := 0
	var changed := have.size() != layers.size()
	for l in layers:
		var bg := int(l["ink"]) < 0
		var key := -1 if bg else n
		if not bg:
			n += 1
		var style := "line" if not l["fill"] and not l.has("fill_color") else ("hide" if l.has("fill_color") else "fill")
		var c: VectorPath = have.get(key)
		var is_new := c == null
		if is_new:
			c = VectorPath.new()
			c.name = "Fondo" if bg else "Color %d" % n
			c.set_meta(LAYER, key)
			g.add_child(c)
			c.owner = g.owner
		have.erase(key)
		var old: Array = c.get_meta(WAS, [])
		var curves: Array[Curve2D] = []
		for part in l["parts"]:
			var cv := Curve2D.new()
			cv.set("_data", {"points": part})
			curves.append(cv)
		c.closed = l["closed"]
		c.set_meta(&"is_closed", l["closed"])
		c.fill_rule = 1 if l.get("nonzero", false) else 0
		var none: Array[Curve2D] = []
		c.subpaths = none
		c.curve = curves[0]
		c.subpaths = curves.slice(1)
		var col: Color = l["color"]
		var w := float(l.get("width", 0.0))
		match style:
			"line":
				c.fill_color = Color(0, 0, 0, 0)
				c.stroke_color = col
				c.stroke_width = w
			"hide":
				c.fill_color = l["fill_color"]
				c.stroke_color = col
				c.stroke_width = w
			_:
				c.fill_color = col
				if is_new or old.is_empty() or String(old[4]) != style:
					c.stroke_width = 0.0
					c.stroke_color = col
		if is_new or old.is_empty() or String(old[4]) != style:
			c.stroke_cap_start = 0 if style == "fill" else 1
			c.stroke_cap_end = 0 if style == "fill" else 1
			c.stroke_join = 0 if style == "fill" else 1
		var mul: bool = l.get("multiply", false)
		if mul != (old.size() > 5 and bool(old[5])):
			_Modes.apply(c, "multiply" if mul else "normal")
		c.scale = Vector2.ONE
		c.set_meta(WAS, [int(l["ink"]), col.to_html(), bool(l.get("exact", true)), w, style, mul])
		if c.get_index() != at:
			g.move_child(c, at)
		at += 1
	for k in have:
		_drop(have[k])
	g.set_meta(&"_art_built", size_of(p))
	if changed and not had_none:
		_Blend.layers_changed()   # la lista de Capas, con el mismo orden

static func _drop(c: Node) -> void:
	var sm: Node = _root("SelectionManager")
	if sm and sm.has_method("is_selected") and sm.is_selected(c):
		sm.deselect(c)
	if c.get_parent():
		c.get_parent().remove_child(c)
	c.queue_free()

static func _root(n: String) -> Node:
	var t := Engine.get_main_loop() as SceneTree
	return t.root.get_node_or_null(n) if t else null

## Lo cambiado a mano en los trazados (color, grosor, fondo borrado) → ajustes.
static func harvest(g: Node2D) -> Dictionary:
	var p: Dictionary = (g.get_meta(META) as Dictionary).duplicate(true)
	var all := params(g)
	var cols: Array = (all["colors"] as Array).duplicate()
	var bg_seen := false
	for c in layers_of(g):
		var was: Array = c.get_meta(WAS, [])
		if was.size() < 5:
			continue
		var now: Color = c.fill_color if String(was[4]) == "fill" else c.stroke_color
		var changed: bool = now.to_html() != String(was[1])
		if int(was[0]) < 0:
			bg_seen = true
			if changed:
				p["bg"] = "#" + now.to_html(now.a < 1.0)
		elif changed and bool(was[2]) and int(was[0]) < cols.size():
			cols[int(was[0])] = "#" + now.to_html(now.a < 1.0)
			p["colors"] = cols
		if String(was[4]) != "fill" and all.has("width") and not is_equal_approx(c.stroke_width, float(was[3])):
			p["width"] = c.stroke_width
	if not bg_seen and String(all.get("bg", "")) != "" and not layers_of(g).is_empty():
		p["bg"] = ""
	return p

# ── mientras se arrastra: en un hilo ────────────────────────────────────────
static func rebuild_soon(g: Node2D) -> void:
	if not is_art(g):
		return
	_stretch(g)
	var id := g.get_instance_id()
	if _jobs.has(id):
		_jobs[id]["again"] = true
		return
	var p := params(g).duplicate(true)
	var job := {"again": false, "stale": false}
	_jobs[id] = job
	job["task"] = WorkerThreadPool.add_task(func() -> void:
		var out := geometry(p)
		_done.call_deferred(id, out, p), false, "arte procedural")

static func _done(id: int, layers: Array, p: Dictionary) -> void:
	var job: Dictionary = _jobs.get(id, {})
	_jobs.erase(id)
	if job.is_empty():
		return
	WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	var g := instance_from_id(id) as Node2D
	if not is_art(g) or job["stale"]:
		return
	_apply(g, layers, p)
	if job["again"]:
		rebuild_soon(g)

static func busy() -> bool:
	return not _jobs.is_empty()

## Hasta que llegue el dibujo nuevo, el de ahora estirado al tamaño pedido.
static func _stretch(g: Node2D) -> void:
	var built: Vector2 = g.get_meta(&"_art_built", Vector2.ZERO)
	var want := size_of(g.get_meta(META))
	if built.x > 0.0 and built.y > 0.0 and not built.is_equal_approx(want):
		for c in layers_of(g):
			c.scale = want / built

# ── operaciones (con deshacer) ──────────────────────────────────────────────
static func _commit(action: String, do_fn: Callable, undo_fn: Callable) -> void:
	if recorder.is_valid():
		recorder.call(action, do_fn, undo_fn)
	else:
		var hm := _root("HistoryManager")
		if hm:
			hm.register_action(action)
			hm.add_do(do_fn)
			hm.add_undo(undo_fn)
			hm.commit()
	do_fn.call()

## Dibujo nuevo. `at`: lo que da `frame_for`. `opts`: ajustes distintos de los
## de fábrica.
static func make(id: String, at: Dictionary, opts: Dictionary = {}) -> Node2D:
	if not Engine_.GENERATORS.has(id) or at.is_empty():
		return null
	var parent: Node = at["parent"]
	var size: Vector2 = at["size"]
	var p := Engine_.defaults(id, size)
	p.merge(clean(id, opts), true)
	p["type"] = id
	p["size_px"] = [snappedf(size.x, 0.01), snappedf(size.y, 0.01)]
	if at.has("clip"):
		p["clip"] = at["clip"]
	if String(at.get("image", "")) != "":
		p["image"] = at["image"]
		if p.has("tone") and not opts.has("tone"):
			p["tone"] = "image"
	var g := Node2D.new()
	g.set_meta(&"shape_type", "group")
	g.set_meta(META, p)
	g.name = NameUtils.unique_child_name(parent, String(TranslationServer.translate(Engine_.title(id))))
	g.transform = at["xf"]
	var above: Node = at.get("above")
	_commit("Arte procedural", func() -> void:
		parent.add_child(g)
		if is_instance_valid(above) and above.get_parent() == parent:
			parent.move_child(g, above.get_index() + 1)
		g.owner = parent if "artboard_size" in parent else parent.owner
		rebuild(g)
		_Blend.layers_changed(), func() -> void:
		var sm := _root("SelectionManager")
		if sm and sm.is_selected(g):
			sm.deselect(g)
		parent.remove_child(g)
		_Blend.layers_changed())
	return g

## Cambia ajustes con un paso de deshacer. `before`: los de antes, si ya se han
## ido viendo en vivo mientras se arrastraba.
static func set_params(g: Node2D, opts: Dictionary, before: Dictionary = {}) -> void:
	var a := before if not before.is_empty() else harvest(g)
	var b := (harvest(g) if before.is_empty() else (g.get_meta(META) as Dictionary)).duplicate(true)
	b.merge(clean(String(opts.get("type", b.get("type", ""))), opts), true)
	_commit("Arte procedural · ajustes", write.bind(g, b), write.bind(g, a))

static func write(g: Node2D, p: Dictionary, soon := false) -> void:
	if not is_instance_valid(g):
		return
	g.set_meta(META, p.duplicate(true))
	if soon:
		rebuild_soon(g)
	else:
		rebuild(g)

## Otro generador en el mismo marco: conserva semilla y colores si `keep`.
static func retype(g: Node2D, id: String, keep_colors := true, opts := {}) -> void:
	var now := harvest(g)
	var p := Engine_.defaults(id, size_of(now))
	for k in ["size_px", "clip", "image"] + (["bg", "colors"] if keep_colors else []) + (["seed"] if p.has("seed") else []):
		if now.has(k):
			p[k] = now[k]
	if p.has("tone") and p.has("image") and String(now.get("tone", "")) == "image":
		p["tone"] = "image"
	p.merge(clean(id, opts), true)
	p["type"] = id
	# el nombre de serie sigue al generador; uno puesto a mano, no
	var old_name := String(g.name)
	var auto := String(TranslationServer.translate(Engine_.title(String(now.get("type", "")))))
	var new_name := old_name
	if old_name.begins_with(auto) and g.get_parent():
		new_name = NameUtils.unique_child_name(g.get_parent(), String(TranslationServer.translate(Engine_.title(id))))
	_commit("Arte procedural · generador", func() -> void:
		g.name = new_name
		write(g, p)
		_Blend.layers_changed(), func() -> void:
		g.name = old_name
		write(g, now)
		_Blend.layers_changed())

## Solo ajustes que existen, dentro de sus límites.
static func clean(id: String, opts: Dictionary) -> Dictionary:
	var out := {}
	if not Engine_.GENERATORS.has(id):
		return out
	var known := {}
	for c in Engine_.controls(id):
		known[c["key"]] = c
	for k in Engine_.GENERATORS[id][4]:
		if not known.has(k) and Engine_.PARAMS.has(k):
			var d: Array = Engine_.PARAMS[k]
			known[k] = {"min": d[1], "max": d[2], "step": d[3]}
	for k in opts:
		if k in ["bg"]:
			out[k] = _hex(opts[k])
		elif k == "colors" and (opts[k] is Array or opts[k] is PackedColorArray):
			out[k] = Array(opts[k]).slice(0, 12).map(func(c) -> String: return _hex(c))
		elif k in ["invert"]:
			out[k] = bool(opts[k])
		elif k in ["type", "image", "clip", "size_px"]:
			out[k] = opts[k]
		elif known.has(k):
			var c: Dictionary = known[k]
			if c.has("options"):
				if (c["options"] as Array).any(func(o) -> bool: return o[0] == String(opts[k])) or (k == "tone" and String(opts[k]) == "image"):
					out[k] = String(opts[k])
			else:
				var v := clampf(float(opts[k]), float(c["min"]), float(c["max"]))
				if float(c["step"]) >= 1.0:
					out[k] = int(roundf(v))
				else:
					out[k] = v
	return out

static func _hex(c: Variant) -> String:
	if c is Color:
		return "#" + (c as Color).to_html((c as Color).a < 1.0)
	return "" if String(c) == "" else ("#" + Color(String(c)).to_html(Color(String(c)).a < 1.0))

## Queda un grupo normal con sus trazados.
static func expand(g: Node2D) -> void:
	var p := harvest(g)
	var list := layers_of(g)
	var tags: Array = list.map(func(c) -> Array: return [c.get_meta(LAYER), c.get_meta(WAS)])
	_commit("Arte procedural · convertir en trazados", func() -> void:
		g.remove_meta(META)
		for c in list:
			c.remove_meta(LAYER)
			c.remove_meta(WAS)
		_Blend.layers_changed(), func() -> void:
		g.set_meta(META, p)
		for i in list.size():
			list[i].set_meta(LAYER, tags[i][0])
			list[i].set_meta(WAS, tags[i][1])
		_Blend.layers_changed())

## El dibujo como imagen (`scale` píxeles por unidad), en su mismo sitio.
static func to_image(g: Node2D, scale: float = 2.0) -> Sprite2D:
	var p := harvest(g)
	var full := params(g)
	full.merge(p, true)
	var size := size_of(full)
	scale = minf(scale, 8192.0 / maxf(size.x, size.y))
	var img: Image = Engine_.image(Engine_.build(String(full["type"]), full, size), size, scale)
	if img == null:
		return null
	var sp := Sprite2D.new()
	sp.texture = ImageTexture.create_from_image(img)
	var parent := g.get_parent()
	sp.name = NameUtils.unique_child_name(parent, String(g.name))
	sp.transform = g.transform * Transform2D(0.0, size / Vector2(img.get_size()), 0.0, Vector2.ZERO)
	var at := g.get_index()
	_commit("Arte procedural · convertir en imagen", func() -> void:
		parent.remove_child(g)
		parent.add_child(sp)
		parent.move_child(sp, mini(at, parent.get_child_count() - 1))
		sp.owner = parent if "artboard_size" in parent else parent.owner
		_Blend.layers_changed(), func() -> void:
		parent.remove_child(sp)
		parent.add_child(g)
		parent.move_child(g, mini(at, parent.get_child_count() - 1))
		_Blend.layers_changed())
	return sp

# ── propiedades «art_seed», «art_cell»… (InspectorCore pone el deshacer) ─────
static func handles(prop: String) -> bool:
	return prop.begins_with("art_") and Engine_.PARAMS.has(prop.trim_prefix("art_"))

static func read_prop(n: Node, prop: String) -> Variant:
	if not is_art(n):
		return null
	var p := params(n)
	var k := prop.trim_prefix("art_")
	if not p.has(k):
		return null
	return float(p[k])

static func write_prop(n: Node, prop: String, value: Variant) -> void:
	if is_art(n):
		var p := harvest(n)
		p.merge(clean(String(p["type"]), {prop.trim_prefix("art_"): value}), true)
		write(n, p)

# ── tiradores del lienzo ────────────────────────────────────────────────────
static func scaled_params(p: Dictionary, s: Vector2) -> Dictionary:
	var out := p.duplicate(true)
	var size := size_of(p) * s
	out["size_px"] = [snappedf(maxf(size.x, 1.0), 0.01), snappedf(maxf(size.y, 1.0), 0.01)]
	var u := sqrt(maxf(s.x * s.y, 1e-6))
	for k in ["cell", "gap", "width"]:
		if out.has(k):
			out[k] = float(out[k]) * u
	if out.has("clip"):
		var c: Array = out["clip"]
		for i in c.size():
			c[i] = float(c[i]) * (s.x if i % 2 == 0 else s.y)
	return out

## Recién abierto, pegado o duplicado.
static func adopt(g: Node2D) -> void:
	g.set_meta(&"_art_built", size_of(g.get_meta(META)))
