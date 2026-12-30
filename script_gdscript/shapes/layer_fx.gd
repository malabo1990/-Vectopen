# =============================================================================
# RUTA: res://script_gdscript/shapes/layer_fx.gd
# SOMBRAS (proyectada) y CONTORNO para IMÁGENES y GRUPOS.
# 2026-12-13: Contorno de grupo = la silueta de TODO el contenido engordada
# (antes se guardaba y no se dibujaba: en la Fusión 3D solo se veía el
# contorno del texto, nunca alrededor del volumen).
# Antes el panel Efectos las guardaba en el meta "effects" pero nadie las
# dibujaba: una imagen o un grupo con sombra no proyectaba nada sobre las
# capas de debajo.
#
# Un controlador "LayerFx" (Node, no es capa: is_shape lo ignora) por objeto.
# Cada sombra es un canvas item del RenderingServer hijo del objeto, dibujado
# DETRÁS de él (draw_behind_parent + índice -1) y en modo CanvasGroup: dentro
# se pinta la silueta (figuras, imágenes por su alfa, trazos, textos y
# subgrupos) y el shader text_fx_blur la desenfoca y la tiñe del color de la
# sombra. Así cae sobre todas las capas de debajo y nunca tapa a las de encima.
# Solo se repinta si cambian los efectos, la geometría o el zoom.
# =============================================================================
extends Node
const _PathFxL = preload("res://script_gdscript/shapes/path_fx.gd")
const _BrushRL = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const _OBL = preload("res://script_gdscript/shapes/object_brush.gd")
const _TextShapeL = preload("res://script_gdscript/text/text_shape_fx.gd")

const NAME := "LayerFx"
const BLUR_SHADER := "res://shaders/text_fx_blur.gdshader"
const SILHOUETTE_SHADER := "res://shaders/layer_fx_silhouette.gdshader"
const GROW_SHADER := "res://shaders/layer_fx_grow.gdshader"
const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")

var shape: Node2D = null
var _roots: Array[RID] = []          # un canvas item (CanvasGroup) por sombra
var _items: Array[RID] = []          # siluetas (hijos de los roots)
var _mats: Array[ShaderMaterial] = []
var _sil_mat: ShaderMaterial = null
var _grow_mats: Array[ShaderMaterial] = []   # letras engordadas en la GPU, uno por efecto
var _meshes: Array = []                      # las mallas que se están dibujando
var _sig := ""
static var _DIL_CACHE := {}   # silueta ampliada + triangulación por pieza y grosor
var _geom_sig := 0
var _zoom := -1.0

# ── API ─────────────────────────────────────────────────────────────────────
## ¿Le toca a LayerFx? Imágenes y grupos (las figuras, textos y trazos de
## pincel tienen su propio dibujo de efectos).
static func handles(s: Node) -> bool:
	if not (s is Node2D) or s is VectorShape or s is Line2D:
		return false
	if s.has_meta("shape_type") and String(s.get_meta("shape_type")).begins_with("text_"):
		return false
	return s is Sprite2D or String(s.get_meta("shape_type", "")) == "group" \
		or (not s.has_meta("shape_type") and s.get_child_count() > 0 and not ("artboard_size" in s))

## Crea / actualiza / quita las sombras de `s` según su meta "effects".
## El resto de efectos (superposiciones, relieve…) los dibuja el pase de filtros
## (group_look.gd); entonces también la sombra y el contorno, sin repetirlos.
static func sync(s: Node) -> void:
	if not is_instance_valid(s) or not handles(s):
		return
	load("res://script_gdscript/shapes/filter_fx.gd").sync(s)   # llama a sync_own

static func sync_own(s: Node) -> void:
	if not is_instance_valid(s) or not handles(s):
		return
	var node = s.get_node_or_null(NAME)
	if shadows_of(s).is_empty() or not load("res://script_gdscript/shapes/group_look.gd").effects(s).is_empty():
		if node:
			node.teardown()
			s.remove_child(node)
			node.queue_free()
		return
	if node == null:
		node = load("res://script_gdscript/shapes/layer_fx.gd").new()
		node.name = NAME
		node.shape = s
		s.add_child(node)
	node.shape = s
	node.refresh(true)

