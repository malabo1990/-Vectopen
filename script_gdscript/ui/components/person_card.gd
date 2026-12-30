# =============================================================================
# RUTA: res://script_gdscript/ui/components/person_card.gd
# Tarjeta «Persona» del panel 3D: cuerpo, cara, gesto y manos del maniquí
# (person3d.gd), al azar y de fábrica. Un cambio, un deshacer. Las listas de
# ajustes se crean la primera vez que hacen falta.
# =============================================================================
extends PanelContainer

const Person = preload("res://script_gdscript/shapes/person3d.gd")
const TPS = preload("res://script_gdscript/ui/components/tool_panel_style.gd")
const NF = preload("res://script_gdscript/ui/components/numeric_field.gd")
const TABS := [["body", "Cuerpo"], ["face", "Cara"], ["mood", "Gesto"], ["hand", "Manos"]]
const NAMES := {
	"height": "Altura", "leg_len": "Largo de piernas", "arm_len": "Largo de brazos", "torso_len": "Largo del torso",
	"weight": "Volumen", "belly": "Abdomen", "hips": "Cadera", "chest": "Tórax", "shoulders": "Hombros", "arms": "Grosor de brazos",
	"legs": "Grosor de piernas", "neck": "Cuello", "bust": "Pecho",
	"face_w": "Anchura", "jaw": "Mandíbula", "chin": "Mentón", "cheeks": "Mejillas", "eye_dist": "Separación de ojos", "brow": "Entrecejo",
	"nose_w": "Ancho de la nariz", "nose_len": "Largo de la nariz", "nose_up": "Punta de la nariz", "mouth_w": "Ancho de la boca",
	"lips": "Labios", "ears": "Orejas",
	"smile": "Sonrisa", "teeth": "Enseñar dientes", "open": "Boca abierta", "kiss": "Beso", "sad": "Tristeza", "angry": "Enfado",
	"brows": "Cejas arriba", "blink": "Ojos cerrados", "wide": "Ojos muy abiertos",
	"hand_l": "Mano izquierda", "hand_r": "Mano derecha",
}

var _m: Node = null
var _tab := "body"
var _title: Label
var _tab_btns := {}
var _grid: GridContainer
var _nums := {}
var _labels: Array = []
var _actions: Array = []
var _before := {}

func _ready() -> void:
	name = "PersonCard"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS   # todos sus textos son claves
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	add_child(box)
	_title = _label(box, "Persona", 12)
	var tabs := HBoxContainer.new()
	tabs.name = "PersonTabs"
	tabs.add_theme_constant_override("separation", 3)
	box.add_child(tabs)
	for tb in TABS:
		var k: String = tb[0]
		var b := _button(tabs, "Person_" + k, String(tb[1]), "", func() -> void:
			_tab = k
			_fill()
			sync_model(_m))
		_actions.erase(b)
		b.toggle_mode = true
		_tab_btns[k] = b
	_grid = GridContainer.new()
	_grid.name = "PersonGrid"
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 3)
	box.add_child(_grid)
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	box.add_child(tools)
	_button(tools, "PersonRandom", "Al azar", "Otra persona (solo lo de esta pestaña)", _random)
	_button(tools, "PersonReset", "De fábrica", "Pone a cero lo de esta pestaña", func() -> void:
		var s := _values()
		for k in _keys(_tab):
			s.erase(k)
		put(_m, s)
		sync_model(_m))

