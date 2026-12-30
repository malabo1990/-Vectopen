# =============================================================================
# RUTA: res://script_gdscript/ui/panel_3d.gd
# PANEL «3D» (botón del cubo en la barra de herramientas), paramétrico y NO
# DESTRUCTIVO, como el panel 3D de Illustrator:
#   · sin modelo: «Extruir» / «Revolución» con lo seleccionado, o importar
#     un modelo .glb / .gltf;
#   · con un modelo que sale de un vector: tipo (extruir / revolución),
#     profundidad, bisel y su forma, ángulo y eje, rotación con vistas
#     rápidas, COLORES de cada pieza (cambian el dibujo de origen), material,
#     luz y sombra en el suelo; «Editar forma» (el dibujo 2D encima, el 3D en
#     vivo), «Volver a 2D» y «Exportar…».
# Todo con deshacer (InspectorCore) y vista previa al arrastrar los números.
# =============================================================================
extends PanelContainer

const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const MODEL := preload("res://script_gdscript/shapes/VectorModel3D.gd")

## prop: [etiqueta, min, max, paso, sufijo, decimales]
const NUMS := {
	"extrude_depth": ["Profundidad", 0.5, 2000.0, 1.0, " px", 0],
	"extrude_bevel": ["Bisel", 0.0, 500.0, 0.5, " px", 1],
	"revolve_angle": ["Ángulo", 1.0, 360.0, 1.0, "°", 0],
	"revolve_axis": ["Eje (separación)", 0.0, 2000.0, 1.0, " px", 0],
	"revolve_sides": ["Lados", 6.0, 256.0, 1.0, "", 0],
	"model_rotation_x": ["X", -360.0, 360.0, 1.0, "°", 0],
	"model_rotation_y": ["Y", -360.0, 360.0, 1.0, "°", 0],
	"model_rotation_z": ["Z", -360.0, 360.0, 1.0, "°", 0],
	"light_energy": ["Intensidad", 0.0, 5.0, 0.05, "", 2],
	"ambient_energy": ["Luz ambiente", 0.0, 3.0, 0.05, "", 2],
	"shadow_softness": ["Suavidad sombra", 0.0, 100.0, 1.0, "%", 0],
	"light_rotation_x": ["Inclinación", -89.0, 89.0, 1.0, "°", 0],
	"light_rotation_y": ["Dirección", -180.0, 180.0, 1.0, "°", 0],
	"ground_shadow_strength": ["Intensidad sombra", 0.0, 100.0, 1.0, "%", 0],
}
const MATERIALS := [["glossy", "Brillante"], ["matte", "Mate"], ["plastic", "Plástico"], ["metal", "Metal"]]
const BEVELS := [["round", "Redondo", "res://icon/UI/menu/bevel_round.svg"], ["flat", "Plano", "res://icon/UI/menu/bevel_flat.svg"], ["none", "Ninguno", "res://icon/UI/menu/bevel_none.svg"]]
const MODES := [["extrude", "Extruir", "res://icon/UI/menu/to_3d.svg"], ["revolve", "Revolución", "res://icon/UI/menu/revolve_3d.svg"]]
const RotBall = preload("res://script_gdscript/ui/components/rot_ball.gd")
const MatSwatch = preload("res://script_gdscript/ui/components/material_swatch.gd")
## secciones plegadas (se recuerda mientras dura la sesión)
static var _folded := {}
## vistas rápidas: [nombre, giro X, Y, Z]
const VIEWS := [["Frente", 0, 0, 0, "view_front"], ["Iso", -30, 40, 0, "view_iso"], ["Arriba", -70, 0, 0, "view_top"], ["Lado", 0, 75, 0, "view_side"]]

var _title: Label
var _hint: Label
var _labels: Array = []
var _sections: Array = []
var _cards: Array = []
var _actions: Array = []
var _toggles := {}            # grupo → {clave: Button}
var _nums := {}               # prop → NF
var _rows := {}               # prop → [label, control]
var _body: VBoxContainer
var _empty: VBoxContainer
var _card_shape: Control
var _card_colors: Control
var _colors_box: VBoxContainer
var _card_material: Control
var _btn_edit: Button
var _btn_release: Button
var _chk_ground: CheckButton
var _opt_light: OptionButton
var _btn_extrude: Button
var _btn_revolve: Button
var _syncing := false
var _addon_box: VBoxContainer
var _person: Control              # cuerpo, cara, gesto y manos (person_card.gd)
var _scroll: ScrollContainer
var _trace_detail: NF
var _trace_fill: CheckButton
var _create_tiles: GridContainer
var _live_orig := {}
var _ball: Control
var _card_pose: Control
var _card_joint: Control
var _opt_joint: OptionButton
var _joint_nums := {}
var _man_nums := {}
var _man_before = null
var _icon_title: TextureRect
var _fold_btns: Array = []
var _icon_buttons := {}       # Button → ruta del icono (se tiñe con el tema)

func _ready() -> void:
	name = "model3d"
	add_to_group(&"vectopen_panel_3d")
	custom_minimum_size = Vector2(290, 0)
	_build()
	var hm0 := get_node_or_null("/root/HistoryManager")
	if hm0 and hm0.has_signal("before_history_step"):
		hm0.before_history_step.connect(_flush_light_commit)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_signal("before_write"):
		ic.before_write.connect(_drop_preview)
	if ic:
		ic.changed.connect(func(_p) -> void:
			# al seleccionar un modelo 3D (o su dibujo en edición) el panel se abre
			if model() != null and not visible:
				var ge := get_node_or_null("/root/GlobalEvents")
				if ge and ge.has_method("emit_safe"):
					ge.emit_safe("request_tool_panel", "model3d")
			_auto_finish_edit()
			_sync_soon())
	var tm := get_node_or_null("/root/ThemeManager")
	if tm and tm.has_method("connect_lazy"):
		tm.connect_lazy(self, _apply_theme)   # oculto: se re-estila al mostrarse
	elif tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	visibility_changed.connect(func() -> void:
		if visible:
			sync()
			_fit.call_deferred())
	addons_changed()
	if is_visible_in_tree():
		_apply_theme()
		sync()
	else:
		set_meta("_theme_dirty", true)   # oculto: se pinta al abrirse (ARRANQUE)

