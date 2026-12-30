# =============================================================================
# RUTA: res://script_gdscript/tools/move/repeat_handles.gd
# TIRADORES DE «REPETIR» en el lienzo (repeat.gd):
#   · Cápsulas (−  N  +) encima del objeto: columnas y filas, copias, ejes…
#     Los botones suman o restan (Mayús = 10) y el cuerpo se arrastra.
#   · Cuadrícula: rombos entre las dos primeras columnas / filas = separación.
#   · Radial: rombo del centro = radio; punto del arco = cuánto abarca.
#   · Espejo: rombo del eje = separación; punto sobre el eje = ángulo.
#   · Trazado: punto que corre por la guía = desfase.
#   · Disperso: esquina de la zona = tamaño; dado = otra semilla.
# Un arrastre = un paso de deshacer. Todo a tamaño fijo en pantalla.
# =============================================================================
extends RefCounted

const RepeatScript = preload("res://script_gdscript/shapes/repeat.gd")
const BH = preload("res://script_gdscript/tools/move/blend_handles.gd")

const HIT_PX := 13.0
const PILL_W := 92.0
const PILL_H := 24.0
const PILL_UP := 62.0      # por encima del tirador de giro de la caja
const SCRUB_PX := 7.0
## Qué cantidades salen en cápsulas en cada modo.
const PILLS := {"grid": ["cols", "rows"], "radial": ["count", "rings"], "mirror": ["axes"], "path": ["count"], "scatter": ["count"]}

var group: Node2D = null
var drag := ""
var hover := ""
var _before := {}
var _p0 := Vector2.ZERO
var _v0 := 0.0

static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	return n as Node2D if is_instance_valid(n) and n is Node2D and RepeatScript.is_repeat(n) and n.is_visible_in_tree() else null

## {pts: {id: punto global}, pills: [{key, value, center}], dice, lines, path…}
static func layout(g: Node2D, zoom: float) -> Dictionary:
	if not is_instance_valid(g) or not RepeatScript.is_repeat(g):
		return {}
	var z := maxf(zoom, 0.0002)
	var p := RepeatScript.params(g)
	var box := RepeatScript.unit_box(g)
	var xf := g.get_global_transform()
	var c := box.get_center()
	var pts := {}
	var lines: Array = []
	var gp := RepeatScript.guide_points(g)
	match String(p["mode"]):
		"grid":
			if int(p["cols"]) > 1:
				pts["gap_x"] = xf * Vector2(box.end.x + float(p["gap_x"]) * 0.5, c.y)
			if int(p["rows"]) > 1:
				pts["gap_y"] = xf * Vector2(c.x, box.end.y + float(p["gap_y"]) * 0.5)
		"radial":
			var o := c + Vector2(0, float(p["radius"]))
			pts["radius"] = xf * o
			lines.append([xf * c, xf * o])
			var a := deg_to_rad(float(p["sweep"]))
			var rr := float(p["radius"]) * 0.55
			pts["sweep"] = xf * (o + Vector2(0, -rr).rotated(a if absf(absf(a) - TAU) > 0.001 else 0.0))
			var arc := PackedVector2Array()
			for i in 49:
				arc.append(xf * (o + Vector2(0, -rr).rotated(a * i / 48.0)))
			lines.append(arc)
		"mirror":
			var o := RepeatScript.mirror_center(p, box)
			var dir := Vector2.UP.rotated(deg_to_rad(float(p["axis_angle"])))
			var reach := box.size.length() * 0.5 + 34.0 / (z * maxf(xf.get_scale().x, 0.0001))
			for k in int(p["axes"]):
				var d := dir.rotated(PI * k / int(p["axes"]))
				lines.append([xf * (o - d * reach), xf * (o + d * reach)])
			pts["axis_gap"] = xf * o
			# más allá de la caja, del tirador de giro y de las cápsulas: más cerca,
			# esos se quedaban el clic
			var px := 1.0 / (z * maxf(xf.get_scale().x, 0.0001))
			var tip := absf(dir.x) * (box.size.x + maxf(float(p["axis_gap"]), 0.0)) + absf(dir.y) * box.size.y * 0.5 + (PILL_UP + 34.0) * px
			lines.append([xf * (o + dir * reach), xf * (o + dir * tip)])
			pts["axis_angle"] = xf * (o + dir * tip)
		"path":
			if (gp[0] as PackedVector2Array).size() >= 2:
				pts["offset"] = xf * _along(gp[0], float(p["offset"]), gp[1])
		"scatter":
			if (gp[0] as PackedVector2Array).size() < 3:
				var r := Rect2(c - Vector2(float(p["area_w"]), float(p["area_h"])) * 0.5, Vector2(float(p["area_w"]), float(p["area_h"])))
				pts["area"] = xf * r.end
				lines.append(PackedVector2Array([xf * r.position, xf * Vector2(r.end.x, r.position.y), xf * r.end, xf * Vector2(r.position.x, r.end.y), xf * r.position]))
	# cápsulas: en fila sobre la esquina de arriba a la izquierda
	var top := Vector2(INF, INF)
	var whole := RepeatScript.bounds(g)
	var up: Transform2D = (g.get_parent() as Node2D).get_global_transform() if g.get_parent() is Node2D else Transform2D.IDENTITY
	for q in [whole.position, whole.end, Vector2(whole.end.x, whole.position.y), Vector2(whole.position.x, whole.end.y)]:
		top = top.min(up * q)
	var pills: Array = []
	var at := top + Vector2(PILL_W * 0.5, -PILL_UP) / z
	for k in PILLS[String(p["mode"])]:
		if String(p["mode"]) == "path" and String(p["path_mode"]) == "distance":
			k = "spacing"
		pills.append({"key": k, "value": p[k], "center": at})
		at.x += (PILL_W + 8.0) / z
	var out := {"pts": pts, "pills": pills, "lines": lines, "p": p}
	if String(p["mode"]) == "scatter" or float(p["jitter_pos"]) > 0.0 or float(p["jitter_rot"]) > 0.0 or float(p["jitter_scale"]) > 0.0:
		out["dice"] = at - Vector2((PILL_W - 26.0) * 0.5, 0) / z
	return out

