## Cierre limpio: arranca la app y pide cerrar como la X de la ventana
## (NOTIFICATION_WM_CLOSE_REQUEST → camino normal de la app, con su aviso de
## cambios sin guardar). El registro no debe tener «leaked» ni errores.
##   test/run_e2e.sh clean_exit_e2e   (y revisar el registro tras «CLOSE»)
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()
	create_timer(120.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT (la app no se cerró)")
		quit(2))

func _run() -> void:
	DisplayServer.window_set_current_screen(int(OS.get_environment("VECTOPEN_TEST_SCREEN")) if OS.has_environment("VECTOPEN_TEST_SCREEN") else mini(1, DisplayServer.get_screen_count() - 1))
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	# QUIT_AT_FRAME=n: cerrar a los n fotogramas (¿en qué fase nace la fuga?)
	if OS.get_environment("QUIT_AT_FRAME") != "":
		for _f in int(OS.get_environment("QUIT_AT_FRAME")):
			await process_frame
		print("CLOSE en el fotograma %s (startup_done=%s)" % [OS.get_environment("QUIT_AT_FRAME"), Engine.has_meta(&"vectopen_startup_done")])
		quit(0)
		return
	for _w in 600:
		if Engine.has_meta(&"vectopen_startup_done"):
			break
		await process_frame
	for i in 60:
		await process_frame
	# Nodos fuera del árbol que nadie libera (fugas al cerrar)
	var orphans: Array = Node.get_orphan_node_ids()
	print("ORPHANS %d" % orphans.size())
	for id in orphans:
		var n := instance_from_id(id) as Node
		if n == null:
			continue
		var top: Node = n
		while top.get_parent() != null:
			top = top.get_parent()
		if top == n or OS.has_environment("ORPHAN_ALL"):
			var sc: Script = n.get_script()
			var kids := ""
			for c in n.get_children(true).slice(0, 6):
				kids += "%s(%s%s) " % [c.name, c.get_class(), (":" + String(c.get("text"))) if "text" in c else ""]
			print("ORPHAN raíz %s «%s» script=%s hijos=%d [%s]" % [n.get_class(), n.name, sc.resource_path if sc else "-", n.get_child_count(true), kids])
	# Búsqueda de la fuga: FREE_AUTOLOADS="A,B" libera esos autoloads antes de
	# cerrar (sin tocar project.godot); si la fuga desaparece, viene de ellos.
	for nm in OS.get_environment("FREE_AUTOLOADS").split(",", false):
		var al := root.get_node_or_null(nm.strip_edges())
		if al:
			print("FREE autoload %s" % al.name)
			al.free()
	# FREE_NODES="Nodo1,Padre/Nodo2" (relativo a la escena principal)
	for np in OS.get_environment("FREE_NODES").split(",", false):
		var nd := root.find_child(np.strip_edges(), true, false)
		if nd:
			print("FREE nodo %s" % np)
			nd.free()
	if OS.get_environment("QUIT_DIRECT") != "":
		print("CLOSE directo: quit() sin el camino de cierre de la app")
		quit(0)
		return
	print("CLOSE pidiendo cierre (como la X)")
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
