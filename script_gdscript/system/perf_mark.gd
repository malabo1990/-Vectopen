# =============================================================================
# RUTA: res://script_gdscript/system/perf_mark.gd
# Marca de tiempo del arranque SIN dependencias (no arrastra ningún otro
# script al compilarse: medir no debe cambiar lo que se mide).
# VECTOPEN_PERF=1 → consola; VECTOPEN_PERF_FILE=ruta → se añade a ese archivo.
# =============================================================================
extends RefCounted

static func mark(what: String) -> void:
	var fp := OS.get_environment("VECTOPEN_PERF_FILE")
	var on := OS.has_environment("VECTOPEN_PERF")
	if fp == "" and not on:
		return
	var line := "[perf] t=%5d ms  %s" % [Time.get_ticks_msec(), what]
	if on:
		print(line)
	if fp != "":
		var f := FileAccess.open(fp, FileAccess.READ_WRITE) if FileAccess.file_exists(fp) else FileAccess.open(fp, FileAccess.WRITE)
		if f:
			f.seek_end()
			f.store_line(line)


## Marca DIFERIDA: se ejecuta cuando la cola de llamadas diferidas llega a
## ella (lo encolado antes, en orden). Sirve para ver qué diferidos de los
## _ready retrasan el primer fotograma. Sin VECTOPEN_PERF no hace nada.
static func defer(what: String) -> void:
	if OS.get_environment("VECTOPEN_PERF_FILE") == "" and not OS.has_environment("VECTOPEN_PERF"):
		return
	mark("(encolada) " + what)
	(func() -> void: mark("(ejecutada) " + what)).call_deferred()
