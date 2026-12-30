# =============================================================================
# RUTA: res://script_gdscript/tools/move/move_tool_transform.gd
# Transformaciones: redimensionado (vectores, texto, imágenes), rotación e imán
# inteligente (guías de alineación).
# Parte de la herramienta Mover (MoveTool), dividida por capas de herencia:
#   move_tool_core → transform → ops → threading → keyboard → 3d → draw → MoveTool
# El código se movió TAL CUAL desde MoveTool.gd (sin cambios de comportamiento).
# =============================================================================
extends "res://script_gdscript/tools/move/move_tool_core.gd"


# ── Redimensionado Geométrico Avanzado de Vectores y Texto ────────────────────

func _apply_resize(gm: Vector2, mods: Dictionary = {}) -> void:
	var shift: bool = mods.get("shift", Input.is_key_pressed(KEY_SHIFT))
	var alt: bool = mods.get("alt", Input.is_key_pressed(KEY_ALT))
	var ctrl: bool = mods.get("ctrl", Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META))
	var delta: Vector2 = gm - transform_initial_mouse
	var ow: float = transform_macro_rect.size.x
	var oh: float = transform_macro_rect.size.y
	if ow < 1.0: ow = 1.0
	if oh < 1.0: oh = 1.0

	var rect_pos: Vector2 = transform_macro_rect.position
	var rect_end: Vector2 = transform_macro_rect.end
	var rect_center: Vector2 = transform_macro_rect.get_center()

	var pivot: Vector2 = rect_center
	var sx: float = 1.0
	var sy: float = 1.0

	match resize_handle:
		"rc":
			sx = (ow + delta.x) / ow
			pivot = Vector2(rect_pos.x, rect_center.y)
		"lc":
			sx = (ow - delta.x) / ow
			pivot = Vector2(rect_end.x, rect_center.y)
		"bc":
			sy = (oh + delta.y) / oh
			pivot = Vector2(rect_center.x, rect_pos.y)
		"tc":
			sy = (oh - delta.y) / oh
			pivot = Vector2(rect_center.x, rect_end.y)
		"br":
			sx = (ow + delta.x) / ow
			sy = (oh + delta.y) / oh
			pivot = rect_pos
		"bl":
			sx = (ow - delta.x) / ow
			sy = (oh + delta.y) / oh
			pivot = Vector2(rect_end.x, rect_pos.y)
		"tr":
			sx = (ow + delta.x) / ow
			sy = (oh - delta.y) / oh
			pivot = Vector2(rect_pos.x, rect_end.y)
		"tl":
			sx = (ow - delta.x) / ow
			sy = (oh - delta.y) / oh
			pivot = rect_end

	if alt:
		pivot = rect_center
		if resize_handle in ["rc", "lc", "br", "bl", "tr", "tl"]:
			sx = (ow + (delta.x if resize_handle in ["rc", "br", "tr"] else -delta.x) * 2.0) / ow
		if resize_handle in ["bc", "tc", "br", "bl", "tr", "tl"]:
			sy = (oh + (delta.y if resize_handle in ["bc", "br", "bl"] else -delta.y) * 2.0) / oh

	# 13.2 Shift + Arrastrar borde: ajustar grosor de trazo de forma contextual
	if shift and resize_handle in ["rc", "lc", "bc", "tc"]:
		_is_stroke_adjusting = true
		# Signo igual que sx/sy más arriba (rc/bc suman delta, lc/tc lo restan):
		# "arrastrar el handle hacia afuera del centro = engrosar" debe sentirse
		# igual en los 4 bordes. Sin este flip, lc/tc quedaban invertidos (tirar
		# hacia afuera adelgazaba en vez de engrosar) — bug real reportado por
		# el usuario ("shift con drag para grosor no funciona bien").
		var raw_delta: float = delta.x if resize_handle in ["rc", "lc"] else delta.y
		var dir_sign: float = 1.0 if resize_handle in ["rc", "bc"] else -1.0
		var stroke_delta: float = raw_delta * dir_sign * 0.15
		# Shift = only the dragged side (shapes with per-side strokes);
		# Shift+Alt = the four sides together.
		var side_idx: int = {"tc": 0, "rc": 1, "bc": 2, "lc": 3}[resize_handle]
		for shape in selected_shapes:
			if not is_instance_valid(shape):
				continue
			var snap_s: Dictionary = transform_initial_states.get(shape, {})
			# TEXTO: su «grosor» es el peso de la letra (100–900, cada ~25 px
			# de arrastre un paso); con Shift+Alt, el contorno del texto.
			var line_t: Node2D = shape
			var letters := _letters_of(shape)
			if letters != null:   # texto en trazado: sus letras
				shape = letters
				snap_s = snap_s.get("letters", {})
			if _is_text_shape(shape):
				if alt:
					if not shape.has_meta("stroke_color"):
						InspectorCore._write(shape, "stroke_color", InspectorCore._read(shape, "stroke_color"))
					var tw0: float = float(snap_s.get("stroke_width", float(shape.get_meta("stroke_width", 0.0))))
					InspectorCore._write(shape, "stroke_width", maxf(0.0, tw0 + stroke_delta))
				else:
					var w0: int = int(snap_s.get("font_weight", int(shape.get_meta("font_weight", 400))))
					var nw: int = clampi(w0 + int(round(raw_delta * dir_sign / 25.0)) * 100, 100, 900)
					if nw != int(shape.get_meta("font_weight", 400)):
						InspectorCore._write(shape, "font_weight", nw)
				if letters != null:
					_letters_changed(line_t)
				continue
			var init_w: float = float(snap_s["stroke_width"]) if snap_s.has("stroke_width") else _get_shape_stroke_width(shape)
			if not alt and shape.has_method("set_side_width"):
				var sides: Vector4 = snap_s.get("stroke_sides", Vector4(-1, -1, -1, -1))
				for i in 4:
					if sides[i] < 0.0:
						sides[i] = init_w
				sides[side_idx] = maxf(0.0, sides[side_idx] + stroke_delta)
				shape.stroke_sides = sides
				continue
			var new_w: float = maxf(0.5, init_w + stroke_delta)
			_set_shape_stroke_width(shape, new_w)
			if shape.has_method("clear_side_strokes"):
				shape.clear_side_strokes()
		_update_bounding_box()
		canvas.queue_redraw()
		return

	if shift and resize_handle not in ["rc", "lc", "bc", "tc"]:
		var uniform_scale: float = max(abs(sx), abs(sy))
		sx = uniform_scale * sign(sx)
		sy = uniform_scale * sign(sy)

	# Regla de escalado para imágenes (Sprite2D):
	# - Sin Control: escala exactamente proporcional sin estirar nada la imagen.
	# - Con Control: permite estirar libremente en anchura o altura.
	var is_image_only: bool = _is_image_only_selection()
	if is_image_only and not ctrl:
		var u: float = 1.0
		if resize_handle in ["rc", "lc"]:
			u = abs(sx)
		elif resize_handle in ["bc", "tc"]:
			u = abs(sy)
		else:
			u = max(abs(sx), abs(sy))
		sx = u * sign(sx if abs(sx) > 0.001 else 1.0)
		sy = u * sign(sy if abs(sy) > 0.001 else 1.0)

	if abs(sx) < 0.01: sx = 0.01 * sign(sx)
	if abs(sy) < 0.01: sy = 0.01 * sign(sy)

	_scale_targets(pivot, sx, sy, shift, alt, ctrl, is_image_only)

