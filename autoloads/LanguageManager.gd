extends Node

signal language_changed(locale: String)

const CONFIG_PATH := "user://vectopen_language.cfg"
const SETTINGS_KEY := "application/vectopen/locale"
const TRANSLATIONS_PATH := "res://translations/vectopen.csv"

var current_locale: String = "en"
## Tabla de cada idioma tal como se cargó (para pasar de un idioma a otro).
var _tables: Dictionary = {}
var available_locales: Dictionary = {
	"en": "English",
	"es": "Español",
	"fr": "Français",
	"de": "Deutsch",
	"pt": "Português",
	"ru": "Русский",
	"zh": "中文",
	"ja": "日本語",
	"ar": "العربية",
	"hi": "हिन्दी",
}

func _ready() -> void:
	_load_translation_file()
	set_locale(_initial_locale(), false)

## Idioma al arrancar: el que eligió el usuario (user://) → el idioma del
## sistema si Vectopen lo tiene → inglés.
func _initial_locale() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		var saved := String(cfg.get_value("ui", "locale", ""))
		if saved in available_locales:
			return saved
	var sys := OS.get_locale_language()
	if sys in available_locales:
		return sys
	return "en"

func _load_translation_file() -> void:
	# Bug real encontrado en vivo ("Copyiar" al pasar de es→en en el menú
	# contextual, test_modern_context_menu_reacts_to_language_change): esto
	# registraba en TranslationServer TANTO los .translation precompilados
	# (importados automáticamente por Godot desde vectopen.csv — build
	# artifact, con textos viejos como "Copiar (Ctrl+C)" horneados de una
	# versión anterior de los menús, donde el atajo vivía DENTRO del string
	# traducido) COMO una segunda tabla fresca parseada a mano del mismo CSV
	# (_load_csv_translations, más abajo) — dos Translation por locale con
	# claves/valores desalineados entre sí, y el orden de qué versión "gana"
	# en TranslationServer.translate() no es determinista. El CSV vía
	# _load_csv_translations ya es la única fuente que se edita a mano; los
	# .translation precompilados quedan sin usar aquí.
	_load_csv_translations()

func _load_csv_translations() -> void:
	if not FileAccess.file_exists(TRANSLATIONS_PATH):
		# VAL-02: en la app EXPORTADA el CSV no va en el paquete (Godot solo
		# empaqueta las .translation compiladas a partir de él al exportar).
		# Sin esto la app instalada salía sin traducir (inglés y español
		# mezclados).
		_load_compiled_translations()
		return
	var file := FileAccess.open(TRANSLATIONS_PATH, FileAccess.READ)
	if not file:
		return
	var header := file.get_csv_line()
	if header.size() < 2:
		return
	var translations_by_col: Dictionary = {}
	for col in range(1, header.size()):
		var loc: String = header[col].strip_edges()
		if available_locales.has(loc):
			var tr_obj := Translation.new()
			tr_obj.locale = loc
			translations_by_col[col] = tr_obj
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() < 2:
			continue
		var key := row[0].strip_edges()
		if key.is_empty():
			continue
		for col in translations_by_col:
			if col < row.size():
				var text := row[col].strip_edges()
				if not text.is_empty():
					translations_by_col[col].add_message(key, text)
	for col in translations_by_col:
		TranslationServer.add_translation(translations_by_col[col])
		_tables[String(translations_by_col[col].locale)] = translations_by_col[col]

func _load_compiled_translations() -> void:
	for loc in available_locales:
		var path := TRANSLATIONS_PATH.get_basename() + ".%s.translation" % loc
		if ResourceLoader.exists(path):
			var t = load(path)
			if t is Translation:
				TranslationServer.add_translation(t)
				_tables[loc] = t

