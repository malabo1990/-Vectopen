## REORGANIZACIÓN de la barra de herramientas (pedido del usuario), en Smart,
## Modern y Pro, con la interfaz real:
##  · la barra ya NO tiene Fusión, Cuchillo, Tijeras ni Borrador vectorial;
##  · Cuchillo y Tijeras están en el panel «Bézier y nodos» (con icono) y
##    activan su herramienta; el Borrador vectorial, en el panel Pincel;
##  · la Tabla está en el panel de Texto e inserta una tabla;
##  · la Fusión está en el panel Efectos (grupo Objetos): en gris con un solo
##    objeto (con el motivo) y crea la fusión con dos.
extends SceneTree

const Blend = preload("res://script_gdscript/shapes/blend.gd")
const Table = preload("res://script_gdscript/shapes/table.gd")

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(500.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func visible_btn(nm: String) -> Button:
	for b in root.find_children(nm, "Button", true, false):
		if (b as Control).is_visible_in_tree():
			return b
	return null

func fx_panel() -> Control:
	for n in root.find_children("*", "PanelContainer", true, false):
		var s: Script = n.get_script()
		if s and String(s.resource_path).ends_with("panels/effects/effects.gd") and (n as Control).is_visible_in_tree():
			return n
	return null

func open_fx(mode: String) -> Control:
	if mode == "professional":
		var pro := root.find_children("*", "", true, false).filter(func(n): return n.get_script() and String(n.get_script().resource_path).ends_with("pro_studio.gd"))
		if not pro.is_empty() and pro[0].has_method("_select_tab_b"):
			pro[0]._select_tab_b(2)
	elif mode == "smart":
		if fx_panel() == null:
			root.get_node("GlobalEvents").emit_safe("request_floating_panel", "panel__effects")
	await K.frames(8)
	return fx_panel()

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://toolbar_reorg")
	var modes := ["smart", "modern", "professional"]
	if OS.get_environment("ONLY_MODE") != "":
		modes = [OS.get_environment("ONLY_MODE")]
	for mode in modes:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var ab: Node2D = await K.artboard(Vector2(900, 600), "Barra " + mode, Color.WHITE)
		await K.look_at(ab)
		# ── la barra ya no los tiene ──
		var gone := true
		for t in ["blend", "knife", "scissors", "vector_eraser"]:
			if visible_btn("button_tool" + t) != null:
				gone = false
		var bars := root.find_children("*", "", true, false).filter(func(n): return n.get_script() and n.get_script().get_global_name() == "ModernBottomToolbar")
		for bar in bars:
			for t in ["blend", "knife", "scissors", "vector_eraser"]:
				if (bar._buttons as Dictionary).has(t):
					gone = false
		K.check("%s: Fusión, Cuchillo, Tijeras y Borrador ya no están en la barra" % mode, gone)
		await K.shot("%s_barra" % mode)
		# ── corte en «Bézier y nodos» ──
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", "bezier")
		await K.frames(6)
		var kb := visible_btn("Tool_knife")
		var sb := visible_btn("Tool_scissors")
		K.check("%s: Cuchillo y Tijeras en el panel Bézier, con icono" % mode, kb != null and sb != null and kb.icon != null and sb.icon != null)
		if kb:
			kb.pressed.emit()
			await K.frames(4)
			K.check("%s: el botón activa el Cuchillo" % mode, K.canvas.current_tool.get_class_name() == "KnifeTool")
			await K.frames(10)   # la comprobación de estado del panel va a 4 Hz
			await create_timer(0.3).timeout
			K.check("%s: el botón del Cuchillo se ve marcado" % mode, kb.button_pressed)
			await K.shot("%s_panel_bezier" % mode)
			kb.pressed.emit()   # volver a pulsar: a Mover
			await K.frames(4)
			K.check("%s: volver a pulsar vuelve a Mover" % mode, K.canvas.current_tool.get_class_name() == "MoveTool")
		# ── borrador en «Pincel» ──
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", "brush")
		await K.frames(6)
		var eb := visible_btn("Tool_vector_eraser")
		K.check("%s: Borrador vectorial en el panel Pincel" % mode, eb != null and eb.icon != null)
		if eb:
			eb.pressed.emit()
			await K.frames(4)
			K.check("%s: el botón activa el Borrador vectorial" % mode, K.canvas.current_tool.get_class_name() == "VectorEraserTool")
			await K.shot("%s_panel_pincel" % mode)
		K.canvas.switch_tool("move")
		await K.frames(3)
		# ── tabla en «Texto» ──
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", "text")
		await K.frames(6)
		var tbtn := visible_btn("TableButton")
		K.check("%s: botón Tabla en el panel de Texto" % mode, tbtn != null and tbtn.icon != null)
		if tbtn:
			var n0: int = ab.get_children().filter(func(c): return c.has_meta(Table.META)).size()
			tbtn.pressed.emit()
			await K.frames(8)
			var n1: int = ab.get_children().filter(func(c): return c.has_meta(Table.META)).size()
			K.check("%s: el botón inserta una tabla" % mode, n1 == n0 + 1, "%d → %d" % [n0, n1])
			await K.shot("%s_tabla" % mode)
		# ── Fusión en el panel Efectos ──
		var a = api.add_rect(Vector2(150, 450), Vector2(60, 60), 0.0, "A")
		var b = api.add_ellipse(Vector2(700, 450), Vector2(70, 70))
		a.fill_color = Color.RED
		b.fill_color = Color.BLUE
		api.select([a])
		await K.frames(6)
		var panel := await open_fx(mode)
		K.check("%s: panel Efectos" % mode, panel != null)
		if panel == null:
			continue
		var pop := panel.get("_add_popup") as PopupMenu
		panel.call("_on_add_pressed")
		await K.frames(3)
		var bi := pop.get_item_index(panel.BLEND_ID)
		K.check("%s: «Fusión» en el grupo Objetos" % mode, bi >= 0)
		K.check("%s: con un objeto, en gris con su motivo" % mode, bi >= 0 and pop.is_item_disabled(bi) and pop.get_item_tooltip(bi) != "", pop.get_item_tooltip(bi) if bi >= 0 else "")
		pop.hide()
		api.select([a, b])
		await K.frames(6)
		panel = await open_fx(mode)
		pop = panel.get("_add_popup") as PopupMenu
		panel.call("_on_add_pressed")
		await K.frames(3)
		bi = pop.get_item_index(panel.BLEND_ID)
		K.check("%s: con dos objetos, «Fusión» activa" % mode, bi >= 0 and not pop.is_item_disabled(bi))
		pop.id_pressed.emit(panel.BLEND_ID)
		pop.hide()
		await K.frames(8)
		var blends := ab.get_children().filter(func(c): return Blend.is_blend(c))
		K.check("%s: crea la fusión con sus pasos" % mode, blends.size() == 1, str(blends.size()))
		var sel: Array = root.get_node("SelectionManager").get_selected()
		K.check("%s: la fusión queda seleccionada (su panel se abre)" % mode, sel.size() == 1 and Blend.blend_of(sel[0]) != null)
		await K.shot("%s_fusion" % mode)
		api.undo()
		await K.frames(4)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
