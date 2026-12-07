# =============================================================================
# RUTA: res://script_gdscript/system/bug_report.gd
# INFORMES DE ERROR (USR-35/36/37). Decidido: el informe NO se envía solo.
#   · `capture()` lo llama el Logger de ErrorHandler con cada error de la app
#     (traza, archivo:línea); se guardan los últimos.
#   · `build()` arma el informe determinante: versión, sistema, modo de la
#     interfaz, renderizador, errores recientes con su traza y la cola del
#     registro (log).
#   · `save_local()` lo deja en user://bug_reports/ (siempre).
#   · `issue_url()` abre un issue de GitHub PRE-RELLENADO en el navegador: el
#     usuario lo revisa y lo envía él (sin servidor, sin datos a escondidas).
#     La marca <!-- vectopen-report … --> la usa la Action que lo etiqueta
#     (.github/workflows/triage-reports.yml).
# =============================================================================
extends RefCounted

const REPO := "malabo1990/-Vectopen"
const DIR := "user://bug_reports"
const MAX_ERRORS := 30
const MAX_URL_BODY := 6000   # GitHub corta URLs muy largas
## Vía SIN cuenta de GitHub: el informe va por correo a esta dirección y un
## script de Gmail (ops/email-to-issue/Code.gs) lo convierte en issue,
## quitando el correo del remitente (el repositorio es público).
const REPORT_EMAIL := "malabo1990+vectopen@gmail.com"
const MAX_MAIL_BODY := 1800  # algunos programas de correo cortan mailto: largos
const KINDS := {"bug": "Error / fallo", "suggestion": "Sugerencia", "question": "Pregunta / otro"}

static var errors: Array = []        # [{time, text, where, trace}]
static var _mutex := Mutex.new()

## FALLOS DE FUNCIONES (vectorizar, quitar fondo, mejorar ×4…): qué función,
## en qué paso, el error y con qué ajustes. Se guardan también en disco
## (sobreviven a cerrar la app) y van al informe con «Contactar / informar de
## un error», para saber qué falla en Windows / Mac / Linux de cada usuario.
const FEATURE_FILE := "user://bug_reports/fallos_funciones.json"
const MAX_FEATURE_ERRORS := 20
static var feature_errors: Array = []   # [{time, feature, step, error, ctx}]
static var _feature_loaded := false

static func capture_feature(feature: String, step: String, error: String, ctx: Dictionary = {}) -> void:
	_load_features()
	var clean := {}
	for k in ctx:
		clean[String(k)] = scrub(str(ctx[k]))
	var e := {"time": Time.get_datetime_string_from_system(false, true), "feature": feature,
		"step": step, "error": scrub(error), "ctx": clean}
	_mutex.lock()
	feature_errors.append(e)
	while feature_errors.size() > MAX_FEATURE_ERRORS:
		feature_errors.pop_front()
	var copy := feature_errors.duplicate(true)
	_mutex.unlock()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var f := FileAccess.open(FEATURE_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(copy, " "))
		f.close()
	capture("%s · %s: %s" % [feature, step, e["error"]], feature, "")

static func recent_feature_errors(n: int = 10) -> Array:
	_load_features()
	_mutex.lock()
	var out := feature_errors.slice(maxi(0, feature_errors.size() - n))
	_mutex.unlock()
	return out

static func clear_feature_errors() -> void:
	_mutex.lock()
	feature_errors.clear()
	_mutex.unlock()
	_feature_loaded = true
	if FileAccess.file_exists(FEATURE_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FEATURE_FILE))

static func _load_features() -> void:
	if _feature_loaded:
		return
	_feature_loaded = true
	if not FileAccess.file_exists(FEATURE_FILE):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(FEATURE_FILE))
	if data is Array:
		_mutex.lock()
		feature_errors = (data as Array) + feature_errors
		_mutex.unlock()

## Quita datos personales de un texto: las rutas con el nombre de usuario
## (C:\Users\Ana\…, /home/ana/…, /Users/ana/…) pasan a «~» / «user://».
static func scrub(text: String) -> String:
	var t := text
	var ud := ProjectSettings.globalize_path("user://").trim_suffix("/")
	if ud != "":
		t = t.replace(ud, "user:/").replace(ud.replace("/", "\\"), "user:/")
	for v in ["HOME", "USERPROFILE"]:
		var h := OS.get_environment(v).trim_suffix("/").trim_suffix("\\")
		if h.length() > 3:
			t = t.replace(h, "~").replace(h.replace("\\", "/"), "~")
	var re := RegEx.create_from_string("(?i)([A-Z]:[\\\\/]Users[\\\\/]|/home/|/Users/)[^\\\\/\\s\"']+")
	return re.sub(t, "$1…", true)

## Registra un error (puede llegar desde cualquier hilo).
static func capture(text: String, where: String, trace: String) -> void:
	_mutex.lock()
	errors.append({"time": Time.get_datetime_string_from_system(false, true), "text": text, "where": where, "trace": trace})
	while errors.size() > MAX_ERRORS:
		errors.pop_front()
	_mutex.unlock()

static func recent_errors(n: int = 10) -> Array:
	_mutex.lock()
	var out := errors.slice(maxi(0, errors.size() - n))
	_mutex.unlock()
	return out

static func app_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "?"))

static func _ui_mode() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var g = tree.root.get_node_or_null("GlobalUI") if tree else null
	return g.get_ui_mode() if g and g.has_method("get_ui_mode") else "?"

static func _log_tail(lines: int = 60) -> String:
	var p := "user://logs/godot.log"
	if not FileAccess.file_exists(p):
		return ""
	var t := FileAccess.get_file_as_string(p).split("\n")
	return "\n".join(t.slice(maxi(0, t.size() - lines)))

