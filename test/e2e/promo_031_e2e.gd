# =============================================================================
# VÍDEO 0.3.1. Vectopen se graba a sí mismo (Movie Maker) mientras este guion
# trabaja como un diseñador, con ratón real. Solo lo NUEVO de la 0.3.1:
#   text     · título: Mayús + tirador del lado cambia el peso (Thin → Black)
#   quick    · clic derecho: relleno/radio, borde, una esquina, estrella, texto, página
#   type3d   · título 3D: los pasos suben en vivo de 6 a 60
#   filters  · filtros nuevos sobre el cartel (menú por familias)
#   ruler    · regla minimalista (indicadores al mover) y su ajuste
#   tablet   · panel de tableta gráfica (curva y zona de prueba con presión)
#   work     · recorrido por trabajos reales (revista + app móvil) y tema oscuro
# Imprime «MARK <escena> <fotograma>» / «MARK <escena>_fin …» para el montaje
# (tools/promo/make_promo_031.py).
#   E2E_TIMEOUT=900 E2E_ARGS="--write-movie $HOME/.cache/vectopen_tests/promo031/f.png --fixed-fps 30" \
#       bash test/run_e2e.sh promo_031_e2e
# =============================================================================
extends SceneTree

const CORAL := Color("#ff5a36")
const INK := Color("#141414")
const PAPER := Color("#f6f3ec")

var K
var S
var canvas
var api
var ic
var cam: Camera2D
var ab: Node2D
var _cursor: Sprite2D
var _shift := false
var _pressure := 0.0

