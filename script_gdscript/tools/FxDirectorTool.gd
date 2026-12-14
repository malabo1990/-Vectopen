# =============================================================================
# RUTA: res://script_gdscript/tools/FxDirectorTool.gd
# DIRECTOR DE EFECTOS (barra ▸ ✦): los efectos se ajustan EN EL LIENZO, sin
# el panel Efectos, como en Illustrator / Affinity:
#   · Sombra: tirador = desplazamiento (arrastrar la sombra); anillo = desenfoque.
#   · Sombra interior: tirador de desplazamiento (dentro).
#   · Contorno: tirador a la derecha = grosor.
#   · Desenfoque: tirador arriba = radio.
#   · Brillo interior: tirador dentro, a la izquierda = tamaño.
#   · Degradado: tirador en círculo = ángulo (Mayús: de 15 en 15).
#   · Bisel y 3D: sol alrededor del objeto = dirección de la luz.
#   · Extrusión: un tirador = profundidad y ángulo a la vez.
# BARRA DE EFECTOS (2026-12-11), blanca, junto al objeto:
#   · Arriba: añadir rápido (sombra, brillo, contorno, desenfoque) y «+» con
#     los 10 efectos.
#   · Una fila por efecto: icono, nombre y valor; ARRASTRAR la fila a los
#     lados cambia su valor principal; clic = ver solo sus tiradores;
#     ojo = activar/pausar; × = quitar.
# Cada arrastre es UN paso de deshacer; Esc lo cancela. Clic en otra figura
# = elegirla.
# =============================================================================
extends ToolBase

const EffectsPanel = preload("res://script_gdscript/ui/panels/effects/effects.gd")
const HIT_PX := 10.0
const FxLight = preload("res://script_gdscript/shapes/fx_light.gd")
const PathFx = preload("res://script_gdscript/shapes/path_fx.gd")
const LayerFx = preload("res://script_gdscript/shapes/layer_fx.gd")
const LineBounds = preload("res://script_gdscript/utils/line_bounds.gd")
const FxIcons = preload("res://script_gdscript/ui/panels/effects/fx_icons.gd")
const CHIPS := [["Drop Shadow", "Añadir sombra"], ["Inner Glow", "Añadir brillo interior"], ["Outline", "Añadir contorno"], ["Blur", "Añadir desenfoque"]]
## Efectos que se pueden añadir desde «+».
const ALL_FX := ["Drop Shadow", "Inner Shadow", "Outline", "Inner Glow", "Blur", "Color Overlay",
	"Gradient Overlay", "Bevel Emboss", "3D", "Extrusion"]
## Nombre corto (por tipo canónico).
const NAMES := {"drop_shadow": "Sombra", "inner_shadow": "Sombra interior", "outline": "Contorno",
	"blur": "Desenfoque", "inner_glow": "Brillo interior", "color_overlay": "Color",
	"gradient_overlay": "Degradado", "bevel_emboss": "Bisel y relieve", "3d": "3D", "extrusion": "Extrusión"}
## Valor principal que se arrastra en la fila: [clave, mín, máx, por píxel, en %].
const MAIN := {"drop_shadow": ["blur", 0.0, 200.0, 0.5, false], "inner_shadow": ["blur", 0.0, 100.0, 0.5, false],
	"outline": ["width", 0.0, 200.0, 0.25, false], "blur": ["radius", 0.0, 100.0, 0.25, false],
	"inner_glow": ["radius", 0.0, 200.0, 0.5, false], "color_overlay": ["opacity", 0.0, 1.0, 0.005, true],
	"gradient_overlay": ["opacity", 0.0, 1.0, 0.005, true], "bevel_emboss": ["size", 0.0, 250.0, 0.5, false],
	"3d": ["radius", 0.0, 200.0, 0.5, false], "extrusion": ["depth", 0.0, 500.0, 0.5, false]}
const BAR_W := 198.0
const ROW_H := 24.0

var _drag := ""             # tirador que se arrastra
var _drag_fx := -1
var _before: Array = []
var _chip_rects: Array = [] # [Rect2 (pantalla), acción]
var _focus := -1            # efecto elegido en la barra (-1 = todos)
var _menu_open := false
var _hover_chip := ""
var _hover_handle := ""
var _scrub_x0 := 0.0
var _scrub_v0 := 0.0
var _scrub_moved := false

func activate() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm and sm.has_method("get_selected") and (sm.get_selected() as Array).is_empty() and is_instance_valid(canvas):
		var prev: Array = canvas.get("selection_before_tool_change") if "selection_before_tool_change" in canvas else []
		if prev.size() == 1 and is_instance_valid(prev[0]) and _usable(prev[0]):
			_select(prev[0])
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("request_tool_panel"):
		ge.emit_safe("request_tool_panel", "")
	if ge and ge.has_signal("selection_changed") and not ge.selection_changed.is_connected(_on_sel):
		ge.selection_changed.connect(_on_sel)
	_redraw()