const _AutoLayoutT = preload("res://script_gdscript/shapes/auto_layout.gd")
const _RepeatT = preload("res://script_gdscript/shapes/repeat.gd")
const _ArtT = preload("res://script_gdscript/shapes/art_object.gd")

## Lo que de verdad cambia de tamaño: en un GRUPO, sus piezas (también las de
## los grupos de dentro). El nodo del grupo no tiene tamaño propio y escalarlo
## no hacía nada. Tablas y contenedores tienen su propio sistema.
func _resize_targets() -> Array:
	var out: Array = []
	for s in selected_shapes:
		if is_instance_valid(s):
			_add_resize_target(s, out)
	return out

func _add_resize_target(n: Node, out: Array) -> void:
	if String(n.get_meta("shape_type", "")) != "group" or n.has_meta("table") or _AutoLayoutT.is_layout(n) or _ArtT.is_art(n):
		out.append(n)
		return
	for c in n.get_children():
		if c is Node2D and not c.has_meta(&"_vectopen_internal") and not _is_internal_child(c):
			_add_resize_target(c, out)
	if _RepeatT.is_repeat(n):   # después de sus piezas: separaciones y copias
		out.append(n)

## Escala los objetos desde `pivot` a partir de su foto inicial
## (transform_initial_states). La usan los tiradores, la escala con teclado
## (Mayús+S) y los campos W/H del inspector en grupos.
func _scale_targets(pivot: Vector2, sx: float, sy: float, shift := false, alt := false, ctrl := false, is_image_only := false) -> void:
	var scale_vec: Vector2 = Vector2(sx, sy)
	live_scale = scale_vec
	live_pivot = pivot
	var targets := _resize_targets()
	var in_group: bool = targets.size() != selected_shapes.size() or targets != selected_shapes

	for shape in targets:
		if not is_instance_valid(shape) or not transform_initial_states.has(shape):
			continue
		var snap: Dictionary = transform_initial_states[shape]

		if snap.has("repeat"):
			shape.set_meta(_RepeatT.META, _RepeatT.scaled_params(snap["repeat"], scale_vec.abs()))
			_RepeatT.rebuild(shape)
			continue

		if snap.has("art"):   # se rehace a la medida nueva (los puntos siguen redondos)
			shape.global_position = pivot + ((snap["gpos"] as Vector2) - pivot) * scale_vec
			_ArtT.write(shape, _ArtT.scaled_params(snap["art"], scale_vec.abs()), true)
			continue

		if snap.has("layout"):
			_resize_layout(shape, snap["layout"], pivot, scale_vec.abs(), targets.size() == 1)
			continue

		if shape.has_meta("shape_type") and (shape.get_meta("shape_type") in ["text_paragraph", "text_title"]):
			var orig_gpos: Vector2 = snap["gpos"]
			# TÍTULO (texto artístico): CUALQUIER tirador escala las letras en
			# proporción (lados incluidos: antes solo cambiaban el marco
			# invisible y no se veía nada). La caja crece igual en los dos ejes.
			if String(shape.get_meta("shape_type")) == "text_title" and targets.size() == 1:
				var u: float = 1.0
				if resize_handle in ["rc", "lc"]:
					u = absf(sx)
				elif resize_handle in ["tc", "bc"]:
					u = absf(sy)
				else:
					u = maxf(absf(sx), absf(sy)) if shift else (absf(sx) + absf(sy)) * 0.5
				u = maxf(u, 0.05)
				var piv := pivot
				if resize_handle in ["rc", "lc"] and not alt:
					piv.y = transform_macro_rect.get_center().y
				elif resize_handle in ["tc", "bc"] and not alt:
					piv.x = transform_macro_rect.get_center().x
				shape.global_position = piv + (orig_gpos - piv) * u
				var fs0: int = int(snap.get("font_size", 16))
				var nfs: int = clampi(int(round(float(fs0) * u)), 4, 400)
				shape.set_meta("font_size", nfs)
				TextCore.scale_runs(shape, snap.get("runs", []), float(nfs) / float(maxi(1, fs0)))
				var fw := float(snap.get("vw", snap["w"])) * u
				var fh := float(snap.get("vh", snap["h"])) * u
				shape.set_meta("width", fw)
				shape.set_meta("height", fh)
				_update_text_node_sizes(shape, fw, fh, nfs)
				continue
			shape.global_position = pivot + (orig_gpos - pivot) * scale_vec
			
			var calculated_width: float = max(40.0, float(snap.get("vw", snap["w"])) * abs(sx))
			var calculated_height: float = max(20.0, float(snap.get("vh", snap["h"])) * abs(sy))
			
			shape.set_meta("width", calculated_width)
			shape.set_meta("height", calculated_height)

			# La fuente SOLO cambia con Ctrl+arrastre (título y párrafo,
			# por ratio de ancho). Sin Ctrl el resize solo refluye:
			# el párrafo nunca cambia de tamaño solo. El undo lo cubre
			# el snapshot (font_size via _restore_transform).
			var new_font_size: int = -1
			var st: String = str(shape.get_meta("shape_type"))
			var is_corner_handle: bool = resize_handle in ["tl", "tr", "bl", "br"] or (in_group and absf(sx - sy) < 0.001)
			if ctrl or (st == "text_title" and is_corner_handle):
				var w_ratio: float = abs(sx)
				if st == "text_title" and is_corner_handle and not ctrl:
					w_ratio = (abs(sx) + abs(sy)) * 0.5
				if absf(w_ratio - 1.0) > 0.0001:
					var orig_fs: int = int(snap.get("font_size", 16))
					new_font_size = clampi(int(round(float(orig_fs) * w_ratio)), 6, 400)
					shape.set_meta("font_size", new_font_size)
					# Tamaño de CADA run a la misma escala, desde la foto inicial
					# (no acumulativo frame a frame) — conserva todo el formato.
					TextCore.scale_runs(shape, snap.get("runs", []), float(new_font_size) / float(maxi(1, orig_fs)))
			
			_update_text_node_sizes(shape, calculated_width, calculated_height, new_font_size)
			continue

		if shape is Path2D and snap.has("g_path_nodes"):
			var curve: Curve2D = shape.curve
			var orig_gpos: Vector2 = snap["gpos"]
			shape.global_position = pivot + (orig_gpos - pivot) * scale_vec
			
			var data_nodes: Array = snap["g_path_nodes"]
			for i in range(curve.point_count):
				var node_data = data_nodes[i]
				var new_g_pos: Vector2 = pivot + (node_data["node"] - pivot) * scale_vec
				curve.set_point_position(i, shape.to_local(new_g_pos))
				
				var new_g_in: Vector2 = pivot + (node_data["in"] - pivot) * scale_vec
				var new_g_out: Vector2 = pivot + (node_data["out"] - pivot) * scale_vec
				
				curve.set_point_in(i, shape.to_local(new_g_in) - curve.get_point_position(i))
				curve.set_point_out(i, shape.to_local(new_g_out) - curve.get_point_position(i))
			if snap.has("path_subs"):
				# las demás partes: la misma escala, llevada a los ejes del trazado
				var gb: Transform2D = shape.get_global_transform()
				gb.origin = Vector2.ZERO
				_Compound.set_data(shape, snap["path_subs"], gb.affine_inverse() * Transform2D(Vector2(scale_vec.x, 0), Vector2(0, scale_vec.y), Vector2.ZERO) * gb)
				
			var renderer = shape.get_node_or_null("Render_Visual")
			if renderer is Line2D:
				renderer.points = curve.get_baked_points()
			shape.queue_redraw()

		elif shape is Polygon2D and snap.has("g_poly_pts"):
			var orig_gpos: Vector2 = snap["gpos"]
			shape.global_position = pivot + (orig_gpos - pivot) * scale_vec
			
			var orig_g_poly: PackedVector2Array = snap["g_poly_pts"]
			var new_poly_pts = PackedVector2Array()
			for g_pt in orig_g_poly:
				var new_g_pt: Vector2 = pivot + (g_pt - pivot) * scale_vec
				new_poly_pts.append(shape.to_local(new_g_pt))
			shape.polygon = new_poly_pts
			
			if snap.has("g_stroke_pts"):
				var stroke = shape.get_node_or_null("Contorno_Stroke")
				if stroke is Line2D:
					var orig_g_stroke: PackedVector2Array = snap["g_stroke_pts"]
					var new_stroke_pts = PackedVector2Array()
					for g_pt in orig_g_stroke:
						var new_g_pt: Vector2 = pivot + (g_pt - pivot) * scale_vec
						new_stroke_pts.append(shape.to_local(new_g_pt))
					stroke.points = new_stroke_pts
			
			var l_min = new_poly_pts[0]
			var l_max = new_poly_pts[0]
			for p in new_poly_pts:
				l_min.x = min(l_min.x, p.x)
				l_min.y = min(l_min.y, p.y)
				l_max.x = max(l_max.x, p.x)
				l_max.y = max(l_max.y, p.y)
			shape.set_meta("size", l_max - l_min)
			shape.queue_redraw()

		elif snap.has("w") and snap.has("h") and not shape.has_meta("shape_type"):
			var orig_gpos: Vector2 = snap["gpos"]
			shape.global_position = pivot + (orig_gpos - pivot) * scale_vec
			shape.set("width", max(2.0, snap["w"] * abs(sx)))
			shape.set("height", max(2.0, snap["h"] * abs(sy)))
			shape.queue_redraw()

		elif snap.has("size"):
			var orig_gpos: Vector2 = snap["gpos"]
			shape.global_position = pivot + (orig_gpos - pivot) * scale_vec
			_sync_doc_position_from_native(shape)
			if shape is VectorShape and snap.has("doc_extent"):
				# Precisión doble real: el nuevo tamaño se calcula desde el valor
				# EXACTO capturado en _snapshot(), no desde el Vector2 float32 que
				# quedó guardado en .size tras el resize anterior — así el error
				# no se acumula operación tras operación.
				var orig_extent: DVec2 = snap["doc_extent"]
				var new_extent := DVec2.new(
					max(2.0, orig_extent.x * absf(sx)),
					max(2.0, orig_extent.y * absf(sy))
				)
				shape.set_doc_extent(new_extent)
			else:
				var new_size: Vector2 = Vector2(
					max(2.0, snap["size"].x * abs(sx)),
					max(2.0, snap["size"].y * abs(sy))
				)
				shape.set("size", new_size)
			shape.queue_redraw()

		elif snap.has("g_verts"):
			var orig_g_verts: PackedVector2Array = snap["g_verts"]
			var new_verts: PackedVector2Array = PackedVector2Array()
			for g_pt in orig_g_verts:
				var new_g_pt: Vector2 = pivot + (g_pt - pivot) * scale_vec
				new_verts.append(shape.to_local(new_g_pt))
			if shape is VectorShape and shape.has_doc_vertices():
				shape.set_doc_vertices(DVec2.array_from_v2(new_verts))
			else:
				shape.set("vertices", new_verts)
			shape.queue_redraw()

		elif shape is Line2D and snap.has("g_pts"):
			var orig_g_pts: PackedVector2Array = snap["g_pts"]
			var new_pts: PackedVector2Array = PackedVector2Array()
			for g_pt in orig_g_pts:
				var new_g_pt: Vector2 = pivot + (g_pt - pivot) * scale_vec
				new_pts.append(shape.to_local(new_g_pt))
			shape.points = new_pts
			shape.queue_redraw()

		elif shape is Sprite2D and snap.has("scale"):
			var orig_gpos: Vector2 = snap["gpos"]
			var orig_scale: Vector2 = snap["scale"]
			var s_vec: Vector2 = scale_vec
			if not ctrl and not is_image_only and not in_group:   # en un grupo, como las demás piezas
				var u: float = 1.0
				if resize_handle in ["rc", "lc"]:
					u = abs(s_vec.x)
				elif resize_handle in ["bc", "tc"]:
					u = abs(s_vec.y)
				else:
					u = max(abs(s_vec.x), abs(s_vec.y))
				s_vec = Vector2(u * sign(s_vec.x if abs(s_vec.x) > 0.001 else 1.0), u * sign(s_vec.y if abs(s_vec.y) > 0.001 else 1.0))
			shape.global_position = pivot + (orig_gpos - pivot) * s_vec
			shape.scale = orig_scale * s_vec
			shape.queue_redraw()

