extends RefCounted
## Tiradores del TEXTO EN TRAZADO en el lienzo (como Illustrator / Affinity):
## inicio (verde ▶) y final (rojo ■) del tramo que ocupa el texto, y otro (azul)
## en el centro del texto para deslizarlo por el trazado. Se arrastran a lo largo de la curva.
## Al soltar se guarda con deshacer (vía InspectorCore).

const R = preload("res://script_gdscript/shapes/brush_stroke_render.gd")
const OB = preload("res://script_gdscript/shapes/object_brush.gd")
const Badge = preload("res://script_gdscript/tools/move/guide_badge.gd")

const HIT_PX := 24.0           # margen de clic (px de pantalla): fácil de acertar
const SIZE_PX := 15.0
const GAP_PX := 30.0           # ▶ ◀: separación de la curva
const GAP_MID_PX := 60.0       # ◆: más lejos, para no pisarse con ellos
const MID_AT := 0.3            # …y no en el centro: ahí están el lado y la flecha del cuadro
const GAP_DIST_PX := 26.0      # ◆ naranja: por fuera de las letras
const COL_DIST := Badge.DIST

var line: Line2D = null
var drag := ""                 # "start" | "end" | "mid" | ""
var _drag_s0 := 0.0            # última distancia del ratón sobre la curva
var _drag_acc := 0.0           # lo recorrido desde que empezó el arrastre
var _before := {}              # params al empezar (para deshacer)
var hover := ""

## El texto en trazado seleccionado (uno solo), o null.
static func target(selected: Array) -> Line2D:
	if selected.size() != 1:
		return null
	var l = selected[0]
	if not is_instance_valid(l):
		return null
	if l is Line2D and l.has_meta("brush_ref") and l.is_visible_in_tree():
		return l
	return null

static func _params(l: Line2D) -> Dictionary:
	return ((l.get_meta("brush_obj", {}) as Dictionary).get("params", {}) as Dictionary)

## Eje del trazo tal como se dibuja: [pts, half, cum] (en local del Line2D).
static func _axis(l: Line2D) -> Array:
	return R.centerline(l)

