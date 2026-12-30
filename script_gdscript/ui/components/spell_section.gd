# =============================================================================
# RUTA: res://script_gdscript/ui/components/spell_section.gd
# ORTOGRAFÍA (panel Texto): corrector por idioma con los diccionarios
# Hunspell del sistema (script_gdscript/text/spellcheck.gd).
#   · Idioma: «Automático» (el idioma del texto elegido en Tipografía o, si
#     no tiene, el de la interfaz) o uno con diccionario instalado.
#   · «Revisar»: lista las palabras mal escritas de los textos seleccionados.
#   · Cada palabra: sugerencias (se calculan al pedirlas: ~150 ms cada una)
#     que la sustituyen con un clic (con deshacer), «Añadir» al diccionario
#     del usuario e «Ignorar».
# =============================================================================
extends VBoxContainer

const Spell = preload("res://script_gdscript/text/spellcheck.gd")
const MAX_ROWS := 12

var _lang_opt: OptionButton
var _status: Label
var _list: VBoxContainer
var _ignored := {}

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	_lang_opt = OptionButton.new()
	_lang_opt.name = "SpellLanguage"
	_lang_opt.focus_mode = Control.FOCUS_NONE
	_lang_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lang_opt.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	_lang_opt.tooltip_text = tr("Idioma del corrector")
	_lang_opt.add_item(tr("Automático"))
	_lang_opt.set_item_metadata(0, "")
	var langs: Array = Spell.available_languages()
	langs.sort()
	for code in langs:
		_lang_opt.add_item(_lang_name(String(code)))
		_lang_opt.set_item_metadata(_lang_opt.item_count - 1, String(code))
	row.add_child(_lang_opt)
	var check := Button.new()
	check.name = "SpellCheck"
	check.text = tr("Revisar")
	check.focus_mode = Control.FOCUS_NONE
	check.custom_minimum_size = Vector2(0, 24)
	check.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	check.tooltip_text = tr("Buscar faltas de ortografía en los textos seleccionados")
	check.pressed.connect(review)
	row.add_child(check)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	_status.modulate.a = 0.75
	if langs.is_empty():
		_status.text = tr("No hay diccionarios instalados (Hunspell). Copia archivos .dic / .aff en user://dictionaries.")
	add_child(_status)
	# vacío no ocupa: dejaba un hueco bajo «Revisar»
	_status.visible = _status.text != ""
	_list = VBoxContainer.new()
	_list.name = "SpellList"
	_list.add_theme_constant_override("separation", 4)
	add_child(_list)

static func _lang_name(code: String) -> String:
	var n := TranslationServer.get_language_name(code)
	return "%s (%s)" % [n, code] if n != "" else code

func _say(text: String) -> void:
	_status.text = text
	_status.visible = text != ""

func _ic() -> Node:
	return get_node_or_null("/root/InspectorCore")

func _texts() -> Array:
	var ic := _ic()
	var out: Array = []
	if ic == null:
		return out
	for s in ic.selection():
		if is_instance_valid(s) and ic._is_text(s) and ic._read(s, "text") != null:
			out.append(s)
	return out

func _lang_for(shape: Node) -> String:
	var pick := String(_lang_opt.get_item_metadata(_lang_opt.selected))
	if pick != "":
		return pick
	var tl := String(shape.get_meta("text_language", ""))
	if tl != "":
		return tl
	return TranslationServer.get_locale()

## Revisa los textos seleccionados y rellena la lista.
func review() -> void:
	for c in _list.get_children():
		c.queue_free()
	var texts := _texts()
	if texts.is_empty():
		_say(tr("Selecciona un texto para revisarlo."))
		return
	var shown := 0
	var total := 0
	var no_dict := ""
	for s in texts:
		var code := _lang_for(s)
		var sp = Spell.for_language(code)
		if sp == null:
			no_dict = code
			continue
		var txt := String(_ic()._read(s, "text"))
		for bad in sp.misspelled(txt):
			var w := String(bad[2])
			if _ignored.has(w.to_lower()):
				continue
			total += 1
			if shown < MAX_ROWS:
				_add_row(s, sp, w)
				shown += 1
	if total == 0:
		_say(tr("Sin faltas de ortografía.") if no_dict == "" else tr("No hay diccionario para «%s».") % no_dict)
	else:
		_say((tr("%d palabras por revisar") % total) + ("" if total <= shown else " · " + tr("se muestran %d") % shown))

func _add_row(shape: Node, sp, word: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_list.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	box.add_child(row)
	var lbl := Label.new()
	lbl.text = word
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.clip_text = true
	lbl.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	lbl.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3))
	row.add_child(lbl)
	var sug_row := HFlowContainer.new()
	sug_row.add_theme_constant_override("h_separation", 4)
	sug_row.add_theme_constant_override("v_separation", 4)
	var b_sug := _small(tr("Sugerir"), tr("Ver sugerencias"))
	b_sug.name = "Suggest_" + word
	b_sug.pressed.connect(func() -> void:
		b_sug.disabled = true
		for c in sug_row.get_children():
			c.queue_free()
		var sugs: Array = sp.suggest(word, 4)
		if sugs.is_empty():
			var none := Label.new()
			none.text = tr("Sin sugerencias")
			none.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
			sug_row.add_child(none)
		for sg in sugs:
			var b := _small(String(sg), tr("Sustituir «%s» por «%s»") % [word, sg])
			b.name = "Fix_" + String(sg)
			b.pressed.connect(func() -> void:
				replace_word(shape, word, String(sg))
				review())
			sug_row.add_child(b))
	row.add_child(b_sug)
	var b_add := _small(tr("Añadir"), tr("Añadir «%s» al diccionario del usuario") % word)
	b_add.pressed.connect(func() -> void:
		Spell.add_user_word(word)
		review())
	row.add_child(b_add)
	var b_ign := _small(tr("Ignorar"), tr("Ignorar esta palabra en esta sesión"))
	b_ign.pressed.connect(func() -> void:
		_ignored[word.to_lower()] = true
		review())
	row.add_child(b_ign)
	box.add_child(sug_row)

func _small(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 22)
	b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
	return b

## Sustituye la primera aparición (palabra entera) de `word` en el texto de
## `shape` por `fix`, con deshacer.
func replace_word(shape: Node, word: String, fix: String) -> bool:
	var ic := _ic()
	if ic == null or not is_instance_valid(shape):
		return false
	var old := String(ic._read(shape, "text"))
	var re := RegEx.create_from_string("(?<![\\p{L}\\p{N}])" + _escape(word) + "(?![\\p{L}\\p{N}])")
	var m := re.search(old)
	if m == null:
		return false
	var new_text := old.substr(0, m.get_start()) + fix + old.substr(m.get_end())
	var set_text := func(t: String) -> void:
		if is_instance_valid(shape):
			ic._write(shape, "text", t)
			ic.post_write_live()
	var hm := get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action("Ortografía · corregir «%s»" % word)
		hm.add_do(set_text.bind(new_text))
		hm.add_undo(set_text.bind(old))
		hm.commit()
	set_text.call(new_text)
	return true

static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ch in ".^$*+?()[]{}|\\/-" else ch
	return out