func set_locale(locale: String, remember: bool = true) -> void:
	if not locale in available_locales:
		return
	var before := current_locale
	current_locale = locale
	TranslationServer.set_locale(locale)
	if is_node_ready() and before != locale and is_inside_tree():
		var map := swap_table(before, locale)
		_retranslate_tree(get_tree().root, map, templates(map))
	# Se recuerda en la carpeta del usuario. Antes se guardaba en project.godot:
	# en la app instalada no se puede escribir («Couldn't save project.godot»)
	# y el idioma elegido se perdía al reiniciar.
	if remember:
		var cfg := ConfigFile.new()
		cfg.load(CONFIG_PATH)
		cfg.set_value("ui", "locale", locale)
		cfg.save(CONFIG_PATH)
	language_changed.emit(locale)
	if get_tree():
		get_tree().root.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)

func get_locale_name(locale: String) -> String:
	return available_locales.get(locale, locale)

func get_locale_list() -> Array:
	return available_locales.keys()

# ── Cambio de idioma con la aplicación abierta ───────────────────────────────
# Los paneles se construyen una vez con tr("…") y se reutilizan: sin esto, al
# cambiar de idioma unas 400 etiquetas seguían en el anterior hasta reiniciar.
# Se hace ANTES de avisar con «language_changed»: quien ya sabe rehacerse
# (Capas, inspector…) escribe después su propio texto.

## {texto en «from»: texto en «to»}. Las dos tablas tienen las mismas claves en
## el mismo orden, también las compiladas (que no guardan las claves).
func swap_table(from: String, to: String) -> Dictionary:
	var out := {}
	if not (_tables.has(from) and _tables.has(to)):
		return out
	var a: PackedStringArray = (_tables[from] as Translation).get_translated_message_list()
	var b: PackedStringArray = (_tables[to] as Translation).get_translated_message_list()
	if a.size() != b.size():
		push_warning("LanguageManager: las tablas de %s y %s no coinciden" % [from, to])
		return out
	for i in a.size():
		if a[i].length() > 1 and not out.has(a[i]):
			out[a[i]] = b[i]
	# Las cabeceras en mayúsculas se muestran como «Estilos rápidos».
	for i in a.size():
		if a[i].length() > 1 and a[i] == a[i].to_upper():
			var low := _sentence(a[i])
			if not out.has(low):
				out[low] = _sentence(b[i])
	return out

static func _sentence(t: String) -> String:
	return t if t.is_empty() or t != t.to_upper() else t.substr(0, 1) + t.substr(1).to_lower()

## Frases con huecos («Vista: %s», «%d objetos», «%s (tecla %s)»):
## [trozos fijos de antes, tipo de cada hueco, trozos fijos nuevos].
static func templates(map: Dictionary) -> Array:
	var out: Array = []
	var hole := RegEx.create_from_string("%[sd]")
	for k: String in map:
		if not k.contains("%"):
			continue
		var old := _pieces(k, hole)
		var new := _pieces(map[k], hole)
		var kinds: String = old[1]
		if kinds != "" and kinds == new[1] and "".join(old[0]).to_lower() != "".join(old[0]).to_upper():
			out.append([old[0], kinds, new[0]])
	# Primero las más concretas: «Vista: %s (tecla %s)» antes que «Vista: %s».
	out.sort_custom(func(a: Array, b: Array) -> bool: return "".join(a[0]).length() > "".join(b[0]).length())
	return out

## «Valor: %d%%» → [["Valor: ", "%"], "d"]. Vacío si lleva otro formato.
static func _pieces(t: String, hole: RegEx) -> Array:
	var bare := t.replace("%%", "\u0001")
	var kinds := ""
	var parts := PackedStringArray()
	var from := 0
	for m in hole.search_all(bare):
		parts.append(bare.substr(from, m.get_start() - from))
		kinds += m.get_string().substr(1)
		from = m.get_end()
	parts.append(bare.substr(from))
	for i in parts.size():
		if parts[i].contains("%"):
			return [parts, ""]
		parts[i] = parts[i].replace("\u0001", "%")
	return [parts, kinds]

