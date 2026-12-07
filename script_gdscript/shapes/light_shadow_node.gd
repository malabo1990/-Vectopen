# =============================================================================
# RUTA: res://script_gdscript/shapes/light_shadow_node.gd
# SOMBRA EXTERIOR de una figura (iluminación 2D): la silueta de la figura,
# plana, corrida en sentido contrario a cada luz que la alcanza (sombra 2D, no
# un volumen extruido), dibujada DETRÁS de la figura (show_behind_parent) y
# encima de lo que hay debajo. La figura sigue iluminada (antes el oclusor de
# Godot la dejaba oscura por dentro: «solo sombra interior»).
# Borde difuminado por capas crecientes cada vez más transparentes.
# Nodo interno: no se guarda (se rehace) ni se selecciona.
# =============================================================================
extends Node2D

## [{"poly": contorno local, "off": desplazamiento local hasta el final,
##   "color": Color, "soft": difuminado en px, "fade": 0..1}]
var shadows: Array = []

const MIN_LAYERS := 8    # copias de la silueta entre la figura y el final:
const MAX_LAYERS := 48   # una cada ~2,5 px de recorrido (degradado continuo)
const RINGS := 3         # anillos de difuminado de cada copia

func _init() -> void:
	name = "_LightShadow"
	show_behind_parent = true
	light_mask = 1
	set_meta(&"_vectopen_internal", true)

## Sombra 2D: la silueta se repite desde la figura (t = 0) hasta su final
## (t = 1). Junto a la figura es oscura y nítida; hacia el final cada copia es
## más transparente («Desvanecer») y más difusa (penumbra), como una sombra
## real que se aleja del objeto.
## Rápido: los contornos difuminados se calculan UNA vez por nivel de
## difuminado (4 niveles) y cada copia solo se desplaza (draw_set_transform);
## antes cada copia recalculaba su geometría (hasta 144 cálculos por figura).
const BLUR_LEVELS := 4
## Máximo de copias por sombra (lo ajusta la luz según cuántas figuras tienen
## sombra: con cientos, menos copias para seguir fluido).
static var budget := MAX_LAYERS
## Mientras se mueve / gira una luz (hasta este instante, en ms): sombras en
## calidad RÁPIDA (pocas copias, un anillo); al parar, calidad completa.
static var fast_until := 0
## Caché de contornos difuminados YA triangulados: al girar o mover la luz la
## forma de la figura no cambia, solo el desplazamiento → no se recalcula ni
## se vuelve a triangular nada (antes ~70 ms/fotograma con 30 figuras).
var _cache := {}

## Una capa de dibujo (canvas item hijo) por LUZ: al mover una luz solo se
## repintan las sombras de ESA luz; las de las demás se quedan como están
## (antes, con 2 luces, mover una redibujaba también todas las de la otra).
var _sub := {}        # id de luz → RID del canvas item
var _sub_sig := {}    # id de luz → firma de lo último pintado
var _used_by := {}    # id de luz → claves de _cache que usa

## La luz llama a esto con la lista nueva; repinta solo lo que cambió.
func set_shadows(list: Array) -> void:
	shadows = list
	if not is_inside_tree():
		return
	var seen := {}
	for s in list:
		var lid := _lid(s)
		seen[lid] = true
		var sig := _entry_sig(s)
		if _sub_sig.get(lid, null) != sig:
			_paint(lid, s)
	for lid in _sub.keys():
		if not seen.has(lid):
			_drop(lid)
	_evict()

## Calidad completa (al parar la luz) o forzado: repinta todas las capas.
func _draw() -> void:
	var seen := {}
	for s in shadows:
		var lid := _lid(s)
		seen[lid] = true
		_paint(lid, s)
	for lid in _sub.keys():
		if not seen.has(lid):
			_drop(lid)
	_evict()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for lid in _sub.keys():
			RenderingServer.free_rid(_sub[lid])
		_sub.clear()

func _lid(s: Dictionary) -> int:
	return int(s.get("lid", 0))

func _entry_sig(s: Dictionary) -> int:
	return hash([s.get("psig", 0), s["off"], s["color"], s["soft"], s.get("fade", 0.7), s.get("src", 0), s.get("grow", 0)])

func _drop(lid: int) -> void:
	RenderingServer.free_rid(_sub[lid])
	_sub.erase(lid)
	_sub_sig.erase(lid)
	_used_by.erase(lid)

func _evict() -> void:
	var used := {}
	for lid in _used_by:
		for k in _used_by[lid]:
			used[k] = true
	for k in _cache.keys():
		if not used.has(k):
			_cache.erase(k)

