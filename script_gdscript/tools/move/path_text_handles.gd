# =============================================================================
# RUTA: res://script_gdscript/tools/move/path_text_handles.gd
# TIRADORES INTERACTIVOS DIRECTOS EN EL LIENZO PARA «TEXTO EN TRAZADO (PATH)».
#   · Tirador cian ("start"): desliza el punto de inicio del texto sobre la curva
#   · Tirador ámbar ("shift"): arrastra perpendicularmente para separar o voltear
#     el texto al lado opuesto del trazado
#   · Etiqueta HUD viva ("Inicio: 35%" / "Altura: +10 px")
# =============================================================================
extends RefCounted

const TOP = preload("res://script_gdscript/text/text_on_path.gd")

const HIT_PX := 22.0
const COL_IDLE := Color(0.14, 0.78, 0.88, 0.96)
const COL_SHIFT := Color(0.96, 0.65, 0.14, 0.96)
const COL_HOV := Color(0.98, 0.74, 0.22, 1.0)
const COL_EDGE := Color(0.10, 0.13, 0.18, 0.96)
const COL_HUD_BG := Color(0.11, 0.13, 0.18, 0.94)
const COL_HUD_TXT := Color(0.95, 0.97, 1.0, 1.0)

var host: Node2D = null
var drag_kind := ""     # "start" | "shift" | ""
var hover_kind := ""    # "start" | "shift" | ""
# Compatibilidad con código/pruebas existentes:
var dragging: bool:
	get: return drag_kind != ""
	set(v):
		if not v:
			drag_kind = ""
var hovered: bool:
	get: return hover_kind != ""
	set(v):
		if not v:
			hover_kind = ""

static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	if is_instance_valid(n) and n is Node2D and TOP.is_path_text(n) and n.is_visible_in_tree():
		return n as Node2D
	return null

static func _handle_world(n: Node2D) -> Dictionary:
	if not is_instance_valid(n) or not TOP.is_path_text(n):
		return {}
	var pts := TOP.path_points(n)
	if pts.size() < 2:
		return {}
	var cum := TOP._cum_lengths(pts)
	var total := cum[cum.size() - 1]
	if total < 1.0:
		return {}
	var p := TOP.params(n)
	var start_off := clampf(float(p.get("start_offset", 0.0)), 0.0, 1.0)
	var s := start_off * total
	var st := TOP.sample_at(pts, cum, s)
	var lp: Vector2 = st[0]
	var tang: Vector2 = st[1]
	var flip := bool(p.get("flip", false))
	var t_dir := -tang if flip else tang
	var norm := Vector2(-t_dir.y, t_dir.x)
	var shift := float(p.get("baseline_shift", 0.0))
	# Punto medio del recorrido para el tirador de altura/volteo
	var mid_s := clampf(s + minf(total * 0.18, 70.0), 0.0, total)
	var st_m := TOP.sample_at(pts, cum, mid_s)
	var mp: Vector2 = st_m[0]
	var mt: Vector2 = st_m[1]
	if flip:
		mt = -mt
	var mn := Vector2(-mt.y, mt.x)
	var xf := n.get_global_transform()
	return {
		"pos": xf * lp,
		"stem_top": xf * (lp - norm * 22.0),
		"stem_bot": xf * (lp + norm * 8.0),
		"shift_base": xf * mp,
		"shift_pt": xf * (mp + mn * clampf(shift - 18.0, -70.0, 70.0)),
		"mid_norm_l": mn,
		"mid_l": mp,
		"pts": pts,
		"cum": cum,
		"total": total,
		"start_offset": start_off,
		"baseline_shift": shift,
		"flip": flip,
	}

func hit_kind(gp: Vector2, zoom: float) -> String:
	if not is_instance_valid(host):
		return ""
	var h := _handle_world(host)
	if h.is_empty():
		return ""
	var r := HIT_PX / maxf(zoom, 0.0002)
	if gp.distance_to(h["stem_top"] as Vector2) <= r or gp.distance_to(h["pos"] as Vector2) <= r:
		return "start"
	if gp.distance_to(h["shift_pt"] as Vector2) <= r:
		return "shift"
	return ""

func hit(gp: Vector2, zoom: float) -> bool:
	return hit_kind(gp, zoom) != ""

func begin(kind: String = "start") -> void:
	drag_kind = kind if kind != "" else "start"

