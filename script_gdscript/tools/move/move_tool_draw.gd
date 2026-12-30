# =============================================================================
# RUTA: res://script_gdscript/tools/move/move_tool_draw.gd
# Dibujo: bounding box pro, tiradores, hover, marquee, guías e hilos de marcos.
# Parte de la herramienta Mover (MoveTool), dividida por capas de herencia:
#   move_tool_core → transform → ops → threading → keyboard → 3d → draw → MoveTool
# El código se movió TAL CUAL desde MoveTool.gd (sin cambios de comportamiento).
# =============================================================================
extends "res://script_gdscript/tools/move/move_tool_3d.gd"


func _draw_hover_shape(c: Node2D) -> void:
	if not is_instance_valid(_hover_shape) or selected_shapes.has(_hover_shape):
		return
	if is_resizing or is_rotating or is_dragging_shape or is_marquee:
		return
	var vp := c.get_viewport()
	var zsc: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var w: float = 1.5 / maxf(zsc, 0.0002)
	var r: Rect2 = _global_rect(_hover_shape)
	var lr := Rect2(c.to_local(r.position), c.to_local(r.end) - c.to_local(r.position))
	c.draw_rect(lr, COLOR_HOVER, false, w)
	var st := String(_hover_shape.get_meta("shape_type", ""))
	if st.begins_with("text"):
		# Baseline cue under the text box
		c.draw_line(Vector2(lr.position.x, lr.end.y), lr.end, COLOR_HOVER, w * 2.0)

