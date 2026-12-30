# =============================================================================
# RUTA: res://script_gdscript/shapes/fill/region_map.gd
# MAPA DE ZONAS del Relleno inteligente: a partir de los trazos (hebras de
# path_crossings.gd) construye un GRAFO PLANO y saca sus caras, o sea cada zona
# cerrada por líneas, cruces y huecos pequeños.
#
#   1. CRUCES: cada hebra se corta donde toca a otra o a sí misma.
#   2. HUECOS (region_gaps.gd): las puntas casi unidas se unen con una arista
#      virtual, que también corta y se deja cortar.
#   3. ARISTAS entre cortes. Las repetidas (dos líneas una encima de otra) se
#      juntan; las que no cierran nada (puntas sueltas, puentes) se quitan.
#   4. SEMIARISTAS ordenadas por ángulo en cada vértice: al recorrerlas salen
#      las caras. Una cara guarda también sus HUECOS (islas dentro).
# El contorno de una zona se rehace con los trozos exactos de las curvas
# originales: mismos arcos, pocos nodos. Aquí no se toca el documento.
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Gaps = preload("res://script_gdscript/shapes/fill/region_gaps.gd")

const EPS := 0.1             # dos cortes a menos de esto son el mismo vértice
const SAME_LINE := 0.15      # dos aristas iguales a menos de esto son una
const HITS_MAX := 512        # parejas recordadas por línea
const THIN := 0.35           # ancho medio mínimo: por debajo es una rendija, no una zona

## opts: mode ("exact", "small", "medium", "large", "custom", "auto"), gap (px,
## con "custom") y tol (la que ya se calculó: para rehacer una sola zona).
## {"strands", "edges", "faces", "links", "tol"}
##  · edge: {st, s0, s1, a, b, pts, also} (st −1: unión virtual)
##  · face: {loops: [[[arista, sentido]…]…], outer, holes, box, area, hidden}
static func build(strands_in: Array, opts: Dictionary = {}) -> Dictionary:
	var strands := strands_in.duplicate()
	var mode := String(opts.get("mode", "auto"))
	var tol := float(opts["tol"]) if opts.has("tol") else Gaps.tolerance(mode, float(opts.get("gap", 0.0)), strands)
	var cuts: Array = []
	for st in strands:
		cuts.append(PackedFloat64Array())
	_cross_all(strands, cuts, 0)
	for c in cuts:
		c.sort()
	var links := Gaps.find(strands, cuts, tol, mode == "auto")
	var real := strands.size()
	var glue: Array = []   # [hebra, s, hebra, s]: el mismo vértice aunque no coincidan
	for l in links:
		cuts[l["a"]].append(l["s"])
		cuts[l["b"]].append(l["u"])
		if (l["p"] as Vector2).distance_to(l["q"]) <= EPS:
			glue.append([l["a"], l["s"], l["b"], l["u"]])
			continue
		var v := X.strand([[l["p"], Vector2.ZERO, Vector2.ZERO], [l["q"], Vector2.ZERO, Vector2.ZERO]], false)
		strands.append(v)
		cuts.append(PackedFloat64Array([0.0, 1.0]))
	if strands.size() > real:
		_cross_all(strands, cuts, real)
	var map := {"strands": strands, "real": real, "edges": [], "faces": [], "links": links, "tol": tol}
	_edges(map, cuts, glue)
	_faces(map)
	return map

