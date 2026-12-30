# =============================================================================
# RUTA: res://script_gdscript/tools/move/blend_handles.gd
# TIRADORES DIRECTOS EN EL LIENZO PARA FUSIÓN / INTERPOLACIÓN 3D FALSA.
#   · Espina curva (A → mid → B)
#   · Modo 1 objeto (3D Falso): tirador blanco B ("offset") arrastra dirección/profundidad 3D
#   · Modo 2+ objetos: tiradores blancos A y B ("end_a" / "end_b") mueven los extremos en vivo
#   · Tirador ámbar central ("bend"): arrastra para curvar la espina en arco
#   · Tirador cian ("scale"): arrastra para ajustar escala final / intermedia
#   · Cápsula interactiva (−  N  +) sobre el lienzo para cambiar pasos en 1 clic (Shift = ±10)
#   · Etiqueta HUD viva al pasar el ratón o arrastrar cualquier tirador
#   · 2026-12-11: arrastrar el cuerpo de la cápsula = barra de pasos (como un
#     deslizador; Mayús = fino) y tirador oscuro de la SOMBRA del 3D falso.
#     Textos a tamaño fijo en pantalla (antes crecían con el zoom).
# =============================================================================
extends RefCounted

const BlendScript = preload("res://script_gdscript/shapes/blend.gd")

const HIT_PX := 14.0
const COL_SPINE := Color(0.45, 0.56, 0.72, 0.90)
const COL_OFFSET := Color(0.98, 0.99, 1.0, 1.0)
const COL_OFFSET_EDGE := Color(0.14, 0.19, 0.28, 0.96)
const COL_BEND := Color(0.96, 0.65, 0.14, 1.0)
const COL_SCALE := Color(0.14, 0.78, 0.88, 1.0)
const COL_PILL_BG := Color(0.11, 0.13, 0.18, 0.94)
const COL_PILL_HI := Color(0.24, 0.30, 0.42, 0.98)
const COL_PILL_BD := Color(0.35, 0.42, 0.54, 0.95)
const COL_PILL_TXT := Color(0.95, 0.97, 1.0, 1.0)
const COL_SHADOW := Color(0.10, 0.12, 0.18, 0.95)
const COL_TRACK := Color(0.35, 0.42, 0.54, 0.55)
## Píxeles de pantalla por paso al arrastrar la cápsula (Mayús: 4 veces más fino).
const SCRUB_PX := 6.0

var blend: Node2D = null
var drag := ""          # "offset" | "end_a" | "end_b" | "bend" | "scale" | ""
var hover := ""
var _before := {}       # parámetros al iniciar el arrastre
var _drag_p0 := Vector2.ZERO
var _drag_val0 := 0.0
var _end_node: Node2D = null
var _end_pos0 := Vector2.ZERO

## La fusión seleccionada (una sola), o null.
static func target(selected: Array) -> Node2D:
	if selected.size() != 1:
		return null
	var n = selected[0]
	if is_instance_valid(n) and n is Node2D and BlendScript.is_blend(n) and n.is_visible_in_tree():
		return n as Node2D
	return null

## Centro de un extremo, en el espacio de la fusión. Un texto en curva, el de
## sus LETRAS (antes el de la curva: los tiradores quedaban lejos del texto).
static func _center(n: Node2D) -> Vector2:
	if ObjectBrushB.is_linked(n):
		var r = n.get_node_or_null("StrokeRender")
		var b: Rect2 = r.visual_bounds() if r and r.has_method("visual_bounds") else Rect2()
		if b.has_area():
			return n.transform * b.get_center()
	var o := BlendScript.outline(n)
	return BlendScript._centroid(o) if o.size() >= 2 else n.position

const ObjectBrushB = preload("res://script_gdscript/shapes/object_brush.gd")

