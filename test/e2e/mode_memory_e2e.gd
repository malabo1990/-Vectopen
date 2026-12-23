## MEMORIA AL CAMBIAR DE MODO (2026-12-22): el lateral de Modern y el de Pro se
## liberan al dejar esos modos y vuelven a crearse, funcionando, al regresar.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))
func rss() -> float:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	while f and not f.eof_reached():
		var l := f.get_line()
		if l.begins_with("VmRSS:"):
			return float(l.split(":")[1].strip_edges().split(" ")[0]) / 1024.0
	return -1.0
func nodes() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
func mode(m: String) -> float:
	var t := Time.get_ticks_usec()
	root.get_node("GlobalUI").set_ui_mode(m)
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	await K.frames(25)
	return ms
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mode_memory")
	K.check("arranque", await K.boot("smart"))
	var aui = get_first_node_in_group("adaptive_ui_manager")
	var r = K.api.add_rect(Vector2(300, 300), Vector2(200, 100), 0)
	await K.frames(5)
	aui.release_unused_panels()
	await K.frames(5)
	var n0 := nodes()
	var seen: Array = []
	for i in 3:
		var ms_m: float = await mode("modern")
		K.sm.set_selection([r])
		await K.frames(6)
		var insp = aui.docked_inspector
		K.check("vuelta %d Modern: inspector" % i, is_instance_valid(insp) and insp.is_visible_in_tree())
		K.canvas.switch_tool("brush")
		await K.frames(8)
		var brush: Control = aui._get_tool_panel("brush")
		K.check("vuelta %d Modern: panel Pincel acoplado" % i, is_instance_valid(brush) and insp.is_ancestor_of(brush))
		var ms_p: float = await mode("professional")
		K.sm.set_selection([r])
		await K.frames(6)
		var ps = aui.pro_studio
		K.check("vuelta %d Pro: lateral" % i, is_instance_valid(ps) and ps.is_visible_in_tree() and is_equal_approx(ps._spin_w.value, 200.0), str(ps._spin_w.value))
		var full := nodes()
		K.canvas.switch_tool("move")
		await mode("smart")
		K.check("vuelta %d: todavía no se destruye" % i, is_instance_valid(aui.pro_studio))
		var t := Time.get_ticks_usec()
		aui.release_unused_panels()
		await process_frame
		var ms_r := (Time.get_ticks_usec() - t) / 1000.0
		await K.frames(10)
		K.check("vuelta %d: laterales liberados" % i, not is_instance_valid(insp) and not is_instance_valid(ps))
		K.check("vuelta %d: el panel Pincel sigue vivo" % i, is_instance_valid(brush) and brush.is_inside_tree())
		seen.append(nodes())
		print("INFO nodos %d → %d → %d · huérfanos %d · RSS %.0f MB · Modern %.0f ms · Pro %.0f ms · liberar %.0f ms" % [n0, full, nodes(), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), rss(), ms_m, ms_p, ms_r])
		K.check("vuelta %d: se recuperan los nodos" % i, full - nodes() > 1500, str(full - nodes()))
	K.check("sin crecer en cada vuelta", absi(seen[2] - seen[1]) < 30, str(seen))
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