## USR-38: si lo seleccionado está DENTRO de un grupo, contorno discontinuo
## del grupo que lo contiene y su nombre: se ve en qué contenedor se trabaja.
func _draw_group_context(c: Node2D) -> void:
	if selected_shapes.is_empty() or selected_shapes.size() > MAX_OUTLINED_SELECTION or is_marquee:
		return
	var first: Node = selected_shapes[0]
	if not is_instance_valid(first):
		return
	var p: Node = first.get_parent()
	if not (p is Node2D) or "artboard_size" in p or String(p.name) in ["VectorDrawingLayer", "ArtboardsContainer"]:
		return
	if not (p.has_meta("shape_type") or p is VectorShape):
		return
	for s in selected_shapes:
		if not is_instance_valid(s) or s.get_parent() != p:
			return
	var vp := c.get_viewport()
	var zsc: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var px: float = 1.0 / maxf(zsc, 0.0002)
	var r: Rect2 = _global_rect(p as Node2D)
	var lr := Rect2(c.to_local(r.position), c.to_local(r.end) - c.to_local(r.position)).grow(3.0 * px)
	var col := Color(COLOR_BBOX.r, COLOR_BBOX.g, COLOR_BBOX.b, 0.7)
	var dash := 4.0 * px
	var pts := [lr.position, Vector2(lr.end.x, lr.position.y), lr.end, Vector2(lr.position.x, lr.end.y)]
	for i in 4:
		c.draw_dashed_line(pts[i], pts[(i + 1) % 4], col, px, dash)
	var font: Font = ThemeDB.fallback_font
	var fs := 11
	c.draw_set_transform(lr.position + Vector2(0, -4.0 * px), 0.0, Vector2(px, px))
	c.draw_string(font, Vector2.ZERO, String(p.name), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Dibuja las guías del imán: líneas de alineación (bordes/centros) que cruzan
## toda la vista + marcas en los bordes exactos, y las barras de separación
## (distribución / hueco igualado) con la distancia en px.
## Guías del imán estilo Figma / Affinity: SOLO el tramo entre la figura y el
## objeto con el que se alinea (antes se alargaba 4000 unidades y cruzaba toda
## la pantalla), con una ✕ pequeña en cada punto alineado, y las separaciones
## iguales con su medida en una pastilla. Grosor y tamaños constantes en
## pantalla a cualquier zoom.
func _dibujar_guias_iman(c: Node2D) -> void:
	var vpg := c.get_viewport()
	var zg: float = vpg.get_canvas_transform().get_scale().x if vpg else 1.0
	zg = maxf(zg, 0.0002)
	var k: float = 1.0 / zg                 # unidades de mundo por píxel de pantalla
	var lw: float = 1.0 * k
	var cross: float = 3.0 * k
	var tick: float = 4.0 * k
	var font := ThemeDB.fallback_font
	var fs: int = maxi(1, int(round(10.0 * k)))
	var mv := _get_macro_rect()

	for g in _snap_guides:
		var coord: float = g["coord"]
		var lo: float = minf(g["a"], g["b"])
		var hi: float = maxf(g["a"], g["b"])
		var col: Color = COLOR_SNAP_RULE if g.get("guide", false) else COLOR_SNAP_GUIDE
		var horiz := String(g["axis"]) != "x"
		var p := func(along: float) -> Vector2:
			return c.to_local(Vector2(along, coord) if horiz else Vector2(coord, along))
		c.draw_line(p.call(lo), p.call(hi), col, lw)
		# ✕ en los extremos de la figura movida y del objeto de referencia
		var marks: Array = [mv.position.x, mv.end.x] if horiz else [mv.position.y, mv.end.y]
		marks.append_array(g.get("marks", []))
		for m in marks:
			var q: Vector2 = p.call(float(m))
			c.draw_line(q + Vector2(-cross, -cross), q + Vector2(cross, cross), col, lw)
			c.draw_line(q + Vector2(-cross, cross), q + Vector2(cross, -cross), col, lw)

	var col_sp := Color(1.0, 0.36, 0.46, 0.98)
	for sp in _snap_spacing:
		var perp: float = sp["perp"]
		var gap_txt := str(roundi(sp["gap"]))
		for seg in sp["segs"]:
			var a0: float = seg[0]
			var a1: float = seg[1]
			var mid: float = (a0 + a1) * 0.5
			var horiz_sp := String(sp["axis"]) == "x"
			var q0 := c.to_local(Vector2(a0, perp) if horiz_sp else Vector2(perp, a0))
			var q1 := c.to_local(Vector2(a1, perp) if horiz_sp else Vector2(perp, a1))
			var nrm := Vector2(0, tick) if horiz_sp else Vector2(tick, 0)
			c.draw_line(q0, q1, col_sp, lw)
			c.draw_line(q0 - nrm, q0 + nrm, col_sp, lw)
			c.draw_line(q1 - nrm, q1 + nrm, col_sp, lw)
			if font:
				_draw_pill(c, c.to_local(Vector2(mid, perp) if horiz_sp else Vector2(perp, mid)), gap_txt, col_sp, font, fs, k)

## Pastilla de medida (fondo de color, texto blanco) centrada en `at`.
func _draw_pill(c: Node2D, at: Vector2, txt: String, bg: Color, font: Font, fs: int, k: float) -> void:
	var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pad := Vector2(5.0 * k, 2.0 * k)
	var r := Rect2(at - ts * 0.5 - pad, ts + pad * 2.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(maxf(1.0, round(4.0 * k))))
	c.draw_style_box(sb, r)
	c.draw_string(font, Vector2(r.position.x + pad.x, r.position.y + pad.y + font.get_ascent(fs)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)

## 13.1 Medidas y distancias inteligentes: muestra distancias al presionar Alt
func _draw_alt_smart_measurements(c: Node2D) -> void:
	var sel_rect := _get_macro_rect()
	if sel_rect.size == Vector2.ZERO or not target_artboard:
		return
	var mgr := ArtboardManager.find(get_tree()) if is_inside_tree() else null
	var ab_rect: Rect2 = mgr.world_rect(target_artboard) if mgr else Rect2(target_artboard.global_position, target_artboard.artboard_size if "artboard_size" in target_artboard else Vector2.ZERO)
	if ab_rect.size == Vector2.ZERO:
		return

	var vpg := c.get_viewport()
	var zg: float = vpg.get_canvas_transform().get_scale().x if vpg else 1.0
	zg = maxf(zg, 0.0002)
	var k: float = 1.0 / zg
	var col := Color(1.0, 0.20, 0.50, 0.95) # magenta sutil
	var font := ThemeDB.fallback_font
	var fs: int = maxi(1, int(round(10.0 * k)))
	var lw: float = 1.2 * k
	var tick: float = 3.0 * k

	var center := sel_rect.get_center()

	# 1. Distancia al borde izquierdo del artboard
	if sel_rect.position.x > ab_rect.position.x:
		var p1 := c.to_local(Vector2(ab_rect.position.x, center.y))
		var p2 := c.to_local(Vector2(sel_rect.position.x, center.y))
		c.draw_line(p1, p2, col, lw)
		c.draw_line(p1 - Vector2(0, tick), p1 + Vector2(0, tick), col, lw)
		c.draw_line(p2 - Vector2(0, tick), p2 + Vector2(0, tick), col, lw)
		var dist_l := roundi(sel_rect.position.x - ab_rect.position.x)
		if font:
			c.draw_string(font, (p1 + p2) * 0.5 - Vector2(0, 4 * k), str(dist_l) + " px", HORIZONTAL_ALIGNMENT_CENTER, -1, fs, col)

	# 2. Distancia al borde derecho del artboard
	if ab_rect.end.x > sel_rect.end.x:
		var p1 := c.to_local(Vector2(sel_rect.end.x, center.y))
		var p2 := c.to_local(Vector2(ab_rect.end.x, center.y))
		c.draw_line(p1, p2, col, lw)
		c.draw_line(p1 - Vector2(0, tick), p1 + Vector2(0, tick), col, lw)
		c.draw_line(p2 - Vector2(0, tick), p2 + Vector2(0, tick), col, lw)
		var dist_r := roundi(ab_rect.end.x - sel_rect.end.x)
		if font:
			c.draw_string(font, (p1 + p2) * 0.5 - Vector2(0, 4 * k), str(dist_r) + " px", HORIZONTAL_ALIGNMENT_CENTER, -1, fs, col)

	# 3. Distancia al borde superior del artboard
	if sel_rect.position.y > ab_rect.position.y:
		var p1 := c.to_local(Vector2(center.x, ab_rect.position.y))
		var p2 := c.to_local(Vector2(center.x, sel_rect.position.y))
		c.draw_line(p1, p2, col, lw)
		c.draw_line(p1 - Vector2(tick, 0), p1 + Vector2(tick, 0), col, lw)
		c.draw_line(p2 - Vector2(tick, 0), p2 + Vector2(tick, 0), col, lw)
		var dist_t := roundi(sel_rect.position.y - ab_rect.position.y)
		if font:
			c.draw_string(font, (p1 + p2) * 0.5 + Vector2(6 * k, 3 * k), str(dist_t) + " px", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

	# 4. Distancia al borde inferior del artboard
	if ab_rect.end.y > sel_rect.end.y:
		var p1 := c.to_local(Vector2(center.x, sel_rect.end.y))
		var p2 := c.to_local(Vector2(center.x, ab_rect.end.y))
		c.draw_line(p1, p2, col, lw)
		c.draw_line(p1 - Vector2(tick, 0), p1 + Vector2(tick, 0), col, lw)
		c.draw_line(p2 - Vector2(tick, 0), p2 + Vector2(tick, 0), col, lw)
		var dist_b := roundi(ab_rect.end.y - sel_rect.end.y)
		if font:
			c.draw_string(font, (p1 + p2) * 0.5 + Vector2(6 * k, 3 * k), str(dist_b) + " px", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

## Solo visible mientras HAY un modificador realmente pulsado (igual que el
## badge de IHTML, que se esconde del todo con mods.length===0) — no un hint
## permanente. draw_preview es un callback de pintado sin InputEvent propio
## (lo dispara queue_redraw, no un evento de teclado/ratón), así que aquí SÍ
## corresponde leer Input.is_key_pressed() directo — no hay "evento actual"
## del que sacar shift_pressed/alt_pressed/ctrl_pressed, mismo criterio que
## _draw_alt_smart_measurements arriba.
func _draw_modifier_hint(c: Node2D) -> void:
	if not (is_resizing or is_rotating or is_dragging_shape):
		return
	var shift := Input.is_key_pressed(KEY_SHIFT)
	var alt := Input.is_key_pressed(KEY_ALT)
	var ctrl := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
	if not (shift or alt or ctrl):
		return

	var parts: Array[String] = []
	if is_resizing:
		if _is_image_only_selection():
			if ctrl:
				parts.append(TranslationServer.translate("Ctrl: estirar imagen"))
			else:
				parts.append(TranslationServer.translate("Normal: proporción fija"))
		else:
			if shift:
				var tx: Node2D = null
				if selected_shapes.size() == 1 and is_instance_valid(selected_shapes[0]):
					tx = selected_shapes[0] if _is_text_shape(selected_shapes[0]) else _letters_of(selected_shapes[0])
				if resize_handle not in ["rc", "lc", "bc", "tc"]:
					parts.append(TranslationServer.translate("Mayús: escala uniforme"))
				elif tx != null:
					parts.append(TranslationServer.translate("Contorno %.1f px") % float(tx.get_meta("stroke_width", 0.0)) if alt else TranslationServer.translate("Negrita %d") % int(tx.get_meta("font_weight", 400)))
				else:
					parts.append(TranslationServer.translate("Mayús: grosor de trazo"))
		if alt and not shift:
			parts.append(TranslationServer.translate("Alt: desde el centro"))
	elif is_rotating:
		if shift:
			parts.append("Shift: 15°")
		elif ctrl:
			parts.append("Ctrl: 1°")
	elif is_dragging_shape:
		if shift and _is_stroke_adjusting and selected_shapes.size() > 0 and is_instance_valid(selected_shapes[0]):
			var s0: Node2D = selected_shapes[0]
			var lt := s0 if _is_text_shape(s0) else _letters_of(s0)
			parts.append(TranslationServer.translate("Contorno %.1f px") % float(lt.get_meta("stroke_width", 0.0)) if lt != null else TranslationServer.translate("Grosor %.1f px") % _get_shape_stroke_width(s0))
		elif shift:
			parts.append(TranslationServer.translate("Mayús: grosor"))
		if alt:
			parts.append(TranslationServer.translate("Alt: duplicar"))
		if ctrl:
			parts.append(TranslationServer.translate("Ctrl: ajustar a grilla"))

	if parts.is_empty():
		return

	var vp := c.get_viewport()
	var zoom: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	zoom = maxf(zoom, 0.0002)
	var k: float = 1.0 / zoom
	var font := ThemeDB.fallback_font
	var fs: int = maxi(1, int(round(11.0 * k)))
	var pos: Vector2 = c.to_local(canvas.get_global_mouse_position()) + Vector2(16, -16) * k
	var text: String = " · ".join(parts)

	# Contorno oscuro (4 copias desplazadas) + texto claro encima, en vez de
	# una caja de fondo real — evita tener que medir el ancho del texto para
	# dibujar un Rect2 a mano, y se lee igual de bien sobre cualquier fondo.
	var shadow := Color(0, 0, 0, 0.85)
	for off in [Vector2(-1, -1) * k, Vector2(1, -1) * k, Vector2(-1, 1) * k, Vector2(1, 1) * k]:
		c.draw_string(font, pos + off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, shadow)
	c.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.4, 0.8, 1.0, 1.0))

# ── Renderizado del Bounding Box Pro (estilo profesional) ─────────────────────────

const MAX_OUTLINED_SELECTION := 300

## Tiradores del texto en trazado (▶ inicio, ◀ final, ◆ deslizar).
const TextPathHandles = preload("res://script_gdscript/tools/move/text_path_handles.gd")
var _tph := TextPathHandles.new()
## ¿Hay un tirador de esta herramienta en `gm`? (la página no se queda el clic)
func wants_click_at(gm: Vector2) -> bool:
	var z := _view_zoom()
	_tph.line = TextPathHandles.target(selected_shapes)
	if _tph.line != null and _tph.hit(gm, z) != "":
		return true
	_lth.light = LightHandles.target(selected_shapes)
	if _lth.light != null and _lth.hit(gm, z) != "":
		return true
	_tbh.table = TableHandles.target(selected_shapes)
	if _tbh.table != null and not _tbh.hit(gm, z).is_empty():
		return true
	_lyh.layout = _layout_handles_target()
	if _lyh.layout != null and _lyh.hit(gm, z) != "":
		return true
	_shh.shape = ShapeHandles.target(selected_shapes)
	if _shh.shape != null:
		if _shh.hit(gm, z) != "":
			return true
		var sp := canvas.get_viewport().get_canvas_transform() * gm if (is_instance_valid(canvas) and canvas.get_viewport()) else gm
		if _shh.hit_chip(sp) != "":
			return true
	_blh.blend = BlendHandles.target(selected_shapes)
	if _blh.blend != null and _blh.hit(gm, z) != "":
		return true
	_rph.group = RepeatHandles.target(selected_shapes)
	if _rph.group != null and _rph.hit(gm, z) != "":
		return true
	_m3h.model = Model3DHandles.target(selected_shapes)
	if _m3h.model != null and _m3h.hit(gm, z) != "":
		return true
	_m3p.model = Model3DParams.target(selected_shapes)
	if _m3p.model != null and _m3p.hit(gm, z) != "":
		return true
	_evh.host = EnvelopeHandles.target(selected_shapes)
	if _evh.host != null and _evh.hit(gm, z) >= 0:
		return true
	_tph_topo.host = TopologyHandles.target(selected_shapes)
	if _tph_topo.host != null and _tph_topo.hit(gm, z) != "":
		return true
	_pmh.root_layer = ParametricHandles.find_layer(selected_shapes)
	if _pmh.root_layer != null and _pmh.hit(gm, z) != "":
		return true
	_pth.host = PathTextHandles.target(selected_shapes)
	if _pth.host != null and _pth.hit(gm, z):
		return true
	return false

## Tiradores del contenedor seleccionado (margen y separación, como Figma).
const LayoutHandles = preload("res://script_gdscript/tools/move/layout_handles.gd")
var _lyh := LayoutHandles.new()

## Con la línea del degradado en pantalla no salen los tiradores de margen: el
## izquierdo caía justo encima del punto inicial y se llevaba el arrastre.
func _layout_handles_target() -> Node2D:
	return null if is_gradient_mode else LayoutHandles.target(selected_shapes)

func _layout_input(event: InputEvent, gm: Vector2) -> bool:
	_lyh.layout = _layout_handles_target()
	if _lyh.layout == null:
		if _lyh.drag != "":
			_lyh.cancel()
		_lyh.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:   # (también con doble clic: dos arrastres seguidos)
			var h := _lyh.hit(gm, z)
			if h != "":
				_lyh.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _lyh.drag != "":
			_lyh.finish()
			call("_bbox_pass", false)
			call("_update_bounding_box")
			var ic_l := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
			if ic_l and ic_l.has_method("refresh"):
				ic_l.refresh()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _lyh.drag != "":
			_lyh.update(gm)
			call("_update_bounding_box")
			canvas.queue_redraw()
			return true
		var hv := _lyh.hit(gm, z)
		if hv != _lyh.hover:
			_lyh.hover = hv
			Input.set_default_cursor_shape((Input.CURSOR_HSIZE if _lyh.is_horizontal(hv) else Input.CURSOR_VSIZE) if hv != "" else Input.CURSOR_ARROW)
			canvas.queue_redraw()
	return false

## Tiradores de la luz seleccionada (alcance, dirección, apertura).
const LightHandles = preload("res://script_gdscript/tools/move/light_handles.gd")
var _lth := LightHandles.new()

## Tiradores paramétricos en lienzo para Polígonos, Estrellas, Rectángulos y Arcos.
const ShapeHandles = preload("res://script_gdscript/tools/move/shape_handles.gd")
var _shh := ShapeHandles.new()

func _shape_handle_input(event: InputEvent, gm: Vector2) -> bool:
	_shh.shape = ShapeHandles.target(selected_shapes)
	if _shh.shape == null:
		if _shh.drag != "":
			_shh.cancel()
		_shh.hover = ""
		_shh.hover_chip = ""
		return false
	var z := _view_zoom()
	var sp := canvas.get_viewport().get_canvas_transform() * gm if (is_instance_valid(canvas) and canvas.get_viewport()) else gm
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click:
			var ch := _shh.hit_chip(sp)
			if ch != "":
				if _shh.trigger_chip(ch, canvas):
					call("_update_bounding_box")
					canvas.queue_redraw()
					return true
			var h := _shh.hit(gm, z)
			if h != "":
				_shh.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _shh.drag != "":
			_shh.finish()
			call("_bbox_pass", false)
			call("_update_bounding_box")
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _shh.drag != "":
			if _shh.update(gm):
				call("_update_bounding_box")
				canvas.queue_redraw()
			return true
		var hv := _shh.hit(gm, z)
		var hch := _shh.hit_chip(sp) if hv == "" else ""
		if hv != _shh.hover or hch != _shh.hover_chip:
			_shh.hover = hv
			_shh.hover_chip = hch
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if (hv != "" or hch != "") else Input.CURSOR_ARROW)
			canvas.queue_redraw()
	return false

func _light_input(event: InputEvent, gm: Vector2) -> bool:
	_lth.light = LightHandles.target(selected_shapes)
	if _lth.light == null:
		if _lth.drag != "":
			_lth.cancel()
		_lth.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click:
			var h := _lth.hit(gm, z)
			if h != "":
				_lth.begin(h)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _lth.drag != "":
			_lth.finish()
			call("_bbox_pass", false)
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _lth.drag != "":
			_lth.update(gm)
			canvas.queue_redraw()
			return true
		var hv := _lth.hit(gm, z)
		if hv != _lth.hover:
			_lth.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hv != "" else Input.CURSOR_ARROW)
			canvas.queue_redraw()
	return false

