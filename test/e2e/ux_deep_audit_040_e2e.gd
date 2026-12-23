# =============================================================================
# E2E AUDITORÍA PROFUNDA UX/UI 0.4.0
# Prueba en vivo con ventana real y capturas verificables:
#   1. Exclusividad de paneles en barra superior Smart (Color ↔ Efectos ↔ Patrones)
#   2. Popover de Efectos organizado en 3 columnas limpias sin recortes
#   3. Materiales PBR 2D Principled (Holográfico, Carbono, Mármol, Cristal, Oro,
#      Neón) compartidos entre Polígono, Estrella, Círculo, Rectángulo, Bézier y Pincel
#   4. Patrones de RELLENO y TRAZO en los 6 tipos (Rect, Círculo, Polígono, Estrella,
#      Bézier cerrado/abierto y Pincel) con verificación real de píxeles en pantalla
#   5. Texto en trazado (Path) unificado: sin duplicados, tirador cian arrastrable
#      en lienzo + controles claros en el Inspector (Modern)
# =============================================================================
extends SceneTree

const _Patterns = preload("res://script_gdscript/shapes/patterns.gd")
const _VM = preload("res://script_gdscript/shapes/vector_material.gd")
const _TOP = preload("res://script_gdscript/text/text_on_path.gd")
const _PTH = preload("res://script_gdscript/tools/move/path_text_handles.gd")

var K
var api
var OUT := "user://ux_deep_audit_040"
var issues: Array[String] = []

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(cond: bool, msg: String) -> void:
	if not cond:
		issues.append(msg)
		print("AUDIT_FAIL: ", msg)
	else:
		print("AUDIT_OK: ", msg)

func snap(fname: String) -> Image:
	await K.frames(8)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var p := ProjectSettings.globalize_path(OUT.path_join(fname + ".png"))
	img.save_png(p)
	print("SHOT: ", p, " ", img.get_size())
	return img

func _clear_artboard(ab: Node) -> void:
	for c in ab.get_children():
		if c is Node2D and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal"):
			c.queue_free()

func _make_rect(ab: Node, pos: Vector2, sz: Vector2, col: Color) -> VectorRectangle:
	var r := VectorRectangle.new()
	r.name = "RectTest"
	r.size = sz
	r.fill_color = col
	r.stroke_color = Color(0.12, 0.15, 0.22)
	r.stroke_width = 3.0
	r.position = pos
	ab.add_child(r)
	r.queue_redraw()
	return r

func _make_circle(ab: Node, pos: Vector2, sz: Vector2, col: Color) -> VectorCircle:
	var c := VectorCircle.new()
	c.name = "CircleTest"
	c.size = sz
	c.fill_color = col
	c.stroke_color = Color(0.12, 0.15, 0.22)
	c.stroke_width = 3.0
	c.position = pos
	ab.add_child(c)
	c.queue_redraw()
	return c

func _make_polygon(ab: Node, pos: Vector2, rad: float, sides: int, col: Color) -> VectorPolygon:
	var p := VectorPolygon.new()
	p.name = "PolyTest"
	p.sides = sides
	p.radius = rad
	p.is_regular = true
	p.fill_color = col
	p.stroke_color = Color(0.12, 0.15, 0.22)
	p.stroke_width = 3.0
	p.position = pos
	ab.add_child(p)
	p.queue_redraw()
	return p

func _make_star(ab: Node, pos: Vector2, outer_r: float, col: Color) -> VectorStar:
	var s := VectorStar.new()
	s.name = "StarTest"
	s.size = Vector2(outer_r * 2.0, outer_r * 2.0)
	s.inner_radius_ratio = 0.46
	s.points_count = 5
	s.fill_color = col
	s.stroke_color = Color(0.12, 0.15, 0.22)
	s.stroke_width = 3.0
	s.position = pos
	ab.add_child(s)
	s.queue_redraw()
	return s