# ── construcción ─────────────────────────────────────────────────────────────
func _build() -> void:
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	m.add_child(outer)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	outer.add_child(head)
	_icon_title = TextureRect.new()
	_icon_title.custom_minimum_size = Vector2(16, 16)
	_icon_title.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_icon_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_icon_title)
	_title = Label.new()
	_title.text = tr("3D")
	head.add_child(_title)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 10)
	outer.add_child(_hint)
	# sin modelo seleccionado
	_empty = VBoxContainer.new()
	_empty.name = "Empty"
	_empty.add_theme_constant_override("separation", 6)
	outer.add_child(_empty)
	var conv := HBoxContainer.new()
	conv.add_theme_constant_override("separation", 6)
	_empty.add_child(conv)
	_btn_extrude = _action(conv, "Extruir", "Convierte lo seleccionado en 3D con volumen (profundidad y bisel)", func() -> void: _convert("extrude"), "res://icon/UI/menu/to_3d.svg")
	_btn_extrude.name = "ConvertExtrude"
	_btn_extrude.custom_minimum_size.y = 26
	_btn_revolve = _action(conv, "Revolución", "Gira el perfil seleccionado alrededor de un eje vertical (jarrones, copas, botellas)", func() -> void: _convert("revolve"), "res://icon/UI/menu/revolve_3d.svg")
	_btn_revolve.name = "ConvertRevolve"
	_btn_revolve.custom_minimum_size.y = 26
	# CREAR: maniquí, importar y figuras 3D, en mosaico compacto con iconos
	var prl := Label.new()
	prl.text = tr("Crear")
	prl.add_theme_font_size_override("font_size", 10)
	_labels.append(prl)
	_empty.add_child(prl)
	var tiles := GridContainer.new()
	tiles.name = "CreateTiles"
	_create_tiles = tiles
	tiles.columns = 5
	tiles.add_theme_constant_override("h_separation", 3)
	tiles.add_theme_constant_override("v_separation", 3)
	_empty.add_child(tiles)
	var man := _tile(tiles, "AddMannequin", "Maniquí", "Una figura humana articulada de referencia para dibujar (como Clip Studio): poses y articulaciones", "res://icon/UI/menu/mannequin.svg", func() -> void:
		var api = _api()
		if api:
			api.add_mannequin()
		_sync_soon())
	man.name = "AddMannequin"
	_tile(tiles, "Import3D", "Importar", "Importar un modelo 3D (.glb / .gltf) de Blender u otro programa", "res://icon/UI/3d/import.svg", func() -> void:
		var im := get_node_or_null("/root/ImportExportManager")
		if im and im.has_method("import_3d_model"):
			im.import_3d_model())
	for pl in PRIM_LABELS:
		var k: String = pl[0]
		_tile(tiles, "Add_" + k, String(pl[1]), tr("Añadir: %s") % tr(String(pl[1])), "res://icon/UI/3d/%s.svg" % k, func() -> void:
			var api = _api()
			if api:
				api.add_primitive(k)
			_sync_soon())
	# con modelo
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.add_theme_constant_override("separation", 4)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_scroll)
	_scroll.add_child(_body)
	_body.minimum_size_changed.connect(func() -> void: _fit.call_deferred())
	# el alto mínimo del panel llega un momento después de esconder el cuerpo
	minimum_size_changed.connect(func() -> void: _fit.call_deferred())
	# MANIQUÍ: pose, articulación y complexión
	_card_pose = _card(_body, "Pose")
	# figura: persona (person3d.gd), maniquí articulado o, en documentos de
	# antes de la 0.3.3, la figura que llevaban
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 4)
	_card_pose.add_child(srow)
	_toggles["man_style"] = {}
	for st in [["figure", "Persona"], ["wood", "Articulado"], ["human", "Anterior"]]:
		var sb := Button.new()
		sb.name = "Style_" + String(st[0])
		sb.text = tr(String(st[1]))
		sb.toggle_mode = true
		sb.focus_mode = Control.FOCUS_NONE
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size.y = 24
		sb.add_theme_font_size_override("font_size", 11)
		var sk_key: String = st[0]
		sb.pressed.connect(func() -> void:
			var mm := model()
			if mm and mm.is_mannequin():
				_man_before = (mm.mannequin as Dictionary).duplicate(true)
				var d: Dictionary = (mm.mannequin as Dictionary).duplicate(true)
				d["style"] = sk_key
				if sk_key == "figure" and String(d.get("figure", "")) == "":
					d = load("res://script_gdscript/shapes/person3d.gd").with_person(d, {})
				mm.set_mannequin(d)
				_man_commit(mm, "Figura del maniquí")
			_sync_soon())
		if sk_key == "figure":
			sb.tooltip_text = tr("Cuerpo, cara, gesto y manos ajustables")
		elif sk_key == "human":
			sb.tooltip_text = tr("La figura de las versiones anteriores")
		srow.add_child(sb)
		_toggles["man_style"][sk_key] = sb
	var pg := GridContainer.new()
	pg.columns = 3
	pg.add_theme_constant_override("h_separation", 3)
	pg.add_theme_constant_override("v_separation", 3)
	_card_pose.add_child(pg)
	var MQ = load("res://script_gdscript/shapes/mannequin3d.gd")
	for pl in MQ.POSE_LABELS:
		var pb := Button.new()
		pb.name = "Pose_" + String(pl[0])
		pb.text = tr(String(pl[1]))
		pb.tooltip_text = tr(String(pl[1]))
		pb.focus_mode = Control.FOCUS_NONE
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.custom_minimum_size.y = 24
		pb.clip_text = true
		pb.add_theme_font_size_override("font_size", 10)
		pb.set_meta("tps_icon", "res://icon/UI/3d/pose_%s.svg" % String(pl[0]))
		var pk: String = pl[0]
		pb.pressed.connect(func() -> void:
			var api = _api()
			var mm := model()
			if api and mm:
				api.set_mannequin_pose(mm, pk)
			_sync_soon())
		pg.add_child(pb)
		_actions.append(pb)
	_person = load("res://script_gdscript/ui/components/person_card.gd").new()
	_body.add_child(_person)
	# tarjetas de complementos
	_addon_box = VBoxContainer.new()
	_addon_box.name = "AddonCards"
	_addon_box.add_theme_constant_override("separation", 4)
	_body.add_child(_addon_box)
	# FIGURA 3D seleccionada: tipo y color (el material, en su tarjeta)
	_card_prim = _card(_body, "Figura 3D")
	_toggles["prim_kind"] = _prim_grid(_card_prim, func(k: String) -> void:
		var mm := model()
		if mm and mm.is_primitive() and mm.prim_kind != k:
			_put_history(mm, "prim_kind", k)
		_sync_soon())
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	_card_prim.add_child(crow)
	var cl := Label.new()
	cl.text = tr("Color")
	cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cl.add_theme_font_size_override("font_size", 11)
	_labels.append(cl)
	crow.add_child(cl)
	_prim_color = ColorPickerButton.new()
	_prim_color.name = "PrimColor"
	_prim_color.custom_minimum_size = Vector2(54, 20)
	_prim_color.color_changed.connect(func(col: Color) -> void:
		var mm := model()
		if mm and mm.is_primitive():
			if _prim_before == null:
				_prim_before = mm.prim_color
			mm.prim_color = col)
	_prim_color.popup_closed.connect(func() -> void:
		var mm := model()
		if mm == null or _prim_before == null:
			return
		var before: Color = _prim_before
		_prim_before = null
		var after: Color = mm.prim_color
		if before == after:
			return
		var hm := get_node_or_null("/root/HistoryManager")
		if hm:
			hm.register_action("3D · color de la figura")
			hm.add_do(func() -> void:
				if is_instance_valid(mm):
					mm.prim_color = after)
			hm.add_undo(func() -> void:
				if is_instance_valid(mm):
					mm.prim_color = before)
			hm.commit())
	crow.add_child(_prim_color)
	_card_joint = _card(_body, "Articulación")
	_opt_joint = OptionButton.new()
	_opt_joint.name = "Joint"
	_opt_joint.focus_mode = Control.FOCUS_NONE
	_opt_joint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for j in MQ.ORDER:
		_opt_joint.add_item(tr(String(MQ.LABELS[j])))
		_opt_joint.set_item_metadata(_opt_joint.item_count - 1, j)
	_opt_joint.item_selected.connect(func(i: int) -> void:
		var mm := model()
		if mm and mm.has_method("pose_select"):
			mm.pose_select(String(_opt_joint.get_item_metadata(i)))
		_sync_soon())
	_card_joint.add_child(_opt_joint)
	var jr := HBoxContainer.new()
	jr.add_theme_constant_override("separation", 4)
	_card_joint.add_child(jr)
	for ax in ["X", "Y", "Z"]:
		var jn := NF.new(ax, "°", -180.0, 180.0, 1.0)
		jn.name = "Joint_" + ax
		jn.decimals = 0
		jn.custom_minimum_size = Vector2(60, 22)
		jn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var axis: String = ax
		jn.value_changed.connect(func(_v: float) -> void:
			_joint_change(not jn.get("_is_dragging")))
		jn.drag_ended.connect(func() -> void: _joint_change(true))
		jr.add_child(jn)
		_joint_nums[axis] = jn
	var gb := _grid(_card_joint)
	for spec in [["build", "Complexión", 0.6, 1.6, 0.05], ["head", "Cabeza", 0.7, 1.4, 0.05]]:
		var lb := Label.new()
		lb.text = tr(String(spec[1]))
		lb.custom_minimum_size.x = LABEL_W
		lb.add_theme_font_size_override("font_size", 11)
		_labels.append(lb)
		gb.add_child(lb)
		var bn := NF.new("", "", float(spec[2]), float(spec[3]), float(spec[4]))
		bn.name = "Man_" + String(spec[0])
		bn.decimals = 2
		bn.custom_minimum_size = Vector2(90, 22)
		bn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = spec[0]
		bn.value_changed.connect(func(v: float) -> void:
			if not bn.get("_is_dragging"):
				_man_prop(key, v, true)
			else:
				_man_prop(key, v, false))
		bn.drag_ended.connect(func() -> void: _man_prop(key, bn.value, true))
		gb.add_child(bn)
		_man_nums[key] = bn
	var tipo := _card(_body, "Tipo")
	_toggle_row(tipo, "mode3d", MODES)
	_card_shape = _card(_body, "Forma")
	var g := _grid(_card_shape)
	for k in ["extrude_depth", "extrude_bevel"]:
		_num_row(g, k)
	var bl := Label.new()
	bl.text = tr("Bisel: forma")
	_labels.append(bl)
	_rows["bevel_shape"] = [bl]
	_card_shape.add_child(bl)
	_toggle_row(_card_shape, "bevel_shape", BEVELS)
	var g2 := _grid(_card_shape)
	for k in ["revolve_angle", "revolve_axis", "revolve_sides"]:
		_num_row(g2, k)
	var rot := _card(_body, "Rotación")
	var gr := HBoxContainer.new()
	gr.add_theme_constant_override("separation", 10)
	rot.add_child(gr)
	# bola de rotación (arrastrar) + X / Y / Z
	_ball = RotBall.new()
	_ball.name = "RotBall"
	_ball.custom_minimum_size = Vector2(76, 76)
	_ball.preview.connect(func(r: Vector3) -> void:
		var mm := model()
		if mm:
			mm.model_rotation = r
			_sync_rot_fields(r))
	_ball.committed.connect(func(b: Vector3, a: Vector3) -> void: _apply_rotation(a, b))
	gr.add_child(_ball)
	var xyz := VBoxContainer.new()
	xyz.add_theme_constant_override("separation", 4)
	xyz.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xyz.alignment = BoxContainer.ALIGNMENT_CENTER
	gr.add_child(xyz)
	for k in ["model_rotation_x", "model_rotation_y", "model_rotation_z"]:
		var nf := _make_num(k)
		nf.custom_minimum_size = Vector2(60, 22)
		xyz.add_child(nf)
	var views := HBoxContainer.new()
	views.add_theme_constant_override("separation", 3)
	rot.add_child(views)
	for v in VIEWS:
		var vb := _action(views, String(v[0]), tr("Vista: %s") % tr(String(v[0])), func() -> void:
			_apply_rotation(Vector3(float(v[1]), float(v[2]), float(v[3]))), "res://icon/UI/3d/%s.svg" % String(v[4]))
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.custom_minimum_size.y = 24
		vb.name = "View_" + String(v[4])
		vb.text = ""   # solo icono (el nombre, en la ayuda): no se corta en paneles estrechos
		vb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_colors = _card(_body, "Colores")
	_colors_box = VBoxContainer.new()
	_colors_box.name = "Colors"
	_colors_box.add_theme_constant_override("separation", 3)
	_card_colors.add_child(_colors_box)
	_card_material = _card(_body, "Material")
	var mrow := HBoxContainer.new()
	mrow.name = "Row_extrude_material"
	mrow.add_theme_constant_override("separation", 4)
	_card_material.add_child(mrow)
	_toggles["extrude_material"] = {}
	for mt in MATERIALS:
		var mb := Button.new()
		mb.name = "extrude_material_" + String(mt[0])
		mb.text = tr(String(mt[1]))
		mb.toggle_mode = true
		mb.focus_mode = Control.FOCUS_NONE
		mb.icon = MatSwatch.texture(String(mt[0]), 22)
		mb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		mb.expand_icon = false
		mb.custom_minimum_size = Vector2(0, 42)
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.add_theme_font_size_override("font_size", 10)
		mb.tooltip_text = tr(String(mt[1]))
		var mk: String = mt[0]
		mb.pressed.connect(func() -> void: _put("extrude_material", mk))
		mrow.add_child(mb)
		_toggles["extrude_material"][mk] = mb
	var luz := _card(_body, "Luz y sombra")
	var gl := _grid(luz)
	var ll := Label.new()
	ll.text = tr("Luz")
	ll.custom_minimum_size.x = LABEL_W
	ll.add_theme_font_size_override("font_size", 11)
	_labels.append(ll)
	gl.add_child(ll)
	_opt_light = OptionButton.new()
	_opt_light.name = "LightPreset"
	_opt_light.focus_mode = Control.FOCUS_NONE
	_opt_light.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in MODEL.LIGHT_PRESETS.keys():
		_opt_light.add_item(tr(String(k)))
		_opt_light.set_item_metadata(_opt_light.item_count - 1, String(k))
	_opt_light.item_selected.connect(func(i: int) -> void: _put("light_preset", _opt_light.get_item_metadata(i)))
	gl.add_child(_opt_light)
	# color de la luz
	var lcl := Label.new()
	lcl.text = tr("Color")
	lcl.add_theme_font_size_override("font_size", 11)
	_labels.append(lcl)
	gl.add_child(lcl)
	_light_color = ColorPickerButton.new()
	_light_color.name = "LightColor"
	_light_color.custom_minimum_size = Vector2(54, 20)
	_light_color.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_light_color.color_changed.connect(func(c: Color) -> void:
		_preview("light_color", c)
		# un paso de deshacer aunque no se cierre el selector (al parar 0,4 s)
		_light_commit_tok += 1
		var tok := _light_commit_tok
		get_tree().create_timer(0.4).timeout.connect(func() -> void:
			if tok == _light_commit_tok and is_instance_valid(_light_color):
				_put("light_color", _light_color.color)))
	_light_color.popup_closed.connect(func() -> void:
		_light_commit_tok += 1   # ya guardado: el temporizador pendiente no repite
		_put("light_color", _light_color.color))
	gl.add_child(_light_color)
	_num_row(gl, "light_energy")
	_num_row(gl, "ambient_energy")
	_num_row(gl, "light_rotation_x")
	_num_row(gl, "light_rotation_y")
	_num_row(gl, "shadow_softness")
	var gs := Label.new()
	gs.text = tr("Sombra proyectada")
	gs.add_theme_font_size_override("font_size", 11)
	_labels.append(gs)
	gl.add_child(gs)
	_chk_ground = CheckButton.new()
	_chk_ground.name = "GroundShadow"
	_chk_ground.toggled.connect(func(on: bool) -> void: _put("ground_shadow", on))
	gl.add_child(_chk_ground)
	_num_row(gl, "ground_shadow_strength")
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	_body.add_child(acts)
	_btn_edit = _action(acts, "Editar forma", "Muestra el dibujo 2D encima (de frente): edita nodos, colores o degradados con cualquier herramienta y el 3D se actualiza en vivo", _toggle_edit, "res://icon/UI/menu/edit_shape.svg")
	_btn_edit.name = "EditShape"
	_btn_edit.toggle_mode = true
	_btn_release = _action(acts, "Volver a 2D", "Quita el 3D y devuelve el dibujo original, intacto", func() -> void:
		var api = _api()
		var mm := model()
		if api and mm:
			api.release_3d(mm), "res://icon/UI/menu/back_2d.svg")
	_btn_release.name = "Release2D"
	# DIBUJO DE LÍNEA: el modelo, en trazados (model_trace.gd)
	var card_line := _card(_body, "Dibujo de línea")
	# tras la rotación: primero se elige la vista y luego se dibuja
	var rot_card := _body.find_child("Card_Rotación", false, false)
	_body.move_child(_card_of(card_line), rot_card.get_index() + 1 if rot_card else acts.get_index())
	var lg := _grid(card_line)
	var dl := Label.new()
	dl.text = tr("Detalle")
	dl.custom_minimum_size.x = LABEL_W
	dl.add_theme_font_size_override("font_size", 11)
	_labels.append(dl)
	lg.add_child(dl)
	_trace_detail = NF.new("", "%", 0.0, 100.0, 5.0)
	_trace_detail.name = "TraceDetail"
	_trace_detail.decimals = 0
	_trace_detail.custom_minimum_size = Vector2(90, 22)
	_trace_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trace_detail.tooltip_text = tr("Más detalle: también los pliegues y cantos suaves")
	lg.add_child(_trace_detail)
	_trace_detail.set_value_silent(50.0)
	_trace_fill = CheckButton.new()
	_trace_fill.name = "TraceFill"
	_trace_fill.text = tr("Silueta rellena")
	_trace_fill.button_pressed = true
	_trace_fill.focus_mode = Control.FOCUS_NONE
	_trace_fill.add_theme_font_size_override("font_size", 11)
	card_line.add_child(_trace_fill)
	var bt := _action(card_line, "Contornos a vector", "Dibuja el modelo con trazados editables, tal como se ve ahora", func() -> void:
		var api = _api()
		var mm := model()
		if api and mm:
			api.trace_3d(mm, {"detail": _trace_detail.value / 100.0, "silhouette": _trace_fill.button_pressed})
		_sync_soon(), "res://icon/UI/menu/edit_shape.svg")
	bt.name = "Trace3D"
	bt.custom_minimum_size.y = 26
	var btn_exp := _action(acts, "Exportar…", "Exportar el modelo a GLB u OBJ", func() -> void:
		ContextMenuActions.execute("export_3d", self), "res://icon/UI/menu/export_3d.svg")
	btn_exp.name = "Export3D"

