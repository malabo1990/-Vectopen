# =============================================================================
# RUTA: res://script_gdscript/shapes/paths/path_joining.gd
# UNIÓN INTELIGENTE AL DIBUJAR: el trazado recién dibujado se engancha a los
# que cruza (o roza con una punta) y lo que sobra desaparece:
#   · sus puntas que se pasan del cruce;
#   · la punta del otro trazado que se pasa del cruce (una esquina limpia);
#   · si lo cruza dos veces, el trozo de en medio (redibujar una parte);
#   · si se cruza consigo mismo cerca de las puntas, se cierra.
# Un cruce por el medio de los dos se queda como está: son dos trazados.
# Solo decide QUÉ se queda; lo rehace path_trim.gd.
# =============================================================================
extends RefCounted

const X = preload("res://script_gdscript/shapes/paths/path_crossings.gd")
const Trim = preload("res://script_gdscript/shapes/paths/path_trim.gd")

const DEFAULTS := {
	"reach": 8.0,         # hueco máximo que se salva en una punta (documento)
	"extra": 0.4,         # parte del trazado que puede ser sobrante
	"close": true,        # cerrar cuando las puntas se encuentran
	"smooth": false,      # unión suave en vez de en esquina
}

## Qué hacer con `path` (recién dibujado) frente a `nodes`. {} = nada.
## {"touched", "moves", "others"} listos para Trim.rebuild.
static func plan(path: Node2D, nodes: Array, options: Dictionary = {}) -> Dictionary:
	var o := DEFAULTS.merged(options, true)
	var own: Array = Trim.strands_of(path)
	if own.size() != 1 or own[0]["closed"]:
		return {}
	var st: Dictionary = own[0]
	var n: float = st["n"]
	var total := X.length(st)
	var reach: float = minf(o["reach"], total * 0.25)
	if total < 0.01:
		return {}
	var box: Rect2 = (st["box"] as Rect2).grow(reach)
	var pool: Array = []
	for m in nodes:
		if not is_same(m, path) and Trim.PathCut.editable(m) and Trim.rough_box(m).grow(1.0).intersects(box):
			pool.append_array(Trim.strands_of(m))
	# 1. dónde toca a los demás
	var hits: Array = []   # [s, hebra, u, punto]
	for b in pool:
		for h in X.find(st, b):
			if h["kind"] != "touch":
				hits.append([h["s"], b, h["u"], h["p"]])
	hits.sort_custom(func(x, y): return x[0] < y[0])
	var extra: float = total * float(o["extra"])
	var first: Array = []
	var last: Array = []
	if not hits.is_empty():
		var la := X.length(st, 0.0, hits[0][0])
		var lb := X.length(st, hits[hits.size() - 1][0], n)
		var one: bool = hits.size() == 1
		if la <= extra and (not one or la <= lb):
			first = hits[0]
		if lb <= extra and (not one or lb < la):
			last = hits[hits.size() - 1]
	var ends := Trim.ends_of(st)
	if first.is_empty():
		first = _contact(ends[0], pool, reach, 0.0)
	if last.is_empty():
		last = _contact(ends[1], pool, reach, n)
	if first.is_empty() and last.is_empty():
		return _close_alone(path, st, hits, total, reach, o)
	var s0: float = first[0] if not first.is_empty() else 0.0
	var s1: float = last[0] if not last.is_empty() else n
	if X.length(st, s0, s1) < 0.01:
		return {}
	var touched: Array = [[st, [[s0, s1]]]]
	var moves := {path: [first[3] if not first.is_empty() else Vector2.INF, last[3] if not last.is_empty() else Vector2.INF]}
	# 2. qué queda de los otros
	if not first.is_empty() and not last.is_empty() and is_same(first[1], last[1]):
		_both_on(first[1], first[2], last[2], touched)
	else:
		for a in [first, last]:
			if not a.is_empty():
				_one_on(a[1], a[2], touched, float(o["extra"]))
	return {"touched": touched, "moves": moves, "others": pool, "newcomer": path, "any_style": true,
		"smooth": bool(o["smooth"]), "keep_open": not bool(o["close"])}