## Contenedor: cambia SU ancho / alto y recoloca lo de dentro (en «salto» caben
## más o menos por fila); los elementos no se deforman.
func _resize_layout(g: Node2D, st: Dictionary, pivot: Vector2, s: Vector2, alone: bool) -> void:
	var o: Rect2 = st["outer"]
	var anchor := Vector2(0.5, 0.5)
	var want := o
	if is_resizing:
		var m := transform_macro_rect
		anchor = ((pivot - m.position) / m.size.max(Vector2.ONE)).clamp(Vector2.ZERO, Vector2.ONE)
		if alone:
			# el borde sigue al ratón aunque la caja de selección no incluya el margen
			want.size = (o.size + (s - Vector2.ONE) * m.size / g.global_scale.abs().max(Vector2(0.001, 0.001))).max(Vector2.ONE)
			want.position = o.position - (want.size - o.size) * anchor
		else:
			want.size = o.size * s
			want.position = g.to_local(pivot + (g.to_global(o.position) - pivot) * s)
	else:
		var sel: Rect2 = st["sel"]
		for i in 2:
			if not is_equal_approx(s[i], 1.0):
				want.size[i] = sel.size[i] * s[i]
				want.position[i] = sel.get_center()[i] - want.size[i] * 0.5
	_AutoLayoutT.resize_to(g, st, want, anchor)