## Datos de los tiradores en coordenadas GLOBALES:
## {start: {p, t, n}, end: {...}, mid: {...}, span, range, total}
static func layout(l: Line2D) -> Dictionary:
	var ax := _axis(l)
	var pts: PackedVector2Array = ax[0]
	var half: PackedFloat32Array = ax[1]
	if pts.size() < 2:
		return {}
	var bo: Dictionary = l.get_meta("brush_obj", {})
	var src: Array = OB.from_data(bo.get("src", []))
	var sp: Dictionary = OB.text_span(pts, half, src, bo.get("params", {}))
	if sp.is_empty():
		return {}
	var cum := _cum(pts)
	var xf := l.get_global_transform()
	var rg: Vector2 = sp["range"]
	var tx: Vector2 = sp["text"]
	# "n": hacia el lado CONTRARIO al texto (ahí van los triángulos)
	var pa := _params(l)
	var flip := -1.0 if bool(pa.get("flip", false)) else 1.0
	if bool(pa.get("reverse", false)):
		flip = -flip
	if String(pa.get("valign", "baseline")) == "top":
		flip = -flip
	var tot := float(sp["total"])
	var loop: bool = sp["loop"]
	var on := func(s: float) -> float: return fposmod(s, tot) if loop and (s < 0.0 or s > tot) else clampf(s, 0.0, tot)
	var out := {"span": tx, "range": rg, "total": tot, "loop": loop, "lap": sp["lap"], "fit": sp["fit"], "hidden": sp["hidden"]}
	var out_cap := INF   # forma pequeña: los tiradores no pasan de su centro
	if loop:
		var bb := Rect2(xf * pts[0], Vector2.ZERO)
		for q in pts:
			bb = bb.expand(xf * q)
		out_cap = minf(bb.size.x, bb.size.y)
	for k in [["start", rg.x], ["end", rg.y]]:
		var at := _at(pts, cum, on.call(float(k[1])))
		var p: Vector2 = xf * at[0]
		var t: Vector2 = xf.basis_xform(at[1]).normalized()
		out[k[0]] = {"p": p, "t": t, "n": Vector2(-t.y, t.x) * flip}
	# ◆ lejos de las esquinas y los lados del cuadro de selección
	var vp := l.get_viewport()
	var z := maxf(vp.get_canvas_transform().get_scale().x, 0.0002) if vp else 1.0
	var bx: Rect2 = OB.letters_rect(l)
	var best := -1.0
	for f in ([_mid_f] if _held_mid == l.get_instance_id() else [MID_AT, 0.4, 0.2, 0.55, 0.7]):
		var at := _at(pts, cum, on.call(lerpf(tx.x, tx.y, f)))
		var t: Vector2 = xf.basis_xform(at[1]).normalized()
		var h := {"p": xf * at[0], "t": t, "n": Vector2(-t.y, t.x) * flip}
		if out_cap < INF:
			h["cap"] = out_cap * 0.42
		var hp := _handle_pos(h, "mid", z)
		var free := INF
		for i in 9:
			if i != 4:
				@warning_ignore("integer_division")
				free = minf(free, hp.distance_to(bx.position + bx.size * Vector2(i % 3, i / 3) * 0.5) * z)
		if free > best:
			best = free
			out["mid"] = h
			out["mid_f"] = f
		if free >= 16.0:
			break
	# dirección común de los dos extremos (en una esquina, la media)
	# Distancia entre el texto y el trazado: al final del texto, por fuera
	var sc := maxf(xf.get_scale().x, 0.0001)
	var e_at := _at(pts, cum, on.call(float(sp["anchor"])))
	var e_t: Vector2 = xf.basis_xform(e_at[1]).normalized()
	out["dist"] = {"p": xf * e_at[0], "t": e_t, "n": Vector2(-e_t.y, e_t.x) * flip,
		"shift": float(pa.get("shift", 0.0)), "scale": sc, "h": l.width * sc * float(sp["fit"])}
	out["dist"]["gap"] = _held_gap if _held == l.get_instance_id() else _free_gap(out["dist"], bx, z)
	var tc: Vector2 = ((out["start"]["t"] as Vector2) + (out["end"]["t"] as Vector2)).normalized()
	if tc == Vector2.ZERO:
		tc = out["start"]["t"]
	for k in ["start", "end"]:
		out[k]["sg"] = (1.0 if k == "start" else -1.0) * (1.0 if rg.y - rg.x > tot * 0.5 else -1.0)
		out[k]["other"] = out["end" if k == "start" else "start"]["p"]
		out[k]["tc"] = tc
		out[k]["nc"] = Vector2(-tc.y, tc.x) * flip
		if out_cap < INF:
			out[k]["cap"] = out_cap * 0.18
	return out

## Separación del ◆ naranja: más lejos si caería sobre las flechas roja y verde
## de mover (a distancia 0 las tapaba: se quería mover el texto y se cambiaba su
## distancia). Mientras se arrastra no cambia, para que no salte.
static var _held_mid := 0   # al deslizar, el tirador azul no cambia de letra
static var _mid_f := MID_AT
static var _held := 0
static var _held_gap := 0.0
const ARROW_PX := [12.0, 46.0, 40.0]   # principio y punta (bounding_box.gd) y sitio libre

static func _free_gap(h: Dictionary, bx: Rect2, z: float) -> float:
	var right := Vector2(bx.end.x, bx.get_center().y)
	var down := Vector2(bx.get_center().x, bx.end.y)
	var g := GAP_DIST_PX
	while g < 150.0:
		var p := _handle_pos(h.merged({"gap": g}, true), "dist", z)
		var a := Geometry2D.get_closest_point_to_segment(p, right + Vector2(ARROW_PX[0] / z, 0), right + Vector2(ARROW_PX[1] / z, 0))
		var b := Geometry2D.get_closest_point_to_segment(p, down + Vector2(0, ARROW_PX[0] / z), down + Vector2(0, ARROW_PX[1] / z))
		if minf(p.distance_to(a), p.distance_to(b)) * z >= ARROW_PX[2]:
			break
		g += 6.0
	return g

static func _cum(pts: PackedVector2Array) -> PackedFloat32Array:
	var c := PackedFloat32Array()
	c.resize(pts.size())
	for i in range(1, pts.size()):
		c[i] = c[i - 1] + pts[i].distance_to(pts[i - 1])
	return c

## ¿Cae la distancia `s` sobre las letras (± m)? En un trazado cerrado el texto
## puede cruzar la unión.
static func in_span(lay: Dictionary, s: float, m: float) -> bool:
	var sp: Vector2 = lay["span"]
	for t in ([s, s + lay["total"], s - lay["total"]] if lay["loop"] else [s]):
		if t >= sp.x - m and t <= sp.y + m:
			return true
	return false