# ── 1. cruces ────────────────────────────────────────────────────────────────
## Cruces de cada hebra con las demás (solo las que van desde `from`, si se da).
static func _cross_all(strands: Array, cuts: Array, from: int) -> void:
	var order := range(strands.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return (strands[a]["box"] as Rect2).position.x < (strands[b]["box"] as Rect2).position.x)
	for ii in order.size():
		var i: int = order[ii]
		var a: Dictionary = strands[i]
		var ba: Rect2 = (a["box"] as Rect2).grow(EPS)
		if i >= from and (int(a["n"]) > 1 or not X.is_line(a, 0)):
			var own := _hits(a, a)
			for k in range(0, own.size(), 2):
				cuts[i].append(own[k])
		for jj in range(ii + 1, order.size()):
			var j: int = order[jj]
			var bb: Rect2 = strands[j]["box"]
			if bb.position.x > ba.end.x:
				break
			if (i < from and j < from) or not ba.intersects(bb.grow(EPS)):
				continue
			var two := _hits(a, strands[j])
			for k in range(0, two.size(), 2):
				cuts[i].append(two[k])
				cuts[j].append(two[k + 1])

## Cruces de dos hebras: [sitio en a, sitio en b, …]. Las de la página llevan
## "uid" (cambia si cambia la línea) y recuerdan sus cruces: al mover una sola
## línea no se vuelven a calcular los de todas las demás.
static func _hits(a: Dictionary, b: Dictionary) -> PackedFloat64Array:
	var ia: int = a.get("uid", 0)
	var ib: int = b.get("uid", 0)
	if ia == 0 or ib == 0:
		return _find(a, b)
	if ia > ib:
		var back := _hits(b, a)
		for k in range(0, back.size(), 2):
			var s := back[k]
			back[k] = back[k + 1]
			back[k + 1] = s
		return back
	var known: Dictionary = a["hits"]
	if not known.has(ib):
		if known.size() > HITS_MAX:   # quedan los de líneas que ya cambiaron
			known.clear()
		known[ib] = _find(a, b)
	return known[ib].duplicate()

static func _find(a: Dictionary, b: Dictionary) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for h in X.find(a, b, false):
		out.append(h["s"])
		out.append(h["u"])
	return out

## Calcula cruces por adelantado hasta la hora `until` (µs). Verdadero si ya
## están todos.
static func warm(strands: Array, until: int) -> bool:
	var order := strands.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["box"] as Rect2).position.x < (b["box"] as Rect2).position.x)
	for i in order.size():
		var a: Dictionary = order[i]
		var ba: Rect2 = (a["box"] as Rect2).grow(EPS)
		for j in range(i, order.size()):
			var b: Dictionary = order[j]
			if (b["box"] as Rect2).position.x > ba.end.x:
				break
			var lo: Dictionary = a if int(a.get("uid", 0)) <= int(b.get("uid", 0)) else b
			if (lo.get("hits", {}) as Dictionary).has(b["uid"] if is_same(lo, a) else a["uid"]) or not ba.intersects((b["box"] as Rect2).grow(EPS)):
				continue
			_hits(a, b)
			if Time.get_ticks_usec() > until:
				return false
	return true

# ── 2 y 3. aristas ───────────────────────────────────────────────────────────
static func _edges(map: Dictionary, cuts: Array, glue: Array) -> void:
	var strands: Array = map["strands"]
	var verts := {"cells": {}, "at": PackedVector2Array()}
	for g in glue:   # el vértice de la punta vale también para el cuerpo
		var v := _vertex(verts, X.at(strands[g[0]], g[1]))
		_put(verts, X.at(strands[g[2]], g[3]), v)
	var edges: Array = []
	var twins := {}
	for i in strands.size():
		var st: Dictionary = strands[i]
		var cs: PackedFloat64Array = cuts[i]
		var n: float = st["n"]
		if st["closed"]:
			for k in cs.size():
				if cs[k] >= n:
					cs[k] -= n
			if cs.is_empty():
				cs.append(0.0)
		cs.sort()
		var list: Array = []   # [s, vértice], sin repetir
		for s in cs:
			var v := _vertex(verts, X.at(st, s))
			if list.is_empty() or list[list.size() - 1][1] != v or _long(st, list[list.size() - 1][0], s):
				list.append([s, v])
		if st["closed"] and list.size() > 1 and list[0][1] == list[list.size() - 1][1] \
				and not _long(st, list[list.size() - 1][0], list[0][0] + n):
			list.pop_back()
		var m := list.size()
		for k in (m if st["closed"] else m - 1):
			var a: Array = list[k]
			var b: Array = list[(k + 1) % m]
			var s1: float = b[0] if k + 1 < m else b[0] + n
			var pts := _slice(st, a[0], s1)
			if pts.size() < 2:
				continue
			var e := {"st": i, "s0": a[0], "s1": s1, "a": a[1], "b": b[1], "pts": pts, "also": []}
			var key := Vector2i(mini(a[1], b[1]), maxi(a[1], b[1]))
			var twin := false
			for o in twins.get(key, []):
				var way := _same_line(edges[o]["pts"], pts, a[1] == b[1] or edges[o]["a"] == a[1])
				if way != 0:   # la misma línea dos veces: se recuerda de quién es
					if i < map["real"]:
						edges[o]["also"].append([i, a[0], s1, way])
						if edges[o]["st"] >= map["real"]:   # mejor la de verdad que la virtual
							edges[o].merge({"st": i, "s0": a[0], "s1": s1, "a": a[1], "b": b[1], "pts": pts}, true)
							edges[o]["also"] = []
					twin = true
					break
			if twin:
				continue
			if not twins.has(key):
				twins[key] = []
			twins[key].append(edges.size())
			edges.append(e)
	map["edges"] = edges
	map["count"] = verts["at"].size()