## Informe completo (Markdown). `kind` ∈ KINDS, `message` = lo que escribe el
## usuario; `with_tech` = adjuntar los datos técnicos.
## Qué librerías nativas (Rust) han cargado: texto, importadores, vectorizador.
## Sin ellas Vectopen funciona con su versión GDScript, más lenta.
static func native_status() -> String:
	var parts: Array = []
	for pair in [["texto", "VectorRichText"], ["importadores", "VectopenIO"], ["vectorizador", "ImageVectorizer"],
			["vectorizar en 2.º plano", "VectorizerJob"], ["quitar fondo IA", "BackgroundRemover"], ["mejorar ×4 IA", "ImageUpscaler"]]:
		parts.append("%s %s" % [pair[0], "sí" if ClassDB.class_exists(pair[1]) else "no"])
	return ", ".join(parts)

static func build(kind: String, message: String, email: String = "", with_tech: bool = true) -> String:
	var t := "<!-- vectopen-report kind=%s version=%s os=%s -->\n" % [kind, app_version(), OS.get_name()]
	t += "## %s\n\n%s\n\n" % [KINDS.get(kind, "Informe"), message.strip_edges() if message.strip_edges() != "" else "_(sin descripción)_"]
	if email.strip_edges() != "":
		t += "**Contacto:** %s\n\n" % email.strip_edges()
	if not with_tech:
		return t
	t += "### Datos técnicos\n\n"
	t += "- Vectopen %s · Godot %s\n" % [app_version(), Engine.get_version_info().get("string", "?")]
	t += "- Sistema: %s %s · %s\n" % [OS.get_name(), OS.get_version(), Engine.get_architecture_name()]
	t += "- Interfaz: %s · renderizador: %s\n" % [_ui_mode(), RenderingServer.get_current_rendering_method()]
	t += "- Vídeo: %s\n" % RenderingServer.get_video_adapter_name()
	t += "- Equipo: %s\n" % machine_info()
	t += "- Librerías nativas: %s\n" % native_status()
	var errs := recent_errors(10)
	if not errs.is_empty():
		t += "\n### Errores recientes\n\n```\n"
		for e in errs:
			t += "[%s] %s\n    en %s\n" % [e["time"], e["text"], e["where"]]
			if String(e["trace"]) != "":
				t += "    " + String(e["trace"]).replace("\n", "\n    ") + "\n"
		t += "```\n"
	var ferrs := recent_feature_errors(10)
	if not ferrs.is_empty():
		t += "\n### Fallos de funciones (vectorizar, IA…)\n\n```\n"
		for e in ferrs:
			t += "[%s] %s · paso «%s»\n    %s\n" % [e.get("time", ""), e.get("feature", ""), e.get("step", ""), e.get("error", "")]
			var ctx: Dictionary = e.get("ctx", {})
			if not ctx.is_empty():
				var kv: Array = []
				for k in ctx:
					kv.append("%s=%s" % [k, ctx[k]])
				t += "    ajustes: " + ", ".join(kv) + "\n"
		t += "```\n"
	var tail := _log_tail()
	if tail != "":
		t += "\n<details><summary>Registro (últimas líneas)</summary>\n\n```\n%s\n```\n</details>\n" % tail
	return t

## Procesador, núcleos y memoria (sin nada personal).
static func machine_info() -> String:
	var mi := OS.get_memory_info()
	var gb := func(b) -> String: return "%.1f GB" % (float(b) / 1073741824.0) if int(b) > 0 else "?"
	return "%s · %d núcleos · RAM %s (libre %s) · %s" % [OS.get_processor_name(), OS.get_processor_count(),
		gb.call(mi.get("physical", 0)), gb.call(mi.get("available", 0)), OS.get_locale()]

## Guarda el informe en user://bug_reports/<fecha>.md; devuelve la ruta.
static func save_local(report: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "-").replace("T", "_")
	var p := DIR.path_join("informe_%s.md" % stamp)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(report)
		f.close()
	return p

## mailto: con el informe (asunto = título). El cuerpo se recorta para que
## lo abran todos los programas de correo; la marca <!-- vectopen-report -->
## va al principio y nunca se recorta (el script de Gmail la exige).
static func mail_url(kind: String, title: String, report: String) -> String:
	var body := report
	if body.length() > MAX_MAIL_BODY:
		body = body.substr(0, MAX_MAIL_BODY) + "\n\n(informe recortado: si puedes, adjunta el archivo de user://bug_reports/)"
	var t := title.strip_edges() if title.strip_edges() != "" else "[%s] Vectopen %s" % [KINDS.get(kind, "Informe"), app_version()]
	# mailto usa %20 para los espacios (uri_encode ya lo hace)
	return "mailto:%s?subject=%s&body=%s" % [REPORT_EMAIL, t.uri_encode(), body.uri_encode()]

## URL del issue pre-rellenado (el cuerpo se recorta si es muy largo; el
## informe entero queda en el archivo local).
static func issue_url(kind: String, title: String, report: String) -> String:
	var body := report
	if body.length() > MAX_URL_BODY:
		body = body.substr(0, MAX_URL_BODY) + "\n\n_(informe recortado: el completo está en user://bug_reports/)_"
	var labels: String = {"bug": "bug", "suggestion": "enhancement", "question": "question"}.get(kind, "")
	var t := title.strip_edges() if title.strip_edges() != "" else "[%s] %s" % [KINDS.get(kind, "Informe"), app_version()]
	var url := "https://github.com/%s/issues/new?title=%s&body=%s" % [REPO, t.uri_encode(), body.uri_encode()]
	if labels != "":
		url += "&labels=" + String(labels).uri_encode()
	return url
