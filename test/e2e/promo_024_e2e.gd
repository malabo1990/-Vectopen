# =============================================================================
# VÍDEO DE NOVEDADES 0.2.4-beta (~50 s de escenas). Vectopen se graba a sí
# mismo (Movie Maker) mientras este guion usa cada función nueva:
#   luz · fusion · esquinas · tabla · contenedor · componentes · bezier · grosor
# Imprime «MARK <escena> <fotograma>» para cortar y rotular
# (tools/promo/make_promo.py … --set 024).
#   E2E_TIMEOUT=900 E2E_ARGS="--write-movie $HOME/.cache/vectopen_tests/promo024/f.png --fixed-fps 30" \
#       test/run_e2e.sh promo_024_e2e
# PROMO_DEBUG=1: guarda una captura por escena en user://promo024/.
# =============================================================================
extends SceneTree

const Kit = preload("res://test/e2e/lib/campaign_kit.gd")
const INK := Color("#1f1d36")
const VIOLET := Color("#5a4bda")
const CORAL := Color("#ff6b6b")
const AMBER := Color("#ffb547")
const TEAL := Color("#20c5b5")
const LAVENDER := Color("#ecebff")
const PAPER := Color("#fbfaff")

var K
var canvas
var api
var ab: Node2D
var cam: Camera2D
var ic
var _cursor: Sprite2D
var _shot := 0

func _init() -> void:
	_run.call_deferred()
	create_timer(880.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func frames(n: int = 1) -> void:
	for i in n:
		await process_frame

func mark(name: String) -> void:
	print("MARK %s %d" % [name, Engine.get_frames_drawn()])

func dbg(name: String) -> void:
	if OS.get_environment("PROMO_DEBUG") == "1":
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute("user://promo024")
		root.get_texture().get_image().save_png("user://promo024/%02d_%s.png" % [_shot, name])
		_shot += 1

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		var p := (ev as InputEventMouse).position
		Input.warp_mouse(p)
		if _cursor:
			_cursor.position = p
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func move(at: Vector2, held: bool, shift := false) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	mm.shift_pressed = shift
	_send(mm)
	await process_frame

func btn(at: Vector2, down: bool, shift := false) -> void:
	var mb := InputEventMouseButton.new()
	mb.position = at
	mb.global_position = at
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = down
	mb.shift_pressed = shift
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(mb)
	await process_frame

func scr(doc: Vector2) -> Vector2:
	return canvas.get_viewport().get_canvas_transform() * ab.to_global(doc)

func smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func clear_selection() -> void:
	root.get_node("SelectionManager").clear()

func quiet() -> void:
	var sv := root.get_node_or_null("SaveManager")
	if sv:
		sv.is_modified = false

## Cursor visible en la grabación (Movie Maker no ve el del sistema).
func glide(to: Vector2, n: int) -> void:
	var from: Vector2 = _cursor.position if _cursor else to
	for i in n:
		await move(from.lerp(to, smooth(float(i + 1) / n)), false)

## El tablero centrado en el hueco libre entre los paneles de Modern.
func fit_free(target: Node2D, margin := 0.9) -> void:
	var vp: Vector2 = canvas.get_viewport().get_visible_rect().size
	var x0 := 0.0
	var x1 := vp.x
	var y0 := 0.0
	var y1 := vp.y
	for n in ["Layout", "DockedInspector", "ModernTopBar", "ModernNavRail", "ModernBottomToolbar"]:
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
	var avail := Vector2(x1 - x0, y1 - y0) * margin
	var z: float = minf(avail.x / target.artboard_size.x, avail.y / target.artboard_size.y)
	cam.zoom = Vector2(z, z)
	var c2: Vector2 = target.global_position + target.artboard_size / 2.0
	cam.position = c2 + (vp * 0.5 - Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)) / z

func text(pos: Vector2, s: String, size: int, col: Color, weight: int = 700) -> Node2D:
	var t: Node2D = api.add_text(pos, s, size, col)
	await frames(2)
	if weight != 400:
		api.select([t])
		await frames(1)
		ic.apply("font_weight", weight)
		clear_selection()
	return t

func fill(n: Node, c: Color, stroke_w := 0.0, stroke_c := INK) -> void:
	api.set_props(n, {"fill_color": c, "stroke_width": stroke_w, "stroke_color": stroke_c})

## Tablero nuevo para cada escena (el anterior se oculta).
func scene_board(title: String) -> void:
	if ab:
		ab.visible = false
	ab = await K.artboard(Vector2(1600, 900), title, PAPER)
	await frames(2)
	fit_free(ab)
	await frames(3)

func _run() -> void:
	K = Kit.new(self, "user://promo024")
	if not await K.boot("modern"):
		quit(1)
		return
	canvas = K.canvas
	api = K.api
	ic = root.get_node("InspectorCore")
	cam = canvas.get_viewport().get_camera_2d()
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

	await scene_light()
	await scene_blend()
	await scene_corners()
	await scene_table()
	await scene_layout()
	await scene_components()
	await scene_bezier()
	await scene_width()
	quiet()
	print("RESULT: OK")
	quit(0)

