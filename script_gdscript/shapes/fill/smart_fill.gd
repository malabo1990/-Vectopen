# =============================================================================
# RUTA: res://script_gdscript/shapes/fill/smart_fill.gd
# RELLENO INTELIGENTE: el objeto que pinta una zona de region_map.gd.
#   · Es un trazado Bézier normal (VectorPath) sin línea: se elige, se recolorea
#     y se borra sin tocar el dibujo, y lo entienden todos los paneles.
#   · Se coloca DEBAJO de las líneas y encima de lo que ya tapaba esa zona. Si
#     alguna línea queda debajo (la de una figura con relleno), el contorno se
#     mete medio grosor para no taparla.
#   · EN VIVO: guarda de qué líneas sale (meta "smart_fill"). Al cambiar una, se
#     rehace solo con ellas. Si se mueve o se retoca el relleno a mano, se suelta
#     (y se vuelve a enganchar al deshacer).
# La forma calculada no va al historial: sale siempre de las líneas.
# =============================================================================
extends RefCounted

const Map = preload("res://script_gdscript/shapes/fill/region_map.gd")
const Src = preload("res://script_gdscript/shapes/fill/region_sources.gd")
const PolySet = preload("res://script_gdscript/shapes/poly_set.gd")
const Simplify = preload("res://script_gdscript/shapes/paths/path_simplify.gd")
const Patterns = preload("res://script_gdscript/shapes/patterns.gd")
const _Turnos = preload("res://script_gdscript/utils/turnos.gd")

const META := Src.META       # {tol, mode, src: [[id, 6 números]…], marks: [[n.º de src, contorno, s0, s1, sentido, tramos]…]}
const UID := "fill_uid"      # identificador estable de cada línea
const GROUP := &"vectopen_smart_fill"
const LIVE_GROUPS := ["repeat", "blend", "layout", "symbol_id", "table", "art_gen"]
const NEAR := 0.02           # px: dos sitios iguales

static var _state := {}      # id del relleno → {links, src, own, seen, failed, lost}
static var _busy := false
static var _scheduled := false
static var _arriving: Array = []
static var _uids := {}       # memoria de un fotograma: uid → [objetos]
static var _uids_at := -1

static func is_fill(n: Node) -> bool:
	return Src.is_fill(n)

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

# ── mapa de la página ────────────────────────────────────────────────────────
## Zonas de una página. `only`: contar solo estos objetos.
static func map_of(page: Node2D, opts: Dictionary = {}, only: Array = []) -> Dictionary:
	var parts := Src.of_page(page, only)
	var map := Map.build(Src.strands(parts["lines"]), opts)
	map["lines"] = parts["lines"]
	map["covers"] = parts["covers"]
	map["page"] = page
	map["mode"] = String(opts.get("mode", "auto"))
	return map

# ── sitio en las capas ───────────────────────────────────────────────────────
static func _chain(n: Node, page: Node) -> Array:
	var out: Array = []
	var p := n.get_parent()
	while p != null:
		out.push_front(p)
		if p == page:
			break
		p = p.get_parent()
	return out

static func _child_in(parent: Node, n: Node) -> int:
	var p := n
	while p != null and p.get_parent() != parent:
		p = p.get_parent()
	return p.get_index() if p != null else -1

## Dónde va el relleno de la zona `i`: {"parent", "index"}.
static func site(map: Dictionary, i: int) -> Dictionary:
	var page: Node2D = map["page"]
	var nodes := sources(map, i)
	var chain: Array = _chain(nodes[0], page) if not nodes.is_empty() else [page]
	for n in nodes.slice(1):
		var other := _chain(n, page)
		var k := 0
		while k < mini(chain.size(), other.size()) and chain[k] == other[k]:
			k += 1
		chain = chain.slice(0, k)
	# en un grupo que se maneja solo (repetición, fusión, tabla…), por fuera
	for k in chain.size():
		if LIVE_GROUPS.any(func(m: String) -> bool: return chain[k].has_meta(m)):
			chain = chain.slice(0, k)
			break
	var parent: Node = chain[chain.size() - 1] if not chain.is_empty() else page
	var face: Dictionary = map["faces"][i]
	var at := Map.inner_point(face)
	var low := parent.get_child_count()
	var boxes: Array = _boxes(map)
	for k in boxes.size():
		var n: Node = map["lines"][k]
		if not (boxes[k][0] as Rect2).intersects(face["box"]) or (boxes[k][1] and not (n in nodes)):
			continue
		var c := _child_in(parent, n)
		if c >= 0:
			low = mini(low, c)
	var top := 0
	for k in map["covers"].size():
		if _covers(map, k, at):
			top = maxi(top, _child_in(parent, map["covers"][k]) + 1)
	return {"parent": parent, "index": maxi(low, top)}

