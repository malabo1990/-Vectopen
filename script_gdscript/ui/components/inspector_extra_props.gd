# =============================================================================
# VECTOPEN — PROPIEDADES QUE FALTABAN EN EL INSPECTOR (Modern y Pro)
# RUTA: res://script_gdscript/ui/components/inspector_extra_props.gd
#
# UX-06: el modelo (InspectorCore.PROPS) tenía propiedades sin control en el
# inspector de Modern o de Pro: nombre, visibilidad, radios de esquina,
# parámetros de polígono / estrella / elipse / gota, columnas de texto y los
# detalles del trazo (puntas, extremos, guiones, perfil). Este componente los
# muestra a partir de una tabla, para que modelo y panel no diverjan; cada
# host elige cuáles le faltan. Todo pasa por InspectorCore (con deshacer; al
# arrastrar un valor se ve en vivo y queda UN paso de deshacer).
# =============================================================================
extends VBoxContainer

const StrokePopover = preload("res://script_gdscript/ui/pro/stroke_popover.gd")

## prop: [etiqueta, tipo, min, max, paso, sufijo, escala]
## tipo: num | check | text | option | stroke (botones del desplegable de trazo)
const SPECS := {
	"name": ["Nombre", "text"],
	"opacity": ["Opacidad", "num", 0, 100, 1, "%", 100.0],
	"visible": ["Visible", "check"],
	"corner_radius": ["Redondeo", "num", 0, 5000, 0.5, " px", 1.0],
	"corner_tl": ["Esquina ↖", "num", 0, 5000, 0.5, " px", 1.0],
	"corner_tr": ["Esquina ↗", "num", 0, 5000, 0.5, " px", 1.0],
	"corner_br": ["Esquina ↘", "num", 0, 5000, 0.5, " px", 1.0],
	"corner_bl": ["Esquina ↙", "num", 0, 5000, 0.5, " px", 1.0],
	"corner_style": ["Tipo de esquina", "option", [["round", "Redonda"], ["inverted", "Redondeado inverso"], ["chamfer", "Chaflán"], ["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Dientes de sierra"]]],
	"corner_style_tl": ["Tipo ↖", "option", [["round", "Redonda"], ["inverted", "Inversa"], ["chamfer", "Chaflán"], ["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Sierra"]]],
	"corner_style_tr": ["Tipo ↗", "option", [["round", "Redonda"], ["inverted", "Inversa"], ["chamfer", "Chaflán"], ["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Sierra"]]],
	"corner_style_br": ["Tipo ↘", "option", [["round", "Redonda"], ["inverted", "Inversa"], ["chamfer", "Chaflán"], ["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Sierra"]]],
	"corner_style_bl": ["Tipo ↙", "option", [["round", "Redonda"], ["inverted", "Inversa"], ["chamfer", "Chaflán"], ["notch", "Muesca"], ["zigzag", "Zigzag"], ["sawtooth", "Sierra"]]],
	"sides": ["Lados", "num", 3, 64, 1, "", 1.0],
	"is_regular": ["Regular", "check"],
	"poly_angle": ["Giro", "num", -360, 360, 0.5, "°", 1.0],
	"poly_aspect": ["Proporción", "num", 5, 500, 1, "%", 100.0],
	"points_count": ["Puntas", "num", 3, 64, 1, "", 1.0],
	"inner_radius_ratio": ["Radio interior", "num", 1, 95, 1, "%", 100.0],
	"inner_corner_radius": ["Redondeo valles", "num", -1, 500, 0.5, " px", 1.0],
	"star_angle": ["Giro", "num", -360, 360, 0.5, "°", 1.0],
	"shape_mode": ["Forma", "option", [["whole", "Elipse completa"], ["donut", "Anillo"], ["pie", "Tarta / sector"], ["arc", "Arco abierto"], ["chord", "Cuerda"]]],
	"start_angle_deg": ["Ángulo inicio", "num", -360, 360, 1, "°", 1.0],
	"end_angle_deg": ["Ángulo fin", "num", -360, 360, 1, "°", 1.0],
	"drop_curvature": ["Curvatura", "num", 0, 100, 1, "%", 100.0],
	"text_orientation": ["Orientación", "option", [["horizontal", "Horizontal"], ["vertical", "Vertical (japonés, chino, coreano)"]]],
	"text_direction": ["Dirección", "option", [["auto", "Automática"], ["ltr", "Izquierda → derecha"], ["rtl", "Derecha → izquierda"]]],
	"text_language": ["Idioma", "option", [["", "Automático"], ["es", "Español"], ["en", "English"], ["fr", "Français"], ["de", "Deutsch"], ["pt", "Português"], ["it", "Italiano"], ["ru", "Русский"], ["ar", "العربية"], ["he", "עברית"], ["fa", "فارسی"], ["hi", "हिन्दी"], ["bn", "বাংলা"], ["ja", "日本語"], ["zh", "中文"], ["ko", "한국어"], ["th", "ไทย"], ["tr", "Türkçe"], ["sw", "Kiswahili"]]],
	"ot_liga": ["Ligaduras", "check"],
	"ot_dlig": ["Ligaduras especiales", "check"],
	"ot_smcp": ["Versalitas", "check"],
	"ot_onum": ["Números de estilo antiguo", "check"],
	"ot_tnum": ["Números tabulares", "check"],
	"ot_frac": ["Fracciones", "check"],
	"ot_zero": ["Cero con barra", "check"],
	"ot_ss01": ["Conjunto estilístico 1", "check"],
	"ot_swsh": ["Floreos (swash)", "check"],
	# botones de icono (como la herramienta Texto), no menús desplegables
	"text_align": ["Alineación", "seg", [["left", "txt_align_left", "Alinear a la izquierda"], ["center", "txt_align_center", "Centrar"], ["right", "txt_align_right", "Alinear a la derecha"], ["fill", "txt_align_justify", "Justificar"]]],
	"text_valign": ["Vertical", "seg", [["top", "text_valign_top", "Alinear arriba"], ["middle", "text_valign_middle", "Centrar verticalmente"], ["bottom", "text_valign_bottom", "Alinear abajo"]]],
	"indent_left": ["Sangría izq.", "num", 0, 1000, 1, " px", 1.0],
	"indent_right": ["Sangría der.", "num", 0, 1000, 1, " px", 1.0],
	"indent_first": ["1.ª línea", "num", -1000, 1000, 1, " px", 1.0],
	"space_before": ["Espacio antes", "num", 0, 1000, 1, " px", 1.0],
	"space_after": ["Espacio después", "num", 0, 1000, 1, " px", 1.0],
	"drop_cap": ["Letra capital", "num", 0, 20, 1, " lín.", 1.0],
	"drop_cap_chars": ["Letras de la capital", "num", 1, 50, 1, "", 1.0],
	"drop_cap_gap": ["Separación de la capital", "num", 0, 500, 1, " px", 1.0],
	"tab_stops": ["Tabuladores", "tabs"],
	"list_type": ["Lista", "option", [["none", "Sin lista"], ["bullet", "• Viñetas"], ["dash", "– Guiones"], ["circle", "◦ Círculos"], ["square", "▪ Cuadrados"], ["check", "✓ Marcas"], ["decimal", "1. 2. 3."], ["decimal_paren", "1) 2) 3)"], ["lower_alpha", "a. b. c."], ["upper_alpha", "A. B. C."], ["lower_roman", "i. ii. iii."], ["upper_roman", "I. II. III."]]],
	"list_start": ["Primer número", "num", 0, 9999, 1, "", 1.0],
	"list_indent": ["Hueco de la marca", "num", 0, 1000, 1, " px", 1.0],
	"columns": ["Columnas", "num", 1, 12, 1, "", 1.0],
	"column_gap": ["Separación", "num", 0, 500, 1, " px", 1.0],
	"stroke_details": ["Trazo", "stroke"],
	"extrude_depth": ["Profundidad", "num", 0.5, 2000, 1, " px", 1.0],
	"extrude_bevel": ["Bisel", "num", 0, 500, 0.5, " px", 1.0],
	"extrude_material": ["Material", "option", [["glossy", "Brillante"], ["matte", "Mate"], ["plastic", "Plástico"], ["metal", "Metal"]]],
	"model_rotation_x": ["Giro X", "num", -360, 360, 1, "°", 1.0],
	"model_rotation_y": ["Giro Y", "num", -360, 360, 1, "°", 1.0],
	"model_rotation_z": ["Giro Z", "num", -360, 360, 1, "°", 1.0],
	"camera_distance": ["Distancia", "num", 0.2, 50, 0.1, "", 1.0],
	"camera_fov": ["Campo visión", "num", 10, 120, 1, "°", 1.0],
	"camera_ortho": ["Ortográfica", "check"],
	"light_preset": ["Luces", "presets"],
	"light_energy": ["Luz", "num", 0, 10, 0.1, "", 1.0],
	"light_rotation_x": ["Luz: altura", "num", -180, 180, 1, "°", 1.0],
	"light_rotation_y": ["Luz: giro", "num", -180, 180, 1, "°", 1.0],
	"light_color": ["Color de luz", "color"],
	"ambient_energy": ["Ambiente", "num", 0, 4, 0.1, "", 1.0],
	"model_shadows": ["Sombras", "check"],
	"path_text_align": ["En el trazado", "option", [["start", "Inicio"], ["center", "Centro"], ["end", "Final"]]],
	"path_text_offset": ["Desplazamiento", "num", -100, 100, 1, "%", 100.0],
	"path_text_flip": ["Espejo", "check"],
	"pattern_start_piece": ["Pieza inicial", "num", 0, 20, 1, "", 1.0],
	"pattern_corner_piece": ["Pieza de esquina", "num", 0, 20, 1, "", 1.0],
	"pattern_end_piece": ["Pieza final", "num", 0, 20, 1, "", 1.0],
	"path_text_valign": ["Posición", "option", [["baseline", "Encima del trazo"], ["top", "Debajo del trazo"], ["center", "Centrado en el trazo"]]],
	"path_text_shift": ["Distancia al trazo", "num", -1000, 1000, 1, " px", 1.0],
	"path_text_overflow": ["Si no cabe", "option", [["fit", "Ajustar el tamaño"], ["hide", "Ocultar lo que sobra"]]],
	"path_text_reverse": ["Invertir dirección", "check"],
	"path_text_content": ["Texto", "text"],
	"path_text_size": ["Tamaño de letra", "num", 4, 1000, 1, " px", 1.0],
	"path_text_spacing": ["Espaciado", "num", -50, 500, 1, "%", 100.0],
	"path_text_start": ["Empieza en", "num", 0, 100, 1, "%", 100.0],
	"path_text_end": ["Termina en", "num", 0, 100, 1, "%", 100.0],
	"brush_texture": ["Textura", "option", [["none", "Ninguna"], ["canvas", "Lienzo"], ["paper", "Papel"], ["stripes", "Rayas"], ["dots", "Puntos"], ["image", "Imagen…"]]],
	"brush_texture_mode": ["Textura sigue", "option", [["along", "El trazo"], ["paper", "El papel"]]],
	"brush_texture_scale": ["Escala textura", "num", 10, 1000, 5, "%", 100.0],
	"brush_texture_strength": ["Intensidad", "num", 0, 100, 1, "%", 100.0],
	"brush_color_jitter": ["Variación de color", "num", 0, 100, 1, "%", 100.0],
	"brush_nib_angle": ["Ángulo de plumilla", "num", -180, 180, 1, "°", 1.0],
	"brush_geo": ["Forma del trazo", "option", [["none", "Normal"], ["wave", "Ondulado"], ["zigzag", "Zigzag"], ["rough", "Rugoso"]]],
	"brush_geo_amount": ["Amplitud", "num", 0, 500, 5, "%", 100.0],
	"brush_geo_size": ["Tamaño de onda", "num", 20, 2000, 10, "%", 100.0],
	"layout_mode": ["Contenedor", "option", [["row", "Fila (horizontal)"], ["column", "Columna (vertical)"], ["grid", "Rejilla"], ["wrap", "Fila que salta de línea"]]],
	"layout_gap": ["Separación", "num", 0, 2000, 1, " px", 1.0],
	"layout_padding": ["Margen interior", "num", 0, 2000, 1, " px", 1.0],
	"layout_align": ["Alinear", "option", [["start", "Al inicio"], ["center", "Centrado"], ["end", "Al final"], ["space-between", "Repartir"]]],
	"layout_cross": ["Alinear (cruzado)", "option", [["start", "Arriba / izquierda"], ["center", "Centro"], ["end", "Abajo / derecha"]]],
	"layout_columns": ["Columnas", "num", 1, 64, 1, "", 1.0],
	"layout_wrap_width": ["Ancho de línea", "num", 10, 20000, 5, " px", 1.0],
	"layout_auto": ["Tamaño automático", "check"],
	"layout_item_margin": ["Margen exterior", "num", 0, 2000, 1, " px", 1.0],
	"layout_item_min": ["Tamaño mínimo", "num", 0, 20000, 1, " px", 1.0],
	"layout_item_max": ["Tamaño máximo", "num", 0, 20000, 1, " px", 1.0],
	"layout_item_fill": ["Rellenar", "check"],
	"lamp_type": ["Luz", "option", [["point", "Puntual"], ["spot", "Foco"], ["directional", "Direccional (sol)"], ["ambient", "Ambiente"], ["line", "Línea / área"], ["gobo", "Con textura (gobo)"]]],
	"lamp_cone": ["Apertura del foco", "num", 5, 170, 1, "°", 1.0],
	"lamp_shadow_color": ["Color de sombra", "color"],
	"lamp_shadow_soft": ["Difuminado de sombra", "num", 0, 100, 1, "%", 100.0],
	"lamp_shadow_length": ["Longitud de sombra", "num", 0, 5000, 5, " px", 1.0],
	"lamp_shadow_fade": ["Desvanecer sombra", "num", 0, 100, 1, "%", 100.0],
	"lamp_height": ["Altura de la luz", "num", 0, 100, 1, "%", 100.0],
	"casts_shadow": ["Proyecta sombra", "check"],
	"group_shadow_joint": ["Sombra conjunta", "check"],
	"lamp_color": ["Color de la luz", "color"],
	"lamp_energy": ["Intensidad", "num", 0, 1600, 5, "%", 100.0],
	"lamp_radius": ["Alcance", "num", 4, 20000, 5, " px", 1.0],
	"lamp_angle": ["Dirección", "num", -180, 180, 1, "°", 1.0],
	"lamp_falloff": ["Borde duro", "num", 0, 100, 1, "%", 100.0],
	"lamp_mode": ["Mezcla de luz", "option", [["add", "Sumar (aclara)"], ["mix", "Mezclar"], ["sub", "Restar (sombra)"]]],
	"lamp_shadows": ["Sombras", "check"],
	"blend_step_mode": ["Fusión: modo", "option", [["steps", "Pasos fijos"], ["distance", "Por distancia"]]],
	"blend_steps": ["Pasos", "num", 0, 500, 1, "", 1.0],
	"blend_spacing": ["Distancia", "num", 0.5, 5000, 1, " px", 1.0],
	"blend_orient": ["Orientar con la guía", "check"],
	"table_header": ["Cabecera", "check"],
	"table_zebra": ["Filas alternas", "check"],
	"table_font_size": ["Letra", "num", 4, 400, 1, " px", 1.0],
	"table_row_h": ["Alto de fila", "num", 8, 2000, 1, " px", 1.0],
	"table_border": ["Bordes", "num", 0, 50, 0.5, " px", 1.0],
	"table_align": ["Alinear columnas", "option", [["left", "Izquierda"], ["center", "Centro"], ["right", "Derecha"]]],
	"table_header_bg": ["Fondo cabecera", "color"],
	"table_header_fg": ["Texto cabecera", "color"],
	"table_cell_bg": ["Fondo celdas", "color"],
	"table_zebra_bg": ["Fondo alterno", "color"],
	"table_text_color": ["Texto", "color"],
	"table_border_color": ["Color bordes", "color"],
}
const STROKE_MODES := [["start", "Inicio", "Punta y remate del inicio"], ["end", "Fin", "Punta y remate del final"],
	["style", "Estilo", "Sólido, discontinuo, punteado, doble; guion y hueco"], ["profile", "Perfil", "Perfil de grosor del trazo"]]