## Aviso bajo el texto cuando no cabe entero; un clic cambia entre ajustar el
## tamaño y ocultar lo que sobra. {rect (global), text} o {}.
static func note(l: Line2D, lay: Dictionary, zoom: float) -> Dictionary:
	var txt := ""
	if int(lay["hidden"]) > 0:
		txt = TranslationServer.translate("+%d letras no caben · Ajustar") % int(lay["hidden"])
	elif float(lay["fit"]) < 0.995:
		txt = TranslationServer.translate("Ajustado al %d %%") % int(roundf(float(lay["fit"]) * 100.0))
	else:
		return {}
	var z := maxf(zoom, 0.0002)
	var box: Rect2 = OB.letters_rect(l)
	var sz := ThemeDB.fallback_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12) + Vector2(20, 12)
	return {"text": txt, "rect": Rect2(Vector2(box.get_center().x - sz.x * 0.5 / z, box.end.y + 54.0 / z), sz / z)}

## [punto, tangente] a la distancia s.
static func _at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Array:
	var n := pts.size()
	var j := clampi(cum.bsearch(s) - 1, 0, n - 2)
	var f := clampf((s - cum[j]) / maxf(cum[j + 1] - cum[j], 0.000001), 0.0, 1.0)
	var t := (pts[j + 1] - pts[j]).normalized()
	return [pts[j].lerp(pts[j + 1], f), t if t != Vector2.ZERO else Vector2.RIGHT]

## Distancia a lo largo del trazado del punto del eje más cercano a `gp` (global).
static func project(l: Line2D, gp: Vector2) -> float:
	var pts: PackedVector2Array = _axis(l)[0]
	var cum := _cum(pts)
	var q: Vector2 = l.get_global_transform().affine_inverse() * gp
	var best := INF
	var best_s := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var ab := b - a
		var f := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
		var d := q.distance_squared_to(a + ab * f)
		if d < best:
			best = d
			best_s = cum[i] + ab.length() * f
	return best_s

## Dónde se dibuja cada tirador (global): los triángulos un poco apartados
## de la curva, al lado contrario del texto, para no taparlo.
static func _handle_pos(h: Dictionary, k: String, zoom: float) -> Vector2:
	# ◆ también al lado contrario de las letras: encima de ellas tapaba el
	# arrastre del texto entero.
	var z := maxf(zoom, 0.0002)
	var cap := float(h.get("cap", INF))
	if k == "dist":
		return h["p"] - h["n"] * (maxf(float(h["shift"]) * float(h["scale"]) + float(h["h"]), 0.0) + float(h.get("gap", GAP_DIST_PX)) / z)
	if k == "mid":
		return h["p"] + h["n"] * minf(GAP_MID_PX / z, cap)
	var gap := minf(GAP_PX / z, cap)
	var at: Vector2 = h["p"] + h["n"] * gap
	# Círculo, polígono…: inicio y final son el MISMO punto → uno a cada lado
	# (poco a poco: con un salto, el tirador se escapaba del ratón)
	if h.has("other"):
		# (en una esquina, por la dirección común: por la de cada lado se juntaban)
		var d := (h["other"] as Vector2).distance_to(h["p"]) * z
		var off := Badge.spread(d)
		if off > 0.0:
			var w := clampf(off / Badge.spread(0.0) * 1.5, 0.0, 1.0)
			var nn: Vector2 = (h["n"] as Vector2).lerp(h["nc"], w)
			var tt: Vector2 = (h["t"] as Vector2).lerp(h["tc"], w)
			at = h["p"] + nn.normalized() * gap + tt.normalized() * float(h["sg"]) * off / z
	return at

## Tirador bajo el ratón ("start" | "end" | "mid" | "").
func hit(gp: Vector2, zoom: float) -> String:
	if line == null:
		return ""
	var lay := layout(line)
	if lay.is_empty():
		return ""
	var nt := note(line, lay, zoom)
	if not nt.is_empty() and (nt["rect"] as Rect2).has_point(gp):
		return "fit"
	var best := ""
	var best_d := HIT_PX / zoom
	for k in ["mid", "start", "end", "dist"]:
		var d := gp.distance_to(_handle_pos(lay[k], k, zoom))
		if d <= best_d:
			best_d = d
			best = k
	return best