func deactivate() -> void:
	_drag = ""
	var ge = get_node_or_null("/root/GlobalEvents") if is_inside_tree() else null
	if ge and ge.has_signal("selection_changed") and ge.selection_changed.is_connected(_on_sel):
		ge.selection_changed.disconnect(_on_sel)
	_redraw()

func _on_sel(_a = null) -> void:
	_redraw()

func _redraw() -> void:
	if is_instance_valid(canvas):
		canvas.queue_redraw()
		var ov = canvas.get("_tool_overlay")
		if is_instance_valid(ov):
			ov.queue_redraw()

## TODO objeto del lienzo que tiene efectos: figuras, trazados, texto,
## trazos de pincel, imágenes, grupos y modelos 3D (los mismos que el panel
## Efectos). Antes solo figuras y trazados.
static func _usable(n) -> bool:
	if not (n is Node2D) or not is_instance_valid(n):
		return false
	if String(n.name).begins_with("_") or n.has_meta(&"_vectopen_internal") or "artboard_size" in n:
		return false
	if "effects" in n and n.has_method("get_effect_points"):
		return true
	var st := String(n.get_meta("shape_type", ""))
	if st.begins_with("text") or n is Line2D:
		return true
	if PathFx.is_group(n) or LayerFx.handles(n):   # grupos e imágenes
		return true
	return false

## Efectos del objeto (propiedad o meta, como el inspector).
static func _fx(n: Node) -> Array:
	if "effects" in n and n.get("effects") is Array:
		return n.get("effects")
	return n.get_meta("effects", []) if n.has_meta("effects") else []

## Escribe los efectos por la MISMA vía que el panel Efectos (cada tipo de
## objeto se repinta a su manera: texto y pincel con TextFx, imágenes y
## grupos con layer_fx…).
static func _set_fx(n: Node, fxs: Array) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var ic: Node = tree.root.get_node_or_null("InspectorCore") if tree else null
	if ic and ic.has_method("_write"):
		ic._write(n, "effects", fxs)
	elif "effects" in n:
		n.set("effects", fxs.duplicate(true))
	else:
		n.set_meta("effects", fxs.duplicate(true))
	if n is CanvasItem:
		(n as CanvasItem).queue_redraw()

func _select(n: Node) -> void:
	var sm = get_node_or_null("/root/SelectionManager")
	if sm and sm.has_method("set_selection"):
		sm.set_selection([n])

func target() -> Node2D:
	var sm = get_node_or_null("/root/SelectionManager") if is_inside_tree() else null
	if sm == null or not sm.has_method("get_selected"):
		return null
	var sel: Array = sm.get_selected()
	if sel.size() == 1 and is_instance_valid(sel[0]) and _usable(sel[0]):
		return sel[0]
	return null

## Figura bajo el punto global (la de arriba).
func _pick(gm: Vector2) -> Node2D:
	var mgr := ArtboardManager.find(get_tree()) if is_inside_tree() else null
	for ab in (mgr.all_artboards() if mgr else []):
		if not is_instance_valid(ab) or not (ab as Node2D).visible:
			continue
		var cands: Array = (ab as Node).find_children("*", "", true, false)
		for i in range(cands.size() - 1, -1, -1):
			var n = cands[i]
			if _usable(n) and (n as CanvasItem).is_visible_in_tree():
				var lp := (n as Node2D).to_local(gm)
				var ring: PackedVector2Array = n.get_effect_points() if n.has_method("get_effect_points") else PackedVector2Array()
				if ring.size() >= 3:
					if Geometry2D.is_point_in_polygon(lp, ring):
						return n
				elif _bounds(n).has_point(lp):
					return n
	return null

static func _bounds(n: Node2D) -> Rect2:
	var pts: PackedVector2Array = n.get_effect_points() if n.has_method("get_effect_points") else PackedVector2Array()
	if pts.is_empty():
		var lb := _any_bounds(n, 0)
		return lb if lb.size.length() > 0.5 else Rect2(-20, -20, 40, 40)
	var bb := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		bb = bb.expand(q)
	return bb

