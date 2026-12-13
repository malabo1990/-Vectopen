# =============================================================================
# RUTA: res://script_gdscript/text/text_shape_fx.gd
# EFECTOS DE FORMA EN TEXTOS: los contornos de las letras (los del overlay
# vectorial, WorldTextLabel) pasan por los efectos de forma del texto y de los
# grupos que lo contienen, en el espacio del texto y con la caja del texto
# ENTERO (Arco dobla la frase, Onda la ondula, Repetición copia el texto…).
#
# Expone la misma interfaz que el label para TextFx (_get_triangle_polys,
# _get_stroke_polys, _effective_runs…): TextFx pinta las letras deformadas
# (con el color de cada tramo) en lugar del texto original, y la sombra, el
# contorno o la extrusión siguen la forma nueva sin cambiar nada más.
# Los huecos de las letras (o, a, e…) se conservan: exteriores y huecos pasan
# por el efecto por separado («Desplazar» engorda la letra: el hueco encoge).
# =============================================================================
extends RefCounted

const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const TextFx = preload("res://script_gdscript/text/text_fx.gd")
const _BrushR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _StrokeGeom = preload("res://script_gdscript/shapes/stroke_geom.gd")
const _EnvWarp = preload("res://script_gdscript/shapes/envelope_warp.gd")
const _TopoDef = preload("res://script_gdscript/shapes/topology_deform.gd")

var shape: Node2D
var _key := 0
var _tris: Array = []      # [{poly, run}] (huecos unidos)
var _strokes: Array = []   # [{contours, run}]
var _bounds := Rect2()
var _src_ref = null
## TextFx escala por font_size / _outline_fs: aquí todo está ya en el espacio
## del texto.
@warning_ignore("unused_private_class_variable")
var _outline_fs := 1

func _init(s: Node2D) -> void:
	shape = s

## Repinta un texto tras cambiar sus efectos de forma (o los de su grupo).
static func sync(s: Node2D) -> void:
	TextFx.sync(s)

## ¿El texto tiene efectos de forma (propios o de un grupo)?
static func has_shape(s: Node) -> bool:
	if not is_instance_valid(s) or s is Line2D:
		return false
	if not (s.has_meta("shape_type") and String(s.get_meta("shape_type")).begins_with("text")):
		return false
	if _EnvWarp.is_enveloped(s) or _TopoDef.is_deformed(s):
		return true
	var raw = s.get_meta("effects") if s.has_meta("effects") else null
	if raw is Array and PathFx.has_any(raw):
		return true
	return not PathFx.group_chain(s).is_empty()

## Caja GLOBAL del texto deformado (o Rect2() si no tiene efectos de forma).
static func global_rect(s: Node2D) -> Rect2:
	if not has_shape(s):
		return Rect2()
	var tf = s.get_node_or_null(TextFx.NAME)
	if tf == null or not tf.has_method("_geom"):
		return Rect2()
	var g = tf._geom()
	if g == null or not g.has_method("bounds"):
		return Rect2()
	var lr: Rect2 = g.bounds()
	if not lr.has_area():
		return Rect2()
	var xf := s.get_global_transform()
	var r := Rect2(xf * lr.position, Vector2.ZERO)
	for v in [xf * Vector2(lr.end.x, lr.position.y), xf * lr.end, xf * Vector2(lr.position.x, lr.end.y)]:
		r = r.expand(v)
	return r

# ── interfaz que usa TextFx ──────────────────────────────────────────────────
func _label():
	return shape.get_node_or_null("DisplayLabel") if is_instance_valid(shape) else null

func _get_triangle_polys() -> Array:
	_update()
	return _tris

func _get_stroke_polys() -> Array:
	_update()
	if not _strokes_lazy.is_empty():
		_fast_strokes()
	return _strokes

func _effective_runs() -> Array:
	var dl = _label()
	return dl._effective_runs() if dl and dl.has_method("_effective_runs") else []

func get_theme_font_size(_n: StringName) -> int:
	return 1

func get_transform() -> Transform2D:
	return Transform2D.IDENTITY

func get_theme_color(n: StringName) -> Color:
	var dl = _label()
	return dl.get_theme_color(n) if dl and dl.has_method("get_theme_color") else Color.BLACK

func bounds() -> Rect2:
	_update()
	return _bounds

