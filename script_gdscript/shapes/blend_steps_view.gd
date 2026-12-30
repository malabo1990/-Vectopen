# =============================================================================
# RUTA: res://script_gdscript/shapes/blend_steps_view.gd
# Los pasos de una FUSIÓN en UN SOLO objeto (0.3.3). Antes cada paso era un
# trazado: con 200 o 500 pasos, cada cambio creaba, triangulaba y dibujaba
# cientos de objetos (0,1-1,4 s parados). Aquí la tarjeta gráfica mezcla los
# dos contornos (shaders/blend_steps.gdshader) y el procesador solo escribe
# una fila de datos por paso.
#   · Relleno: una triangulación vale mientras ninguno de sus triángulos se da
#     la vuelta; se calcula hasta qué momento (exacto) y se hace otra.
#   · Si un paso se cruza consigo mismo, su relleno va en triángulos sueltos.
#   · Exportar, expandir y las siluetas de los efectos piden los pasos de
#     verdad, uno a uno (step_node).
# Todo lo que necesita va en su meta DATA: una copia del nodo se pinta igual.
# =============================================================================
extends Node2D

const DATA := &"_blend_view"
const SHADER := preload("res://shaders/blend_steps.gdshader")
const FlatFill := preload("res://script_gdscript/shapes/flat_fill.gd")
const ROWS := 7          # t·grosor·opacidad·rampa | base | origen·tipo | relleno | trazo | caja | puntos del degradado
const KEEP_DEV := 0.1    # px: lo que se puede apartar un punto que se quita
const SHARP := 1.75      # rad: giro desde el que una esquina puede acabar cortada
const ROUND := 0.35      # rad: en la silueta, giro desde el que la esquina es un arco

static var _stamps := 0

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func data() -> Dictionary:
	return get_meta(DATA, {})

func step_count() -> int:
	return (data().get("t", PackedFloat32Array()) as PackedFloat32Array).size()

## Paso `i` como figura de verdad (fuera del árbol). null si ya no se puede.
func step_node(i: int) -> Node2D:
	var make: Callable = data().get("make", Callable())
	return make.call(i, get_parent()) if make.is_valid() else null

## Una copia del nodo comparte con el original la imagen de datos y el
## material: en cuanto uno de los dos cambia, necesita los suyos.
func _mine(d: Dictionary) -> bool:
	return int(d.get("owner", 0)) == get_instance_id()

# ── contornos ────────────────────────────────────────────────────────────────
## Geometría compartida de dos contornos emparejados `a` y `b` (alrededor de su
## centro). `fixed`: triángulos [puntos, índices] ya hechos (forma que no cambia).
static func geometry(a: PackedVector2Array, b: PackedVector2Array, closed: bool, with_fill: bool, with_line: bool) -> Dictionary:
	var keep := _simplify(a, b, closed)
	var pa := PackedVector2Array()
	var pb := PackedVector2Array()
	for i in keep:
		pa.append(a[i])
		pb.append(b[i])
	var n := pa.size()
	var raw := PackedFloat32Array()
	raw.resize(n * 4)
	var ra := 0.0
	var rb := 0.0
	for i in n:
		raw[i * 4] = pa[i].x
		raw[i * 4 + 1] = pa[i].y
		raw[i * 4 + 2] = pb[i].x
		raw[i * 4 + 3] = pb[i].y
		ra = maxf(ra, pa[i].length())
		rb = maxf(rb, pb[i].length())
	var geo := {"a": pa, "b": pb, "closed": closed, "fill": with_fill and closed and n >= 3, "line": with_line, "ra": ra, "rb": rb,
		"tex": ImageTexture.create_from_image(Image.create_from_data(n, 1, false, Image.FORMAT_RGBAF, raw.to_byte_array())),
		"spans": [], "line_part": _line_part(pa, pb, closed) if with_line else []}
	return geo

