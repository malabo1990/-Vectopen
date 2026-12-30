extends GdUnitTestSuite
# Cambio de idioma con la app abierta: emparejar textos de un idioma con otro.

const LM := preload("res://autoloads/LanguageManager.gd")

func _rows() -> Array:
	var out: Array = []
	var f := FileAccess.open("res://translations/vectopen.csv", FileAccess.READ)
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() > 10:
			out.append(r)
	return out

func test_las_tablas_compiladas_salen_en_el_mismo_orden() -> void:
	# La app instalada solo lleva las .translation compiladas, sin claves.
	var rows := _rows()
	var head: PackedStringArray = rows[0]
	var pairs := {}
	for r: PackedStringArray in rows.slice(1):
		pairs[r[head.find("de")].strip_edges() + "→" + r[head.find("hi")].strip_edges()] = true
	var a: PackedStringArray = (load("res://translations/vectopen.de.translation") as Translation).get_translated_message_list()
	var b: PackedStringArray = (load("res://translations/vectopen.hi.translation") as Translation).get_translated_message_list()
	assert_int(a.size()).is_greater(3000)
	assert_int(a.size()).is_equal(b.size())
	var bad := 0
	for i in a.size():
		if not pairs.has(a[i].strip_edges() + "→" + b[i].strip_edges()):
			bad += 1
	assert_int(bad).is_equal(0)

func test_la_app_instalada_cambia_igual() -> void:
	var lm := LM.new()
	lm._load_compiled_translations()
	var map: Dictionary = lm.swap_table("de", "fr")
	assert_str(LM.swap_text("Ansicht: Oben", map, LM.templates(map))).is_equal("Vue : Haut")
	assert_str(LM.swap_text("Schnellstile", map)).is_equal("Styles rapides")
	assert_dict(lm.swap_table("de", "xx")).is_empty()
	lm.free()

func test_cambia_textos_simples_compuestos_y_cabeceras() -> void:
	var map := {"Ansicht": "Vue", "Oben": "Haut", "Höhe": "Hauteur", "Gleiche Höhe": "Même hauteur"}
	assert_str(LM.swap_text("Oben", map)).is_equal("Haut")
	assert_str(LM.swap_text("Ansicht: Oben", map)).is_equal("Vue: Haut")
	assert_str(LM.swap_text("Höhe\nGleiche Höhe", map)).is_equal("Hauteur\nMême hauteur")
	assert_str(LM.swap_text("▾  Höhe", map)).is_equal("▾  Hauteur")

func test_frases_con_hueco() -> void:
	var map := {"%d Objekte": "%d objets", "Wert: %d%%": "Valeur : %d%%", "Ansicht: %s": "Vue : %s", "Oben": "Haut", "%s · %s": "%s · %s"}
	var tpl := LM.templates(map)
	assert_str(LM.swap_text("12 Objekte", map, tpl)).is_equal("12 objets")
	assert_str(LM.swap_text("Wert: 40%", map, tpl)).is_equal("Valeur : 40%")
	assert_str(LM.swap_text("Ansicht: Oben", map, tpl)).is_equal("Vue : Haut")
	assert_str(LM.swap_text("Mis Objekte", map, tpl)).is_equal("Mis Objekte")
	assert_str(LM.swap_text("⊟ Oben", map, tpl)).is_equal("⊟ Haut")
	map["%s (Taste %s)"] = "%s (touche %s)"
	map["Ansicht: %s (Taste %s)"] = "Vue : %s (touche %s)"
	map["Gilt für alle Marken."] = "Valable pour toutes les marques."
	map["Unter Linux: nichts nötig."] = "Sous Linux : rien à installer."
	assert_str(LM.swap_text("Gilt für alle Marken. Unter Linux: nichts nötig.", map, tpl)).is_equal("Valable pour toutes les marques. Sous Linux : rien à installer.")
	assert_str(LM.swap_text("Gilt für alle Marken. Mein Text", map, tpl)).is_equal("Valable pour toutes les marques. Mein Text")
	map["%d von %d"] = "%d sur %d"
	tpl = LM.templates(map)
	assert_str(LM.swap_text("Oben (Taste 7)", map, tpl)).is_equal("Haut (touche 7)")
	assert_str(LM.swap_text("Ansicht: Oben (Taste 7)", map, tpl)).is_equal("Vue : Haut (touche 7)")
	assert_str(LM.swap_text("3 von 12", map, tpl)).is_equal("3 sur 12")
	assert_str(LM.swap_text("100% von mir", map, tpl)).is_equal("100% von mir")

func test_no_toca_lo_que_no_conoce() -> void:
	assert_str(LM.swap_text("Mi dibujo 3", {"Oben": "Haut"})).is_equal("Mi dibujo 3")
	assert_str(LM.swap_text("", {})).is_equal("")

func test_no_cambia_lo_que_escribe_la_persona() -> void:
	var lm := LM.new()
	var box: VBoxContainer = auto_free(VBoxContainer.new())
	var le := LineEdit.new()
	le.text = "Oben"
	le.placeholder_text = "Oben"
	var lb := Label.new()
	lb.text = "Oben"
	box.add_child(le)
	box.add_child(lb)
	lm._retranslate_tree(box, {"Oben": "Haut"})
	assert_str(le.text).is_equal("Oben")
	assert_str(le.placeholder_text).is_equal("Haut")
	assert_str(lb.text).is_equal("Haut")
	lm.free()