static func layout(g: Node2D, zoom: float) -> Dictionary:
	if not is_instance_valid(g) or not BlendScript.is_blend(g):
		return {}
	var p: Dictionary = BlendScript.params(g)
	var k := BlendScript.keys(g)
	if k.is_empty():
		return {}
	var single := bool(p.get("single", false))
	var xf := g.get_global_transform()
	var a_n: Node2D = k[0]
	var ca_l := _center(a_n)
	var cb_l: Vector2
	if single:
		cb_l = ca_l + Vector2(float(p.get("offset_x", 36.0)), float(p.get("offset_y", 36.0)))
	elif k.size() >= 2:
		var b_n: Node2D = k[-1]
		cb_l = _center(b_n)
	else:
		return {}

	var a_g: Vector2 = xf * ca_l
	var b_g: Vector2 = xf * cb_l
	var d_l := cb_l - ca_l
	var span_l := maxf(d_l.length(), 1.0)
	var perp_l := (d_l.orthogonal() / span_l) if d_l.length() > 0.001 else Vector2(0.0, -1.0)
	var bend_amt := clampf(float(p.get("bend", 0.0)) * 0.01, -1.0, 1.0) * span_l * 0.5
	var mid_l := (ca_l + cb_l) * 0.5 + perp_l * bend_amt
	var mid_g: Vector2 = xf * mid_l

	var z := maxf(zoom, 0.0002)
	var d_g := b_g - a_g
	var dir_g := d_g.normalized() if d_g.length() > 0.001 else Vector2.RIGHT
	var perp_g := Vector2(-dir_g.y, dir_g.x)
	# Orientar siempre la píldora hacia arriba en pantalla para máxima legibilidad
	var up_perp := perp_g if perp_g.y <= 0.0 else -perp_g

	var sc_anchor := b_g if single else mid_g
	var sc_val := float(p.get("end_scale", 100.0)) if single else float(p.get("mid_scale", 100.0))
	var sc_off := (28.0 + (sc_val - 100.0) * 0.25) / z
	var scale_g := sc_anchor - up_perp * clampf(sc_off, 22.0 / z, 96.0 / z)

	var pill_c := mid_g + up_perp * (36.0 / z)
	var btn_dx := 33.0 / z
	return {
		"a": a_g,
		"b": b_g,
		"mid": mid_g,
		"bend_pt": mid_g,
		"scale_pt": scale_g,
		"pill_center": pill_c,
		"dec_pt": pill_c + Vector2(-btn_dx, 0.0),
		"inc_pt": pill_c + Vector2(btn_dx, 0.0),
		"single": single,
		"steps": int(p.get("steps", 5)),
		"ca_l": ca_l,
		"cb_l": cb_l,
		"perp_l": perp_l,
		"span_l": span_l,
		"dir_g": dir_g,
		"perp_g": perp_g,
		"up_perp": up_perp,
		"bend": float(p.get("bend", 0.0)),
		"scale_val": sc_val,
		"off_x": float(p.get("offset_x", 0.0)),
		"off_y": float(p.get("offset_y", 0.0)),
		"pill_w": 92.0 / z,
		"pill_h": 24.0 / z,
		"shadow_on": single and bool(p.get("shadow", false)),
		"shadow_pt": xf * (ca_l + Vector2(float(p.get("shadow_x", 18.0)), float(p.get("shadow_y", 24.0)))),
		"sh_x": float(p.get("shadow_x", 18.0)),
		"sh_y": float(p.get("shadow_y", 24.0)),
	}

func hit(gp: Vector2, zoom: float) -> String:
	if not is_instance_valid(blend):
		return ""
	var lay := layout(blend, zoom)
	if lay.is_empty():
		return ""
	var z := maxf(zoom, 0.0002)
	var r := HIT_PX / z
	var r_btn := 13.0 / z
	if gp.distance_to(lay["dec_pt"]) <= r_btn:
		return "steps_dec"
	if gp.distance_to(lay["inc_pt"]) <= r_btn:
		return "steps_inc"
	var pc: Vector2 = lay["pill_center"]
	if absf(gp.x - pc.x) <= float(lay["pill_w"]) * 0.5 and absf(gp.y - pc.y) <= float(lay["pill_h"]) * 0.5 + 3.0 / z:
		return "steps_scrub"
	if bool(lay["shadow_on"]) and gp.distance_to(lay["shadow_pt"]) <= r:
		return "shadow"
	if bool(lay["single"]):
		if gp.distance_to(lay["b"]) <= r:
			return "offset"
	else:
		if gp.distance_to(lay["a"]) <= r:
			return "end_a"
		if gp.distance_to(lay["b"]) <= r:
			return "end_b"
	if gp.distance_to(lay["scale_pt"]) <= r:
		return "scale"
	if gp.distance_to(lay["bend_pt"]) <= r:
		return "bend"
	return ""

