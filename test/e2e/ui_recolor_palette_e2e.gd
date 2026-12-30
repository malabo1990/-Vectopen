# =============================================================================
# RECOLOREAR → «Paleta» (armonías OKLCH, palettes.gd) en FORCE_MODE:
#   · cada tipo cambia los colores EN VIVO; el blanco y el negro se conservan
#     y al desmarcar la casilla también cambian;
#   · «Otra variante» da otros colores; «Guardar en muestras» los añade;
#   · Cancelar devuelve todo; Aceptar = un paso de deshacer.
# =============================================================================
extends SceneTree
const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func dlg() -> Window:
	for c in root.get_children():
		if c is Window and String(c.name) == "RecolorDialog" and not c.is_queued_for_deletion():
			return c
	return null

## Clic de ratón (la ventana va incrustada en la principal).
func click(c: Control) -> void:
	var w := c.get_window()
	var p := c.get_global_rect().get_center() + (Vector2(w.position) if w != root else Vector2.ZERO)
	var mm := InputEventMouseMotion.new()
	mm.position = p
	mm.global_position = p
	Input.parse_input_event(mm)
	await K.frames(2)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = p
		ev.global_position = p
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(ev)
		await K.frames(2)
	await K.frames(3)

func finish() -> void:
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(1 if K.fails else 0)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://recolor_palette")
	var mode := OS.get_environment("FORCE_MODE")
	if mode == "":
		mode = "modern"
	if not await K.boot(mode):
		quit(1)
		return
	var api = K.api
	var hm = root.get_node("HistoryManager")
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Paletas", Color.WHITE)
	await K.look_at(ab)
	var cols := [Color("c8452d"), Color("2d6fc8"), Color("e8b23a"), Color("3a9e5f"), Color.BLACK, Color.WHITE]
	var ns: Array = []
	for i in cols.size():
		var r = api.add_rect(Vector2(120 + i * 130, 300), Vector2(110, 200), 0.0, "R%d" % i)
		r.fill_color = cols[i]
		r.stroke_width = 0.0
		ns.append(r)
	api.select(ns)
	hm.clear()
	await K.frames(4)
	CMA.execute("recolor", current_scene)
	await K.frames(6)
	var d = dlg()
	K.check("diálogo abierto con la fila Paleta", d != null and d.pal_kind != null)
	if d == null:
		finish()
		return
	K.check("sin paleta: solo el desplegable", not d.find_child("PaletteShuffle", true, false).visible)
	K.check("color de partida: uno con color, no gris", d.pal_base.color.s > 0.3, d.pal_base.color.to_html())
	var seen := {}
	for i in range(1, d.pal_kind.item_count):
		d.pal_kind.select(i)
		d.pal_kind.item_selected.emit(i)
		await K.frames(3)
		var now := ns.map(func(n): return n.fill_color.to_html(false))
		seen[str(now)] = true
		K.check("%s: cambia en vivo; negro y blanco igual" % d.pal_kind.get_item_text(i), now.slice(0, 4) != cols.slice(0, 4).map(func(c): return c.to_html(false)) and now[4] == "000000" and now[5] == "ffffff", str(now))
		if i in [2, 5]:
			await K.shot("%s_paleta_%d" % [mode, i])
	K.check("cada tipo es distinto", seen.size() == d.pal_kind.item_count - 1, str(seen.size()))
	var before := str(ns.map(func(n): return n.fill_color))
	await click(d.find_child("PaletteShuffle", true, false))
	K.check("«Otra variante» (ratón): otros colores", str(ns.map(func(n): return n.fill_color)) != before)
	await click(d.pal_keep)
	K.check("desmarcar: el negro y el blanco también", ns[4].fill_color != Color.BLACK and ns[5].fill_color != Color.WHITE)
	var PS = load("res://script_gdscript/ui/PaletteSaveGrid.gd")
	var had: int = PS.load_entries().size()
	await click(d.find_child("PaletteSave", true, false))
	K.check("«Guardar en muestras» (ratón)", PS.load_entries().size() > had and d.find_child("PaletteSave", true, false).disabled, "%d → %d" % [had, PS.load_entries().size()])
	await click(d.find_child("Cancel", true, false))
	K.check("Cancelar: todo como estaba", range(6).all(func(i): return ns[i].fill_color.is_equal_approx(cols[i])))
	CMA.execute("recolor", current_scene)
	await K.frames(6)
	d = dlg()
	d.pal_kind.select(4)
	d.pal_kind.item_selected.emit(4)
	await K.frames(3)
	await click(d.find_child("Ok", true, false))
	K.check("Aceptar: queda cambiado", not ns[1].fill_color.is_equal_approx(cols[1]))
	K.check("y el diálogo se cierra", dlg() == null)
	api.undo()
	await K.frames(3)
	K.check("un solo deshacer", range(6).all(func(i): return ns[i].fill_color.is_equal_approx(cols[i])))
	finish()