## Tras cada sincronización: ¿hay alguna fila que aplique a la selección?
## (el inspector muestra u oculta la cabecera de su sección con esto)
signal rows_changed(any: bool)
var has_rows := false
var props: Array = []
var _rows := {}        # prop -> HBoxContainer
var _ctrls := {}       # prop -> control
var _labels: Array[Label] = []
var _syncing := false
var _live_before := {}

static func create(prop_list: Array, node_name: String) -> Control:
	var c = load("res://script_gdscript/ui/components/inspector_extra_props.gd").new()
	c.props = prop_list
	c.name = node_name
	return c

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in props:
		if SPECS.has(p):
			_build_row(String(p))
	_compact_corner_groups()
	var ic := _ic()
	if ic and ic.has_signal("changed"):
		ic.changed.connect(_sync)
		_sync(ic.current_props())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	_apply_theme()

## «Imagen…» de la textura del trazo: elegir PNG / JPG / WebP del disco.
func _pick_texture_image() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.title = tr("Imagen para la textura del trazo")
	fd.add_filter("*.png, *.jpg, *.jpeg, *.webp", tr("Imágenes"))
	fd.file_selected.connect(func(path: String) -> void:
		if _ic():
			_ic().apply("brush_texture_image", path)
		fd.queue_free())
	fd.canceled.connect(func() -> void:
		fd.queue_free()
		if _ic():
			_sync(_ic().current_props()))
	add_child(fd)
	fd.popup_centered(Vector2i(800, 600))