## Tiradores directos en el lienzo para Fusión / 3D Falso (espina, curvatura, profundidad, pasos).
const BlendHandles = preload("res://script_gdscript/tools/move/blend_handles.gd")
var _blh := BlendHandles.new()

func _blend_handle_input(event: InputEvent, gm: Vector2) -> bool:
	_blh.blend = BlendHandles.target(selected_shapes)
	if _blh.blend == null:
		if _blh.drag != "":
			_blh.cancel()
		_blh.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click:
			var h := _blh.hit(gm, z)
			if h == "steps_dec" or h == "steps_inc":
				_blh.trigger_step_button(h, event.shift_pressed or Input.is_key_pressed(KEY_SHIFT))
				call("_update_bounding_box")
				var ic_b := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
				if ic_b and ic_b.has_method("refresh"):
					ic_b.refresh()
				canvas.queue_redraw()
				return true
			if h != "":
				_blh.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _blh.drag != "":
			_blh.finish()
			call("_bbox_pass", false)
			call("_update_bounding_box")
			var ic_b2 := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
			if ic_b2 and ic_b2.has_method("refresh"):
				ic_b2.refresh()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _blh.drag != "":
			_blh.update(gm, z)
			call("_update_bounding_box")
			canvas.queue_redraw()
			return true
		var hv := _blh.hit(gm, z)
		if hv != _blh.hover:
			_blh.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_HSIZE if hv == "steps_scrub" else (Input.CURSOR_POINTING_HAND if hv != "" else Input.CURSOR_ARROW))
			canvas.queue_redraw()
	return false