# ── 1. Iluminación 2D ────────────────────────────────────────────────────────
func scene_light() -> void:
	await scene_board("Luz")
	var r = api.add_rect(Vector2(560, 520), Vector2(260, 260), 36.0, "Bloque")
	fill(r, CORAL)
	var s = api.add_star(Vector2(930, 470), 150.0, 5, 0.5, "Estrella")
	fill(s, AMBER)
	var c = api.add_ellipse(Vector2(1230, 560), Vector2(220, 220), "Círculo")
	fill(c, TEAL)
	var t = await text(Vector2(420, 120), "Light & shadow", 84, INK, 800)
	t.set_meta("casts_shadow", false)
	var L = api.add_light(Vector2(300, 260), "point", {"energy": 1.4, "radius": 1400.0, "height": 0.45,
		"color": Color(1.0, 0.93, 0.8), "shadow_length": 110.0, "shadow_soft": 0.15, "shadow_fade": 0.85})
	clear_selection()
	await frames(10)
	mark("luz")
	await dbg("luz")
	# la luz recorre un arco: las sombras giran con ella
	var n := 170
	for i in n:
		var a := lerpf(PI * 1.05, PI * 1.95, smooth(float(i) / (n - 1)))
		L.position = Vector2(800, 760) + Vector2(cos(a), sin(a)) * Vector2(700, 560)
		await process_frame
	# luz más rasante y más fría
	for i in 40:
		var e := smooth(float(i + 1) / 40)
		L.lamp_height = lerpf(0.45, 0.3, e)
		L.lamp_color = Color(1.0, 0.93, 0.8).lerp(Color(0.75, 0.85, 1.0), e)
		await process_frame
	await frames(50)
	await dbg("luz_fin")
	mark("luz_fin")

# ── 2. Fusión ────────────────────────────────────────────────────────────────
func scene_blend() -> void:
	await scene_board("Fusión")
	var a = api.add_ellipse(Vector2(330, 470), Vector2(170, 170), "A")
	fill(a, CORAL)
	var b = api.add_star(Vector2(1270, 470), 120.0, 6, 0.5, "B")
	fill(b, VIOLET)
	await text(Vector2(560, 110), "Blend", 84, INK, 800)
	var g = api.make_blend(a, b, {"steps": 0})
	clear_selection()
	await frames(8)
	mark("fusion")
	for k in range(1, 11):
		api.blend_set(g, {"steps": k})
		await frames(9)
	await dbg("fusion")
	# mover un extremo: los pasos se recalculan solos
	var bb: Node2D = b
	var p0 := bb.position
	for i in 80:
		bb.position = p0 + Vector2(0, -sin(smooth(float(i + 1) / 80) * PI) * 230)
		await process_frame
	await frames(40)
	mark("fusion_fin")

# ── 3. Esquinas avanzadas ────────────────────────────────────────────────────
func scene_corners() -> void:
	await scene_board("Esquinas")
	var r = api.add_rect(Vector2(800, 500), Vector2(620, 420), 70.0, "Placa")
	fill(r, VIOLET)
	await text(Vector2(470, 90), "Advanced corners", 72, INK, 800)
	clear_selection()
	await frames(8)
	mark("esquinas")
	for st in [1, 2, 3, 4, 5, 0]:
		r.corner_style = st
		r.queue_redraw()
		await frames(36)
	await frames(20)
	await dbg("esquinas")
	mark("esquinas_fin")

# ── 4. Tablas ────────────────────────────────────────────────────────────────
func scene_table() -> void:
	await scene_board("Tabla")
	await text(Vector2(470, 80), "Real tables", 72, INK, 800)
	var t = api.add_table(Rect2(330, 220, 940, 300), 4, 3,
		[["Product", "Units", "Price"], ["Poster", "120", "€ 4.50"], ["Sticker", "800", "€ 0.90"], ["Mug", "60", "€ 9.00"]])
	await frames(4)
	api.select([t])
	await frames(10)
	mark("tabla")
	await frames(20)
	api.table_insert_row(t)
	api.table_set_cell(t, 4, 0, "Tote bag")
	api.table_set_cell(t, 4, 1, "45")
	api.table_set_cell(t, 4, 2, "€ 12.00")
	await frames(45)
	api.table_insert_col(t, -1, 220.0)
	api.table_set_cell(t, 0, 3, "Total")
	api.table_set_cell(t, 1, 3, "€ 540")
	api.table_set_cell(t, 2, 3, "€ 720")
	api.table_set_cell(t, 3, 3, "€ 540")
	api.table_set_cell(t, 4, 3, "€ 540")
	await frames(45)
	api.table_set(t, {"zebra": true, "header": true})
	await frames(60)
	await dbg("tabla")
	mark("tabla_fin")

