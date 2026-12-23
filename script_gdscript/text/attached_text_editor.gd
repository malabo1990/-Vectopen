# =============================================================================
# RUTA: res://script_gdscript/text/attached_text_editor.gd
# EDITOR DE TEXTO COLOCADO: escribir el texto que va sobre un trazado o dentro
# de una forma. Doble clic o Intro sobre él: se abre un campo junto al objeto y
# el dibujo cambia EN VIVO mientras se escribe.
#   Intro o clic fuera: terminar · Mayús+Intro: otra línea (solo dentro de una
#   forma) · Esc: dejarlo como estaba. Todo es UN paso del historial.
# Vale para los tres casos: texto enlazado a un trazado (brush_ref: se edita el
# texto original, oculto), texto en trazado propio de una figura y texto fluido.
# (2026-12-23: antes el doble clic abría los nodos y no se podía editar.)
# =============================================================================
extends PanelContainer

const TOP = preload("res://script_gdscript/text/text_on_path.gd")
const TIS = preload("res://script_gdscript/text/text_in_shape.gd")
const TextCoreRef = preload("res://script_gdscript/text/text_core.gd")
const ObjectBrushRef = preload("res://script_gdscript/shapes/object_brush.gd")
const HandleUndoRef = preload("res://script_gdscript/tools/move/handle_undo.gd")
const TPH = preload("res://script_gdscript/tools/move/text_path_handles.gd")
const LAYER_NAME := "AttachedTextEditorLayer"
const WIDTH := 300.0

var host: Node2D
var kind := ""            # "linked" | "path" | "area"
var edit: TextEdit
var _source: Node2D       # texto original (solo «linked»)
var _before = null
var _original := ""
var _done := false

static func kind_of(n) -> String:
	if not is_instance_valid(n) or not (n is Node2D):
		return ""
	if n is Line2D and n.has_meta("brush_ref"):
		return "linked" if source_of(n) != null else ""
	if TOP.is_path_text(n):
		return "path"
	return "area" if TIS.is_area_text(n) else ""

static func source_of(n: Node) -> Node2D:
	var t := Engine.get_main_loop() as SceneTree
	var ic := t.root.get_node_or_null("InspectorCore") if t else null
	return ic.path_text_source(n) as Node2D if ic else null

## Texto enlazado a la guía `n` (Bézier, pincel, polígono…), o null.
static func linked_to(n) -> Line2D:
	if not is_instance_valid(n) or not (n is Node2D) or n.get_parent() == null:
		return null
	for s in n.get_parent().get_children():
		if s is Line2D and s != n and s.visible and s.has_meta("brush_ref") \
				and s.get_parent().get_node_or_null(NodePath(String((s.get_meta("brush_ref") as Dictionary).get("path", "")))) == n \
				and kind_of(s) != "":
			return s
	return null

## Lo que se edita con `n` elegido: su propio texto o el que va sobre él.
static func editable_of(n) -> Node2D:
	return n as Node2D if kind_of(n) != "" else linked_to(n)

## Objeto cuyo texto se edita al hacer doble clic en `hit` (punto `gm`): el
## propio `hit`, o el texto que lleva encima si se toca junto a sus letras (con
## un trazo grueso es fácil tocar el trazo). Lejos de ellas, sus nodos.
static func target_for(hit: Node2D, selected: Array, gm: Vector2 = Vector2.INF) -> Node2D:
	if kind_of(hit) != "":
		return hit
	var l := linked_to(hit)
	if l == null or (selected.size() == 1 and selected[0] == l) or not gm.is_finite():
		return l
	var lay: Dictionary = TPH.layout(l)
	if lay.is_empty():
		return l
	var s: float = TPH.project(l, gm)
	var ax: PackedVector2Array = TPH._axis(l)[0]
	var on: Vector2 = l.to_global(TPH._at(ax, TPH._cum(ax), s)[0])
	var k := l.get_global_transform().get_scale().x
	var reach := (l.width + ((hit as Line2D).width * 0.5 if hit is Line2D else 4.0)) * k
	var sp: Vector2 = lay["span"]
	return l if s >= sp.x - l.width and s <= sp.y + l.width and on.distance_to(gm) <= reach else null

static func current() -> Control:
	var t := Engine.get_main_loop() as SceneTree
	var ly := t.root.get_node_or_null(LAYER_NAME) if t else null
	return ly.get_node_or_null("AttachedTextEditor") as Control if ly else null

static func open_for(n: Node2D) -> bool:
	var k := kind_of(n)
	if k == "path":   # sistema antiguo → texto enlazado: mismos tiradores para todos
		var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
		var nl: Node2D = CMA.text_on_single(n)
		if nl != null:
			n = nl
			k = "linked"
	if k == "" or not n.is_inside_tree():
		return false
	var old := current()
	if old:
		old.finish(true)
	var root := n.get_tree().root
	var ly := root.get_node_or_null(LAYER_NAME) as CanvasLayer
	if ly == null:
		ly = CanvasLayer.new()
		ly.name = LAYER_NAME
		ly.layer = 90
		root.add_child(ly)
	var ed: PanelContainer = (load("res://script_gdscript/text/attached_text_editor.gd") as GDScript).new()
	ed.name = "AttachedTextEditor"
	ed.host = n
	ed.kind = k
	ly.add_child(ed)
	return true