## Quita puntos que no aportan nada en NINGÚN momento de la mezcla: la
## separación de cada punto con la cuerda cambia en línea recta entre A y B, así
## que basta con mirarla en las dos a la vez.
static func _simplify(a: PackedVector2Array, b: PackedVector2Array, closed: bool) -> PackedInt32Array:
	var n := mini(a.size(), b.size())
	var out := PackedInt32Array()
	if n < 8:
		for i in n:
			out.append(i)
		return out
	var use := PackedByteArray()
	use.resize(n + 1)
	use[0] = 1
	use[n if closed else n - 1] = 1
	@warning_ignore("integer_division")
	var todo: Array = [Vector2i(0, n / 2), Vector2i(n / 2, n if closed else n - 1)]
	@warning_ignore("integer_division")
	use[n / 2] = 1
	while not todo.is_empty():
		var seg: Vector2i = todo.pop_back()
		if seg.y - seg.x < 2:
			continue
		var a0 := a[seg.x]
		var b0 := b[seg.x]
		var da := a[seg.y % n] - a0
		var db := b[seg.y % n] - b0
		var len2 := da.length_squared() + db.length_squared()
		var worst := KEEP_DEV * KEEP_DEV
		var at := -1
		for i in range(seg.x + 1, seg.y):
			var va := a[i] - a0
			var vb := b[i] - b0
			var s := clampf((va.dot(da) + vb.dot(db)) / len2, 0.0, 1.0) if len2 > 1e-12 else 0.0
			var d := maxf((va - da * s).length_squared(), (vb - db * s).length_squared())
			if d > worst:
				worst = d
				at = i
		if at >= 0:
			use[at] = 1
			todo.append(Vector2i(seg.x, at))
			todo.append(Vector2i(at, seg.y))
	for i in n:
		if use[i] == 1:
			out.append(i)
	return out

## Vértices e índices de la línea: [vértices (punto, pieza), UV (anterior, siguiente), índices].
## `soft`: para la silueta del grupo, con las esquinas redondas.
static func _line_part(a: PackedVector2Array, b: PackedVector2Array, closed: bool, soft := false) -> Array:
	var n := a.size()
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var arrive := PackedInt32Array()   # primer vértice con el que llega el tramo anterior
	var leave := PackedInt32Array()
	arrive.resize(n)
	leave.resize(n)
	var corners: Array = []
	for i in n:
		var p := (i - 1 + n) % n if closed else maxi(i - 1, 0)
		var q := (i + 1) % n if closed else mini(i + 1, n - 1)
		var sharp := false
		if p != i and q != i:
			for t in [0.0, 0.5, 1.0]:
				var c := a[i].lerp(b[i], t)
				var d0 := c - a[p].lerp(b[p], t)
				var d1 := a[q].lerp(b[q], t) - c
				if absf(d0.angle_to(d1)) > (ROUND if soft else SHARP):
					sharp = true
		arrive[i] = v.size()
		leave[i] = v.size() + (2 if sharp else 0)
		for kind in ([1, 2] if not sharp else ([3, 5, 4, 6, 7, 10, 11, 12, 13, 14, 15, 16] if soft else [3, 5, 4, 6, 7, 8, 9])):
			v.append(Vector2(i, kind))
			uv.append(Vector2(p, q))
		if sharp:
			corners.append(arrive[i] + 4)
	for i in (n if closed else n - 1):
		var s := leave[i]
		var e := arrive[(i + 1) % n]
		idx.append_array([s, s + 1, e, s + 1, e + 1, e])
	for c in corners:
		for f in (6 if soft else 1):
			idx.append_array([c, c + 1 + f, c + 2 + f])
	return [v, uv, idx]

static func mixed(geo: Dictionary, t: float) -> PackedVector2Array:
	var a: PackedVector2Array = geo["a"]
	var b: PackedVector2Array = geo["b"]
	var out := PackedVector2Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = a[i].lerp(b[i], t)
	return out

# ── relleno ──────────────────────────────────────────────────────────────────
## Tramo de la mezcla que contiene `t`: [desde, hasta, malla, contornos sueltos,
## triángulos, malla de la silueta (al pedirla)].
static func _span(geo: Dictionary, t: float) -> Array:
	for s in geo["spans"]:
		if t >= s[0] and t <= s[1]:
			return s
	var out: Array
	if not geo["fill"]:
		out = [-1.0, 2.0, _mesh(geo, PackedInt32Array()), [], PackedInt32Array(), null]
	else:
		var pts := mixed(geo, t)
		var tri := Geometry2D.triangulate_polygon(pts)
		if tri.size() >= 3:
			var r := _valid_range(geo, tri, t)
			out = [r.x, r.y, _mesh(geo, tri), [], tri, null]
		else:   # se cruza consigo mismo: sus trozos, solo para este momento
			out = [t, t, _mesh(geo, PackedInt32Array()), FlatFill.triangulable_polys(pts), PackedInt32Array(), null]
	if (geo["spans"] as Array).size() > 1500:   # contornos que se cruzan: uno por paso
		(geo["spans"] as Array).clear()
	(geo["spans"] as Array).append(out)
	return out