static func shadows_of(s: Node) -> Array:
	var raw = s.get_meta("effects", []) if s.has_meta("effects") else []
	var out: Array = []
	if raw is Array:
		for fx in FxLight.migrate_list(raw):
			if fx is Dictionary and bool(fx.get("enabled", true)) \
					and FxLight.canonical(String(fx.get("type", ""))) in ["drop_shadow", "outline"] \
					and not (FxLight.canonical(String(fx["type"])) == "outline" and float(fx.get("width", 2.0)) < 0.01):
				out.append(fx)
	return out

# ── ciclo ───────────────────────────────────────────────────────────────────
func _ready() -> void:
	if shape == null:
		shape = get_parent() as Node2D
	refresh(true)

func _process(_dt: float) -> void:
	refresh(false)

func _exit_tree() -> void:
	teardown()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		teardown()

func teardown() -> void:
	for r in _items + _roots:
		if r.is_valid():
			RenderingServer.free_rid(r)
	_items.clear()
	_roots.clear()
	_sig = ""
	_geom_sig = 0

func refresh(force: bool) -> void:
	if not is_instance_valid(shape) or not shape.is_inside_tree():
		return
	var fx := shadows_of(shape)
	var sig := var_to_str(fx)
	var z := shape.get_global_transform_with_canvas().get_scale().x
	var parts: Array = []
	_collect(shape, Transform2D.IDENTITY, parts, true, true)
	var gsig := hash(parts.map(func(p: Array) -> String: return "%d|%s|%s" % [p[0], p[1], p[3]]))
	var zoom_jump := _zoom > 0.0 and absf(z / _zoom - 1.0) > 0.2 and sig.contains("utline")
	if not force and sig == _sig and gsig == _geom_sig and not zoom_jump:
		if not is_equal_approx(z, _zoom):
			_zoom = z
			_update_radius(fx)
		return
	_zoom = z
	parts = []
	_collect(shape, Transform2D.IDENTITY, parts, true)
	_rebuild(fx, parts)
	_sig = sig
	_geom_sig = gsig