var _grab := Vector2.ZERO
var _zoom := 1.0
var _last := INF           # último valor del extremo, sin cortar en la unión
var _corr := 0.0

## Extremo (0-1) bajo el ratón: al agarrarlo no salta y, en cuanto se mueve un
## poco, queda justo donde está el ratón. En un trazado cerrado cruza la unión.
func _edge(v0: float, s: float, total: float, gp: Vector2, closed: bool) -> float:
	var v := s / total
	var ref := v0 if _last == INF else _last
	if closed:
		v += roundf(ref - v)
	elif _last != INF and absf(v - ref) > 0.5 and (ref < 0.03 or ref > 0.97):
		v = roundf(ref)   # por el hueco de un arco: se queda en su punta, no brinca a la otra
	if _last == INF:
		_corr = v0 - project(line, _grab) / total
		if closed:
			_corr = wrapf(_corr, -0.5, 0.5)
	_last = v
	return v + _corr * maxf(0.0, 1.0 - gp.distance_to(_grab) * _zoom / 80.0)

var _off := 0.0   # del punto de la curva al tirador, por la normal (se dibuja apartado)

## Distancia en la curva que corresponde a `gp`, contando lo que el tirador está
## apartado AHÍ (la normal gira con la curva: restar siempre lo mismo lo dejaba atrás).
func _along(gp: Vector2, s0: float) -> float:
	if is_zero_approx(_off):
		return project(line, gp)
	var pts: PackedVector2Array = _axis(line)[0]
	var cum := _cum(pts)
	var xf := line.get_global_transform()
	var s := s0
	for i in 6:
		var t: Vector2 = xf.basis_xform(_at(pts, cum, s)[1]).normalized()
		s = project(line, gp - Vector2(-t.y, t.x) * _off)
	return s

## Píxeles de pantalla del ratón al tirador `k`.
func distance_px(k: String, gp: Vector2, zoom: float) -> float:
	var lay := layout(line)
	return gp.distance_to(_handle_pos(lay[k], k, zoom)) * zoom if lay.has(k) else INF

var _dist_n := Vector2.UP     # hacia dónde se aleja el texto
var _dist_k := 1.0

func begin(k: String, gp: Vector2, zoom: float = 1.0) -> void:
	if k == "fit":
		var ic := line.get_node_or_null("/root/InspectorCore")
		if ic:
			ic.apply("path_text_overflow", "fit" if String(_params(line).get("overflow", "fit")) == "hide" else "hide")
		return
	var lay := layout(line)
	_off = 0.0
	if k == "mid" and not lay.is_empty() and not lay["loop"]:
		var t: Vector2 = lay[k]["t"]
		_off = (_handle_pos(lay[k], k, zoom) - (lay[k]["p"] as Vector2)).dot(Vector2(-t.y, t.x))
	drag = k
	_before = _params(line).duplicate(true)
	_drag_s0 = _along(gp, project(line, lay[k]["p"]) if not lay.is_empty() else 0.0)
	_drag_acc = 0.0
	if k == "dist" and not lay.is_empty():
		_dist_n = -(lay["dist"]["n"] as Vector2)
		_dist_k = float(lay["dist"]["scale"])
		_held = line.get_instance_id()
		_held_gap = float(lay["dist"]["gap"])
	if k == "mid" and not lay.is_empty():
		_mid_f = float(lay["mid_f"])
		_held_mid = line.get_instance_id()
	_grab = gp
	_zoom = zoom
	_last = INF