func _paint(lid: int, s: Dictionary) -> void:
	var ci: RID = _sub.get(lid, RID())
	if not ci.is_valid():
		ci = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(ci, get_canvas_item())
		RenderingServer.canvas_item_set_light_mask(ci, light_mask)
		_sub[lid] = ci
	RenderingServer.canvas_item_clear(ci)
	_sub_sig[lid] = _entry_sig(s)
	var used: Array = []
	_used_by[lid] = used
	# varios polígonos (letras de un texto, piezas de un trazo) o uno solo
	var polys: Array = s["polys"] if s.has("polys") else [s["poly"]]
	var psig: int = int(s.get("psig", 0))
	if psig == 0:
		psig = hash(polys)
	var off: Vector2 = s["off"]
	var col: Color = s["color"]
	var soft: float = float(s["soft"])
	var fade: float = float(s.get("fade", 0.7))
	var n := clampi(int(off.length() / 2.5), MIN_LAYERS, MAX_LAYERS)
	# muchos polígonos (texto): menos copias y un solo anillo (rápido)
	if polys.size() > 8:
		n = clampi(int(off.length() / 1.5), MIN_LAYERS, MAX_LAYERS)   # letras finas: copias más juntas (sin rayas)
	n = mini(n, budget)
	var fast := Time.get_ticks_msec() < fast_until
	if fast:
		n = mini(n, 5)
	var rings := 2 if (polys.size() > 8 or n > 24) else RINGS
	if fast:
		rings = 1
	var levels: Array = []
	for lv in BLUR_LEVELS:
		# difuminado en una escala de pocos valores (×1,5): al mover una luz
		# la geometría difuminada se REUTILIZA (antes cada fotograma era
		# un valor nuevo → recalcular cientos de sombras)
		var sft := _quant(soft * (0.25 + float(lv + 1) / BLUR_LEVELS))
		var key := hash([psig, polys.size(), sft, rings])
		used.append(key)
		if not _cache.has(key):
			_cache[key] = _merged(polys, sft, rings)
		levels.append(_cache[key])
	for i in range(n, 0, -1):
		var t := float(i) / n
		var a := col.a * (1.0 - fade * t) * 2.2 / n
		if a <= 0.002:
			continue
		var lv := clampi(int(t * BLUR_LEVELS - 0.001), 0, BLUR_LEVELS - 1)
		if s.has("src"):
			var src: Vector2 = s["src"]
			var f := 1.0 + (float(s["grow"]) - 1.0) * t
			RenderingServer.canvas_item_add_set_transform(ci, Transform2D(0.0, Vector2(f, f), 0.0, src * (1.0 - f)))
		else:
			RenderingServer.canvas_item_add_set_transform(ci, Transform2D(0.0, off * t))
		for m in levels[lv]:
			RenderingServer.canvas_item_add_triangle_array(ci, m[1], m[0],
				PackedColorArray([Color(col, clampf(a * float(m[2]), 0.0, 1.0))]))
	RenderingServer.canvas_item_add_set_transform(ci, Transform2D.IDENTITY)

## Malla combinada de todos los polígonos, una por anillo de difuminado:
## [[puntos, índices, fracción de alfa], …].
static func _quant(v: float) -> float:
	if v < 0.5:
		return 0.0
	return pow(1.5, roundf(log(v) / log(1.5)))

static func _merged(polys: Array, soft: float, rings: int) -> Array:
	var by_ring := {}   # fracción → [puntos, índices]
	for p in polys:
		for r in _rings(p, soft, rings):
			var idx := Geometry2D.triangulate_polygon(r[0])
			if idx.size() < 3:
				continue
			var frac: float = r[1]
			var pts: PackedVector2Array = by_ring[frac][0] if by_ring.has(frac) else PackedVector2Array()
			var ids: PackedInt32Array = by_ring[frac][1] if by_ring.has(frac) else PackedInt32Array()
			var base := pts.size()
			pts.append_array(r[0])
			for i in idx:
				ids.append(base + i)
			by_ring[frac] = [pts, ids]
	var out: Array = []
	for frac in by_ring:
		out.append([by_ring[frac][0], by_ring[frac][1], frac])
	return out

static func _tris(rings: Array) -> Array:
	var out: Array = []
	for r in rings:
		var idx := Geometry2D.triangulate_polygon(r[0])
		if idx.size() >= 3:
			out.append([r[0], idx, r[1]])
	return out

static func _rings(poly: PackedVector2Array, soft: float, rings: int) -> Array:
	if soft < 0.5:
		return [[poly, 1.0]]
	var out: Array = []
	for k in range(rings, 0, -1):
		var grow := soft * (float(k) / rings - 0.5)
		for g in Geometry2D.offset_polygon(poly, grow, Geometry2D.JOIN_ROUND):
			if not Geometry2D.is_polygon_clockwise(g) and g.size() >= 3:
				out.append([g, 1.4 / rings])
	return out

## La silueta `pts` (coordenadas locales) corrida `off`: sombra 2D plana.
static func shifted(pts: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = pts[i] + off
	return out
