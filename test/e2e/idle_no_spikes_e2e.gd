## REPOSO SIN PICOS en Modern / Pro / Smart (documento vacío, sin tope de
## fotogramas): ningún fotograma de más de 7 ms. Antes los iconos Shader /
## Script / Vectorizar recorrían toda la interfaz cada 12 fotogramas (~12 ms).
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://idle_probe")
	var mode := OS.get_environment("ONLY_MODE") if OS.get_environment("ONLY_MODE") != "" else "professional"
	await K.boot(mode)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	OS.low_processor_usage_mode = false
	await K.frames(60)
	var t0 := Time.get_ticks_usec()
	var last_spike := 0
	var spikes: Array = []
	for i in 400:
		Engine.max_fps = 0
		await process_frame
		var t1 := Time.get_ticks_usec()
		var dt := (t1 - t0) / 1000.0
		if dt > 7.0:
			spikes.append("%d(+%d ms) %.1f" % [i, (t1 - last_spike) / 1000, dt])
			last_spike = t1
		t0 = t1
	print("SPIKES %s n=%d: %s" % [mode, spikes.size(), ", ".join(spikes.slice(0, 20))])
	# ¿quién? nodos con _process activo
	var procs := {}
	for n in root.find_children("*", "", true, false):
		if n.is_processing() and n.get_script():
			var k := String(n.get_script().resource_path).get_file()
			procs[k] = int(procs.get(k, 0)) + 1
	print("PROCESSING ", procs)
	var timers: Array = []
	for n in root.find_children("*", "Timer", true, false):
		if not (n as Timer).is_stopped():
			timers.append("%s/%s %.2fs" % [n.get_parent().name, n.name, (n as Timer).wait_time])
	print("TIMERS ", timers)
	var ok := spikes.size() <= 1   # el primero puede ser de calentamiento
	print("RESULT: %s" % ("OK" if ok else "FAIL %d picos" % spikes.size()))
	quit(0 if ok else 1)