func _init() -> void:
	_run.call_deferred()
	create_timer(880.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

# ── entrada de ratón y teclado ──────────────────────────────────────────────
func frames(n: int = 1) -> void:
	for i in n:
		await process_frame

func mark(name: String) -> void:
	print("MARK %s %d" % [name, Engine.get_frames_drawn()])

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		var p := (ev as InputEventMouse).position
		Input.warp_mouse(p)
		if _cursor:
			_cursor.position = p
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func move(at: Vector2, held: bool, button := MOUSE_BUTTON_MASK_LEFT) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = button if held else 0
	mm.shift_pressed = _shift
	if _pressure > 0.0:
		mm.pressure = _pressure
	if _cursor:
		mm.relative = at - _cursor.position
	_send(mm)
	await process_frame

func btn(at: Vector2, down: bool, dbl := false, which := MOUSE_BUTTON_LEFT) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = at
	mb.global_position = at
	mb.button_index = which
	mb.pressed = down
	mb.double_click = dbl
	mb.shift_pressed = _shift
	var mask := MOUSE_BUTTON_MASK_LEFT if which == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
	mb.button_mask = mask if down else 0
	_send(mb)
	await process_frame

func eio(t: float) -> float:
	# ease-in-out cúbico: arranques y frenadas suaves, como una mano real
	return 4.0 * t * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0

func glide(to: Vector2, n: int) -> void:
	var from: Vector2 = _cursor.position
	var bend := (to - from).orthogonal().normalized() * minf(40.0, from.distance_to(to) * 0.08)
	for i in n:
		var t := eio(float(i + 1) / n)
		await move(from.lerp(to, t) + bend * sin(t * PI), false)

func drag(from: Vector2, to: Vector2, n: int, hold_before := 4) -> void:
	await glide(from, 16)
	await frames(hold_before)
	await btn(from, true)
	await frames(3)
	for i in n:
		await move(from.lerp(to, eio(float(i + 1) / n)), true)
	await frames(3)
	await btn(to, false)
	await frames(6)

func click(at: Vector2, n := 16, dbl := false) -> void:
	await glide(at, n)
	await btn(at, true)
	await frames(2)
	await btn(at, false)
	if dbl:
		await frames(2)
		await btn(at, true, true)
		await frames(2)
		await btn(at, false)
	await frames(4)

func right_click(at: Vector2, n := 16) -> void:
	await glide(at, n)
	await btn(at, true, false, MOUSE_BUTTON_RIGHT)
	await frames(2)
	await btn(at, false, false, MOUSE_BUTTON_RIGHT)
	await frames(6)

func hold_shift(on: bool) -> void:
	_shift = on
	var k := InputEventKey.new()
	k.keycode = KEY_SHIFT
	k.physical_keycode = KEY_SHIFT
	k.pressed = on
	k.shift_pressed = on
	Input.parse_input_event(k)
	Input.flush_buffered_events()
	await process_frame

## Arrastre lento sobre un campo numérico («arrastra o escribe»).
func scrub(field: Control, dx: float, n: int) -> void:
	var c := field.get_global_rect().get_center()
	await drag(c, c + Vector2(dx, 0), n)

func key(code: Key, unicode := 0, ctrl := false) -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.unicode = unicode if down else 0
		k.pressed = down
		k.ctrl_pressed = ctrl
		Input.parse_input_event(k)
		Input.flush_buffered_events()
		await process_frame

func type_text(s: String) -> void:
	for ch in s:
		var u := ch.unicode_at(0)
		var code: Key = (KEY_A + (ch.to_upper().unicode_at(0) - 65)) as Key if ch.to_upper() >= "A" and ch.to_upper() <= "Z" else (KEY_SPACE if ch == " " else KEY_COMMA)
		await key(code, u)
		await frames(2 + (3 if ch == " " else 0))

# ── lienzo ──────────────────────────────────────────────────────────────────
func ws(p: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * p

func zoom() -> float:
	return canvas.get_viewport().get_canvas_transform().get_scale().x

func fit_free(target: Node2D, margin := 0.86) -> void:
	var vp: Vector2 = canvas.get_viewport().get_visible_rect().size
	var x0 := 0.0
	var x1 := vp.x
	var y0 := 0.0
	var y1 := vp.y
	for n in ["Layout", "DockedInspector", "ModernTopBar", "ModernBottomToolbar", "ProStudio", "ProTopBar", "ProContextBar", "ProStatusBar"]:
		var c := root.find_child(n, true, false) as Control
		if c == null or not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if r.size.y > vp.y * 0.5:
			if r.get_center().x < vp.x * 0.5:
				x0 = maxf(x0, r.end.x)
			else:
				x1 = minf(x1, r.position.x)
		elif r.size.x > vp.x * 0.3 and r.position.y < vp.y * 0.3:
			y0 = maxf(y0, r.end.y)
		elif r.size.x > vp.x * 0.3 and r.position.y > vp.y * 0.7:
			y1 = minf(y1, r.position.y)
	cam = canvas.camera
	var avail := Vector2(x1 - x0, y1 - y0) * margin
	var z: float = minf(avail.x / target.artboard_size.x, avail.y / target.artboard_size.y)
	cam.zoom = Vector2(z, z)
	var c2: Vector2 = target.global_position + target.artboard_size / 2.0
	cam.position = c2 + (vp * 0.5 - Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)) / z

## Cámara suave (posición y zoom) en n fotogramas.
func cam_to(pos: Vector2, z: float, n: int) -> void:
	var p0 := cam.position
	var z0 := cam.zoom.x
	for i in n:
		var t := eio(float(i + 1) / n)
		var zz := exp(lerpf(log(z0), log(z), t))
		cam.zoom = Vector2(zz, zz)
		cam.position = p0.lerp(pos, t)
		await process_frame

func board(title: String, size: Vector2, bg: Color) -> Node2D:
	ab = await K.artboard(size, title, bg)
	ab.visible = true
	for c in K.cont.get_children():
		if c.has_method("wake_now") and c != ab:
			c.visible = false
	api.set_active_artboard(ab)
	await frames(2)
	fit_free(ab)
	await frames(3)
	return ab

func clear_sel() -> void:
	root.get_node("SelectionManager").clear()

# ── escenas ─────────────────────────────────────────────────────────────────
## Caja de pantalla de un objeto sin rotar (para sus tiradores).
func _srect(n: Node2D) -> Rect2:
	var tool = canvas.current_tool
	var gr: Rect2 = tool._global_rect(n) if tool and tool.has_method("_global_rect") else Rect2(n.global_position - Vector2(150, 150), Vector2(300, 300))
	var p0 := ws(gr.position)
	var p1 := ws(gr.end)
	return Rect2(p0, p1 - p0)

func scene_text() -> Node2D:
	await board("Type", Vector2(1400, 780), PAPER)
	_cursor.position = ws(Vector2(700, 600))
	await frames(14)
	mark("text")
	canvas.switch_tool("text")
	await frames(6)
	var a := ws(Vector2(90, 110))
	await drag(a, a + Vector2(30, 70), 26, 8)
	var t: Node2D = null
	for c in ab.get_children():
		if c.has_meta("shape_type") and String(c.get_meta("shape_type")) == "text_title":
			t = c
	if t == null:
		t = api.add_text(Vector2(90, 110), "", 64, INK)
	ic._write(t, "text", " ")
	await frames(6)
	canvas.switch_tool("text")
	await frames(4)
	var tool = canvas.current_tool
	await glide(ws(t.global_position + Vector2(30, 30)), 12)
	if tool and tool.has_method("_check_and_trigger_edit_at"):
		tool.target_artboard = ab
		tool._check_and_trigger_edit_at(ab.to_local(t.global_position + Vector2(10, 10)), t)
	await frames(6)
	await type_text("Hello, world")
	await frames(6)
	var typed := String(t.get_meta("text", ""))
	var vrt = t.get_node_or_null("VectorRichText")
	if vrt and vrt.has_method("get_text"):
		typed = vrt.get_text()
	print("TYPED '", typed, "'")
	if not typed.contains("Hello"):
		ic._write(t, "text", "Hello, world")
	if tool and tool.has_method("commit_text_edit"):
		tool.commit_text_edit(true)
	await frames(6)
	ic._write(t, "font_family", "Inter")
	ic._write(t, "font_weight", 100)
	ic._write(t, "text_color", INK)
	await frames(4)
	canvas.switch_tool("select")
	api.select([t])
	await frames(16)
	# Mayús + tirador del lado: el PESO de la letra, de Thin (100) a Black (900)
	var r := _srect(t)
	var side := Vector2(r.end.x, r.get_center().y)
	await glide(side, 18)
	await frames(6)
	mark("shift_on")
	await hold_shift(true)
	await frames(12)
	await btn(side, true)
	await frames(4)
	var w_log := []
	for i in 96:
		var u := eio(float(i + 1) / 96.0)
		await move(side + Vector2(230.0 * u, 0), true)
		if i % 12 == 0:
			w_log.append(int(t.get_meta("font_weight", 0)))
	await frames(24)
	# y de vuelta, hasta un peso medio
	var here := _cursor.position
	for i in 40:
		await move(here + Vector2(-110.0 * eio(float(i + 1) / 40.0), 0), true)
	await frames(10)
	await btn(_cursor.position, false)
	await frames(4)
	await hold_shift(false)
	mark("shift_off")
	await frames(20)
	print("TEXT_W ", w_log, " end ", int(t.get_meta("font_weight", 0)))
	mark("text_fin")
	return t

func set_mode(m: String) -> void:
	root.get_node("GlobalUI").set_ui_mode(m)
	await frames(20)
	canvas = get_first_node_in_group("_vectopen_canvas")
	cam = canvas.camera
	fit_free(ab, 0.86)
	if m == "smart":
		# el panel flotante de Capas ocupa la derecha: el dibujo, a la izquierda
		cam.position += Vector2(330, 0) / cam.zoom.x
	await frames(6)

func _card() -> Control:
	var card := root.find_child("QuickAccessCard", true, false) as Control
	return card if card and card.visible else null

## Campo numérico de la tarjeta cuya etiqueta (o tooltip) contiene `label`.
func _card_field(label: String) -> Control:
	var card := _card()
	if card == null:
		return null
	var lbl: Control = null
	for x in card.find_children("*", "Label", true, false):
		var l := x as Label
		if l.is_visible_in_tree() and (l.text == label or l.tooltip_text == label):
			lbl = l
			break
	if lbl == null:
		return null
	var best: Control = null
	for x in card.find_children("*", "LineEdit", true, false):
		var e := x as Control
		if not e.is_visible_in_tree():
			continue
		var er := e.get_global_rect()
		var lr := lbl.get_global_rect()
		if absf(er.get_center().y - lr.get_center().y) < 8 and er.position.x > lr.position.x:
			if best == null or er.position.x < best.get_global_rect().position.x:
				best = e
	return best

func _card_button(tip_part: String) -> Control:
	var card := _card()
	if card == null:
		return null
	for x in card.find_children("*", "BaseButton", true, false):
		var b := x as Control
		if b.is_visible_in_tree() and (tip_part in b.tooltip_text.to_lower() or tip_part in String(b.name).to_lower()):
			return b
	return null

## Zona de interés para el montaje: objeto + tarjeta (en píxeles de pantalla).
func _foc(name: String, r: Rect2) -> void:
	var c := _card()
	if c:
		r = r.merge(c.get_global_rect())
	print("FOCUS %s %d %d %d %d" % [name, r.position.x, r.position.y, r.end.x, r.end.y])

func _close_card() -> void:
	await frames(14)
	await key(KEY_ESCAPE)
	await frames(10)

func scene_quick(t: Node2D) -> void:
	clear_sel()
	# objetos de la escena: el título arriba, un cuadrado y una estrella
	t.global_position = ab.global_position + Vector2(380, 40)
	var sq: Node2D = api.add_rect(Vector2(620, 500), Vector2(300, 300), 0.0, "Square")
	api.set_props(sq, {"fill_color": CORAL, "stroke_width": 10.0, "stroke_color": INK})
	var st: Node2D = api.add_star(Vector2(1110, 500), 150.0, 5, 0.5, "Star")
	api.set_props(st, {"fill_color": Color("#2f6df6"), "stroke_width": 0.0})
	await set_mode("smart")
	await frames(8)
	var r := _srect(sq)
	_cursor.position = r.get_center() + Vector2(160, 260)
	await frames(6)
	mark("quick")
	# 1) centro de la figura: relleno y medidas
	mark("q_fill")
	await right_click(r.get_center(), 22)
	await frames(18)
	_foc("q_fill", _srect(sq))
	print("CARD ", _card() != null)
	if _card():
		var sw := _card_button("#2f6df6")
		var sw2 := _card_button("#141414")
		if sw2:
			await glide(sw2.get_global_rect().get_center(), 12)
			await frames(14)
		if sw:
			await glide(sw.get_global_rect().get_center(), 10)
			await frames(14)
		var cor := _card_button("#ff5a36")
		if cor:
			await click(cor.get_global_rect().get_center(), 10)
		var op := _card_field("Opacity")
		if op:
			await scrub(op, -70, 30)
			await scrub(op, 70, 24)
	await _close_card()
	# 2) borde → solo el trazo
	mark("q_edge")
	r = _srect(sq)
	await right_click(Vector2(r.end.x - 3.0, r.get_center().y + 40.0), 20)
	await frames(18)
	_foc("q_edge", _srect(sq))
	if _card():
		for tip in ["solid", "discontinuo", "punteado", "doble"]:
			var bb := _card_button(tip)
			if bb:
				await glide(bb.get_global_rect().get_center(), 10)
				await frames(12)
		var dash := _card_button("discontinuo")
		if dash:
			await click(dash.get_global_rect().get_center(), 10)
		var w := _card_field("Width")
		if w:
			await scrub(w, 60, 26)
	await _close_card()
	# 3) una esquina → solo su radio
	mark("q_corner")
	r = _srect(sq)
	await right_click(Vector2(r.end.x - 5.0, r.position.y + 5.0), 20)
	await frames(18)
	_foc("q_corner", _srect(sq))
	if _card():
		var one := _card_field("Esta")
		if one == null:
			one = _card_field("Radius")
		if one:
			await scrub(one, 60, 34)
	await _close_card()
	# 4) estrella → sus propios ajustes (puntas)
	mark("q_star")
	await right_click(_srect(st).get_center() + Vector2(0, 20), 22)
	await frames(18)
	_foc("q_star", _srect(st))
	if _card():
		var pts := _card_field("Puntas")
		if pts:
			await scrub(pts, 16, 40)
		var inn := _card_field("Interior")
		if inn:
			await scrub(inn, -14, 26)
	await _close_card()
	# 5) texto → tipografía dentro de la tarjeta
	mark("q_text")
	await right_click(_srect(t).get_center(), 22)
	await frames(18)
	_foc("q_text", _srect(t))
	var card := _card()
	if card:
		var ls: Control = card.find_child("letras_space", true, false) as Control
		if ls and ls.is_visible_in_tree():
			var lr := ls.get_global_rect()
			await drag(Vector2(lr.position.x + 4, lr.get_center().y), Vector2(lr.position.x + lr.size.x * 0.62, lr.get_center().y), 30)
		var it := _card_button("cursiva")
		if it:
			await click(it.get_global_rect().get_center(), 10)
	await _close_card()
	# 6) la página → herramientas
	mark("q_page")
	await right_click(ws(Vector2(1300, 200)), 20)
	await frames(40)
	_foc("q_page", Rect2(ws(Vector2(1300, 200)), Vector2(10, 10)))
	await _close_card()
	mark("quick_fin")
	await set_mode("modern")

func scene_type3d() -> void:
	await board("Festival title", Vector2(1000, 640), Color("#1b1240"))
	var g: Node2D = await S.type3d(ab)
	var B = load("res://script_gdscript/shapes/blend.gd")
	B.set_params(g, {"steps": 6})
	fit_free(ab, 0.9)
	clear_sel()
	await frames(10)
	_cursor.position = ws(Vector2(800, 560))
	api.select([g])
	await frames(10)
	mark("type3d")
	# el contador de pasos va arriba a la izquierda del grupo seleccionado
	var pill := _srect(g).position + Vector2(34, 14)
	await glide(pill, 22)
	await frames(8)
	for i in 80:
		var steps := int(round(lerpf(6.0, 60.0, eio(float(i + 1) / 80.0))))
		await move(pill + Vector2(eio(float(i + 1) / 80.0) * 120.0, 0), false)
		B.set_params(g, {"steps": steps})
	await frames(30)
	mark("type3d_fin")

func scene_filters() -> void:
	# el cartel del capítulo anterior, como FOTO (los filtros brillan en imágenes)
	clear_sel()
	_cursor.visible = false
	await frames(6)
	var sr := Rect2(ws(ab.global_position), ws(ab.global_position + ab.artboard_size) - ws(ab.global_position))
	var shot := root.get_viewport().get_texture().get_image()
	var img := shot.get_region(Rect2i(sr.position.round(), sr.size.round()))
	img.resize(int(ab.artboard_size.x), int(ab.artboard_size.y), Image.INTERPOLATE_LANCZOS)
	_cursor.visible = true
	var photo: Node2D = api.add_image(img, ab.artboard_size / 2.0, "Poster photo")
	var objs: Array = [photo] if photo else []
	api.select(objs)
	await frames(10)
	mark("filters")
	var fxb := root.find_child("Fx_filters", true, false) as Control
	if fxb:
		await click(fxb.get_global_rect().get_center(), 22)
		await frames(26)
	var sec := root.find_child("SecFilters", true, false) as Control
	var addb: Control = null
	var panel: Node = null
	if sec:
		for x in sec.find_children("*", "", true, false):
			if x is Button and String(x.name) == "AddFilter":
				addb = x
			if x.has_method("add_filter") and x.has_method("_apply"):
				panel = x
	print("FILTERS sec=", sec != null, " add=", addb != null, " panel=", panel != null, " sel=", objs.size())
	if addb:
		await click(addb.get_global_rect().get_center(), 18)
		await frames(14)
		var pm: PopupMenu = null
		for x in root.find_children("*", "PopupMenu", true, false):
			if (x as PopupMenu).visible:
				pm = x
		if pm:
			# recorre el menú: filtros de siempre y las familias nuevas
			var base := Vector2(pm.position) + Vector2(60, 0)
			var ih := float(pm.size.y) / float(pm.item_count + 0.6)
			for i in [1, 2, 6, 9, 10, 11, 12]:
				await glide(base + Vector2(0, ih * (i + 0.6)), 6)
				await frames(6)
			await frames(10)
			pm.hide()
		await frames(4)
	var FX = load("res://script_gdscript/shapes/filter_fx.gd")
	for k in ["oil_paint", "kaleidoscope", "thermal", "cartoon", "twirl", "old_photo"]:
		mark("f_" + k)
		var lst := [FX.make(k)]
		if panel:
			panel._apply(lst)
		else:
			for o in objs:
				ic._write(o, "filters", lst.duplicate(true))
		await frames(44)
	if panel:
		panel._apply([])
	await frames(6)
	mark("filters_fin")

func _settings_window() -> Node:
	for x in root.find_children("*", "", true, false):
		if x.has_method("open_settings") and x.has_method("_select_category"):
			return x
	return null

func _cat_button(mw: Node, id: String) -> Control:
	return mw.find_child("Cat_" + id, true, false) as Control

func scene_ruler() -> void:
	clear_sel()
	var a: Node2D = await board("Ruler", Vector2(1400, 780), PAPER)
	var card: Node2D = api.add_rect(Vector2(520, 390), Vector2(360, 240), 24.0, "Card")
	api.set_props(card, {"fill_color": Color("#2f6df6"), "stroke_width": 0.0})
	var dot: Node2D = api.add_ellipse(Vector2(1000, 330), Vector2(180, 180), "Dot")
	api.set_props(dot, {"fill_color": CORAL, "stroke_width": 0.0})
	await frames(8)
	var r := _srect(card)
	_cursor.position = r.get_center() + Vector2(0, 200)
	await frames(10)
	mark("ruler")
	await click(r.get_center(), 16)
	await frames(10)
	r = _srect(card)
	await drag(r.get_center(), r.get_center() + Vector2(260, -90), 46)
	await frames(10)
	r = _srect(card)
	await drag(r.end, r.end + Vector2(120, 70), 34)
	await frames(16)
	mark("ruler_fin")
	# ajuste: Reglas y guías → estilo
	var mw := _settings_window()
	if mw == null:
		return
	mark("settings")
	var bar := root.find_child("ModernTopBar", true, false)
	var gear: Control = bar.get("btn_settings") if bar else null
	if gear and gear.is_visible_in_tree():
		await click(gear.get_global_rect().get_center(), 18)
		await frames(6)
	if not mw.visible:
		mw.open_settings()
	if mw.has_method("set_dialog_size"):
		mw.set_dialog_size(Vector2(980, 900))
	await frames(16)
	var cb := _cat_button(mw, "regla")
	if cb:
		await click(cb.get_global_rect().get_center(), 18)
	else:
		mw._select_category(3)
	await frames(40)
	mark("settings_fin")

func scene_tablet() -> void:
	var mw := _settings_window()
	if mw == null:
		return
	mark("tablet")
	var cb := _cat_button(mw, "tableta")
	if cb:
		await click(cb.get_global_rect().get_center(), 16)
	else:
		mw._select_category(6)
	await frames(20)
	var pg := mw._cont.get_node_or_null("tableta") as Control
	if pg == null:
		return
	# deja ver la curva y la zona de prueba
	var sc := pg.get_parent()
	while sc and not (sc is ScrollContainer):
		sc = sc.get_parent()
	if sc:
		for i in 24:
			(sc as ScrollContainer).scroll_vertical = int(lerpf(0.0, 300.0, eio(float(i + 1) / 24.0)))
			await process_frame
	await frames(10)
	var gam := pg.find_child("TabletGamma", true, false) as Control
	if gam:
		var gr := gam.get_global_rect()
		var gx := gr.position.x + gr.size.x * 0.3
		await drag(Vector2(gx, gr.get_center().y), Vector2(gr.position.x + gr.size.x * 0.75, gr.get_center().y), 34)
		await frames(14)
	# trazos con presión en la zona de prueba
	var pad: Control = pg._pad
	if pad:
		var pr := pad.get_global_rect()
		for s_i in 2:
			var y0 := pr.position.y + pr.size.y * (0.38 + 0.3 * s_i)
			var p0 := Vector2(pr.position.x + 30, y0)
			await glide(p0, 14)
			_pressure = 0.05
			await btn(p0, true)
			for i in 70:
				var u := float(i + 1) / 70.0
				_pressure = clampf(sin(u * PI) * 0.95 + 0.03, 0.03, 1.0)
				await move(Vector2(lerpf(pr.position.x + 30, pr.end.x - 30, u), y0 + sin(u * TAU * 1.5) * pr.size.y * 0.16), true)
			_pressure = 0.0
			await btn(_cursor.position, false)
			await frames(8)
	await frames(30)
	mw.close_settings()
	await frames(6)
	mark("tablet_fin")

func scene_work() -> void:
	_cursor.visible = false
	var a1: Node2D = await board("Spread · map", Vector2(800, 1100), Color("#0e1a1f"))
	await S.spread_left(a1)
	var a2: Node2D = api.add_artboard(Vector2(800, 1100), "Spread · story")
	a2.global_position = a1.global_position + Vector2(800, 0)
	await S.spread_right(a2)
	var y0 := a1.global_position.y + 1300.0
	var m1: Node2D = api.add_artboard(Vector2(390, 844), "Phone · Welcome")
	m1.global_position = Vector2(a1.global_position.x + 160.0, y0)
	var m2: Node2D = api.add_artboard(Vector2(390, 844), "Phone · Trail")
	m2.global_position = m1.global_position + Vector2(470, 0)
	var m3: Node2D = api.add_artboard(Vector2(390, 844), "Phone · Navigate")
	m3.global_position = m1.global_position + Vector2(940, 0)
	await S.mobile([m1, m2, m3])
	for c in [a1, a2, m1, m2, m3]:
		c.visible = true
	clear_sel()
	cam.zoom = Vector2(0.62, 0.62)
	cam.position = a1.global_position + Vector2(800, 560)
	await frames(20)
	mark("work")
	await frames(40)
	await cam_to(m1.global_position + Vector2(665, 430), 0.72, 75)
	await frames(30)
	await cam_to(m2.global_position + Vector2(195, 380), 1.25, 60)
	await frames(26)
	mark("work_fin")
	mark("dark")
	root.get_node("ThemeManager").set_mode("dark")
	await frames(20)
	await cam_to(m1.global_position + Vector2(665, 430), 0.72, 60)
	await frames(40)
	mark("dark_fin")

func _run() -> void:
	root.get_node("LanguageManager").set_locale("en", false)
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://promo031")
	if not await K.boot("modern"):
		quit(1)
		return
	root.get_node("LanguageManager").set_locale("en", false)
	root.get_node("ThemeManager").set_mode("light")
	canvas = K.canvas
	api = K.api
	ic = root.get_node("InspectorCore")
	cam = canvas.camera
	S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
	var pm := root.get_node_or_null("PerformanceManager")
	if pm:
		pm.set_idle_render(false)
	var layer := CanvasLayer.new()
	layer.layer = 128
	root.add_child(layer)
	_cursor = Sprite2D.new()
	_cursor.texture = load("res://assets/cursor/cursor_default.png")
	_cursor.centered = false
	layer.add_child(_cursor)
	_cursor.position = Vector2(960, 540)
	await frames(20)
	var only := OS.get_environment("PROMO_ONLY")
	if only in ["", "text", "quick"]:
		var t: Node2D = await scene_text()
		if only in ["", "quick"]:
			await scene_quick(t)
	if only in ["", "type3d", "filters"]:
		await scene_type3d()
		await scene_filters()
	if only in ["", "ruler", "tablet"]:
		await scene_ruler()
		await scene_tablet()
	if only in ["", "work"]:
		await scene_work()
	var sv := root.get_node_or_null("SaveManager")
	if sv:
		sv.is_modified = false
	print("RESULT: OK")
	quit(0)
