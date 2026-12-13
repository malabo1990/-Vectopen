# =============================================================================
# RUTA: res://autoloads/TabletManager.gd
# TABLETA GRÁFICA — ajustes propios de Vectopen, iguales para Wacom, Huion,
# XP-Pen (y Gaomon, UGEE, Veikk, XenceLabs…), SIN depender del programa del
# fabricante: Vectopen lee el lápiz que da el sistema (libinput en Linux,
# Wintab o Windows Ink en Windows, macOS) y lo corrige aquí, ANTES de que lo
# vea ninguna herramienta (señal window_input de la ventana principal):
#
#   · CURVA DE PRESIÓN global (calibración del lápiz): umbral (ignorar los
#     roces), «presión máxima en» (llegar al máximo sin apretar tanto) y
#     dureza (suave … firme). La curva de cada pincel va DESPUÉS, encima.
#   · BOTONES LATERALES del lápiz: cada uno hace lo que elijas (desplazar la
#     vista, menú, deshacer, rehacer, nada) o lo de siempre.
#   · PUNTA DE GOMA: borrar (como siempre) o ignorarla.
#   · Windows: modo del controlador (Wintab o Windows Ink).
#   · Linux: detecta qué tableta hay conectada (marca y modelo).
# Guardado en user://vectopen_tablet.cfg. (2026-12-13)
# =============================================================================
extends Node

signal settings_changed
## Cada muestra del lápiz: presión del sistema, presión corregida, inclinación, goma.
signal pen_sample(raw: float, mapped: float, tilt: Vector2, eraser: bool)
## Un botón del lápiz (no la punta) se ha pulsado: índice de botón de Godot.
signal pen_button(index: int, pressed: bool)
## Lista de tabletas actualizada (refresh_devices).
signal devices_changed

const CFG_PATH := "user://vectopen_tablet.cfg"

## Marcas conocidas (id USB del fabricante → nombre).
const VENDORS := {
	"056a": "Wacom", "256c": "Huion", "28bd": "XP-Pen", "5543": "UGEE",
	"2feb": "Veikk", "0b57": "Gaomon", "08f2": "Gaomon", "172f": "Waltop",
}
const BRANDS := ["auto", "wacom", "huion", "xppen", "other"]
const BRAND_NAMES := {"auto": "Detectar sola", "wacom": "Wacom", "huion": "Huion", "xppen": "XP-Pen", "other": "Otra marca"}

## Dureza: exponente de la curva (menos de 1 = suave: con poca fuerza ya
## sale grueso; más de 1 = firme: hay que apretar).
const FEELS := [
	["very_soft", "Muy suave", 0.45], ["soft", "Suave", 0.7], ["normal", "Normal", 1.0],
	["firm", "Firme", 1.5], ["very_firm", "Muy firme", 2.2],
]

## Acciones de los botones laterales.
const BUTTON_ACTIONS := [
	["default", "Lo de siempre"], ["pan", "Desplazar la vista (mano)"],
	["menu", "Menú contextual (clic derecho)"], ["undo", "Deshacer"],
	["redo", "Rehacer"], ["none", "Nada (desactivado)"],
]
## Botones laterales tal como llegan del sistema.
const SIDE_BUTTONS := [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]
const SINK_BUTTON := 24

var brand := "auto"
var threshold := 0.0          # presión por debajo de esto = 0 (roces)
var full_at := 1.0            # presión del sistema que ya cuenta como máxima
var gamma := 1.0              # dureza
var eraser_mode := "erase"    # erase | ignore
var button_actions := {MOUSE_BUTTON_RIGHT: "default", MOUSE_BUTTON_MIDDLE: "default"}
var win_driver := ""          # "" = el que traiga Windows por defecto

# Estado en vivo
var pen_seen := false         # ¿ha llegado alguna vez un lápiz en esta sesión?
var last_raw := 0.0
var last_mapped := 0.0
var last_tilt := Vector2.ZERO
var last_eraser := false
var _last_pen_ms := -100000
var _held_remap := {}         # botón original → botón al que se cambió

## Estadísticas de ESTA sesión para el informe de problemas (nada personal:
## solo cómo se comporta el lápiz).
var stats := {
	"samples": 0, "pressure_mid": 0, "pressure_full": 0, "pressure_max": 0.0,
	"tilt": 0, "eraser": 0, "hover_pressure_max": 0.0, "touch_zero": 0,
	"buttons": {}, "rate_max": 0, "raw_input": false,
}
var _rate_sec := -1
var _rate_n := 0