static func _long(st: Dictionary, s0: float, s1: float) -> bool:
	return X.length(st, s0, s1) > EPS * 4.0

static func _vertex(verts: Dictionary, p: Vector2) -> int:
	var c := Vector2i((p / (EPS * 2.0)).floor())
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for v in verts["cells"].get(c + Vector2i(dx, dy), []):
				if (v[0] as Vector2).distance_to(p) <= EPS:
					return v[1]
	var id: int = verts["at"].size()
	verts["at"].append(p)
	_put(verts, p, id)
	return id

static func _put(verts: Dictionary, p: Vector2, id: int) -> void:
	var c := Vector2i((p / (EPS * 2.0)).floor())
	if not verts["cells"].has(c):
		verts["cells"][c] = []
	verts["cells"][c].append([p, id])

## Puntos de la hebra entre dos sitios (en un cerrado, s1 puede pasar del final).
static func _slice(st: Dictionary, s0: float, s1: float) -> PackedVector2Array:
	var pts: PackedVector2Array = st["pts"]
	var pos: PackedFloat64Array = st["pos"]
	var n: float = st["n"]
	var out := PackedVector2Array([X.at(st, s0)])
	for part in ([[s0, minf(s1, n), 0.0], [0.0, s1 - n, n]] if s1 > n else [[s0, s1, 0.0]]):
		var i := pos.bsearch(part[0], part[2] > 0.0)   # al dar la vuelta, también el primer punto
		while i < pts.size() and pos[i] < part[1] - 1e-7:
			if pos[i] > part[0] + 1e-7 or (part[2] > 0.0 and i == 0):
				out.append(pts[i])
			i += 1
	out.append(X.at(st, s1) if st["closed"] or s1 < n else pts[pts.size() - 1])
	return out

## 1 / −1 si las dos aristas van por el mismo sitio (y en qué sentido); 0 si no.
static func _same_line(a: PackedVector2Array, b: PackedVector2Array, forward: bool) -> int:
	var ways := [1, -1] if forward else [-1]
	if forward and a[0].distance_to(a[a.size() - 1]) > EPS * 2.0:
		ways = [1]
	for w in ways:
		var ok := true
		for f in [0.25, 0.5, 0.75]:
			if _along(a, f).distance_to(_along(b, f if w > 0 else 1.0 - f)) > SAME_LINE:
				ok = false
				break
		if ok:
			return w
	return 0

static func _length(p: PackedVector2Array) -> float:
	var l := 0.0
	for i in p.size() - 1:
		l += p[i].distance_to(p[i + 1])
	return l

static func _along(p: PackedVector2Array, f: float) -> Vector2:
	return _walk(p, _length(p) * f, false)

