# =============================================================================
# RUTA: res://script_gdscript/ui/mask_picker.gd
# SELECTOR RÁPIDO DE MÁSCARA (0.2.6), desde Capas: botón de máscara de la
# fila o clic derecho en un elemento con hijos. Tres fichas grandes:
#   Relleno · Trazo · Relleno y trazo   (teclas 1 2 3)
# más «Quitar máscara» y «Más opciones…» (el menú de la capa). Los modos que
# el objeto no admite (sin trazo, o un pincel sin relleno) salen apagados.
# =============================================================================
extends PopupPanel

const MM = preload("res://script_gdscript/shapes/mask_mode.gd")
const ICONS := {
	"fill": "res://icon/UI/menu/mask_by_fill.svg",
	"stroke": "res://icon/UI/menu/mask_by_stroke.svg",
	"both": "res://icon/UI/menu/mask_by_both.svg",
}
const LABELS := {"fill": "Relleno", "stroke": "Trazo", "both": "Relleno y trazo"}
const TIPS := {
	"fill": "Recorta con el área de la figura (su trazo no recorta)",
	"stroke": "Recorta con la línea del trazo, con su grosor",
	"both": "Recorta con el área y el trazo",
}

## Se llama con el modo elegido ("" = quitar).
var on_pick: Callable
## Se llama con «Más opciones…» (abre el menú normal de la capa).
var on_more: Callable
var target: Node
var tiles := {}

static func open(host: Node, node: Node, screen_pos: Vector2, pick: Callable, more: Callable = Callable()) -> PopupPanel:
	var old := host.get_tree().root.get_node_or_null("MaskPicker")
	if old:
		old.queue_free()
	var p: PopupPanel = load("res://script_gdscript/ui/mask_picker.gd").new()
	p.name = "MaskPicker"
	p.set("target", node)
	p.set("on_pick", pick)
	p.set("on_more", more)
	host.get_tree().root.add_child(p)
	p.call("_build")
	p.reset_size()
	var scr := DisplayServer.window_get_size()
	var sz: Vector2 = p.get_contents_minimum_size()
	var at := Vector2(clampf(screen_pos.x, 4.0, scr.x - sz.x - 8.0), clampf(screen_pos.y, 4.0, scr.y - sz.y - 8.0))
	p.popup(Rect2i(Vector2i(at), Vector2i(sz)))
	return p

func _build() -> void:
	var bg := ProUIStyle.col("PANEL_BG")
	add_theme_stylebox_override("panel", ProUIStyle.flat(bg, 10, ProUIStyle.col("BORDER"), 10, 10))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	var head := Label.new()
	head.text = tr("Máscara de recorte")
	head.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	head.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	v.add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var cur := MM.mode_of(target)
	var ok: Array = MM.allowed(target)
	var i := 0
	for kind in MM.MODES:
		i += 1
		row.add_child(_tile(kind, i, kind == cur, kind in ok))
	var has_kids := false
	for c in target.get_children():
		if c is CanvasItem and not String(c.name).begins_with("_") and not c.has_meta(&"_vectopen_internal") and c.name != "StrokeRender":
			has_kids = true
			break
	if not has_kids:
		var hint := Label.new()
		hint.text = tr("Arrastra capas dentro de este elemento (en Capas) para recortarlas.")
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size.x = 260
		hint.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE_SMALL)
		hint.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
		v.add_child(hint)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	v.add_child(foot)
	if cur != "":
		foot.add_child(_link("Quitar máscara", func() -> void: _pick("")))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	if on_more.is_valid():
		foot.add_child(_link("Más opciones…", func() -> void:
			hide()
			on_more.call()
			queue_free()))

func _tile(kind: String, key: int, active: bool, enabled: bool) -> Button:
	var b := Button.new()
	b.name = "Mask_" + kind
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(88, 78)
	b.disabled = not enabled
	if enabled:
		b.tooltip_text = "%s  (%d)" % [tr(TIPS[kind]), key]
	elif MM.is_brush(target):
		b.tooltip_text = tr("Un trazo de pincel no tiene relleno: recorta con su línea")
	else:
		b.tooltip_text = tr("Este objeto no tiene trazo")
	var acc := ProUIStyle.col("ACCENT")
	var surf := ProUIStyle.col("PANEL_SURFACE")
	var brd := acc if active else ProUIStyle.col("BORDER")
	var base := surf.lerp(acc, 0.14) if active else surf
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(base, 8, brd, 6, 6))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(base.lerp(acc, 0.10), 8, acc, 6, 6))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(base.lerp(acc, 0.22), 8, acc, 6, 6))
	b.add_theme_stylebox_override("disabled", ProUIStyle.flat(surf, 8, ProUIStyle.col("BORDER"), 6, 6))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var col := ProUIStyle.col("PANEL_TEXT")
	var dim := ProUIStyle.col("TEXT_SECONDARY")
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := TextureRect.new()
	ic.texture = ProUIStyle.icon(ICONS[kind], (acc if active else col) if enabled else dim.darkened(0.2), 28)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	ic.custom_minimum_size = Vector2(28, 28)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not enabled:
		ic.modulate.a = 0.45
	box.add_child(ic)
	var l := Label.new()
	l.text = tr(LABELS[kind])
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	l.add_theme_color_override("font_color", (col if enabled else dim) if not active else acc.lightened(0.15) if acc.get_luminance() < 0.5 else acc)
	if not enabled:
		l.modulate.a = 0.6
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	b.add_child(box)
	if enabled:
		b.pressed.connect(func() -> void: _pick(kind))
	tiles[kind] = b
	return b

func _link(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = tr(text)
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", ProUIStyle.FONT_SIZE)
	b.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	b.add_theme_color_override("font_hover_color", ProUIStyle.col("PANEL_TEXT"))
	b.add_theme_stylebox_override("hover", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 5, Color(0, 0, 0, 0), 6, 2))
	b.add_theme_stylebox_override("normal", ProUIStyle.flat(Color(0, 0, 0, 0), 5, Color(0, 0, 0, 0), 6, 2))
	b.add_theme_stylebox_override("pressed", ProUIStyle.flat(ProUIStyle.col("BUTTON_HOVER"), 5, Color(0, 0, 0, 0), 6, 2))
	b.pressed.connect(cb)
	return b

func _pick(kind: String) -> void:
	hide()
	if on_pick.is_valid():
		on_pick.call(kind)
	queue_free()

func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var k := (e as InputEventKey).keycode
		var idx := [KEY_1, KEY_2, KEY_3].find(k)
		if idx >= 0 and is_instance_valid(tiles.get(MM.MODES[idx])) and not tiles[MM.MODES[idx]].disabled:
			_pick(MM.MODES[idx])
			set_input_as_handled()

func _ready() -> void:
	popup_hide.connect(func() -> void:
		if is_inside_tree():
			queue_free.call_deferred())