static func _along(pts: PackedVector2Array, d: float, closed: bool) -> Vector2:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
	d = fposmod(d, maxf(total, 0.001)) if closed else clampf(d, 0.0, total)
	for i in range(1, pts.size()):
		var s := pts[i].distance_to(pts[i - 1])
		if d <= s:
			return pts[i - 1].lerp(pts[i], d / maxf(s, 0.0001))
		d -= s
	return pts[-1]

## Distancia recorrida hasta el punto del trazado más cercano a `q`.
static func _project(pts: PackedVector2Array, q: Vector2) -> float:
	var best := INF
	var out := 0.0
	var run := 0.0
	for i in range(1, pts.size()):
		var near := Geometry2D.get_closest_point_to_segment(q, pts[i - 1], pts[i])
		if near.distance_to(q) < best:
			best = near.distance_to(q)
			out = run + near.distance_to(pts[i - 1])
		run += pts[i].distance_to(pts[i - 1])
	return out

func hit(gp: Vector2, zoom: float) -> String:
	var lay := layout(group, zoom)
	if lay.is_empty():
		return ""
	var z := maxf(zoom, 0.0002)
	for pill in lay["pills"]:
		var d: Vector2 = (gp - (pill["center"] as Vector2)) * z
		if absf(d.x) <= PILL_W * 0.5 and absf(d.y) <= PILL_H * 0.5 + 3.0:
			var part := "scrub" if absf(d.x) < PILL_W * 0.5 - 27.0 else ("dec" if d.x < 0.0 else "inc")
			return "%s:%s" % [part, pill["key"]]
	if lay.has("dice") and gp.distance_to(lay["dice"]) * z <= 14.0:
		return "dice"
	for id in lay["pts"]:
		if gp.distance_to(lay["pts"][id]) * z <= HIT_PX:
			return id
	return ""

## Botones (un clic): −, + y el dado.
func click(which: String, shift: bool) -> bool:
	if not is_instance_valid(group):
		return false
	if which == "dice":
		RepeatScript.set_params(group, {"seed": (int(RepeatScript.params(group)["seed"]) + 1) % 100000}, "Repetir · otra semilla")
		return true
	if not (which.begins_with("dec:") or which.begins_with("inc:")):
		return false
	var k := which.get_slice(":", 1)
	var now = RepeatScript.params(group)[k]
	var v = RepeatScript.clean(k, float(now) + (10 if shift else 1) * (-1 if which.begins_with("dec") else 1))
	if v != now:
		RepeatScript.set_params(group, {k: v})
	return true