## Hasta dónde vale una triangulación hecha en `t`: el área de cada triángulo es
## una parábola en t; el tramo acaba donde la primera cambia de signo.
static func _valid_range(geo: Dictionary, tri: PackedInt32Array, t: float) -> Vector2:
	var a: PackedVector2Array = geo["a"]
	var b: PackedVector2Array = geo["b"]
	var lo := -1.0
	var hi := 2.0
	var pts := mixed(geo, t)
	var total := 0.0
	for k in range(0, tri.size(), 3):
		total += (pts[tri[k + 1]] - pts[tri[k]]).cross(pts[tri[k + 2]] - pts[tri[k]])
	var sg := 1.0 if total >= 0.0 else -1.0
	var tol := 0.02 + absf(total) * 1e-6
	for k in range(0, tri.size(), 3):
		var i := tri[k]
		var j := tri[k + 1]
		var l := tri[k + 2]
		var u0 := a[j] - a[i]
		var v0 := a[l] - a[i]
		var u1 := b[j] - b[i] - u0
		var v1 := b[l] - b[i] - v0
		var c0 := u0.cross(v0) * sg + tol
		var c1 := (u0.cross(v1) + u1.cross(v0)) * sg
		var c2 := u1.cross(v1) * sg
		if c0 >= 0.0 and c0 + c1 + c2 >= 0.0 and c2 <= 0.0:
			continue   # positiva en los dos extremos y curvada hacia abajo: siempre
		if absf(c2) < 1e-9:
			if absf(c1) > 1e-12:
				var r := -c0 / c1
				if r > t:
					hi = minf(hi, r)
				else:
					lo = maxf(lo, r)
			continue
		var disc := c1 * c1 - 4.0 * c2 * c0
		if disc <= 0.0:
			continue
		var root := sqrt(disc)
		for r in [(-c1 - root) / (2.0 * c2), (-c1 + root) / (2.0 * c2)]:
			if r > t:
				hi = minf(hi, r)
			else:
				lo = maxf(lo, r)
	return Vector2(lo, hi)

static func _mesh(geo: Dictionary, tri: PackedInt32Array, part: Array = geo["line_part"]) -> ArrayMesh:
	var v := PackedVector2Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	if not tri.is_empty():
		for i in (geo["a"] as PackedVector2Array).size():
			v.append(Vector2(i, 0))
			uv.append(Vector2.ZERO)
		idx.append_array(tri)
	if not part.is_empty():
		var base := v.size()
		v.append_array(part[0])
		uv.append_array(part[1])
		for i in (part[2] as PackedInt32Array):
			idx.append(base + i)
	if idx.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