func _stat_sample(raw: float, m: InputEventMouseMotion) -> void:
	stats["samples"] += 1
	if raw > 0.0 and raw < 0.999:
		stats["pressure_mid"] += 1
	elif raw >= 0.999:
		stats["pressure_full"] += 1
	stats["pressure_max"] = maxf(stats["pressure_max"], raw)
	if m.tilt != Vector2.ZERO:
		stats["tilt"] += 1
	if m.pen_inverted:
		stats["eraser"] += 1
	var touching := (m.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if not touching and raw > 0.0:
		stats["hover_pressure_max"] = maxf(stats["hover_pressure_max"], raw)
	if touching and raw <= 0.0:
		stats["touch_zero"] += 1
	var sec := Time.get_ticks_msec() / 1000
	if sec != _rate_sec:
		_rate_sec = sec
		_rate_n = 0
	_rate_n += 1
	if _rate_n > int(stats["rate_max"]):
		stats["rate_max"] = _rate_n
		stats["raw_input"] = not Input.use_accumulated_input

## Diagnóstico con tableta real: VECTOPEN_TABLET_LOG=1 guarda cada evento
## del lápiz (tal como llega del sistema) en user://tablet_log.txt y abre
## Configuración ▸ Tableta gráfica al arrancar.
var _log: FileAccess

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	_apply_win_driver()
	var w := get_tree().root if get_tree() else null
	if w and not w.window_input.is_connected(_on_window_input):
		w.window_input.connect(_on_window_input)
	if OS.get_environment("VECTOPEN_TABLET_LOG") != "":
		_log = FileAccess.open("user://tablet_log.txt", FileAccess.WRITE)
		_log.store_line("# %s · drivers=%s actual=%s · dispositivos=%s" % [OS.get_name(), drivers(), current_driver(), detect_devices()])
		if OS.get_environment("VECTOPEN_TABLET_LOG") != "noopen":
			get_tree().create_timer(4.0).timeout.connect(_open_settings_page)

func _open_settings_page() -> void:
	var ge := get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_settings_dialog"):
		ge.emit_safe("request_settings_dialog")
	await get_tree().create_timer(0.8).timeout
	var cat := get_tree().root.find_child("Cat_tableta", true, false) as Button
	if cat:
		cat.pressed.emit()

func _log_event(ev: InputEvent) -> void:
	var t := Time.get_ticks_msec()
	if ev is InputEventMouseMotion:
		var m := ev as InputEventMouseMotion
		_log.store_line("%d MOV dev=%d p=%.3f tilt=%s inv=%s mask=%d pos=%s" % [t, m.device, m.pressure, m.tilt, m.pen_inverted, m.button_mask, m.position.round()])
	elif ev is InputEventMouseButton:
		var b := ev as InputEventMouseButton
		_log.store_line("%d BTN dev=%d idx=%d pressed=%s mask=%d pen_recent=%s" % [t, b.device, b.button_index, b.pressed, b.button_mask, _pen_recent()])
	elif ev is InputEventKey and ev.pressed:
		_log.store_line("%d KEY %s" % [t, (ev as InputEventKey).as_text()])
	_log.flush()

# ══════════════════════════════ CURVA ════════════════════════════════════════
## Presión corregida (0..1) a partir de la del sistema.
func map_pressure(p: float) -> float:
	if p <= 0.0:
		return 0.0
	var lo := clampf(threshold, 0.0, 0.9)
	var hi := clampf(full_at, lo + 0.05, 1.0)
	var x := clampf((p - lo) / (hi - lo), 0.0, 1.0)
	return pow(x, maxf(gamma, 0.05))

## ¿La curva es la neutra? (entonces no se toca nada)
func is_identity() -> bool:
	return threshold <= 0.0001 and full_at >= 0.9999 and absf(gamma - 1.0) < 0.001

func feel_id() -> String:
	for f in FEELS:
		if absf(float(f[2]) - gamma) < 0.01:
			return String(f[0])
	return "custom"

func set_feel(id: String) -> void:
	for f in FEELS:
		if String(f[0]) == id:
			gamma = float(f[2])
	save_settings()

# ══════════════════════════════ ENTRADA ══════════════════════════════════════
func _pen_recent() -> bool:
	return Time.get_ticks_msec() - _last_pen_ms < 600

func _on_window_input(ev: InputEvent) -> void:
	if _log:
		_log_event(ev)
	if ev is InputEventMouseMotion:
		var m := ev as InputEventMouseMotion
		var raw := m.pressure
		var is_pen := (raw > 0.0 and raw < 0.999) or m.tilt != Vector2.ZERO or m.pen_inverted
		if is_pen:
			_last_pen_ms = Time.get_ticks_msec()
			pen_seen = true
			_stat_sample(raw, m)
		if is_pen or (raw >= 0.999 and _pen_recent()):
			var mapped := raw
			if raw > 0.0 and not is_identity():
				mapped = map_pressure(raw)
				# Un lápiz nunca da exactamente 0 o 1 mientras toca: así las
				# herramientas siguen reconociéndolo como lápiz (no ratón).
				mapped = clampf(mapped, 0.001, 0.998)
				m.pressure = mapped
			if m.pen_inverted and eraser_mode == "ignore":
				m.pen_inverted = false
			last_raw = raw
			last_mapped = mapped
			last_tilt = m.tilt
			last_eraser = m.pen_inverted
			pen_sample.emit(raw, mapped, m.tilt, m.pen_inverted)
		if not _held_remap.is_empty():
			m.button_mask = _remap_mask(m.button_mask)
	elif ev is InputEventMouseButton:
		var b := ev as InputEventMouseButton
		var idx := b.button_index
		if not (idx in SIDE_BUTTONS):
			if not _held_remap.is_empty():
				b.button_mask = _remap_mask(b.button_mask)
			return
		if not b.pressed:
			# Soltar: deshacer el cambio que se hizo al pulsar (si lo hubo).
			if _held_remap.has(idx):
				pen_button.emit(idx, false)
				var to: int = _held_remap[idx]
				b.button_mask = _remap_mask(b.button_mask)
				_held_remap.erase(idx)
				b.button_index = to as MouseButton
			elif _pen_recent():
				pen_button.emit(idx, false)
			return
		if not _pen_recent():
			return   # botón de un ratón de verdad: no se toca
		pen_button.emit(idx, true)
		stats["buttons"][idx] = int(stats["buttons"].get(idx, 0)) + 1
		var act := String(button_actions.get(idx, "default"))
		match act:
			"pan":
				_held_remap[idx] = MOUSE_BUTTON_MIDDLE
			"menu":
				_held_remap[idx] = MOUSE_BUTTON_RIGHT
			"undo", "redo", "none":
				# El botón deja de ser un clic: pasa a un botón que nadie usa
				# (NONE no vale: Godot da error al calcular su máscara).
				_held_remap[idx] = SINK_BUTTON
				if b.pressed and act != "none":
					_run_history(act)
			_:
				return
		if _held_remap.has(idx):
			b.button_index = int(_held_remap[idx]) as MouseButton
			b.button_mask = _remap_mask(b.button_mask)

## Cambia en la máscara los botones que se están reasignando ahora mismo.
func _remap_mask(mask: int) -> int:
	for from in _held_remap:
		var bit_from := 1 << (int(from) - 1)
		if mask & bit_from:
			mask &= ~bit_from
			var to := int(_held_remap[from])
			if to > 0:
				mask |= 1 << (to - 1)
	return mask

func _run_history(act: String) -> void:
	var hm := get_node_or_null("/root/HistoryManager")
	if hm == null:
		return
	if act == "undo" and hm.has_method("undo"):
		hm.call_deferred("undo")
	elif act == "redo" and hm.has_method("redo"):
		hm.call_deferred("redo")

# ══════════════════════════════ DISPOSITIVO ══════════════════════════════════
## Tabletas conectadas (Linux): [{name, brand, vendor}]. Vacío en otros
## sistemas o si no se pueden leer.
func detect_devices() -> Array:
	if OS.get_name() == "Linux":
		devices = _detect_linux()
	return devices

## Lista de tabletas ya detectadas (en Windows/macOS se rellena en segundo
## plano con refresh_devices(); avisa con devices_changed).
var devices: Array = []
var _det_thread: Thread

## Vuelve a buscar tabletas. Linux: al momento. Windows (PowerShell) y macOS
## (ioreg) tardan ~1 s: en un hilo para no congelar la interfaz.
func refresh_devices() -> void:
	match OS.get_name():
		"Linux":
			devices = _detect_linux()
			devices_changed.emit()
		"Windows", "macOS":
			if _det_thread and _det_thread.is_alive():
				return
			if _det_thread:
				_det_thread.wait_to_finish()
			_det_thread = Thread.new()
			_det_thread.start(_detect_external)

func _detect_external() -> void:
	var out: Array = []
	var lines: Array = []
	var vids := "|".join(VENDORS.keys())
	if OS.get_name() == "Windows":
		var cmd := "Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match 'VID_(%s)' } | ForEach-Object { $_.InstanceId + '|' + $_.FriendlyName }" % vids.to_upper()
		OS.execute("powershell", ["-NoProfile", "-NonInteractive", "-Command", cmd], lines)
		var seen := {}
		for blob in lines:
			for ln in String(blob).split("\n"):
				var parts := ln.strip_edges().split("|")
				if parts.size() < 2:
					continue
				var m := parts[0].to_lower().find("vid_")
				var vid := parts[0].to_lower().substr(m + 4, 4) if m >= 0 else ""
				var key := vid + parts[0].to_lower().substr(m + 8, 9) if m >= 0 else parts[0]
				if seen.has(key):
					continue
				seen[key] = true
				var pi := parts[0].to_lower().find("pid_")
				var pid := parts[0].to_lower().substr(pi + 4, 4) if pi >= 0 else ""
				out.append({"name": parts[1].strip_edges(), "brand": String(VENDORS.get(vid, "")), "vendor": vid, "product": pid})
	else:
		OS.execute("ioreg", ["-p", "IOUSB", "-l", "-w", "0"], lines)
		var dev_name := ""
		var pid := ""
		for blob in lines:
			for ln in String(blob).split("\n"):
				var t := ln.strip_edges()
				if t.contains("+-o "):
					dev_name = t.get_slice("+-o ", 1).get_slice("@", 0).strip_edges()
					pid = ""
				elif t.begins_with("\"idProduct\" = "):
					pid = "%04x" % int(t.get_slice("= ", 1))
				elif t.begins_with("\"idVendor\" = "):
					var vid := "%04x" % int(t.get_slice("= ", 1))
					if VENDORS.has(vid):
						out.append({"name": dev_name, "brand": String(VENDORS[vid]), "vendor": vid, "product": pid})
	call_deferred("_detect_done", out)

func _detect_done(out: Array) -> void:
	devices = out
	devices_changed.emit()

func _exit_tree() -> void:
	if _det_thread:
		_det_thread.wait_to_finish()

func _detect_linux() -> Array:
	var out: Array = []
	var f := FileAccess.open("/proc/bus/input/devices", FileAccess.READ)
	if f == null:
		return out
	var vendor := ""
	var product := ""
	var dev_name := ""
	var seen := {}
	# /proc da tamaño 0: hay que leer línea a línea (get_as_text sale vacío)
	var lines := PackedStringArray()
	while not f.eof_reached():
		lines.append(f.get_line())
	for line in lines:
		if line.begins_with("I:"):
			var i := line.find("Vendor=")
			vendor = line.substr(i + 7, 4).to_lower() if i >= 0 else ""
			var j := line.find("Product=")
			product = line.substr(j + 8, 4).to_lower() if j >= 0 else ""
			dev_name = ""
		elif line.begins_with("N: Name="):
			dev_name = line.substr(8).strip_edges().trim_prefix("\"").trim_suffix("\"")
			var low := dev_name.to_lower()
			var is_tab := VENDORS.has(vendor) or low.contains("pen") or low.contains("stylus") or low.contains("tablet")
			if not is_tab or low.contains("keyboard") or low.contains("mouse") or low.contains("touchpad"):
				continue
			if not VENDORS.has(vendor) and not (low.contains("pen") or low.contains("stylus")):
				continue
			var base := dev_name.replace(" Pen", "").replace(" Pad", "").replace(" Stylus", "").replace(" Touch Strip", "").replace(" Keyboard", "").strip_edges()
			if seen.has(base):
				continue
			seen[base] = true
			out.append({"name": base, "brand": String(VENDORS.get(vendor, "")), "vendor": vendor, "product": product})
	return out

## Marca en uso: la elegida o, en «Detectar sola», la detectada.
func current_brand_name() -> String:
	if brand != "auto":
		return String(BRAND_NAMES.get(brand, brand))
	var d := detect_devices()
	if not d.is_empty() and String(d[0]["brand"]) != "":
		return String(d[0]["brand"])
	return ""

## Controladores de tableta del sistema (Windows: wintab, winink).
func drivers() -> Array:
	var out: Array = []
	for i in DisplayServer.tablet_get_driver_count():
		out.append(DisplayServer.tablet_get_driver_name(i))
	return out

func current_driver() -> String:
	return DisplayServer.tablet_get_current_driver()

func set_driver(d: String) -> void:
	win_driver = d
	_apply_win_driver()
	save_settings()

func _apply_win_driver() -> void:
	var want := win_driver
	# Automático (como GIMP y Blender): Wintab solo funciona si el programa
	# del fabricante instaló Wintab32.dll; si no está, Windows Ink (que sirve
	# para casi todas las tabletas sin programa de la marca).
	if want == "" and OS.get_name() == "Windows" and not wintab_available() and "winink" in drivers():
		want = "winink"
	if want != "" and want in drivers() and current_driver() != want:
		DisplayServer.tablet_set_current_driver(want)

## Windows: ¿hay Wintab? (lo instala el programa de Wacom/Huion/XP-Pen)
func wintab_available() -> bool:
	if OS.get_name() != "Windows":
		return false
	var root := OS.get_environment("SystemRoot")
	if root == "":
		root = "C:/Windows"
	return FileAccess.file_exists(root + "/System32/Wintab32.dll")

## Consejo, según el sistema, cuando la presión no llega o solo llega como
## 0/100 % (lápiz «binario»).
func pressure_help() -> String:
	match OS.get_name():
		"Windows":
			var t := tr("Cambia «Modo de tableta» (Wintab ↔ Windows Ink): se aplica al momento.")
			t += " " + tr("Con Windows Ink, activa «Windows Ink» en el programa de tu tableta (si lo tienes); con Wintab, desactívalo. Los dos deben usar el mismo.")
			if not wintab_available():
				t += " " + tr("Wintab no está instalado: usa Windows Ink.")
			return t
		"macOS":
			return tr("En macOS, Huion y XP-Pen necesitan su driver para dar presión; Wacom también. Instálalo y vuelve a abrir Vectopen.")
		"Linux":
			return tr("En Linux el sistema ya trae el driver (wacom, hid_uclogic). Comprueba que el lápiz da presión en los ajustes del escritorio; si usas OpenTabletDriver, revisa que esté en «Artist Mode».")
		"Android":
			return tr("En Android solo dan presión los lápices activos (no los capacitivos).")
	return ""

# ══════════════════════════════ INFORME ══════════════════════════════════════
## Programas de tableta en marcha (best effort; en Flatpak no se ven los del
## sistema). Ayuda a saber si hay un driver de la marca, OpenTabletDriver…
const DRIVER_PROCS := ["otd-daemon", "OpenTabletDriver", "HuionTablet", "HuionTabletCore",
	"PenTablet", "TabletDriverCore", "PentabletService", "WacomDesktopCenter",
	"Wacom_Tablet", "WTabletServicePro", "WTabletServiceCon", "Wacom_TabletUser",
	"xp-pen", "XPPen", "GaomonTablet", "UGEETablet", "VeikkTablet", "PenTabletDriver"]

func running_tablet_software() -> Array:
	var found: Array = []
	var names := PackedStringArray()
	match OS.get_name():
		"Windows":
			var out: Array = []
			OS.execute("tasklist", ["/fo", "csv", "/nh"], out)
			for blob in out:
				for ln in String(blob).split("\n"):
					names.append(ln.get_slice(",", 0).trim_prefix("\"").trim_suffix("\"").get_basename())
		"macOS", "Linux":
			var out: Array = []
			OS.execute("ps", ["-axo", "comm"], out)
			for blob in out:
				for ln in String(blob).split("\n"):
					names.append(ln.strip_edges().get_file())
	for n in names:
		for d in DRIVER_PROCS:
			if n.to_lower().begins_with(String(d).to_lower()) and not (n in found):
				found.append(n)
	return found

## Sección «Tableta gráfica» del informe de problemas (Markdown). Sin datos
## personales: hardware, sistema, ajustes y cómo se ha comportado el lápiz.
func report_info() -> String:
	var t := "### Tableta gráfica\n\n"
	t += "- Sistema: %s %s · pantalla: %s\n" % [OS.get_name(), OS.get_version(), DisplayServer.get_name()]
	var drv := drivers()
	t += "- API de tableta: %s (disponibles: %s)" % [current_driver(), ", ".join(drv) if not drv.is_empty() else "—"]
	if OS.get_name() == "Windows":
		t += " · Wintab32.dll: %s · elegido: %s" % ["sí" if wintab_available() else "no", win_driver if win_driver != "" else "automático"]
	t += "\n"
	if OS.get_name() == "Linux":
		devices = _detect_linux()
	if devices.is_empty():
		t += "- Tabletas detectadas: ninguna\n"
	else:
		t += "- Tabletas detectadas:\n"
		for d in devices:
			t += "  - %s · marca %s · USB %s:%s\n" % [d.get("name", "?"), d.get("brand", "") if String(d.get("brand", "")) != "" else "?", d.get("vendor", "?"), d.get("product", "?")]
	var sw := running_tablet_software()
	t += "- Programas de tableta abiertos: %s\n" % (", ".join(sw) if not sw.is_empty() else "ninguno visto")
	t += "- Marca elegida en Vectopen: %s\n" % BRAND_NAMES.get(brand, brand)
	t += "- Ajustes: dureza %.2f · ignorar roces %d %% · máximo con %d %% · goma %s · botón A %s · botón B %s\n" % [
		gamma, roundi(threshold * 100.0), roundi(full_at * 100.0), eraser_mode,
		button_actions.get(MOUSE_BUTTON_RIGHT, "default"), button_actions.get(MOUSE_BUTTON_MIDDLE, "default")]
	var st := stats
	if int(st["samples"]) == 0:
		t += "- Lápiz en esta sesión: **no ha llegado ningún evento de lápiz**\n"
	else:
		var bl: Array = []
		for b in st["buttons"]:
			bl.append("%d×%d" % [int(b), int(st["buttons"][b])])
		t += "- Lápiz en esta sesión: %d muestras · presión intermedia %d · al 100 %% %d · máx %.2f · inclinación %d · goma %d\n" % [
			st["samples"], st["pressure_mid"], st["pressure_full"], st["pressure_max"], st["tilt"], st["eraser"]]
		t += "- Presión en el aire (sin tocar) máx %.2f · tocando con presión 0: %d · botones laterales (índice×veces): %s\n" % [
			st["hover_pressure_max"], st["touch_zero"], ", ".join(bl) if not bl.is_empty() else "ninguno"]
		t += "- Frecuencia máx: %d eventos/s (%s)\n" % [st["rate_max"], "sin agrupar" if st["raw_input"] else "agrupados por fotograma"]
		if int(st["pressure_mid"]) == 0:
			t += "- ⚠ La presión solo llega como 0 o 100 % (lápiz «binario»)\n"
	return t

# ══════════════════════════════ GUARDAR ══════════════════════════════════════
func reset_defaults() -> void:
	threshold = 0.0
	full_at = 1.0
	gamma = 1.0
	eraser_mode = "erase"
	button_actions = {MOUSE_BUTTON_RIGHT: "default", MOUSE_BUTTON_MIDDLE: "default"}
	save_settings()

func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("tablet", "brand", brand)
	c.set_value("pressure", "threshold", threshold)
	c.set_value("pressure", "full_at", full_at)
	c.set_value("pressure", "gamma", gamma)
	c.set_value("pen", "eraser", eraser_mode)
	c.set_value("pen", "button_right", button_actions.get(MOUSE_BUTTON_RIGHT, "default"))
	c.set_value("pen", "button_middle", button_actions.get(MOUSE_BUTTON_MIDDLE, "default"))
	c.set_value("system", "win_driver", win_driver)
	c.save(CFG_PATH)
	settings_changed.emit()

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(CFG_PATH) != OK:
		return
	brand = String(c.get_value("tablet", "brand", brand))
	threshold = float(c.get_value("pressure", "threshold", threshold))
	full_at = float(c.get_value("pressure", "full_at", full_at))
	gamma = float(c.get_value("pressure", "gamma", gamma))
	eraser_mode = String(c.get_value("pen", "eraser", eraser_mode))
	button_actions[MOUSE_BUTTON_RIGHT] = String(c.get_value("pen", "button_right", "default"))
	button_actions[MOUSE_BUTTON_MIDDLE] = String(c.get_value("pen", "button_middle", "default"))
	win_driver = String(c.get_value("system", "win_driver", win_driver))