func begin(id: String, gp: Vector2) -> void:
	if not is_instance_valid(group):
		return
	drag = id
	_before = (group.get_meta(RepeatScript.META) as Dictionary).duplicate()
	_p0 = gp
	if id.begins_with("scrub:"):
		_v0 = float(RepeatScript.params(group)[id.get_slice(":", 1)])

func update(gp: Vector2, zoom: float) -> void:
	if drag == "" or not is_instance_valid(group):
		return
	var p := RepeatScript.params(group)
	var box := RepeatScript.unit_box(group)
	var c := box.get_center()
	var q: Vector2 = group.get_global_transform().affine_inverse() * gp
	var fine := Input.is_key_pressed(KEY_SHIFT)
	var set_to := {}
	match drag:
		"gap_x": set_to["gap_x"] = (q.x - box.end.x) * 2.0
		"gap_y": set_to["gap_y"] = (q.y - box.end.y) * 2.0
		"radius": set_to["radius"] = maxf(q.y - c.y, 0.0)
		"sweep":
			var a := rad_to_deg(Vector2.UP.angle_to(q - c - Vector2(0, float(p["radius"]))))
			a = snappedf(a if a > 0.0 else a + 360.0, 15.0 if fine else 1.0)
			set_to["sweep"] = 360.0 if a > 356.0 or a < 1.0 else a
		"axis_gap":
			var d := Vector2.RIGHT.rotated(deg_to_rad(float(p["axis_angle"])))
			var half := absf(d.x) * box.size.x * 0.5 + absf(d.y) * box.size.y * 0.5
			set_to["axis_gap"] = ((q - c).dot(d) - half) * 2.0
		"axis_angle":
			# el centro del eje depende del ángulo: en un par de pasos se asienta
			for i in 6:
				p["axis_angle"] = rad_to_deg(Vector2.UP.angle_to(q - RepeatScript.mirror_center(p, box)))
			set_to["axis_angle"] = snappedf(float(p["axis_angle"]), 15.0 if fine else 1.0)
		"offset": set_to["offset"] = _project(RepeatScript.guide_points(group)[0], q)
		"area":
			set_to["area_w"] = maxf(absf(q.x - c.x) * 2.0, 1.0)
			set_to["area_h"] = maxf(absf(q.y - c.y) * 2.0, 1.0)
		_:
			var k := drag.get_slice(":", 1)
			set_to[k] = _v0 + roundf((gp.x - _p0.x) * maxf(zoom, 0.0002) / (SCRUB_PX * (4.0 if fine else 1.0)))
	var now: Dictionary = group.get_meta(RepeatScript.META)
	var next := now.duplicate()
	for k in set_to:
		var v = set_to[k]
		next[k] = RepeatScript.clean(k, snappedf(float(v), 0.5))
	if var_to_str(next) != var_to_str(now):
		group.set_meta(RepeatScript.META, next)
		RepeatScript.rebuild(group)

func finish() -> void:
	if drag == "" or not is_instance_valid(group):
		drag = ""
		return
	var after: Dictionary = (group.get_meta(RepeatScript.META) as Dictionary).duplicate()
	drag = ""
	if var_to_str(after) == var_to_str(_before):
		return
	group.set_meta(RepeatScript.META, _before.duplicate())
	RepeatScript.set_params(group, after)

func cancel() -> void:
	if drag != "" and is_instance_valid(group):
		group.set_meta(RepeatScript.META, _before.duplicate())
		RepeatScript.rebuild(group)
	drag = ""

func _hud(id: String, p: Dictionary) -> String:
	if id == "dice":
		return tr("Otra distribución")
	if id == "area":
		return "%d × %d px" % [roundi(float(p["area_w"])), roundi(float(p["area_h"]))]
	var k := id.get_slice(":", 1) if ":" in id else id
	if not RepeatScript.FIELDS.has(k):
		return ""
	return "%s: %s%s" % [tr(String(RepeatScript.FIELDS[k][0])), String.num(float(p[k]), 1).trim_suffix(".0"), String(RepeatScript.FIELDS[k][4])]