func _ready() -> void:
	if kind == "linked":
		_source = source_of(host)
		_before = TextCoreRef.capture_text_state(_source)
		_original = String(_source.get_meta("text", ""))
	else:
		_before = HandleUndoRef.snapshot([host], [_meta()])
		_original = String((TOP.params(host) if kind == "path" else TIS.params(host)).get("text", ""))
	var sb := ProUIStyle.flat(ProUIStyle.col("PANEL_BG"), 8, ProUIStyle.col("BORDER"), 10, 8)
	sb.shadow_color = Color(0, 0, 0, 0.28 if ProUIStyle.is_dark() else 0.12)
	sb.shadow_size = 12
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size.x = WIDTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var title := Label.new()
	title.text = tr("Texto dentro de la forma") if kind == "area" else tr("Texto en trazado")
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	box.add_child(title)
	edit = TextEdit.new()
	edit.name = "Edit"
	edit.text = _original
	edit.accessibility_name = title.text
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.scroll_fit_content_height = kind != "area"
	edit.custom_minimum_size = Vector2(WIDTH - 20, 96 if kind == "area" else 34)
	edit.add_theme_font_size_override("font_size", 14)
	edit.add_theme_color_override("font_color", ProUIStyle.col("PANEL_TEXT"))
	edit.add_theme_color_override("caret_color", ProUIStyle.col("PANEL_TEXT"))
	var es := ProUIStyle.flat(ProUIStyle.col("PANEL_SURFACE"), 6, ProUIStyle.col("BORDER"), 8, 6)
	edit.add_theme_stylebox_override("normal", es)
	edit.add_theme_stylebox_override("focus", es)
	box.add_child(edit)
	var hint := Label.new()
	hint.text = tr("Intro: terminar  ·  Mayús+Intro: otra línea  ·  Esc: cancelar") if kind == "area" else tr("Intro: terminar  ·  Esc: cancelar")
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", ProUIStyle.col("TEXT_SECONDARY"))
	box.add_child(hint)
	edit.text_changed.connect(_on_text_changed)
	edit.gui_input.connect(_on_edit_input)
	host.tree_exiting.connect(func() -> void: finish(true))
	_place()
	edit.grab_focus()
	edit.select_all()

func _meta() -> String:
	return TOP.META if kind == "path" else TIS.META

func _process(_d: float) -> void:
	_place()   # sigue al objeto si se mueve la vista

## Debajo del objeto (o encima si no cabe), sin salirse de la ventana.
func _place() -> void:
	if not is_instance_valid(host) or not host.is_inside_tree():
		return
	var pts := PackedVector2Array()
	if kind == "area":
		pts = TIS.shape_polygon(host)
	elif kind == "path":
		pts = TOP.path_points(host)
	else:
		pts = (host as Line2D).points
	if pts.is_empty():
		pts.append(Vector2.ZERO)
	var xf := host.get_viewport().get_canvas_transform() * host.get_global_transform()
	var r := Rect2(xf * pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(xf * p)
	r = r.grow((host as Line2D).width * xf.get_scale().x if kind == "linked" else 8.0)
	var vp := host.get_viewport().get_visible_rect().size
	var p := Vector2(r.get_center().x - size.x * 0.5, r.end.y + 14.0)
	if p.y + size.y > vp.y - 8.0:
		p.y = r.position.y - size.y - 14.0
	position = p.clamp(Vector2(8, 8), (vp - size - Vector2(8, 8)).max(Vector2(8, 8))).round()

func _on_text_changed() -> void:
	if kind != "area" and "\n" in edit.text:   # pegado con saltos: en un trazado va seguido
		var c := edit.get_caret_column()
		var before_len := 0
		for i in edit.get_caret_line():
			before_len += edit.get_line(i).length() + 1
		edit.text = edit.text.replace("\r", "").replace("\n", " ")
		edit.set_caret_column(before_len + c)
	_show(edit.text)

func _show(t: String) -> void:
	if not is_instance_valid(host):
		return
	match kind:
		"linked":
			var ic := get_node("/root/InspectorCore")
			ic._write(_source, "text", t)
			if ObjectBrushRef.refresh_ref(host as Line2D):
				host.queue_redraw()
		"path":
			TOP.attach(host, t)
		"area":
			TIS.attach(host, t)

func _on_edit_input(e: InputEvent) -> void:
	if not (e is InputEventKey) or not e.pressed:
		return
	if e.keycode == KEY_ESCAPE:
		edit.accept_event()
		finish(false)
	elif e.keycode in [KEY_ENTER, KEY_KP_ENTER] and not (kind == "area" and e.shift_pressed):
		edit.accept_event()
		finish(true)

func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] \
			and not get_global_rect().has_point(e.position):
		finish(true)

## Termina: con `keep` registra UN paso del historial; sin él (o vacío) vuelve
## al texto de antes.
func finish(keep: bool) -> void:
	if _done:
		return
	_done = true
	var cambia := edit.text != _original
	if is_instance_valid(host) and cambia:
		var h := host
		if kind == "linked" and is_instance_valid(_source):
			if keep and edit.text.strip_edges() != "":
				TextCoreRef.register_text_undo(_source, _before, "Editar texto en trazado")
			else:
				TextCoreRef.restore_text_state(_source, _before)
		elif kind != "linked":
			var k := kind
			var again := func() -> void:
				if is_instance_valid(h):
					if k == "path": TOP.sync(h)
					else: TIS.sync(h)
			if keep and edit.text.strip_edges() != "":
				HandleUndoRef.commit("Editar texto en trazado" if k == "path" else "Editar texto dentro de la forma",
					_before, HandleUndoRef.snapshot([h], [_meta()]), again)
			else:
				HandleUndoRef.restore(_before, again)
	var ic := get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("refresh"):
		ic.refresh()
	get_parent().remove_child(self)
	queue_free()