## Malla ya triangulada de las letras deformadas: {points, indices, runs}
## (run de cada vértice). Se triangula UNA vez por forma; repintar (zoom,
## mover, capas) no vuelve a triangular.
func mesh() -> Dictionary:
	_update()
	if not _mesh.is_empty() and is_same(_mesh_src, _tris):
		return _mesh
	var pts := PackedVector2Array()
	var idx := PackedInt32Array()
	var runs := PackedInt32Array()
	# triangulación del polígono ORIGINAL de cada letra (una vez por texto):
	# las copias (repeticiones, espejo) tienen los mismos puntos en el mismo
	# orden → mismos triángulos, sin volver a triangular
	var nsrc := _fast_src.size()
	if nsrc > 0 and not is_same(_src_idx_ref, _fast_src):
		_src_idx.clear()
		for sp in _fast_src:
			_src_idx.append(Geometry2D.triangulate_polygon(sp))
		_src_idx_ref = _fast_src
	for k in _tris.size():
		var e: Dictionary = _tris[k]
		var poly: PackedVector2Array = e["poly"]
		var t := PackedInt32Array()
		if nsrc > 0 and _tris.size() % nsrc == 0:
			var si := k % nsrc
			var sp: PackedVector2Array = _fast_src[si]
			if sp.size() == poly.size() and not (_src_idx[si] as PackedInt32Array).is_empty():
				t = _src_idx[si]
		if t.is_empty():
			t = Geometry2D.triangulate_polygon(poly)
		var r := int(e.get("run", 0))
		if t.is_empty():
			# contorno cruzado (Aspereza fuerte): se limpia SOLO este polígono
			for part in Geometry2D.merge_polygons(poly, poly):
				if Geometry2D.is_polygon_clockwise(part):
					continue
				var tp := Geometry2D.triangulate_polygon(part)
				if tp.is_empty():
					continue
				var off2 := pts.size()
				pts.append_array(part)
				for _i in part.size():
					runs.append(r)
				for i in tp:
					idx.append(i + off2)
			continue
		var off := pts.size()
		pts.append_array(poly)
		for _i in poly.size():
			runs.append(r)
		for i in t:
			idx.append(i + off)
	_mesh = {"points": pts, "indices": idx, "runs": runs}
	_mesh_src = _tris
	return _mesh

var _mesh: Dictionary = {}
var _mesh_src = null
var _fast_src: Array = []
var _dense: Array = []
var _dense_ref = null
var _dense_key := 0
var _src_idx: Array = []
var _src_idx_ref = null

## Glifos deformados por separado: [{outers, holes, run}] en el espacio del texto
## (lo usa «Expandir»).
func glyph_shapes() -> Array:
	_update()
	_finish_job()
	if not _lazy.is_empty():
		_glyphs = []
		_robust(_lazy[0], _lazy[1], _lazy[2], _lazy[3], _lazy[4], false)
		_lazy = []
	return _glyphs

var _glyphs: Array = []
## Veces que se ha recalculado la deformación (pruebas de rendimiento).
var rebuilds := 0