## Caja local de cualquier objeto: pincel (sus puntos y grosor), texto (su
## etiqueta), imagen (su textura) o grupo (la unión de sus piezas).
static func _any_bounds(n: Node, depth: int) -> Rect2:
	if n is Line2D:
		return LineBounds.local_rect(n)
	if n is Sprite2D:
		return (n as Sprite2D).get_rect()
	if n is Control:
		return Rect2(Vector2.ZERO, (n as Control).size)
	if n.has_method("get_effect_points"):
		var pts: PackedVector2Array = n.get_effect_points()
		if pts.size() >= 2:
			var bb := Rect2(pts[0], Vector2.ZERO)
			for q in pts:
				bb = bb.expand(q)
			return bb
	var out := Rect2()
	var any := false
	if depth < 6:
		for c in n.get_children():
			if not (c is CanvasItem) or not (c as CanvasItem).visible:
				continue
			if String(c.name).begins_with("_") or c.has_meta(&"_vectopen_internal"):
				continue
			if c is Node2D or c is Control:
				var r := _any_bounds(c, depth + 1)
				if r.size.length() < 0.5:
					continue
				var xf: Transform2D = (c as Node2D).transform if c is Node2D else (c as Control).get_transform()
				r = xf * r
				out = r if not any else out.merge(r)
				any = true
	return out

static func _canon(t: String) -> String:
	return FxLight.canonical(t)

static func _find(fxs: Array, t: String) -> int:
	var ct := _canon(t)
	for i in fxs.size():
		if fxs[i] is Dictionary and _canon(String(fxs[i].get("type", ""))) == ct and bool(fxs[i].get("enabled", true)):
			return i
	return -1

## Índice del efecto `t` activo, respetando el efecto elegido en la barra.
func _find_f(fxs: Array, t: String) -> int:
	var i := _find(fxs, t)
	if _focus >= 0 and i != _focus:
		# con foco: solo el elegido (aunque haya otro del mismo tipo antes)
		if _focus < fxs.size() and fxs[_focus] is Dictionary and _canon(String(fxs[_focus].get("type", ""))) == _canon(t) and bool(fxs[_focus].get("enabled", true)):
			return _focus
		return -1
	return i

## Tiradores {nombre: [pos global, índice del efecto]} de la figura `n`.
func handles(n: Node2D) -> Dictionary:
	var out := {}
	var fxs: Array = _fx(n)
	var bb := _bounds(n)
	var c := bb.get_center()
	var k := _k()
	var i := _find_f(fxs, "Drop Shadow")
	if i >= 0:
		var off := Vector2(float(fxs[i].get("offset_x", 4.0)), float(fxs[i].get("offset_y", 4.0)))
		out["shadow"] = [n.to_global(c + off), i]
		out["shadow_blur"] = [n.to_global(c + off) + Vector2(float(fxs[i].get("blur", 6.0)) * _sx(n) + 16.0 * k, 0), i]
	i = _find_f(fxs, "Inner Shadow")
	if i >= 0:
		var off2 := Vector2(float(fxs[i].get("offset_x", 2.0)), float(fxs[i].get("offset_y", 2.0)))
		out["inner"] = [n.to_global(c + off2 * 3.0), i]
	i = _find_f(fxs, "Outline")
	if i >= 0:
		out["outline"] = [n.to_global(Vector2(bb.end.x + float(fxs[i].get("width", 2.0)), c.y)) + Vector2(10.0 * k, 0), i]
	i = _find_f(fxs, "Blur")
	if i >= 0:
		out["blur"] = [n.to_global(Vector2(c.x, bb.position.y)) - Vector2(0, float(fxs[i].get("radius", 5.0)) * _sx(n) + 18.0 * k), i]
	i = _find_f(fxs, "Inner Glow")
	if i >= 0:
		out["glow"] = [n.to_global(Vector2(bb.position.x + float(fxs[i].get("radius", 8.0)), c.y)), i]
	i = _find_f(fxs, "Gradient Overlay")
	if i >= 0:
		var ga := deg_to_rad(float(fxs[i].get("angle", 0.0)))
		out["grad"] = [n.to_global(c + Vector2(cos(ga), sin(ga)) * minf(bb.size.x, bb.size.y) * 0.4), i]
	var gc := n.to_global(c)
	var ring := _ring(n) + 22.0 * k
	for pair in [["Bevel Emboss", "light"], ["3D", "light3d"]]:
		i = _find_f(fxs, String(pair[0]))
		if i >= 0:
			var az := deg_to_rad(float(fxs[i].get("azimuth", 120.0)))
			out[String(pair[1])] = [gc + Vector2(cos(az), -sin(az)) * (ring + (12.0 * k if pair[1] == "light3d" else 0.0)), i]
	i = _find_f(fxs, "Extrusion")
	if i >= 0:
		var ea := deg_to_rad(float(fxs[i].get("angle", 45.0)))
		var ed := Vector2(cos(ea), sin(ea))
		out["extrude"] = [n.to_global(c + ed * (_half_extent(bb, ed) + float(fxs[i].get("depth", 12.0)))) + n.global_transform.basis_xform(ed).normalized() * 8.0 * k, i]
	return out

## Radio (global) del círculo que rodea la figura.
static func _ring(n: Node2D) -> float:
	var bb := _bounds(n)
	return bb.size.length() * 0.5 * _sx(n)