# ── 5. Contenedores Auto Layout ──────────────────────────────────────────────
func scene_layout() -> void:
	await scene_board("Contenedor")
	await text(Vector2(420, 80), "Auto Layout containers", 68, INK, 800)
	var cards: Array = []
	var cols := [CORAL, AMBER, TEAL, VIOLET, CORAL, TEAL]
	for i in 6:
		var c = api.add_rect(Vector2(300 + i * 40, 400 + i * 30), Vector2(170, 130), 22.0, "Tarjeta %d" % (i + 1))
		fill(c, cols[i])
		cards.append(c)
	await frames(10)
	mark("contenedor")
	var g = api.make_layout(cards, {"mode": "row", "gap": 24.0, "padding": 28.0})
	await frames(30)
	var AL = load("res://script_gdscript/shapes/auto_layout.gd")
	for m in [{"mode": "grid", "columns": 3}, {"mode": "grid", "columns": 2}, {"mode": "grid", "columns": 3, "gap": 40.0}, {"mode": "row", "gap": 24.0}]:
		var p: Dictionary = AL.params(g)
		p.merge(m, true)
		g.set_meta(AL.META, p)
		AL.apply(g)
		await frames(40)
	api.select([g])
	await frames(40)
	await dbg("contenedor")
	mark("contenedor_fin")

# ── 6. Componentes ───────────────────────────────────────────────────────────
func scene_components() -> void:
	await scene_board("Componentes")
	await text(Vector2(450, 80), "Linked components", 72, INK, 800)
	var badge = api.add_star(Vector2(300, 470), 95.0, 8, 0.72, "Sello")
	fill(badge, AMBER)
	var inst = api.make_symbol([badge], "Sello")
	var sym: String = api.symbol_of(inst)
	await frames(6)
	mark("componentes")
	var copies: Array = [inst]
	for i in 4:
		var cp = api.place_symbol(sym, Vector2(560 + i * 250, 470))
		copies.append(cp)
		await frames(12)
	await frames(15)
	# editar UNA copia cambia todas
	var one = copies[2] if copies.size() > 2 else copies[0]
	api.select([one])
	await frames(10)
	if one == null:
		mark("componentes_fin")
		return
	var shp: Node = one
	for n in one.find_children("*", "Node2D", true, false):
		if "fill_color" in n:
			shp = n
	api.select([shp])
	await frames(5)
	for i in 30:
		ic.apply("fill_color", AMBER.lerp(TEAL, smooth(float(i + 1) / 30)))
		await process_frame
	await frames(40)
	await dbg("componentes")
	mark("componentes_fin")

# ── 7. Convertir en trazado Bézier ───────────────────────────────────────────
func scene_bezier() -> void:
	await scene_board("Bezier")
	await text(Vector2(430, 80), "Convert to Bézier path", 68, INK, 800)
	var p = api.add_polygon(Vector2(800, 500), 230.0, 6)
	fill(p, CORAL, 6.0, INK)
	api.select([p])
	await frames(10)
	mark("bezier")
	await frames(15)
	var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	CMA.execute("to_bezier", root)
	await frames(20)
	var path = canvas.current_tool.get("edit_path") if canvas.current_tool else null
	if path is Path2D:
		var cv: Curve2D = (path as Path2D).curve
		# un nodo se convierte en curva y se estira
		var i0 := 0
		var base := cv.get_point_position(i0)
		for i in 70:
			var e := smooth(float(i + 1) / 70)
			cv.set_point_position(i0, base + Vector2(0, -120) * e)
			cv.set_point_in(i0, Vector2(-140, 0) * e)
			cv.set_point_out(i0, Vector2(140, 0) * e)
			path.queue_redraw()
			await process_frame
	await frames(60)
	await dbg("bezier")
	canvas.switch_tool("move")
	mark("bezier_fin")

# ── 8. Grosor con Mayús + arrastrar ──────────────────────────────────────────
func scene_width() -> void:
	await scene_board("Grosor")
	await text(Vector2(430, 80), "Live stroke width", 72, INK, 800)
	var s = api.add_star(Vector2(800, 520), 260.0, 5, 0.48, "Estrella")
	fill(s, LAVENDER, 3.0, VIOLET)
	canvas.switch_tool("star")
	await frames(3)
	api.select([s])
	await frames(10)
	mark("grosor")
	var at := scr(Vector2(800, 520))
	await glide(at, 20)
	await btn(at, true, true)
	for i in range(1, 61):
		await move(at + Vector2(0, -i * 3.2), true, true)
	for i in range(1, 31):
		await move(at + Vector2(0, -192 + i * 3.0), true, true)
	await btn(at + Vector2(0, -102), false, true)
	await frames(60)
	await dbg("grosor")
	canvas.switch_tool("move")
	mark("grosor_fin")