# ── deformación ──────────────────────────────────────────────────────────────
func _update() -> void:
	var dl = _label()
	if dl == null or not dl.has_method("_get_stroke_polys"):
		return
	var src: Array = dl._get_stroke_polys()
	var raw = shape.get_meta("effects") if shape.has_meta("effects") else []
	var own: Array = PathFx.active(raw) if raw is Array else []
	var chain := PathFx.group_chain(shape)
	var k := float(maxi(1, dl.get_theme_font_size("font_size"))) / float(maxi(1, int(dl.get("_outline_fs"))))
	var xf: Transform2D = dl.get_transform() * Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	# (redondeada: con el zoom la etiqueta cambia su escala y su tamaño de
	# fuente a la vez; el producto es el mismo salvo decimales y antes eso
	# recalculaba y repintaba el texto en cada paso de zoom)
	var warp_sig := 0
	if _EnvWarp.is_enveloped(shape):
		warp_sig = hash([warp_sig, var_to_str(shape.get_meta(_EnvWarp.META))])
	if _TopoDef.is_deformed(shape):
		warp_sig = hash([warp_sig, var_to_str(shape.get_meta(_TopoDef.META))])
	var key := hash([own.hash(), PathFx.chain_key(shape, chain), _snap_xf(xf), warp_sig])
	if key == _key and is_same(src, _src_ref):
		return
	var all_rect := _text_rect(src, xf)
	if _pointwise(own, chain):
		_job = {}
		_publish_begin(key, src)
		_fast(dl, src, xf, own, chain, all_rect)
		_lazy = [src, xf, own, chain, all_rect]
		return
	# CAMINO ROBUSTO POR TANDAS: las letras se procesan con un presupuesto por
	# fotograma; mientras, se sigue viendo la forma anterior COMPLETA y al
	# terminar se cambia de golpe (sin parpadeo). Ningún ajuste, por extremo
	# que sea (Zigzag enorme…), congela la interfaz. La primera vez (sin forma
	# previa que enseñar) se calcula de una vez.
	# Un cálculo en marcha se TERMINA (y se publica) aunque el valor ya haya
	# cambiado: al arrastrar llega un valor nuevo cada fotograma y reiniciar
	# no dejaba ver nada hasta soltar. Al publicarlo, la clave no coincide y
	# el siguiente fotograma empieza con el valor más reciente.
	if _job.is_empty() or not is_same(_job["src"], src):
		_job = _robust_start(src, xf, own, chain, all_rect, true)
		_job["key"] = key
		_job["src"] = src
	var incremental := _published and not _tris.is_empty()
	# UNA tanda por fotograma: el panel, TextFx, el recuadro de selección y el
	# dibujo piden la forma en el mismo fotograma; antes cada petición hacía
	# otra tanda (4–5 × 6 ms)
	var fr := Engine.get_process_frames()
	if incremental and fr == _job_frame:
		return
	_job_frame = fr
	_robust_step(_job, JOB_BUDGET_US if incremental else 1 << 40)
	if _job_done(_job):
		_publish_job(_job)

## Presupuesto por fotograma del cálculo por tandas (µs).
const JOB_BUDGET_US := 6000
var _job: Dictionary = {}
var _published := false
var _job_frame := -1

## ¿Hay un cálculo por tandas sin terminar? (pruebas)
func busy() -> bool:
	return not _job.is_empty()

func _finish_job() -> void:
	if _job.is_empty():
		return
	_robust_step(_job, 1 << 40)
	_publish_job(_job)

func _publish_begin(key: int, src: Array) -> void:
	_key = key
	_src_ref = src
	_published = true
	rebuilds += 1
	# Arrays NUEVOS: TextFx detecta el cambio por identidad.
	_tris = []
	_strokes = []
	_strokes_lazy = []
	_glyphs = []
	_fast_src = []
	_bounds = Rect2()

func _publish_job(job: Dictionary) -> void:
	_publish_begin(int(job["key"]), job["src"])
	_tris = job["tris"]
	_strokes = job["strokes"]
	_glyphs = job["glyphs_out"]
	_bounds = job["bounds"]
	_mesh = {"points": job["mp"], "indices": job["mi"], "runs": job["mr"]}
	_mesh_src = _tris
	_lazy = []
	_job = {}

static func _text_rect(src: Array, xf: Transform2D) -> Rect2:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for g in src:
		for c in g.get("contours", []):
			for p in xf * (c as PackedVector2Array):
				mn = mn.min(p)
				mx = mx.max(p)
	return Rect2(mn, mx - mn) if mn.x <= mx.x else Rect2()

## Efectos que solo MUEVEN puntos de forma continua (sin cruzar el contorno):
## se deforman directamente los polígonos ya triangulados de las letras, sin
## uniones ni recortes (31 letras: ~13 ms → ~1 ms por cambio).
const _POINTWISE := ["Arc", "Wave", "Twist", "Transform", "Grid Repeat", "Radial Repeat", "Mirror", "Roughen",
	"Bulge", "Bend Along", "Perspective", "Sketch"]

static func _pointwise(own: Array, chain: Array) -> bool:
	for f in own:
		if not (String(f.get("type", "")) in _POINTWISE):
			return false
	for e in chain:
		for f in e[1]:
			if not (String(f.get("type", "")) in _POINTWISE):
				return false
	return true

var _lazy: Array = []