## Distancia del centro al borde de la caja en la dirección `d` (local).
static func _half_extent(bb: Rect2, d: Vector2) -> float:
	var hx := bb.size.x * 0.5 / maxf(absf(d.x), 0.0001)
	var hy := bb.size.y * 0.5 / maxf(absf(d.y), 0.0001)
	return minf(hx, hy)

func _k() -> float:
	return 1.0 / maxf(canvas.get_canvas_transform().get_scale().x, 0.0001) if is_instance_valid(canvas) else 1.0

static func _sx(n: Node2D) -> float:
	return maxf(n.global_transform.get_scale().x, 0.0001)

func handle_input(event: InputEvent) -> bool:
	var n := target()
	# Esc: cancelar el arrastre (vuelve como estaba, sin paso de deshacer)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if _drag != "" and n:
			_set_fx(n, _before.duplicate(true))
			n.queue_redraw()
			_drag = ""
			_redraw()
			return true
		if _menu_open:
			_menu_open = false
			_redraw()
			return true
	var gui = get_node_or_null("/root/GlobalUI")
	var sp: Vector2 = get_viewport().get_mouse_position()
	if event is InputEventMouse:
		sp = (event as InputEventMouse).position
	# la barra se dibuja en el lienzo: se mira ANTES del aviso «ratón sobre la
	# interfaz» (llega un fotograma tarde al venir de la barra inferior)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and n:
		var act := _chip_at(sp)
		if act != "":
			_bar_action(n, act, sp)
			return true
	if event is InputEventMouse and gui and "is_mouse_over_ui" in gui and gui.is_mouse_over_ui and _drag == "":
		return false
	var gm: Vector2 = canvas.get_canvas_transform().affine_inverse() * sp
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if n:
				var hs := handles(n)
				var best := ""
				var bd := HIT_PX * _k()
				for h in hs:
					var d: float = (hs[h][0] as Vector2).distance_to(gm)
					if d <= bd:
						bd = d
						best = h
				if best != "":
					_drag = best
					_drag_fx = int(hs[best][1])
					_before = _fx(n).duplicate(true)
					return true
			var p := _pick(gm)
			if p and p != n:
				_focus = -1
				_menu_open = false
				_select(p)
				_redraw()
				return true
			return false
		elif _drag != "" and n:
			if _drag == "scrub" and not _scrub_moved:
				# clic sin mover = elegir (o soltar) este efecto
				_focus = -1 if _focus == _drag_fx else _drag_fx
				_drag = ""
				_redraw()
				return true
			_drag = ""
			var after: Array = _fx(n).duplicate(true)
			if after != _before:
				_commit(n, _before, after, "Efecto en el lienzo")
			_redraw()
			return true
	if event is InputEventMouseMotion:
		if _drag == "scrub" and n:
			_scrub(n, sp.x, (event as InputEventMouseMotion).shift_pressed)
			_redraw()
			return true
		if _drag != "" and n:
			_apply_drag(n, gm, (event as InputEventMouseMotion).shift_pressed)
			_redraw()
			return true
		var hc := _chip_at(sp) if n else ""
		var hh := ""
		if n and hc == "":
			var hs2 := handles(n)
			for h in hs2:
				if (hs2[h][0] as Vector2).distance_to(gm) <= HIT_PX * _k():
					hh = h
		if hc != _hover_chip or hh != _hover_handle:
			_hover_chip = hc
			_hover_handle = hh
			_redraw()
		var cur := Input.CURSOR_ARROW
		if hh != "":
			cur = Input.CURSOR_DRAG
		elif hc.begins_with("row:"):
			cur = Input.CURSOR_HSIZE
		elif hc != "":
			cur = Input.CURSOR_POINTING_HAND
		Input.set_default_cursor_shape(cur)
	return false

func _chip_at(sp: Vector2) -> String:
	for cr in _chip_rects:
		if (cr[0] as Rect2).has_point(sp):
			return String(cr[1])
	return ""

func _bar_action(n: Node2D, act: String, sp: Vector2) -> void:
	var fxs: Array = _fx(n)
	if act == "menu":
		_menu_open = not _menu_open
	elif act.begins_with("add:"):
		_menu_open = false
		_add_effect(n, act.substr(4))
		_focus = _fx(n).size() - 1
	elif act.begins_with("eye:") or act.begins_with("del:"):
		var i := int(act.substr(4))
		if i >= 0 and i < fxs.size():
			var before := fxs.duplicate(true)
			var after := fxs.duplicate(true)
			if act.begins_with("eye:"):
				after[i]["enabled"] = not bool(after[i].get("enabled", true))
				_commit(n, before, after, "Activar efecto" if bool(after[i]["enabled"]) else "Pausar efecto")
			else:
				after.remove_at(i)
				_focus = -1
				_commit(n, before, after, "Quitar efecto")
	elif act.begins_with("row:"):
		var ri := int(act.substr(4))
		_drag = "scrub"
		_drag_fx = ri
		_before = fxs.duplicate(true)
		_scrub_x0 = sp.x
		_scrub_moved = false
		var spec = MAIN.get(_canon(String(fxs[ri].get("type", ""))))
		_scrub_v0 = float(fxs[ri].get(String(spec[0]), 0.0)) if spec is Array else 0.0
	else:
		# añadir rápido; si ya está, lo elige
		var have := _find(fxs, act)
		if have >= 0:
			_focus = have
		else:
			_add_effect(n, act)
			_focus = _fx(n).size() - 1
	_redraw()