# ── silueta ─────────────────────────────────────────────────────────────────
## Piezas de la silueta en espacio de `shape`: [tipo, transform, datos, firma].
## tipo 0 = polígonos, 1 = textura (por su alfa), 2 = polilínea, 3 = texto (su
## etiqueta), 4 = letras de un texto en curva o de su volumen 3D:
## [letras, pasos (Transform2D)], 5 = pasos de una fusión en un solo objeto
## (blend_steps_view.gd: se dibuja su propia silueta). En 3 y 4 la firma es la de las LETRAS: los
## pasos, su escala y su color no la cambian y la malla se aprovecha.
## `sig_only`: para saber si algo cambió (cada fotograma) no hace falta calcular
## las letras de los textos en curva ni las de los 60 pasos de un volumen.
func _collect(n: Node, xf: Transform2D, out: Array, is_root: bool, sig_only := false) -> void:
	if not is_root:
		if not (n is CanvasItem) or not (n as CanvasItem).visible:
			return
		if n is Node2D:
			xf = xf * (n as Node2D).transform
	if n is Sprite2D and (n as Sprite2D).texture:
		var sp := n as Sprite2D
		out.append([1, xf, [sp.texture, sp.get_rect()], "%s%s" % [sp.texture.get_rid(), sp.get_rect()]])
	elif n.has_method("has_shape_fx") and n.has_shape_fx():
		# efectos de forma (propios o del grupo): la forma RESULTANTE
		var fpolys: Array = _PathFxL.effective_geometry(n)
		out.append([0, xf, fpolys, "fx%d" % hash(fpolys)])
	elif n is VectorShape:
		var polys: Array = (n as VectorShape).get_evaluated_geometry()
		out.append([0, xf, polys, "%d|%.3f" % [hash(polys), _half_stroke(n)], _half_stroke(n)])
	elif n.has_method("step_node"):   # muchos pasos de una Fusión en un objeto
		if n.step_count() > 0:
			out.append([5, xf, n, "bv%d" % n.data()["stamp"], 0.0])
	elif n is Path2D and n.has_method("get_evaluated_geometry"):
		# trazados (antes no entraban en la silueta de la sombra del grupo)
		var ppolys: Array = n.get_evaluated_geometry()
		if bool(n.get("closed")):
			# (la firma llevaba solo cuántos puntos hay: dos trazados distintos con
			# los mismos puntos compartían el contorno del primero, 2026-12-30)
			out.append([0, xf, ppolys, "p%d|%.2f" % [hash(ppolys), _half_stroke(n)], _half_stroke(n)])
		else:
			for pl in ppolys:
				out.append([2, xf, [pl, maxf(float(n.get("stroke_width")), 1.0)], "pl%d|%s" % [hash(pl), n.get("stroke_width")]])
	elif n is Line2D and n.has_meta(&"_vol_tint"):   # volumen 3D: letras de cada paso
		var vsig := "v%d" % hash([n.get_meta(&"_vol_tint"), (n as Line2D).points, (n as Line2D).width])
		if sig_only:
			out.append([0, xf, [], "%s|%d" % [vsig, _BrushRL.shape_fx_key(n)], 0.0])
			return
		var fc: Line2D = _OBL.vol_face(n)
		if fc:
			var bo: Dictionary = fc.get_meta("brush_obj", {})
			var ls := "l%d" % hash([_BrushRL._obj_hash(bo), (n as Line2D).points, (n as Line2D).width, _BrushRL.shape_fx_key(n)])
			var lets: Array = [] if _MESH_CACHE.has(ls) else _OBL.placed(n, _OBL.pieces_of(bo.get("src", [])), bo.get("params", {})).map(func(o): return o["pts"])
			out.append([4, xf, [lets, (n.get_meta(&"_vol_tint")["steps"] as Array).map(func(st): return st[0])], ls, 0.0])
	elif n is Line2D and n.has_meta("brush_ref"):   # texto en trazado: sus letras
		var lsig := "l%d" % hash([_BrushRL._obj_hash(n.get_meta("brush_obj", {})), (n as Line2D).points, (n as Line2D).width, _BrushRL.shape_fx_key(n)])
		if sig_only:
			out.append([0, xf, [], lsig, 0.0])
			if int(n.clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED:
				return
			for c in n.get_children():
				if c is Node2D:
					_collect(c, xf, out, false, true)
			return
		out.append([4, xf, [[] if _MESH_CACHE.has(lsig) else _OBL.letter_polys(n), [Transform2D.IDENTITY]], lsig, 0.0])
	elif n is Line2D and (n as Line2D).points.size() > 1:
		var ln := n as Line2D
		if _BrushRL.has_fx(ln):
			for ax in _BrushRL.fx_axes(ln):
				out.append([2, xf, [ax, ln.width], "fx%d|%f" % [hash(ax), ln.width]])
		else:
			out.append([2, xf, [ln.points, ln.width], "%d|%f" % [hash(ln.points), ln.width]])
	elif n is Node2D and _TextShapeL.has_shape(n):
		# texto con efectos de forma: sus letras deformadas (espacio del texto)
		var tf = n.get_node_or_null("TextFx")
		var geo = tf._geom() if tf and tf.has_method("_geom") else null
		if geo:
			var tps: Array = geo._get_triangle_polys().map(func(e): return e["poly"])
			out.append([0, xf, tps, "tfx%d%s" % [tps.size(), geo.bounds()]])
		return
	elif n is Node2D and n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text_"):
		var dl = n.get_node_or_null("DisplayLabel")
		if dl and dl.has_method("glyph_shapes"):
			# contornos REALES de las letras (con sus agujeros), en unidades
			# del label: el contorno de grupo se amplía con esquinas redondas
			var txf: Transform2D = xf * dl.get_transform()
			# trazo de las letras: centrado, la mitad sale fuera
			var sx := 0.0
			if dl.has_method("has_stroke") and dl.has_stroke() and dl.stroke_color().a > 0.01:
				# el trazo va en unidades del TEXTO; el label puede estar
				# escalado (letra a 8 px × 11,25): pasar a unidades del label
				sx = dl.stroke_width() * 0.5 / maxf(absf(dl.get_transform().get_scale().x), 0.0001)
			# las letras se piden al dibujar (y se cachean): el label va como dato
			out.append([3, txf, dl, "g%s|%d|%s|%s|%.3f" % [String(n.get_meta("text", "")), dl.get_theme_font_size("font_size"),
				dl.size, String(n.get_meta("font_family", "")), sx], sx])
		return   # sus hijos son del propio texto, no capas
	if n.get_script() == get_script():
		return
	# MÁSCARA: lo de dentro solo se ve dentro de su forma, que ya está puesta.
	# Antes entraba entero: un rectángulo recortado por las letras de un texto
	# salía completo en la sombra y el contorno del grupo, tapando lo de debajo.
	if n is CanvasItem and int((n as CanvasItem).clip_children) != CanvasItem.CLIP_CHILDREN_DISABLED \
			and (n is VectorShape or n is Line2D or n is Path2D or n is Sprite2D):
		return
	for c in n.get_children():
		if c is Node2D and String(c.name) != NAME:
			_collect(c, xf, out, false, sig_only)

func _rebuild(fx: Array, parts: Array) -> void:
	teardown()
	if _sil_mat == null:
		_sil_mat = ShaderMaterial.new()
		_sil_mat.shader = load(SILHOUETTE_SHADER)
	var parent_ci := shape.get_canvas_item()
	_meshes = []
	for p in parts:   # mallas de las letras antes de medir la caja
		if int(p[0]) in [3, 4]:
			_meshes.append(_band_mesh(p))
	var box := _bounds(parts)
	for i in fx.size():
		var e: Dictionary = fx[i]
		var root := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(root, parent_ci)
		RenderingServer.canvas_item_set_draw_behind_parent(root, true)
		RenderingServer.canvas_item_set_draw_index(root, -1 - (fx.size() - i))
		var is_ol := FxLight.canonical(String(e.get("type", ""))) == "outline"
		var blur := 0.0 if is_ol else maxf(0.0, float(e.get("blur", 6.0)))
		var spread := maxf(0.0, float(e.get("width", 2.0))) if is_ol else maxf(0.0, float(e.get("spread", 0.0)))
		var ex := 0.0
		for pp in parts:
			if (pp as Array).size() > 4:
				ex = maxf(ex, float(pp[4]))
		var margin := (blur * 1.6 + spread + ex + 4.0) * maxf(1.0, _zoom)
		var off := Vector2.ZERO if is_ol else Vector2(float(e.get("offset_x", 4.0)), float(e.get("offset_y", 4.0)))
		RenderingServer.canvas_item_set_transform(root, Transform2D(0.0, off))
		if i >= _mats.size():
			var m := ShaderMaterial.new()
			m.shader = load(BLUR_SHADER)
			_mats.append(m)
		var ink := Color.WHITE
		if is_ol:
			# CONTORNO: color sólido dibujado tal cual, sin sombreado que lea
			# la pantalla (anidado en un grupo con FILTRO teñía todo el fondo).
			# Semitransparente: capa sin sombreado para que los solapes no
			# oscurezcan.
			var oc := _col(e.get("color"), Color(0, 0, 0, 1))
			ink = Color(oc.r, oc.g, oc.b, 1.0)
			if oc.a < 0.999:
				RenderingServer.canvas_item_set_canvas_group_mode(root, RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT, margin, true, margin, false)
				RenderingServer.canvas_item_set_modulate(root, Color(1, 1, 1, oc.a))
		else:
			RenderingServer.canvas_item_set_canvas_group_mode(root, RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT, margin, true, margin, true)
			var mat := _mats[i]
			mat.set_shader_parameter("u_use_tint", true)
			mat.set_shader_parameter("u_type", 0)
			mat.set_shader_parameter("u_tint", _col(e.get("color"), Color(0, 0, 0, 0.4)))
			RenderingServer.canvas_item_set_material(root, mat.get_rid())
		_roots.append(root)
		if i >= _grow_mats.size():
			var gm := ShaderMaterial.new()
			gm.shader = load(GROW_SHADER)
			_grow_mats.append(gm)
		_grow_mats[i].set_shader_parameter("u_ink", ink)
		# extensión (spread): silueta engordada con un trazo del grosor pedido
		for p in parts:
			var it := RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(it, root)
			RenderingServer.canvas_item_set_transform(it, p[1])
			if int(p[0]) == 5:
				_meshes.append(p[2].silhouette(it, spread / maxf((p[1] as Transform2D).get_scale().x, 0.0001), ink))
			elif int(p[0]) >= 3:
				RenderingServer.canvas_item_set_material(it, _grow_mats[i].get_rid())
				_draw_letters(it, p, spread)
			else:
				_draw_part(it, p, spread, ink)
			_items.append(it)
		if box.has_area() and not is_ol:
			# área mínima del grupo: que el desenfoque no se recorte en el borde
			var pad := RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(pad, root)
			RenderingServer.canvas_item_add_rect(pad, box.grow(margin), Color(1, 1, 1, 0))
			_items.append(pad)
	_update_radius(fx)

# ── letras engordadas en la GPU ─────────────────────────────────────────────
## Malla del contorno de unas letras, una por forma. Cada borde lleva una banda
## (y un abanico en cada esquina: redonda) que el sombreador ensancha lo que haga
## falta. Antes se recalculaban TODAS las letras en cada paso de la fusión 3D y en
## cada cambio (24 pasos × 36 contornos): 320 ms por movimiento del ratón.
static var _MESH_CACHE := {}   # firma → [malla, caja]

static func _band_mesh(p: Array) -> Array:
	var key := String(p[3])
	if _MESH_CACHE.has(key):
		return _MESH_CACHE[key]
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var ix := PackedInt32Array()
	var parts: Array = []
	var ids := PackedInt64Array()
	for g in ((p[2] as Node).glyph_shapes() if int(p[0]) == 3 else p[2][0]):
		var b: Array
		if g is PackedVector2Array:   # letra de un texto en curva
			if g.size() < 3:
				continue
			b = _placed_band(g)
		else:
			b = _band(g)
		var o := v.size()
		v.append_array(b[0])
		uv.append_array(b[1])
		parts.append([o, b[2], b[3]])
		ids.append(b[4])
	# colores y triángulos: los mismos mientras sean las mismas letras
	var jk := hash(ids)
	if _JOINED.has(jk) and _JOINED[jk][0] == ids:
		c = _JOINED[jk][1]
		ix = _JOINED[jk][2]
	else:
		for q in parts:
			c.append_array(q[1])
			for t in q[2]:
				ix.append(q[0] + t)
		if _JOINED.size() > 64:
			_JOINED.clear()
		_JOINED[jk] = [ids, c, ix]
	var am: ArrayMesh = null
	var box := Rect2()
	if not v.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = ix
		am = ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var ab := am.get_aabb()
		box = Rect2(ab.position.x, ab.position.y, ab.size.x, ab.size.y)
	if _MESH_CACHE.size() > 64:
		_MESH_CACHE.clear()   # las que se ven siguen vivas en _meshes
	_MESH_CACHE[key] = [am, box]
	return _MESH_CACHE[key]

## Banda de una letra ya calculada, puesta en su sitio. Al cambiar la curva las
## letras solo se mueven y giran: calcularlas otra vez costaba 13 ms por paso.
static var _band_n := 0
static var _JOINED := {}   # letras en orden → [cuáles, colores, triángulos]
static var _BANDS := {}   # firma de la forma → [contorno, banda]

static func _placed_band(q: PackedVector2Array) -> Array:
	# firma que no depende del sitio ni del giro: distancias al primer punto
	var n := q.size()
	var far := 1
	for i in range(2, n, maxi(1, n / 24)):
		if q[i].distance_squared_to(q[0]) > q[far].distance_squared_to(q[0]):
			far = i
	var len := q[0].distance_to(q[far])
	var k := hash([n, far, snappedf(len, 0.05), snappedf(q[n / 2].distance_to(q[0]), 0.05), snappedf(q[n / 3].distance_to(q[far]), 0.05)])
	var e: Array = _BANDS.get(k, [])
	if not e.is_empty() and len > 0.001:
		var a: PackedVector2Array = e[0]
		if a.size() == n:
			var t := Transform2D((q[far] - q[0]).angle() - (a[far] - a[0]).angle(), Vector2.ZERO)
			t.origin = q[0] - t.basis_xform(a[0])
			var same := true   # comprobado: es la misma letra
			var at := t * a
			for i in range(0, n, maxi(1, n / 16)):
				if at[i].distance_squared_to(q[i]) > 0.0025:
					same = false
					break
			if same:
				var b: Array = e[1]
				return [t * (b[0] as PackedVector2Array), Transform2D(t.x, t.y, Vector2.ZERO) * (b[1] as PackedVector2Array), b[2], b[3], b[4]]
	var nb := _band([q])
	if _BANDS.size() > 512:
		_BANDS.clear()
	_BANDS[k] = [q, nb]
	return nb

## Una letra (contornos: el primero y sus huecos) → [puntos, hacia dónde crecen,
## papel de cada punto, triángulos].
static func _band(g: Array) -> Array:
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var ix := PackedInt32Array()
	var core := Color(0, 0, 0, 1)      # la letra
	var rim := Color(1, 0, 0, 1)       # crece
	var soft := Color(1, 1, 0, 0)      # crece y se desvanece
	var trio := PackedColorArray([core, rim, soft])
	var six := trio + trio
	for poly_v in (_dilate(g, 0.0) if (g as Array).size() > 1 else g):
		var poly: PackedVector2Array = poly_v
		if poly.size() < 3:
			continue
		var tri := Geometry2D.triangulate_polygon(poly)
		if tri.is_empty():
			var fixp := Geometry2D.offset_polygon(poly, 0.01)
			if not fixp.is_empty():
				poly = fixp[0]
				tri = Geometry2D.triangulate_polygon(poly)
		var b0 := v.size()
		for t in tri:
			ix.append(b0 + t)
		v.append_array(poly)
		var z := PackedVector2Array()
		z.resize(poly.size())
		uv.append_array(z)
		var cc := PackedColorArray()
		cc.resize(poly.size())
		cc.fill(core)
		c.append_array(cc)
	# un solo contorno: basta hacia fuera; con huecos, a los dos lados (lo de
	# dentro ya está lleno y el hueco se cierra como debe)
	for ring_v in g:
		var ring := PackedVector2Array()
		for q in ring_v:
			if ring.is_empty() or q.distance_squared_to(ring[-1]) > 1e-8:
				ring.append(q)
		while ring.size() > 1 and ring[0].distance_squared_to(ring[-1]) <= 1e-8:
			ring.remove_at(ring.size() - 1)
		var n := ring.size()
		if n < 3:
			continue
		var sides: Array = [-1.0, 1.0] if (g as Array).size() > 1 else [1.0 if _area(ring) > 0.0 else -1.0]
		for sd: float in sides:
			var prev: Vector2 = (ring[0] - ring[n - 1]).normalized()
			for i in n:
				var a := ring[i]
				var b := ring[(i + 1) % n]
				var d := (b - a).normalized()
				var nr := Vector2(d.y, -d.x) * sd
				var o := v.size()
				v.append_array([a, a, a, b, b, b])
				uv.append_array([Vector2.ZERO, nr, nr, Vector2.ZERO, nr, nr])
				c.append_array(six)
				ix.append_array([o, o + 1, o + 4, o, o + 4, o + 3, o + 1, o + 2, o + 5, o + 1, o + 5, o + 4])
				var turn := prev.angle_to(d)
				if turn * sd > 0.001:   # esquina hacia fuera: redonda
					var k := ceili(absf(turn) / 0.35)
					var n0 := Vector2(prev.y, -prev.x) * sd
					var f := v.size()
					for j in k + 1:
						var nj := n0.rotated(turn * float(j) / float(k))
						v.append_array([a, a, a])
						uv.append_array([Vector2.ZERO, nj, nj])
						c.append_array(trio)
						if j < k:
							var h := f + j * 3
							ix.append_array([h, h + 1, h + 4, h + 1, h + 2, h + 5, h + 1, h + 5, h + 4])
				prev = d
	_band_n += 1
	return [v, uv, c, ix, _band_n]

func _draw_letters(it: RID, p: Array, spread: float) -> void:
	var e := _band_mesh(p)
	if e[0] == null:
		return
	var steps: Array = p[2][1] if int(p[0]) == 4 else [Transform2D.IDENTITY]
	var all := Rect2()
	var base := maxf((p[1] as Transform2D).get_scale().x, 0.0001)
	for i in steps.size():
		var sx: Transform2D = steps[i]
		var psc := base * maxf(sx.get_scale().x, 0.0001)
		var grow := spread / psc + float(p[4])
		var aa := 1.0 / (psc * maxf(_zoom, 0.0001))
		RenderingServer.canvas_item_add_mesh(it, (e[0] as ArrayMesh).get_rid(), sx, Color(grow, aa, 1, 1))
		var bx: Rect2 = sx * (e[1] as Rect2).grow(grow + aa)
		all = bx if i == 0 else all.merge(bx)
	# lo que crece en la GPU no está en la caja de la malla: sin esto se recorta
	RenderingServer.canvas_item_set_custom_rect(it, true, all)

func _draw_part(it: RID, p: Array, spread: float, ink := Color.WHITE) -> void:
	# la extensión va en unidades de la pieza (sus pasos pueden estar escalados)
	var psc := maxf((p[1] as Transform2D).get_scale().x, 0.0001)
	var grow := spread / psc + (float(p[4]) if p.size() > 4 else 0.0)
	if int(p[0]) == 0 and grow > 0.001:
		# silueta ampliada de verdad (esquinas redondas, agujeros encogidos):
		# antes, líneas gruesas por triángulo = picos y manchas. Cacheada:
		# los 24 pasos de una Fusión 3D tienen las MISMAS letras (calcularla
		# 24 veces por fotograma al arrastrar costaba ~115 ms).
		if grow > 0.001:   # grosor en pasos del 2 %: los pasos escalados comparten caché
			grow = exp(round(log(grow) * 50.0) / 50.0)
		var key := "%d|%s|%.4f" % [int(p[0]), p[3], grow]
		var mesh: Array = _DIL_CACHE.get(key, [])
		if not _DIL_CACHE.has(key):
			var glyphs: Array = [p[2]]
			for gl in glyphs:
				for poly_v in _dilate(gl, grow):
					var poly: PackedVector2Array = poly_v
					var tri := Geometry2D.triangulate_polygon(poly)
					if tri.is_empty():
						var fixp: Array = Geometry2D.offset_polygon(poly, 0.01)
						if not fixp.is_empty():
							poly = fixp[0]
						tri = Geometry2D.triangulate_polygon(poly)
					if not tri.is_empty():
						var ring2: PackedVector2Array = poly.duplicate()
						ring2.append(poly[0])
						mesh.append([poly, tri, ring2])
			if _DIL_CACHE.size() > 256:
				_DIL_CACHE.clear()
			_DIL_CACHE[key] = mesh
		var aa := 1.0 / (psc * maxf(_zoom, 0.0001))   # borde suavizado ~1 px de pantalla
		for m in mesh:
			RenderingServer.canvas_item_add_triangle_array(it, m[1], m[0], PackedColorArray([ink]))
			RenderingServer.canvas_item_add_polyline(it, m[2], PackedColorArray([ink]), aa, true)
		return
	match int(p[0]):
		0:
			for poly in p[2]:
				var pts: PackedVector2Array = poly
				if pts.size() < 3:
					continue
				var tri := Geometry2D.triangulate_polygon(pts)
				if tri.is_empty():
					continue
				RenderingServer.canvas_item_add_triangle_array(it, tri, pts, PackedColorArray([ink]))
				if spread > 0.0:
					var ring := pts.duplicate()
					ring.append(pts[0])
					RenderingServer.canvas_item_add_polyline(it, ring, PackedColorArray([ink]), spread * 2.0, true)
		1:
			var tex: Texture2D = p[2][0]
			var r: Rect2 = p[2][1]
			RenderingServer.canvas_item_set_material(it, _sil_mat.get_rid())
			RenderingServer.canvas_item_add_texture_rect(it, r, tex.get_rid())
			if spread > 0.0:
				RenderingServer.canvas_item_add_rect(it, r.grow(spread), Color(1, 1, 1, 0))
		2:
			RenderingServer.canvas_item_add_polyline(it, p[2][0], PackedColorArray([ink]), float(p[2][1]) + spread * 2.0, true)

func _update_radius(fx: Array) -> void:
	for i in mini(fx.size(), _mats.size()):
		var ol := FxLight.canonical(String(fx[i].get("type", ""))) == "outline"
		_mats[i].set_shader_parameter("u_radius", 0.0 if ol else maxf(0.0, float(fx[i].get("blur", 6.0))) * _zoom)

## Caja de todas las piezas en espacio de `shape`.
func _bounds(parts: Array) -> Rect2:
	var pts := PackedVector2Array()
	for p in parts:
		var xf: Transform2D = p[1]
		match int(p[0]):
			0:
				for poly in p[2]:
					for q in poly:
						pts.append(xf * q)
			1:
				var r: Rect2 = p[2][1]
				for q in [r.position, r.end, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y)]:
					pts.append(xf * q)
			2:
				for q in p[2][0]:
					pts.append(xf * q)
			5:
				var vb: Rect2 = xf * (p[2].data()["rect"] as Rect2)
				pts.append_array([vb.position, vb.end])
			4:
				var lb: Rect2 = _band_mesh(p)[1]
				for st: Transform2D in p[2][1]:
					var wb: Rect2 = xf * (st * lb)
					pts.append_array([wb.position, wb.end])
			3:
				var lr := Rect2(Vector2.ZERO, (p[2] as Control).size)
				for q in [lr.position, lr.end, Vector2(lr.end.x, lr.position.y), Vector2(lr.position.x, lr.end.y)]:
					pts.append(xf * q)
	if pts.is_empty():
		return Rect2()
	var box := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		box = box.expand(q)
	return box