func _map(rings: Array, own: Array, chain: Array, all_rect: Rect2) -> Array:
	var out := rings
	if not own.is_empty():
		out = PathFx.apply_ref(out, true, own, all_rect)
	if not chain.is_empty():
		out = PathFx.apply_chain(shape, out, true, chain)
	if is_instance_valid(shape) and _EnvWarp.is_enveloped(shape):
		var env_grid: Dictionary = shape.get_meta(_EnvWarp.META)
		var out_env: Array = []
		for r in out:
			out_env.append(_EnvWarp.deform_points(r as PackedVector2Array, all_rect, env_grid))
		out = out_env
	if is_instance_valid(shape) and _TopoDef.is_deformed(shape):
		var td: Dictionary = shape.get_meta(_TopoDef.META)
		var out_topo: Array = []
		for r in out:
			out_topo.append(_TopoDef.deform_polyline(td, r as PackedVector2Array))
		out = out_topo
	return out

func _fast(dl, src: Array, xf: Transform2D, own: Array, chain: Array, all_rect: Rect2) -> void:
	# UNA sola pasada con todas las letras: los efectos puntuales devuelven
	# las piezas en bloques del mismo orden (copia 1: todas, copia 2: todas…),
	# así que la pieza k es de la letra k % n.
	var tri_src: Array = dl._get_triangle_polys()
	var rings: Array = []
	var runs := PackedInt32Array()
	# contornos SUBDIVIDIDOS una vez por texto (paso ~3 % de la altura): Arco,
	# Onda o Torcer ya no añaden puntos → misma triangulación en cada cambio
	var dkey := hash([_snap_xf(xf), all_rect.size.y])
	if not is_same(_dense_ref, tri_src) or _dense_key != dkey:
		_dense.clear()
		var step := maxf(all_rect.size.y * 0.03, 1.0)
		for e in tri_src:
			_dense.append(PathFx._densify(xf * (e["poly"] as PackedVector2Array), true, step))
		_dense_ref = tri_src
		_dense_key = dkey
	for i in tri_src.size():
		rings.append(_dense[i])
		runs.append(int(tri_src[i].get("run", 0)))
	var n := rings.size()
	if n == 0:
		return
	_fast_src = _dense   # la MISMA lista mientras no cambie el texto → triangulación reutilizada
	# puntos ya subdivididos: se mueven TAL CUAL (sin subdividir más ni invertir
	# el orden en el espejo) → pieza k = mismos puntos, mismo orden que su
	# original y su triangulación vale
	PathFx._no_densify = true
	var out := _map(rings, own, chain, all_rect)
	PathFx._no_densify = false
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for k in out.size():
		var poly: PackedVector2Array = out[k]
		if poly.size() < 3:
			continue
		_tris.append({"poly": poly, "run": runs[k % n]})
		for p in poly:
			mn = mn.min(p)
			mx = mx.max(p)
	if mn.x <= mx.x:
		_bounds = Rect2(mn, mx - mn)
	# bordes: solo si alguien los pide (contorno, extensión de la sombra)
	_strokes_lazy = [src, xf]
	_ctx = [own, chain, all_rect]

var _strokes_lazy: Array = []
var _ctx: Array = []

func _lazy_own() -> Array:
	return _ctx[0]

func _lazy_chain() -> Array:
	return _ctx[1]

func _lazy_rect() -> Rect2:
	return _ctx[2]

func _fast_strokes() -> void:
	var src: Array = _strokes_lazy[0]
	var xf: Transform2D = _strokes_lazy[1]
	_strokes_lazy = []
	var rings: Array = []
	var owner_of := PackedInt32Array()
	for gi in src.size():
		for c in src[gi].get("contours", []):
			rings.append(xf * (c as PackedVector2Array))
			owner_of.append(gi)
	var n := rings.size()
	var per: Array = []
	for gi in src.size():
		per.append([])
	if n > 0:
		var out := _map(rings, _lazy_own(), _lazy_chain(), _lazy_rect())
		for k in out.size():
			(per[owner_of[k % n]] as Array).append(out[k])
	var res: Array = []
	for gi in src.size():
		res.append({"contours": per[gi], "run": int(src[gi].get("run", 0))})
	_strokes = res

## Exteriores y huecos de cada letra deformados con uniones y recortes (para
## los efectos que cruzan el contorno). De una vez: lo usan «Expandir» y
## exportar (`fill_too` false: solo las letras, sin relleno).
func _robust(src: Array, xf: Transform2D, own: Array, chain: Array, all_rect: Rect2, fill_too: bool) -> void:
	var job := _robust_start(src, xf, own, chain, all_rect, fill_too)
	_robust_step(job, 1 << 40)
	_glyphs = job["glyphs_out"]
	if fill_too:
		_tris = job["tris"]
		_strokes = job["strokes"]
		_bounds = job["bounds"]