func trigger_step_button(which: String, shift: bool) -> bool:
	if not is_instance_valid(blend):
		return false
	var p := BlendScript.params(blend)
	var delta := (10 if shift else 1) * (-1 if which == "steps_dec" else 1)
	var next_steps := clampi(int(p.get("steps", 5)) + delta, 1, 500)
	if next_steps == int(p.get("steps", 5)):
		return true
	BlendScript.set_params(blend, {"mode": "steps", "steps": next_steps})
	return true

func begin(handle: String, gp: Vector2) -> void:
	if not is_instance_valid(blend):
		return
	drag = handle
	_before = BlendScript.params(blend).duplicate(true)
	_drag_p0 = gp
	_end_node = null
	if handle == "bend":
		_drag_val0 = float(_before.get("bend", 0.0))
	elif handle == "steps_scrub":
		_drag_val0 = float(_before.get("steps", 5))
	elif handle == "scale":
		var single := bool(_before.get("single", false))
		_drag_val0 = float(_before.get("end_scale", 100.0)) if single else float(_before.get("mid_scale", 100.0))
	elif handle == "end_a" or handle == "end_b":
		var k := BlendScript.keys(blend)
		if k.size() >= 2:
			_end_node = (k[0] if handle == "end_a" else k[-1]) as Node2D
			if is_instance_valid(_end_node):
				_end_pos0 = _end_node.position