## Suelto sobre el lienzo (Smart): no pasa del borde de abajo y lo que no cabe se
## desplaza dentro (antes se salía de la pantalla y los últimos botones no se
## alcanzaban). Dentro del inspector, que ya se desplaza: entero.
func _fit() -> void:
	if not is_visible_in_tree() or _scroll == null:
		return
	_scroll.visible = _body.visible
	var want := _body.get_combined_minimum_size().y
	var outer: Node = get_parent()
	while outer and not (outer is ScrollContainer):
		outer = outer.get_parent()
	# dentro del inspector: sin una segunda barra que se quede la rueda
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if outer else ScrollContainer.SCROLL_MODE_AUTO
	var h := 0.0 if outer else want
	if outer == null:
		var head_h := _scroll.global_position.y - global_position.y
		h = clampf(want, 60.0, maxf(get_viewport_rect().size.y - TOP_ROOM - head_h - 24.0, 60.0))
	# también si solo sobra alto: al quedarse sin modelo, el panel seguía como
	# una columna vacía hasta el borde de la pantalla
	if not is_equal_approx(_scroll.custom_minimum_size.y, h) or (outer == null and size.y > get_combined_minimum_size().y + 1.0):
		_scroll.custom_minimum_size.y = h
		size.y = 0.0
		reset_size()
		if outer == null:
			var ui := get_tree().get_first_node_in_group(&"adaptive_ui_manager")
			if ui and ui.has_method("_align_subpanel"):
				ui._align_subpanel(self)