## Tiradores de «Repetir» (copias, separación, radio, eje, zona).
const RepeatHandles = preload("res://script_gdscript/tools/move/repeat_handles.gd")
var _rph := RepeatHandles.new()

func _repeat_changed() -> void:
	call("_update_bounding_box")
	var ic_r := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
	if ic_r and ic_r.has_method("refresh"):
		ic_r.refresh()
	canvas.queue_redraw()

func _repeat_handle_input(event: InputEvent, gm: Vector2) -> bool:
	var tgt := RepeatHandles.target(selected_shapes)
	if tgt != _rph.group and _rph.drag != "":
		_rph.cancel()
	_rph.group = tgt
	if tgt == null:
		_rph.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var h := _rph.hit(gm, z)
			if h == "":
				return false
			if not _rph.click(h, event.shift_pressed or Input.is_key_pressed(KEY_SHIFT)):
				_rph.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
			else:
				_repeat_changed()
			return true
		if _rph.drag != "":
			_rph.finish()
			call("_bbox_pass", false)
			_repeat_changed()
			return true
	elif event is InputEventMouseMotion:
		if _rph.drag != "":
			_rph.update(gm, z)
			call("_update_bounding_box")
			canvas.queue_redraw()
			return true
		var hv := _rph.hit(gm, z)
		if hv != _rph.hover:
			_rph.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_HSIZE if hv.begins_with("scrub") else (Input.CURSOR_POINTING_HAND if hv != "" else Input.CURSOR_ARROW))
			canvas.queue_redraw()
	return false