## Arrastre: mueve el tirador a lo largo de la curva (en vivo, sin deshacer).
func update(gp: Vector2) -> void:
	if drag == "" or line == null:
		return
	if drag == "dist":
		var pd := _before.duplicate(true)
		var v := roundf(float(_before.get("shift", 0.0)) + (gp - _grab).dot(_dist_n) / _dist_k)
		pd["shift"] = 0.0 if absf(v) * _dist_k * _zoom < 3.0 else clampf(v, -1000.0, 1000.0)   # imán al trazo
		_set_params(pd)
		return
	var lay := layout_cached()
	var total: float = maxf(float(lay.get("total", 0.0)), 0.0001)
	# Recorrido RELATIVO al punto donde se agarró: el tirador no salta. En un
	# trazado cerrado se puede cruzar la unión entre el final y el inicio.
	var s := _along(gp, _drag_s0)
	var step := s - _drag_s0
	var closed: bool = lay.get("loop", false)
	if closed:
		step = wrapf(step, -total * 0.5, total * 0.5)
	_drag_s0 = s
	_drag_acc += step
	var d := _drag_acc / total
	var prm := _before.duplicate(true)
	var a := float(prm.get("start_at", 0.0))
	var b := float(prm.get("end_at", 1.0))
	if closed:
		# Los tres giran sin tope y cruzan la unión. Sin final puesto (vuelta
		# entera) el inicio gira todo; el final, al pasarse, empuja al inicio.
		var lap: bool = lay.get("lap", false)
		if lap:
			b = a + 1.0
		elif b < a:
			b += 1.0
		match drag:
			"start":
				a = _edge(a, s, total, gp, true)
				if lap:
					b = a + 1.0
				a = minf(a, b - 0.02)
				b = minf(b, a + 1.0)
			"end":
				b = maxf(_edge(b, s, total, gp, true), a + 0.02)
				a = maxf(a, b - 1.0)
			"mid":
				a += d
				b += d
		prm["start_at"] = fposmod(a, 1.0)
		if b - a >= 0.999:
			prm["end_at"] = 1.0   # sin final
		else:   # justo en la unión no: ahí 1 significa «sin final»
			prm["end_at"] = clampf(fposmod(b, 1.0), 0.0015, 0.9985)
		_set_params(prm)
		return
	match drag:
		"start":
			prm["start_at"] = clampf(_edge(a, s, total, gp, closed), 0.0, maxf(b - 0.01, 0.0))
		"end":
			prm["end_at"] = clampf(_edge(b, s, total, gp, closed), minf(a + 0.01, 1.0), 1.0)
		"mid":
			var room := 1.0 - minf(((lay["span"] as Vector2).y - (lay["span"] as Vector2).x) / total, 1.0)
			if b - a >= 0.999 and room > 0.001:
				# sin tramo puesto: se mueve el texto por el sitio que queda libre
				var al := clampf(float(prm.get("align", 0.0)), 0.0, 1.0)
				var at := clampf(room * al + d, 0.0, room)
				if at >= room * al:
					prm["start_at"] = clampf((at - room * al) / maxf(1.0 - al, 0.001), 0.0, room)
				else:
					prm["end_at"] = clampf(1.0 - (room * al - at) / maxf(al, 0.001), 1.0 - room, 1.0)
			elif b >= 0.999 and is_zero_approx(float(prm.get("align", 0.0))):
				prm["start_at"] = clampf(a + d, 0.0, maxf(a, room))
			else:
				# desliza el tramo entero (conserva su largo)
				d = clampf(d, -a, 1.0 - b)
				prm["start_at"] = a + d
				prm["end_at"] = b + d
	_set_params(prm)

var _lay_cache := {}
func layout_cached() -> Dictionary:
	if _lay_cache.is_empty():
		_lay_cache = layout(line)
	return _lay_cache

## Suelta: deja los parámetros y registra deshacer.
func finish() -> void:
	_held = 0
	_held_mid = 0
	if drag == "" or line == null:
		drag = ""
		return
	var after := _params(line).duplicate(true)
	_set_params(_before)
	drag = ""
	_lay_cache = {}
	var ic := line.get_node_or_null("/root/InspectorCore")
	var sel_ok := ic != null and ic.has_method("apply")
	if not sel_ok:
		_set_params(after)
		return
	if not is_equal_approx(float(after.get("shift", 0.0)), float(_before.get("shift", 0.0))):
		ic.apply("path_text_shift", float(after.get("shift", 0.0)))
		return
	var v := Vector2(float(after.get("start_at", 0.0)), float(after.get("end_at", 1.0)))
	var v0 := Vector2(float(_before.get("start_at", 0.0)), float(_before.get("end_at", 1.0)))
	if not v.is_equal_approx(v0):
		ic.apply("path_text_range", v)

func cancel() -> void:
	_held = 0
	_held_mid = 0
	if drag != "" and line != null:
		_set_params(_before)
	drag = ""
	_lay_cache = {}

func _set_params(prm: Dictionary) -> void:
	var bo: Dictionary = (line.get_meta("brush_obj", {}) as Dictionary).duplicate(true)
	bo["params"] = prm
	line.set_meta("brush_obj", bo)
	line.queue_redraw()
	var r := line.get_node_or_null(R.NODE_NAME)
	if r:
		r.queue_redraw()