## Prepara el cálculo por tandas: contornos por letra (exteriores / huecos),
## simplificados si hay efectos por vértice.
func _robust_start(src: Array, xf: Transform2D, own: Array, chain: Array, all_rect: Rect2, fill_too: bool) -> Dictionary:
	var glyphs: Array = []
	for g in src:
		var cs: Array = []
		for c in g.get("contours", []):
			var ring: PackedVector2Array = xf * (c as PackedVector2Array)
			if ring.size() >= 3:
				cs.append(ring)
		var outers: Array = []
		var holes: Array = []
		for i in cs.size():
			var depth := 0
			for j in cs.size():
				if i != j and Geometry2D.is_point_in_polygon((cs[i] as PackedVector2Array)[0], cs[j]):
					depth += 1
			if depth % 2 == 0:
				outers.append(cs[i])
			else:
				holes.append(cs[i])
		glyphs.append({"outers": outers, "holes": holes, "run": int(g.get("run", 0))})
	# efectos POR VÉRTICE (Zigzag, Fruncir, Redondear): sobre el contorno
	# simplificado; las curvas de las letras tienen muchos puntos juntos y
	# cada uno sería una esquina (salía ruido o nada).
	var all_fx: Array = own.duplicate()
	for e in chain:
		all_fx.append_array(e[1])
	var vertex := false
	for f in all_fx:
		vertex = vertex or String(f.get("type", "")) in _BrushR._VERTEX_FX
	if vertex:
		var eps := maxf(all_rect.size.y * 0.025, 0.5)
		for g in glyphs:
			g["outers"] = (g["outers"] as Array).map(func(r): return _simplify_closed(r, eps))
			g["holes"] = (g["holes"] as Array).map(func(r): return _simplify_closed(r, eps))
	var chain_h: Array = []
	for e in chain:
		chain_h.append([e[0], _negate_offset(e[1])])
	return {"glyphs": glyphs, "i": 0, "own": own, "own_h": _negate_offset(own), "chain": chain, "chain_h": chain_h,
		"all_rect": all_rect, "fill": fill_too,
		"min_hole": pow(maxf(all_rect.size.y * 0.04, 0.5), 2.0),
		"clean_out": not all_fx.is_empty() and String(all_fx[all_fx.size() - 1].get("type", "")) == "Offset Path",
		"tris": [], "strokes": [], "glyphs_out": [], "bounds": Rect2(), "bfirst": true,
		"mp": PackedVector2Array(), "mi": PackedInt32Array(), "mr": PackedInt32Array()}

static func _job_done(job: Dictionary) -> bool:
	return int(job["i"]) >= (job["glyphs"] as Array).size()

