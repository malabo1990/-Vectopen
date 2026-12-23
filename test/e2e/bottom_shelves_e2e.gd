## BARRAS DE ABAJO (2026-12-22): pinceles al activar el Pincel (como Blender) y
## trabajos recientes con vista previa al iniciar. En Smart, Modern y Pro.
## SHELF_DOCS=carpeta → añade esos documentos (se abren COPIAS).
extends SceneTree
var K
const OUT := "user://bottom_shelves"

func _init() -> void:
	_run.call_deferred()
	create_timer(100.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func shelf(n: String) -> Control:
	return current_scene.find_child(n, true, false) as Control

func click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		root.push_input(e, true)
		await K.frames(2)

## En reposo la app no redibuja: se pide un dibujo antes de la captura.
func shot(n: String) -> void:
	current_scene.queue_redraw()
	await K.frames(3)
	root.get_texture().get_image().save_png(OUT.path_join(n + ".png"))

func strokes() -> int:
	return K.api.artboard().get_children().filter(func(n): return n is Line2D).size()

func inside(c: Control, mode: String, what: String) -> void:
	var r := c.get_global_rect()
	var span: Array = c.free_span()
	K.check("%s %s en el hueco libre" % [mode, what], r.position.x >= span[0] and r.end.x <= span[1] and r.end.y <= span[2] and r.size.x > 200, "%s hueco %s" % [r, span])

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	var sm = root.get_node("SaveManager")
	var rf = root.get_node("RecentFilesManager")
	rf.clear()
	K.check("arranque", await K.boot("smart"))
	K.check("sin recientes no hay barra", not shelf("RecentShelf").visible)
	# dos documentos de prueba
	var docs: Array = []
	for i in 2:
		sm.new_project("p%d" % i)
		await K.frames(6)
		K.api.add_rect(Vector2(500 + i * 300, 400), Vector2(500, 300), 0)
		await K.frames(4)
		var p := ProjectSettings.globalize_path(OUT.path_join("Cartel %d.vtp" % (i + 1)))
		sm._on_save_as_selected(p)
		docs.append(p)
	var extra := OS.get_environment("SHELF_DOCS")
	if extra != "":
		for f in DirAccess.get_files_at(extra):
			var p := ProjectSettings.globalize_path(OUT.path_join(f))
			DirAccess.copy_absolute(extra.path_join(f), p)
			rf.add_file(p)
			docs.append(p)
	rf.add_file("/no/existe.vtp")
	await create_timer(0.3).timeout
	# segundo arranque, ya con recientes
	sm.new_project("nuevo")
	sm.current_path = ""
	sm.is_modified = false
	root.get_node("ToolManager").switch_tool("move")
	K.check("segundo arranque", await K.boot("smart"))
	sm.is_modified = false
	var rs := shelf("RecentShelf")
	K.check("al iniciar se ven los recientes", rs.visible and rs._cards.size() == docs.size(), "%d de %d" % [rs._cards.size(), docs.size()])
	K.check("el que no existe no sale", not rs._cards.has("/no/existe.vtp"))
	var worst := 0.0
	var tanda := 0.0
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 15000:
		var t := Time.get_ticks_usec()
		await process_frame
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		if ms > 60.0:
			print("LENTO %.0f ms cola=%s tanda=%.0f" % [ms, rs.previews._queue.map(func(p): return p.get_file()), rs.previews.worst_ms])
		worst = maxf(worst, ms)
		tanda = maxf(tanda, rs.previews.worst_ms)
		if rs.previews._queue.is_empty() and not rs.previews._busy:
			break
	K.note("vistas_previas_listas_ms", Time.get_ticks_msec() - t1)
	K.note("peor_tanda_ms", tanda)
	K.check("preparar las fotos no congela", worst < 120.0, "%.0f ms" % worst)
	K.note("peor_fotograma_vistas_previas_ms", worst)
	for d in docs:
		var tx = rs._cards[d].get_node("Preview").texture if rs._cards.has(d) else null
		var small: bool = FileAccess.get_file_as_bytes(d).size() <= rs.Previews.MAX_READ
		K.check("vista previa: " + d.get_file(), not small or (tx and maxi(tx.get_width(), tx.get_height()) >= 200), "" if small else "archivo grande: foto al abrirlo")
	K.check("las páginas de las fotos no quedan en el editor", get_nodes_in_group("artboards").size() == K.api.artboard().get_parent().get_children().filter(func(c): return c.is_in_group("artboards")).size())
	for mode in ["smart", "modern", "professional"]:
		root.get_node("GlobalUI").set_ui_mode(mode)
		await K.frames(40)
		K.check(mode + " recientes visible", rs.visible)
		inside(rs, mode, "recientes")
		await shot("recientes_" + mode)
	# «Abrir…»: diálogo en la carpeta del más reciente; cancelar no toca nada
	var ob: Button = rs._btn_open
	K.check("botón Abrir con texto y nombre accesible", ob.text != "" and ob.icon != null and ob.accessibility_name != "" and rs.get_global_rect().encloses(ob.get_global_rect()))
	# (en Flatpak el diálogo lo abre el escritorio: aquí no se enseña)
	K.check("el botón está conectado", ob.pressed.get_connections().size() == 1)
	rs.browse(false)
	await K.frames(3)
	K.check("el diálogo empieza en la carpeta del más reciente", is_instance_valid(rs._dialog) and rs._dialog.current_dir.trim_suffix("/") == String(rs.recent_docs()[0]).get_base_dir(), rs._dialog.current_dir)
	rs._dialog.canceled.emit()
	await K.frames(4)
	K.check("cancelar: la barra sigue", rs.visible and not is_instance_valid(rs._dialog))
	rs.browse(false)
	await K.frames(4)
	rs._dialog.file_selected.emit(docs[1])
	await create_timer(0.6).timeout
	K.check("elegir un archivo lo abre", sm.current_path == docs[1] and not rs.visible, sm.current_path)
	sm.is_modified = false
	rs.open_shelf()
	await K.frames(20)
	# clic real en la primera tarjeta
	var card: Button = rs._cards[docs[0]]
	rs.scroll.ensure_control_visible(card)
	await K.frames(3)
	await click(card.get_global_rect().get_center())
	await create_timer(0.5).timeout
	K.check("el clic abre el documento", sm.current_path == docs[0], sm.current_path)
	K.check("y la barra se quita", not rs.visible)
	DirAccess.remove_absolute(rs.Previews.file_for(docs[0]))
	await create_timer(2.5).timeout
	K.check("foto al abrir, desde el lienzo", rs.Previews.is_fresh(docs[0]))
	# ── pinceles ──
	var bs := shelf("BrushShelf")
	K.check("sin Pincel no hay barra", not bs.visible)
	for mode in ["smart", "modern", "professional"]:
		root.get_node("GlobalUI").set_ui_mode(mode)
		await K.frames(10)
		K.canvas.switch_tool("brush")
		await K.frames(40)
		K.check(mode + " pinceles visible", bs.visible and bs._cards.size() == bs.PanelBrush.STYLES_INFO.size())
		inside(bs, mode, "pinceles")
		var before := strokes()
		for id in ["marker", "calligraphy"]:
			var b: Button = bs._cards[id]
			bs.scroll.ensure_control_visible(b)
			await K.frames(2)
			await click(b.get_global_rect().get_center())
			var on: Array = bs._cards.keys().filter(func(k): return bs._cards[k].button_pressed)
			K.check("%s clic elige %s" % [mode, id], K.canvas.get_current_tool().brush_style == id and on == [id], str(on))
		K.check(mode + " el clic no dibuja debajo", strokes() == before)
		await shot("pinceles_" + mode)
	# cambio desde fuera, guardar pincel, plegar
	var t = K.canvas.get_current_tool()
	t.apply_brush_style("pencil")
	await K.frames(3)
	K.check("sigue los cambios del panel", bs._cards["pencil"].button_pressed)
	t.brush_width = 17.0
	bs.BrushPresets.add("Tinta gorda", t)
	call_group("brush_shelf", "refresh_presets")
	t.brush_width = 3.0
	bs.pick_preset("Tinta gorda")
	await K.frames(3)
	K.check("pincel guardado en la barra", bs._preset_cards["Tinta gorda"].button_pressed and not bs._cards["pencil"].button_pressed and is_equal_approx(t.brush_width, 17.0))
	await shot("pinceles_guardado")
	var w := bs.size.x
	bs.set_folded(true)
	await K.frames(4)
	K.check("plegada ocupa poco", bs.size.x < 60 and w > 300, "%s → %s" % [w, bs.size.x])
	await shot("pinceles_plegada")
	bs.set_folded(false)
	root.get_node("ThemeManager").set_mode("dark")
	await K.frames(10)
	await shot("pinceles_tema")
	K.canvas.switch_tool("move")
	await K.frames(3)
	K.check("al dejar el Pincel se quita", not bs.visible)
	for d in docs:
		DirAccess.remove_absolute(rs.Previews.file_for(d))
		DirAccess.remove_absolute(d)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
