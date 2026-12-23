## ESTABILIDAD Y MEMORIA (2026-12-22):
##  1. Figuras borradas que siguen en la herramienta Mover no llegan a la caja
##     de selección (tumbaba la versión exportada al abrir otro archivo).
##  2. Aviso cuando el ejecutable se reemplaza con la app abierta.
##  3. En reposo profundo se devuelve al sistema la memoria libre, sin tirón.
extends SceneTree
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func rss_mb() -> float:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	while f and not f.eof_reached():
		var l := f.get_line()
		if l.begins_with("VmRSS:"):
			return float(l.split(":")[1].strip_edges().split(" ")[0]) / 1024.0
	return -1.0

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://stability_memory")
	K.check("arranque", await K.boot("smart"))
	# 1 ── selección con figuras borradas
	var bbs := root.find_children("*", "Control", true, false).filter(func(n): return n.has_method("_live_selection"))
	K.check("hay caja de selección", not bbs.is_empty())
	var bb = bbs[0]
	K.api.add_rect(Vector2(200, 200), Vector2(120, 80), 0)
	root.get_node("ToolManager").switch_tool("move")
	await K.frames(10)
	var mt = bb.move_tool_reference
	if mt == null:
		mt = K.canvas.current_tool
		bb.move_tool_reference = mt
	K.check("la caja conoce la herramienta Mover", is_instance_valid(mt))
	var a := Node2D.new()
	var b := Node2D.new()
	root.add_child(b)
	root.get_node("SelectionManager").clear()
	await K.frames(2)
	mt.selected_shapes.clear()
	mt.selected_shapes.append(a)
	mt.selected_shapes.append(b)
	a.free()
	var live = bb._live_selection()
	K.check("solo quedan las figuras vivas", live.size() == 1 and live[0] == b, str(live.size()))
	K.check("caja de párrafo sin fallo", not bb._is_paragraph_shape_selected())
	mt.selected_shapes.clear()
	b.free()
	# 2 ── ejecutable reemplazado
	var fake := "user://install_watch_test.bin"
	var f := FileAccess.open(fake, FileAccess.WRITE)
	f.store_string("v1")
	f.close()
	var w = load("res://script_gdscript/system/install_watch.gd").new()
	w.paths = PackedStringArray([fake])
	root.add_child(w)
	var hits := [0]
	w.replaced.connect(func() -> void: hits[0] += 1)
	K.check("sin cambios no avisa", not w.check())
	f = FileAccess.open(fake, FileAccess.WRITE)
	f.store_string("version 2")
	f.close()
	K.check("detecta el reemplazo", w.check())
	w.check()
	K.check("avisa una sola vez", hits[0] == 1, str(hits[0]))
	K.check("lo necesario para salir está cargado", w._kept.size() == w.KEEP.size(), "%d/%d" % [w._kept.size(), w.KEEP.size()])
	w.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fake))
	# 3 ── memoria
	var pm = root.get_node("PerformanceManager")
	var m0 := rss_mb()
	pm._last_trim_ms = -pm.TRIM_EVERY_MS
	pm._trim_memory()
	var m1 := rss_mb()
	print("BENCH rss_antes=%.0f rss_despues=%.0f coste_ms=%.1f" % [m0, m1, pm.last_trim_cost_ms])
	K.check("devuelve memoria al sistema", pm.last_trim_cost_ms >= 0.0 and m1 <= m0)
	K.check("sin tirón (< 100 ms)", pm.last_trim_cost_ms < 100.0, "%.1f ms" % pm.last_trim_cost_ms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL %d" % K.fails))
	quit(0 if K.fails == 0 else 1)
