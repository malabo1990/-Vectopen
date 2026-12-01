# =============================================================================
# RUTA: res://script_gdscript/tools/node_ops.gd
# OPERACIONES DE NODOS (puras, sobre listas de nodos) para el editor de nodos:
#   · borrar nodos CONSERVANDO LA FORMA (los vecinos reajustan sus tiradores
#     para seguir la curva original, como Inkscape / Illustrator);
#   · unir dos extremos en un nodo (fusionar) o con un tramo RECTO nuevo;
#   · combinar dos trazados abiertos por sus extremos;
#   · juntar dos nodos vecinos en uno;
#   · dividir un trazado por varios nodos.
# Un nodo es [posición, tirador_entrada, tirador_salida] (tiradores relativos,
# como Curve2D).
# =============================================================================
extends RefCounted

const CF = preload("res://script_gdscript/shapes/curve_fit.gd")
const SAMPLES_PER_SEG := 24

static func nodes_of(c: Curve2D) -> Array:
	var out: Array = []
	for i in c.point_count:
		out.append([c.get_point_position(i), c.get_point_in(i), c.get_point_out(i)])
	return out

static func curve_of(nodes: Array) -> Curve2D:
	var c := Curve2D.new()
	for nd in nodes:
		c.add_point(nd[0], nd[1], nd[2])
	return c

static func _bez(a: Array, b: Array, t: float) -> Vector2:
	var p0: Vector2 = a[0]
	var p1: Vector2 = a[0] + a[2]
	var p2: Vector2 = b[0] + b[1]
	var p3: Vector2 = b[0]
	var mt := 1.0 - t
	return p0 * (mt * mt * mt) + p1 * (3.0 * mt * mt * t) + p2 * (3.0 * mt * t * t) + p3 * (t * t * t)

## Reverso de un trazado abierto (los tiradores cambian de lado).
static func reversed(nodes: Array) -> Array:
	var out: Array = []
	for i in range(nodes.size() - 1, -1, -1):
		var nd: Array = nodes[i]
		out.append([nd[0], nd[2], nd[1]])
	return out

# ── borrar conservando la forma ──────────────────────────────────────────────
## Borra `del_idx`. Cada racha de nodos borrados entre dos nodos que se quedan
## se sustituye por UNA cúbica ajustada a la curva original de ese tramo.
## Devuelve la lista nueva (los extremos de un trazado abierto se quitan sin más).
static func delete_keep_shape(nodes: Array, closed: bool, del_idx: Array) -> Array:
	var n := nodes.size()
	var dels := {}
	for i in del_idx:
		if i >= 0 and i < n:
			dels[i] = true
	if dels.is_empty():
		return nodes.duplicate(true)
	if dels.size() >= n:
		return []
	var nn: Array = nodes.duplicate(true)
	var keep: Array = []
	for i in n:
		if not dels.has(i):
			keep.append(i)
	# cada par de nodos que se quedan (consecutivos entre sí) con borrados en medio
	var pairs: Array = []
	for k in keep.size():
		var a: int = keep[k]
		var b: int
		if k + 1 < keep.size():
			b = keep[k + 1]
		elif closed:
			b = keep[0]
		else:
			break
		var gap := (b - a + n) % n if closed else b - a
		if gap > 1:
			pairs.append([a, b])
	for pr in pairs:
		var a: int = pr[0]
		var b: int = pr[1]
		# muestras de la curva original de a a b (pasando por los borrados)
		var pts := PackedVector2Array()
		var i := a
		while i != b:
			var j := (i + 1) % n
			for s in SAMPLES_PER_SEG:
				pts.append(_bez(nodes[i], nodes[j], float(s) / SAMPLES_PER_SEG))
			i = j
		pts.append(nodes[b][0])
		var t1: Vector2 = nodes[a][2]
		if t1.length_squared() < 1e-10:
			t1 = pts[1] - pts[0]
		var t2: Vector2 = nodes[b][1]
		if t2.length_squared() < 1e-10:
			t2 = pts[pts.size() - 2] - pts[pts.size() - 1]
		var r: Array = CF._fit_single(pts, 0, pts.size() - 1, t1.normalized(), t2.normalized(), 0.0001)
		var bez: Array = r[1]
		nn[a][2] = bez[1] - bez[0]
		nn[b][1] = bez[2] - bez[3]
	var out: Array = []
	for i in keep:
		out.append(nn[i])
	# extremos de un abierto: sin tirador hacia fuera
	if not closed and not out.is_empty():
		out[0][1] = Vector2.ZERO
		out[out.size() - 1][2] = Vector2.ZERO
	return out

