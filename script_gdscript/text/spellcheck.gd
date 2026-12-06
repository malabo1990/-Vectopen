# =============================================================================
# RUTA: res://script_gdscript/text/spellcheck.gd
# CORRECTOR ORTOGRÁFICO POR IDIOMA (0.2.6). Lee diccionarios HUNSPELL (.dic +
# .aff, los de LibreOffice / Firefox / el sistema) sin librerías: raíces con
# sus marcas y las reglas de prefijos y sufijos (con producto cruzado), y
# las sustituciones REP para sugerir.
# Dónde busca: user://dictionaries (se pueden añadir) y las carpetas del
# sistema (/usr/share/hunspell, myspell…). Palabras propias del usuario:
# user://dictionaries/user_words.txt.
# =============================================================================
extends RefCounted

const SYSTEM_DIRS := ["user://dictionaries", "/usr/share/hunspell", "/usr/share/myspell", "/usr/share/myspell/dicts",
	"/usr/local/share/hunspell", "/opt/homebrew/share/hunspell", "/Library/Spelling"]
## idioma corto → preferido
const PREFERRED := {"es": "es_ES", "en": "en_US", "fr": "fr_FR", "de": "de_DE", "pt": "pt_PT", "it": "it_IT", "ru": "ru_RU"}
const USER_WORDS := "user://dictionaries/user_words.txt"

static var _cache := {}          # idioma → instancia (o null si no hay)

var lang := ""
var words := {}                  # raíz → marcas (String)
var sfx := {}                    # final añadido → [regla]
var pfx := {}                    # inicio añadido → [regla]
var rep: Array = []              # [[de, a]]
var try_chars := ""
var user := {}
var _check_cache := {}

## El corrector de un idioma ("es", "es_MX", "en"…) o null si no hay diccionario.
static func for_language(code: String) -> Object:
	if code == "":
		code = TranslationServer.get_locale()
	var key := code
	if _cache.has(key):
		return _cache[key]
	var path := find_dictionary(code)
	var sc = null
	if path != "":
		sc = load("res://script_gdscript/text/spellcheck.gd").new()
		if not sc._load(path):
			sc = null
		else:
			sc.lang = code
	_cache[key] = sc
	return sc

## Ruta (sin extensión) del diccionario para `code`, o "".
static func find_dictionary(code: String) -> String:
	var short := code.split("_")[0].split("-")[0].to_lower()
	var wanted: Array = []
	if code.contains("_") or code.contains("-"):
		wanted.append(code.replace("-", "_"))
	wanted.append(String(PREFERRED.get(short, short)))
	for d: String in SYSTEM_DIRS:
		var base: String = ProjectSettings.globalize_path(d) if String(d).begins_with("user://") else String(d)
		for w: String in wanted:
			if FileAccess.file_exists(base.path_join(w + ".dic")) and FileAccess.file_exists(base.path_join(w + ".aff")):
				return base.path_join(w)
		var da := DirAccess.open(base)
		if da:
			for f in da.get_files():
				if f.ends_with(".dic") and f.to_lower().begins_with(short + "_") and FileAccess.file_exists(base.path_join(f.get_basename() + ".aff")):
					return base.path_join(f.get_basename())
	return ""

## Idiomas con diccionario instalado (códigos cortos).
static func available_languages() -> Array:
	var out := {}
	for d: String in SYSTEM_DIRS:
		var base: String = ProjectSettings.globalize_path(d) if String(d).begins_with("user://") else String(d)
		var da := DirAccess.open(base)
		if da:
			for f in da.get_files():
				if f.ends_with(".dic"):
					out[f.get_basename().split("_")[0].to_lower()] = true
	return out.keys()

func _load(base: String) -> bool:
	var aff := FileAccess.open(base + ".aff", FileAccess.READ)
	var dic := FileAccess.open(base + ".dic", FileAccess.READ)
	if aff == null or dic == null:
		return false
	var cur_kind := ""
	var cur_flag := ""
	var cur_cross := false
	var remain := 0
	while not aff.eof_reached():
		var line := aff.get_line().strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		var parts := line.split(" ", false)
		if parts.is_empty():
			continue
		var tag := parts[0]
		if (tag == "SFX" or tag == "PFX") and parts.size() >= 4:
			if remain <= 0 or parts[1] != cur_flag or tag != cur_kind:
				# cabecera: «SFX A Y 12»
				cur_kind = tag
				cur_flag = parts[1]
				cur_cross = parts[2] == "Y"
				remain = int(parts[3])
				continue
			remain -= 1
			var strip := "" if parts[2] == "0" else parts[2]
			var add := parts[3].split("/")[0]
			if add == "0":
				add = ""
			var cond := parts[4] if parts.size() > 4 else "."
			var rx: RegEx = null
			if cond != ".":
				rx = RegEx.new()
				rx.compile(("^(" + cond + ")") if tag == "PFX" else ("(" + cond + ")$"))
			var rule := {"flag": cur_flag, "strip": strip, "add": add, "rx": rx, "cross": cur_cross}
			var table: Dictionary = sfx if tag == "SFX" else pfx
			if not table.has(add):
				table[add] = []
			(table[add] as Array).append(rule)
		elif tag == "REP" and parts.size() >= 3:
			rep.append([parts[1].replace("_", " "), parts[2].replace("_", " ")])
		elif tag == "TRY" and parts.size() >= 2:
			try_chars = parts[1]
	dic.get_line()   # cuántas palabras
	while not dic.eof_reached():
		var l := dic.get_line()
		if l == "":
			continue
		var tab := l.find("\t")
		if tab >= 0:
			l = l.substr(0, tab)
		var sp := l.find(" ")
		if sp >= 0:
			l = l.substr(0, sp)
		var slash := l.find("/")
		var w := l if slash < 0 else l.substr(0, slash)
		var fl := "" if slash < 0 else l.substr(slash + 1)
		if words.has(w):
			words[w] = String(words[w]) + fl
		else:
			words[w] = fl
	if try_chars == "":
		try_chars = "esianrtolcdugmphbyfvkwz"
	_load_user()
	return not words.is_empty()