## Arrastrar una fila a los lados: valor principal del efecto (Mayús = fino).
func _scrub(n: Node2D, x: float, fine: bool) -> void:
	var fxs: Array = _fx(n).duplicate(true)
	if _drag_fx < 0 or _drag_fx >= fxs.size():
		return
	var spec = MAIN.get(_canon(String(fxs[_drag_fx].get("type", ""))))
	if not (spec is Array):
		return
	var dx := x - _scrub_x0
	if absf(dx) > 3.0:
		_scrub_moved = true
	if not _scrub_moved:
		return
	var v := clampf(_scrub_v0 + dx * float(spec[3]) * (0.25 if fine else 1.0), float(spec[1]), float(spec[2]))
	v = snappedf(v, 0.01) if bool(spec[4]) else snappedf(v, 0.5)
	fxs[_drag_fx][String(spec[0])] = v
	_set_fx(n, fxs)
	n.queue_redraw()

static func value_text(fx: Dictionary) -> String:
	var spec = MAIN.get(_canon(String(fx.get("type", ""))))
	if not (spec is Array):
		return ""
	var v := float(fx.get(String(spec[0]), 0.0))
	return ("%d%%" % int(roundf(v * 100.0))) if bool(spec[4]) else ("%s px" % str(snappedf(v, 0.5)))

func _apply_drag(n: Node2D, gm: Vector2, shift := false) -> void:
	var fxs: Array = _fx(n).duplicate(true)
	if _drag_fx < 0 or _drag_fx >= fxs.size():
		return
	var fx: Dictionary = fxs[_drag_fx]
	var bb := _bounds(n)
	var c := bb.get_center()
	var lp := n.to_local(gm)
	match _drag:
		"shadow":
			var off := (lp - c).round()
			fx["offset_x"] = off.x
			fx["offset_y"] = off.y
		"shadow_blur":
			var sc := n.to_global(c + Vector2(float(fx.get("offset_x", 0)), float(fx.get("offset_y", 0))))
			fx["blur"] = roundf(clampf((gm.x - sc.x - 16.0 * _k()) / _sx(n), 0.0, 200.0))
		"inner":
			var off2 := ((lp - c) / 3.0).round()
			fx["offset_x"] = off2.x
			fx["offset_y"] = off2.y
		"outline":
			fx["width"] = roundf(clampf(lp.x - bb.end.x - 10.0 * _k() / _sx(n), 0.0, 200.0) * 2.0) / 2.0
		"blur":
			fx["radius"] = roundf(clampf((n.to_global(Vector2(c.x, bb.position.y)).y - gm.y - 18.0 * _k()) / _sx(n), 0.0, 100.0))
		"glow":
			fx["radius"] = roundf(clampf(lp.x - bb.position.x, 0.0, bb.size.x * 0.5))
		"grad":
			var ga := rad_to_deg((lp - c).angle())
			fx["angle"] = fposmod(snappedf(ga, 15.0) if shift else roundf(ga), 360.0)
		"light", "light3d":
			var dg := gm - n.to_global(c)
			var az := rad_to_deg(atan2(-dg.y, dg.x))
			fx["azimuth"] = fposmod(snappedf(az, 15.0) if shift else roundf(az), 360.0)
		"extrude":
			var v := lp - c
			if v.length() > 0.5:
				var ea := rad_to_deg(v.angle())
				fx["angle"] = fposmod(snappedf(ea, 15.0) if shift else roundf(ea), 360.0)
				var ed := v.normalized()
				fx["depth"] = roundf(clampf(v.length() - _half_extent(bb, ed) - 8.0 * _k() / _sx(n), 0.0, 500.0))
	fxs[_drag_fx] = fx
	_set_fx(n, fxs)
	n.queue_redraw()

func _add_effect(n: Node2D, t: String) -> void:
	var before: Array = _fx(n).duplicate(true)
	var after: Array = before.duplicate(true)
	var fx: Dictionary = EffectsPanel.default_effect(t)
	if t == "Drop Shadow":
		fx["offset_x"] = 10.0
		fx["offset_y"] = 10.0
		fx["blur"] = 12.0
	after.append(fx)
	_commit(n, before, after, "Añadir efecto")

	_redraw()

