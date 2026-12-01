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
	"ground_shadow_strength": ["Intensidad sombra", 0.0, 100.0, 1.0, "%", 0],
}
const MATERIALS := [["glossy", "Brillante"], ["matte", "Mate"], ["plastic", "Plástico"], ["metal", "Metal"]]
const BEVELS := [["round", "Redondo"], ["flat", "Plano"], ["none", "Ninguno"]]
## vistas rápidas: [nombre, giro X, Y, Z]
const VIEWS := [["Frente", 0, 0, 0], ["Iso", -30, 40, 0], ["Arriba", -70, 0, 0], ["Lado", 0, 75, 0]]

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
var _live_orig := {}

func _ready() -> void:
	name = "model3d"
	custom_minimum_size = Vector2(290, 0)
	_build()
	var ic := get_node_or_null("/root/InspectorCore")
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
	if tm and tm.has_signal("theme_changed"):
		tm.theme_changed.connect(func(_m) -> void: _apply_theme())
	visibility_changed.connect(func() -> void:
		if visible:
			sync())
	_apply_theme()
	sync()

# ── construcción ─────────────────────────────────────────────────────────────
func _build() -> void:
	var m := MarginContainer.new()
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(k, 8)
	add_child(m)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	m.add_child(outer)
	_title = Label.new()
	_title.text = tr("3D")
	outer.add_child(_title)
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
	_btn_extrude = _action(conv, "Extruir", "Convierte lo seleccionado en 3D con volumen (profundidad y bisel)", func() -> void: _convert("extrude"))
	_btn_extrude.name = "ConvertExtrude"
	_btn_revolve = _action(conv, "Revolución", "Gira el perfil seleccionado alrededor de un eje vertical (jarrones, copas, botellas)", func() -> void: _convert("revolve"))
	_btn_revolve.name = "ConvertRevolve"
	var imp := _action(_empty, "Importar modelo (.glb / .gltf)…", "Coloca un modelo 3D de Blender u otro programa", func() -> void:
		var im := get_node_or_null("/root/ImportExportManager")
		if im and im.has_method("import_3d_model"):
			im.import_3d_model())
	imp.name = "Import3D"
	# con modelo
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.add_theme_constant_override("separation", 4)
	outer.add_child(_body)
	var tipo := _card(_body, "Tipo")
	_toggle_row(tipo, "mode3d", [["extrude", "Extruir"], ["revolve", "Revolución"]])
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
	gr.add_theme_constant_override("separation", 4)
	rot.add_child(gr)
	for k in ["model_rotation_x", "model_rotation_y", "model_rotation_z"]:
		var nf := _make_num(k)
		nf.custom_minimum_size = Vector2(60, 22)
		gr.add_child(nf)
	var views := HBoxContainer.new()
	views.add_theme_constant_override("separation", 4)
	rot.add_child(views)
	for v in VIEWS:
		var vb := _action(views, String(v[0]), "Vista: %s" % tr(String(v[0])), func() -> void:
			_apply_rotation(Vector3(float(v[1]), float(v[2]), float(v[3]))))
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.custom_minimum_size.y = 22
	_card_colors = _card(_body, "Colores")
	_colors_box = VBoxContainer.new()
	_colors_box.name = "Colors"
	_colors_box.add_theme_constant_override("separation", 3)
	_card_colors.add_child(_colors_box)
	_card_material = _card(_body, "Material")
	_toggle_row(_card_material, "extrude_material", MATERIALS)
	var luz := _card(_body, "Luz y sombra")
	var gl := _grid(luz)
	var ll := Label.new()
	ll.text = tr("Luz")
	ll.custom_minimum_size.x = LABEL_W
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
	_num_row(gl, "light_energy")
	var gs := Label.new()
	gs.text = tr("Sombra proyectada")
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
	_btn_edit = _action(acts, "Editar forma", "Muestra el dibujo 2D encima (de frente): edita nodos, colores o degradados con cualquier herramienta y el 3D se actualiza en vivo", _toggle_edit)
	_btn_edit.name = "EditShape"
	_btn_edit.toggle_mode = true
	_btn_release = _action(acts, "Volver a 2D", "Quita el 3D y devuelve el dibujo original, intacto", func() -> void:
		var api = _api()
		var mm := model()
		if api and mm:
			api.release_3d(mm))
	_btn_release.name = "Release2D"
	var btn_exp := _action(acts, "Exportar…", "Exportar el modelo a GLB u OBJ", func() -> void:
		ContextMenuActions.execute("export_3d", self))
	btn_exp.name = "Export3D"