const TOP_ROOM := 96.0     # la barra y la regla de arriba

## Otro idioma sin reiniciar: los títulos con flecha no se traducen solos.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		for b: Button in _fold_btns:
			(b.get_meta("relabel") as Callable).call()

## La tarjeta (PanelContainer) de una caja de contenido de _card.
func _card_of(content: Control) -> Control:
	return content.get_parent().get_parent() as Control

## Sección plegable (cabecera con flecha, como Capas / Efectos). Devuelve
## la caja del contenido.
func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.name = "Card_" + title.replace(" ", "_")
	parent.add_child(pc)
	_cards.append(pc)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 3)
	pc.add_child(outer)
	var hb := Button.new()
	hb.name = "Fold"
	hb.flat = true
	hb.focus_mode = Control.FOCUS_NONE
	hb.alignment = HORIZONTAL_ALIGNMENT_LEFT
	hb.add_theme_font_size_override("font_size", TPS.SECTION_FONT)
	outer.add_child(hb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	outer.add_child(v)
	var key := title
	var set_fold := func(folded: bool) -> void:
		_folded[key] = folded
		v.visible = not folded
		hb.text = ("▸  " if folded else "▾  ") + tr(title)
	hb.pressed.connect(func() -> void: set_fold.call(not bool(_folded.get(key, false))))
	set_fold.call(bool(_folded.get(key, false)))
	hb.set_meta("relabel", func() -> void: set_fold.call(bool(_folded.get(key, false))))
	_fold_btns.append(hb)
	return v

func _grid(parent: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 4)
	parent.add_child(g)
	return g

func _action(parent: Control, text: String, tip: String, cb: Callable, icon_path: String = "") -> Button:
	var b := Button.new()
	b.text = tr(text)
	if icon_path != "":
		b.set_meta("tps_icon", icon_path)
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	parent.add_child(b)
	_actions.append(b)
	return b

func _toggle_row(parent: Control, prop: String, opts: Array) -> void:
	var row := HBoxContainer.new()
	row.name = "Row_" + prop
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	_toggles[prop] = {}
	for o in opts:
		var b := Button.new()
		b.name = "%s_%s" % [prop, o[0]]
		b.text = tr(String(o[1]))
		if o.size() > 2:
			_icon_buttons[b] = String(o[2])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 24
		b.add_theme_font_size_override("font_size", 11)
		var key: String = o[0]
		b.pressed.connect(func() -> void: _put(prop, key))
		row.add_child(b)
		_toggles[prop][key] = b
	if not _rows.has(prop):
		_rows[prop] = [row]
	else:
		_rows[prop].append(row)

func _make_num(prop: String) -> Control:
	var spec: Array = NUMS[prop]
	var nf := NF.new(tr(String(spec[0])) if prop.begins_with("model_rotation") else "", String(spec[4]), float(spec[1]), float(spec[2]), float(spec[3]))
	nf.name = "Num_" + prop
	nf.decimals = int(spec[5])
	nf.custom_minimum_size = Vector2(90, 22)
	nf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var k_scale := 100.0 if prop == "ground_shadow_strength" else 1.0
	nf.value_changed.connect(func(v: float) -> void:
		if nf.get("_is_dragging"):
			_preview(prop, v / k_scale)
		else:
			_put(prop, v / k_scale))
	nf.drag_ended.connect(func() -> void: _put(prop, nf.value / k_scale))
	nf.live_typing = true
	nf.live_value.connect(func(v: float) -> void: _preview(prop, v / k_scale))
	_nums[prop] = nf
	return nf

const LABEL_W := 112.0

func _num_row(g: GridContainer, prop: String) -> void:
	var l := Label.new()
	l.text = tr(String(NUMS[prop][0]))
	l.custom_minimum_size.x = LABEL_W
	l.add_theme_font_size_override("font_size", 11)
	g.add_child(l)
	_labels.append(l)
	var nf := _make_num(prop)
	g.add_child(nf)
	_rows[prop] = [l, nf]

# ── modelo y valores ─────────────────────────────────────────────────────────
func _api():
	var pm := get_node_or_null("/root/PluginManager")
	return pm.api if pm and "api" in pm else null

func _ic():
	return get_node_or_null("/root/InspectorCore")

## El modelo 3D seleccionado (o el dueño del dibujo que se está editando).
func model() -> Node:
	var ic = _ic()
	if ic == null:
		return null
	var sel: Array = ic.selection()
	if sel.size() != 1 or not is_instance_valid(sel[0]):
		return _editing_model if is_instance_valid(_editing_model) else null
	var n: Node = sel[0]
	while n is Node2D:
		if n is MODEL:
			return n
		n = n.get_parent()
	return null

var _editing_model: Node = null

func _prop_of(m: Node, prop: String) -> Variant:
	match prop:
		"man_style": return String(m.mannequin.get("style", "wood")) if m.has_method("is_mannequin") and m.is_mannequin() else ""
		"model_rotation_x": return m.model_rotation.x
		"model_rotation_y": return m.model_rotation.y
		"model_rotation_z": return m.model_rotation.z
		"light_rotation_x": return m.light_rotation.x
		"light_rotation_y": return m.light_rotation.y
	return m.get(prop) if prop in m else null

func _set_raw(m: Node, prop: String, v) -> void:
	match prop:
		"model_rotation_x": m.model_rotation = Vector3(float(v), m.model_rotation.y, m.model_rotation.z)
		"model_rotation_y": m.model_rotation = Vector3(m.model_rotation.x, float(v), m.model_rotation.z)
		"model_rotation_z": m.model_rotation = Vector3(m.model_rotation.x, m.model_rotation.y, float(v))
		"light_rotation_x": m.light_rotation = Vector3(float(v), m.light_rotation.y, m.light_rotation.z)
		"light_rotation_y": m.light_rotation = Vector3(m.light_rotation.x, float(v), m.light_rotation.z)
		_: m.set(prop, v)

## Arrastrando un número: en vivo, sin historial.
func _preview(prop: String, v) -> void:
	var m := model()
	if m == null or _syncing:
		return
	if not _live_orig.has(prop) or _live_orig[prop][0] != m.get_instance_id():
		_live_orig[prop] = [m.get_instance_id(), _prop_of(m, prop)]
	_set_raw(m, prop, v)

## Otro control va a escribir `prop`: se retira la vista previa en vivo de
## este panel (se repone el valor real), para que su «antes» sea el bueno.
func _drop_preview(prop: String) -> void:
	if _syncing or not _live_orig.has(prop):
		return
	var m := model()
	if m and _live_orig[prop][0] == m.get_instance_id():
		_set_raw(m, prop, _live_orig[prop][1])
	_live_orig.erase(prop)
	if prop == "light_color":
		_light_commit_tok += 1

## Color de luz elegido hace menos de 0,4 s: se guarda ya (antes de deshacer).
func _flush_light_commit() -> void:
	if not _live_orig.has("light_color") or not is_instance_valid(_light_color):
		return
	_light_commit_tok += 1   # el temporizador pendiente ya no hace nada
	_put("light_color", _light_color.color)

## Un paso de deshacer (InspectorCore) desde el valor de antes de arrastrar.
func _put(prop: String, v) -> void:
	if _syncing:
		return
	var m := model()
	if m == null:
		return
	if _live_orig.has(prop):
		if _live_orig[prop][0] == m.get_instance_id():
			_set_raw(m, prop, _live_orig[prop][1])
		_live_orig.erase(prop)
	if _prop_of(m, prop) == v:
		return
	if prop == "ground_shadow":
		_put_shadow(m, bool(v))
		_sync_soon()
		return
	var ic = _ic()
	if ic and ic.has_method("apply") and (_editing_model == null or m != _editing_model):
		ic.apply(prop, v)
	else:
		_put_history(m, prop, v)
	_sync_soon()

## Con el dibujo en edición la selección es el dibujo, no el modelo: el
## cambio va directo al modelo, con su propio paso de deshacer.
func _put_history(m: Node, prop: String, v) -> void:
	var before = _prop_of(m, prop)
	var hm := get_node_or_null("/root/HistoryManager")
	_set_raw(m, prop, v)
	if hm:
		hm.register_action("3D · " + prop)
		hm.add_do(func() -> void:
			if is_instance_valid(m):
				_set_raw(m, prop, v))
		hm.add_undo(func() -> void:
			if is_instance_valid(m):
				_set_raw(m, prop, before))
		hm.commit()

## Sombra proyectada: el recuadro crece (y la cámara se aleja lo mismo: el
## objeto no cambia de tamaño) para que la sombra quepa. Un paso de deshacer.
const SHADOW_ROOM := 1.3

func _put_shadow(m: Node, on: bool) -> void:
	var k := SHADOW_ROOM if on else 1.0 / SHADOW_ROOM
	var before := [m.ground_shadow, m.size, m.camera_distance]
	var after := [on, m.size * k, m.camera_distance * k]
	var apply_s := func(st: Array) -> void:
		if is_instance_valid(m):
			m.size = st[1]
			m.camera_distance = st[2]
			m.ground_shadow = st[0]
			var ic2 = _ic()
			if ic2 and ic2.has_method("_sync_selection"):
				ic2.call_deferred("_sync_selection")
			# la caja de selección sigue al recuadro nuevo
			var ge := get_node_or_null("/root/GlobalEvents")
			if ge and ge.has_signal("object_transformed"):
				ge.emit_safe("object_transformed")
	apply_s.call(after)
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		hm.register_action("3D · sombra proyectada")
		hm.add_do(apply_s.bind(after))
		hm.add_undo(apply_s.bind(before))
		hm.commit()

func _on_pose_joint_selected(j: String) -> void:
	for i in _opt_joint.item_count:
		if String(_opt_joint.get_item_metadata(i)) == j:
			_opt_joint.select(i)
	_sync_soon()

const PRIM_LABELS := [["cube", "Cubo"], ["sphere", "Esfera"], ["cylinder", "Cilindro"], ["cone", "Cono"],
	["pyramid", "Pirámide"], ["torus", "Toro"], ["capsule", "Cápsula"], ["prism", "Prisma"]]
var _card_prim: Control
var _light_color: ColorPickerButton
var _light_commit_tok := 0
var _prim_color: ColorPickerButton
var _prim_before = null

## Fila de iconos (uno por figura 3D, conmutadores); devuelve {tipo: botón}.
func _prim_grid(parent: Control, cb: Callable) -> Dictionary:
	var g := GridContainer.new()
	g.columns = 8
	g.add_theme_constant_override("h_separation", 2)
	g.add_theme_constant_override("v_separation", 2)
	parent.add_child(g)
	var out := {}
	for pl in PRIM_LABELS:
		var b := Button.new()
		b.name = "Prim_" + String(pl[0])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 26)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = tr(String(pl[1]))
		_icon_buttons[b] = "res://icon/UI/3d/%s.svg" % String(pl[0])
		var k: String = pl[0]
		b.pressed.connect(func() -> void: cb.call(k))
		g.add_child(b)
		out[k] = b
	return out