## Procesa letras hasta agotar `budget_us` (al menos una por llamada).
func _robust_step(job: Dictionary, budget_us: int) -> void:
	var t0 := Time.get_ticks_usec()
	var glyphs: Array = job["glyphs"]
	var own: Array = job["own"]
	var chain: Array = job["chain"]
	var all_rect: Rect2 = job["all_rect"]
	var fill_too: bool = job["fill"]
	var mp: PackedVector2Array = job["mp"]
	var mi: PackedInt32Array = job["mi"]
	var mr: PackedInt32Array = job["mr"]
	var gbounds: Rect2 = job["bounds"]
	var bfirst: bool = job["bfirst"]
	while int(job["i"]) < glyphs.size():
		var g: Dictionary = glyphs[int(job["i"])]
		job["i"] = int(job["i"]) + 1
		var outs: Array = g["outers"]
		var hs: Array = g["holes"]
		if not own.is_empty():
			outs = _apply_own(outs, own, all_rect, outs)
			hs = _apply_own(hs, job["own_h"], all_rect, g["outers"]) if not hs.is_empty() else hs
		if not chain.is_empty():
			outs = PathFx.apply_chain(shape, outs, true, chain)
			hs = PathFx.apply_chain(shape, hs, true, job["chain_h"]) if not hs.is_empty() else hs
		outs = outs.filter(func(r) -> bool: return (r as PackedVector2Array).size() >= 3).map(func(r): return _orient(r, false))
		hs = hs.filter(func(r) -> bool: return (r as PackedVector2Array).size() >= 3).map(func(r): return _orient(r, true))
		var run: int = g["run"]
		(job["glyphs_out"] as Array).append({"outers": outs, "holes": hs, "run": run})
		if fill_too:
			(job["strokes"] as Array).append({"contours": outs + hs, "run": run})
			# relleno robusto: cada exterior sin cruces (unión consigo mismo) y
			# los huecos restados; luego triangulado AQUÍ (por tandas también)
			var fill: Array = []
			if bool(job["clean_out"]):
				fill = outs.duplicate()   # salida de «Desplazar»: ya sin cruces
			else:
				for o in outs:
					fill.append_array(Geometry2D.merge_polygons(o, o))
			for h in hs:
				var hole_ccw := _orient(h, false)
				var nxt: Array = []
				for f in fill:
					if Geometry2D.is_polygon_clockwise(f):
						nxt.append(f)
					else:
						nxt.append_array(Geometry2D.clip_polygons(f, hole_ccw))
				fill = nxt
			for poly in _fill_polys(fill, float(job["min_hole"])):
				for pp in _triangulable(poly):
					(job["tris"] as Array).append({"poly": pp, "run": run})
					var tri := Geometry2D.triangulate_polygon(pp)
					var off := mp.size()
					mp.append_array(pp)
					for _k in pp.size():
						mr.append(run)
					for ti in tri:
						mi.append(ti + off)
			for o in outs:
				for p in o:
					if bfirst:
						gbounds = Rect2(p, Vector2.ZERO)
						bfirst = false
					else:
						gbounds = gbounds.expand(p)
		if Time.get_ticks_usec() - t0 >= budget_us:
			break
	job["mp"] = mp
	job["mi"] = mi
	job["mr"] = mr
	job["bounds"] = gbounds
	job["bfirst"] = bfirst

## Polígonos rellenables a partir de la salida de Clipper: los exteriores
## (antihorarios) con sus huecos (horarios) unidos por un puente. Cada hueco
## busca su exterior filtrando por caja (antes, par-impar comparaba todos con
## todos: un Zigzag fuerte, 435 trozos → ~45 ms).
static func _fill_polys(fill: Array, min_hole_area: float = 0.0) -> Array:
	var outs: Array = []
	var holes: Array = []
	for f in fill:
		var q: PackedVector2Array = f
		if q.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(q):
			# huecos MINÚSCULOS (cruces del contorno: Zigzag grande hace miles)
			# se rellenan: no se ven y unir cada uno costaba O(n²) (hasta 1,7 s)
			if min_hole_area <= 0.0 or absf(_area(q)) >= min_hole_area:
				holes.append(q)
		else:
			outs.append(q)
	if holes.is_empty():
		return outs
	var hb: Array = holes.map(func(h): return PathFx._bounds([h]))
	var res: Array = []
	for o in outs:
		var ob := PathFx._bounds([o])
		var mine: Array = []
		for i in holes.size():
			if ob.encloses(hb[i]) and Geometry2D.is_point_in_polygon((holes[i] as PackedVector2Array)[0], o):
				mine.append(holes[i])
		if mine.is_empty():
			res.append(o)
		else:
			res.append_array(_cut_holes(o, mine))
	return res

## Piezas que SÍ se triangulan. Un contorno deformado puede tener puntos
## repetidos o tocarse a sí mismo y la triangulación devolvía vacío: la letra
## (t, C…) desaparecía. Se limpia con un desplazamiento mínimo y, si aún
## falla, se parte en trozos convexos.
static func _triangulable(poly: PackedVector2Array) -> Array:
	if poly.size() < 3:
		return []
	if not Geometry2D.triangulate_polygon(poly).is_empty():
		return [poly]
	var out: Array = []
	for q in Geometry2D.offset_polygon(poly, 0.01):
		var qq: PackedVector2Array = q
		if qq.size() < 3 or Geometry2D.is_polygon_clockwise(qq):
			continue
		if not Geometry2D.triangulate_polygon(qq).is_empty():
			out.append(qq)
		else:
			for c in Geometry2D.decompose_polygon_in_convex(qq):
				if (c as PackedVector2Array).size() >= 3 and not Geometry2D.triangulate_polygon(c).is_empty():
					out.append(c)
	return out

