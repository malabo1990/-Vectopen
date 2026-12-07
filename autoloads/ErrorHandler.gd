# =============================================================================
# VECTOPEN CORE — ERROR HANDLER
# RUTA: res://autoloads/ErrorHandler.gd
# ORDEN DE CARGA: Primero (antes que cualquier autoload)
# =============================================================================
extends Node

## Sistema centralizado de manejo de errores.
## Proporciona reporte estructurado con categorías y severidad.

signal error_reported(category: String, code: int, message: String, severity: int)
signal warning_reported(category: String, message: String)

enum Severity {
	INFO,
	WARNING,
	ERROR,
	CRITICAL
}

enum Category {
	TOOL = 1,
	POOL = 2,
	CURSOR = 3,
	FILE = 4,
	CONFIG = 5,
	INPUT = 6,
	SCENE = 7,
	NETWORK = 8,
	GENERAL = 99
}

const CATEGORY_NAMES := {
	Category.TOOL: "Tool",
	Category.POOL: "Pool",
	Category.CURSOR: "Cursor",
	Category.FILE: "File",
	Category.CONFIG: "Config",
	Category.INPUT: "Input",
	Category.SCENE: "Scene",
	Category.NETWORK: "Network",
	Category.GENERAL: "General"
}

## Nombre de la función para la lista de fallos del informe.
const CATEGORY_ES := {
	Category.TOOL: "Herramientas", Category.POOL: "Memoria (pool)", Category.CURSOR: "Cursor",
	Category.FILE: "Archivos", Category.CONFIG: "Ajustes", Category.INPUT: "Entrada (ratón / tableta)",
	Category.SCENE: "Escena", Category.NETWORK: "Red", Category.GENERAL: "General",
}

var _error_count: int = 0
var _warning_count: int = 0


func report(category: int, message: String, severity: int = Severity.ERROR, code: int = 0) -> void:
	var cat_name = CATEGORY_NAMES.get(category, "Unknown")
	var prefix = "[%s] " % cat_name

	match severity:
		Severity.INFO:
			print(prefix + message)
		Severity.WARNING:
			_warning_count += 1
			push_warning(prefix + message)
			warning_reported.emit(cat_name, message)
		Severity.ERROR:
			_error_count += 1
			push_error(prefix + " (code=%d) " % code + message)
			error_reported.emit(cat_name, code, message, severity)
			_BugReport.capture_feature(CATEGORY_ES.get(category, "General"), "código %d" % code, message, {}, false)
		Severity.CRITICAL:
			_error_count += 1
			push_error(prefix + " [CRITICAL] (code=%d) " % code + message)
			error_reported.emit(cat_name, code, message, severity)
			_BugReport.capture_feature(CATEGORY_ES.get(category, "General"), "crítico, código %d" % code, message, {}, false)


func report_tool(message: String, severity: int = Severity.ERROR, code: int = 0) -> void:
	report(Category.TOOL, message, severity, code)


func report_pool(message: String, severity: int = Severity.ERROR, code: int = 0) -> void:
	report(Category.POOL, message, severity, code)


func report_file(message: String, severity: int = Severity.ERROR, code: int = 0) -> void:
	report(Category.FILE, message, severity, code)


func report_config(message: String, severity: int = Severity.ERROR, code: int = 0) -> void:
	report(Category.CONFIG, message, severity, code)


func get_counts() -> Dictionary:
	return {
		"errors": _error_count,
		"warnings": _warning_count
	}


func reset_counts() -> void:
	_error_count = 0
	_warning_count = 0

# ── USR-35: errores de la app → informe y «Enviar a técnico» ─────────────────
const _BugReport = preload("res://script_gdscript/system/bug_report.gd")
const NOTICE_GAP_MS := 60000
var _app_logger: Logger = null
var _last_notice_ms := -NOTICE_GAP_MS
var _seen := {}

## Avisos INTERNOS del motor que no son fallos de la app ni afectan al
## usuario: se guardan en el informe, pero sin el aviso «Se ha producido un
## error interno» (issue #11: en Steam Deck, al abrir un menú emergente,
## Godot 4.7.0 avisaba de que desconectaba señales de la ventana principal
## que no estaban conectadas — contabilidad interna de las ventanas
## emergentes, callable vacío, sin script nuestro en la traza).
class ErrorHandlerNoise:
	const PATTERNS := [
		"Attempt to disconnect a nonexistent connection from 'root:",
	]
	static func is_engine_noise(text: String, file: String, trace: String) -> bool:
		if file.begins_with("res://") or trace.strip_edges() != "":
			return false   # algo NUESTRO lo provocó: avisar
		for p in PATTERNS:
			if text.begins_with(p) and text.contains("callable: ''"):
				return true
		return false

class _AppErrorLogger extends Logger:
	var owner_node: Node = null
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var text := rationale if rationale != "" else code
		var where := "%s:%d (%s)" % [file, line, function] if file != "" else function
		var trace := ""
		for bt in script_backtraces:
			if bt and not bt.is_empty():
				trace += bt.format(0, 2)
				# push_error / errores del motor: «dónde» = la línea del SCRIPT
				if (file == "" or not file.begins_with("res://")) and bt.get_frame_count() > 0:
					where = "%s:%d (%s)" % [bt.get_frame_file(0), bt.get_frame_line(0), bt.get_frame_function(0)]
		_BugReport.capture(text, where, trace)
		if is_instance_valid(owner_node) and not ErrorHandlerNoise.is_engine_noise(text, file, trace):
			owner_node.call_deferred("_on_app_error", text)

func _enter_tree() -> void:
	if _app_logger == null:
		_app_logger = _AppErrorLogger.new()
		_app_logger.owner_node = self
		OS.add_logger(_app_logger)
	# cierres inesperados (no en pruebas: las que acaban por tiempo dejarían
	# la marca y la siguiente avisaría)
	if not _is_test_run():
		var prev: Dictionary = _BugReport.session_begin()
		if not prev.is_empty():
			get_tree().create_timer(4.0).timeout.connect(func() -> void:
				var un := get_node_or_null("/root/UserNotices")
				if un and un.has_method("show_notice"):
					un.show_notice("warning", tr("Vectopen se cerró de forma inesperada la última vez. Clic para enviar el informe al técnico."),
						func() -> void: open_contact("bug")))

static func _is_test_run() -> bool:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if String(a).contains("res://test/") or String(a).contains("gdUnit4"):
			return true
	return false

func _exit_tree() -> void:
	_BugReport.session_end()
	if _app_logger:
		OS.remove_logger(_app_logger)
		_app_logger = null

## Aviso «Se ha producido un error… · clic = enviar a técnico»: como mucho uno
## por minuto y una vez por cada error distinto (no molestar).
func _on_app_error(text: String) -> void:
	var key := text.substr(0, 120)
	if _seen.has(key):
		return
	_seen[key] = true
	var now := Time.get_ticks_msec()
	if now - _last_notice_ms < NOTICE_GAP_MS:
		return
	_last_notice_ms = now
	var un := get_node_or_null("/root/UserNotices")
	if un and un.has_method("show_notice"):
		un.show_notice("error", tr("Se ha producido un error interno. Clic para enviar el informe al técnico."),
			func() -> void: open_contact("bug"))

## Diálogo «Contactar con el técnico» (Ayuda / Acerca de y el aviso de error).
func open_contact(kind: String = "bug") -> Window:
	return load("res://script_gdscript/ui/contact_dialog.gd").open(get_tree(), kind)