## Mosaico: icono arriba y nombre corto debajo (crear objetos 3D).
var _tiles: Array = []
func _tile(parent: Control, bname: String, text: String, tip: String, icon_path: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = bname
	b.text = tr(text)
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 44)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 9)
	b.set_meta("tps_icon", icon_path)
	b.pressed.connect(cb)
	parent.add_child(b)
	_tiles.append(b)
	return b

## Articulación elegida → girar (vista previa) y, al soltar, un deshacer.
func _joint_change(commit: bool) -> void:
	var mm := model()
	if _syncing or mm == null or not mm.is_mannequin():
		return
	var j := String(_opt_joint.get_item_metadata(_opt_joint.selected))
	if _man_before == null:
		_man_before = (mm.mannequin as Dictionary).duplicate(true)
	var r := Vector3(_joint_nums["X"].value, _joint_nums["Y"].value, _joint_nums["Z"].value)
	mm.set_joint(j, r)
	if commit:
		_man_commit(mm, "Articulación del maniquí")

func _man_prop(key: String, v: float, commit: bool) -> void:
	var mm := model()
	if _syncing or mm == null or not mm.is_mannequin():
		return
	if _man_before == null:
		_man_before = (mm.mannequin as Dictionary).duplicate(true)
	var d: Dictionary = (mm.mannequin as Dictionary).duplicate(true)
	d[key] = v
	mm.set_mannequin(d)
	if commit:
		_man_commit(mm, "Complexión del maniquí")

