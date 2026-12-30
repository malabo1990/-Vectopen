# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_trim.gd
# RECORTE INTELIGENTE: los cruces dividen cada trazado en TRAMOS; se quitan los
# que sobran y lo que queda se reconstruye con las curvas de siempre (no se
# ajusta ni se deforma nada). Si dos puntas quedan en el mismo cruce, se unen
# en un solo trazado con su esquina.
# También rehace los trazados de la Unión inteligente (path_joining.gd).
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const PathCut = preload("res://script_gdscript/shapes/path_cut.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const Exact = preload("res://script_gdscript/shapes/exact_curves.gd")
const NodeOps = preload("res://script_gdscript/tools/node_ops.gd")
const Profile = preload("res://script_gdscript/shapes/stroke_profile.gd")

const TOUCH := 0.75        # una punta a menos de esto de otro trazado también lo corta
const SAME_POINT := 0.1    # dos puntas a menos de esto son la misma
const TAIL_ONE := 0.6      # con un solo cruce, sobra el lado corto si es claramente más corto
const TAIL_TWO := 1.5      # con dos o más, las puntas de hasta 1,5 veces el centro
const LOOK := ["stroke_color", "stroke_width", "stroke_style"]

# ── hebras de los objetos ────────────────────────────────────────────────────
## Hebras (coordenadas globales) de un objeto: una por contorno. Con `bare`,
## las suyas sin contar sus efectos de forma.
static func strands_of(n: Node2D, bare: bool = false) -> Array:
	var fx: bool = not bare and PathFx.node_has(n)
	var out: Array = []
	var xf := n.global_transform
	if n is Line2D:
		var l := n as Line2D
		out.append(X.strand_of_points(xf * l.points, l.closed))
		out[0]["poly"] = true
	elif n is VectorPath and not fx:
		var vp := n as VectorPath
		for c in [vp.curve] + vp.subpaths:
			if c != null and c.point_count >= 2:
				out.append(X.strand(X.nodes_of(c, xf), vp.closed))
	else:
		var ex: Dictionary = {} if fx else Exact.for_shape(n)
		if not ex.is_empty():
			out.append(X.strand(X.nodes_of(ex["curve"], xf), bool(ex["closed"])))
		else:
			var closed := PathCut.is_closed(n)
			for ring in PathCut.global_polys(n):
				var st := X.strand_of_points(ring, closed)
				st["poly"] = (ring as PackedVector2Array).size() > 12
				out.append(st)
	for i in out.size():
		out[i]["node"] = n
		out[i]["ring"] = i
	return out.filter(func(s: Dictionary) -> bool: return int(s["n"]) >= 1)

## Caja aproximada (rápida) de un objeto en global, para descartar lejanos.
static func rough_box(n: Node2D) -> Rect2:
	if n is VectorPath and not PathFx.node_has(n) and (n as VectorPath).curve:
		var vp := n as VectorPath
		var b := Rect2()
		var first := true
		for c in [vp.curve] + vp.subpaths:
			for i in (c as Curve2D).point_count:
				var p: Vector2 = c.get_point_position(i)
				for q in [p, p + c.get_point_in(i), p + c.get_point_out(i)]:
					b = Rect2(q, Vector2.ZERO) if first else b.expand(q)
					first = false
		return n.global_transform * b
	return PathCut.global_bounds(n)

static func pool_of(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		if PathCut.editable(n):
			out.append_array(strands_of(n))
	return out

# ── cortes y tramos ──────────────────────────────────────────────────────────
## Sitios donde los demás (y ella misma) cortan la hebra `st`, en orden.
## `crumb`: no se corta a menos de esto de una punta (dejaría una miga).
static func cuts(st: Dictionary, pool: Array, touch: float = TOUCH, crumb: float = -1.0) -> PackedFloat64Array:
	var found: Array = []   # [s, punto]
	for b in pool:
		if not is_same(b, st) and not (st["box"] as Rect2).grow(touch).intersects((b["box"] as Rect2).grow(touch)):
			continue
		for h in X.find(st, b):
			if h["kind"] != "touch":
				found.append([h["s"], h["p"]])
		if b["closed"] or is_same(b, st):
			continue
		for e in ends_of(b):   # una punta apoyada en `st` (una T)
			var c := X.closest(st, e)
			if c["d"] <= touch and not found.any(func(f): return (f[1] as Vector2).distance_to(c["p"]) <= touch * 2.0):
				found.append([c["s"], c["p"]])
	found.sort_custom(func(x, y): return x[0] < y[0])
	var n: float = st["n"]
	var total := X.length(st)
	if crumb < 0.0:
		crumb = minf(1.0, total * 0.01)
	var out := PackedFloat64Array()
	var last := Vector2.INF
	for f in found:
		if last != Vector2.INF and last.distance_to(f[1]) < X.NEAR and f[0] - out[out.size() - 1] < 0.5:
			continue
		if not st["closed"] and (X.length(st, 0.0, f[0]) < crumb or X.length(st, f[0], n) < crumb):
			continue
		out.append(f[0])
		last = f[1]
	return out

static func ends_of(st: Dictionary) -> Array:
	var p: PackedVector2Array = st["pts"]
	return [p[0], p[p.size() - 1]]

## Tramos entre cortes: [[s0, s1]…] (en un cerrado el último da la vuelta).
static func sections(st: Dictionary, cs: PackedFloat64Array) -> Array:
	var n: float = st["n"]
	if cs.is_empty():
		return [[0.0, n]]
	var out: Array = []
	if st["closed"]:
		for i in cs.size():
			out.append([cs[i], cs[i + 1] if i + 1 < cs.size() else cs[0] + n])
		return out
	var prev := 0.0
	for c in cs:
		out.append([prev, c])
		prev = c
	out.append([prev, n])
	return out

static func section_at(st: Dictionary, secs: Array, s: float) -> int:
	for i in secs.size():
		if s >= secs[i][0] and s <= secs[i][1]:
			return i
		if st["closed"] and s + st["n"] <= secs[i][1]:
			return i
	return secs.size() - 1

## Lo que queda al quitar los tramos `gone` (índices): trozos [s0, s1] seguidos.
static func rest(st: Dictionary, secs: Array, gone: Array) -> Array:
	var out: Array = []
	for i in secs.size():
		if i in gone:
			continue
		if not out.is_empty() and i > 0 and not (i - 1 in gone):
			out[out.size() - 1][1] = secs[i][1]
		else:
			out.append([secs[i][0], secs[i][1]])
	# cerrado: el último trozo sigue por el primero
	if st["closed"] and out.size() > 1 and not (0 in gone) and not (secs.size() - 1 in gone):
		var tail: Array = out.pop_back()
		out[0] = [tail[0], out[0][1] + float(st["n"])]
	return out

## Tramos que son puntas sueltas: de una punta libre al primer cruce.
static func tails(st: Dictionary, secs: Array, pool: Array) -> Array:
	if st["closed"] or secs.size() < 2:
		return []
	var free: Array = ends_of(st).map(func(e: Vector2) -> bool:
		return not pool.any(func(b: Dictionary) -> bool:
			return not is_same(b, st) and (b["box"] as Rect2).grow(TOUCH).has_point(e) and X.closest(b, e)["d"] <= TOUCH))
	var la := X.length(st, 0.0, secs[0][1])
	var lb := X.length(st, secs[secs.size() - 1][0], st["n"])
	var out: Array = []
	if secs.size() == 2:
		if free[0] and la <= lb * TAIL_ONE:
			out.append(0)
		elif free[1] and lb <= la * TAIL_ONE:
			out.append(1)
		return out
	var mid := X.length(st) - la - lb
	if free[0] and la <= mid * TAIL_TWO:
		out.append(0)
	if free[1] and lb <= mid * TAIL_TWO:
		out.append(secs.size() - 1)
	return out

## Tramos que toca la línea `line` (global): [[hebra, tramos, índices]…].
static func touched_by(line: PackedVector2Array, pool: Array) -> Array:
	var out: Array = []
	if line.size() < 2:
		return out
	var ls := X.strand_of_points(line, false)
	for st in pool:
		if not (st["box"] as Rect2).grow(1.0).intersects((ls["box"] as Rect2).grow(1.0)):
			continue
		var hits := X.find(st, ls)
		if hits.is_empty():
			continue
		var secs := sections(st, cuts(st, pool))
		var gone: Array = []
		for h in hits:
			var i := section_at(st, secs, h["s"])
			if not i in gone:
				gone.append(i)
		out.append([st, secs, gone])
	return out

## Quitar tramos: `picks` = [[hebra, tramos, índices que sobran]…]. Devuelve lo
## mismo que rebuild().
static func without(picks: Array, pool: Array, join: bool = true) -> Array:
	var touched: Array = []
	for p in picks:
		if not (p[2] as Array).is_empty():
			touched.append([p[0], rest(p[0], p[1], p[2])])
	if touched.is_empty():
		return []
	return rebuild(touched, {"join": join, "others": pool})

# ── reconstruir ──────────────────────────────────────────────────────────────
## Objetos nuevos tras quitar tramos. `touched` = [[hebra, trozos que quedan]…].
## opts: join (unir puntas del mismo cruce), any_style (aunque el estilo no
## sea igual), smooth (suavizar la unión), newcomer (objeto que NO da el estilo
## al unir), moves ({hebra: [punto inicial, punto final]}, INF = igual),
## others: hebras sin tocar que pueden engancharse por una punta.
## Devuelve [[objeto, [nuevos], padre]…] para sustituirlos en un paso.
static func rebuild(touched: Array, opts: Dictionary = {}) -> Array:
	var chains: Array = []
	var by_node := {}      # objeto → contornos tocados
	var fresh: Array = []  # puntas nuevas (las de los cortes)
	for t in touched:
		var st: Dictionary = t[0]
		var node: Node2D = st["node"]
		if not by_node.has(node):
			by_node[node] = []
		by_node[node].append(int(st["ring"]))
		var mv: Array = (opts.get("moves", {}) as Dictionary).get(node, [Vector2.INF, Vector2.INF])
		for pc in t[1]:
			var nodes := X.piece(st, pc[0], pc[1])
			if nodes.size() < 2:
				continue
			if pc[0] <= 0.0 and mv[0] != Vector2.INF:
				nodes[0][0] = mv[0]
				fresh.append(mv[0])
			if pc[1] >= st["n"] and mv[1] != Vector2.INF:
				nodes[nodes.size() - 1][0] = mv[1]
				fresh.append(mv[1])
			chains.append(_chain(st, nodes, pc[0], pc[1]))
			fresh.append(nodes[0][0])
			fresh.append(nodes[nodes.size() - 1][0])
	if bool(opts.get("join", true)) and not fresh.is_empty():
		for st in opts.get("others", []):
			if st["closed"] or by_node.has(st["node"]) or _rings_in(st["node"]) > 1:
				continue
			if ends_of(st).any(func(e: Vector2) -> bool: return fresh.any(func(f: Vector2) -> bool: return f.distance_to(e) <= SAME_POINT)):
				var c := _chain(st, X.piece(st, 0.0, st["n"]), 0.0, st["n"])
				c["untouched"] = true
				chains.append(c)
		_join(chains, fresh, opts)
	# reparto: cada cadena en el sitio de su objeto principal
	var news := {}
	for node in by_node:
		news[node] = []
	for c in chains:
		if c.get("untouched", false):
			continue
		for pt in c["parts"]:
			if not news.has(pt["st"]["node"]):
				news[pt["st"]["node"]] = []
	for c in chains:
		if c.get("untouched", false):
			continue
		var nn := _build(c, opts)
		if nn:
			news[_home(c, opts)].append(nn)
	var out: Array = []
	for node in news:
		if by_node.has(node):
			var left := _untouched_rings(node, by_node[node])
			if left:
				news[node].push_front(left)
		var many: bool = news[node].size() > 1
		for i in news[node].size():
			(news[node][i] as Node).name = "%s %d" % [node.name, i + 1] if many else String(node.name)
		out.append([node, news[node], node.get_parent()])
	return out

static func _rings_in(n: Node) -> int:
	return 1 + (n as VectorPath).subpaths.size() if n is VectorPath else 1

static func _chain(st: Dictionary, nodes: Array, s0: float, s1: float) -> Dictionary:
	return {"nodes": nodes, "closed": false, "poly": bool(st.get("poly", false)), "brush": st["node"] is Line2D,
		"parts": [{"st": st, "s0": s0, "s1": s1, "rev": false}]}

static func _end(c: Dictionary, last: bool) -> Vector2:
	var nd: Array = c["nodes"]
	return nd[nd.size() - 1][0] if last else nd[0][0]

static func _reverse(c: Dictionary) -> void:
	c["nodes"] = NodeOps.reversed(c["nodes"])
	var ps: Array = c["parts"]
	ps.reverse()
	for p in ps:
		p["rev"] = not p["rev"]

## ¿Se pueden unir? Mismo padre y mismo tipo; y el mismo aspecto, salvo que se pida.
static func compatible(a: Node, b: Node, any_style: bool = false) -> bool:
	if a.get_parent() != b.get_parent() or (a is Line2D) != (b is Line2D):
		return false
	if any_style:
		return true
	if a is Line2D:
		return is_equal_approx((a as Line2D).width, (b as Line2D).width) and (a as Line2D).default_color.is_equal_approx((b as Line2D).default_color) \
			and String(a.get_meta("brush_style", "")) == String(b.get_meta("brush_style", ""))
	for k in LOOK:
		var va: Variant = a.get(k)
		var vb: Variant = b.get(k)
		if va is Color and not (va as Color).is_equal_approx(vb) or not (va is Color) and not is_equal_approx(float(va), float(vb)):
			return false
	return true

## Une las cadenas en las puntas nuevas donde coinciden justo DOS.
static func _join(chains: Array, fresh: Array, opts: Dictionary) -> void:
	var any_style := bool(opts.get("any_style", false))
	for at in fresh:
		var hits: Array = []   # [cadena, ¿por el final?]
		for c in chains:
			if c["closed"]:
				continue
			for last in [false, true]:
				if _end(c, last).distance_to(at) <= SAME_POINT:
					hits.append([c, last])
		if hits.size() != 2:
			continue
		var a: Dictionary = hits[0][0]
		var b: Dictionary = hits[1][0]
		if is_same(a, b):
			if a["nodes"].size() >= 3 and not (a["parts"].size() == 1 and bool(opts.get("keep_open", false))):
				a["nodes"] = NodeOps.close_ends(a["nodes"], "merge")
				a["closed"] = true
				if opts.get("smooth", false):
					_soften(a["nodes"], 0, true)
			continue
		var na: Node = a["parts"][a["parts"].size() - 1 if hits[0][1] else 0]["st"]["node"]
		var nb: Node = b["parts"][b["parts"].size() - 1 if hits[1][1] else 0]["st"]["node"]
		if not compatible(na, nb, any_style):
			continue
		if not hits[0][1]:
			_reverse(a)
		if hits[1][1]:
			_reverse(b)
		var k: int = a["nodes"].size() - 1
		a["nodes"] = NodeOps.combine(a["nodes"], "end", b["nodes"], "start", "merge")
		a["parts"].append_array(b["parts"])
		a["poly"] = a["poly"] or b["poly"]
		a.erase("untouched")
		chains.erase(b)
		if opts.get("smooth", false):
			_soften(a["nodes"], k, false)

## Unión suave: los dos tiradores del nodo en línea (si el giro no es una esquina).
static func _soften(nodes: Array, i: int, closed: bool) -> void:
	var n := nodes.size()
	if not closed and (i == 0 or i == n - 1):
		return
	var a: Array = nodes[(i - 1 + n) % n]
	var m: Array = nodes[i]
	var b: Array = nodes[(i + 1) % n]
	var hin: Vector2 = m[1] if m[1] != Vector2.ZERO else (a[0] - m[0]) / 3.0
	var hout: Vector2 = m[2] if m[2] != Vector2.ZERO else (b[0] - m[0]) / 3.0
	if absf((-hin).angle_to(hout)) > deg_to_rad(75.0):
		return
	var dir := (hout.normalized() - hin.normalized()).normalized()
	m[1] = -dir * hin.length()
	m[2] = dir * hout.length()
	# el otro extremo de una recta también necesita tirador (si no, no es curva)
	if a[2] == Vector2.ZERO:
		a[2] = (m[0] - a[0]) / 3.0
	if b[1] == Vector2.ZERO:
		b[1] = (m[0] - b[0]) / 3.0

## Objeto que da sitio y estilo a la cadena: el del trozo más largo (sin contar
## el recién dibujado si hay otro).
static func _home(c: Dictionary, opts: Dictionary) -> Node2D:
	var best: Node2D = null
	var bl := -1.0
	for p in c["parts"]:
		var node: Node2D = p["st"]["node"]
		if is_same(node, opts.get("newcomer")) and c["parts"].size() > 1:
			continue
		var l := X.length(p["st"], p["s0"], p["s1"])
		if l > bl:
			bl = l
			best = node
	return best

static func _build(c: Dictionary, opts: Dictionary) -> Node2D:
	var home := _home(c, opts)
	for p in c["parts"]:   # el sentido, el que ya tenía (flechas, texto en trazado)
		if is_same(p["st"]["node"], home):
			if p["rev"]:
				_reverse(c)
			break
	var out: Node2D
	if c["poly"]:
		var pts := PackedVector2Array()
		for nd in c["nodes"]:
			pts.append(nd[0])
		if c["closed"] and home is Line2D:
			pts.append(pts[0])
		out = PathCut.make_piece(home, pts, c["closed"])
	else:
		out = PathCut.make_piece(home, X.curve_of(c["nodes"], home.global_transform.affine_inverse()), c["closed"])
	if c["closed"] and out is VectorPath:
		_fill_from(out, c)
	var prof := _profile(c["parts"])
	if out is Line2D:
		if prof.size() >= 2:
			(out as Line2D).width_curve = Profile.to_curve(prof)
			out.set_meta("stroke_profile", prof)
	else:
		var vp := out as VectorPath
		vp.stroke_profile = prof
		var a: Dictionary = c["parts"][0]
		var b: Dictionary = c["parts"][c["parts"].size() - 1]
		if not c["closed"]:   # las flechas, solo en las puntas de verdad
			vp.stroke_pointer_start = _pointer(a, true)
			vp.stroke_pointer_end = _pointer(b, false)
			if "stroke_pointer_scale" in home:
				vp.stroke_pointer_scale = home.get("stroke_pointer_scale")
	return out

## Al cerrarse, el relleno solo aparece si alguno de los trozos ya lo tenía.
static func _fill_from(out: VectorPath, c: Dictionary) -> void:
	out.fill_color = Color(0, 0, 0, 0)
	for p in c["parts"]:
		if p["st"]["closed"] and "fill_color" in p["st"]["node"]:
			var f: Color = p["st"]["node"].get("fill_color")
			if f.a > 0.0:
				out.fill_color = f
				return

static func _pointer(part: Dictionary, first: bool) -> int:
	var node: Node = part["st"]["node"]
	if not "stroke_pointer_start" in node:
		return 0
	var at_start: bool = first != part["rev"]
	if at_start:
		return int(node.get("stroke_pointer_start")) if part["s0"] <= 0.0 else 0
	return int(node.get("stroke_pointer_end")) if part["s1"] >= part["st"]["n"] else 0

## Perfil de grosor de la cadena, con el de cada trozo en su sitio.
static func _profile(parts: Array) -> PackedVector2Array:
	var src: Array = []
	var any := false
	var lens := PackedFloat32Array()
	var total := 0.0
	for p in parts:
		var node: Node = p["st"]["node"]
		var pr := PackedVector2Array()
		if node is Line2D:
			if node.has_meta("stroke_profile"):
				pr = Profile.normalize(node.get_meta("stroke_profile"))
		elif "stroke_profile" in node:
			pr = node.get("stroke_profile")
		any = any or pr.size() >= 2
		src.append(pr)
		lens.append(X.length(p["st"], p["s0"], p["s1"]))
		total += lens[lens.size() - 1]
	if not any or total <= 0.0:
		return PackedVector2Array()
	var out := PackedVector2Array()
	var acc := 0.0
	const N := 12
	for i in parts.size():
		var p: Dictionary = parts[i]
		var whole := X.length(p["st"])
		var l0 := X.length(p["st"], 0.0, p["s0"]) / whole
		for k in N + 1:
			var f := float(k) / N
			var t := l0 + (1.0 - f if p["rev"] else f) * lens[i] / whole
			var x := (acc + f * lens[i]) / total + (0.001 if k == 0 and i > 0 else 0.0)
			out.append(Vector2(x, Profile.sample(src[i], fposmod(t, 1.0) if t > 1.0 else t) if src[i].size() >= 2 else 1.0))
		acc += lens[i]
	return Profile.normalize(out)

## Los contornos que no se han tocado de un objeto con varios (un anillo, una
## trama) siguen siendo un solo objeto. null si no queda ninguno.
static func _untouched_rings(node: Node2D, touched: Array) -> Node2D:
	if not (node is VectorPath) or (node as VectorPath).subpaths.is_empty():
		return null
	var vp := node as VectorPath
	var left: Array[Curve2D] = []
	var i := 0
	for c in [vp.curve] + vp.subpaths:
		if c == null or c.point_count < 2:
			continue
		if not i in touched:
			left.append(c)
		i += 1
	if left.is_empty():
		return null
	var copy := vp.duplicate() as VectorPath
	copy.curve = left[0].duplicate()
	var subs: Array[Curve2D] = []
	for k in range(1, left.size()):
		subs.append(left[k].duplicate())
	copy.subpaths = subs
	return copy