# ── poner los datos ──────────────────────────────────────────────────────────
## `d`: geo · t (mezcla de cada paso) · xf (Transform2D de cada paso) · width ·
## alpha · fill · line (colores) · make · y con degradado: ramp, gtype, gends, boxes.
func set_data(d: Dictionary) -> void:
	var geo: Dictionary = d["geo"]
	var t: PackedFloat32Array = d["t"]
	var n := t.size()
	var xf: Array = d["xf"]
	var width: PackedFloat32Array = d["width"]
	var alpha: PackedFloat32Array = d["alpha"]
	var grad: bool = d.get("ramp") != null
	var raw := PackedFloat32Array()
	raw.resize(n * ROWS * 4)
	var rect := Rect2()
	var w := n * 4
	for i in n:
		var c := i * 4
		var x: Transform2D = xf[i]
		raw[c] = t[i]
		raw[c + 1] = width[i]
		raw[c + 2] = alpha[i]
		raw[c + 3] = t[i]
		var c1 := w + c
		raw[c1] = x.x.x
		raw[c1 + 1] = x.x.y
		raw[c1 + 2] = x.y.x
		raw[c1 + 3] = x.y.y
		var c2 := w * 2 + c
		raw[c2] = x.origin.x
		raw[c2 + 1] = x.origin.y
		var r := lerpf(geo["ra"], geo["rb"], t[i]) * maxf(x.x.length(), x.y.length()) + width[i] * 2.0 + 1.0
		var box := Rect2(x.origin - Vector2(r, r), Vector2(r, r) * 2.0)
		rect = box if i == 0 else rect.merge(box)
	var fill: PackedColorArray = d["fill"]
	var line: PackedColorArray = d["line"]
	for i in n:
		var c3 := w * 3 + i * 4
		var cf := fill[i]
		raw[c3] = cf.r
		raw[c3 + 1] = cf.g
		raw[c3 + 2] = cf.b
		raw[c3 + 3] = cf.a
		var c4 := w * 4 + i * 4
		var cl := line[i]
		raw[c4] = cl.r
		raw[c4 + 1] = cl.g
		raw[c4 + 2] = cl.b
		raw[c4 + 3] = cl.a
	if grad:
		var types: PackedInt32Array = d["gtype"]
		var gends: Array = d["gends"]
		var boxes: Array = d["boxes"]
		for i in n:
			raw[w * 2 + i * 4 + 2] = types[i]
			var bx: Rect2 = boxes[i]
			var c5 := w * 5 + i * 4
			raw[c5] = bx.position.x
			raw[c5 + 1] = bx.position.y
			raw[c5 + 2] = bx.size.x
			raw[c5 + 3] = bx.size.y
			var c6 := w * 6 + i * 4
			var e: Vector4 = gends[i]
			raw[c6] = e.x
			raw[c6 + 1] = e.y
			raw[c6 + 2] = e.z
			raw[c6 + 3] = e.w
	var img := Image.create_from_data(n, ROWS, false, Image.FORMAT_RGBAF, raw.to_byte_array())
	var had := data()
	var tex: ImageTexture = had.get("tex")
	if tex != null and int(had.get("n", 0)) == n and _mine(had):
		tex.update(img)
	else:
		tex = ImageTexture.create_from_image(img)
	var out := d.duplicate()
	out["n"] = n
	out["owner"] = get_instance_id()
	out["tex"] = tex
	out["rect"] = rect
	_stamps += 1
	out["stamp"] = _stamps   # cambia con cada cambio (firma de la silueta)
	if had.get("geo") is Dictionary and is_same(had["geo"], geo) and had.get("t") == t:
		out["runs"] = had["runs"]
	else:
		out["runs"] = _runs(geo, t)
	set_meta(DATA, out)
	queue_redraw()

## Grupos de pasos seguidos que comparten malla: [MultiMesh, contornos sueltos, primer paso, tramo].
static func _runs(geo: Dictionary, t: PackedFloat32Array) -> Array:
	var out: Array = []
	var i := 0
	while i < t.size():
		var s := _span(geo, t[i])
		var j := i + 1
		if (s[3] as Array).is_empty():
			while j < t.size() and t[j] >= s[0] and t[j] <= s[1]:
				j += 1
		out.append([_copies(s[2], i, j - i), s[3], i, s])
		i = j
	return out

## `count` copias de una malla; cada una sabe qué paso es.
static func _copies(mesh: Mesh, first: int, count: int) -> MultiMesh:
	if mesh == null:
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var buf := PackedFloat32Array()
	buf.resize(count * 12)
	for k in count:
		buf[k * 12] = 1.0
		buf[k * 12 + 5] = 1.0
		buf[k * 12 + 8] = float(first + k)
	mm.buffer = buf
	return mm

# ── pintar ───────────────────────────────────────────────────────────────────
func _draw() -> void:
	var d := data()
	if d.is_empty():
		return
	var mat := material as ShaderMaterial
	if mat == null or mat.shader != SHADER or mat.get_meta(&"of", 0) != get_instance_id():
		mat = ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_meta(&"of", get_instance_id())
		material = mat
	mat.set_shader_parameter("geo", d["geo"]["tex"])
	mat.set_shader_parameter("steps", d["tex"])
	mat.set_shader_parameter("has_grad", d.get("ramp") != null)
	if d.get("ramp") != null:
		mat.set_shader_parameter("ramp", d["ramp"])
	_paint(get_canvas_item(), d, d["runs"], d["rect"])