func _man_commit(mm: Node, label: String) -> void:
	var before: Dictionary = _man_before
	_man_before = null
	var after: Dictionary = (mm.mannequin as Dictionary).duplicate(true)
	if before == after:
		return
	var hm := get_node_or_null("/root/HistoryManager")
	if hm:
		hm.register_action(label)
		hm.add_do(func() -> void:
			if is_instance_valid(mm):
				mm.set_mannequin(after))
		hm.add_undo(func() -> void:
			if is_instance_valid(mm):
				mm.set_mannequin(before))
		hm.commit()

func _sync_rot_fields(r: Vector3) -> void:
	for pair in [["model_rotation_x", r.x], ["model_rotation_y", r.y], ["model_rotation_z", r.z]]:
		if _nums.has(pair[0]):
			(_nums[pair[0]] as NF).set_value_silent(float(pair[1]))

func _apply_rotation(r: Vector3, before_opt = null) -> void:
	var m := model()
	if m == null:
		return
	var before: Vector3 = before_opt if before_opt is Vector3 else m.model_rotation
	var hm := get_node_or_null("/root/HistoryManager")
	m.model_rotation = r
	if hm:
		hm.register_action("3D · vista")
		hm.add_do(func() -> void:
			if is_instance_valid(m):
				m.model_rotation = r)
		hm.add_undo(func() -> void:
			if is_instance_valid(m):
				m.model_rotation = before)
		hm.commit()
	_sync_soon()