## Barra de navegación 3D junto al modelo seleccionado (orbitar, desplazar,
## zoom, luz, proyección, encuadrar, restablecer, editar en 3D).
const Model3DHandles = preload("res://script_gdscript/tools/move/model3d_handles.gd")
const Model3DParams = preload("res://script_gdscript/tools/move/model3d_param_handles.gd")
var _m3h := Model3DHandles.new()
var _m3p := Model3DParams.new()

## Tiradores paramétricos 3D (profundidad, bisel, ángulo, lados, eje, sombra).
## Fuera del modo edición 3D (allí el clic orbita / posa).
func _model3d_param_input(event: InputEvent, gm: Vector2) -> bool:
	var tgt: Node2D = null if is_instance_valid(active_3d_model) else Model3DParams.target(selected_shapes)
	if tgt != _m3p.model and _m3p.drag != "":
		_m3p.cancel()
	_m3p.model = tgt
	if tgt == null:
		_m3p.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click:
			var h := _m3p.hit(gm, z)
			if h != "":
				_m3p.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _m3p.drag != "":
			_m3p.finish()
			call("_bbox_pass", false)
			call("_update_bounding_box")
			var ic := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
			if ic and ic.has_method("refresh"):
				ic.refresh()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _m3p.drag != "":
			_m3p.update(gm, z, event.shift_pressed)
			canvas.queue_redraw()
			return true
		var hv := _m3p.hit(gm, z)
		if hv != _m3p.hover:
			_m3p.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hv != "" else Input.CURSOR_ARROW)
			canvas.queue_redraw()
		return hv != ""
	return false

func _model3d_bar_input(event: InputEvent, gm: Vector2) -> bool:
	var tgt: Node2D = active_3d_model if is_instance_valid(active_3d_model) else Model3DHandles.target(selected_shapes)
	if tgt != _m3h.model and _m3h.drag != "":
		_m3h.cancel()
	_m3h.model = tgt
	if tgt == null:
		_m3h.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var h := _m3h.hit(gm, z)
			if h != "":
				_m3h.press(h, gm, self)
				canvas.queue_redraw()
				return true
		elif _m3h.drag != "":
			_m3h.finish()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _m3h.drag != "":
			_m3h.update(gm, z)
			canvas.queue_redraw()
			return true
		var hv := _m3h.hit(gm, z)
		if hv != _m3h.hover:
			_m3h.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hv != "" else Input.CURSOR_ARROW)
			canvas.queue_redraw()
		if hv != "":
			return true
	return _model3d_param_input(event, gm)

## Tiradores directos en el lienzo para Envolvente, Topología y Cotas CAD Paramétricas.
const EnvelopeHandles = preload("res://script_gdscript/tools/move/envelope_handles.gd")
const TopologyHandles = preload("res://script_gdscript/tools/move/topology_handles.gd")
const ParametricHandles = preload("res://script_gdscript/tools/move/parametric_handles.gd")
const PathTextHandles = preload("res://script_gdscript/tools/move/path_text_handles.gd")
var _evh := EnvelopeHandles.new()
var _tph_topo := TopologyHandles.new()
var _pmh := ParametricHandles.new()
var _pth := PathTextHandles.new()
## Ctrl+Z de estos cuatro tiradores (foto al empezar, paso al soltar).
const HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")
const _TSFx = preload("res://script_gdscript/text/text_shape_fx.gd")
var _adv_before: Array = []

## Texto con forma: rehacer su dibujo tras deshacer/rehacer.
static func _resync_shape_text(n: Node) -> void:
	if is_instance_valid(n) and _TSFx.has_shape(n):
		_TSFx.sync(n)

## Foto de la capa CAD: su sistema de restricciones + las figuras que mueve.
func _cad_snapshot(layer: Node) -> Array:
	return ParametricHandles.snapshot_layer(layer)

## Esc durante el arrastre de envolvente / malla / cota / texto en trazado:
## vuelve a la foto del inicio sin dejar paso de Ctrl+Z. true si cancelo.
func _cancel_advanced_drag() -> bool:
	if _m3h.drag != "" or _m3p.drag != "":
		_m3h.cancel()
		_m3p.cancel()
		canvas.queue_redraw()
		return true
	var dragging := _evh.drag_idx >= 0 or _tph_topo.drag_pin_id != "" \
		or _pmh.drag_constraint_id != "" or _pth.dragging
	if not dragging:
		return false
	var resync_nodes: Array = [_evh.host, _tph_topo.host, _pth.host]
	var cad_layer := _pmh.root_layer if _pmh.drag_constraint_id != "" else null
	if _evh.drag_idx >= 0: _evh.finish()
	if _tph_topo.drag_pin_id != "": _tph_topo.finish()
	if _pmh.drag_constraint_id != "": _pmh.finish()
	if _pth.dragging: _pth.finish()
	HandleUndo.restore(_adv_before)
	_adv_before = []
	for n in resync_nodes:
		_resync_shape_text(n)
		if is_instance_valid(n) and PathTextHandles.TOP.is_path_text(n):
			PathTextHandles.TOP.sync(n)
	if cad_layer != null:
		ParametricHandles.refresh_panel(cad_layer)
	call("_bbox_pass", false)
	call("_update_bounding_box")
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	canvas.queue_redraw()
	return true

