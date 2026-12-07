# =============================================================================
# RUTA: res://script_gdscript/tools/width_engine.gd
# MOTOR DE ANCHO DE TRAZO (herramienta de ancho Mayús+W y Mayús+arrastrar
# sobre el trazo con la herramienta de nodos). Vale para TODO lo que tiene
# trazo: trazados Bézier / pluma (VectorPath), figuras cerradas (rectángulo,
# elipse, polígono, estrella… = VectorShape) y trazos de pincel (Line2D).
#
# · El ancho variable es el PERFIL de grosor (stroke_profile.gd): puntos
#   (t, w) a lo largo del trazo, w relativo al grosor general.
# · Arrastrar en cualquier punto del trazo = ancho AHÍ (crea un punto de
#   ancho o mueve el más cercano); relativo a donde se pulsó (sin saltos).
#   Si un punto supera el grosor general, el grosor general sube y el resto
#   se reescala para que su ancho real no cambie.
# · Alt = solo el lado donde está el ratón (ancho asimétrico, «sesgo»).
# · Arrastrar el rombo de un punto (sobre el eje) = moverlo a lo largo.
# · Doble clic en un punto = quitarlo.
# · Un solo paso de deshacer por gesto (perfil + grosor + sesgo).
# =============================================================================
extends RefCounted

const SP = preload("res://script_gdscript/shapes/stroke_profile.gd")
const SG = preload("res://script_gdscript/shapes/stroke_geom.gd")
const BR = preload("res://script_gdscript/shapes/brush_stroke_render.gd")

## Distancias de agarre en píxeles de PANTALLA.
const PICK_PX := 10.0        # hasta el borde del trazo
const POINT_PX := 9.0        # a lo largo, para tomar un punto existente
const AXIS_PX := 4.5         # sobre el eje, para MOVER un punto
const MAX_POINTS := 64

var canvas: Node2D
# ── estado del gesto ──
var active := false
var mode := ""               # "width" | "move"
var shape: Node2D = null
var _alt := false
var _idx := -1               # punto del perfil que se edita
var _t0 := 0.0
var _d0 := 0.0               # distancia al eje al pulsar (unidades locales)
var _side := 1.0             # lado del ratón (+1 normal, -1 contrario)
var _snap := {}              # prop → {figura: valor de antes}
var _abs0 := PackedFloat32Array()   # ancho absoluto de cada punto al pulsar
var _ts0 := PackedFloat32Array()
var _bias0 := PackedFloat32Array()  # sesgo de cada punto al pulsar
var _sw0 := 1.0
# ── vista ──
var hover := {}              # {shape, t, pos, nrm, half_l, half_r} bajo el ratón
var hint := ""

func _init(cv: Node2D) -> void:
	canvas = cv

func _ic() -> Node:
	return canvas.get_node_or_null("/root/InspectorCore")

func _zoom() -> float:
	return maxf(canvas.get_canvas_transform().get_scale().x, 0.0001)

# ═════════════════════════════ GEOMETRÍA ═════════════════════════════

static func supports(n) -> bool:
	if not (n is Node2D) or not is_instance_valid(n) or n.has_meta("table"):
		return false
	if n is Line2D:
		return not n.has_meta("brush_ref") and String(n.get_meta("brush_style", "")) != "object"
	if n is VectorPath or n is VectorShape:
		return "stroke_width" in n and "stroke_profile" in n
	return false

## Eje del trazo tal como lo mide su render: {pts (local), closed}.
static func axis(n: Node2D) -> Dictionary:
	if n is Line2D:
		var ax: Array = BR.centerline(n)
		return {"pts": ax[0], "closed": false}
	if n is VectorPath:
		var vp := n as VectorPath
		if vp.curve == null or vp.curve.point_count < 2:
			return {"pts": PackedVector2Array(), "closed": false}
		if bool(vp.closed):
			return {"pts": VectorPath.closed_points(vp.curve), "closed": true}
		return {"pts": SG.curve_points(vp.curve), "closed": false}
	if n is VectorShape and "shape_mode" in n and String(n.get("shape_mode")) == "arc":
		return {"pts": n.get_effect_points(), "closed": false}   # arco: trazo abierto
	if n is VectorShape:
		var ring: PackedVector2Array = n.get_effect_points()
		if ring.size() >= 2 and not ring[0].is_equal_approx(ring[ring.size() - 1]):
			ring = ring.duplicate()
			ring.append(ring[0])   # como draw_stroke_ring: el tramo de cierre cuenta
		return {"pts": ring, "closed": true}
	return {"pts": PackedVector2Array(), "closed": false}