## Punto a `dist` del principio (o del final) de la polilínea.
static func _walk(p: PackedVector2Array, dist: float, from_end: bool) -> Vector2:
	var m := p.size()
	for k in m - 1:
		var a := p[m - 1 - k] if from_end else p[k]
		var b := p[m - 2 - k] if from_end else p[k + 1]
		var d := a.distance_to(b)
		if d >= dist:
			return a.lerp(b, dist / d) if d > 0.0 else a
		dist -= d
	return p[0] if from_end else p[m - 1]

# ── 4. caras ─────────────────────────────────────────────────────────────────
## Semiarista h: arista h/2, hacia delante si es par y hacia atrás si es impar.
static func _faces(map: Dictionary) -> void:
	var edges: Array = map["edges"]
	var ne := edges.size()
	var live := PackedByteArray()
	live.resize(ne)
	live.fill(1)
	var lens := PackedFloat32Array()
	var sums := PackedFloat64Array()   # área con signo que aporta cada arista
	for e in edges:
		var p: PackedVector2Array = e["pts"]
		lens.append(_length(p))
		var o: Vector2 = p[0]
		var s := 0.0
		for i in p.size() - 1:
			s += (p[i] - o).cross(p[i + 1] - o)
		sums.append(s + o.cross(p[p.size() - 1]) - o.cross(o))
	var loops: Array = []
	var owner := PackedInt32Array()
	while true:
		_prune(edges, live, map["count"])
		var next := _order(edges, live, lens, map["count"])
		loops = []
		owner.resize(ne * 2)
		owner.fill(-1)
		for h0 in ne * 2:
			if live[h0 >> 1] == 0 or owner[h0] >= 0:
				continue
			var ring := PackedInt32Array()
			var h: int = h0
			while owner[h] < 0:
				owner[h] = loops.size()
				ring.append(h)
				h = next[h]
			loops.append(ring)
		# una línea con la misma cara a los dos lados no separa nada
		var again := false
		for i in ne:
			if live[i] == 1 and owner[i * 2] == owner[i * 2 + 1]:
				live[i] = 0
				again = true
		if not again:
			break
	var inner: Array = []
	var outer: Array = []
	for r in loops:
		var a := 0.0
		for h in r:
			a += sums[h >> 1] if h % 2 == 0 else -sums[h >> 1]
		var pts := _ring_points(edges, r)
		if pts.size() < 3:
			continue
		var it := {"ring": r, "pts": pts, "area": absf(a) * 0.5, "box": _box(pts), "len": 0.0}
		for h in r:
			it["len"] += lens[h >> 1]
		(inner if a > 0.0 else outer).append(it)
	inner.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["area"] < y["area"])
	var faces: Array = []
	for it in inner:
		faces.append({"rings": [it["ring"]], "outer": it["pts"], "holes": [], "box": it["box"], "area": it["area"], "len": it["len"]})
	# islas: el borde de fuera de cada grupo es un hueco de la cara que lo contiene
	for it in outer:
		var q: Vector2 = it["pts"][0]
		var mine := {}
		for h in it["ring"]:
			mine[owner[h ^ 1]] = true
		for i in faces.size():
			var f: Dictionary = faces[i]
			if f["area"] <= it["area"] or mine.has(owner[f["rings"][0][0]]) or not (f["box"] as Rect2).encloses(it["box"]):
				continue
			if Geometry2D.is_point_in_polygon(q, f["outer"]):
				f["rings"].append(it["ring"])
				f["holes"].append(it["pts"])
				f["len"] += it["len"]
				break
	for f in faces:
		for hole in f["holes"]:
			f["area"] -= _area(hole)
	var half := func(h: int) -> float:
		return float(map["strands"][edges[h >> 1]["st"]].get("half", 0.0))
	for f in faces:   # tapada entera por el grosor de sus líneas: ahí no se ve nada
		var cover := 0.0
		for r in f["rings"]:
			for h in r:
				cover += half.call(h) * lens[h >> 1]
		f["hidden"] = f["area"] < THIN * f["len"] * 0.5 or f["area"] < cover * 0.9
	map["faces"] = faces