func _advanced_handles_input(event: InputEvent, gm: Vector2) -> bool:
	var z := _view_zoom()
	# 1. Envolvente interactiva (Envelope Warp)
	_evh.host = EnvelopeHandles.target(selected_shapes)
	if _evh.host != null:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var idx := _evh.hit(gm, z)
				if idx >= 0:
					_adv_before = HandleUndo.snapshot([_evh.host], [EnvelopeHandles.EnvelopeWarp.META])
					_evh.begin(idx)
					call("_bbox_pass", true)
					canvas.queue_redraw()
					return true
			elif _evh.drag_idx >= 0:
				var ev_host := _evh.host
				_evh.finish()
				HandleUndo.commit("Envolvente · mover punto", _adv_before,
					HandleUndo.snapshot([ev_host], [EnvelopeHandles.EnvelopeWarp.META]),
					func() -> void: _resync_shape_text(ev_host))
				_adv_before = []
				call("_bbox_pass", false)
				call("_update_bounding_box")
				canvas.queue_redraw()
				return true
		elif event is InputEventMouseMotion:
			if _evh.drag_idx >= 0:
				_evh.update(gm)
				canvas.queue_redraw()
				return true
			var hv := _evh.hit(gm, z)
			if hv != _evh.hover_idx:
				_evh.hover_idx = hv
				Input.set_default_cursor_shape(Input.CURSOR_DRAG if hv >= 0 else Input.CURSOR_ARROW)
				canvas.queue_redraw()
	# 2. Deformación por topología (pins en lienzo)
	_tph_topo.host = TopologyHandles.target(selected_shapes)
	if _tph_topo.host != null:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var pid := _tph_topo.hit(gm, z)
				if pid != "":
					_adv_before = HandleUndo.snapshot([_tph_topo.host], [TopologyHandles.Topo.META])
					_tph_topo.begin(pid)
					call("_bbox_pass", true)
					canvas.queue_redraw()
					return true
			elif _tph_topo.drag_pin_id != "":
				var tp_host := _tph_topo.host
				_tph_topo.finish()
				HandleUndo.commit("Malla · mover chincheta", _adv_before,
					HandleUndo.snapshot([tp_host], [TopologyHandles.Topo.META]),
					func() -> void: _resync_shape_text(tp_host))
				_adv_before = []
				call("_bbox_pass", false)
				canvas.queue_redraw()
				return true
		elif event is InputEventMouseMotion:
			if _tph_topo.drag_pin_id != "":
				_tph_topo.update(gm)
				canvas.queue_redraw()
				return true
			var phv := _tph_topo.hit(gm, z)
			if phv != _tph_topo.hover_pin_id:
				_tph_topo.hover_pin_id = phv
				Input.set_default_cursor_shape(Input.CURSOR_DRAG if phv != "" else Input.CURSOR_ARROW)
				canvas.queue_redraw()
	# 3. Cotas paramétricas CAD arrastrables en lienzo
	_pmh.root_layer = ParametricHandles.find_layer(selected_shapes)
	if _pmh.root_layer != null:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var cid := _pmh.hit(gm, z)
				if cid != "":
					_adv_before = _cad_snapshot(_pmh.root_layer)
					_pmh.begin(cid, gm, z)
					call("_bbox_pass", true)
					canvas.queue_redraw()
					return true
			elif _pmh.drag_constraint_id != "":
				var cad_layer := _pmh.root_layer
				_pmh.finish()
				HandleUndo.commit("CAD · cambiar cota", _adv_before, _cad_snapshot(cad_layer),
					func() -> void: ParametricHandles.refresh_panel(cad_layer))
				_adv_before = []
				call("_bbox_pass", false)
				call("_update_bounding_box")
				canvas.queue_redraw()
				return true
		elif event is InputEventMouseMotion:
			if _pmh.drag_constraint_id != "":
				_pmh.update(gm)
				call("_update_bounding_box")
				canvas.queue_redraw()
				return true
			var chv := _pmh.hit(gm, z)
			if chv != _pmh.hover_constraint_id:
				_pmh.hover_constraint_id = chv
				_pmh.update_cursor(z)
				canvas.queue_redraw()
	# 4. Tiradores directos en lienzo para Texto en trazado (Path)
	_pth.host = PathTextHandles.target(selected_shapes)
	if _pth.host != null:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var pkind := _pth.hit_kind(gm, z)
				if pkind != "":
					_adv_before = HandleUndo.snapshot([_pth.host], [PathTextHandles.TOP.META])
					_pth.begin(pkind)
					call("_bbox_pass", true)
					canvas.queue_redraw()
					return true
			elif _pth.dragging:
				var pt_host := _pth.host
				_pth.finish()
				HandleUndo.commit("Texto en trazado · mover", _adv_before,
					HandleUndo.snapshot([pt_host], [PathTextHandles.TOP.META]),
					func() -> void:
						if is_instance_valid(pt_host):
							PathTextHandles.TOP.sync(pt_host))
				_adv_before = []
				call("_bbox_pass", false)
				var ic_p := canvas.get_node_or_null("/root/InspectorCore") if is_instance_valid(canvas) else null
				if ic_p and ic_p.has_method("refresh"):
					ic_p.refresh()
				canvas.queue_redraw()
				return true
		elif event is InputEventMouseMotion:
			if _pth.dragging:
				_pth.update(gm)
				canvas.queue_redraw()
				return true
			var phk := _pth.hit_kind(gm, z)
			if phk != _pth.hover_kind:
				_pth.hover_kind = phk
				Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if phk != "" else Input.CURSOR_ARROW)
				canvas.queue_redraw()
	return false

## Tiradores de tabla (ancho de columnas / alto de filas, VAL-56).
const TableHandles = preload("res://script_gdscript/tools/move/table_handles.gd")
var _tbh := TableHandles.new()