func _make_bezier(ab: Node, pos: Vector2, closed_flag: bool, col: Color) -> VectorPath:
	var vp := VectorPath.new()
	vp.name = "BezierClosed" if closed_flag else "BezierOpen"
	vp.closed = closed_flag
	vp.fill_color = col
	vp.stroke_color = Color(0.12, 0.15, 0.22)
	vp.stroke_width = 6.0 if not closed_flag else 3.0
	vp.position = pos
	var cv := Curve2D.new()
	if closed_flag:
		cv.add_point(Vector2(-75, 0), Vector2(0, 50), Vector2(0, -50))
		cv.add_point(Vector2(0, -68), Vector2(-50, 0), Vector2(50, 0))
		cv.add_point(Vector2(75, 0), Vector2(0, -50), Vector2(0, 50))
		cv.add_point(Vector2(0, 68), Vector2(50, 0), Vector2(-50, 0))
	else:
		cv.add_point(Vector2(-95, 35), Vector2.ZERO, Vector2(55, -80))
		cv.add_point(Vector2(0, -45), Vector2(-45, 0), Vector2(45, 0))
		cv.add_point(Vector2(95, 35), Vector2(-55, -80), Vector2.ZERO)
	vp.curve = cv
	ab.add_child(vp)
	vp.queue_redraw()
	return vp

func _make_brush(ab: Node, pos: Vector2, closed_loop: bool) -> Line2D:
	var l := Line2D.new()
	l.name = "BrushLoop" if closed_loop else "BrushStroke"
	l.width = 16.0
	l.default_color = Color(0.18, 0.22, 0.30)
	l.position = pos
	var pts := PackedVector2Array()
	if closed_loop:
		for i in 25:
			var a := TAU * float(i) / 24.0
			pts.append(Vector2(cos(a) * 62.0, sin(a) * 48.0))
	else:
		for i in 17:
			var t := float(i) / 16.0
			pts.append(Vector2(-80.0 + 160.0 * t, sin(t * PI) * -45.0))
	l.points = pts
	ab.add_child(l)
	var bsr_sc = load("res://script_gdscript/shapes/brush_stroke_render.gd")
	if bsr_sc != null:
		var sr := Node2D.new()
		sr.name = "StrokeRender"
		sr.set_script(bsr_sc)
		l.add_child(sr)
	l.queue_redraw()
	return l