func _convert(mode: String) -> void:
	var api = _api()
	var ic = _ic()
	if api == null or ic == null:
		return
	var sel: Array = ic.selection().filter(func(n) -> bool: return is_instance_valid(n))
	if sel.is_empty():
		return
	var src: Node = sel[0] if sel.size() == 1 else api.group(sel, "Grupo 3D")
	if src:
		var p := {"mode": mode}
		if mode == "revolve":
			p["rotation"] = Vector3(-20.0, 0.0, 0.0)
		api.to_3d(src, p)
	_sync_soon()

func _toggle_edit() -> void:
	var m := model()
	var api = _api()
	if m == null or api == null:
		return
	var on: bool = not m.editing_source
	_editing_model = m if on else null
	api.edit_3d_source(m, on)
	_sync_soon()

## Al seleccionar algo fuera del modelo en edición, la edición termina sola.
func _auto_finish_edit() -> void:
	if not is_instance_valid(_editing_model) or not _editing_model.editing_source:
		_editing_model = null
		return
	var ic = _ic()
	var sel: Array = ic.selection() if ic else []
	var inside := false
	for n in sel:
		if is_instance_valid(n) and (n == _editing_model or _editing_model.is_ancestor_of(n)):
			inside = true
	if not inside and not sel.is_empty():
		_editing_model.set_editing(false)
		_editing_model = null

# ── colores de las piezas (cambian el dibujo de origen) ─────────────────────
func _rebuild_colors(m: Node) -> void:
	for c in _colors_box.get_children():
		c.queue_free()
	var seen := {}
	var count := 0
	for pc in m.extrude_pieces:
		var n = pc.get("node")
		var prop := String(pc.get("prop", ""))
		if not is_instance_valid(n) or prop == "":
			continue
		var key := "%d|%s" % [n.get_instance_id(), prop]
		if seen.has(key):
			continue
		seen[key] = true
		count += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_colors_box.add_child(row)
		var l := Label.new()
		l.text = "%s · %s" % [String(n.name), tr("trazo") if prop == "stroke_color" else tr("relleno")]
		l.clip_text = true
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 11)
		TPS.style_text(l)
		row.add_child(l)
		if pc.get("tex") is Texture2D:
			var gl := Label.new()
			gl.text = tr("Degradado")
			gl.tooltip_text = tr("Edita el degradado con «Editar forma»")
			gl.add_theme_font_size_override("font_size", 10)
			TPS.style_muted(gl)
			row.add_child(gl)
			continue
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(54, 20)
		cp.color = n.get(prop)
		var node: Node = n
		var before: Color = n.get(prop)
		cp.color_changed.connect(func(col: Color) -> void:
			node.set(prop, col)
			m.refresh_from_source())
		cp.popup_closed.connect(func() -> void:
			var after: Color = cp.color
			if after == before:
				return
			var hm := get_node_or_null("/root/HistoryManager")
			if hm:
				hm.register_action("3D · color")
				hm.add_do(func() -> void:
					if is_instance_valid(node):
						node.set(prop, after)
						m.refresh_from_source())
				hm.add_undo(func() -> void:
					if is_instance_valid(node):
						node.set(prop, before)
						m.refresh_from_source())
				hm.commit())
		row.add_child(cp)
		if count >= 12:
			break
	_card_of(_card_colors).visible = count > 0

# ── complementos ─────────────────────────────────────────────────────────────
## Un complemento se activó o se quitó: sus botones de «Crear» y sus tarjetas.
func addons_changed() -> void:
	for t in _tiles.duplicate():
		if is_instance_valid(t) and t.has_meta(&"addon_tile"):
			_tiles.erase(t)
			_create_tiles.remove_child(t)     # ya: si no, el nuevo no puede llevar su nombre
			t.queue_free()
	for a in get_tree().get_nodes_in_group(&"vectopen_3d_addons"):
		var n := 0
		for c in a.get_3d_creators():
			var t := _tile(_create_tiles, "Addon_%s_%d" % [a.addon_id, n], String(c[0]), String(c[1]), String(c[2]), c[3])
			t.set_meta(&"addon_tile", true)
			_create_tiles.move_child(t, 1 + n)   # junto al maniquí
			n += 1
		for c: Control in a.get_3d_panels():
			if c.get_parent() == null:
				_addon_box.add_child(c)
	_create_tiles.columns = 5 if _create_tiles.get_child_count() <= 10 else 4   # sin uno suelto
	if is_visible_in_tree():
		sync()

func _sync_addons(m: Node) -> void:
	for c in _addon_box.get_children():
		if c.has_method("sync_model"):
			c.visible = c.sync_model(m)

# ── sincronizar ──────────────────────────────────────────────────────────────
var _sync_pending := false

func _sync_soon() -> void:
	if _sync_pending or not is_visible_in_tree():
		return
	_sync_pending = true
	(func() -> void:
		_sync_pending = false
		if is_inside_tree() and is_visible_in_tree():
			sync()).call_deferred()