## Ratón sobre los tiradores de la tabla seleccionada. true si lo consume.
func _table_input(event: InputEvent, gm: Vector2) -> bool:
	_tbh.table = TableHandles.target(selected_shapes)
	if _tbh.table == null:
		if not _tbh.drag.is_empty():
			_tbh.cancel()
		_tbh.hover = {}
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click:
			var h := _tbh.hit(gm, z)
			if not h.is_empty():
				_tbh.begin(h, gm)
				call("_bbox_pass", true)
				canvas.queue_redraw()
				return true
		elif not event.pressed and not _tbh.drag.is_empty():
			_tbh.finish(gm)
			call("_bbox_pass", false)
			_update_bounding_box()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if not _tbh.drag.is_empty():
			_tbh.update(gm)
			_update_bounding_box()
			canvas.queue_redraw()
			return true
		var hv := _tbh.hit(gm, z)
		if hv != _tbh.hover:
			_tbh.hover = hv
			Input.set_default_cursor_shape(Input.CURSOR_HSIZE if String(hv.get("kind", "")) == "col" else (Input.CURSOR_VSIZE if not hv.is_empty() else Input.CURSOR_ARROW))
			canvas.queue_redraw()
	return false

func _view_zoom() -> float:
	var vp := canvas.get_viewport() if is_instance_valid(canvas) else null
	return vp.get_canvas_transform().get_scale().x if vp else 1.0

## Ratón sobre los tiradores del texto en trazado. true si lo consume.
func _text_path_input(event: InputEvent, gm: Vector2) -> bool:
	_tph.line = TextPathHandles.target(selected_shapes)
	if _tph.line == null:
		if _tph.drag != "":
			_tph.cancel()
		_tph.hover = ""
		return false
	var z := _view_zoom()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not event.double_click and not event.shift_pressed:   # Mayús: grosor
			var k := _tph.hit(gm, z)
			if k != "":
				_tph.begin(k, gm, z)
				canvas.queue_redraw()
				return true
		elif not event.pressed and _tph.drag != "":
			_tph.finish()
			canvas.queue_redraw()
			return true
	elif event is InputEventMouseMotion:
		if _tph.drag != "":
			_tph.update(gm)
			canvas.queue_redraw()
			return true
		var hv := _tph.hit(gm, z)
		if hv != _tph.hover:
			_tph.hover = hv
			canvas.queue_redraw()
	return false

func draw_preview(c: Node2D) -> void:
	if not is_instance_valid(c):
		return

	if not is_marquee:
		_tph.line = TextPathHandles.target(selected_shapes)
		if _tph.line != null:
			_tph.draw(c, _view_zoom())

	if is_marquee:
		var sl: Vector2 = c.to_local(marquee_start)
		var el: Vector2 = c.to_local(marquee_end)
		var r: Rect2 = Rect2(sl, el - sl).abs()
		var zsc: float = c.get_viewport().get_canvas_transform().get_scale().x if c.get_viewport() else 1.0
		var lw: float = 1.0 / maxf(zsc, 0.0002)   # px de pantalla a cualquier zoom
		c.draw_rect(r, COLOR_MARQUEE_F, true)
		c.draw_rect(r, COLOR_MARQUEE_S, false, lw)
		return

	_draw_hover_shape(c)
	_draw_group_context(c)
	_tbh.table = TableHandles.target(selected_shapes)
	if _tbh.table != null:
		_tbh.draw(c, _view_zoom())
	_lth.light = LightHandles.target(selected_shapes)
	if _lth.light != null:
		_lth.draw(c, _view_zoom())
	_lyh.layout = _layout_handles_target()
	if _lyh.layout != null:
		_lyh.draw(c, _view_zoom())
	_shh.shape = ShapeHandles.target(selected_shapes)
	if _shh.shape != null:
		_shh.draw(c, _view_zoom())
	_blh.blend = BlendHandles.target(selected_shapes)
	if _blh.blend != null:
		_blh.draw(c, _view_zoom())
	_rph.group = RepeatHandles.target(selected_shapes)
	if _rph.group != null:
		_rph.draw(c, _view_zoom())
	_m3h.model = active_3d_model if is_instance_valid(active_3d_model) else Model3DHandles.target(selected_shapes)
	if _m3h.model != null:
		_m3h.draw(c, _view_zoom(), is_instance_valid(active_3d_model))
	_m3p.model = null if is_instance_valid(active_3d_model) else Model3DParams.target(selected_shapes)
	if _m3p.model != null:
		_m3p.draw(c, _view_zoom())
	_evh.host = EnvelopeHandles.target(selected_shapes)
	if _evh.host != null:
		_evh.draw(c, _view_zoom())
	_tph_topo.host = TopologyHandles.target(selected_shapes)
	if _tph_topo.host != null:
		_tph_topo.draw(c, _view_zoom())
	_pmh.root_layer = ParametricHandles.find_layer(selected_shapes)
	if _pmh.root_layer != null:
		_pmh.draw(c, _view_zoom())
	_pth.host = PathTextHandles.target(selected_shapes)
	if _pth.host != null:
		_pth.draw(c, _view_zoom())

	# Guías del imán inteligente (solo mientras se arrastra una figura)
	if is_dragging_shape and (not _snap_guides.is_empty() or not _snap_spacing.is_empty()):
		_dibujar_guias_iman(c)

	# 13.1 Medidas y distancias inteligentes al presionar Alt
	if selected_shapes.size() > 0 and Input.is_key_pressed(KEY_ALT) and not is_dragging_shape and not is_resizing and not is_rotating:
		_draw_alt_smart_measurements(c)

	# Insignia de modificadores activos — mismo propósito que IHTML
	# (js/workspace/bounding-box.js, .bb-modifier-badge): feedback visual de
	# qué hace cada tecla mientras se arrastra, sin tener que memorizarlas.
	_draw_modifier_hint(c)

	# NOTA: El recuadro principal + handles de resize/rotate ya no se dibujan aquí.
	# Los renderiza boundingbox.tscn (instancia real del pool), ver bounding_box.gd.
	# Contorno de cada figura solo con selecciones manejables: con miles se
	# solapan en una mancha y calcular su caja en CADA fotograma costaba
	# ~100 ms con 10 000 seleccionadas (queda el recuadro general).
	if selected_shapes.size() > 1 and selected_shapes.size() <= MAX_OUTLINED_SELECTION:
		# Grosor CONSTANTE en pantalla (≈1.25 px) a cualquier zoom — como un editor profesional /
		# editor profesional. El zoom REAL es el del viewport (la cámara no escala el nodo
		# Canvas, escala el viewport).
		var vp := c.get_viewport()
		var zsc: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
		var outline_width: float = 1.25 / maxf(zsc, 0.0002)
		for shape in selected_shapes:
			if is_instance_valid(shape):
				var s_rect: Rect2 = _global_rect(shape)
				var s_lrect: Rect2 = Rect2(c.to_local(s_rect.position), c.to_local(s_rect.end) - c.to_local(s_rect.position))
				c.draw_rect(s_lrect, Color(COLOR_BBOX.r, COLOR_BBOX.g, COLOR_BBOX.b, 0.3), false, outline_width)

	# Previsualización de hilos y encadenamiento de párrafos (Text Threading)
	_draw_paragraph_threads(c)
	if is_dragging_thread:
		_draw_threading_drag_preview(c)