# ── unir ─────────────────────────────────────────────────────────────────────
## Cierra un trazado abierto uniendo su primer y último nodo.
## mode "merge": los dos extremos pasan a ser UN nodo (en el punto medio);
## mode "line": se añade un tramo recto entre ellos.
static func close_ends(nodes: Array, mode: String) -> Array:
	var out: Array = nodes.duplicate(true)
	if out.size() < 2:
		return out
	var last: Array = out[out.size() - 1]
	if mode == "merge" and out.size() >= 3:
		var m: Vector2 = (out[0][0] + last[0]) * 0.5
		out[0] = [m, last[1], out[0][2]]
		out.pop_back()
	else:
		out[0][1] = Vector2.ZERO
		last[2] = Vector2.ZERO
	return out

## ABRE un trazado cerrado por el nodo `i`: empieza en `i`, da la vuelta y
## acaba en una copia de `i` (no se pierde ningún tramo).
static func open_at(nodes: Array, i: int) -> Array:
	var n := nodes.size()
	var out: Array = []
	if n == 0:
		return out
	for k in n:
		out.append((nodes[(i + k) % n] as Array).duplicate())
	out.append((nodes[i] as Array).duplicate())
	out[0][1] = Vector2.ZERO
	out[out.size() - 1][2] = Vector2.ZERO
	return out

## Combina dos trazados abiertos: `a` por su extremo `a_end` ("start"/"end")
## con `b` por `b_end`. Mismo espacio de coordenadas.
static func combine(a: Array, a_end: String, b: Array, b_end: String, mode: String) -> Array:
	var aa: Array = a.duplicate(true) if a_end == "end" else reversed(a)
	var bb: Array = b.duplicate(true) if b_end == "start" else reversed(b)
	if aa.is_empty():
		return bb
	if bb.is_empty():
		return aa
	var la: Array = aa[aa.size() - 1]
	var fb: Array = bb[0]
	if mode == "merge":
		var m: Vector2 = (la[0] + fb[0]) * 0.5
		aa[aa.size() - 1] = [m, la[1], fb[2]]
		return aa + bb.slice(1)
	la[2] = Vector2.ZERO
	fb[1] = Vector2.ZERO
	return aa + bb

## Junta dos nodos VECINOS (i y i+1, o último y primero si es cerrado) en uno:
## en el punto medio, con el tirador de entrada del primero y el de salida del
## segundo.
static func merge_neighbors(nodes: Array, closed: bool, i: int, j: int) -> Array:
	var n := nodes.size()
	if n < 3:
		return nodes.duplicate(true)
	var a := mini(i, j)
	var b := maxi(i, j)
	if closed and a == 0 and b == n - 1:
		a = n - 1
		b = 0
	var out: Array = nodes.duplicate(true)
	var na: Array = out[a]
	var nb: Array = out[b]
	var m: Vector2 = (na[0] + nb[0]) * 0.5
	out[a] = [m, na[1], nb[2]]
	out.remove_at(b)
	return out

static func are_neighbors(n: int, closed: bool, i: int, j: int) -> bool:
	if absi(i - j) == 1:
		return true
	return closed and n >= 3 and ((i == 0 and j == n - 1) or (j == 0 and i == n - 1))

# ── dividir ──────────────────────────────────────────────────────────────────
## Trozos de un trazado al romperlo por `at` (índices). Un cerrado se abre
## por el primero y se trocea por el resto. Devuelve listas de nodos abiertas.
static func split(nodes: Array, closed: bool, at: Array) -> Array:
	var n := nodes.size()
	var cuts: Array = []
	for i in at:
		if i >= 0 and i < n and not cuts.has(i):
			cuts.append(i)
	cuts.sort()
	if cuts.is_empty() or n < 2:
		return [nodes.duplicate(true)]
	var seq: Array = []
	var rel: Array = []
	if closed:
		var s0: int = cuts[0]
		for k in n + 1:
			seq.append((nodes[(s0 + k) % n] as Array).duplicate(true))
		for c in cuts:
			rel.append((c - s0 + n) % n)
		rel.append(n)
	else:
		seq = nodes.duplicate(true)
		rel = [0]
		for c in cuts:
			if c > 0 and c < n - 1:
				rel.append(c)
		rel.append(n - 1)
	var pieces: Array = []
	for k in rel.size() - 1:
		var a: int = rel[k]
		var b: int = rel[k + 1]
		if b - a < 1:
			continue
		var pc: Array = []
		for i in range(a, b + 1):
			pc.append((seq[i] as Array).duplicate(true))
		pc[0][1] = Vector2.ZERO
		pc[pc.size() - 1][2] = Vector2.ZERO
		pieces.append(pc)
	return pieces if not pieces.is_empty() else [nodes.duplicate(true)]
