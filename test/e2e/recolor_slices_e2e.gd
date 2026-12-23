## RECOLOREAR ILUSTRACIÓN y SECTORES DE EXPORTACIÓN con la interfaz real:
##  · menú contextual → «Recolorear ilustración…» abre el diálogo con los
##    colores de la selección (también dentro de un grupo);
##  · cambiar un color o el tono se ve EN VIVO en el lienzo;
##  · Cancelar lo devuelve todo; Aceptar deja UN paso de deshacer;
##  · «Convertir en sector de exportación» y «Exportar sectores» (API).
extends SceneTree

const CMA = preload("res://script_gdscript/ui/context_menu_actions.gd")
const Slices = preload("res://script_gdscript/system/export_slices.gd")

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func dlg() -> Window:
	for c in root.get_children():
		if c is Window and String(c.name) == "RecolorDialog" and not c.is_queued_for_deletion():
			return c
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://recolor_slices")
	for mode in ["modern", "professional"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var hm = root.get_node("HistoryManager")
		var ab: Node2D = await K.artboard(Vector2(900, 600), "Color " + mode, Color.WHITE)
		await K.look_at(ab)
		var a = api.add_rect(Vector2(200, 200), Vector2(120, 80), 0.0, "A")
		var b = api.add_ellipse(Vector2(400, 200), Vector2(100, 100))
		var c = api.add_star(Vector2(600, 200), 50, 5)
		a.fill_color = Color(0.9, 0.1, 0.1)
		b.fill_color = Color(0.9, 0.1, 0.1)
		c.fill_color = Color(0.1, 0.3, 0.9)
		for n in [a, b, c]:
			n.stroke_width = 0.0
		var g = api.group([b, c])
		api.select([a, g])
		hm.clear()
		await K.frames(4)
		var host := current_scene
		CMA.execute("recolor", host)
		await K.frames(6)
		var d = dlg()
		K.check("%s: el diálogo Recolorear se abre desde el menú" % mode, d != null)
		if d == null:
			continue
		K.check("%s: lista los 2 colores (también dentro del grupo)" % mode, d._rows.size() == 2, str(d._rows.size()))
		var red_pick: ColorPickerButton = null
		for r in d._rows:
			if (r["from"] as Color).r > 0.8:
				red_pick = r["picker"]
		red_pick.color = Color(0.1, 0.8, 0.2)
		red_pick.color_changed.emit(red_pick.color)
		await K.frames(4)
		K.check("%s: vista previa en vivo (rojo → verde en los dos)" % mode, a.fill_color.g > 0.7 and b.fill_color.g > 0.7 and c.fill_color.b > 0.8)
		d.s_hue.value = 60
		await K.frames(4)
		K.check("%s: el tono se aplica a todos" % mode, not c.fill_color.is_equal_approx(Color(0.1, 0.3, 0.9)))
		await K.shot("%s_recolorear" % mode)
		d.cancel()
		await K.frames(4)
		K.check("%s: Cancelar lo devuelve todo" % mode, a.fill_color.is_equal_approx(Color(0.9, 0.1, 0.1)) and c.fill_color.is_equal_approx(Color(0.1, 0.3, 0.9)))
		CMA.execute("recolor", host)
		await K.frames(6)
		d = dlg()
		d.s_sat.value = -100
		await K.frames(3)
		d.accept()
		await K.frames(4)
		K.check("%s: Aceptar deja la ilustración en gris" % mode, a.fill_color.s < 0.05 and c.fill_color.s < 0.05)
		api.undo()
		await K.frames(3)
		K.check("%s: un deshacer devuelve los colores" % mode, a.fill_color.is_equal_approx(Color(0.9, 0.1, 0.1)) and c.fill_color.is_equal_approx(Color(0.1, 0.3, 0.9)))
		# ── sectores ──
		var r = api.add_rect(Vector2(300, 450), Vector2(160, 100), 0.0, "Banner")
		api.select([r])
		await K.frames(3)
		K.check("%s: «Convertir en sector» disponible" % mode, CMA.can_make_slice(host))
		CMA.execute("make_slice", host)
		await K.frames(4)
		var sl: Array = Slices.slices_of(ab)
		K.check("%s: el rectángulo pasa a sector" % mode, sl.size() == 1 and String(sl[0].name).begins_with("Banner") and r.get_parent() == null)
		api.select([])
		await K.frames(3)
		K.check("%s: «Exportar sectores» aparece sin selección" % mode, CMA.has_slices(host))
		var out: Array = await api.export_slices("user://recolor_slices/sectores_" + mode, ["png"], [1.0, 2.0])
		K.check("%s: exporta el sector a 1× y 2×" % mode, out.size() == 2, str(out))
		await K.shot("%s_sector" % mode)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