## Caja de cada línea y si además tapa (se miran una vez por mapa).
static func _boxes(map: Dictionary) -> Array:
	if not map.has("boxes"):
		map["boxes"] = (map["lines"] as Array).map(func(n: Node2D) -> Array: return [Src.Trim.rough_box(n).grow(0.01), Src.paints_area(n)])
	return map["boxes"]

## ¿Lo que tapa número `k` cubre el punto `at`?
static func _covers(map: Dictionary, k: int, at: Vector2) -> bool:
	var n = map["covers"][k]
	if not is_instance_valid(n) or not n.is_inside_tree():
		return false
	var boxes: Dictionary = map.get_or_add("cover_boxes", {})
	if not boxes.has(k):
		boxes[k] = Rect2() if n is Sprite2D else Src.Trim.rough_box(n).grow(1.0)
	return (n is Sprite2D or (boxes[k] as Rect2).has_point(at)) and Src.covers_point(n, at)

## Objetos que rodean la zona, sin repetir.
static func sources(map: Dictionary, i: int) -> Array:
	var out: Array = []
	for b in Map.borders(map, i):
		if is_instance_valid(b[0]) and not (b[0] in out):
			out.append(b[0])
	return out

# ── forma ────────────────────────────────────────────────────────────────────
## Contornos (Curve2D, en global) de la zona `i`; `under`: objetos cuya línea
## queda debajo del relleno y no se debe tapar.
static func outline(map: Dictionary, i: int, under: Array = []) -> Array:
	var cut: Array = []
	var face: Dictionary = map["faces"][i]
	for r in face["rings"]:
		for h in r:
			var e: Dictionary = map["edges"][h >> 1]
			for it in [[e["st"]]] + e["also"]:
				if it[0] < map["real"]:
					var st: Dictionary = map["strands"][it[0]]
					if float(st.get("half", 0.0)) > 0.05 and st.get("node") in under:
						cut.append([e["pts"], st["half"]])
	if cut.is_empty():
		return Map.curves(map, i)
	var pieces: Array = PolySet.of_rings_evenodd([face["outer"]] + face["holes"])
	for c in cut:
		pieces = PolySet.subtract(pieces, PolySet.from_rings(Geometry2D.offset_polyline(c[0], c[1], Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)))
	var out: Array = []
	for ring in PolySet.rings(pieces):
		var c := Simplify.points_to_curve(ring, true, 0.05)
		if c.point_count >= 3 or (c.point_count == 2 and absf(PolySet.area(ring)) > 1.0):
			out.append(c)
	return out if not out.is_empty() else Map.curves(map, i)

static func _under(map: Dictionary, i: int, parent: Node, index: int) -> Array:
	return sources(map, i).filter(func(n: Node) -> bool:
		var c := _child_in(parent, n)
		return c >= 0 and c < index)

static func _to_space(c: Curve2D, inv: Transform2D) -> Curve2D:
	var out := Curve2D.new()
	for k in c.point_count:
		out.add_point(inv * c.get_point_position(k), inv.basis_xform(c.get_point_in(k)), inv.basis_xform(c.get_point_out(k)))
	return out

static func _put_shape(g: VectorPath, curves: Array, inv: Transform2D) -> void:
	var subs: Array[Curve2D] = []
	for c in curves.slice(1):
		subs.append(_to_space(c, inv))
	g.subpaths = subs
	g.curve = _to_space(curves[0], inv)
	g.queue_redraw()

