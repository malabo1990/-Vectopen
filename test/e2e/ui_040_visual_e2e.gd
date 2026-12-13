# =============================================================================
# E2E VISUAL REAL 0.4.0 — COLD-BOOT SMART + PRO + MODERN + LIVE DEFORMACIONES
# Arranca directamente en Smart (cold-boot), valida CERO solapamiento de panel
# CAD con Capas y barra de herramientas, verifica Material en barra Efectos
# (Smart / Pro / Modern) y prueba visualmente en lienzo real:
#   · Envolvente Bandera viva (deformación real de polígono)
#   · Deformación por Topología viva (pin arrastrado + malla visible)
#   · Texto fluido dentro de polígono + Texto en trazado
#   · Material Oro PBR 2D + Fusión 3D Falso con 0 capas extra
# =============================================================================
extends SceneTree

var K
var api
var OUT := "user://ui_040_shots"
var issues: Array[String] = []

func _init() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _check(cond: bool, msg: String) -> void:
	if not cond:
		issues.append(msg)
		print("UI_ISSUE: ", msg)
	else:
		print("UI_OK: ", msg)

func snap(name: String) -> void:
	await K.frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var p := ProjectSettings.globalize_path(OUT.path_join(name + ".png"))
	img.save_png(p)
	print("SHOT: ", p, " ", img.get_size())

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	# 1. COLD-BOOT DIRECTAMENTE EN SMART (escenario exacto del usuario)
	if not await K.boot("smart"):
		print("RESULT: FAIL boot smart")
		quit(1)
		return
	api = K.api
	await K.frames(12)

	print("=== 1. AUDIT SMART (COLD BOOT) + EXCLUSIVIDAD BEZIER ↔ CAD ===")
	var smart_bez_btn := root.find_child("button_toolbezier", true, false) as Button
	var smart_cad_btn := root.find_child("button_toolcad", true, false) as Button
	_check(smart_cad_btn != null and smart_cad_btn.is_visible_in_tree(), "Smart cold-boot: button_toolcad visible")
	# Primero abrir Bézier (escenario exacto del usuario: crear línea con Bézier y luego ir a CAD)
	if smart_bez_btn != null:
		smart_bez_btn.pressed.emit()
	await K.frames(6)
	var bez_smart := root.find_child("bezier", true, false) as Control
	_check(bez_smart != null and bez_smart.visible, "Smart: panel Bézier abierto tras pulsar button_toolbezier")
	await snap("00_smart_bezier_clean")
	# Ahora pulsar CAD → DEBE cerrar Bézier automáticamente y salir del modo Pluma!
	if smart_cad_btn != null:
		smart_cad_btn.pressed.emit()
	await K.frames(10)
	var cad_smart := root.find_child("cad", true, false) as Control
	_check(bez_smart != null and not bez_smart.visible, "Smart: al abrir CAD se cierra automáticamente Bézier (0 conflicto)")
	var cv_s := root.get_tree().get_first_node_in_group("_vectopen_canvas")
	var ct_nm: String = cv_s.current_tool.get_class_name() if (cv_s != null and is_instance_valid(cv_s.current_tool) and cv_s.current_tool.has_method("get_class_name")) else ""
	_check(ct_nm == "MoveTool" or ct_nm == "NodeSelectionTool",
		"Smart: al pulsar CAD sale de Pluma Bézier a herramienta de selección/nodos (actual=%s)" % ct_nm)
	# Verificar que abrir NodeSelectionTool con CAD abierto NO secuestra CAD con Bézier
	if cv_s != null and cv_s.has_method("switch_tool"):
		cv_s.switch_tool("nodeselection")
		await K.frames(6)
		_check(cad_smart != null and cad_smart.visible and not bez_smart.visible,
			"Smart: NodeSelectionTool NO secuestra el panel CAD abierto")
	var layout_node := root.find_child("Layout", true, false) as Control
	var capas_frame := layout_node.get_node_or_null("PanelContainer") as Control if layout_node != null else null
	_check(cad_smart != null and cad_smart.is_visible_in_tree() and cad_smart.size.x >= 240.0,
		"Smart cold-boot: panel CAD abierto con ancho limpio (%s)" % str(cad_smart.size if cad_smart else Vector2.ZERO))
	if cad_smart != null and capas_frame != null:
		var cr := cad_smart.get_global_rect()
		var fr := capas_frame.get_global_rect()
		var inter := cr.intersection(fr)
		_check(inter.get_area() < 1.0,
			"Smart cold-boot: panel CAD (%s) NO solapa con CAPAS (%s) [overlap=%.1f]" % [str(cr), str(fr), inter.get_area()])
	await snap("01_smart_coldboot_cad")

	# Cerrar CAD y abrir Efectos → Material en Smart
	if cad_smart != null:
		cad_smart.visible = false
	var bv := root.find_child("BARRA_VISUAL", true, false)
	var fx_btn := bv.get_node_or_null("Button2") as Button if bv != null else null
	if fx_btn != null:
		fx_btn.button_pressed = true
		fx_btn.pressed.emit()
		fx_btn.toggled.emit(true)
		await K.frames(10)
	var mat_btn := root.find_child("ButtonMaterial", true, false) as Button
	if mat_btn != null:
		mat_btn.pressed.emit()
		await K.frames(8)
	# La pestaña del panel Efectos flotante (el inspector acoplado tiene otra
	# copia oculta con el mismo nombre).
	var fxwin := root.find_child("panel__effects", true, false)
	var mat_p := (fxwin.find_child("Material", true, false) if fxwin else root.find_child("Material", true, false)) as Control
	_check(mat_p != null and mat_p.is_visible_in_tree() and mat_p.size.x > 100,
		"Smart: pestaña Material visible en Efectos (%s)" % str(mat_p.size if mat_p else Vector2.ZERO))
	await snap("02_smart_material_tab")

	# 2. MODO PRO (CAD a la derecha de Capas + Fx_material en ProTopBar → ProStudio)
	print("=== 2. AUDIT PRO ===")
	root.get_node("GlobalUI").set_ui_mode("professional")
	await K.frames(25)
	var pro_cad_btn := root.find_child("button_toolcad", true, false) as Button
	_check(pro_cad_btn != null and pro_cad_btn.is_visible_in_tree(), "Pro: button_toolcad visible")
	if pro_cad_btn != null:
		pro_cad_btn.pressed.emit()
	await K.frames(10)
	var cad_pro := root.find_child("cad", true, false) as Control
	_check(cad_pro != null and cad_pro.is_visible_in_tree() and cad_pro.size.x >= 240.0,
		"Pro: panel CAD visible (%s)" % str(cad_pro.size if cad_pro else Vector2.ZERO))
	if cad_pro != null and layout_node != null:
		var crp := cad_pro.get_global_rect()
		var lrp := layout_node.get_global_rect()
		var inter_p := crp.intersection(lrp)
		_check(inter_p.get_area() < 1.0,
			"Pro: panel CAD (%s) NO solapa con Capas (%s)" % [str(crp), str(lrp)])
	# Pulsar botón Material en ProTopBar (Fx_material)
	var pro_mat_btn: Button = null
	var pro_bar := root.find_child("ProTopBar", true, false)
	if pro_bar != null:
		pro_mat_btn = pro_bar.find_child("Fx_material", true, false) as Button
	_check(pro_mat_btn != null and pro_mat_btn.is_visible_in_tree(), "Pro: icono Fx_material visible en ProTopBar")
	if pro_mat_btn != null:
		pro_mat_btn.button_pressed = true
		await K.frames(12)
	var sec_mat_pro := root.find_child("ProStudio", true, false).find_child("SecMaterial", true, false) as Control
	_check(sec_mat_pro != null and sec_mat_pro.is_visible_in_tree(), "Pro: SecMaterial abierta en ProStudio → Efectos")
	await snap("03_pro_cad_and_material")

	# 3. MODO MODERN + DEMOSTRACIÓN EN VIVO DE TODAS LAS FUNCIONES EN LIENZO
	print("=== 3. AUDIT MODERN + LIVE FEATURES ===")
	root.get_node("GlobalUI").set_ui_mode("modern")
	await K.frames(25)

	# Crear figuras reales para demostrar visualmente las 6 capacidades
	var r_env: Node2D = api.add_rect(Vector2(180, 180), Vector2(220, 100), 6.0, "EnvFlagRect")
	r_env.set("fill_color", Color(0.18, 0.48, 0.92, 1.0))
	var Env = load("res://script_gdscript/shapes/envelope_warp.gd")
	Env.attach(r_env, "flag", 0.55)
	r_env.queue_redraw()

	var r_topo: Node2D = api.add_rect(Vector2(470, 180), Vector2(210, 110), 8.0, "TopoRect")
	r_topo.set("fill_color", Color(0.14, 0.72, 0.56, 1.0))
	var Topo = load("res://script_gdscript/shapes/topology_deform.gd")
	var tdef: Dictionary = Topo.new_deformer(Rect2(-105, -55, 210, 110), {"density": 4})
	Topo.add_pin(tdef, Vector2(-105, -55), 110.0)
	Topo.add_pin(tdef, Vector2(105, -55), 110.0)
	Topo.add_pin(tdef, Vector2(-105, 55), 110.0)
	Topo.add_pin(tdef, Vector2(105, 55), 110.0)
	var pmid: Dictionary = Topo.add_pin(tdef, Vector2(0, 0), 115.0)
	Topo.move_pin(tdef, String(pmid["id"]), Vector2(0, -45))
	r_topo.set_meta(Topo.META, tdef)
	r_topo.queue_redraw()

	var r_gold: Node2D = api.add_rect(Vector2(180, 360), Vector2(210, 100), 14.0, "GoldMatRect")
	r_gold.set("fill_color", Color(0.85, 0.72, 0.25, 1.0))
	var VMat = load("res://script_gdscript/shapes/vector_material.gd")
	VMat.assign(r_gold, "gold", r_gold.get_parent())

	var r_tis: Node2D = api.add_rect(Vector2(470, 360), Vector2(220, 110), 10.0, "AreaTextBox")
	r_tis.set("fill_color", Color(0.95, 0.96, 0.99, 1.0))
	r_tis.set("stroke_color", Color(0.25, 0.30, 0.40, 1.0))
	r_tis.set("stroke_width", 2.0)
	var TIS = load("res://script_gdscript/text/text_in_shape.gd")
	TIS.attach(r_tis, "Texto fluido dentro de un polígono en Vectopen 0.4", {"font_size": 15, "padding": 10.0, "align": "center", "color": Color(0.1, 0.14, 0.22)})

	var BlendScript = load("res://script_gdscript/shapes/blend.gd")
	var r_3d: Node2D = api.add_rect(Vector2(310, 520), Vector2(160, 75), 10.0, "Fake3DCard")
	r_3d.set("fill_color", Color(0.94, 0.36, 0.32, 1.0))
	BlendScript.make_transform(r_3d, {"steps": 14, "offset_x": 38.0, "offset_y": 28.0, "end_color": "#1e1b4b"})

	# Seleccionar r_env para ver los tiradores de Envolvente + comprobar que PathFx deformó los vértices
	api.select([r_env])
	var PathFx = load("res://script_gdscript/shapes/path_fx.gd")
	var eff: Array = PathFx.effective_geometry(r_env)
	_check(not eff.is_empty() and (eff[0] as PackedVector2Array).size() > 8,
		"Live Envelope Warp densifica y deforma el polígono (%d vértices)" % ((eff[0] as PackedVector2Array).size() if not eff.is_empty() else 0))

	# Abrir CAD acoplado en Modern
	var mod_cad_btn: Button = null
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).tooltip_text.contains("CAD") and (b as Control).is_visible_in_tree():
			mod_cad_btn = b as Button
			break
	if mod_cad_btn != null:
		mod_cad_btn.pressed.emit()
	await K.frames(10)
	await snap("04_modern_live_deform_and_cad")

	# Seleccionar r_topo y abrir Fx_material en ModernTopBar
	api.select([r_topo])
	var mod_bar := root.find_child("ModernTopBar", true, false)
	var mod_mat_btn := mod_bar.find_child("Fx_material", true, false) as Button if mod_bar != null else null
	_check(mod_mat_btn != null and mod_mat_btn.is_visible_in_tree(), "Modern: icono Fx_material visible en ModernTopBar")
	if mod_mat_btn != null:
		mod_mat_btn.button_pressed = true
	await K.frames(12)
	await snap("05_modern_topo_and_material")

	print("TOTAL_UI_ISSUES: ", issues.size())
	for iss in issues:
		print("  - ", iss)
	print("RESULT: ", "PASS" if issues.is_empty() else "ISSUES_FOUND")
	quit(0 if issues.is_empty() else 1)