static func _paint(it: RID, d: Dictionary, runs: Array, rect: Rect2) -> void:
	RenderingServer.canvas_item_set_custom_rect(it, true, rect)
	for r in runs:
		var i: int = r[2]
		for poly in r[1]:
			var tri := Geometry2D.triangulate_polygon(poly)
			var uv := PackedVector2Array()
			uv.resize((poly as PackedVector2Array).size())
			uv.fill(Vector2(-(i + 2), 0))
			RenderingServer.canvas_item_add_triangle_array(it, tri, (d["xf"][i] as Transform2D) * (poly as PackedVector2Array), PackedColorArray([Color.WHITE]), uv)
		if r[0] != null:
			RenderingServer.canvas_item_add_multimesh(it, (r[0] as MultiMesh).get_rid())

## Silueta de todos los pasos en `it`, engordada `grow` (contorno y sombra del
## grupo, layer_fx.gd). Devuelve lo que hay que conservar mientras se dibuje.
func silhouette(it: RID, grow: float, ink: Color) -> Array:
	var d := data()
	var geo: Dictionary = d["geo"]
	if not geo.has("round_part"):
		geo["round_part"] = _line_part(geo["a"], geo["b"], geo["closed"], true)
	if not d.has("sil"):
		var runs: Array = []
		for r in d["runs"]:
			var s: Array = r[3]
			if s[5] == null:
				s[5] = _mesh(geo, s[4], geo["round_part"])
			runs.append([_copies(s[5], r[2], (r[0] as MultiMesh).instance_count if r[0] != null else 1), r[1], r[2], s])
		d["sil"] = runs
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("geo", geo["tex"])
	mat.set_shader_parameter("steps", d["tex"])
	mat.set_shader_parameter("silhouette", true)
	mat.set_shader_parameter("grow", grow)
	mat.set_shader_parameter("ink", ink)
	RenderingServer.canvas_item_set_material(it, mat.get_rid())
	_paint(it, d, d["sil"], (d["rect"] as Rect2).grow(grow + 1.0))
	return [mat, d["sil"], d["tex"], geo["tex"]]

# ── consultas ────────────────────────────────────────────────────────────────
## ¿Todo lo que pinta es opaco?
func is_solid() -> bool:
	var d := data()
	for a in d.get("alpha", PackedFloat32Array()):
		if a < 0.998:
			return false
	for k in ["fill", "line"]:
		for c in d.get(k, PackedColorArray()):
			if c.a > 0.002 and c.a < 0.998:
				return false
	return d.get("ramp") == null or (d["ramp"] as ImageTexture).get_image().detect_alpha() == Image.ALPHA_NONE

## Contorno del paso `i` en el espacio de este nodo.
func outline(i: int) -> PackedVector2Array:
	var d := data()
	return (d["xf"][i] as Transform2D) * mixed(d["geo"], d["t"][i])

## ¿El punto (global) toca algún paso? `tol` en px del documento.
func hit(gpos: Vector2, tol: float) -> bool:
	var d := data()
	if d.is_empty():
		return false
	var p := to_local(gpos)
	if not (d["rect"] as Rect2).grow(tol).has_point(p):
		return false
	var geo: Dictionary = d["geo"]
	var t: PackedFloat32Array = d["t"]
	for i in range(t.size() - 1, -1, -1):
		var x: Transform2D = d["xf"][i]
		var half: float = float(d["width"][i]) * 0.5 + tol
		var r := lerpf(geo["ra"], geo["rb"], t[i]) * maxf(x.x.length(), x.y.length()) + half
		if p.distance_squared_to(x.origin) > r * r:
			continue
		var pts := outline(i)
		if geo["fill"] and Geometry2D.is_point_in_polygon(p, pts):
			return true
		for k in (pts.size() if geo["closed"] else pts.size() - 1):
			if Geometry2D.get_closest_point_to_segment(p, pts[k], pts[(k + 1) % pts.size()]).distance_squared_to(p) <= half * half:
				return true
	return false
