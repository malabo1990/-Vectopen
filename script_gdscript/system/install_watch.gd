# =============================================================================
# RUTA: res://script_gdscript/system/install_watch.gd
# La app instalada se ACTUALIZÓ con Vectopen abierto (dnf / apt / copia nueva).
# Godot vuelve a abrir su paquete por la RUTA en cada carga: con el archivo
# cambiado leería datos de otra versión en posiciones viejas → scripts
# ilegibles o cierre de golpe (SIGSEGV al salir, 2026-12-21).
#   · Lo que hace falta para guardar y salir se queda cargado en memoria.
#   · Al detectar el cambio se avisa UNA vez: guardar y reiniciar.
# =============================================================================
extends Node

signal replaced

const CHECK_SECONDS := 5.0
const KEEP := [
	"res://script_gdscript/ui/unsaved_changes_dialog.gd",
	"res://script_gdscript/system/static_caches.gd",
	"res://script_gdscript/system/io_guard.gd",
	"res://scripts/canvas/canvas_serializer.gd",
	"res://icon/logo/logo_vectopen.png",
]

var paths: PackedStringArray = []
var is_replaced := false
var _kept: Array = []
var _sig := ""

func _ready() -> void:
	if paths.is_empty():
		if OS.has_feature("editor"):
			return
		var exe := OS.get_executable_path()
		paths = [exe, exe.get_basename() + ".pck"]
	_sig = signature(paths)
	for p in KEEP:
		if ResourceLoader.exists(p):
			_kept.append(load(p))
	var t := Timer.new()
	t.wait_time = CHECK_SECONDS
	t.autostart = true
	t.timeout.connect(check)
	add_child(t)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _sig != "":
		check()

## Fecha y tamaño de los archivos de la app ("-" = no existe).
static func signature(files: PackedStringArray) -> String:
	var out := PackedStringArray()
	for f in files:
		var fa := FileAccess.open(f, FileAccess.READ) if FileAccess.file_exists(f) else null
		out.append("%d:%d" % [FileAccess.get_modified_time(f), fa.get_length()] if fa else "-")
	return "|".join(out)

func check() -> bool:
	if not is_replaced and _sig != "" and signature(paths) != _sig:
		is_replaced = true
		replaced.emit()
		var un := get_node_or_null("/root/UserNotices")
		if un and un.has_method("show_notice"):
			un.show_notice("warning", tr("Vectopen se ha actualizado. Guarda y reinicia para seguir con seguridad."))
	return is_replaced