## Contornos de UNA pieza (exteriores + agujeros, en cualquier orden y
## sentido) ampliados `r`: exteriores crecen (esquinas redondas), agujeros
## encogen, y se devuelven polígonos SIN agujeros listos para triangular.
static func _dilate(contours: Array, r: float) -> Array:
	var outers: Array = []
	var holes: Array = []
	for i in contours.size():
		var c: PackedVector2Array = contours[i]
		if c.size() < 3:
			continue
		var inside := false
		for j in contours.size():
			if j != i and (contours[j] as PackedVector2Array).size() >= 3 \
					and absf(_area(contours[j])) > absf(_area(c)) \
					and Geometry2D.is_point_in_polygon(c[0], contours[j]):
				inside = not inside   # agujero dentro de agujero = isla
		if inside:
			holes.append(c)
		else:
			outers.append(c)
	var grown: Array = []
	for o in outers:
		grown.append_array(Geometry2D.offset_polygon(o, r, Geometry2D.JOIN_ROUND) if r > 0.001 else [o])
	var shrunk: Array = []
	for h in holes:
		shrunk.append_array(Geometry2D.offset_polygon(h, -r, Geometry2D.JOIN_ROUND) if r > 0.001 else [h])
	var out: Array = []
	for g in grown:
		if Geometry2D.is_polygon_clockwise(g) != Geometry2D.is_polygon_clockwise(grown[0]) and grown.size() > 1:
			continue   # agujero que devuelve el propio offset
		var mine: Array = []
		for h in shrunk:
			if (h as PackedVector2Array).size() >= 3 and Geometry2D.is_point_in_polygon(h[0], g):
				mine.append(h)
		if mine.is_empty():
			out.append(g)
		else:
			out.append_array(_TextShapeL._cut_holes(g, mine))
	return out

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a * 0.5

## Mitad del trazo visible de una figura / trazado (sale fuera del borde).
static func _half_stroke(n: Node) -> float:
	if not ("stroke_width" in n):
		return 0.0
	var c = n.get("stroke_color")
	if c is Color and (c as Color).a <= 0.01:
		return 0.0
	return maxf(0.0, float(n.get("stroke_width"))) * 0.5

static func _col(v, def: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		return Color.from_string(v, def)
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	return def