## W/H del inspector en un grupo.
func scale_group(g: Node2D, pivot: Vector2, sx: float, sy: float) -> void:
	var keep_sel := selected_shapes
	var keep_st: Dictionary = transform_initial_states
	var one: Array[Node2D] = [g]
	selected_shapes = one
	transform_initial_states = {}
	for t in _resize_targets():
		transform_initial_states[t] = _snapshot(t)
	_scale_targets(pivot, sx, sy)
	transform_initial_states = keep_st
	selected_shapes = keep_sel
	live_scale = Vector2.ONE

# ── Lógica de Rotación Pro ──────────────────────────────────────────────────

func _apply_rotation(gm: Vector2, mods: Dictionary = {}) -> void:
	var shift: bool = mods.get("shift", Input.is_key_pressed(KEY_SHIFT))
	var ctrl: bool = mods.get("ctrl", Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META))
	var angle_current: float = initial_macro_center.angle_to_point(gm)
	var angle_initial: float = initial_macro_center.angle_to_point(transform_initial_mouse)
	var angle_delta: float = angle_current - angle_initial

	if shift:
		var snap_step: float = deg_to_rad(15.0)
		angle_delta = round(angle_delta / snap_step) * snap_step
	elif ctrl:
		# Redondeo a grado entero (sin Shift) — mismo par de modificadores de
		# rotación que IHTML (bounding-box.js _onRotationStart: shift=snap a
		# 15°, ctrl=snap a 1°), Vectopen solo tenía el primero.
		angle_delta = round(rad_to_deg(angle_delta)) * (PI / 180.0)

	live_rot_angle = angle_delta
	live_pivot = initial_macro_center

	for shape in selected_shapes:
		if not is_instance_valid(shape) or not transform_initial_states.has(shape):
			continue
		var snap: Dictionary = transform_initial_states[shape]

		var orig_gpos: Vector2 = snap["gpos"]
		var offset: Vector2 = orig_gpos - initial_macro_center
		shape.global_position = initial_macro_center + offset.rotated(angle_delta)
		_sync_doc_position_from_native(shape)
		if shape is VectorShape and snap.has("doc_rot"):
			# Precisión doble real: el ángulo nuevo se acumula sobre el valor
			# EXACTO capturado en _snapshot(), no sobre el float32 que dejó
			# guardado la rotación anterior — evita que el error se acumule
			# rotación tras rotación (solo válido si el padre no está rotado,
			# caso habitual en este proyecto; ver nota de alcance del plan).
			shape.set_doc_rotation(snap["doc_rot"] + angle_delta)
		else:
			_apply_snap_rotation(shape, snap, angle_delta)

		if shape is Path2D:
			var renderer = shape.get_node_or_null("Render_Visual")
			if renderer is Line2D:
				renderer.points = shape.curve.get_baked_points()
		shape.queue_redraw()

