# =============================================================================
# ORTOGRAFÍA en el panel Texto: un texto con faltas → «Revisar» las lista,
# «Sugerir» da la buena, un clic la corrige (con deshacer), «Añadir» y
# «Ignorar» las quitan de la lista.
# =============================================================================
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _press(b: Button) -> void:
	b.pressed.emit()
	await K.frames(3)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://spell_panel")
	if not await K.boot("modern"):
		quit(1); return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 500), "T", Color.WHITE)
	await K.look_at(ab, 0.0)
	var t: Node2D = api.add_text(Vector2(100, 200), "La aplicacion de ortografia corrige textos qeuso", 32)
	t.set_meta("text_language", "es")
	api.select([t])
	await K.frames(6)
	var sec = load("res://script_gdscript/ui/components/spell_section.gd").new()
	root.add_child(sec)
	await K.frames(2)
	sec.review()
	await K.frames(3)
	var rows: int = sec._list.get_child_count()
	K.check("«Revisar» lista las 3 faltas", rows == 3, str(rows))
	var sb: Button = sec._list.find_child("Suggest_aplicacion", true, false)
	var t0 := Time.get_ticks_msec()
	await _press(sb)
	print("BENCH sugerir_ms=%d" % (Time.get_ticks_msec() - t0))
	var fix: Button = sec._list.find_child("Fix_aplicación", true, false)
	K.check("«Sugerir» propone «aplicación»", fix != null)
	if fix:
		await _press(fix)
	await K.frames(4)
	var txt := String(t.get_meta("text", ""))
	K.check("un clic corrige el texto", txt.begins_with("La aplicación de"), txt)
	K.check("…y la lista se actualiza (quedan 2)", sec._list.get_child_count() == 2 or sec._list.get_children().filter(func(c): return not c.is_queued_for_deletion()).size() == 2)
	api.undo()
	await K.frames(4)
	K.check("Ctrl+Z deshace la corrección", String(t.get_meta("text", "")).begins_with("La aplicacion de"), String(t.get_meta("text", "")))
	sec._ignored["qeuso"] = true
	sec.review()
	await K.frames(3)
	var left: int = sec._list.get_children().filter(func(c): return not c.is_queued_for_deletion()).size()
	K.check("«Ignorar» la quita de la lista", left == 2, str(left))
	# el panel Texto real (botón Texto de la barra) tiene la sección
	sec.queue_free()
	api.select([t])
	var tb: Node = root.find_child("ModernBottomToolbar", true, false)
	var bt: Button = tb.find_child("Tool_text", true, false) if tb else null
	if bt:
		bt.pressed.emit()
	for i in 20:
		await process_frame
	var pp: Node = null
	for n in root.find_children("SpellSection", "", true, false):
		if not n.is_queued_for_deletion():
			pp = n
	K.check("el panel Texto tiene la sección Ortografía", pp != null and (pp as Control).is_visible_in_tree())
	if pp:
		(pp.find_child("SpellCheck", true, false) as Button).pressed.emit()
		await K.frames(4)
		var sc := pp.get_parent()
		while sc and not (sc is ScrollContainer):
			sc = sc.get_parent()
		if sc:
			(sc as ScrollContainer).ensure_control_visible(pp)
		for i in 10:
			await process_frame
		await K.shot("panel_texto")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