func _card(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.name = "Card_" + title.replace(" ", "_")
	parent.add_child(pc)
	_cards.append(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pc.add_child(v)
	var l := Label.new()
	l.text = tr(title)
	v.add_child(l)
	_sections.append(l)
	return v

func _grid(parent: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 4)
	parent.add_child(g)
	return g

func _action(parent: Control, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = tr(text)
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
		"model_rotation_x": return m.model_rotation.x
		"model_rotation_y": return m.model_rotation.y
		"model_rotation_z": return m.model_rotation.z
	return m.get(prop) if prop in m else null

func _set_raw(m: Node, prop: String, v) -> void:
	match prop:
		"model_rotation_x": m.model_rotation = Vector3(float(v), m.model_rotation.y, m.model_rotation.z)
		"model_rotation_y": m.model_rotation = Vector3(m.model_rotation.x, float(v), m.model_rotation.z)
		"model_rotation_z": m.model_rotation = Vector3(m.model_rotation.x, m.model_rotation.y, float(v))
		_: m.set(prop, v)

## Arrastrando un número: en vivo, sin historial.
func _preview(prop: String, v) -> void:
	var m := model()
	if m == null or _syncing:
		return
	if not _live_orig.has(prop) or _live_orig[prop][0] != m.get_instance_id():
		_live_orig[prop] = [m.get_instance_id(), _prop_of(m, prop)]
	_set_raw(m, prop, v)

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

func _apply_rotation(r: Vector3) -> void:
	var m := model()
	if m == null:
		return
	var before: Vector3 = m.model_rotation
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
	_card_colors.get_parent().visible = count > 0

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
	var ic = _ic()
	var nsel: int = ic.selection().size() if ic else 0
	_btn_extrude.disabled = nsel == 0
	_btn_revolve.disabled = nsel == 0
	if m == null:
		_hint.text = tr("Selecciona una figura, un trazado o un grupo y pulsa «Extruir» o «Revolución». El dibujo original se conserva: puedes editarlo después.") if nsel == 0 else tr("Convierte lo seleccionado en 3D:")
	elif m.editing_source:
		_hint.text = tr("Editando la forma: usa cualquier herramienta sobre el dibujo; el 3D se actualiza en vivo. Pulsa «Editar forma» otra vez para terminar.")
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
			(c as Control).get_parent().get_parent().visible = ext
		_card_shape.get_parent().visible = ext
		_card_material.get_parent().visible = ext
		var lp := String(m.light_preset)
		for i in _opt_light.item_count:
			if String(_opt_light.get_item_metadata(i)) == lp:
				_opt_light.select(i)
		_chk_ground.set_pressed_no_signal(bool(m.ground_shadow))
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
			_card_colors.get_parent().visible = false
	_syncing = false
	_apply_theme()

func _apply_theme() -> void:
	TPS.apply_frame(self)
	TPS.style_title(_title)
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
	if is_instance_valid(_btn_edit) and _btn_edit.button_pressed:
		TPS.style_toggle(_btn_edit, true)
	for prop in _toggles:
		for k in _toggles[prop]:
			var b: Button = _toggles[prop][k]
			TPS.style_toggle(b, b.button_pressed)