## Quita, una tras otra, las aristas con una punta suelta.
static func _prune(edges: Array, live: PackedByteArray, count: int) -> void:
	var deg := PackedInt32Array()
	deg.resize(count)
	var by: Array = []
	by.resize(count)
	for i in edges.size():
		if live[i] == 0:
			continue
		for v in [edges[i]["a"], edges[i]["b"]]:
			deg[v] += 1
			if by[v] == null:
				by[v] = PackedInt32Array()
			by[v].append(i)
	var todo: Array = []
	for v in count:
		if deg[v] == 1:
			todo.append(v)
	while not todo.is_empty():
		var v: int = todo.pop_back()
		if deg[v] != 1:
			continue
		for i in by[v]:
			if live[i] == 1:
				live[i] = 0
				var w: int = edges[i]["b"] if edges[i]["a"] == v else edges[i]["a"]
				deg[v] -= 1
				deg[w] -= 1
				if deg[w] == 1:
					todo.append(w)
				break

## Para cada semiarista, la que sigue rodeando su cara (la deja a la izquierda).
static func _order(edges: Array, live: PackedByteArray, lens: PackedFloat32Array, count: int) -> PackedInt32Array:
	var out_at: Array = []
	out_at.resize(count)
	for i in edges.size():
		if live[i] == 0:
			continue
		for h in [i * 2, i * 2 + 1]:
			var v: int = edges[i]["a"] if h % 2 == 0 else edges[i]["b"]
			if out_at[v] == null:
				out_at[v] = []
			out_at[v].append([h, 0.0])
	var next := PackedInt32Array()
	next.resize(edges.size() * 2)
	for v in count:
		var list: Array = out_at[v] if out_at[v] != null else []
		if list.is_empty():
			continue
		# dirección medida un poco más allá del vértice: distingue líneas tangentes
		var r := INF
		for it in list:
			r = minf(r, lens[it[0] >> 1] * 0.3)
		r = minf(r, 6.0)
		for it in list:
			var p: PackedVector2Array = edges[it[0] >> 1]["pts"]
			var back: bool = it[0] % 2 == 1
			it[1] = (_walk(p, r, back) - (p[p.size() - 1] if back else p[0])).angle()
		list.sort_custom(func(x: Array, y: Array) -> bool: return x[1] < y[1])
		for k in list.size():
			# al llegar a v por la gemela de `h`, se sale por la anterior en ángulo
			next[int(list[k][0]) ^ 1] = list[k - 1][0]
	return next