static func _fill_template(t: String, p: Array, map: Dictionary) -> String:
	var old: PackedStringArray = p[0]
	var last := old.size() - 1
	if not t.begins_with(old[0]) or not t.ends_with(old[last]):
		return ""
	var out: String = p[2][0]
	var pos := old[0].length()
	for i in last:
		var end := t.length() - old[last].length() if i == last - 1 else t.find(old[i + 1], pos)
		if end <= pos:
			return ""
		var mid := t.substr(pos, end - pos)
		if String(p[1])[i] == "d" and not mid.is_valid_int():
			return ""
		out += (mid if String(p[1])[i] == "d" else swap_text(mid, map)) + String(p[2][i + 1])
		pos = end + old[i + 1].length()
	return out

## Texto en el idioma nuevo; si es compuesto («Vista: Arriba», «Alto\nMismo alto»)
## se cambia por partes. Lo que no se reconoce se deja igual.
static func swap_text(t: String, map: Dictionary, tpl: Array = []) -> String:
	if t.length() < 2:
		return t
	if map.has(t):
		return map[t]
	var bare := t.strip_edges()
	if bare != t and map.has(bare):
		return t.replace(bare, map[bare])
	for p: Array in tpl:
		var done := _fill_template(t, p, map)
		if done != "":
			return done
	# Icono delante: «⊟ Soltar», «▾  Reglas».
	var sp := t.find(" ")
	if sp == 1 and t[0].to_lower() == t[0].to_upper() and not t[0].is_valid_int():
		return t.substr(0, 2) + swap_text(t.substr(2), map, tpl)
	# Dos frases traducidas y pegadas: «Los ajustes valen para todas. En Linux…».
	var cut := t.find(" ", 8)
	while cut > 0:
		if map.has(t.substr(0, cut)) and t[cut - 1] in ".:!?…。؟।":
			return String(map[t.substr(0, cut)]) + " " + swap_text(t.substr(cut + 1), map, tpl)
		cut = t.find(" ", cut + 1)
	for sep: String in ["\n", " — ", " · ", ": ", "  "]:
		if t.contains(sep):
			var parts := t.split(sep)
			var changed := false
			for i in parts.size():
				var p := swap_text(parts[i], map, tpl)
				if p != parts[i]:
					parts[i] = p
					changed = true
			if changed:
				return sep.join(parts)
	return t

func _retranslate_tree(node: Node, map: Dictionary, tpl: Array = []) -> void:
	if map.is_empty():
		return
	for c in node.get_children(true):
		_retranslate_tree(c, map, tpl)
	if node is PopupMenu:
		for i in (node as PopupMenu).item_count:
			_swap_item(node, i, map, tpl)
		return
	if not node is Control:
		return
	var ctl := node as Control
	if ctl.tooltip_text != "":
		var tip := swap_text(ctl.tooltip_text, map, tpl)
		if tip != ctl.tooltip_text:
			ctl.tooltip_text = tip
	# Lo que escribe la persona (LineEdit, TextEdit) no se toca.
	if ctl is LineEdit:
		(ctl as LineEdit).placeholder_text = swap_text((ctl as LineEdit).placeholder_text, map, tpl)
	elif ctl is OptionButton:
		pass   # su texto es el de la opción elegida: lo cambia su PopupMenu
	elif ctl is Label or ctl is Button:
		var now := String(ctl.get("text"))
		var txt := swap_text(now, map, tpl)
		if txt != now:
			ctl.set("text", txt)

func _swap_item(menu: PopupMenu, i: int, map: Dictionary, tpl: Array) -> void:
	var txt := swap_text(menu.get_item_text(i), map, tpl)
	if txt != menu.get_item_text(i):
		var opt := menu.get_parent() as OptionButton
		if opt:
			opt.set_item_text(i, txt)
		else:
			menu.set_item_text(i, txt)
	var tip := menu.get_item_tooltip(i)
	if tip != "":
		menu.set_item_tooltip(i, swap_text(tip, map, tpl))