func _label(parent: Control, text: String, px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	parent.add_child(l)
	_labels.append(l)
	return l

func _button(parent: Control, id: String, text: String, tip: String, fn: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 24
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(fn)
	parent.add_child(b)
	_actions.append(b)
	return b

static func _keys(tab: String) -> Array:
	if tab == "hand":
		return ["hand_l", "hand_r"]
	return Person.sliders().filter(func(s: Array) -> bool: return s[1] == tab).map(func(s: Array) -> String: return s[0])

## Los ajustes de la pestaña abierta.
func _fill() -> void:
	for c in _grid.get_children():
		_labels.erase(c)
		_grid.remove_child(c)
		c.queue_free()
	_nums.clear()
	for k: String in _keys(_tab):
		var l := _label(_grid, NAMES.get(k, k), 11)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL     # rótulos largos (portugués)
		l.clip_text = true
		l.tooltip_text = l.text
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		var n := NF.new("", "%", 0.0 if _tab in ["mood", "hand"] else -100.0, 100.0, 1.0)
		n.name = "Person_" + k
		n.decimals = 0
		n.value_changed.connect(func(v: float) -> void: _change(k, v, not n.get("_is_dragging")))
		n.drag_ended.connect(func() -> void: _change(k, n.value, true))
		_grid.add_child(n)
		n.custom_minimum_size = Vector2(108, 22)     # después: el campo pone el suyo al entrar
		n.size_flags_horizontal = Control.SIZE_FILL
		_nums[k] = n

func _ok() -> bool:
	return is_instance_valid(_m) and _m.is_mannequin()

func _values() -> Dictionary:
	return (_m.mannequin.get("gnm", {}) as Dictionary).duplicate() if _ok() else {}

func _change(k: String, v: float, commit: bool) -> void:
	if not _ok():
		return
	if _before.is_empty():
		_before = (_m.mannequin as Dictionary).duplicate(true)
	var s := _values()
	s[k] = v / 100.0
	put(_m, s, commit, _before)
	if commit:
		_before = {}

## Pone la persona `values` en el maniquí `m`. `before`: sus datos de antes del
## arrastre (deshacer).
static func put(m: Node, values: Dictionary, undoable := true, before := {}) -> void:
	var old: Dictionary = before if not before.is_empty() else (m.mannequin as Dictionary).duplicate(true)
	var now := Person.with_person(m.mannequin, values)
	if now != m.mannequin:
		m.set_mannequin(now)
	var t := Engine.get_main_loop() as SceneTree
	t.call_group(&"vectopen_panel_3d", &"_sync_soon")
	if not undoable or old == now:
		return
	var hm := t.root.get_node_or_null("HistoryManager")
	if hm:
		hm.register_action("Persona 3D")
		hm.add_do(func() -> void:
			if is_instance_valid(m):
				m.set_mannequin(now))
		hm.add_undo(func() -> void:
			if is_instance_valid(m):
				m.set_mannequin(old))
		hm.commit()

func _random() -> void:
	var s := _values()
	var r := RandomNumberGenerator.new()
	r.randomize()
	for k: String in _keys(_tab):
		match _tab:
			"body": s[k] = clampf(r.randfn(0.0, 0.33), -0.9, 0.9)
			"face": s[k] = clampf(r.randfn(0.0, 0.5), -1.0, 1.0)
			"hand": s[k] = r.randf()
			_: s[k] = 0.0
	if _tab == "mood":     # un gesto principal y, a veces, otro suave
		var ks := _keys("mood")
		s[ks[r.randi() % ks.size()]] = r.randf_range(0.6, 1.0)
		s[ks[r.randi() % ks.size()]] = r.randf_range(0.0, 0.5)
	put(_m, s)
	sync_model(_m)

## Lo llama el panel 3D al cambiar la selección. Solo se ve con una persona.
func sync_model(m: Node) -> bool:
	_m = m
	if not _ok() or not Person.is_person(m.mannequin):
		return false
	if _nums.is_empty():
		_fill()     # aquí y no antes: lee el modelo
	var s := _values()
	for k in _nums:
		if not (_nums[k] as NF).get("_is_dragging"):
			(_nums[k] as NF).set_value_silent(float(s.get(k, Person.HAND_REST if String(k).begins_with("hand_") else 0.0)) * 100.0)
	_restyle()
	return true

func _restyle() -> void:
	TPS.style_card(self)
	for l in _labels:
		if is_instance_valid(l):
			TPS.style_text(l)
	TPS.style_section_label(_title)
	for b in _actions:
		TPS.style_action(b)
	for k in _tab_btns:
		(_tab_btns[k] as Button).set_pressed_no_signal(k == _tab)
		TPS.style_toggle(_tab_btns[k], k == _tab)