func _ic() -> Node:
	return get_node_or_null("/root/InspectorCore")

func _build_row(prop: String) -> void:
	var spec: Array = SPECS[prop]
	var row := HBoxContainer.new()
	row.name = "Row_" + prop
	row.add_theme_constant_override("separation", 12)   # aire entre etiqueta y campo
	add_child(row)
	_rows[prop] = row
	var lbl := Label.new()
	lbl.text = tr(String(spec[0]))
	lbl.custom_minimum_size.x = 100   # «Tipo de esquina» con aire antes del campo
	lbl.clip_text = true   # una etiqueta larga no pisa su campo
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.clip_text = true
	row.add_child(lbl)
	_labels.append(lbl)
	match String(spec[1]):
		"num":
			var f := NumericField.new("", String(spec[5]), float(spec[2]), float(spec[3]), float(spec[4]))
			f.name = "Field_" + prop
			f.decimals = 0 if float(spec[4]) >= 1.0 else 1
			f.custom_minimum_size = Vector2(70, 24)
			f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			f.tooltip_text = tr(String(spec[0]))
			var sc: float = float(spec[6])
			f.drag_started.connect(func() -> void:
				var ic := _ic()
				if ic == null:
					return
				var before := {}
				for s in ic.selection():
					before[s] = ic._read(s, prop)
				_live_before[prop] = before)
			f.value_changed.connect(func(v: float) -> void:
				if _syncing:
					return
				var ic := _ic()
				if ic == null:
					return
				var val: Variant = _to_value(prop, v / sc)
				if _live_before.has(prop):
					for s in ic.selection():
						ic._write(s, prop, val)
					# arrastrando: sin sincronizar los demás paneles (al soltar sí)
					ic.post_write_live(false)
				else:
					ic.apply(prop, val))
			f.drag_ended.connect(func() -> void:
				var ic := _ic()
				if ic and _live_before.has(prop):
					ic.commit_live(prop, _live_before[prop])
				_live_before.erase(prop))
			row.add_child(f)
			_ctrls[prop] = f
		"check":
			# La casilla es estrecha: la etiqueta usa el resto de la fila
			# («Números de estilo antiguo» salía cortada a 100 px).
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cb := CheckBox.new()
			cb.name = "Check_" + prop
			cb.focus_mode = Control.FOCUS_NONE
			cb.toggled.connect(func(on: bool) -> void:
				if not _syncing and _ic():
					_ic().apply(prop, on))
			row.add_child(cb)
			_ctrls[prop] = cb
		"text":
			var le := LineEdit.new()
			le.name = "Text_" + prop
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.custom_minimum_size = Vector2(70, 24)
			le.add_theme_font_size_override("font_size", 11)
			var commit := func(t: String) -> void:
				if not _syncing and _ic() and t.strip_edges() != "":
					_ic().apply(prop, t.strip_edges())
			le.text_submitted.connect(commit)
			le.focus_exited.connect(func() -> void: commit.call(le.text))
			row.add_child(le)
			_ctrls[prop] = le
		"seg":
			var box := HBoxContainer.new()
			box.name = "Seg_" + prop
			box.add_theme_constant_override("separation", 2)
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.alignment = BoxContainer.ALIGNMENT_END
			var vals: Array = []
			for it in spec[2]:
				var val := String(it[0])
				vals.append(val)
				var b := Button.new()
				b.name = "Seg_" + val
				b.toggle_mode = true
				b.focus_mode = Control.FOCUS_NONE
				b.tooltip_text = tr(String(it[2]))
				b.custom_minimum_size = Vector2(28, 24)
				b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				b.set_meta("seg_icon", "res://icon/UI/%s.svg" % String(it[1]))
				b.pressed.connect(func() -> void:
					if not _syncing and _ic():
						_ic().apply(prop, val)
					_mark_seg(box, val))
				box.add_child(b)
			box.set_meta("seg_values", vals)
			row.add_child(box)
			_ctrls[prop] = box
			_style_seg(box)
		"option":
			var ob := OptionButton.new()
			ob.name = "Option_" + prop
			ob.focus_mode = Control.FOCUS_NONE
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ob.fit_to_longest_item = false   # no ensancha el lateral con su elemento más largo
			ob.add_theme_font_size_override("font_size", 11)
			for it in spec[2]:
				ob.add_item(tr(String(it[1])))
				ob.set_item_metadata(ob.item_count - 1, it[0])
			ob.item_selected.connect(func(i: int) -> void:
				if not _syncing and _ic():
					if prop == "brush_texture" and String(ob.get_item_metadata(i)) == "image":
						_pick_texture_image()   # textura desde una imagen del usuario
					else:
						_ic().apply(prop, ob.get_item_metadata(i)))
			row.add_child(ob)
			_ctrls[prop] = ob
		"tabs":
			# lista de paradas: ocupa todo el ancho bajo su etiqueta
			var te: Control = load("res://script_gdscript/ui/components/tab_stops_editor.gd").new()
			te.name = "Tabs_" + prop
			te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			te.changed.connect(func(v: String) -> void:
				if not _syncing and _ic():
					_ic().apply(prop, v))
			lbl.visible = false   # su cabecera ya lleva el título
			row.add_child(te)
			_ctrls[prop] = te
		"presets":
			var ob := OptionButton.new()
			ob.name = "Option_" + prop
			ob.focus_mode = Control.FOCUS_NONE
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ob.fit_to_longest_item = false   # no ensancha el lateral con su elemento más largo
			ob.add_theme_font_size_override("font_size", 11)
			for k in VectorModel3D.LIGHT_PRESETS.keys():
				ob.add_item(String(k))
				ob.set_item_metadata(ob.item_count - 1, String(k))
			ob.item_selected.connect(func(i: int) -> void:
				if not _syncing and _ic():
					_ic().apply(prop, ob.get_item_metadata(i)))
			row.add_child(ob)
			_ctrls[prop] = ob
		"color":
			var cp := ColorPickerButton.new()
			cp.name = "Color_" + prop
			cp.focus_mode = Control.FOCUS_NONE
			cp.custom_minimum_size = Vector2(40, 24)
			cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cp.color_changed.connect(func(col: Color) -> void:
				if not _syncing and _ic():
					_ic().apply(prop, col))
			row.add_child(cp)
			_ctrls[prop] = cp
		"stroke":
			for m in STROKE_MODES:
				var b := Button.new()
				b.name = "Stroke_" + String(m[0])
				b.text = tr(String(m[1]))
				b.tooltip_text = tr(String(m[2]))
				b.focus_mode = Control.FOCUS_NONE
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.add_theme_font_size_override("font_size", 11)
				b.pressed.connect(func() -> void: StrokePopover.toggle(self, String(m[0]), b))
				row.add_child(b)