func sync() -> void:
	if not is_inside_tree():
		return
	_syncing = true
	var m := model()
	var ext: bool = m != null and m.is_extruded()
	_empty.visible = m == null
	_body.visible = m != null
	_fit.call_deferred()
	var ic = _ic()
	var nsel: int = ic.selection().size() if ic else 0
	_btn_extrude.disabled = nsel == 0
	_btn_revolve.disabled = nsel == 0
	if m == null:
		_hint.text = tr("Selecciona un dibujo para convertirlo en 3D, o crea un objeto.") if nsel == 0 else tr("Convierte lo seleccionado en 3D:")
	elif m.editing_source:
		_hint.text = tr("Editando la forma: usa cualquier herramienta sobre el dibujo; el 3D se actualiza en vivo. Pulsa «Editar forma» otra vez para terminar.")
	elif m.is_mannequin():
		_hint.text = tr("Maniquí: doble clic en el lienzo para posarlo con sus puntos.")
	elif m.has_method("is_primitive") and m.is_primitive():
		_hint.text = tr("Figura 3D: tipo, color y material. Los patrones la texturizan.")
	elif ext:
		_hint.text = tr("Modelo 3D paramétrico: todo se puede cambiar.")
	else:
		_hint.text = tr("Modelo importado: rotación, luz, sombra y exportar.")
	if m:
		var mode: String = m.mode3d if ext else ""
		for prop in _toggles:
			var cur = _prop_of(m, prop)
			for k in _toggles[prop]:
				(_toggles[prop][k] as Button).set_pressed_no_signal(str(cur) == k)
		for prop in _nums:
			var v = _prop_of(m, prop)
			if v != null:
				(_nums[prop] as NF).set_value_silent(float(v) * (100.0 if prop == "ground_shadow_strength" else 1.0))
		# filas según el tipo
		for k in ["extrude_depth", "extrude_bevel", "bevel_shape"]:
			for c in _rows.get(k, []):
				(c as Control).visible = ext and mode == "extrude"
		for k in ["revolve_angle", "revolve_axis", "revolve_sides"]:
			for c in _rows.get(k, []):
				(c as Control).visible = ext and mode == "revolve"
		for c in _rows.get("mode3d", []):
			_card_of((c as Control).get_parent()).visible = ext
		_card_of(_card_shape).visible = ext
		var prim: bool = m.has_method("is_primitive") and m.is_primitive()
		_card_of(_card_material).visible = ext or prim
		_card_of(_card_prim).visible = prim
		if prim:
			_prim_color.color = m.prim_color
		if _ball:
			_ball.rotation_deg = m.model_rotation
		var man: bool = m.is_mannequin()
		_card_of(_card_pose).visible = man
		_toggles["man_style"]["human"].visible = man and (String(m.mannequin.get("style", "")) == "human" or m.has_meta(&"_old_figure"))
		if man and String(m.mannequin.get("style", "")) == "human":
			m.set_meta(&"_old_figure", true)   # se puede volver a ella en esta sesión
		_person.visible = _person.sync_model(m)
		_sync_addons(m)
		_card_of(_card_joint).visible = man
		if man:
			# gizmo del lienzo ↔ panel: el punto elegido en el lienzo se elige aquí
			if m.has_signal("pose_joint_selected") and not m.pose_joint_selected.is_connected(_on_pose_joint_selected):
				m.pose_joint_selected.connect(_on_pose_joint_selected)
			var j := String(_opt_joint.get_item_metadata(_opt_joint.selected))
			var jr: Vector3 = load("res://script_gdscript/shapes/mannequin3d.gd").joint_rot(m.mannequin, j)
			_joint_nums["X"].set_value_silent(jr.x)
			_joint_nums["Y"].set_value_silent(jr.y)
			_joint_nums["Z"].set_value_silent(jr.z)
			_man_nums["build"].set_value_silent(float(m.mannequin.get("build", 1.0)))
			_man_nums["head"].set_value_silent(float(m.mannequin.get("head", 1.0)))
		var lp := String(m.light_preset)
		for i in _opt_light.item_count:
			if String(_opt_light.get_item_metadata(i)) == lp:
				_opt_light.select(i)
		_chk_ground.set_pressed_no_signal(bool(m.ground_shadow))
		_light_color.color = m.light_color
		for c in _rows.get("ground_shadow_strength", []):
			(c as Control).visible = bool(m.ground_shadow)
		var has_src: bool = ext and m.source_2d() != null
		_btn_edit.visible = has_src
		_btn_release.visible = has_src
		_btn_edit.set_pressed_no_signal(m.editing_source)
		_btn_edit.text = tr("Terminar edición") if m.editing_source else tr("Editar forma")
		if has_src:
			_rebuild_colors(m)
		else:
			_card_of(_card_colors).visible = false
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
	if _icon_title:
		_icon_title.texture = ProUIStyle.icon("res://icon/UI/cube.svg", ProUIStyle.col("ICON_PRIMARY"), TPS.icon_px(16))
	for hb in _fold_btns:
		var fb: Button = hb
		if ProUIStyle.is_styled(fb, "fold"):
			continue
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			fb.add_theme_color_override(k, ProUIStyle.col("PANEL_TEXT"))
		for st in ["normal", "hover", "pressed", "focus"]:
			fb.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		ProUIStyle.mark_styled(fb, "fold")
	if _ball:
		_ball.accent = ProUIStyle.col("ACCENT")
		_ball.line = ProUIStyle.col("PANEL_TEXT")
		_ball.surface = ProUIStyle.col("INPUT_BG")
		_ball.border = ProUIStyle.col("BORDER")
		_ball.queue_redraw()
	TPS.style_muted(_hint)
	for l in _labels:
		TPS.style_text(l)
	for l in _sections:
		TPS.style_section_label(l)
	for pc in _cards:
		TPS.style_card(pc)
	for b in _actions:
		if is_instance_valid(b):
			TPS.style_action(b)
	for t in _tiles:
		if is_instance_valid(t):
			if not TPS.style_action(t, "") and t.get_meta(&"_tile_box", false) == t.get_theme_stylebox("normal"):
				continue
			var tip := TPS.icon_px(18)
			t.icon = ProUIStyle.icon(String(t.get_meta("tps_icon")), ProUIStyle.col("ICON_PRIMARY"), tip)
			t.custom_minimum_size.y = tip + 26
			for st in ["normal", "hover", "pressed", "disabled"]:
				var sb := t.get_theme_stylebox(st).duplicate() as StyleBoxFlat
				if sb:
					sb.content_margin_left = 2
					sb.content_margin_right = 2
					sb.content_margin_top = 5
					sb.content_margin_bottom = 3
					t.add_theme_stylebox_override(st, sb)
			t.set_meta(&"_tile_box", t.get_theme_stylebox("normal"))
			ProUIStyle.mark_styled(t, "action%s%d" % [String(t.get_meta("tps_icon")), TPS.icon_px(14)])
	if is_instance_valid(_btn_edit) and _btn_edit.button_pressed:
		TPS.style_toggle(_btn_edit, true)
	for prop in _toggles:
		for k in _toggles[prop]:
			var b: Button = _toggles[prop][k]
			TPS.style_toggle(b, b.button_pressed)
			if prop == "extrude_material":
				# las esferas con sus colores reales (el estilo las teñía de negro)
				for ck in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color", "icon_disabled_color"]:
					b.add_theme_color_override(ck, Color.WHITE)
			if _icon_buttons.has(b):
				b.icon = ProUIStyle.icon(_icon_buttons[b], ProUIStyle.col("PANEL_TEXT") if b.button_pressed else ProUIStyle.col("TEXT_SECONDARY"), TPS.icon_px(14))