# ── Imán inteligente ─────────────────────────────────────────────────────────

func _snap_manager() -> Node:
	var st := Engine.get_main_loop() as SceneTree
	return st.root.get_node_or_null("SnapManager") if st else null

func _viewport_zoom() -> float:
	if not is_instance_valid(canvas):
		return 1.0
	var vp := canvas.get_viewport()
	return vp.get_canvas_transform().get_scale().x if vp else 1.0

## Rect global de la selección en el instante en que empezó el arrastre
## (`transform_initial_states[s]["gpos"]` + tamaño actual). Sirve de base para
## calcular el ajuste del imán sin depender de las posiciones ya movidas.
## Caja de la selección al EMPEZAR el gesto: una vez por arrastre (antes se
## recalculaba en cada movimiento: ~10 ms con 3 000 objetos).
var _mri_cache := Rect2()
## Caja de la selección durante un arrastre (la usa el recuadro).
var live_move_rect := Rect2()
var _mri_key: Array = []

func _macro_rect_inicial() -> Rect2:
	var key := [transform_initial_mouse, selected_shapes.size(), transform_initial_states.size()]
	if key == _mri_key:
		return _mri_cache
	_mri_cache = _macro_rect_inicial_compute()
	_mri_key = key
	return _mri_cache

func _macro_rect_inicial_compute() -> Rect2:
	var r: Rect2 = Rect2()
	var got := false
	for s in selected_shapes:
		if is_instance_valid(s) and transform_initial_states.has(s):
			# Caja REAL al empezar el gesto: la actual desplazada lo que el nodo
			# se ha movido. Antes se usaba `gpos` como esquina superior
			# izquierda, pero en figuras con origen en el centro (rectángulo,
			# elipse…) el imán calculaba con la caja media figura desplazada
			# y enganchaba en sitios raros.
			var cur := _global_rect(s)
			var moved: Vector2 = (s as Node2D).global_position - (transform_initial_states[s]["gpos"] as Vector2)
			var rr := Rect2(cur.position - moved, cur.size)
			r = rr if not got else r.merge(rr)
			got = true
	return r if got else Rect2()