## Dibujo en el lienzo `c` (Node2D del canvas).
func draw(c: Node2D, zoom: float) -> void:
	if line == null:
		return
	var lay := layout(line)
	if lay.is_empty():
		return
	var k := 1.0 / maxf(zoom, 0.0002)
	var sz := SIZE_PX * k
	_draw_range(c, lay, k)
	for key in ["end", "start"]:
		var h: Dictionary = lay[key]
		Badge.draw(c, key, c.to_local(_handle_pos(h, key, zoom)), h["t"], k, hover == key or drag == key, c.to_local(h["p"]))
	var nt := note(line, lay, zoom)
	if not nt.is_empty():
		var r0: Rect2 = nt["rect"]
		var nf := ThemeDB.fallback_font
		c.draw_set_transform(c.to_local(r0.position), 0.0, Vector2(k, k))
		var bx := _label_box().duplicate() as StyleBoxFlat
		bx.bg_color = Color(0.75, 0.1, 0.1) if int(lay["hidden"]) > 0 else Color(0.13, 0.15, 0.19)
		if hover == "fit":
			bx.bg_color = bx.bg_color.lightened(0.12)
		c.draw_style_box(bx, Rect2(Vector2.ZERO, r0.size / k))
		c.draw_string(nf, Vector2(10, 6 + nf.get_ascent(12)), nt["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var m: Dictionary = lay["mid"]
	Badge.draw(c, "mid", c.to_local(_handle_pos(m, "mid", zoom)), m["t"], k, hover == "mid" or drag == "mid", c.to_local(m["p"]))
	# ◆ naranja: distancia entre el texto y el trazado, con su medida
	var d: Dictionary = lay["dist"]
	var hot: bool = hover == "dist" or drag == "dist"
	var dp := c.to_local(_handle_pos(d, "dist", zoom))
	var base: Vector2 = d["p"] - d["n"] * float(d["shift"]) * float(d["scale"])
	c.draw_line(c.to_local(d["p"]), dp, COL_DIST, 1.25 * k, true)
	for q in [d["p"], base]:   # topes: el trazo y el pie de las letras
		var w: Vector2 = d["t"] * 5.0 * k
		c.draw_line(c.to_local(q - w), c.to_local(q + w), COL_DIST, 1.75 * k, true)
	Badge.draw(c, "dist", dp, d["n"], k, hot)
	if hot or absf(float(d["shift"])) > 0.01:
		var txt := "%s %d px" % [TranslationServer.translate("Distancia"), int(roundf(float(d["shift"])))] if hot else "%d px" % int(roundf(float(d["shift"])))
		var font := ThemeDB.fallback_font
		var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		# al otro lado de las letras (a la izquierda las tapaba)
		var lx := sz * 1.4 if (d["n"] as Vector2).x <= 0.35 else -sz * 1.4 - (ts.x + 12.0) * k
		c.draw_set_transform(dp + Vector2(lx, -ts.y * 0.5 * k), 0.0, Vector2(k, k))
		c.draw_style_box(_label_box(), Rect2(Vector2.ZERO, ts + Vector2(12, 4)))
		c.draw_string(font, Vector2(6, 2 + font.get_ascent(12)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## El tramo del texto sobre la curva: una línea fina de verde (inicio) a rojo (final).
func _draw_range(c: Node2D, lay: Dictionary, k: float) -> void:
	var pts: PackedVector2Array = _axis(line)[0]
	var cum := _cum(pts)
	var tot := float(lay["total"])
	var rg: Vector2 = lay["range"]
	var xf := c.get_global_transform().affine_inverse() * line.get_global_transform()
	var out := PackedVector2Array()
	var cols := PackedColorArray()
	var n := clampi(pts.size(), 24, 160)
	for i in n + 1:
		var f := float(i) / n
		var s := lerpf(rg.x, rg.y, f)
		out.append(xf * (_at(pts, cum, fposmod(s, tot) if lay["loop"] and (s < 0.0 or s > tot) else s)[0] as Vector2))
		cols.append(Color(Badge.START.lerp(Badge.END, f), 0.75))
	c.draw_polyline_colors(out, cols, 1.75 * k, true)

static var _lb: StyleBoxFlat
static func _label_box() -> StyleBoxFlat:
	if _lb == null:
		_lb = StyleBoxFlat.new()
		_lb.bg_color = Color(0.12, 0.13, 0.16, 0.95)
		_lb.set_corner_radius_all(6)
	return _lb