func _commit(n: Node2D, before: Array, after: Array, label: String) -> void:
	_set_fx(n, after.duplicate(true))
	n.queue_redraw()
	var hm = get_node_or_null("/root/HistoryManager")
	if hm:
		hm.register_action(label)
		hm.add_do(func() -> void:
			if is_instance_valid(n):
				_set_fx(n, after.duplicate(true))
				n.queue_redraw())
		hm.add_undo(func() -> void:
			if is_instance_valid(n):
				_set_fx(n, before.duplicate(true))
				n.queue_redraw())
		hm.commit()
	var ge = get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("object_style_changed"):
		ge.emit_safe("object_style_changed")
	var ic = get_node_or_null("/root/InspectorCore")
	if ic and ic.has_method("_sync_selection"):
		ic.call_deferred("_sync_selection")

# ── dibujo: tiradores, guías y botones ───────────────────────────────────────
const ACCENT := Color(0.18, 0.5, 1.0)

# colores de la barra (tema claro, como la barra 3D)
const BAR_BG := Color(1, 1, 1, 0.98)
const BAR_HI := Color(0.92, 0.94, 0.97, 1)
const BAR_BD := Color(0.80, 0.82, 0.86, 1)
const BAR_TX := Color(0.15, 0.17, 0.21, 1)
const BAR_MUTED := Color(0.47, 0.50, 0.56, 1)
var _sb_card: StyleBoxFlat = null
var _sb_hi: StyleBoxFlat = null
var _icon_cache := {}

func _ui_icon(path: String, col: Color, px: int) -> Texture2D:
	var key := "%s|%s|%d" % [path, col.to_html(), px]
	if not _icon_cache.has(key):
		_icon_cache[key] = ProUIStyle.icon(path, col, px)
	return _icon_cache[key]

func draw_preview(c: Node2D) -> void:
	_chip_rects.clear()
	var n := target()
	if n == null:
		return
	var k := 1.0 / maxf(c.get_viewport().get_canvas_transform().get_scale().x, 0.0001)
	var to_c := func(g: Vector2) -> Vector2: return c.to_local(g)
	var bb := _bounds(n)
	var center: Vector2 = to_c.call(n.to_global(bb.get_center()))
	var font := ThemeDB.fallback_font
	var hs := handles(n)
	for h in hs:
		var p: Vector2 = to_c.call(hs[h][0])
		var fx: Dictionary = _fx(n)[int(hs[h][1])]
		var col := ACCENT
		var label := ""
		var on: bool = _drag == h or _hover_handle == h
		match h:
			"shadow":
				_dashed(c, center, p, Color(0, 0, 0, 0.55), k)
				col = Color(0.1, 0.1, 0.12)
				label = "%s %d, %d" % [tr("Sombra"), int(fx.get("offset_x", 0)), int(fx.get("offset_y", 0))]
			"shadow_blur":
				var sc: Vector2 = to_c.call(hs["shadow"][0])
				c.draw_arc(sc, sc.distance_to(p), 0, TAU, 48, Color(0, 0, 0, 0.35), 1.0 * k, true)
				label = "%s %d px" % [tr("Desenfoque"), int(fx.get("blur", 0))]
			"inner":
				_dashed(c, center, p, Color(0.3, 0.3, 0.3, 0.6), k)
				col = Color(0.35, 0.35, 0.4)
				label = tr("Sombra interior")
			"outline":
				label = "%s %s px" % [tr("Contorno"), str(fx.get("width", 0))]
				col = Color(0.95, 0.55, 0.1)
			"blur":
				label = "%s %d px" % [tr("Desenfoque"), int(fx.get("radius", 0))]
				col = Color(0.5, 0.35, 0.95)
			"glow":
				label = "%s %d px" % [tr("Brillo"), int(fx.get("radius", 0))]
				col = Color(1.0, 0.8, 0.2)
			"grad":
				var gr := center.distance_to(p)
				c.draw_arc(center, gr, 0, TAU, 48, Color(0.2, 0.5, 1.0, 0.30), 1.0 * k, true)
				c.draw_line(center - (p - center), p, Color(0.2, 0.5, 1.0, 0.65), 1.5 * k, true)
				col = Color(0.2, 0.5, 1.0)
				label = "%s %d°" % [tr("Degradado"), int(fx.get("angle", 0))]
			"light", "light3d":
				c.draw_arc(center, center.distance_to(p), 0, TAU, 64, Color(0.95, 0.65, 0.1, 0.25), 1.0 * k, true)
				_dashed(c, center, p, Color(0.95, 0.65, 0.1, 0.6), k)
				col = Color(0.98, 0.70, 0.12)
				label = "%s %d°" % [tr("Luz bisel") if h == "light" else tr("Luz 3D"), int(fx.get("azimuth", 0))]
			"extrude":
				_dashed(c, center, p, Color(0.3, 0.55, 0.9, 0.6), k)
				col = Color(0.3, 0.55, 0.9)
				label = "%s %d px · %d°" % [tr("Extrusión"), int(fx.get("depth", 0)), int(fx.get("angle", 0))]
		var r := (7.0 if on else 5.5) * k
		if h in ["light", "light3d"]:
			# sol: círculo con rayos
			for ri in 8:
				var ra := TAU * float(ri) / 8.0
				c.draw_line(p + Vector2(cos(ra), sin(ra)) * r * 1.25, p + Vector2(cos(ra), sin(ra)) * r * 1.8, col, 1.4 * k, true)
		c.draw_circle(p, r + 2.0 * k, Color.WHITE)
		c.draw_circle(p, r, col)
		if on or _focus == int(hs[h][1]) or hs.size() <= 3:
			_tip(c, font, p, label, h in ["shadow", "inner", "glow"], k)
	_draw_bar(c, n, bb, k, font)