# ── Esquinas compactas ───────────────────────────────────────────────────────
# Las 4 esquinas (radio) y sus 4 tipos: en vez de 8 filas largas, dos
# rejillas 2×2 con la flecha de cada esquina (↖ ↗ / ↙ ↘) delante del campo y
# un título pequeño encima. Cada celda sigue siendo la «fila» de su propiedad
# (se muestra / oculta igual y conserva su nombre Row_…).
const CORNER_GROUPS := [
	["CornerRadii", "Radio por esquina", ["corner_tl", "corner_tr", "corner_bl", "corner_br"]],
	["CornerStyles", "Tipo por esquina", ["corner_style_tl", "corner_style_tr", "corner_style_bl", "corner_style_br"]],
]
var _corner_blocks: Array = []   # [[bloque, [props]], …]

func _compact_corner_groups() -> void:
	for g in CORNER_GROUPS:
		var ps: Array = g[2]
		var ok := true
		for p in ps:
			ok = ok and _rows.has(p)
		if not ok:
			continue
		var first: Control = _rows[ps[0]]
		var block := VBoxContainer.new()
		block.name = String(g[0])
		block.add_theme_constant_override("separation", 4)
		add_child(block)
		move_child(block, first.get_index())
		# título solo si el grupo comparte componente con otras filas (en
		# Modern los tipos van en su propio plegable «Tipo por esquina»)
		if props.size() > ps.size():
			var title := Label.new()
			title.text = tr(String(g[1]))
			title.add_theme_font_size_override("font_size", 11)
			block.add_child(title)
			_labels.append(title)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 6)
		block.add_child(grid)
		for p in ps:
			var row: HBoxContainer = _rows[p]
			row.get_parent().remove_child(row)
			grid.add_child(row)
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_theme_constant_override("separation", 4)
			var lbl := row.get_child(0) as Label
			var full := tr(String(SPECS[p][0]))
			lbl.text = full.right(1)          # solo la flecha de la esquina
			lbl.tooltip_text = full
			lbl.mouse_filter = Control.MOUSE_FILTER_PASS
			lbl.custom_minimum_size.x = 12
			lbl.clip_text = false
			var c := row.get_child(1) as Control
			c.custom_minimum_size.x = 0
			c.tooltip_text = full
		_corner_blocks.append([block, ps])