func draw(c: Node2D, zoom: float) -> void:
	var lay := layout(group, zoom)
	if lay.is_empty() or not is_instance_valid(c):
		return
	var z := maxf(zoom, 0.0002)
	var lw := 1.4 / z
	for l in lay["lines"]:
		if l is PackedVector2Array:
			for i in range(1, l.size()):
				if i % 2 == 1 or l.size() < 8:
					if l.size() < 8:
						c.draw_dashed_line(c.to_local(l[i - 1]), c.to_local(l[i]), BH.COL_SPINE, lw, 6.0 / z, true)
					else:
						c.draw_line(c.to_local(l[i - 1]), c.to_local(l[i]), BH.COL_SPINE, lw, true)
		else:
			c.draw_dashed_line(c.to_local(l[0]), c.to_local(l[1]), BH.COL_SPINE, lw, 6.0 / z, true)
	var on := drag if drag != "" else hover
	if on == "dice" and not lay.has("dice"):   # el modo cambió con el ratón encima
		on = ""
	for id in lay["pts"]:
		var q := c.to_local(lay["pts"][id])
		var hi: bool = on == id
		var r := (7.2 if hi else 5.6) / z
		if id in ["sweep", "axis_angle", "offset", "area"]:
			c.draw_circle(q, r, BH.COL_BEND if hi else BH.COL_OFFSET)
			c.draw_arc(q, r, 0.0, TAU, 20, BH.COL_OFFSET_EDGE, lw, true)
		else:
			var dia := PackedVector2Array([q + Vector2(0, -r), q + Vector2(r, 0), q + Vector2(0, r), q + Vector2(-r, 0)])
			c.draw_colored_polygon(dia, BH.COL_BEND)
			c.draw_polyline(dia + PackedVector2Array([dia[0]]), BH.COL_OFFSET_EDGE, lw * (1.6 if hi else 1.0), true)
	var font := ThemeDB.fallback_font
	for pill in lay["pills"]:
		var k := String(pill["key"])
		var pc := c.to_local(pill["center"])
		var size := Vector2(PILL_W, PILL_H) / z
		var r := Rect2(pc - size * 0.5, size)
		c.draw_rect(r, BH.COL_PILL_HI if on == "scrub:" + k else BH.COL_PILL_BG, true)
		for s in [-1.0, 1.0]:
			var id := ("dec:" if s < 0.0 else "inc:") + k
			var bx := Rect2(pc + Vector2(s * (PILL_W * 0.5 - 13.0) - 13.0, -PILL_H * 0.5) / z, Vector2(26.0, PILL_H) / z)
			if on == id:
				c.draw_rect(bx, BH.COL_PILL_HI, true)
			var m := bx.get_center()
			c.draw_line(m - Vector2(4.0 / z, 0), m + Vector2(4.0 / z, 0), BH.COL_PILL_TXT, 1.6 / z, true)
			if s > 0.0:
				c.draw_line(m - Vector2(0, 4.0 / z), m + Vector2(0, 4.0 / z), BH.COL_PILL_TXT, 1.6 / z, true)
		c.draw_rect(r, BH.COL_PILL_BD, false, lw)
		BH._text(c, font, pc + Vector2(-20.0, 4.5) / z, str(roundi(float(pill["value"]))), 12, BH.COL_PILL_TXT, z, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	if lay.has("dice"):
		var dc := c.to_local(lay["dice"])
		var dr := Rect2(dc - Vector2(13, 12) / z, Vector2(26, 24) / z)
		c.draw_rect(dr, BH.COL_PILL_HI if on == "dice" else BH.COL_PILL_BG, true)
		c.draw_rect(dr, BH.COL_PILL_BD, false, lw)
		for q in [Vector2(-5, -5), Vector2(5, 5), Vector2.ZERO, Vector2(5, -5), Vector2(-5, 5)]:
			c.draw_circle(dc + q / z, 1.7 / z, BH.COL_PILL_TXT)
	var hud := _hud(on, lay["p"]) if on != "" else ""
	if hud != "":
		var anchor: Vector2 = Vector2.INF
		if lay["pts"].has(on):
			anchor = c.to_local(lay["pts"][on]) + Vector2(0, 30) / z
		elif on == "dice":
			anchor = c.to_local(lay["dice"]) + Vector2(0, -30) / z
		else:
			for pill in lay["pills"]:
				if on.get_slice(":", 1) == String(pill["key"]):
					anchor = c.to_local(pill["center"]) + Vector2(0, -30) / z
		if anchor != Vector2.INF:
			var w := font.get_string_size(hud, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
			c.draw_rect(Rect2(anchor - Vector2(w * 0.5, 11) / z, Vector2(w, 22) / z), BH.COL_PILL_BG, true)
			BH._text(c, font, anchor + Vector2(-w * 0.5 + 7.0, 4.5) / z, hud, 12, BH.COL_PILL_TXT, z)