## Rects (mundo) contra los que imanta la selección: los artboards que la
## contienen + sus capas de primer nivel (sin la propia selección ni sus
## ancestros/descendientes). Estilo Figma / Affinity: solo lo que SE VE en
## pantalla y, de eso, los SNAP_MAX_NEAR más cercanos (antes hasta 240
## capas, también fuera de la vista: con muchas imágenes el objeto daba
## saltos y aparecían demasiadas líneas).
const SNAP_MAX_NEAR := 60

## Candidatos del imán: se calculan UNA vez por arrastre (los objetos que no
## se mueven no cambian mientras dura el gesto). Antes se recalculaban en
## cada movimiento del ratón y, con miles de seleccionados, cada vez costaba
## segundos (9 000 seleccionados: 40 s por paso).
var _snap_cache: Array = []
var _snap_cache_key: Array = []

func _snap_candidates() -> Array:
	var key := [transform_initial_mouse, selected_shapes.size(), transform_initial_states.size()]
	if key == _snap_cache_key and not _snap_cache.is_empty():
		return _snap_cache
	_snap_cache = _snap_candidates_compute()
	_snap_cache_key = key
	return _snap_cache

func _snap_candidates_compute() -> Array:
	var all := _snap_candidates_all()
	if all.size() <= 1:
		return all
	var vis := _visible_world_rect()
	var mv := _macro_rect_inicial()
	var mc := mv.get_center() if mv.size != Vector2.ZERO else vis.get_center()
	var boards: Array = []
	var near: Array = []
	for i in all.size():
		var r: Rect2 = all[i]
		if bool(_snap_is_board.get(i, false)):
			boards.append(r)
		elif vis.size == Vector2.ZERO or vis.intersects(r):
			near.append(r)
	near.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		return a.get_center().distance_squared_to(mc) < b.get_center().distance_squared_to(mc))
	return boards + near.slice(0, SNAP_MAX_NEAR)