static func _ring_points(edges: Array, ring: PackedInt32Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for h in ring:
		var p: PackedVector2Array = edges[h >> 1]["pts"]
		if h % 2 == 1:
			p = p.duplicate()
			p.reverse()
		out.append_array(p.slice(0, p.size() - 1))
	return out

static func _box(p: PackedVector2Array) -> Rect2:
	var lo := p[0]
	var hi := p[0]
	for q in p:
		lo = lo.min(q)
		hi = hi.max(q)
	return Rect2(lo, hi - lo)

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += (p[i] - p[0]).cross(p[(i + 1) % p.size()] - p[0])
	return absf(a) * 0.5

# ── consultas ────────────────────────────────────────────────────────────────
## La zona que hay en `p` (o una visible a menos de `near`, si `p` cae justo en
## una rendija tapada por las líneas); −1 si está fuera de todas.
static func face_at(map: Dictionary, p: Vector2, near: float = 0.0) -> int:
	var hit := _face_of(map, p)
	if hit < 0 or not map["faces"][hit]["hidden"]:
		return hit
	for r in [near * 0.5, near]:
		if r > 0.0:
			for k in 8:
				var o := _face_of(map, p + Vector2.from_angle(TAU * k / 8.0) * r)
				if o >= 0 and not map["faces"][o]["hidden"]:
					return o
	return -1

static func _face_of(map: Dictionary, p: Vector2) -> int:
	var faces: Array = map["faces"]
	for i in faces.size():
		if has_point(faces[i], p):
			return i
	return -1

static func has_point(f: Dictionary, p: Vector2) -> bool:
	if not (f["box"] as Rect2).has_point(p) or not Geometry2D.is_point_in_polygon(p, f["outer"]):
		return false
	for h in f["holes"]:
		if Geometry2D.is_point_in_polygon(p, h):
			return false
	return true

## Las zonas que se ven (sin rendijas), de menor a mayor.
static func visible_faces(map: Dictionary) -> Array:
	return range(map["faces"].size()).filter(func(i: int) -> bool: return not map["faces"][i]["hidden"])

## De qué líneas sale una zona: [[nodo, contorno, s0, s1, sentido, tramos]…].
## Sirve para volver a encontrarla cuando esas líneas cambian.
static func borders(map: Dictionary, i: int) -> Array:
	var out: Array = []
	for r in map["faces"][i]["rings"]:
		for h in r:
			var e: Dictionary = map["edges"][h >> 1]
			var way := 1 if h % 2 == 0 else -1
			for it in [[e["st"], e["s0"], e["s1"], 1]] + e["also"]:
				if it[0] < map["real"]:
					var st: Dictionary = map["strands"][it[0]]
					out.append([st.get("node"), st.get("ring", 0), it[1], it[2], way * int(it[3]), int(st["n"])])
	return out

## La zona que mejor coincide con unos bordes guardados y con la caja que tenía
## (`box`): con la línea movida mandan los bordes; si solo cambiaron sus nodos,
## la caja. −1 si ninguna.
static func face_like(map: Dictionary, marks: Array, box: Rect2 = Rect2()) -> int:
	var votes := _votes(map, marks)
	var best := -1
	var top := 0.15
	for i in map["faces"].size():
		var score: float = votes.get(i, 0.0)
		if box.has_area():
			var b: Rect2 = map["faces"][i]["box"]
			var both := b.intersection(box).get_area()
			score += both / maxf(b.get_area() + box.get_area() - both, 1e-6)
		if score > top:
			top = score
			best = i
	return best

## Qué parte de los bordes guardados toca a cada cara.
static func _votes(map: Dictionary, marks: Array) -> Dictionary:
	var owner := {}   # [hebra, sentido] → [[s0, s1, cara, largo]…]
	for i in map["faces"].size():
		for r in map["faces"][i]["rings"]:
			for h in r:
				var e: Dictionary = map["edges"][h >> 1]
				var way := 1 if h % 2 == 0 else -1
				for it in [[e["st"], e["s0"], e["s1"], 1]] + e["also"]:
					var key := [it[0], way * int(it[3])]
					if not owner.has(key):
						owner[key] = []
					owner[key].append([it[1], it[2], i])
	var ids := {}
	for i in map["real"]:
		ids[[map["strands"][i].get("node"), map["strands"][i].get("ring", 0)]] = i
	var votes := {}
	for m in marks:
		var i: int = ids.get([m[0], m[1]], -1)
		if i < 0:
			continue
		var n: float = map["strands"][i]["n"]
		if m.size() > 5 and int(m[5]) != int(n):
			continue   # con otros nodos, los sitios guardados ya no valen
		for o in owner.get([i, m[4]], []):
			# parte del borde guardado que sigue siendo de esta cara
			var shared := 0.0
			for turn in ([0.0, n, -n] if map["strands"][i]["closed"] else [0.0]):
				shared += maxf(minf(m[3], o[1] + turn) - maxf(m[2], o[0] + turn), 0.0)
			if shared > 0.0:
				votes[o[2]] = votes.get(o[2], 0.0) + shared / maxf(m[3] - m[2], 1e-6) / marks.size()
	return votes

## Un punto de dentro, lejos de los bordes: el centro del hueco más ancho.
static func inner_point(f: Dictionary) -> Vector2:
	var b: Rect2 = f["box"]
	var best := b.get_center()
	var wide := -1.0
	for k in [0.5, 0.37, 0.63, 0.21, 0.79, 0.07, 0.93]:
		var y: float = b.position.y + b.size.y * k
		var xs := PackedFloat32Array()
		for ring in [f["outer"]] + f["holes"]:
			var p: PackedVector2Array = ring
			for i in p.size():
				var q := p[(i + 1) % p.size()]
				if (p[i].y > y) != (q.y > y):
					xs.append(lerpf(p[i].x, q.x, (y - p[i].y) / (q.y - p[i].y)))
		xs.sort()
		for i in range(0, xs.size() - 1, 2):
			var w := minf(xs[i + 1] - xs[i], b.size.y)
			if w > wide * 1.15:
				wide = w
				best = Vector2((xs[i] + xs[i + 1]) * 0.5, y)
	return best

# ── contorno exacto ──────────────────────────────────────────────────────────
## Curvas de la zona: la primera es el contorno; las demás, sus huecos.
static func curves(map: Dictionary, i: int) -> Array:
	var out: Array = []
	for r in map["faces"][i]["rings"]:
		var c := _ring_curve(map, r)
		if c.point_count >= 2:
			out.append(c)
	return out

static func _ring_curve(map: Dictionary, ring: PackedInt32Array) -> Curve2D:
	# trozos seguidos de la misma línea, juntos (un cruce no deja nodo de más)
	var runs: Array = []   # [hebra, s0, s1, sentido]
	for h in ring:
		var e: Dictionary = map["edges"][h >> 1]
		_push(runs, [e["st"], e["s0"], e["s1"], 1 if h % 2 == 0 else -1], map)
	if runs.size() > 1 and _joins(runs[runs.size() - 1], runs[0], map):
		var last: Array = runs.pop_back()
		var first: Array = runs.pop_front()
		_push(runs, last, map)
		_push(runs, first, map)
	var nodes: Array = []
	for r in runs:
		var st: Dictionary = map["strands"][r[0]]
		if st["closed"] and runs.size() == 1:   # la línea entera: con sus nodos, sin otro donde la cortaba una suelta
			r[1] = 0.0
			r[2] = float(st["n"])
		var pc := X.piece(st, r[1], r[2])
		if r[3] < 0:
			pc.reverse()
			for nd in pc:
				var t: Vector2 = nd[1]
				nd[1] = nd[2]
				nd[2] = t
		if nodes.is_empty():
			nodes.append_array(pc)
		elif not pc.is_empty():
			nodes[nodes.size() - 1][2] = pc[0][2]
			nodes.append_array(pc.slice(1))
	if nodes.size() > 1 and (nodes[0][0] as Vector2).distance_to(nodes[nodes.size() - 1][0]) < EPS * 3.0:
		var last: Array = nodes.pop_back()
		nodes[0][1] = last[1]
	return X.curve_of(nodes)

static func _joins(a: Array, b: Array, map: Dictionary) -> bool:
	if a[0] != b[0] or a[3] != b[3]:
		return false
	var n: float = map["strands"][a[0]]["n"]
	var end: float = a[2] if a[3] > 0 else a[1]
	var start: float = b[1] if a[3] > 0 else b[2]
	var d := absf(end - start)
	return d < 1e-6 or (map["strands"][a[0]]["closed"] and absf(d - n) < 1e-6)

static func _push(runs: Array, r: Array, map: Dictionary) -> void:
	if runs.is_empty() or not _joins(runs[runs.size() - 1], r, map):
		runs.append(r)
		return
	var last: Array = runs[runs.size() - 1]
	var size: float = (last[2] - last[1]) + (r[2] - r[1])
	if last[3] > 0:
		last[2] = last[1] + size
	else:
		last[1] = r[1]
		last[2] = r[1] + size