# ── crear ────────────────────────────────────────────────────────────────────
## Relleno nuevo para la zona `i`, aún fuera del árbol: {"node", "parent", "index"}.
static func make(map: Dictionary, i: int, paint: Dictionary) -> Dictionary:
	var where := site(map, i)
	var parent: Node = where["parent"]
	var curves := outline(map, i, _under(map, i, parent, where["index"]))
	if curves.is_empty():
		return {}
	var back := (parent as Node2D).global_transform.affine_inverse() if parent is Node2D else Transform2D.IDENTITY
	var g := VectorPath.new()
	g.closed = true
	g.fill_rule = 0
	g.stroke_width = 0.0
	g.stroke_color = Color(0, 0, 0, 0)
	g.position = back * (map["faces"][i]["box"] as Rect2).get_center()
	_put_shape(g, curves, g.transform.affine_inverse() * back)
	put_paint(g, paint)
	g.set_meta(META, {})
	_write_meta(g, map, i, (parent as Node2D).global_transform * g.transform if parent is Node2D else g.transform)
	g.add_to_group(GROUP)
	where["node"] = g
	return where

## {"type": "solid", "color"} · degradado (como en el inspector) ·
## {"type": "pattern", "id", "params"}
static func put_paint(g: Node, paint: Dictionary) -> void:
	if String(paint.get("type", "")) == "pattern":
		var ink: Variant = paint.get("color")
		if ink is Color:
			g.set("fill_color", ink)
		Patterns.apply(g, String(paint.get("id", "")), paint.get("params", {}))
		return
	if not Patterns.fill_of(g).is_empty():
		Patterns.clear(g)
	var ic := _tree().root.get_node_or_null("InspectorCore") if _tree() else null
	if ic:
		ic._write(g, "fill_paint", paint.duplicate(true))
	elif paint.get("color") is Color:
		g.set("fill_color", paint["color"])

## La pintura de un relleno, para poder volver a ponerla.
static func paint_of(g: Node) -> Dictionary:
	var pat := Patterns.fill_of(g)
	if not pat.is_empty():
		return {"type": "pattern", "id": String(pat["id"]), "params": pat.duplicate(true), "color": g.get("fill_color")}
	var ic := _tree().root.get_node_or_null("InspectorCore") if _tree() else null
	var p: Variant = ic._read(g, "fill_paint") if ic else null
	return p if p is Dictionary else {"type": "solid", "color": g.get("fill_color")}

## El relleno que ya ocupa la zona `i` (la misma, no una más grande); null si no hay.
static func fill_on(map: Dictionary, i: int) -> Node2D:
	var face: Dictionary = map["faces"][i]
	var box: Rect2 = face["box"]
	var at := Map.inner_point(face)
	var covers: Array = map["covers"]
	for k in range(covers.size() - 1, -1, -1):
		var n = covers[k]
		if is_instance_valid(n) and is_fill(n) and _covers(map, k, at) and _alike(Src.Trim.rough_box(n), box, 0.12):
			return n
	return null

## Dos cajas casi iguales (`slack`: parte del lado que pueden diferir).
static func _alike(a: Rect2, b: Rect2, slack: float) -> bool:
	var room := Vector2.ONE * 1.5 + b.size * slack
	var d := (a.position - b.position).abs()
	var e := (a.end - b.end).abs()
	return d.x <= room.x and d.y <= room.y and e.x <= room.x and e.y <= room.y

# ── de qué líneas sale ───────────────────────────────────────────────────────
static func _uid(n: Node) -> String:
	if not n.has_meta(UID):
		n.set_meta(UID, "%08x%04x" % [randi(), Time.get_ticks_usec() & 0xffff])
	return String(n.get_meta(UID))

static func _numbers(x: Transform2D) -> Array:
	return [x.x.x, x.x.y, x.y.x, x.y.y, x.origin.x, x.origin.y]

static func _transform(a: Array) -> Transform2D:
	return Transform2D(Vector2(a[0], a[1]), Vector2(a[2], a[3]), Vector2(a[4], a[5]))

static func _write_meta(g: Node2D, map: Dictionary, i: int, xf: Transform2D) -> void:
	var nodes := sources(map, i)
	var inv := xf.affine_inverse()
	var marks: Array = []
	for b in Map.borders(map, i):
		if is_instance_valid(b[0]):
			marks.append([nodes.find(b[0]), b[1], b[2], b[3], b[4], b[5]])
	g.set_meta(META, {"tol": map["tol"], "mode": map.get("mode", "auto"), "marks": marks,
		"src": nodes.map(func(n: Node2D) -> Array: return [_uid(n), _numbers(inv * n.global_transform)])})