## Rect de mundo visible en la ventana (algo ampliado).
func _visible_world_rect() -> Rect2:
	var vp := get_viewport() if is_inside_tree() else null
	if vp == null:
		return Rect2()
	var inv := vp.get_canvas_transform().affine_inverse()
	var r := inv * vp.get_visible_rect()
	return r.grow(maxf(r.size.x, r.size.y) * 0.1)

var _snap_is_board := {}   # índice en _snap_candidates_all → es artboard

func _snap_candidates_all() -> Array:
	var out: Array = []
	_snap_is_board = {}
	var mgr := ArtboardManager.find(get_tree()) if is_inside_tree() else null
	if mgr == null:
		return out
	var vistos := {}
	# Seleccionados y sus antepasados, en un conjunto: consulta O(1) (antes se
	# comparaba cada hijo con TODA la selección: O(hijos × seleccionados)).
	var sel_set := {}
	var anc_set := {}
	for s in selected_shapes:
		if is_instance_valid(s):
			sel_set[s] = true
			var a: Node = s.get_parent()
			while a != null and not anc_set.has(a):
				anc_set[a] = true
				a = a.get_parent()
	for s in selected_shapes:
		if not is_instance_valid(s):
			continue
		var ab := mgr.owning_artboard(s)
		if ab == null or vistos.has(ab):
			continue
		vistos[ab] = true
		_snap_is_board[out.size()] = true
		out.append(mgr.world_rect(ab))
		# VAL-58: márgenes y columnas de la retícula de la página también
		# atraen (antes solo se dibujaban: «para guías e imanes» sin imán).
		if ab.has_method("column_rects") and (float(ab.get("layout_margin")) > 0.0 or int(ab.get("layout_columns")) > 1):
			var gxf: Transform2D = (ab as Node2D).global_transform
			for cr0 in ab.column_rects():
				var grect := gxf * (cr0 as Rect2)
				_snap_is_board[out.size()] = true
				out.append(grect)
		var dl: Node = ab.get_node_or_null("VectorDrawingLayer")
		var raiz: Node = dl if dl else ab
		for ch in raiz.get_children():
			if not (ch is Node2D):
				continue
			var nm := String(ch.name)
			if nm in ["Contorno_Stroke", "ArtboardTitle", "VectorDrawingLayer"]:
				continue
			if _sel_or_kin(ch, sel_set, anc_set):
				continue
			if ch is BulkTile:
				# lote: atraen sus FIGURAS a la vista (la caja del bloque no es un objeto)
				var tile := ch as BulkTile
				var view := _visible_world_rect()
				if view.size != Vector2.ZERO and tile.global_rect().intersects(view):
					var gx: Transform2D = tile.get_global_transform()
					for k in tile.count:
						var ir := gx * tile.item_rect(k)
						if ir.intersects(view):
							out.append(ir)
				continue
			var cr: Rect2 = _global_rect(ch)
			if cr.size != Vector2.ZERO:
				out.append(cr)
			if out.size() > 240:
				return out
	return out

## ¿`n` es seleccionado, antepasado de uno o está dentro de uno?
func _sel_or_kin(n: Node, sel_set: Dictionary, anc_set: Dictionary) -> bool:
	if sel_set.has(n) or anc_set.has(n):
		return true
	var p: Node = n.get_parent()
	while p != null:
		if sel_set.has(p):
			return true
		p = p.get_parent()
	return false

func _es_seleccion_o_pariente(n: Node) -> bool:
	for s in selected_shapes:
		if not is_instance_valid(s):
			continue
		if s == n or _es_ancestro(n, s) or _es_ancestro(s, n):
			return true
	return false

func _is_image_only_selection() -> bool:
	if selected_shapes.is_empty():
		return false
	for s in selected_shapes:
		if not is_instance_valid(s) or not (s is Sprite2D):
			return false
	return true