func update(gp: Vector2, zoom: float) -> void:
	if drag == "" or not is_instance_valid(blend):
		return
	var p := BlendScript.params(blend)
	var single := bool(p.get("single", false))
	var inv := blend.get_global_transform().affine_inverse()
	if (drag == "end_a" or drag == "end_b") and is_instance_valid(_end_node):
		var dp_l: Vector2 = (inv * gp) - (inv * _drag_p0)
		if Input.is_key_pressed(KEY_SHIFT):
			if absf(dp_l.x) >= absf(dp_l.y):
				dp_l.y = 0.0
			else:
				dp_l.x = 0.0
		_end_node.position = _end_pos0 + dp_l
		BlendScript.rebuild(blend)
		return
	if drag == "steps_scrub":
		var dx_screen: float = (gp.x - _drag_p0.x) * maxf(zoom, 0.0002)
		var per := SCRUB_PX * (4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		p["mode"] = "steps"
		p["steps"] = clampi(int(_drag_val0) + int(round(dx_screen / per)), 1, 500)
		if int(p["steps"]) == int(BlendScript.params(blend).get("steps", -1)):
			return
		blend.set_meta(BlendScript.META, p)
		BlendScript.rebuild(blend)
		return
	if drag == "shadow" and single:
		var k2 := BlendScript.keys(blend)
		if k2.is_empty():
			return
		var ca2 := _center(k2[0])
		var so: Vector2 = (inv * gp) - ca2
		if Input.is_key_pressed(KEY_SHIFT):
			var ang2 := snappedf(so.angle(), PI * 0.25)
			so = Vector2(cos(ang2), sin(ang2)) * so.length()
		p["shadow_x"] = snappedf(so.x, 0.5)
		p["shadow_y"] = snappedf(so.y, 0.5)
	elif drag == "offset" and single:
		var k := BlendScript.keys(blend)
		if k.is_empty():
			return
		# el MISMO centro con el que se dibuja el tirador: en un texto en curva se usaba
		# el de la curva y la fusión daba un salto al empezar a arrastrar (2026-12-23)
		var ca_l := _center(k[0])
		var off_l: Vector2 = (inv * gp) - ca_l
		if Input.is_key_pressed(KEY_SHIFT):
			var ang := snappedf(off_l.angle(), PI * 0.25)
			off_l = Vector2(cos(ang), sin(ang)) * off_l.length()
		p["offset_x"] = snappedf(off_l.x, 0.5)
		p["offset_y"] = snappedf(off_l.y, 0.5)
	elif drag == "bend":
		var lay := layout(blend, zoom)
		if lay.is_empty():
			return
		var mid_base: Vector2 = ((lay["ca_l"] as Vector2) + (lay["cb_l"] as Vector2)) * 0.5
		var cur_l: Vector2 = inv * gp
		var proj := (cur_l - mid_base).dot(lay["perp_l"] as Vector2)
		var span := maxf(float(lay["span_l"]), 20.0)
		var b_val := clampf((proj / (span * 0.5)) * 100.0, -100.0, 100.0)
		if absf(b_val) < 4.0:
			b_val = 0.0
		p["bend"] = snappedf(b_val, 1.0)
	elif drag == "scale":
		var lay2 := layout(blend, zoom)
		if lay2.is_empty():
			return
		var dp: Vector2 = gp - _drag_p0
		var delta_px := -dp.dot(lay2["up_perp"] as Vector2) * maxf(zoom, 0.0002)
		var next_sc := clampf(snappedf(_drag_val0 + delta_px * 1.2, 1.0), 10.0, 300.0)
		if single:
			p["end_scale"] = next_sc
		else:
			p["mid_scale"] = next_sc
	blend.set_meta(BlendScript.META, p)
	BlendScript.rebuild(blend)

func finish() -> void:
	if drag == "" or not is_instance_valid(blend):
		drag = ""
		_end_node = null
		return
	if (drag == "end_a" or drag == "end_b") and is_instance_valid(_end_node):
		var nd := _end_node
		var p0 := _end_pos0
		var p1 := nd.position
		var g := blend
		drag = ""
		_end_node = null
		if p0.distance_to(p1) > 0.25:
			var t := Engine.get_main_loop() as SceneTree
			var hm := t.root.get_node_or_null("HistoryManager") if t else null
			if hm and hm.has_method("register_action"):
				hm.register_action("Mover extremo de fusión")
				hm.add_do(func() -> void:
					if is_instance_valid(nd) and is_instance_valid(g):
						nd.position = p1
						BlendScript.rebuild(g))
				hm.add_undo(func() -> void:
					if is_instance_valid(nd) and is_instance_valid(g):
						nd.position = p0
						BlendScript.rebuild(g))
				hm.commit()
		return
	var after := BlendScript.params(blend).duplicate(true)
	var before := _before.duplicate(true)
	drag = ""
	if var_to_str(after) == var_to_str(before):
		return
	blend.set_meta(BlendScript.META, before)
	BlendScript.set_params(blend, after)

func cancel() -> void:
	if (drag == "end_a" or drag == "end_b") and is_instance_valid(_end_node) and is_instance_valid(blend):
		_end_node.position = _end_pos0
		BlendScript.rebuild(blend)
	elif drag != "" and is_instance_valid(blend) and not _before.is_empty():
		blend.set_meta(BlendScript.META, _before.duplicate(true))
		BlendScript.rebuild(blend)
	drag = ""
	_end_node = null

func _hud_text(h: String, lay: Dictionary) -> String:
	match h:
		"offset":
			return "3D: %d, %d px" % [int(round(float(lay["off_x"]))), int(round(float(lay["off_y"])))]
		"end_a":
			return TranslationServer.translate("Extremo A (arrastra)")
		"end_b":
			return TranslationServer.translate("Extremo B (arrastra)")
		"bend":
			return TranslationServer.translate("Curva: %+d%%") % int(round(float(lay["bend"])))
		"scale":
			return TranslationServer.translate("Escala: %d%%") % int(round(float(lay["scale_val"])))
		"steps_dec":
			return TranslationServer.translate("-1 paso (Mayús: -10)")
		"steps_inc":
			return TranslationServer.translate("+1 paso (Mayús: +10)")
		"steps_scrub":
			return TranslationServer.translate("%d pasos · arrastra ← → (Mayús: fino)") % int(lay["steps"])
		"shadow":
			return TranslationServer.translate("Sombra: %d, %d px") % [int(round(float(lay["sh_x"]))), int(round(float(lay["sh_y"])))]
	return ""

## Texto a tamaño FIJO en pantalla (el lienzo está escalado por el zoom).
static func _text(c: Node2D, font: Font, pos: Vector2, txt: String, fs: int, col: Color, z: float, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	c.draw_set_transform(pos, 0.0, Vector2(1.0 / z, 1.0 / z))
	c.draw_string(font, Vector2.ZERO, txt, align, width, fs, col)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func draw(c: Node2D, zoom: float) -> void:
	if not is_instance_valid(blend) or not is_instance_valid(c):
		return
	var lay := layout(blend, zoom)
	if lay.is_empty():
		return
	var z := maxf(zoom, 0.0002)
	var lw := 1.6 / z
	var a_l := c.to_local(lay["a"])
	var b_l := c.to_local(lay["b"])
	var mid_l := c.to_local(lay["mid"])
	var sc_l := c.to_local(lay["scale_pt"])
	var is_single := bool(lay["single"])

	# 1. Espina sinusoidal exacta (idéntica a blend.gd::_shape_xf)
	var bend_off_l := mid_l - (a_l + b_l) * 0.5
	var prev := a_l
	for i in range(1, 25):
		var t := float(i) / 24.0
		var q := a_l.lerp(b_l, t) + bend_off_l * sin(PI * t)
		if i % 2 == 1:
			c.draw_line(prev, q, COL_SPINE, lw, true)
		prev = q

	# 2. Ancla A (en 2+ objetos también es arrastrable en vivo)
	var r_a := (7.0 if (hover == "end_a" or drag == "end_a") else (5.4 if not is_single else 4.2)) / z
	c.draw_circle(a_l, r_a, COL_BEND if (hover == "end_a" or drag == "end_a") else COL_OFFSET)
	c.draw_arc(a_l, r_a, 0.0, TAU, 20, COL_OFFSET_EDGE, lw * 1.15, true)

	# 3. Extremo B (3D offset en modo 1 objeto; extremo B arrastrable en 2+ objetos)
	var b_hi := hover == "offset" or drag == "offset" or hover == "end_b" or drag == "end_b"
	var r_b_end := (7.5 if b_hi else 5.8) / z
	c.draw_circle(b_l, r_b_end, COL_BEND if b_hi else COL_OFFSET)
	c.draw_arc(b_l, r_b_end, 0.0, TAU, 20, COL_OFFSET_EDGE, lw * 1.25, true)

	# 4. Tirador ámbar de curvatura (diamante en el punto medio)
	var r_b := (7.2 if (hover == "bend" or drag == "bend") else 5.6) / z
	var dia := PackedVector2Array([
		mid_l + Vector2(0, -r_b), mid_l + Vector2(r_b, 0),
		mid_l + Vector2(0, r_b), mid_l + Vector2(-r_b, 0)
	])
	c.draw_colored_polygon(dia, COL_BEND)
	c.draw_polyline(dia + PackedVector2Array([dia[0]]), COL_OFFSET_EDGE, lw, true)

	# 5. Tirador cian de escala (cuadrado conectado al ancla)
	var sc_anchor_l := b_l if is_single else mid_l
	c.draw_line(sc_anchor_l, sc_l, Color(COL_SCALE.r, COL_SCALE.g, COL_SCALE.b, 0.65), 1.1 / z, true)
	var r_s := (5.6 if (hover == "scale" or drag == "scale") else 4.5) / z
	var sq := Rect2(sc_l - Vector2(r_s, r_s), Vector2(r_s * 2.0, r_s * 2.0))
	c.draw_rect(sq, COL_SCALE, true)
	c.draw_rect(sq, COL_OFFSET_EDGE, false, lw)

	# 5b. Sombra del 3D falso: tirador oscuro unido a la cara con una línea discontinua
	if bool(lay["shadow_on"]):
		var sh_l := c.to_local(lay["shadow_pt"])
		c.draw_dashed_line(a_l, sh_l, Color(COL_SHADOW.r, COL_SHADOW.g, COL_SHADOW.b, 0.6), 1.2 / z, 5.0 / z, true)
		var sh_hi := hover == "shadow" or drag == "shadow"
		var r_sh := (7.4 if sh_hi else 5.8) / z
		c.draw_circle(sh_l, r_sh + 1.6 / z, COL_OFFSET)
		c.draw_circle(sh_l, r_sh, COL_BEND if sh_hi else COL_SHADOW)

	# 6. Cápsula de pasos (−  N  +): los botones suman/restan; el CUERPO se
	# arrastra como una barra (la línea de abajo muestra dónde está el valor).
	var pc := c.to_local(lay["pill_center"])
	var pw := float(lay["pill_w"])
	var ph := float(lay["pill_h"])
	var pr := Rect2(pc - Vector2(pw * 0.5, ph * 0.5), Vector2(pw, ph))
	var scrub_hi := hover == "steps_scrub" or drag == "steps_scrub"
	c.draw_rect(pr, COL_PILL_HI if scrub_hi else COL_PILL_BG, true)
	var bw := 26.0 / z
	if hover == "steps_dec":
		c.draw_rect(Rect2(pr.position, Vector2(bw, ph)), COL_PILL_HI, true)
	elif hover == "steps_inc":
		c.draw_rect(Rect2(Vector2(pr.end.x - bw, pr.position.y), Vector2(bw, ph)), COL_PILL_HI, true)
	c.draw_rect(pr, COL_BEND if drag == "steps_scrub" else COL_PILL_BD, false, 1.1 / z)
	# barra de valor (escala logarítmica 1..500: los valores pequeños ocupan más)
	var track := Rect2(Vector2(pr.position.x + bw, pr.end.y - 4.0 / z), Vector2(pw - bw * 2.0, 2.0 / z))
	c.draw_rect(track, COL_TRACK, true)
	var frac := clampf(log(float(maxi(int(lay["steps"]), 1))) / log(500.0), 0.0, 1.0)
	c.draw_rect(Rect2(track.position, Vector2(track.size.x * frac, track.size.y)), COL_BEND, true)
	var font := ThemeDB.fallback_font
	if font:
		var fs := 12
		var c_dec := COL_BEND if hover == "steps_dec" else COL_PILL_TXT
		var c_inc := COL_BEND if hover == "steps_inc" else COL_PILL_TXT
		var dec_l := c.to_local(lay["dec_pt"])
		var inc_l := c.to_local(lay["inc_pt"])
		_text(c, font, dec_l + Vector2(-4.0 / z, 4.0 / z), "−", fs, c_dec, z)
		_text(c, font, pc + Vector2(-20.0 / z, 3.5 / z), str(int(lay["steps"])), fs, COL_PILL_TXT, z, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
		_text(c, font, inc_l + Vector2(-4.0 / z, 4.0 / z), "+", fs, c_inc, z)

		# 7. Etiqueta HUD viva al arrastrar o pasar el ratón por cualquier tirador
		var active_h := drag if drag != "" else hover
		var hud := _hud_text(active_h, lay)
		if hud != "":
			var hsz := font.get_string_size(hud, HORIZONTAL_ALIGNMENT_LEFT, -1, fs) / z
			var hpad := Vector2(12.0 / z, 8.0 / z)
			var hrect := Rect2(pc + Vector2(-(hsz.x + hpad.x) * 0.5, -(ph * 0.5 + hsz.y + hpad.y + 4.0 / z)), hsz + hpad)
			c.draw_rect(hrect, COL_PILL_BG, true)
			c.draw_rect(hrect, COL_BEND if drag != "" else COL_PILL_BD, false, 1.0 / z)
			_text(c, font, hrect.position + Vector2(6.0 / z, hsz.y + 1.0 / z), hud, fs, COL_PILL_TXT, z)