func update(gp: Vector2) -> void:
	if drag_kind == "" or not is_instance_valid(host):
		return
	var pts := TOP.path_points(host)
	if pts.size() < 2:
		return
	var cum := TOP._cum_lengths(pts)
	var total := cum[cum.size() - 1]
	if total < 1.0:
		return
	var lp: Vector2 = host.get_global_transform().affine_inverse() * gp
	var p := TOP.params(host)
	if drag_kind == "shift":
		var h := _handle_world(host)
		if h.is_empty():
			return
		var mp: Vector2 = h["mid_l"]
		var mn: Vector2 = h["mid_norm_l"]
		var proj := (lp - mp).dot(mn)
		# Arrastrar al lado opuesto más allá de +24 px voltea automáticamente el lado
		if proj > 28.0:
			p["flip"] = not bool(p.get("flip", false))
			p["baseline_shift"] = 0.0
		else:
			p["baseline_shift"] = snappedf(clampf(proj + 18.0, -60.0, 60.0), 1.0)
		host.set_meta(TOP.META, p)
		TOP.sync(host)
		return
	# "start": punto más cercano sobre la polilínea para obtener el % de recorrido
	var best_d2 := INF
	var best_s := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := b - a
		var l2 := seg.length_squared()
		var t := clampf((lp - a).dot(seg) / l2, 0.0, 1.0) if l2 > 0.0001 else 0.0
		var q := a + seg * t
		var d2 := lp.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best_s = cum[i] + (cum[i + 1] - cum[i]) * t
	p["start_offset"] = clampf(best_s / total, 0.0, 0.95)
	p["align"] = "left"
	host.set_meta(TOP.META, p)
	TOP.sync(host)

func finish() -> void:
	drag_kind = ""

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(host) or not is_instance_valid(c):
		return
	var h := _handle_world(host)
	if h.is_empty():
		return
	var z := maxf(zoom, 0.0002)
	var lw := 1.6 / z

	# 1. Tirador cian de inicio sobre la curva
	var start_hi := drag_kind == "start" or hover_kind == "start"
	var col_s := COL_HOV if start_hi else COL_IDLE
	var p_top := c.to_local(h["stem_top"] as Vector2)
	var p_bot := c.to_local(h["stem_bot"] as Vector2)
	c.draw_line(p_bot, p_top, col_s, lw * 1.35, true)
	var rad := (6.6 if start_hi else 5.2) / z
	c.draw_circle(p_top, rad, col_s)
	c.draw_arc(p_top, rad, 0.0, TAU, 18, COL_EDGE, lw * 0.95, true)

	# 2. Tirador ámbar de altura / voltear lado (diamante)
	var shift_hi := drag_kind == "shift" or hover_kind == "shift"
	var col_sh := COL_HOV if shift_hi else COL_SHIFT
	var sh_base := c.to_local(h["shift_base"] as Vector2)
	var sh_pt := c.to_local(h["shift_pt"] as Vector2)
	c.draw_line(sh_base, sh_pt, Color(col_sh.r, col_sh.g, col_sh.b, 0.65), lw * 0.9, true)
	var rd := (6.0 if shift_hi else 4.6) / z
	var dia := PackedVector2Array([
		sh_pt + Vector2(0, -rd), sh_pt + Vector2(rd, 0),
		sh_pt + Vector2(0, rd), sh_pt + Vector2(-rd, 0)
	])
	c.draw_colored_polygon(dia, col_sh)
	c.draw_polyline(dia + PackedVector2Array([dia[0]]), COL_EDGE, lw * 0.85, true)

	# 3. Etiqueta HUD viva al arrastrar o pasar el ratón
	var active := drag_kind if drag_kind != "" else hover_kind
	if active != "":
		var font := ThemeDB.fallback_font
		if font:
			var fs := maxi(9, int(round(11.0 / z)))
			var txt := (TranslationServer.translate("Inicio: %d%%") % int(round(float(h["start_offset"]) * 100.0))) if active == "start" else (TranslationServer.translate("Altura: %+d px · arrastra para voltear") % int(round(float(h["baseline_shift"]))))
			var anchor := p_top if active == "start" else sh_pt
			var tsz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var pad := Vector2(12.0 / z, 8.0 / z)
			var rect := Rect2(anchor + Vector2(-(tsz.x + pad.x) * 0.5, -(tsz.y + pad.y + 10.0 / z)), tsz + pad)
			c.draw_rect(rect, COL_HUD_BG, true)
			c.draw_rect(rect, col_s if active == "start" else col_sh, false, 1.0 / z)
			c.draw_string(font, rect.position + Vector2(6.0 / z, tsz.y + 1.0 / z), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_HUD_TXT)