static func _cum(pts: PackedVector2Array) -> PackedFloat32Array:
	var c := PackedFloat32Array()
	c.resize(pts.size())
	for i in range(1, pts.size()):
		c[i] = c[i - 1] + pts[i].distance_to(pts[i - 1])
	return c

## Punto del eje más cercano a `lp` (local): {t, pos, nrm, dist, side}.
static func project(pts: PackedVector2Array, lp: Vector2) -> Dictionary:
	var n := pts.size()
	if n < 2:
		return {}
	var cum := _cum(pts)
	var total := maxf(cum[n - 1], 0.0001)
	var best := {}
	var bd := INF
	for i in n - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var ab := b - a
		var l2 := ab.length_squared()
		var u := 0.0 if l2 < 1e-12 else clampf((lp - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * u
		var d := q.distance_to(lp)
		if d < bd:
			bd = d
			var tang := ab.normalized() if l2 >= 1e-12 else Vector2.RIGHT
			var nrm := Vector2(-tang.y, tang.x)
			best = {"t": (cum[i] + sqrt(l2) * u) / total, "pos": q, "nrm": nrm, "dist": d,
				"side": 1.0 if (lp - q).dot(nrm) >= 0.0 else -1.0}
	return best

## Punto y normal del eje en `t`.
static func at_t(pts: PackedVector2Array, t: float) -> Dictionary:
	var n := pts.size()
	if n < 2:
		return {}
	var cum := _cum(pts)
	var target := clampf(t, 0.0, 1.0) * cum[n - 1]
	for i in n - 1:
		if cum[i + 1] >= target or i == n - 2:
			var seg := maxf(cum[i + 1] - cum[i], 0.000001)
			var u := clampf((target - cum[i]) / seg, 0.0, 1.0)
			var ab := pts[i + 1] - pts[i]
			var tang := ab.normalized() if ab.length_squared() > 1e-12 else Vector2.RIGHT
			return {"pos": pts[i].lerp(pts[i + 1], u), "nrm": Vector2(-tang.y, tang.x)}
	return {}

static func length_of(pts: PackedVector2Array) -> float:
	var c := _cum(pts)
	return c[c.size() - 1] if c.size() > 0 else 0.0

# ── valores del trazo ──

static func base_width(n: Node2D) -> float:
	if n is Line2D:
		return float((n as Line2D).width)
	return float(n.get("stroke_width"))

## Perfil editable: el guardado o, en un pincel sin perfil, su curva de
## presión muestreada (para no perderla al editar).
static func profile_of(n: Node2D) -> PackedVector2Array:
	if n is Line2D:
		if n.has_meta("stroke_profile"):
			return SP.normalize(n.get_meta("stroke_profile"))
		var wc := (n as Line2D).width_curve
		if wc == null:
			return PackedVector2Array()
		var out := PackedVector2Array()
		var mx := 0.0001
		for k in 17:
			mx = maxf(mx, wc.sample_baked(k / 16.0))
		for k in 17:
			var t := k / 16.0
			out.append(Vector2(t, clampf(wc.sample_baked(t) / mx, 0.0, 1.0)))
		return out
	return SP.normalize(n.get("stroke_profile"))

## PUNTOS EDITABLES del perfil: un pincel guarda su PRESIÓN como perfil de
## cientos de puntos; mostrarlos todos tapaba el trazo y no se podía editar.
## Se simplifica (Ramer-Douglas-Peucker, error ≤ 3 % del ancho, como mucho
## MAX_EDIT puntos, extremos siempre) y se guarda en caché.
const MAX_EDIT := 8
const EDIT_TOL := 0.06
static var _edit_cache := {}

static func edit_points(n: Node2D) -> PackedVector2Array:
	var prof := profile_of(n)
	if prof.size() <= MAX_EDIT:
		return prof
	var key := hash(prof)
	if _edit_cache.has(key):
		return _edit_cache[key]
	var tol := EDIT_TOL
	var out := simplify(prof, tol)
	while out.size() > MAX_EDIT and tol < 0.5:
		tol *= 1.5
		out = simplify(prof, tol)
	if _edit_cache.size() > 64:
		_edit_cache.clear()
	_edit_cache[key] = out
	return out

## Ramer-Douglas-Peucker sobre los puntos (t, w) del perfil.
static func simplify(p: PackedVector2Array, tol: float) -> PackedVector2Array:
	var n := p.size()
	if n <= 2:
		return p
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var stack: Array = [[0, n - 1]]
	while not stack.is_empty():
		var seg: Array = stack.pop_back()
		var a: int = seg[0]
		var b: int = seg[1]
		var best := -1
		var bd := tol
		for i in range(a + 1, b):
			var u := (p[i].x - p[a].x) / maxf(p[b].x - p[a].x, 0.000001)
			var d := absf(p[i].y - lerpf(p[a].y, p[b].y, u))
			if d > bd:
				bd = d
				best = i
		if best >= 0:
			keep[best] = 1
			stack.append([a, best])
			stack.append([best, b])
	var out := PackedVector2Array()
	for i in n:
		if keep[i]:
			out.append(p[i])
	return out

## Puntos que se DIBUJAN: un pincel recién dibujado lleva su PRESIÓN como
## perfil; no son puntos del usuario y no se ven hasta que él edite el ancho
## (pedido del usuario: «no aparece nada hasta que yo cree una línea»).
static func shown_points(n: Node2D) -> PackedVector2Array:
	if n is Line2D and not n.has_meta("width_edited"):
		return PackedVector2Array()
	return edit_points(n)

static func bias_of(n: Node2D) -> PackedVector2Array:
	if n is Line2D:
		return SP.normalize_bias(n.get_meta("stroke_bias", PackedVector2Array()))
	return SP.normalize_bias(n.get("stroke_bias")) if "stroke_bias" in n else PackedVector2Array()

## Medio ancho a la izquierda (lado de la normal) y a la derecha en `t`.
static func halves(n: Node2D, t: float) -> Vector2:
	var prof := profile_of(n)
	var h := base_width(n) * 0.5 * (SP.sample(prof, t) if prof.size() >= 2 else 1.0)
	var b := SP.sample_bias(bias_of(n), t)
	return Vector2(h * (1.0 + b), h * (1.0 - b))

# ═════════════════════════════ BÚSQUEDA ═════════════════════════════

## Trazo editable bajo el punto global `gm`: primero los de `prefer`
## (selección), luego cualquiera de las mesas de trabajo (el más alto).
func pick(gm: Vector2, prefer: Array = [], only_prefer := false) -> Dictionary:
	var k := 1.0 / _zoom()
	for n in prefer:
		var h := _hit(n, gm, k)
		if not h.is_empty():
			return h
	if only_prefer:
		return {}
	var mgr := ArtboardManager.find(canvas.get_tree()) if canvas.is_inside_tree() else null
	var abs_list: Array = mgr.all_artboards() if mgr else []
	for ab in abs_list:
		if not is_instance_valid(ab) or not (ab as Node2D).visible:
			continue
		var cands: Array = (ab as Node).find_children("*", "", true, false)
		for i in range(cands.size() - 1, -1, -1):
			var n = cands[i]
			if not supports(n) or not (n as CanvasItem).is_visible_in_tree():
				continue
			var h := _hit(n, gm, k)
			if not h.is_empty():
				return h
	return {}

func _hit(n, gm: Vector2, k: float) -> Dictionary:
	if not supports(n):
		return {}
	var ax := axis(n)
	var pts: PackedVector2Array = ax["pts"]
	if pts.size() < 2:
		return {}
	var nd := n as Node2D
	var lp := nd.to_local(gm)
	var sc := maxf(nd.global_transform.get_scale().abs().x, 0.0001)
	var pr := project(pts, lp)
	if pr.is_empty():
		return {}
	var hv := halves(nd, float(pr["t"]))
	var reach: float = (hv.x if float(pr["side"]) > 0.0 else hv.y) + PICK_PX * k / sc
	if float(pr["dist"]) > maxf(reach, PICK_PX * k / sc):
		return {}
	return {"shape": nd, "t": float(pr["t"]), "pos": pr["pos"], "nrm": pr["nrm"], "dist": float(pr["dist"]),
		"side": float(pr["side"]), "pts": pts, "closed": bool(ax["closed"]), "half": hv}

## Índice del punto de perfil cerca de `t` (a POINT_PX de pantalla) o -1.
func near_point(n: Node2D, pts: PackedVector2Array, t: float) -> int:
	var prof := edit_points(n)
	if prof.size() < 2:
		return -1
	var sc := maxf(n.global_transform.get_scale().abs().x, 0.0001)
	var dt := POINT_PX / (_zoom() * sc * maxf(length_of(pts), 0.0001))
	var best := -1
	var bd := dt
	for i in prof.size():
		var d := absf(prof[i].x - t)
		if d <= bd:
			bd = d
			best = i
	return best

# ═════════════════════════════ GESTO ═════════════════════════════

## Empieza un gesto en el punto global `gm` (true = había trazo debajo).
func begin(gm: Vector2, alt: bool, prefer: Array = [], only_prefer := false, double_click := false) -> bool:
	var h := pick(gm, prefer, only_prefer)
	if h.is_empty():
		return false
	var n: Node2D = h["shape"]
	var pts: PackedVector2Array = h["pts"]
	var t: float = h["t"]
	var near := near_point(n, pts, t)
	if double_click:
		if near >= 0:
			_remove_point(n, near)
			return true
		return false
	shape = n
	_alt = alt
	_snapshot(n)
	var prof := edit_points(n)
	var bias := bias_of(n)
	var closed: bool = h["closed"]
	# puntos de trabajo: los del perfil (o los extremos si es uniforme)
	if prof.size() < 2:
		prof = PackedVector2Array([Vector2(0, 1), Vector2(1, 1)])
	_sw0 = maxf(base_width(n), 0.01)
	_ts0 = PackedFloat32Array()
	_abs0 = PackedFloat32Array()
	_bias0 = PackedFloat32Array()
	for q in prof:
		_ts0.append(q.x)
		_abs0.append(q.y * _sw0)
		_bias0.append(SP.sample_bias(bias, q.x))
	var on_axis: bool = float(h["dist"]) * _zoom() * maxf(n.global_transform.get_scale().abs().x, 0.0001) <= AXIS_PX
	if near >= 0 and on_axis and near != 0 and near != _ts0.size() - 1:
		mode = "move"
		_idx = near
	else:
		mode = "width"
		if near >= 0:
			_idx = near
		else:
			_idx = _insert(t, closed)
	_t0 = _ts0[_idx]
	_d0 = float(h["dist"])
	_side = float(h["side"])
	active = true
	return true

## Inserta un punto en t (con el ancho y sesgo que ya hay ahí); devuelve su índice.
func _insert(t: float, _closed: bool) -> int:
	var prof := PackedVector2Array()
	for i in _ts0.size():
		prof.append(Vector2(_ts0[i], _abs0[i] / _sw0))
	var w := SP.sample(prof, t)
	var b := 0.0
	var bp := PackedVector2Array()
	for i in _ts0.size():
		bp.append(Vector2(_ts0[i], _bias0[i]))
	b = SP.sample_bias(bp, t)
	var at := _ts0.size()
	for i in _ts0.size():
		if _ts0[i] > t:
			at = i
			break
	_ts0.insert(at, t)
	_abs0.insert(at, w * _sw0)
	_bias0.insert(at, b)
	return at

func _snapshot(n: Node2D) -> void:
	var ic := _ic()
	_snap = {}
	for p in ["stroke_profile", "stroke_width", "stroke_bias"]:
		_snap[p] = {n: ic._read(n, p) if ic else null}

## Arrastre al punto global `gm`.
func update(gm: Vector2) -> void:
	if not active or not is_instance_valid(shape):
		return
	var ax := axis(shape)
	var pts: PackedVector2Array = ax["pts"]
	var closed: bool = ax["closed"]
	var lp := shape.to_local(gm)
	var ts := _ts0.duplicate()
	var absw := _abs0.duplicate()
	var bs := _bias0.duplicate()
	if mode == "move":
		var pr := project(pts, lp)
		if pr.is_empty():
			return
		# entre sus vecinos (no se cruzan)
		var lo := ts[_idx - 1] + 0.002
		var hi := ts[_idx + 1] - 0.002
		ts[_idx] = clampf(float(pr["t"]), lo, hi)
	else:
		var base := at_t(pts, _t0)
		if base.is_empty():
			return
		var d: float = (lp - (base["pos"] as Vector2)).length()
		var h0 := absw[_idx] * 0.5
		var b0 := bs[_idx]
		var left := h0 * (1.0 + b0)
		var right := h0 * (1.0 - b0)
		var delta := d - _d0
		if _alt:
			if _side > 0.0:
				left = maxf(0.0, left + delta)
			else:
				right = maxf(0.0, right + delta)
		else:
			var hn := maxf(0.0, h0 + delta)
			left = hn
			right = hn
		var hsum := left + right
		absw[_idx] = hsum
		bs[_idx] = 0.0 if hsum < 0.0001 else clampf((left - right) / hsum, -1.0, 1.0)
		# trazo cerrado: los extremos 0 y 1 son el mismo sitio
		if closed and absw.size() >= 2:
			if _idx == 0:
				absw[absw.size() - 1] = absw[0]
				bs[bs.size() - 1] = bs[0]
			elif _idx == absw.size() - 1:
				absw[0] = absw[_idx]
				bs[0] = bs[_idx]
	_write(ts, absw, bs)

## Escribe perfil + grosor general + sesgo (en vivo).
func _write(ts: PackedFloat32Array, absw: PackedFloat32Array, bs: PackedFloat32Array) -> void:
	var ic := _ic()
	if ic == null:
		return
	var sw := 0.0001
	for a in absw:
		sw = maxf(sw, a)
	var prof := PackedVector2Array()
	var bias := PackedVector2Array()
	var sym := true
	for i in ts.size():
		prof.append(Vector2(ts[i], clampf(absw[i] / sw, 0.0, 1.0)))
		bias.append(Vector2(ts[i], bs[i]))
		if absf(bs[i]) > 0.001:
			sym = false
	ic._write(shape, "stroke_width", sw)
	ic._write(shape, "stroke_profile", prof)
	ic._write(shape, "stroke_bias", PackedVector2Array() if sym else bias)
	ic.post_write_live(false)
	canvas.queue_redraw()

## Fin del gesto: un solo paso de deshacer.
func end() -> void:
	if not active:
		return
	active = false
	var ic := _ic()
	if ic and ic.has_method("commit_live_multi") and is_instance_valid(shape):
		if shape is Line2D:
			shape.set_meta("width_edited", true)   # desde ahora se ven sus puntos
		ic.commit_live_multi(_snap, tr_label())
	_snap = {}
	canvas.queue_redraw()

func cancel() -> void:
	if not active:
		return
	active = false
	var ic := _ic()
	if ic and is_instance_valid(shape):
		for p in _snap:
			var v = _snap[p].get(shape)
			if v != null:
				ic._write(shape, p, v)
		ic.post_write_live()
	_snap = {}
	canvas.queue_redraw()

static func tr_label() -> String:
	return TranslationServer.translate("Ancho del trazo")

## Quita un punto de ancho (doble clic) con deshacer.
func _remove_point(n: Node2D, idx: int) -> void:
	var prof := edit_points(n)
	if idx < 0 or idx >= prof.size():
		return
	var ic := _ic()
	if ic == null:
		return
	shape = n
	_snapshot(n)
	var bias := bias_of(n)
	var t := prof[idx].x
	prof.remove_at(idx)
	var nb := PackedVector2Array()
	for q in bias:
		if absf(q.x - t) > 0.0005:
			nb.append(q)
	if prof.size() < 2:
		prof = PackedVector2Array()   # sin puntos: uniforme
	ic._write(n, "stroke_profile", prof)
	ic._write(n, "stroke_bias", nb)
	ic.commit_live_multi(_snap, TranslationServer.translate("Quitar punto de ancho"))
	_snap = {}
	canvas.queue_redraw()

# ═════════════════════════════ VISTA ═════════════════════════════

## Actualiza lo que hay bajo el ratón (para dibujar la ayuda).
func update_hover(gm: Vector2, prefer: Array = [], only_prefer := false) -> bool:
	var h := pick(gm, prefer, only_prefer) if not active else {}
	var changed: bool = (h.get("shape") != hover.get("shape")) or (h.has("t") != hover.has("t")) \
		or (h.has("t") and absf(float(h["t"]) - float(hover.get("t", -1.0))) > 0.0005)
	hover = h
	if changed:
		canvas.queue_redraw()
	return not h.is_empty()

## Dibuja los puntos de ancho del trazo activo / bajo el ratón y el aviso.
func draw(c: CanvasItem, mouse_gm: Vector2 = Vector2.INF) -> void:
	var n: Node2D = shape if active and is_instance_valid(shape) else (hover.get("shape") as Node2D if not hover.is_empty() else null)
	if n == null or not is_instance_valid(n):
		return
	var k := 1.0 / _zoom()
	var ax := axis(n)
	var pts: PackedVector2Array = ax["pts"]
	if pts.size() < 2:
		return
	var acc := Color(0.15, 0.55, 1.0)
	var xf := n.global_transform
	var prof := shown_points(n)
	# puntos de ancho existentes: línea de borde a borde + rombo en el eje
	for q in prof:
		var a := at_t(pts, q.x)
		if a.is_empty():
			continue
		var hv := halves(n, q.x)
		var p0 := xf * (a["pos"] as Vector2)
		var pl := xf * ((a["pos"] as Vector2) + (a["nrm"] as Vector2) * hv.x)
		var pr := xf * ((a["pos"] as Vector2) - (a["nrm"] as Vector2) * hv.y)
		c.draw_line(pl, pr, acc, 1.2 * k)
		c.draw_circle(pl, 3.0 * k, Color.WHITE)
		c.draw_arc(pl, 3.0 * k, 0, TAU, 12, acc, 1.2 * k)
		c.draw_circle(pr, 3.0 * k, Color.WHITE)
		c.draw_arc(pr, 3.0 * k, 0, TAU, 12, acc, 1.2 * k)
		var s := 3.5 * k
		c.draw_colored_polygon(PackedVector2Array([p0 + Vector2(0, -s), p0 + Vector2(s, 0), p0 + Vector2(0, s), p0 + Vector2(-s, 0)]), acc)
	# marcador bajo el ratón (dónde se pondría el punto)
	if not active and not hover.is_empty():
		var t: float = hover["t"]
		var a2 := at_t(pts, t)
		if not a2.is_empty():
			var hv2 := halves(n, t)
			var pl2 := xf * ((a2["pos"] as Vector2) + (a2["nrm"] as Vector2) * hv2.x)
			var pr2 := xf * ((a2["pos"] as Vector2) - (a2["nrm"] as Vector2) * hv2.y)
			c.draw_dashed_line(pl2, pr2, acc, 1.0 * k, 3.0 * k)
	# aviso junto al ratón
	if hint != "" and mouse_gm != Vector2.INF:
		var font := ThemeDB.fallback_font
		var fs := 12
		var pos := mouse_gm + Vector2(14, 22) * k
		var sz := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs) * k
		var box := Rect2(pos - Vector2(6, 14) * k, sz + Vector2(12, 8) * k)
		c.draw_rect(box, Color(0.1, 0.1, 0.12, 0.88))
		c.draw_set_transform(pos, 0.0, Vector2(k, k))
		c.draw_string(font, Vector2.ZERO, hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
