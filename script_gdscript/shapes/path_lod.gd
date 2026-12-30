# =============================================================================
# RUTA: res://script_gdscript/shapes/path_lod.gd
# DETALLE SEGÚN EL ZOOM de los trazados con muchos tramos (arte con miles de
# puntos, dibujos importados): cada curva se parte en los trozos que hacen
# falta para no separarse de la real más de ERR_PX píxeles de pantalla. Antes
# un punto de 5 px llevaba 126 vértices: 9 000 puntos, un millón y medio de
# triángulos. Al parar el zoom se rehace con el detalle nuevo.
# Solo para DIBUJAR y para el clic: medir y exportar usan las curvas.
# =============================================================================
extends Node

const StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const FROM := 240          # tramos: con menos, la curva precisa de siempre
const ERR_PX := 0.1        # error máximo con el zoom de su banda
const MAX_CUTS := 32       # por tramo; lo mismo que la curva precisa
const STILL_FRAMES := 4
const NAME := "PathLod"

static var _users := {}    # id → [WeakRef, banda dibujada]
var _still := 0
var _zoom := 0.0

## Banda de `n`: potencia de 2 que cubre los píxeles por unidad.
static func band_of(n: CanvasItem) -> int:
	return ceili(log(1.0 / StrokeGeom.screen_px(n)) / log(2.0) - 0.001)

static func error_of(band: int) -> float:
	return ERR_PX / pow(2.0, band)

## Apunta `n` para rehacerlo al cambiar el zoom.
static func watch(n: CanvasItem, band: int) -> void:
	_users[n.get_instance_id()] = [weakref(n), band]
	var root := (Engine.get_main_loop() as SceneTree).root
	if root.get_node_or_null(NAME) == null:
		var w: Node = load("res://script_gdscript/shapes/path_lod.gd").new()
		w.name = NAME
		root.add_child.call_deferred(w)

func _process(_d: float) -> void:
	if _users.is_empty():
		return
	var z := get_viewport().get_canvas_transform().get_scale().x
	_still = _still + 1 if is_equal_approx(z, _zoom) else 0
	_zoom = z
	if _still > STILL_FRAMES and _still % 16 != 0:   # luego, solo de vez en cuando (grupos escalados)
		return
	for id in _users.keys():
		var n: CanvasItem = (_users[id][0] as WeakRef).get_ref()
		if n == null:
			_users.erase(id)
			continue
		if not n.is_visible_in_tree() or n.get_viewport() != get_viewport():
			continue
		var up: int = band_of(n) - int(_users[id][1])
		# con el zoom en marcha solo si se notaría; al alejar no corre prisa
		if up > 2 or (_still >= STILL_FRAMES and (up > 0 or up < -1)):
			n.queue_redraw()

## Tramos de `c` (cerrada: uno más).
static func segments(c: Curve2D, closed: bool) -> int:
	return maxi(c.point_count - (0 if closed else 1), 0) if c else 0

## Puntos de la curva con error máximo `err` (unidades del trazado). Trozos por
## tramo: cota de Wang. Las rectas, sus dos extremos.
static func ring(c: Curve2D, closed: bool, err: float) -> PackedVector2Array:
	var d: PackedVector2Array = (c.get("_data") as Dictionary).get("points", PackedVector2Array())
	var n := floori(d.size() / 3.0)
	var out := PackedVector2Array()
	if n < 2:
		return out
	var k := 0.75 / err
	var p0 := d[2]
	out.append(p0)
	for i in (n if closed else n - 1):
		var j := (i + 1) % n * 3
		var o := d[i * 3 + 1]
		var e := d[j]
		var p3 := d[j + 2]
		if o != Vector2.ZERO or e != Vector2.ZERO:
			var p1 := p0 + o
			var p2 := p3 + e
			var bend := maxf((p2 - p1 - o).length_squared(), (p1 - p2 - e).length_squared())
			var cuts := mini(ceili(sqrt(k * sqrt(bend))), MAX_CUTS)
			for s in range(1, cuts):
				out.append(p0.bezier_interpolate(p1, p2, p3, float(s) / cuts))
		if p3 != p0 and (i < n - 1 or p3 != out[0]):
			out.append(p3)
		p0 = p3
	return out

## Caja exacta de la curva: nodos y, si algún tirador se sale, los extremos.
static func box(c: Curve2D, closed: bool) -> Rect2:
	var d: PackedVector2Array = (c.get("_data") as Dictionary).get("points", PackedVector2Array())
	var n := floori(d.size() / 3.0)
	if n == 0:
		return Rect2()
	var lo := d[2]
	var hi := lo
	for i in range(5, d.size(), 3):
		lo = lo.min(d[i])
		hi = hi.max(d[i])
	for i in (n if closed else n - 1):
		var j := (i + 1) % n * 3
		var p0 := d[i * 3 + 2]
		var p3 := d[j + 2]
		var p1 := p0 + d[i * 3 + 1]
		var p2 := p3 + d[j]
		if lo.min(p1).min(p2) == lo and hi.max(p1).max(p2) == hi:
			continue
		for ax in 2:
			var a := -p0[ax] + 3.0 * p1[ax] - 3.0 * p2[ax] + p3[ax]
			var b := 2.0 * (p0[ax] - 2.0 * p1[ax] + p2[ax])
			var q := p1[ax] - p0[ax]
			var ts: Array = []
			if absf(a) < 1e-9:
				if absf(b) > 1e-12:
					ts = [-q / b]
			else:
				var disc := b * b - 4.0 * a * q
				if disc >= 0.0:
					ts = [(-b + sqrt(disc)) / (2.0 * a), (-b - sqrt(disc)) / (2.0 * a)]
			for t: float in ts:
				if t > 0.0 and t < 1.0:
					var v := p0.bezier_interpolate(p1, p2, p3, t)
					lo = lo.min(v)
					hi = hi.max(v)
	return Rect2(lo, hi - lo)