func _to_value(prop: String, v: float) -> Variant:
	if prop in ["sides", "points_count", "columns"]:
		return int(roundf(v))
	return v

## Solo se ven las filas de propiedades que tiene la selección.
func _sync(cur: Dictionary) -> void:
	_syncing = true
	var any := false
	var mode := String(cur["shape_mode"]["value"]) if cur.has("shape_mode") else ""
	for prop in _rows:
		@warning_ignore("shadowed_variable_base_class")
		var show := cur.has(prop)
		if prop == "corner_radius":
			show = show and not cur.has("corner_tl")   # el rectángulo usa las 4 esquinas
		elif prop == "stroke_details":
			# (las figuras cerradas no tienen remates, pero sí perfil de grosor)
			show = cur.has("stroke_cap_start") or cur.has("stroke_pointer_start") or cur.has("stroke_profile")
			# Cada botón solo si la selección tiene lo que edita: el perfil
			# de grosor es de los trazados (no de rectángulos ni textos).
			var row := _rows[prop] as Control
			for m in STROKE_MODES:
				var b := row.find_child("Stroke_" + String(m[0]), true, false) as Control
				if b:
					match String(m[0]):
						"start", "end": b.visible = cur.has("stroke_cap_start") or cur.has("stroke_pointer_start")
						"style": b.visible = cur.has("stroke_style")
						"profile": b.visible = cur.has("stroke_profile")
		elif prop in ["start_angle_deg", "end_angle_deg"] and mode != "":
			show = show and mode in ["arc", "pie", "chord"]
		elif prop == "inner_radius_ratio" and mode != "":
			show = show and mode == "donut"
		elif prop in ["layout_columns", "layout_wrap_width"] and cur.has("layout_mode"):
			# columnas solo en rejilla; ancho de línea solo con salto de línea
			show = show and String(cur["layout_mode"]["value"]) == ("grid" if prop == "layout_columns" else "wrap")
		_rows[prop].visible = show
		any = any or show
		if not show or not _ctrls.has(prop) or _live_before.has(prop):
			continue
		var v = cur[prop]["value"]
		var c = _ctrls[prop]
		if c is NumericField:
			if not c.get("_is_editing"):
				c.set_value_silent(float(v) * float(SPECS[prop][6]))
		elif prop == "tab_stops":
			c.set_stops(String(v))
		elif c is ColorPickerButton:
			(c as ColorPickerButton).color = v
		elif c is CheckBox:
			(c as CheckBox).set_pressed_no_signal(bool(v))
		elif c is LineEdit:
			if not (c as LineEdit).has_focus():
				(c as LineEdit).text = str(v)
		elif c is HBoxContainer and (c as Node).has_meta("seg_values"):
			_mark_seg(c, String(v))
		elif c is OptionButton:
			var ob := c as OptionButton
			for i in ob.item_count:
				if str(ob.get_item_metadata(i)) == str(v):
					ob.select(i)
	for cb in _corner_blocks:
		var shown := false
		for p in cb[1]:
			shown = shown or (_rows[p] as Control).visible
		(cb[0] as Control).visible = shown
	visible = any
	_syncing = false
	has_rows = any
	rows_changed.emit(any)

func _apply_theme() -> void:
	for k in _ctrls:
		var c = _ctrls[k]
		if c is HBoxContainer and (c as Node).has_meta("seg_values"):
			_style_seg(c)
	var tm := get_node_or_null("/root/ThemeManager")
	var S = tm.Slot if tm else null
	var muted: Color = tm.get_color(S.TEXT_SECONDARY) if (tm and S) else Color(0.6, 0.6, 0.65)
	for l in _labels:
		if is_instance_valid(l):
			l.add_theme_color_override("font_color", muted)

## Grupo de iconos: marca el valor activo.
func _mark_seg(box: Control, val: String) -> void:
	for b in box.get_children():
		if b is Button:
			(b as Button).set_pressed_no_signal(String(b.name) == "Seg_" + val)
	_style_seg(box)

func _style_seg(box: Control) -> void:
	for b in box.get_children():
		if not (b is Button):
			continue
		var on := (b as Button).button_pressed
		ProUIStyle.style_toggle(b, on)
		var path := String(b.get_meta("seg_icon", ""))
		if ResourceLoader.exists(path):
			(b as Button).icon = ProUIStyle.icon(path, ProUIStyle.col("ACCENT") if on else ProUIStyle.col("ICON_PRIMARY"), 14)