static func _same_place(a: Transform2D, b: Transform2D, slack: float = NEAR) -> bool:
	return a.origin.distance_to(b.origin) <= slack and a.x.distance_to(b.x) <= 0.0005 and a.y.distance_to(b.y) <= 0.0005

static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for k in a.size():
		if a[k][0] != b[k][0] or not _same_place(a[k][1], b[k][1]):
			return false
	return true

## [forma, sitio en la página] de un objeto.
static func _look(n: Node2D, inv: Transform2D) -> Array:
	return [Src.shape_key(n), inv * n.global_transform]

static func _own(g: VectorPath, inv: Transform2D) -> Array:
	return [hash([Src.curve_key(g.curve)] + g.subpaths.map(func(c: Curve2D) -> int: return Src.curve_key(c))), inv * g.global_transform]

static func _by_uid(uid: String) -> Array:
	var now := Engine.get_process_frames()
	if _uids_at != now:
		_uids_at = now
		_uids = {}
		var canvas := _tree().get_first_node_in_group("_vectopen_canvas")
		var stack: Array = [canvas.get_node_or_null("ArtboardsContainer") if canvas else null]
		if stack[0] == null:
			stack = [_tree().root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.has_meta(UID):
				_uids.get_or_add(String(n.get_meta(UID)), []).append(n)
			stack.append_array(n.get_children())
	return _uids.get(uid, [])

## Engancha el relleno a sus líneas tal y como están ahora (al abrir, pegar o
## duplicar): de las copias con el mismo identificador, las que casan en su sitio.
static func _hook(g: VectorPath) -> void:
	var meta: Dictionary = g.get_meta(META, {})
	var inv := Src.page_of(g).global_transform.affine_inverse()
	var st := {"links": [], "src": [], "own": _own(g, inv), "seen": [], "failed": [], "lost": 0}
	st["seen"] = st["own"]
	var back := g.global_transform.affine_inverse()
	for s in meta.get("src", []):
		var want := _transform(s[1])
		var best: Node2D = null
		for n in _by_uid(String(s[0])):
			if n is Node2D and _same_place(back * (n as Node2D).global_transform, want, 0.5):
				best = n
				break
		st["links"].append(best.get_instance_id() if best else 0)
		st["src"].append(_look(best, inv) if best else [0, Transform2D.IDENTITY])
	if 0 in st["links"]:
		st["own"] = [0, Transform2D.IDENTITY]   # suelto: no sigue a nadie
	_state[g.get_instance_id()] = st

static func _nodes(st: Dictionary, page: Node) -> Array:
	return (st["links"] as Array).map(func(id: int) -> Node2D:
		var n = instance_from_id(id) if id != 0 else null
		return n if n is Node2D and is_instance_valid(n) and n.is_inside_tree() and page.is_ancestor_of(n) else null)

## ¿Sigue enganchado a sus líneas?
static func is_live(g: Node) -> bool:
	if not is_fill(g) or not g.is_inside_tree():
		return false
	if not _state.has(g.get_instance_id()):
		_hook(g as VectorPath)
	var st: Dictionary = _state[g.get_instance_id()]
	var page := Src.page_of(g)
	return not (null in _nodes(st, page)) and not st["links"].is_empty() \
		and _same([st["own"]], [_own(g as VectorPath, page.global_transform.affine_inverse())])

# ── en vivo ──────────────────────────────────────────────────────────────────
## Rehace el relleno si cambiaron sus líneas. Devuelve si lo cambió.
static func sync_one(g: Node) -> bool:
	if _busy or not (g is VectorPath) or not is_fill(g) or not g.is_inside_tree():
		return false
	var id := g.get_instance_id()
	if not _state.has(id):
		_hook(g)
		return false
	var st: Dictionary = _state[id]
	var page := Src.page_of(g)
	var inv := page.global_transform.affine_inverse()
	var own := _own(g, inv)
	var before: Array = st["seen"]
	st["seen"] = own
	var kept := _same([own], [st["own"]])
	var nodes := _nodes(st, page)
	if null in nodes:
		var gone := hash(nodes.map(func(n) -> bool: return n == null))
		if kept and st["lost"] != gone:   # una línea se partió, se unió o se borró
			st["lost"] = gone
			return _find_again(g, page)
		return false
	st["lost"] = 0
	var src := nodes.map(func(n: Node2D) -> Array: return _look(n, inv))
	if _same(src, st["src"]):
		return false
	if not kept:
		if not _same([before], [st["own"]]):
			return false   # retocado a mano: ya no sigue a las líneas
		if _moved_together(st, src, own):
			st["src"] = src
			st["own"] = own
			return false
	if not st["failed"].is_empty() and _same(src, st["failed"]):
		return false
	if not _redo(g, nodes, page, not kept):
		st["failed"] = src
		return false
	return true

static func _moved_together(st: Dictionary, src: Array, own: Array) -> bool:
	if own[0] != st["own"][0]:
		return false
	var step: Transform2D = own[1] * (st["own"][1] as Transform2D).affine_inverse()
	for k in src.size():
		if src[k][0] != st["src"][k][0] or not _same_place(src[k][1], step * st["src"][k][1], 0.2):
			return false
	return true

## Nueva forma a partir de sus líneas. `check`: solo si sale casi la que tiene
## (dibujo y rellenos escalados a la vez).
static func _redo(g: VectorPath, nodes: Array, page: Node2D, check: bool) -> bool:
	var meta: Dictionary = g.get_meta(META)
	var map := Map.build(Src.strands(nodes), {"mode": meta.get("mode", "auto"), "tol": meta.get("tol", 0.0)})
	map["page"] = page
	map["mode"] = meta.get("mode", "auto")
	var marks: Array = (meta.get("marks", []) as Array).map(func(m: Array) -> Array:
		return [nodes[int(m[0])], int(m[1]), float(m[2]), float(m[3]), int(m[4]), int(m[5])])
	var box := Src.Trim.rough_box(g)
	var i := Map.face_like(map, marks, box)
	if i < 0 or (check and not _alike(map["faces"][i]["box"], box, 0.05)):
		return false
	var was := _area_of(g)
	if float(map["faces"][i]["area"]) > was * 1.02:
		# Crece: ¿la línea se movió, o se abrió un hueco? Con solo SUS líneas, por
		# un hueco se escapaba hasta el borde de la página y tapaba el dibujo.
		if float(map["faces"][i]["area"]) > was * 1.5:
			var full := _page_map(page, {"mode": map["mode"], "tol": meta.get("tol", 0.0)})
			var j := Map.face_like(full, marks, box)
			if j < 0:
				return false
			if float(full["faces"][j]["area"]) < float(map["faces"][i]["area"]) * 0.98:
				map = full
				i = j
		if _swallows(g, map, i):
			return false   # se queda como estaba hasta que la zona se cierre
	return _take(g, map, i)

static func _area_of(g: Node2D) -> float:
	return PolySet.total_area(PolySet.of_rings_evenodd(Src.PathCut.global_polys(g)))

static var _full := {}   # mapa de la página entera de este fotograma

static func _page_map(page: Node2D, opts: Dictionary) -> Dictionary:
	var key := [Engine.get_process_frames(), page.get_instance_id(), opts]
	if _full.get("key") != key:
		_full = {"key": key, "map": map_of(page, opts)}
	return _full["map"]

## ¿La cara `i` se comería otro relleno que antes no estaba dentro de `g`?
static func _swallows(g: Node2D, map: Dictionary, i: int) -> bool:
	var f: Dictionary = map["faces"][i]
	var page: Node = map["page"]
	for o in _tree().get_nodes_in_group(GROUP):
		if o == g or not (o is Node2D) or not page.is_ancestor_of(o) or not (o as Node2D).is_visible_in_tree():
			continue
		if not (f["box"] as Rect2).intersects(Src.Trim.rough_box(o)):
			continue
		var p := _point_in(o)
		if p != Vector2.INF and Map.has_point(f, p) and not Src.covers_point(g, p):
			return true
	return false

## Un punto de dentro de un relleno ya hecho (el del triángulo más grande).
static func _point_in(o: Node2D) -> Vector2:
	var out := Vector2.INF
	var top := 0.0
	for r in Src.PathCut.global_polys(o):
		var tri := Geometry2D.triangulate_polygon(r)
		for k in range(0, tri.size(), 3):
			var a: Vector2 = r[tri[k]]
			var b: Vector2 = r[tri[k + 1]]
			var c: Vector2 = r[tri[k + 2]]
			var big := absf((b - a).cross(c - a))
			if big > top and Src.covers_point(o, (a + b + c) / 3.0):
				top = big
				out = (a + b + c) / 3.0
	return out

static func _take(g: VectorPath, map: Dictionary, i: int) -> bool:
	var curves := outline(map, i, _under(map, i, g.get_parent(), g.get_index()))
	if curves.is_empty():
		return false
	_busy = true
	_put_shape(g, curves, g.global_transform.affine_inverse())
	_write_meta(g, map, i, g.global_transform)
	_busy = false
	_remember(g, map, i)
	return true

static func _remember(g: VectorPath, map: Dictionary, i: int) -> void:
	var inv := (map["page"] as Node2D).global_transform.affine_inverse()
	var nodes := sources(map, i)
	var own := _own(g, inv)
	_state[g.get_instance_id()] = {"links": nodes.map(func(n: Node) -> int: return n.get_instance_id()),
		"src": nodes.map(func(n: Node2D) -> Array: return _look(n, inv)), "own": own, "seen": own, "failed": [], "lost": 0}

## Faltan líneas (cortadas, unidas, cambiadas por otras): si alrededor sigue
## habiendo la misma zona, se engancha a las de ahora.
static func _find_again(g: VectorPath, page: Node2D) -> bool:
	var box := Src.Trim.rough_box(g)
	var meta: Dictionary = g.get_meta(META)
	var near: Array = Src.of_page(page)["lines"].filter(func(n: Node2D) -> bool:
		return Src.Trim.rough_box(n).grow(float(meta.get("tol", 0.0)) + 4.0).intersects(box))
	var map := Map.build(Src.strands(near), {"mode": meta.get("mode", "auto"), "tol": meta.get("tol", 0.0)})
	map["page"] = page
	map["mode"] = meta.get("mode", "auto")
	var i := Map.face_like(map, [], box)
	if i < 0 or not _alike(map["faces"][i]["box"], box, 0.03):
		return false
	return _take(g, map, i)

static func on_history_step() -> void:
	if _busy or _tree() == null or _tree().get_nodes_in_group(GROUP).is_empty() or _scheduled:
		return
	_scheduled = true
	(func() -> void:
		_scheduled = false
		_uids_at = -1
		var all := _tree().get_nodes_in_group(GROUP)
		if _state.size() > all.size() * 2 + 200:
			for id in _state.keys():
				if not is_instance_id_valid(id):
					_state.erase(id)
		_Turnos.run(&"smart_fill", all, sync_one)).call_deferred()

## Mientras se arrastra: solo los rellenos de las líneas `moving`.
static func follow(moving: Array) -> void:
	if _busy or _tree() == null:
		return
	var ids := {}
	for n in moving:
		if is_instance_valid(n):
			ids[n.get_instance_id()] = true
			for c in (n as Node).find_children("*", "", true, false):
				ids[c.get_instance_id()] = true
	for g in _tree().get_nodes_in_group(GROUP):
		var st: Dictionary = _state.get(g.get_instance_id(), {})
		if not ids.has(g.get_instance_id()) and not st.is_empty() and (st["links"] as Array).any(func(id: int) -> bool: return ids.has(id)):
			sync_one(g)

static func sync_now() -> int:
	var n := 0
	_uids_at = -1
	if _tree():
		for g in _tree().get_nodes_in_group(GROUP):
			n += int(sync_one(g))
	return n

## Al abrir o pegar: todos los de una tanda se enganchan a la vez.
static func adopt(g: Node) -> void:
	if not is_fill(g):
		return
	g.add_to_group(GROUP)
	if _arriving.is_empty():
		(func() -> void:
			var list := _arriving
			_arriving = []
			_uids_at = -1
			for n in list:
				if is_instance_valid(n) and n.is_inside_tree() and not _state.has(n.get_instance_id()):
					_hook(n)).call_deferred()
	_arriving.append(g)

## Deja de seguir a las líneas: pasa a ser un trazado normal.
static func forget(g: Node) -> void:
	if g.has_meta(META):
		g.remove_meta(META)
	if g.is_in_group(GROUP):
		g.remove_from_group(GROUP)
	_state.erase(g.get_instance_id())