## Punta que se queda corta o encima: el extremo libre de otro trazado si lo hay
## a mano; si no, su borde.
static func _contact(e: Vector2, pool: Array, reach: float, s: float) -> Array:
	var best: Array = []
	var bd := reach
	for b in pool:
		if b["closed"]:
			continue
		var en := Trim.ends_of(b)
		for k in 2:
			if (en[k] as Vector2).distance_to(e) <= bd:
				bd = (en[k] as Vector2).distance_to(e)
				best = [s, b, 0.0 if k == 0 else float(b["n"]), en[k]]
	if not best.is_empty():
		return best
	for b in pool:
		if not (b["box"] as Rect2).grow(reach).has_point(e):
			continue
		var c := X.closest(b, e)
		if c["d"] <= bd:
			bd = c["d"]
			best = [s, b, c["s"], c["p"]]
	return best

## Las dos puntas en el mismo trazado: se sustituye el trozo de en medio, o se
## cierra si lo que asoma por fuera es poco.
static func _both_on(b: Dictionary, u0: float, u1: float, touched: Array) -> void:
	var lo := minf(u0, u1)
	var hi := maxf(u0, u1)
	var n: float = b["n"]
	if b["closed"]:
		if X.length(b, lo, hi) >= X.length(b, hi, lo + n):
			touched.append([b, [[lo, hi]]])
		else:
			touched.append([b, [[hi, lo + n]]])
		return
	var mid := X.length(b, lo, hi)
	var out := X.length(b, 0.0, lo) + X.length(b, hi, n)
	if out < mid * 0.5:
		touched.append([b, [[lo, hi]]])
		return
	var keep: Array = []
	if X.length(b, 0.0, lo) > Trim.SAME_POINT:
		keep.append([0.0, lo])
	if X.length(b, hi, n) > Trim.SAME_POINT:
		keep.append([hi, n])
	touched.append([b, keep])

## Una punta en un trazado: si por ahí asoma un trozo corto, se quita (esquina);
## si cae por el medio, se queda entero (una T).
static func _one_on(b: Dictionary, u: float, touched: Array, extra: float) -> void:
	if b["closed"]:
		return
	var n: float = b["n"]
	var la := X.length(b, 0.0, u)
	var lb := X.length(b, u, n)
	if minf(la, lb) <= Trim.SAME_POINT:
		return   # ya acaba ahí: solo unir
	if la <= lb and la <= (la + lb) * extra:
		touched.append([b, [[u, n]]])
	elif lb < la and lb <= (la + lb) * extra:
		touched.append([b, [[0.0, u]]])

## Un trazado que se cruza a sí mismo cerca de las puntas (o casi se toca): cerrado.
static func _close_alone(path: Node2D, st: Dictionary, hits: Array, total: float, reach: float, o: Dictionary) -> Dictionary:
	if not o["close"] or not hits.is_empty() or st["n"] < 2 and X.is_line(st, 0):
		return {}
	var n: float = st["n"]
	var best: Array = []
	var waste := total * float(o["extra"]) * 0.75
	for h in X.find(st, st):
		if h["kind"] == "touch" or h["s"] >= h["u"]:
			continue
		var w := X.length(st, 0.0, h["s"]) + X.length(st, h["u"], n)
		if w <= waste:
			waste = w
			best = [h["s"], h["u"]]
	if best.is_empty():
		var e := Trim.ends_of(st)
		if (e[0] as Vector2).distance_to(e[1]) > reach or total < reach * 6.0:
			return {}
		var m: Vector2 = (e[0] as Vector2).lerp(e[1], 0.5)
		return {"touched": [[st, [[0.0, n]]]], "moves": {path: [m, m]}, "others": [], "newcomer": path, "any_style": true, "smooth": bool(o["smooth"])}
	return {"touched": [[st, [best]]], "moves": {}, "others": [], "newcomer": path, "any_style": true, "smooth": bool(o["smooth"])}