## Exterior con huecos → piezas SIN huecos (triangulables siempre). Antes se
## unía cada hueco con un puente y, con el contorno deformado (Fruncir,
## Zigzag…), la triangulación fallaba y la letra ENTERA desaparecía (o, a, e).
## Se corta en franjas verticales por el centro de cada hueco: ningún hueco
## queda dentro de una franja, así que restarlo solo recorta el borde.
static func _cut_holes(o: PackedVector2Array, holes: Array) -> Array:
	var ob := PathFx._bounds([o]).grow(1.0)
	var xs: Array = [ob.position.x]
	for h in holes:
		xs.append(PathFx._bounds([h]).get_center().x)
	xs.append(ob.end.x)
	xs.sort()
	var hole_ccw: Array = holes.map(func(h): return _orient(h, false))
	var out: Array = []
	for i in xs.size() - 1:
		var x0: float = xs[i]
		var x1: float = xs[i + 1]
		if x1 - x0 < 0.001:
			continue
		var slab := PackedVector2Array([Vector2(x0, ob.position.y), Vector2(x1, ob.position.y),
			Vector2(x1, ob.end.y), Vector2(x0, ob.end.y)])
		var parts: Array = []
		for q in Geometry2D.intersect_polygons(o, slab):
			if not Geometry2D.is_polygon_clockwise(q):
				parts.append(q)
		for h in hole_ccw:
			var nxt: Array = []
			for q in parts:
				for r in Geometry2D.clip_polygons(q, h):
					if not Geometry2D.is_polygon_clockwise(r):
						nxt.append(r)
			parts = nxt
		out.append_array(parts)
	return out

## Efectos propios del texto: con la caja del texto entero, salvo «Fruncir y
## engordar», que va LETRA A LETRA (con el centro de toda la frase las letras
## de los extremos salían disparadas). `glyph_src`: contornos de la letra para
## su caja.
static func _apply_own(rings: Array, fxs: Array, text_rect: Rect2, glyph_src: Array) -> Array:
	var has_pucker := false
	for f in fxs:
		has_pucker = has_pucker or String(f.get("type", "")) == "Pucker Bloat"
	if not has_pucker:
		return PathFx.apply_ref(rings, true, fxs, text_rect)
	var cur := rings
	var ref := text_rect
	var gref := PathFx._bounds(glyph_src)
	for f in fxs:
		var pk := String(f.get("type", "")) == "Pucker Bloat"
		cur = PathFx.apply_ref(cur, true, [f], gref if pk else ref)
		# las cajas también pasan por el efecto
		var box := PackedVector2Array([ref.position, Vector2(ref.end.x, ref.position.y), ref.end, Vector2(ref.position.x, ref.end.y)])
		var nb := PathFx._bounds(PathFx.apply_ref([box], true, [f], ref))
		ref = nb if nb.has_area() else ref
		var gb := PathFx._bounds(cur)
		gref = gb if gb.has_area() else gref
	return cur

## Para los huecos, «Desplazar» va al revés (la letra engorda → el hueco encoge).
static func _negate_offset(fxs: Array) -> Array:
	var out: Array = []
	for f in fxs:
		if String(f.get("type", "")) == "Offset Path":
			var d: Dictionary = (f as Dictionary).duplicate()
			d["distance"] = -float(f.get("distance", PathFx.KINDS["Offset Path"]["distance"]))
			out.append(d)
		else:
			out.append(f)
	return out

static func _snap_xf(x: Transform2D) -> Array:
	return [snappedf(x.x.x, 0.0001), snappedf(x.x.y, 0.0001), snappedf(x.y.x, 0.0001), snappedf(x.y.y, 0.0001),
		snappedf(x.origin.x, 0.01), snappedf(x.origin.y, 0.01)]

static func _area(r: PackedVector2Array) -> float:
	var a := 0.0
	var n := r.size()
	for i in n:
		a += r[i].cross(r[(i + 1) % n])
	return a * 0.5

static func _simplify_closed(r: PackedVector2Array, eps: float) -> PackedVector2Array:
	if r.size() < 8:
		return r
	var open := r.duplicate()
	open.append(r[0])
	var s := _BrushR.simplify(open, eps)
	if s.size() >= 2 and s[0].is_equal_approx(s[s.size() - 1]):
		s.remove_at(s.size() - 1)
	return s if s.size() >= 3 else r

static func _orient(r: PackedVector2Array, clockwise: bool) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(r) != clockwise:
		var q := r.duplicate()
		q.reverse()
		return q
	return r