func _sample_color_variance(img: Image, screen_center: Vector2, half: int = 24) -> int:
	var unique := {}
	var w := img.get_width()
	var h := img.get_height()
	for dy in range(-half, half + 1, 4):
		for dx in range(-half, half + 1, 4):
			var px := clampi(int(screen_center.x) + dx, 0, w - 1)
			var py := clampi(int(screen_center.y) + dy, 0, h - 1)
			var c := img.get_pixel(px, py)
			var key := "%d_%d_%d" % [int(c.r * 16.0), int(c.g * 16.0), int(c.b * 16.0)]
			unique[key] = true
	return unique.size()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	if not await K.boot("smart"):
		print("RESULT: FAIL boot smart")
		quit(1)
		return
	api = K.api
	await K.frames(12)

	var cv := root.get_tree().get_first_node_in_group("_vectopen_canvas")
	var ab: Node2D = api.artboard() if api.has_method("artboard") else null
	_check(ab != null, "Artboard inicial encontrado")
	var sm := root.get_node_or_null("SelectionManager")

	# =========================================================================
	# 1. EXCLUSIVIDAD DE BARRA SUPERIOR SMART + EFECTOS EN 3 COLUMNAS
	# =========================================================================
	print("=== 1. SMART TOP-BAR EXCLUSIVITY & 3-COLUMN EFFECTS POPOVER ===")
	var p_color := root.find_child("pickr_color_windows", true, false) as Control
	var p_fx := root.find_child("panel__effects", true, false) as Control
	var p_pat := root.find_child("panel__patterns", true, false) as Control
	_check(p_color != null and p_fx != null and p_pat != null, "Smart: paneles Color, Efectos y Patrones existen")

	if p_color != null:
		p_color.visible = true
	await K.frames(4)
	if p_fx != null:
		p_fx.visible = true
	await K.frames(4)
	_check(p_fx.visible and not p_color.visible, "Smart: al abrir Efectos se cierra Color (0 conflicto)")

	if p_pat != null:
		p_pat.visible = true
	await K.frames(4)
	_check(p_pat.visible and not p_fx.visible and not p_color.visible, "Smart: al abrir Patrones se cierran Efectos y Color")

	if p_fx != null:
		p_fx.visible = true
	await K.frames(4)
	_check(p_fx.visible and not p_pat.visible, "Smart: al volver a abrir Efectos se cierra Patrones")

	# Probar botón «+ Añadir efecto» en 3 columnas
	var fx_panel := p_fx.find_child("effects", true, false)
	if fx_panel == null:
		fx_panel = p_fx.find_child("Effects", true, false)
	if fx_panel == null and p_fx.has_method("open_add_menu"):
		fx_panel = p_fx
	var add_btn := p_fx.find_child("AddEffect", true, false) as Button
	_check(fx_panel != null and add_btn != null, "Smart Efectos: botón '+ Añadir efecto' presente")
	if fx_panel != null and fx_panel.has_method("open_add_menu") and add_btn != null:
		fx_panel.open_add_menu(add_btn)
		await K.frames(6)
		var col_pop := fx_panel.get_node_or_null("EffectsColumnPopup") as PopupPanel
		_check(col_pop != null and col_pop.visible, "Efectos: PopupPanel en 3 columnas abierto y visible")
		if col_pop != null:
			var vp_sz := root.get_visible_rect().size
			var pr := Rect2(Vector2(col_pop.position), Vector2(col_pop.size))
			_check(pr.size.x >= 460.0 and pr.size.y <= vp_sz.y - 20.0,
				"Efectos 3-col: dimensiones compactas (%s) sin salirse de pantalla (%s)" % [str(pr.size), str(vp_sz)])
			await snap("01_smart_effects_3col")
			col_pop.hide()
			await K.frames(4)

	# =========================================================================
	# 2. MATERIALES PBR 2D PRINCIPLED (6 TIPOS DE OBJETO + 3 PESTAÑAS)
	# =========================================================================
	print("=== 2. PRINCIPLED PBR 2D MATERIALS ACROSS ALL OBJECT TYPES ===")
	_clear_artboard(ab)
	await K.frames(4)
	var r_mat := _make_rect(ab, Vector2(180, 170), Vector2(140, 110), Color(0.75, 0.85, 0.95))
	var c_mat := _make_circle(ab, Vector2(360, 170), Vector2(130, 130), Color(0.92, 0.90, 0.86))
	var p_mat := _make_polygon(ab, Vector2(540, 170), 68.0, 6, Color(0.65, 0.55, 0.95))
	var s_mat := _make_star(ab, Vector2(180, 350), 70.0, Color(0.22, 0.25, 0.30))
	var b_mat := _make_bezier(ab, Vector2(360, 350), true, Color(0.95, 0.78, 0.25))
	var br_mat := _make_brush(ab, Vector2(540, 350), false)
	await K.frames(4)

	_check(_VM.assign(r_mat, "glass", ab), "Material Cristal asignado a Rectángulo")
	_check(_VM.assign(c_mat, "marble", ab), "Material Mármol asignado a Círculo")
	_check(_VM.assign(p_mat, "holographic", ab), "Material Holográfico asignado a Polígono")
	_check(_VM.assign(s_mat, "carbon", ab), "Material Fibra de carbono asignado a Estrella")
	_check(_VM.assign(b_mat, "gold", ab), "Material Oro 24K asignado a Bézier")
	_check(_VM.assign(br_mat, "neon_animated", ab), "Material Neón vivo asignado a Pincel (Line2D)")
	var sr_br := br_mat.get_node_or_null("StrokeRender") as CanvasItem
	_check(sr_br != null and sr_br.get("vector_material") is ShaderMaterial, "Pincel Line2D aplica ShaderMaterial PBR sobre StrokeRender._mesh_ci")

	if sm and sm.has_method("select"):
		sm.select(p_mat)
	# Abrir pestaña Material en Smart Efectos
	var mat_tab_btn := p_fx.find_child("ButtonMaterial", true, false) as Button
	if mat_tab_btn != null:
		mat_tab_btn.pressed.emit()
	await K.frames(6)
	var mat_panel := p_fx.find_child("Material", true, false) as Control
	_check(mat_panel != null and mat_panel.is_visible_in_tree(), "MaterialPanel visible en Smart Efectos")
	if mat_panel != null:
		var t_btns: Dictionary = mat_panel.get("_tab_btns") if "_tab_btns" in mat_panel else {}
		_check(t_btns.size() == 3, "MaterialPanel tiene 3 pestañas (Superficie | PBR / Luz | Efectos)")
	await snap("02_pbr_materials_studio")
	if p_fx != null:
		p_fx.visible = false

	# =========================================================================
	# 3. PATRONES DE RELLENO Y TRAZO EN LOS 6 TIPOS + VERIFICACIÓN REAL DE PÍXELES
	# =========================================================================
	print("=== 3. PATTERNS FILL & STROKE ACROSS ALL 6 SHAPE TYPES ===")
	_clear_artboard(ab)
	await K.frames(4)
	var r_pat := _make_rect(ab, Vector2(170, 175), Vector2(140, 110), Color(0.9, 0.9, 0.9))
	var c_pat := _make_circle(ab, Vector2(360, 175), Vector2(130, 130), Color(0.9, 0.9, 0.9))
	var poly_pat := _make_polygon(ab, Vector2(550, 175), 68.0, 6, Color(0.9, 0.9, 0.9))
	var s_pat := _make_star(ab, Vector2(170, 360), 72.0, Color(0.9, 0.9, 0.9))
	var bc_pat := _make_bezier(ab, Vector2(360, 360), true, Color(0.9, 0.9, 0.9))
	var bo_pat := _make_bezier(ab, Vector2(550, 360), false, Color(0.9, 0.9, 0.9))
	var br_loop := _make_brush(ab, Vector2(360, 520), true)
	await K.frames(4)

	# Probar aplicación desde PatternPanel UI (clic real en miniatura!)
	if p_pat != null:
		p_pat.visible = true
	if sm and sm.has_method("select"):
		sm.select(r_pat)
	await K.frames(4)
	var pat_panel: Node = p_pat if (p_pat != null and p_pat.has_method("_choose")) else root.find_child("PatternPanel", true, false)
	_check(pat_panel != null, "PatternPanel encontrado en Smart")
	if pat_panel != null and pat_panel.has_method("_choose"):
		pat_panel.call("_choose", "lib:stripes_diag")
	await K.frames(4)
	_check(_Patterns.has_fill(r_pat), "PatternPanel UI aplicó patrón de RELLENO al Rectángulo seleccionado")

	# Aplicar patrones variados de RELLENO a los demás tipos
	_Patterns.apply(c_pat, "lib:checker", {}, "fill")
	_Patterns.apply(poly_pat, "lib:dots", {}, "fill")
	_Patterns.apply(s_pat, "lib:triangles", {}, "fill")
	_Patterns.apply(bc_pat, "lib:chevron", {}, "fill")
	_Patterns.apply(bo_pat, "lib:stripes_diag", {}, "fill")
	_Patterns.apply(bo_pat, "lib:checker", {}, "stroke")
	_Patterns.apply(br_loop, "lib:checker", {}, "fill")
	_Patterns.apply(br_loop, "lib:stripes_diag", {}, "stroke")

	# Ocultar panel para inspeccionar limpiamente los 7 objetos en lienzo
	if p_pat != null:
		p_pat.visible = false
	if sm and sm.has_method("clear"):
		sm.clear()
	await K.frames(6)
	var pat_img := await snap("03_patterns_all_shapes")

	# Verificación REAL de píxeles (un relleno liso tiene 1-2 colores; un patrón tiene >= 3 tonos/bordes)
	var checks_pat := [
		["Rectángulo", r_pat],
		["Círculo", c_pat],
		["Polígono", poly_pat],
		["Estrella", s_pat],
		["Bézier cerrado", bc_pat],
		["Bézier abierto", bo_pat],
		["Pincel (Line2D)", br_loop],
	]
	for item in checks_pat:
		var lbl: String = item[0]
		var nd: Node2D = item[1]
		var sp: Vector2 = nd.get_global_transform_with_canvas().origin
		var uniq := _sample_color_variance(pat_img, sp, 26)
		_check(uniq >= 3, "PIXEL CHECK Patrón Relleno en %s: %d tonos distintos en pantalla (pos=%s)" % [lbl, uniq, str(sp.round())])

	# =========================================================================
	# 4. TEXTO EN TRAZADO (PATH) UNIFICADO + TIRADOR CIAN + INSPECTOR MODERN
	# =========================================================================
	print("=== 4. UNIFIED TEXT-ON-PATH UX (MODERN + ON-CANVAS HANDLE) ===")
	root.get_node("GlobalUI").set_ui_mode("modern")
	await K.frames(20)
	_clear_artboard(ab)
	await K.frames(4)

	var path_curve := _make_bezier(ab, Vector2(360, 260), false, Color(0, 0, 0, 0))
	path_curve.stroke_width = 2.5
	path_curve.stroke_color = Color(0.35, 0.42, 0.55)
	var circle_path := _make_circle(ab, Vector2(360, 440), Vector2(180, 180), Color(0.95, 0.96, 0.98))
	await K.frames(4)

	if sm and sm.has_method("select"):
		sm.select(path_curve)
	await K.frames(4)
	ContextMenuActions.execute("universal_text_on_path", root)
	await K.frames(4)
	var ATE = load("res://script_gdscript/text/attached_text_editor.gd")
	_check(ATE.linked_to(path_curve) != null and ATE.current() != null, "Texto en trazado aplicado con un clic directo sobre una curva Bézier y listo para escribir")
	if ATE.current(): ATE.current().finish(true)
	K.api.undo()
	await K.frames(4)
	# documentos anteriores: el texto propio de la figura sigue funcionando
	_TOP.attach(path_curve, "Texto en trazado Vectopen", {"font_size": 20, "align": "center"})

	# Aplicar también al Círculo
	_TOP.attach(circle_path, "VECTOPEN DISEÑO VECTORIAL 2026 · ", {"font_size": 16, "start_offset": 0.08, "color": "#0f172a"})
	await K.frames(4)

	# Seleccionar curva Bézier y comprobar controles contextuales claros en Inspector Modern
	if sm and sm.has_method("select"):
		sm.select(path_curve)
	var ic := root.get_node_or_null("InspectorCore")
	if ic and ic.has_method("refresh"):
		ic.refresh()
	await K.frames(6)

	var rds_list := root.find_children("ResponsiveDeformSection", "", true, false)
	var rds_vis: Control = null
	for cand in rds_list:
		if cand is Control and (cand as Control).is_visible_in_tree():
			var pb := cand.get_node_or_null("PathTextBox") as Control
			if pb != null and pb.visible:
				rds_vis = cand as Control
				break
	_check(rds_vis != null,
		"Inspector Modern muestra automáticamente controles claros de 'TEXTO EN TRAZADO (PATH)'")

	# Simular arrastre del tirador cian sobre la curva (start_offset 0.0 -> > 0.15)
	var pth := _PTH.new()
	pth.host = path_curve
	var h0: Dictionary = _PTH._handle_world(path_curve)
	_check(not h0.is_empty(), "Tirador cian PathTextHandles posicionado en lienzo")
	if not h0.is_empty():
		var start_wp: Vector2 = h0["stem_top"]
		_check(pth.hit(start_wp, 1.0), "PathTextHandles.hit() detecta el tirador cian")
		pth.begin()
		var target_wp: Vector2 = path_curve.get_global_transform() * Vector2(0.0, -45.0)
		pth.update(target_wp)
		pth.finish()
		var off_after := float(_TOP.params(path_curve).get("start_offset", 0.0))
		_check(off_after > 0.25 and off_after < 0.75,
			"Arrastre del tirador cian desplazó start_offset sobre la curva (%.2f)" % off_after)
	if ic and ic.has_method("refresh"):
		ic.refresh()
	await K.frames(6)
	await snap("04_modern_text_on_path_ux")

	# =========================================================================
	# 5. MENÚ CONTEXTUAL SIN DUPLICADOS (PRINCIPIANTES)
	# =========================================================================
	print("=== 5. CONTEXT MENUS CLEAN (NO DUPLICATE PATH TEXT) ===")
	var sme_src := FileAccess.get_file_as_string("res://script_gdscript/ui/smart_menu_extras.gd")
	var mcm_src := FileAccess.get_file_as_string("res://script_gdscript/ui/modern/modern_context_menu.gd")
	var pcm_src := FileAccess.get_file_as_string("res://script_gdscript/ui/pro/pro_context_menu.gd")
	_check(not sme_src.contains("\"text_on_path\""), "Smart menu: sin acción duplicada 'text_on_path'")
	_check(not mcm_src.contains("\"text_on_path\""), "Modern menu: sin acción duplicada 'text_on_path'")
	_check(not pcm_src.contains("\"text_on_path\""), "Pro menu: sin acción duplicada 'text_on_path'")

	if issues.is_empty():
		print("UX_DEEP_AUDIT_040_PASS: ALL CHECKS PASSED (0 issues)")
		quit(0)
	else:
		print("UX_DEEP_AUDIT_040_FAIL: %d issues:" % issues.size())
		for i in issues:
			print("  - ", i)
		quit(1)