## Etiqueta a tamaño de pantalla (no crece con el zoom).
func _tip(c: Node2D, font: Font, p: Vector2, label: String, left_side: bool, k: float) -> void:
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	var at := p + (Vector2(-(tw + 14.0) * k, -10.0 * k) if left_side else Vector2(12.0 * k, 4.0 * k))
	c.draw_set_transform(at, 0.0, Vector2(k, k))
	c.draw_rect(Rect2(Vector2(-4, -12), Vector2(tw + 8, 17)), Color(0.08, 0.1, 0.14, 0.85), true)
	c.draw_string(font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Barra de efectos a la IZQUIERDA de la figura (encima quedaba bajo el
## tirador de giro). Todo en píxeles de pantalla.
func _draw_bar(c: Node2D, n: Node2D, bb: Rect2, k: float, font: Font) -> void:
	if _sb_card == null:
		_sb_card = StyleBoxFlat.new()
		_sb_card.bg_color = BAR_BG
		_sb_card.border_color = BAR_BD
		_sb_card.set_border_width_all(1)
		_sb_card.set_corner_radius_all(8)
		_sb_card.shadow_color = Color(0, 0, 0, 0.12)
		_sb_card.shadow_size = 4
		_sb_card.shadow_offset = Vector2(0, 1)
		_sb_hi = StyleBoxFlat.new()
		_sb_hi.bg_color = BAR_HI
		_sb_hi.set_corner_radius_all(5)
	var vp_xf: Transform2D = c.get_viewport().get_canvas_transform()
	var left := INF
	var top := INF
	for q in [bb.position, Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]:
		var sq: Vector2 = vp_xf * n.to_global(q)
		left = minf(left, sq.x)
		top = minf(top, sq.y)
	var fxs: Array = _fx(n)
	var rows: Array = []   # [índice, fx]
	for i in fxs.size():
		if fxs[i] is Dictionary:
			rows.append(i)
	var menu_rows: Array = ALL_FX if _menu_open else []
	var h := 6.0 + 26.0 + (float(menu_rows.size()) * 22.0 + 6.0 if _menu_open else 0.0) + float(rows.size()) * ROW_H + (4.0 if rows.size() > 0 else 0.0)
	var x0 := maxf(8.0, left - BAR_W - 18.0)
	var y0 := maxf(8.0, top)
	var inv := vp_xf.affine_inverse()
	# todo se dibuja con transformación de pantalla: (0,0) = esquina de la barra
	c.draw_set_transform(c.to_local(inv * Vector2(x0, y0)), 0.0, Vector2(k, k))
	var ci := c.get_canvas_item()
	_sb_card.draw(ci, Rect2(Vector2.ZERO, Vector2(BAR_W, h)))
	# 1. añadir rápido + «+»
	var y := 4.0
	var bx := 6.0
	for ch in CHIPS:
		var t := String(ch[0])
		var r := Rect2(bx, y, 26.0, 24.0)
		_chip_rects.append([Rect2(Vector2(x0, y0) + r.position, r.size), t])
		var present := _find(fxs, t) >= 0
		if _hover_chip == t:
			_sb_hi.draw(ci, r)
		var ic: Texture2D = FxIcons.icon(t, BAR_TX if not present else ACCENT, 16)
		if ic:
			c.draw_texture(ic, r.get_center() - Vector2(8, 8))
		bx += 28.0
	var rp := Rect2(bx, y, 26.0, 24.0)
	_chip_rects.append([Rect2(Vector2(x0, y0) + rp.position, rp.size), "menu"])
	if _hover_chip == "menu" or _menu_open:
		_sb_hi.draw(ci, rp)
	var pc := rp.get_center()
	c.draw_line(pc - Vector2(5, 0), pc + Vector2(5, 0), BAR_TX, 1.6, true)
	if not _menu_open:
		c.draw_line(pc - Vector2(0, 5), pc + Vector2(0, 5), BAR_TX, 1.6, true)
	c.draw_string(font, Vector2(bx + 32.0, y + 16.0), tr("Efectos"), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, BAR_MUTED)
	y += 28.0
	# 2. lista para añadir (desplegada con «+»)
	if _menu_open:
		c.draw_line(Vector2(6, y - 2), Vector2(BAR_W - 6, y - 2), BAR_BD, 1.0)
		for t2 in menu_rows:
			var r2 := Rect2(4.0, y, BAR_W - 8.0, 22.0)
			var id2 := "add:" + String(t2)
			_chip_rects.append([Rect2(Vector2(x0, y0) + r2.position, r2.size), id2])
			if _hover_chip == id2:
				_sb_hi.draw(ci, r2)
			var ic2: Texture2D = FxIcons.icon(String(t2), BAR_TX, 14)
			if ic2:
				c.draw_texture(ic2, Vector2(10.0, y + 4.0))
			c.draw_string(font, Vector2(32.0, y + 15.0), tr(String(NAMES.get(_canon(String(t2)), t2))), HORIZONTAL_ALIGNMENT_LEFT, BAR_W - 40.0, 11, BAR_TX)
			y += 22.0
		y += 4.0
	# 3. un renglón por efecto
	if not rows.is_empty():
		c.draw_line(Vector2(6, y - 2), Vector2(BAR_W - 6, y - 2), BAR_BD, 1.0)
	for i in rows:
		var fx: Dictionary = fxs[i]
		var t3 := String(fx.get("type", ""))
		var en := bool(fx.get("enabled", true))
		var rr := Rect2(4.0, y, BAR_W - 8.0, ROW_H - 2.0)
		var rid := "row:%d" % i
		var eye := Rect2(BAR_W - 50.0, y + 2.0, 20.0, 18.0)
		var dl := Rect2(BAR_W - 28.0, y + 2.0, 20.0, 18.0)
		# primero los botones (ganan al renglón)
		_chip_rects.append([Rect2(Vector2(x0, y0) + eye.position, eye.size), "eye:%d" % i])
		_chip_rects.append([Rect2(Vector2(x0, y0) + dl.position, dl.size), "del:%d" % i])
		_chip_rects.append([Rect2(Vector2(x0, y0) + rr.position, rr.size), rid])
		if _focus == i or _hover_chip in [rid, "eye:%d" % i, "del:%d" % i] or (_drag == "scrub" and _drag_fx == i):
			_sb_hi.draw(ci, rr)
		if _focus == i:
			c.draw_rect(Rect2(4.0, y + 4.0, 2.5, ROW_H - 10.0), ACCENT, true)
		var tx := BAR_TX if en else BAR_MUTED
		var ic3: Texture2D = FxIcons.icon(t3, tx, 14)
		if ic3:
			c.draw_texture(ic3, Vector2(11.0, y + 4.0))
		var nm := tr(String(NAMES.get(_canon(t3), t3)))
		var val := value_text(fx)
		var vw := font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		c.draw_string(font, Vector2(31.0, y + 15.0), nm, HORIZONTAL_ALIGNMENT_LEFT, BAR_W - 92.0 - vw, 11, tx)
		if val != "":
			c.draw_string(font, Vector2(BAR_W - 56.0 - vw, y + 15.0), val, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, BAR_MUTED)
		var eye_ic := _ui_icon("res://icon/UI/menu/toggle_visibility.svg", BAR_TX if en else BAR_MUTED, 14)
		if eye_ic:
			c.draw_texture(eye_ic, eye.get_center() - Vector2(7, 7))
		if not en:
			c.draw_line(eye.get_center() + Vector2(-6, 6), eye.get_center() + Vector2(6, -6), BAR_MUTED, 1.4, true)
		var x_ic := _ui_icon("res://icon/UI/close.svg", BAR_MUTED if _hover_chip != "del:%d" % i else Color(0.85, 0.25, 0.2), 12)
		if x_ic:
			c.draw_texture(x_ic, dl.get_center() - Vector2(6, 6))
		y += ROW_H
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _dashed(c: Node2D, a: Vector2, b: Vector2, col: Color, k: float) -> void:
	var d := b - a
	var L := d.length()
	if L < 1.0:
		return
	var u := d / L
	var s := 0.0
	while s < L:
		c.draw_line(a + u * s, a + u * minf(s + 5.0 * k, L), col, 1.2 * k, true)
		s += 9.0 * k
