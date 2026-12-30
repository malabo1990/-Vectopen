## DIÁLOGO IMPRIMIR con la interfaz real (Modern y Smart):
##  · Ctrl+P lo abre (y NO cambia a la herramienta Párrafo);
##  · lista las impresoras del sistema (CUPS simulado) con la predeterminada
##    elegida, y siempre «Guardar como PDF…»;
##  · páginas (todas / actual / rango), papel, mosaico: el resumen de hojas;
##  · Guardar PDF escribe un PDF válido con esas hojas;
##  · Imprimir manda `lp` con la impresora, copias, papel y doble cara;
##  · recuerda los ajustes al volver a abrirlo;
##  · sin impresoras, avisa y deja «Guardar como PDF».
extends SceneTree

const PS = preload("res://script_gdscript/system/print_service.gd")

var K
var api
var lp_calls: Array = []
var no_printers := false

func _init() -> void:
	_run.call_deferred()
	create_timer(400.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func key(code: Key, ctrl := false, shift := false) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.ctrl_pressed = ctrl
		ev.shift_pressed = shift
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await K.frames(2)

func dialog() -> Window:
	for c in root.get_children():
		if c is Window and String(c.name) == "PrintDialog":
			return c
	return null

func _run() -> void:
	PS.runner = func(cmd: String, args: PackedStringArray) -> Dictionary:
		if no_printers:
			return {"code": 1, "out": ""}
		if cmd == "lpstat" and args.has("-e"):
			return {"code": 0, "out": "Oficina_HP\nPlotter_A0\n"}
		if cmd == "lpstat" and args.has("-d"):
			return {"code": 0, "out": "destino predeterminado del sistema: Oficina_HP"}
		if cmd == "lp":
			lp_calls.append(args)
			return {"code": 0, "out": "la id solicitada es Oficina_HP-7"}
		return {"code": 1, "out": ""}
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://vectopen_print.cfg"))
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://print_dialog")
	for mode in ["modern", "smart"]:
		if not await K.boot(mode):
			quit(1)
			return
		api = K.api
		var a1: Node2D = await K.artboard(Vector2(794, 1123), "Pag1", Color.WHITE)
		var a2: Node2D = await K.artboard(Vector2(2000, 3000), "Cartel", Color(1, 0.95, 0.8))
		a2.position = a1.position + Vector2(1200, 0)
		api.set_active_artboard(a1)
		api.add_rect(Vector2(300, 300), Vector2(200, 120), 0.0, "R1")
		api.set_active_artboard(a2)
		api.add_ellipse(Vector2(1000, 1500), Vector2(1200, 1200))
		await K.look_at(a1)
		K.canvas.switch_tool("move")
		await K.frames(4)
		var tool0 = K.canvas.current_tool
		# ── Ctrl+P ──
		await key(KEY_P, true)
		await K.frames(6)
		var d = dialog()
		K.check("%s: Ctrl+P abre el diálogo Imprimir" % mode, d != null and d.visible)
		K.check("%s: Ctrl+P no cambia de herramienta (P = Párrafo)" % mode, K.canvas.current_tool == tool0)
		if d == null:
			continue
		var pr: OptionButton = d.ui_printer
		var names := []
		for i in pr.item_count:
			names.append(pr.get_item_text(i))
		K.check("%s: impresoras del sistema + «Guardar como PDF…»" % mode, names.size() == 3 and names[0] == "Oficina_HP" and String(names[2]).begins_with("Guardar"), str(names))
		K.check("%s: elegida la predeterminada" % mode, d.printer() == "Oficina_HP", d.printer())
		# página actual = Cartel (activa); todas = 2
		d.ui_pages.select(0)
		d.ui_pages.item_selected.emit(0)
		await K.frames(2)
		var all_p: Array = d.pages()
		K.check("%s: todas las páginas (con las dos nuevas)" % mode, all_p.has(a1) and all_p.has(a2), str(all_p.size()))
		var n_cartel := str(all_p.find(a2) + 1)
		d.ui_pages.select(2)
		d.ui_pages.item_selected.emit(2)
		d.ui_range.text = n_cartel
		d.ui_range.text_changed.emit(n_cartel)
		await K.frames(2)
		K.check("%s: rango «%s» → solo el cartel" % [mode, n_cartel], d.pages().size() == 1 and d.pages()[0] == a2)
		# mosaico en A4
		d.ui_paper.select(1)
		d.ui_paper.item_selected.emit(1)
		d.ui_scale.select(2)
		d.ui_scale.item_selected.emit(2)
		d.ui_orient.select(1)
		d.ui_orient.item_selected.emit(1)
		await K.frames(3)
		K.check("%s: mosaico del cartel en A4: 9 hojas" % mode, d.ui_summary.text.contains("9 hoja"), d.ui_summary.text)
		await K.shot("%s_dialogo_imprimir" % mode)
		# Guardar PDF
		var pdf := ProjectSettings.globalize_path("user://print_dialog/cartel_%s.pdf" % mode)
		DirAccess.make_dir_recursive_absolute(pdf.get_base_dir())
		K.check("%s: guardar PDF" % mode, await d.save_pdf(pdf))
		var txt: String = load("res://test/e2e/lib/campaign_kit.gd").pdf_text(pdf)
		K.check("%s: PDF válido con 9 hojas" % mode, txt.begins_with("%PDF-") and txt.count("/Type /Page ") == 9, str(txt.count("/Type /Page ")))
		# imprimir: 2 copias, A4, doble cara, ajustar
		d.ui_scale.select(0)
		d.ui_scale.item_selected.emit(0)
		d.ui_copies.value = 2
		d.ui_duplex.select(1)
		d.ui_duplex.item_selected.emit(1)
		d.ui_marks.button_pressed = true
		await K.frames(2)
		lp_calls.clear()
		d.ui_print.pressed.emit()
		await K.frames(6)
		var args: String = " ".join(lp_calls[0]) if not lp_calls.is_empty() else ""
		K.check("%s: Imprimir manda lp a la impresora" % mode, args.contains("-d Oficina_HP") and args.contains("-n 2") and args.contains("media=A4") and args.contains("sides=two-sided-long-edge") and args.ends_with(".pdf"), args)
		K.check("%s: tras imprimir el diálogo se cierra" % mode, dialog() == null or not is_instance_valid(d) or d.is_queued_for_deletion())
		await K.frames(4)
		# vuelve a abrir: recuerda
		await key(KEY_P, true)
		await K.frames(6)
		var d2 = dialog()
		K.check("%s: recuerda papel, copias, doble cara y marcas" % mode, d2 != null and d2.settings()["paper"] == "A4" and int(d2.settings()["copies"]) == 2 and d2.settings()["duplex"] == "long" and bool(d2.settings()["marks"]), str(d2.settings() if d2 else {}))
		if d2:
			d2.queue_free()
		await K.frames(3)
	# sin impresoras
	no_printers = true
	var d3 = load("res://script_gdscript/ui/print_dialog.gd").open(self)
	await K.frames(6)
	K.check("sin impresoras: solo «Guardar como PDF» y un aviso", d3.ui_printer.item_count == 1 and d3.printer() == "__pdf__" and d3.ui_msg.text != "" and d3.ui_print.text == "Guardar PDF", "%d %s" % [d3.ui_printer.item_count, d3.ui_msg.text])
	await K.shot("sin_impresoras")
	d3.queue_free()
	PS.runner = Callable()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