func _draw_paragraph_threads(c: Node2D) -> void:
	if selected_shapes.is_empty():
		return
	var vp := c.get_viewport()
	var zsc: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var lw: float = 1.5 / maxf(zsc, 0.0002)
	var arrow_sz: float = 6.0 / maxf(zsc, 0.0002)
	var col_line := Color(0.18, 0.65, 0.98, 0.85)

	var drawn_pairs := {}
	for s in selected_shapes:
		if not is_instance_valid(s) or not s.has_meta("shape_type") or str(s.get_meta("shape_type")) != "text_paragraph":
			continue
		var chain := ParagraphThreading.get_chain(s)
		for i in range(chain.size() - 1):
			var cur := chain[i]
			var nxt := chain[i + 1]
			if not is_instance_valid(cur) or not is_instance_valid(nxt):
				continue
			var pair_key := str(cur.get_instance_id()) + "->" + str(nxt.get_instance_id())
			if drawn_pairs.has(pair_key):
				continue
			drawn_pairs[pair_key] = true

			var p1: Vector2 = c.to_local(ParagraphThreading.get_out_port_rect(cur, zsc).get_center())
			var nxt_gpos: Vector2 = nxt.global_position
			var p2: Vector2 = c.to_local(nxt_gpos + Vector2(10.0 / maxf(zsc, 0.0002), 10.0 / maxf(zsc, 0.0002)))

			var ctrl_dx := absf(p2.x - p1.x) * 0.5 + 20.0 / maxf(zsc, 0.0002)
			var c1 := p1 + Vector2(ctrl_dx, 0.0)
			var c2 := p2 - Vector2(ctrl_dx, 0.0)

			var pts := PackedVector2Array()
			const STEPS := 16
			for step in range(STEPS + 1):
				var t := float(step) / float(STEPS)
				var it := 1.0 - t
				var pt := it*it*it*p1 + 3.0*it*it*t*c1 + 3.0*it*t*t*c2 + t*t*t*p2
				pts.append(pt)

			c.draw_polyline(pts, col_line, lw, true)
			if pts.size() >= 2:
				var dir := (p2 - pts[pts.size() - 2]).normalized()
				var norm := Vector2(-dir.y, dir.x)
				var a1 := p2 - dir * arrow_sz + norm * (arrow_sz * 0.5)
				var a2 := p2 - dir * arrow_sz - norm * (arrow_sz * 0.5)
				c.draw_colored_polygon(PackedVector2Array([p2, a1, a2]), col_line)

func _draw_threading_drag_preview(c: Node2D) -> void:
	if not is_dragging_thread or not is_instance_valid(thread_source_frame):
		return
	var vp := c.get_viewport()
	var zsc: float = vp.get_canvas_transform().get_scale().x if vp else 1.0
	var lw: float = 1.8 / maxf(zsc, 0.0002)
	var col_drag := Color(0.2, 0.8, 1.0, 0.9)
	var col_dash := Color(0.2, 0.8, 1.0, 0.5)

	var p1: Vector2 = c.to_local(ParagraphThreading.get_out_port_rect(thread_source_frame, zsc).get_center())
	var p2: Vector2 = c.to_local(thread_target_pos)

	var ctrl_dx := absf(p2.x - p1.x) * 0.5 + 20.0 / maxf(zsc, 0.0002)
	var c1 := p1 + Vector2(ctrl_dx, 0.0)
	var c2 := p2 - Vector2(ctrl_dx, 0.0)
	var pts := PackedVector2Array()
	const STEPS := 20
	for step in range(STEPS + 1):
		var t := float(step) / float(STEPS)
		var it := 1.0 - t
		var pt := it*it*it*p1 + 3.0*it*it*t*c1 + 3.0*it*t*t*c2 + t*t*t*p2
		pts.append(pt)

	c.draw_polyline(pts, col_drag, lw, true)

	var target_shape: Node2D = _shape_at(thread_target_pos)
	if is_instance_valid(target_shape) and target_shape != thread_source_frame and target_shape.has_meta("shape_type") and str(target_shape.get_meta("shape_type")) == "text_paragraph":
		var target_rect: Rect2 = _global_rect(target_shape)
		var ltr: Rect2 = Rect2(c.to_local(target_rect.position), c.to_local(target_rect.end) - c.to_local(target_rect.position))
		c.draw_rect(ltr, Color(0.2, 0.9, 0.4, 0.25), true)
		c.draw_rect(ltr, Color(0.2, 0.9, 0.4, 0.9), false, lw * 1.5)
		c.draw_circle(p2, 6.0 / maxf(zsc, 0.0002), Color(0.2, 0.9, 0.4, 1.0))
	else:
		var w: float = float(thread_source_frame.get_meta("width", 350.0))
		var h: float = float(thread_source_frame.get_meta("height", 100.0))
		var preview_r := Rect2(p2, Vector2(w, h))
		c.draw_rect(preview_r, Color(0.2, 0.8, 1.0, 0.1), true)
		c.draw_rect(preview_r, col_dash, false, lw)
		c.draw_circle(p2, 5.0 / maxf(zsc, 0.0002), col_drag)