func _load_user() -> void:
	user.clear()
	var f := FileAccess.open(USER_WORDS, FileAccess.READ)
	if f:
		while not f.eof_reached():
			var w := f.get_line().strip_edges()
			if w != "":
				user[w] = true

## Añade una palabra al diccionario del usuario (vale para todos los idiomas).
static func add_user_word(word: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://dictionaries"))
	var f := FileAccess.open(USER_WORDS, FileAccess.READ_WRITE if FileAccess.file_exists(USER_WORDS) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(word)
		f.close()
	for k in _cache:
		if _cache[k]:
			_cache[k].user[word] = true
			_cache[k]._check_cache.clear()

func _has_with_flag(stem: String, flag: String) -> bool:
	return words.has(stem) and String(words[stem]).contains(flag)

func _sfx_ok(w: String, need_cross: bool = false, extra_flag: String = "") -> bool:
	var n := w.length()
	for k in range(0, mini(n, 10) + 1):
		var add := w.substr(n - k) if k > 0 else ""
		var rules = sfx.get(add)
		if rules == null:
			continue
		var base := w.substr(0, n - k)
		for r in rules:
			if need_cross and not bool(r["cross"]):
				continue
			var stem: String = base + String(r["strip"])
			if stem == "":
				continue
			if r["rx"] != null and (r["rx"] as RegEx).search(stem) == null:
				continue
			if _has_with_flag(stem, String(r["flag"])) and (extra_flag == "" or String(words[stem]).contains(extra_flag)):
				return true
	return false

func _pfx_ok(w: String) -> bool:
	var n := w.length()
	for k in range(1, mini(n, 8) + 1):
		var rules = pfx.get(w.substr(0, k))
		if rules == null:
			continue
		var rest := w.substr(k)
		for r in rules:
			var stem: String = String(r["strip"]) + rest
			if r["rx"] != null and (r["rx"] as RegEx).search(stem) == null:
				continue
			if _has_with_flag(stem, String(r["flag"])):
				return true
			# prefijo + sufijo (producto cruzado)
			if bool(r["cross"]) and _sfx_ok(stem, true, String(r["flag"])):
				return true
	return false

## ¿Está bien escrita? (números, siglas cortas y palabras propias: sí)
func check(word: String) -> bool:
	var w := word.strip_edges()
	if w.length() <= 1 or user.has(w):
		return true
	if _check_cache.has(w):
		return _check_cache[w]
	var ok := false
	var digits := RegEx.new()
	digits.compile("[0-9]")
	if digits.search(w) != null or (w == w.to_upper() and w.length() <= 5):
		ok = true
	else:
		for cand: String in [w, w.to_lower(), w.substr(0, 1).to_lower() + w.substr(1)]:
			if words.has(cand) or user.has(cand) or _sfx_ok(cand) or _pfx_ok(cand):
				ok = true
				break
	if _check_cache.size() > 20000:
		_check_cache.clear()
	_check_cache[w] = ok
	return ok

## Hasta `limit` sugerencias para una palabra mal escrita.
func suggest(word: String, limit: int = 5) -> Array:
	var w := word.to_lower()
	var cands := {}
	for r in rep:
		var i := w.find(String(r[0]))
		while i >= 0:
			cands[w.substr(0, i) + String(r[1]) + w.substr(i + String(r[0]).length())] = 0
			i = w.find(String(r[0]), i + 1)
	var chars := try_chars.to_lower()
	for i in w.length() + 1:
		if i < w.length():
			cands[w.substr(0, i) + w.substr(i + 1)] = 2                       # borrar
			if i + 1 < w.length():
				cands[w.substr(0, i) + w[i + 1] + w[i] + w.substr(i + 2)] = 1  # cambiar de orden
		for ch in chars:
			if i < w.length():
				cands[w.substr(0, i) + ch + w.substr(i + 1)] = 1          # sustituir
			cands[w.substr(0, i) + ch + w.substr(i)] = 2                  # insertar
	var out: Array = []
	for pass_score in [0, 1, 2]:
		for c in cands:
			if int(cands[c]) == pass_score and c != w and check(c) and not out.has(c):
				out.append(c)
				if out.size() >= limit:
					break
		if out.size() >= limit:
			break
	# misma mayúscula inicial que la palabra
	if word.length() > 0 and word[0] == word[0].to_upper() and word[0] != word[0].to_lower():
		for i in out.size():
			out[i] = String(out[i]).substr(0, 1).to_upper() + String(out[i]).substr(1)
	return out

## Palabras mal escritas de `text`: [[inicio, fin, palabra]].
func misspelled(text: String) -> Array:
	var out: Array = []
	var rx := RegEx.new()
	rx.compile("[\\p{L}\\p{M}'’]+")
	for m in rx.search_all(text):
		var wd := m.get_string().trim_prefix("'").trim_suffix("'").trim_suffix("’")
		if not check(wd):
			out.append([m.get_start(), m.get_start() + wd.length(), wd])
	return out
