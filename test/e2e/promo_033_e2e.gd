# =============================================================================
# VÍDEO 0.3.3 (2 minutos). Cada escena se dibuja y se maneja dentro de la app y
# se graba a 60 fps en 4K. Solo novedades de la 0.3.3: Repetir, arte procedural,
# suavizar, desplazar, recortar, relleno inteligente, fusión con 500 pasos,
# persona 3D, patrones sobre fotos e idiomas en vivo.
#   bash tools/promo/rec_033.sh 91 petal          → fotogramas + marks.txt
#   STEP=15 bash tools/promo/rec_033.sh 91 petal  → solo unos pocos, para revisar
#   bash tools/promo/rec_033.sh 91 t_repeat es    → escenas con texto, por idioma
# Hereda de promo_032 el ratón, la página limpia y la cámara.
# =============================================================================
extends "res://test/e2e/promo_032_e2e.gd"

const INK := Color("#0d0c12")
const PAPER := Color("#f4efe4")
const RED := Color("#ff4b2e")
const BLUE := Color("#2438ff")
const YEL := Color("#ffb800")
const MINT := Color("#b9e6d3")
const PINK := Color("#ffb3c7")
const GREEN := Color("#0f5c4a")
const C := Vector2(960, 540)

var LANGV := "en"
var STEP := 1
var RP
var RH

func T(en: String, es: String) -> String:
	return es if LANGV == "es" else en

func tick(k := 1) -> void:
	for i in k:
		await process_frame
		if not rec:
			continue
		n += 1
		print("CUR %d %.2f %.2f %d" % [n - 1, pos.x, pos.y, held])
		if (n - 1) % STEP != 0:
			continue
		RenderingServer.force_draw(false)
		var im := root.get_texture().get_image()
		var f := "%s/f%05d.jpg" % [OUT, n - 1]
		pend.append(WorkerThreadPool.add_task(func() -> void:
			im.convert(Image.FORMAT_RGB8)
			im.save_jpg(f, 0.92)))
		while pend.size() > 10:
			WorkerThreadPool.wait_for_task_completion(pend.pop_front())

func _run() -> void:
	PART = OS.get_environment("PART")
	OUT = OS.get_environment("OUT")
	LANGV = OS.get_environment("LANGV") if OS.get_environment("LANGV") != "" else "en"
	STEP = maxi(1, int(OS.get_environment("STEP")))
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	OB = load("res://script_gdscript/shapes/object_brush.gd")
	TPH = load("res://script_gdscript/tools/move/text_path_handles.gd")
	RP = load("res://script_gdscript/shapes/repeat.gd")
	RH = load("res://script_gdscript/tools/move/repeat_handles.gd")
	root.get_node("LanguageManager").set_locale(LANGV, false)
	if not await K.boot("modern" if PART in ["ui", "langs"] else "smart"):
		quit(1)
		return
	api = K.api
	ic = K.ic
	root.get_node("LanguageManager").set_locale(LANGV, false)
	root.get_node("ThemeManager").set_mode("light")
	root.get_node("PerformanceManager").set_idle_render(false)
	S = load("res://test/e2e/lib/showcase_kit.gd").new(K)
	root.get_node("UIScaleService").set_scale(2.0, false)
	var sc := root.get_node_or_null("SmartCursor")
	if sc:
		for q in [sc] + sc.find_children("*", "", true, false):
			if q is CanvasLayer or q is CanvasItem:
				q.visible = false
	await K.frames(20)
	if not has_method("p_" + PART):
		print("RESULT: no hay escena ", PART)
		quit(1)
		return
	await call("p_" + PART)
	for t in pend:
		WorkerThreadPool.wait_for_task_completion(t)
	print("RESULT: OK")
	quit(0)

# ── ayudas ──────────────────────────────────────────────────────────────────
func out3(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)
func out5(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 5.0)
## Tramo a..b de t, de 0 a 1.
func seg(t: float, a: float, b: float) -> float:
	return clampf((t - a) / (b - a), 0.0, 1.0)

## Cambia parámetros sin pasar por el historial (un paso por fotograma).
func rset(g: Node2D, d: Dictionary) -> void:
	RP._apply_params(g, (g.get_meta(RP.META) as Dictionary).merged(d, true))

func aset(g: Node2D, d: Dictionary) -> void:
	var a = api.Art
	var p: Dictionary = (g.get_meta(a.META) as Dictionary).duplicate(true)
	p.merge(a.clean(String(p["type"]), d), true)
	a.write(g, p)

func shape(cv: Curve2D, col: Color, name: String, closed := true, sw := 0.0) -> Node2D:
	var p: Node2D = api.add_curve(cv, closed, name)
	api.set_props(p, {"stroke_width": sw})
	if closed:
		p.fill_color = col
	else:
		p.stroke_color = col
	return p

func petal_curve(w: float, h: float, tip := 0.5) -> Curve2D:
	var cv := Curve2D.new()
	cv.add_point(Vector2(0, h * 0.5), Vector2(w * 0.35, 0), Vector2(-w * 0.35, 0))
	cv.add_point(Vector2(-w * 0.5, h * (0.5 - tip)), Vector2(0, h * 0.3), Vector2(0, -h * 0.3))
	cv.add_point(Vector2(0, -h * 0.5), Vector2(-w * 0.12, h * 0.12), Vector2(w * 0.12, h * 0.12))
	cv.add_point(Vector2(w * 0.5, h * (0.5 - tip)), Vector2(0, -h * 0.3), Vector2(0, h * 0.3))
	return cv

## Hoja con las dos puntas finas: en corona no se pisan unas a otras.
func leaf_curve(w: float, h: float) -> Curve2D:
	var cv := Curve2D.new()
	cv.add_point(Vector2(0, h * 0.5), Vector2(w * 0.08, -h * 0.10), Vector2(-w * 0.08, -h * 0.10))
	cv.add_point(Vector2(-w * 0.5, -h * 0.14), Vector2(0, h * 0.26), Vector2(0, -h * 0.17))
	cv.add_point(Vector2(0, -h * 0.5), Vector2(-w * 0.16, h * 0.10), Vector2(w * 0.16, h * 0.10))
	cv.add_point(Vector2(w * 0.5, -h * 0.14), Vector2(0, -h * 0.17), Vector2(0, h * 0.26))
	return cv

## Punto de la página → punto global (la página no empieza en el origen).
func gl(q: Vector2) -> Vector2:
	return api.artboard().global_transform * q

func tap(p: Vector2) -> void:
	await glide(p, 6)
	await btn(true)
	await btn(false)
	await K.frames(6)

func put(nd: Node2D, at: Vector2) -> void:
	if "doc_position" in nd:
		nd.doc_position = DVec2.from_v2(at)
	nd.position = at

# ── escenas: apertura ───────────────────────────────────────────────────────
## Un hilo, y luego cientos: la cámara se aleja en el montaje.
func p_open() -> void:
	await page("Open", INK)
	var g: Node2D = api.make_art("string_art", null, {"amount": 6, "freq": 2.0, "width": 1.6, "size": 96, "colors": ["f4efe4", "ff4b2e", "ffb800", "2438ff"], "bg": "0d0c12"})
	print("ARTE ", api.art_params(g))
	api.select([])
	await K.frames(6)
	rec = true
	for i in 320:
		var t := i / 60.0
		aset(g, {"amount": int(lerpf(6, 420, eio(seg(t, 0.3, 4.4)))), "freq": 2.0 + 3.0 * eio(seg(t, 1.8, 6.4)), "angle": -40.0 + 70.0 * out3(t / 6.5)})
		await tick()

# ── Repetir ─────────────────────────────────────────────────────────────────
func p_t_repeat() -> void:
	await page("Repeat", RED)
	var w: Node2D = await S.text(Vector2(0, 0), T("REPEAT", "REPITE"), 330, PAPER, "Anton", 0, 6.0)
	await K.frames(6)
	var box: Rect2 = ic._mt._global_rect(w)
	var h := 330.0 * 0.90
	var base := C - box.size * 0.5
	put(w, base)
	await K.frames(4)
	var g: Node2D = api.make_repeat([w], {"mode": "grid", "cols": 1, "rows": 1, "gap_x": 40.0, "gap_y": 0.0})
	api.select([])
	var g0: Vector2 = g.position
	print("TITULO ", box, " ", RP.unit_box(g))
	var uh: float = RP.unit_box(g).size.y
	rec = true
	await tick(24)
	for i in 156:
		var t := i / 60.0
		var rows := 1 + 2 * int(floor(minf(t / 0.16, 4.0)))
		var gap := lerpf(-uh * 0.995, -uh * 0.40, out5(seg(t, 0.0, 1.5))) + 7.0 * sin(t * 2.4) * seg(t, 1.0, 1.6)
		var cols := 1 if t < 1.25 else 3
		rset(g, {"rows": rows, "gap_y": gap, "cols": cols, "shift": lerpf(34.0, 50.0, eio(seg(t, 1.25, 2.9))) if cols > 1 else 0.0, "gap_x": 60.0})
		put(g, g0 - Vector2((RP.unit_box(g).size.x + 60.0) if cols > 1 else 0.0, (rows - 1) * 0.5 * (uh + gap)))
		await tick()

## Un pétalo → una flor: la cápsula de copias, el radio y el original.
func p_petal() -> void:
	await page("Petal", YEL)
	var cvs := petal_curve(150, 400)
	var p := shape(cvs, RED, "Petal")
	put(p, C - Vector2(0, 205))
	await K.frames(4)
	var g: Node2D = api.make_repeat([p], {"mode": "radial", "count": 1, "radius": 205.0})
	K.canvas.switch_tool("move")
	api.select([g])
	api.set_props(p, {"opacity": 0.62})
	await K.frames(8)
	var z: float = K.canvas.get_viewport().get_canvas_transform().get_scale().x
	var pill := func() -> Vector2: return scr(RH.layout(g, z)["pills"][0]["center"])
	print("PILL ", pill.call(), " ", RP.params(g))
	await move(Vector2(1500, 900))
	rec = true
	mark("pill")
	await tick(6)
	await glide(pill.call(), 30)
	await btn(true)
	var a := pos
	for i in 84:
		await move(a + Vector2(7.0 * 15.4 * eio(float(i + 1) / 84), 0))
	await btn(false)
	await tick(10)
	mark("edit")
	api.select([])
	await glide(Vector2(1560, 930), 26)
	# el original cambia: forma, color y anillos; todas las copias con él
	for i in 200:
		var t := i / 60.0
		var k := 1.0 - exp(-4.0 * t) * cos(6.5 * t)
		var q := petal_curve(150 + 60 * k, 400 - 60 * k * sin(t * 1.5), 0.5 + 0.18 * sin(t * 2.0))
		for j in q.point_count:
			p.curve.set_point_position(j, q.get_point_position(j))
			p.curve.set_point_in(j, q.get_point_in(j))
			p.curve.set_point_out(j, q.get_point_out(j))
		p.fill_color = RED.lerp(BLUE, eio(seg(t, 1.1, 1.9))).lerp(Color("#d81e8c"), eio(seg(t, 2.3, 3.0)))
		RP.rebuild(g)
		await tick()
	mark("fin")

# ── título de la versión ────────────────────────────────────────────────────
func p_title() -> void:
	await page("Title", INK)
	var t: Node2D = await S.text(Vector2(0, 0), "0.3.3", 1500, PAPER, "Anton", 0, 0.0)
	await K.frames(8)
	var b: Rect2 = ic._mt._global_rect(t)
	put(t, C - b.size * 0.5 + Vector2(0, 40))
	await K.frames(4)
	var g: Node2D = api.make_art("contours", null, {"levels": 26, "width": 5.0, "amp": 10, "freq": 3.0, "colors": ["f4efe4", "ffb800", "ffb3c7"], "bg": "ff4b2e"})
	print("MASCARA ", api.make_mask(t, [g]))
	api.select([])
	await K.frames(10)
	rec = true
	for i in 200:
		var u := i / 60.0
		aset(g, {"amp": 8.0 + 34.0 * out3(u / 3.0), "freq": 3.4 - 0.5 * out3(u / 3.3)})
		await tick()

# ── Repetir: caleidoscopio, trazado, etiqueta ───────────────────────────────
## Cada anillo es su propia repetición en espejo: así los solapes son iguales
## a los dos lados.
func p_kaleido() -> void:
	await page("Mirror", GREEN)
	# (el centro del espejo está siempre a un lado de las piezas: se colocan a la
	# izquierda del centro y, con ejes impares, cada una cae en medio de su sector)
	var def := [[[[430, 700, Color("#1d8a5f"), 0.5], [300, 520, Color("#0d4a3c"), 0.5], [120, 260, RED, 0.5]], 980.0], [[[270, 540, MINT, 0.5], [180, 400, BLUE, 0.5], [80, 220, PINK, 0.5]], 640.0],
		[[[150, 380, PINK, 0.5], [100, 270, RED, 0.5], [46, 140, YEL, 0.5]], 360.0], [[[62, 200, PAPER, 0.5], [30, 110, RED, 0.5]], 150.0]]
	var at := func(r: float, a: float) -> Vector2: return C + Vector2(0, -r).rotated(a)
	var reps: Array = []
	var all: Array = []
	for d: Array in def:
		var parts: Array = []
		for q in d[0]:
			parts.append(shape(leaf_curve(q[0], q[1]), q[2], "Leaf"))
		all.append(parts)
	var pose := func(t: float) -> void:
		for k in def.size():
			var r: float = def[k][1]
			for j in all[k].size():
				var n: Node2D = all[k][j]
				put(n, at.call(r + 26.0 * sin(t * 1.9 + r), -PI / 2.0))
				n.rotation = -PI / 2.0 + 0.34 * sin(t * 1.8 + r * 0.01) * (0.5 if r > 900.0 else 1.0) + 0.16 * j * sin(t * 1.2)
	pose.call(0.0)
	await K.frames(4)
	for parts in all:
		reps.append(api.make_repeat(parts, {"mode": "mirror", "axes": 1, "axis_gap": 0.0, "axis_angle": 0.0}))
	api.select([])
	await K.frames(6)
	rec = true
	for i in 250:
		var t := i / 60.0
		pose.call(t)
		var ax: int = [1, 3, 5, 7, 7][mini(int(t / 0.5), 4)]
		for g in reps:
			for j in 2:
				# el centro del espejo, siempre en el centro de la página
				var bx: Rect2 = RP.unit_box(g)
				var p: Dictionary = RP.params(g)
				p["axis_gap"] = _gap_to(bx, (g.get_global_transform().affine_inverse() * gl(C)))
				put(g, g.position + g.get_parent().get_global_transform().affine_inverse().basis_xform(gl(C) - g.get_global_transform() * RP.mirror_center(p, bx)))
				rset(g, {"axes": ax, "axis_gap": p["axis_gap"]})
		await tick()

func _gap_to(box: Rect2, at: Vector2) -> float:
	# separación para que el eje vertical pase por `at`
	return 2.0 * (at.x - box.end.x)

## Guirnalda: una rama con dos hojas y una baya, repetida por la curva.
func p_along() -> void:
	await page("Along", PINK)
	var parts: Array = []
	for d in [[-1, GREEN], [1, Color("#1d8a5f")]]:
		var l := shape(petal_curve(62, 190, 0.45), d[1], "Leaf")
		l.rotation = 0.95 * float(d[0])
		put(l, Vector2(300 + 96 * float(d[0]), 300 - 62))
		parts.append(l)
	var be := disc(Vector2(300, 236), 44, RED, "Berry")
	parts.append(be)
	var pts := func(t: float) -> Array:
		var out: Array = []
		for k in 9:
			var x := -240.0 + 300.0 * k
			out.append(Vector2(x, 540 + (270.0 * eio(seg(t, 0.4, 1.9))) * sin(k * 1.05 + t * 1.7) + 70.0 * sin(k * 0.5 - t)))
		return out
	var guide: Node2D = shape(S.smooth_curve(pts.call(0.0)), INK, "Guide", false, 0.0)
	await K.frames(4)
	var g: Node2D = api.make_repeat(parts, {"mode": "path", "count": 2, "orient": true}, guide)
	api.select([])
	var stem: Node2D = shape(S.smooth_curve(pts.call(0.0)), GREEN, "Stem", false, 9.0)
	stem.get_parent().move_child(stem, 0)
	print("TRAZADO ", RP.params(g), " hojas ", RP.copies(g).size())
	await K.frames(4)
	var copy_curve := func(c2: Curve2D, gn: Node2D) -> void:
		for j in c2.point_count:
			gn.curve.set_point_position(j, c2.get_point_position(j))
			gn.curve.set_point_in(j, c2.get_point_in(j))
			gn.curve.set_point_out(j, c2.get_point_out(j))
	rec = true
	for i in 240:
		var t := i / 60.0
		var c2: Curve2D = S.smooth_curve(pts.call(t))
		copy_curve.call(c2, RP.guide_of(g))
		copy_curve.call(c2, stem)
		var sw := 0.95 + 0.34 * sin(t * 2.6) * seg(t, 0.6, 1.4)
		parts[0].rotation = -sw
		parts[1].rotation = sw
		parts[0].fill_color = GREEN.lerp(BLUE, eio(seg(t, 1.9, 2.7)))
		parts[1].fill_color = Color("#1d8a5f").lerp(Color("#5c6cff"), eio(seg(t, 1.9, 2.7)))
		be.fill_color = RED.lerp(YEL, eio(seg(t, 1.9, 2.7)))
		rset(g, {"count": 2 + int(20.0 * eio(seg(t, 0.05, 1.4)))})
		await tick()

## Etiquetas de jabón hechas solo con Repetir: rosetón, sol, orla y rombos.
func p_label() -> void:
	var ab := await page("Labels", Color("#e9dfcc"), true, Vector2(3840, 2160))
	var names := [["ROSA", "N\u00ba 1", YEL, Color("#d81e8c"), Color("#7a0f4d")], ["OLIVA", "N\u00ba 2", Color("#bfd8a0"), GREEN, Color("#123b2e")], ["MARE", "N\u00ba 3", Color("#ffc9a8"), BLUE, Color("#141b6b")]]
	var petals: Array = []
	var reps: Array = []
	for k in 3:
		var d: Array = names[k]
		var x: float = 720.0 + 1200.0 * k
		var card: Node2D = S.rrect(Vector2(x, 1080), Vector2(1080, 1760), 36.0, d[2], "Label")
		var p := shape(petal_curve(210, 340, 0.5), d[3], "Petal")
		api.set_props(p, {"opacity": 0.62})
		put(p, Vector2(x, 760 - 205))
		await K.frames(2)
		var r: Node2D = api.make_repeat([p], {"mode": "radial", "count": 16, "radius": 205.0})
		petals.append(p)
		reps.append(r)
		var c0 := disc(Vector2(x, 760), 150, d[2], "Eye")
		var c1 := disc(Vector2(x, 760), 66, d[4], "Pupil")
		# orla de puntos en cuadrícula arriba y abajo
		for y in [300.0, 1850.0]:
			var q := disc(Vector2(x - 460, y), 26, d[4], "Bead")
			api.make_repeat([q], {"mode": "grid", "cols": 20, "rows": 2, "gap_x": 22.4, "gap_y": 22.0, "shift": 50.0})
		var ti: Node2D = await S.text(Vector2(x - 400, 1240), d[0], 330, d[4], "Playfair Display", 700, 0.0)
		await K.frames(3)
		put(ti, Vector2(x - ic._mt._global_rect(ti).size.x * 0.5, 1235))
		var s1: Node2D = await S.text(Vector2(x - 400, 1660), d[1] + "   \u2014   " + T("SOAP BAR", "JAB\u00d3N") + "   \u2014   100 g", 44, d[4], "Inter", 600, 5.0)
		await K.frames(3)
		put(s1, Vector2(x - ic._mt._global_rect(s1).size.x * 0.5, 1665))
	api.select([])
	await K.frames(10)
	rec = true
	for i in 310:
		var t := i / 60.0
		for k in 3:
			var u := t - 0.12 * k
			var w := 210.0 + 46.0 * sin(u * 2.4)
			var q := petal_curve(w, 340.0 - 40.0 * sin(u * 2.4), 0.5 + 0.16 * sin(u * 1.7))
			var p: Node2D = petals[k]
			for j in q.point_count:
				p.curve.set_point_position(j, q.get_point_position(j))
				p.curve.set_point_in(j, q.get_point_in(j))
				p.curve.set_point_out(j, q.get_point_out(j))
			RP.rebuild(reps[k])
		await tick()

# ── Generar ─────────────────────────────────────────────────────────────────
func p_t_generate() -> void:
	await page("Generate", PAPER)
	var t: Node2D = await S.text(Vector2(0, 0), T("GENERATE", "GENERA"), 560 if LANGV == "en" else 700, INK, "Anton", 0, 2.0)
	await K.frames(8)
	var b: Rect2 = ic._mt._global_rect(t)
	put(t, C - b.size * 0.5)
	await K.frames(4)
	var kinds := [["flow_field", {"colors": ["ffd9a0", "ff9b71", "f25f5c", "ff4b2e", "ffb800"], "bg": "1f1633", "cell": 13.0, "width": 7.0}],
		["contours", {"levels": 22, "width": 5.0, "colors": ["f4efe4", "ffb800", "ff4b2e"], "bg": "2438ff"}],
		["voronoi", {"cell": 92.0, "gap": 7.0, "colors": ["0f5c4a", "ff4b2e", "ffb3c7", "2438ff", "ffb800"], "bg": "0d0c12"}], ["op_art", {"cell": 40.0, "colors": ["0d0c12"], "bg": "ffb3c7"}],
		["low_poly", {"cell": 90.0, "colors": ["12355b", "2438ff", "61a5a6", "b9e6d3", "ffb800", "ff4b2e"], "bg": "12355b"}]]
	var g: Node2D = api.make_art(kinds[0][0], null, kinds[0][1])
	print("MASCARA ", api.make_mask(t, [g]))
	api.select([])
	await K.frames(8)
	rec = true
	for i in 210:
		var u := i / 60.0
		var k := mini(int(u / 0.5), 4)
		if i % 30 == 0 and i > 0 and i / 30 < 5:
			api.art_set(g, {"type": kinds[k][0]})
			api.art_set(g, kinds[k][1])
			api.select([])
		var v := u - 0.5 * k
		match String(kinds[k][0]):
			"flow_field": aset(g, {"amp": 60 + 50 * v, "angle": 60 * v})
			"contours": aset(g, {"amp": 10 + 30 * v, "freq": 2.2 + v})
			"voronoi": aset(g, {"round": 45 + 90 * v, "gap": 7 + 14 * v})
			"op_art": aset(g, {"amp": 40 + 100 * v, "angle": 40 * v})
			"low_poly": aset(g, {"amp": 45 + 20 * v, "rand": 80 - 30 * v})
		await tick()

## El panel de verdad: se arrastran los números y el dibujo responde.
func p_flow() -> void:
	await page("Flow", Color("#1f1633"), false)
	var g: Node2D = api.make_art("flow_field", null, {"cell": 13.0, "width": 6.0, "amp": 25, "freq": 0.8, "colors": ["ffd9a0", "ff9b71", "f25f5c", "a23b72", "4b2a63"], "bg": "1f1633"})
	api.select([g])
	for x in root.find_children("ButtonPatterns", "Button", true, false):
		if (x as Control).is_visible_in_tree():
			await tap(x.get_global_rect().get_center())
			break
	await K.frames(12)
	var panel: Control = null
	for q in root.find_children("*", "Control", true, false):
		var sc: Script = q.get_script()
		if sc and String(sc.resource_path).ends_with("pattern_panel.gd") and q.is_visible_in_tree():
			panel = q
	print("PANEL ", panel, " ", panel.get_global_rect() if panel else "")
	if panel == null:
		return
	# solo el panel de patrones: Capas, fuera de cuadro
	for q in root.find_children("*", "PanelContainer", true, false):
		if q != panel and q.is_visible_in_tree() and not q.is_ancestor_of(panel) and not panel.is_ancestor_of(q) and q.get_global_rect().size.y > 300 and q.get_global_rect().size.x < 1000:
			print("OCULTA ", q.name, " ", q.get_global_rect())
			q.visible = false
	var center := func(c: Control) -> Vector2: return c.get_global_rect().get_center()
	await tap(center.call(panel.find_child("Tab_art", true, false)))
	await K.frames(20)
	print("PANEL ", panel.get_global_rect(), " ", K.canvas.get_viewport().get_canvas_transform())
	var art: Control = panel.find_child("ArtPage", true, false)
	var see := func(c: Control) -> void:
		var q: Node = c.get_parent()
		while q:
			if q is ScrollContainer:
				q.ensure_control_visible(c)
			q = q.get_parent()
	var fl: Dictionary = art.get("_f")
	print("CAMPOS ", fl.keys())
	# la galería, en la categoría del dibujo elegido
	var cat: OptionButton = panel.find_child("ArtCategory", true, false)
	for i in cat.item_count:
		cat.select(i)
		cat.item_selected.emit(i)
		await K.frames(2)
		if panel.find_child("Gen_flow_field", true, false) and (panel.find_child("Gen_flow_field", true, false) as Control).is_visible_in_tree():
			break
	await K.frames(20)
	see.call(fl["width"])
	await K.frames(6)
	await move(center.call(panel) + Vector2(-500, 260))
	rec = true
	mark("panel")
	await tick(20)
	for d in [["amp", 60.0], ["freq", 100.0]]:
		if not fl.has(d[0]):
			continue
		var c: Control = fl[d[0]]
		await glide(center.call(c), 24)
		mark("arrastra=" + String(d[0]))
		await btn(true)
		var a := pos
		for i in 74:
			await move(a + Vector2(float(d[1]) * eio((i + 1) / 74.0), 0))
		await btn(false)
		await tick(8)
	mark("paleta")
	for nm in ["Pal_Neón", "Pal_Océano", "Pal_Bauhaus"]:
		var b: Control = panel.find_child(nm, true, false)
		if b == null:
			print("SIN ", nm)
			continue
		see.call(b)
		await K.frames(1)
		await glide(center.call(b), 24)
		await btn(true)
		await tick(3)
		await btn(false)
		await tick(26)

## Mural de carteles: cada uno con un generador distinto y todos vivos.
const WALL := [
	["JAZZ", "ht_radial", {"cell": 30.0, "colors": ["0d0c12"], "bg": "ffb800"}, "0d0c12", "Anton"],
	["OPERA", "guilloche", {"amount": 70, "width": 1.6, "colors": ["ffb3c7", "ff4b2e", "ffd9a0"], "bg": "3a0f2b"}, "ffd9a0", "Playfair Display"],
	["METRO", "op_art", {"cell": 34.0, "colors": ["f4efe4"], "bg": "2438ff"}, "f4efe4", "Bebas Neue"],
	["TERRA", "contours", {"levels": 20, "width": 2.6}, "7a2e1d", "Oswald"],
	["RADIO", "ht_concentric", {"cell": 26.0, "colors": ["ff4b2e"], "bg": "f4efe4"}, "ff4b2e", "Anton"],
	["SOLAR", "flow_field", {"cell": 11.0, "width": 5.0}, "ffd9a0", "Bebas Neue"],
	["FORMA", "geometric", {"cell": 124.0}, "1d1d1f", "Anton"],
	["OPTICA", "moire", {"cell": 15.0, "width": 6.0, "colors": ["0f5c4a"], "bg": "b9e6d3"}, "0f5c4a", "Oswald"],
	["CORAL", "organic_dots", {"cell": 24.0, "colors": ["7a2e1d", "ff4b2e", "ffb3c7", "ffb800"], "bg": "fff1e2"}, "7a2e1d", "Playfair Display"],
	["CINEMA", "string_art", {"amount": 240, "width": 1.2, "freq": 3}, "e8eef7", "Bebas Neue"],
	["PIANO", "ht_linear", {"cell": 22.0, "amp": 40, "colors": ["f4efe4"], "bg": "0d0c12"}, "f4efe4", "Playfair Display"],
	["CRISTAL", "low_poly", {"cell": 84.0}, "12355b", "Anton"]]

func p_wall() -> void:
	var ab := await page("Wall", Color("#d8d2c4"), true, Vector2(3840, 2160))
	var arts: Array = []
	var pw := 600.0
	var ph := 1000.0
	for k in WALL.size():
		var d: Array = WALL[k]
		var c := Vector2(20 + 640 * (k % 6) + pw * 0.5, 50 + 1060 * int(k / 6.0) + ph * 0.5)
		var bg := Color(String(d[2].get("bg", {"contours": "fbf3e7", "flow_field": "1f1633", "geometric": "f4efe4", "string_art": "0e1420", "low_poly": "eaf2ef"}.get(d[1], "ffffff"))))
		var card: Node2D = S.rrect(c, Vector2(pw, ph), 0.0, bg, "Poster")
		var r: Node2D = S.rrect(c + Vector2(0, -90), Vector2(pw - 60, ph - 240), 0.0, bg, "Frame")
		await K.frames(1)
		arts.append(api.make_art(d[1], r, d[2]))
		var t: Node2D = await S.text(Vector2(c.x - pw * 0.5 + 30, c.y + ph * 0.5 - 200), d[0], 150 if d[4] != "Playfair Display" else 118, Color(String(d[3])), d[4], 0, 0.0)
		await K.frames(1)
		var hh: float = ic._mt._global_rect(t).size.y
		put(t, Vector2(c.x - pw * 0.5 + 30, c.y + ph * 0.5 - 100 - hh * 0.5))
		var s: Node2D = await S.text(Vector2(c.x + pw * 0.5 - 170, c.y + ph * 0.5 - 118), "N\u00ba %02d\n2026\u201327" % (k + 1), 24, Color(String(d[3])), "Inter", 600, 0.5)
	api.select([])
	await K.frames(10)
	rec = true
	for i in 480:
		var t := i / 60.0
		var w := sin(t * 1.5)
		aset(arts[0], {"contrast": 55 + 25 * w, "angle": 45 + 12 * t})
		aset(arts[1], {"angle": 14 * t, "amp": 55 + 20 * w})
		aset(arts[2], {"amp": 60 + 40 * w, "angle": 10 * t})
		aset(arts[3], {"amp": 14 + 10 * w, "freq": 2.2 + 0.5 * sin(t * 0.8)})
		aset(arts[4], {"contrast": 55 + 25 * w, "angle": 20 * t})
		aset(arts[5], {"amp": 60 + 40 * w, "angle": 18 * t})
		aset(arts[7], {"angle": 6 + 5 * w})
		aset(arts[8], {"freq": 2.2 + 0.7 * w})
		aset(arts[9], {"freq": 2.5 + 0.8 * t / 4.0, "angle": 12 * t})
		aset(arts[10], {"amp": 40 + 45 * w, "freq": 3 + 0.4 * t})
		await tick()

## El busto de mármol pasa a tinta: la trama se afina delante de ti.
func p_bust() -> void:
	await page("Bust", BLUE)
	var im: Node2D = api.add_image(OS.get_environment("HOME") + "/.cache/vectopen_promo033/src/busto_1500.jpg", C, "Bust")
	await K.frames(10)
	var sz: Vector2 = im.get_rect().size * im.scale
	im.scale *= 1240.0 / sz.x
	await K.frames(4)
	var br: Rect2 = ic._mt._global_rect(im)
	put(im, im.position + gl(C + Vector2(0, 110)) - br.get_center())
	await K.frames(6)
	print("FOTO ", ic._mt._global_rect(im))
	rec = true
	await tick(1)
	var g: Node2D = api.make_art("ht_classic", im, {"cell": 60.0, "angle": 45, "contrast": 62, "colors": ["2438ff"], "bg": "f4efe4", "tone": "image"})
	print("ARTE ", api.art_params(g))
	api.select([])
	im.visible = false
	for x in [340.0, 1580.0]:
		S.rrect(Vector2(x, 540), Vector2(16, 1120), 0.0, BLUE, "Edge")
	api.select([])
	for i in 280:
		var t := i / 60.0
		aset(g, {"cell": lerpf(64.0, 13.0, out3(seg(t, 0.0, 2.2))), "angle": 45.0 - 30.0 * out3(t / 4.0)})
		await tick()

# ── Suavizar, recortar, desplazar ───────────────────────────────────────────
var _rng := RandomNumberGenerator.new()

## La misma curva dibujada con pulso malo: muchos nodos y temblor.
func shaky(c: Curve2D, amp: float, step := 7.0, closed := true, wander := 0.7) -> Curve2D:
	c.bake_interval = 2.0
	var out := Curve2D.new()
	var l := c.get_baked_length()
	var n0 := maxi(6, int(l / step))
	var drift := Vector2.ZERO
	for i in n0 + (0 if closed else 1):
		drift = drift * 0.72 + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * amp * wander
		out.add_point(c.sample_baked(l * i / n0, true) + drift + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * amp * (1.0 - wander))
	return out

func nodes_in(list: Array) -> int:
	var k := 0
	for nd in list:
		k += nd.curve.point_count
		if "subpaths" in nd:
			for sp in nd.subpaths:
				k += sp.point_count
	return k

## Precalcula `suavizar` de 0 a 100 para un objeto: [[curva, subtrazados], …]
func smooth_steps(nd: Node2D, list: Array) -> Array:
	var out: Array = []
	for a in list:
		if a <= 0:
			out.append([nd.curve, nd.subpaths])
			continue
		var r: Dictionary = api._Geometry.smoothed(nd, float(a), {})
		var cs: Array = r["curves"].duplicate()
		if not r["changed"] or cs.is_empty():
			out.append(out[-1])
			continue
		var first = cs.pop_front()
		var subs: Array[Curve2D] = []
		subs.assign(cs)
		out.append([first, subs])
	return out

func p_t_smooth() -> void:
	_rng.seed = 5
	await page("Smooth", MINT)
	var t: Node2D = await S.text(Vector2(0, 0), T("SMOOTH", "SUAVIZA"), 700, GREEN, "Anton", 0, 4.0)
	await K.frames(8)
	var b: Rect2 = ic._mt._global_rect(t)
	put(t, C - b.size * 0.5)
	await K.frames(4)
	var g: Node2D = api.text_to_curves(t)
	await K.frames(4)
	var ls: Array = g.find_children("*", "Node2D", true, false).filter(func(x): return x is VectorPath)
	# temblor fino; intensidad y semilla elegidas para que cada palabra acabe limpia
	var fin: bool = T("en", "es") == "en"
	_rng.seed = 8 if fin else 5
	var amounts := range(0, 81 if fin else 41, 4 if fin else 2)
	var steps: Array = []
	for l in ls:
		l.curve = shaky(l.curve, 4.5 if fin else 6.0, 7.0, true, 0.0 if fin else 0.1)
		var subs: Array[Curve2D] = []
		for q in l.subpaths:
			subs.append(shaky(q, 1.6 if fin else 2.0, 7.0, true, 0.0 if fin else 0.1))
		l.subpaths = subs
		steps.append(smooth_steps(l, amounts))
	api.select([])
	await K.frames(6)
	rec = true
	for i in 190:
		var u := eio(seg(i / 60.0, 0.5, 2.0))
		var k := int(round(u * (amounts.size() - 1)))
		for j in ls.size():
			ls[j].curve = steps[j][k][0]
			ls[j].subpaths = steps[j][k][1]
		if i % 2 == 0:
			print("MARK %d nodos=%d" % [n, nodes_in(ls)])
		await tick()

func whale() -> Array:
	var body: Array = [[-640, 20], [-585, -95], [-400, -190], [-130, -232], [150, -188], [370, -100], [500, -48], [578, -128], [560, -262], [668, -212], [812, -262], [734, -106], [610, 26], [430, 118], [150, 196], [-150, 218], [-420, 186], [-590, 112]]
	var fin: Array = [[-210, 118], [-190, 250], [-110, 352], [-20, 380], [-30, 270], [-70, 128]]
	var mouth: Array = [[-642, 18], [-540, 20], [-430, 34], [-330, 78]]
	var p1: Array = [[-560, 74], [-440, 104], [-320, 142], [-240, 176]]
	var p2: Array = [[-520, 112], [-420, 142], [-320, 178], [-262, 202]]
	return [body, fin, mouth, p1, p2].map(func(l): return l.map(func(v): return Vector2(v[0], v[1])))

func ring_curve(pts: Array, closed := true) -> Curve2D:
	# Catmull-Rom → Bézier
	var cv := Curve2D.new()
	var m := pts.size()
	for i in m:
		var p0: Vector2 = pts[(i - 1 + m) % m] if closed else pts[maxi(i - 1, 0)]
		var p2: Vector2 = pts[(i + 1) % m] if closed else pts[mini(i + 1, m - 1)]
		var h: Vector2 = (p2 - p0) / 6.0
		cv.add_point(pts[i], -h, h)
	return cv

## Una ballena de un trazo tembloroso → curva limpia → ondas en el agua.
func p_line() -> void:
	_rng.seed = 11
	await page("Line", BLUE)
	var parts := whale()
	var ls: Array = []
	var steps: Array = []
	var amounts := range(0, 57, 2)
	for k in 5:
		var cl := k < 2
		var l := shape(shaky(ring_curve(parts[k], cl), 7.5, 8.0, cl), Color(0, 0, 0, 0), "Line", cl, 16.0 if k < 3 else 9.0)
		l.stroke_color = PAPER
		put(l, C + Vector2(-60, 0))
		ls.append(l)
		steps.append(smooth_steps(l, amounts))
	var eye := disc(C + Vector2(-60 - 380, -62), 30, PAPER, "Eye")
	api.select([])
	await K.frames(6)
	rec = true
	mark("suave")
	for i in 150:
		var u := eio(seg(i / 60.0, 0.6, 1.9))
		var k := int(round(u * (amounts.size() - 1)))
		for j in 5:
			ls[j].curve = steps[j][k][0]
			ls[j].subpaths = steps[j][k][1]
		print("MARK %d nodos=%d" % [n, nodes_in(ls)])
		await tick()
	# desplazar: cada onda es un trazado nuevo a distancia exacta del cuerpo
	mark("ondas")
	ls[0].fill_color = PAPER
	ls[1].fill_color = PAPER
	ls[1].stroke_color = BLUE
	for j in [2, 3, 4]:
		ls[j].stroke_color = BLUE
	eye.fill_color = BLUE
	var cols := [Color("#2f45ff"), Color("#4a63ff"), Color("#6d86ff"), Color("#93a9ff"), Color("#b9e6d3"), Color("#ffb3c7"), Color("#ff8b6a"), RED, Color("#d92f2a"), Color("#a81f3f"), Color("#5e1746"), INK]
	var parent: Node = ls[0].get_parent()
	var bands: Array = []
	for i in 210:
		for q in bands:
			q.free()
		bands.clear()
		var t := i / 60.0
		for k in range(cols.size() - 1, -1, -1):
			var d := (k + 1) * 86.0 * out3(seg(t, 0.10 * k, 0.10 * k + 1.5)) + 14.0 * sin(t * 3.0 - k * 0.7) * seg(t, 0.4, 1.4)
			if d < 3.0:
				continue
			var o: Node2D = api._Geometry.offset_node(ls[0], d, {"join": "round"})
			if o == null:
				continue
			o.fill_color = cols[k]
			o.stroke_width = 0.0
			parent.add_child(o)
			parent.move_child(o, bands.size())
			bands.append(o)
		await tick()

## Ocho círculos; el ratón recorre el borde y quedan los pétalos del logotipo.
func p_trim() -> void:
	await page("Trim", INK)
	var cs: Array = []
	for k in 8:
		var c := disc(C + Vector2(0, -205).rotated(TAU * k / 8.0), 410, Color(0, 0, 0, 0), "Circle", PAPER, 9.0)
		cs.append(c)
	api.select([])
	await K.frames(6)
	K.canvas.switch_tool("trim")
	await K.frames(6)
	print("HERRAMIENTA ", K.canvas.current_tool.get_class_name())
	var at := func(a: float, r := 388.0) -> Vector2: return scr(gl(C + Vector2(0, -r).rotated(a)))
	await move(at.call(-0.35, 560.0))
	rec = true
	mark("recorte")
	await tick(12)
	await glide(at.call(0.0), 24)
	await btn(true)
	for i in 96:
		await move(at.call(TAU * 1.0 * eio((i + 1) / 96.0)))
	await btn(false)
	mark("hecho")
	await tick(6)
	K.canvas.switch_tool("move")
	api.select([])
	await glide(at.call(0.4, 620.0), 24)
	print("QUEDAN ", api.page_paths().size())
	# se rellena: ya es un logotipo
	var regs: Array = api.fill_regions()
	regs.sort_custom(func(a, b2): return (a["point"] - gl(C)).angle() < (b2["point"] - gl(C)).angle())
	print("ZONAS ", regs.size())
	var mp: Dictionary = api.fill_map()
	var pal := [RED, YEL, PINK, MINT, BLUE]
	mark("relleno")
	for i in regs.size():
		var p: Vector2 = regs[i]["point"]
		var ring := int((p - gl(C)).length() / 90.0)
		api.smart_fill([int(regs[i]["index"])], pal[(ring + (i % 2)) % pal.size()], {"map": mp})
		api.select([])
		if i % maxi(1, int(regs.size() / 30.0)) == 0:
			await tick()
	await tick(100)

# ── Rellenar ────────────────────────────────────────────────────────────────
func ripple_fill(mp: Dictionary, at: Vector2, pal: Array, turn: int) -> void:
	api.smart_fill([at], pal[turn % pal.size()], {"map": mp})
	api.select([])

func p_t_fill() -> void:
	await page("Fill", PAPER)
	var t: Node2D = await S.text(Vector2(0, 0), T("FILL", "RELLENA"), 700, INK, "Anton", 0, 10.0)
	await K.frames(8)
	var b: Rect2 = ic._mt._global_rect(t)
	put(t, C - b.size * 0.5)
	await K.frames(4)
	var g: Node2D = api.text_to_curves(t)
	await K.frames(4)
	var ls: Array = g.find_children("*", "Node2D", true, false).filter(func(x): return x is VectorPath)
	for l in ls:
		l.fill_color = Color(0, 0, 0, 0)
		l.stroke_color = INK
		l.stroke_width = 9.0
	# líneas que cruzan las letras: más zonas que rellenar
	for k in 3:
		var pts: Array = []
		for i in 9:
			pts.append(Vector2(-80 + 260 * i, 400 + 140 * k + 46 * sin(i * 0.9 + k * 1.4)))
		shape(S.smooth_curve(pts), INK, "Cut", false, 9.0)
	api.select([])
	K.canvas.switch_tool("smart_fill")
	await K.frames(20)
	print("HERRAMIENTA ", K.canvas.current_tool.get_class_name())
	var mp: Dictionary = api.fill_map()
	var pal := [RED, YEL, BLUE, PINK, GREEN, MINT]
	var br: Rect2 = ic._mt._global_rect(g)
	var last := -1
	var turn := 0
	var way := func(u: float) -> Vector2: return Vector2(lerpf(br.position.x - 40, br.end.x + 40, u), br.get_center().y + br.size.y * 0.36 * sin(u * PI * (7.0 if LANGV == "en" else 11.0)))
	await move(scr(way.call(0.0)) + Vector2(-60, 80))
	rec = true
	await tick(20)
	await glide(scr(way.call(0.0)), 14)
	mark("barrido")
	held = 1
	for i in 130:
		var u := eio((i + 1) / 130.0)
		for q in 3:
			var at: Vector2 = way.call(lerpf(eio(i / 130.0), u, (q + 1) / 3.0))
			var f: int = api._SmartFill.Map.face_at(mp, at, 0.0)
			# solo dentro de las letras
			if f >= 0 and f != last and float(mp["faces"][f]["area"]) < 90000.0 and ls.any(func(l): return api._SmartFill.Src.covers_point(l, at) if false else _inside(l, at)):
				api.smart_fill([f], pal[turn % pal.size()], {"map": mp, "keep": true})
				api.select([])
				turn += 1
				last = f
		pos = scr(way.call(u)) / root.content_scale_factor if false else scr(way.call(u))
		await tick()
	held = 0
	mark("resto")
	# lo que quedaba, de golpe («Rellenar todo»)
	for i in mp["faces"].size():
		var q2: Vector2 = api._SmartFill.Map.inner_point(mp["faces"][i])
		if ls.any(func(l): return _inside(l, q2)):
			api.smart_fill([i], pal[(turn + i) % pal.size()], {"map": mp, "keep": true})
			api.select([])
			if i % 3 == 0:
				await tick()
	await tick(50)

func _inside(l: Node2D, at: Vector2) -> bool:
	var q := l.get_global_transform().affine_inverse() * at
	var odd := false
	for c in [l.curve] + Array(l.subpaths):
		if Geometry2D.is_point_in_polygon(q, c.get_baked_points()):
			odd = not odd
	return odd

const SUN := Vector2(1290, 430)
func hill(k: int, x: float, t := 0.0) -> float:
	match k:
		0: return 560 - 90 * sin(x * 0.0021 + 0.5) - 26 * sin(x * 0.006)
		1: return 640 + 60 * sin(x * 0.0026 + 2.4) + 34 * sin(t) * sin(x * 0.0033)
		2: return 740 - 62 * sin(x * 0.0024 + 0.2) + 40 * sin(t * 1.2 + 1.0) * sin(x * 0.0027 + 1.0) * minf(t, 1.0)
		_: return 880 + 40 * sin(x * 0.0022 + 3.6)

## Trozo de loma entre dos x.
func hill_curve(k: int, xa: float, xb: float, t := 0.0) -> Curve2D:
	var pts: Array = []
	var m := maxi(2, int((xb - xa) / 110.0))
	for i in m + 1:
		var x := lerpf(xa, xb, float(i) / m)
		pts.append(Vector2(x, hill(k, x, t)))
	return S.smooth_curve(pts)

const TREES := [[330, 800, 96, 460], [440, 850, 118, 560], [214, 850, 84, 360], [1640, 905, 128, 640], [1764, 940, 104, 500]]

func tree_poly(d: Array) -> PackedVector2Array:
	var c := petal_curve(d[2], d[3], 0.4)
	var out := PackedVector2Array()
	for q in c.get_baked_points():
		out.append(q + Vector2(d[0], d[1] - d[3] * 0.5 + 60))
	return out

## Tramos visibles de una línea: lo que queda detrás de un ciprés se quita.
func visible_runs(pts: PackedVector2Array) -> Array:
	var polys: Array = TREES.map(tree_poly)
	var out: Array = []
	var cur: Array = []
	for i in pts.size():
		var hid: bool = polys.any(func(q): return Geometry2D.is_point_in_polygon(pts[i], q))
		if hid:
			if cur.size() > 0:
				cur.append(pts[i])
				out.append(cur)
				cur = []
		else:
			if cur.is_empty() and i > 0:
				cur.append(pts[i - 1])
			cur.append(pts[i])
	if cur.size() > 1:
		out.append(cur)
	return out

## Curva suave por una lista densa de puntos.
func dense(run: Array) -> Curve2D:
	var step := maxi(1, int(run.size() / 8.0))
	var few: Array = []
	for i in range(0, run.size(), step):
		few.append(run[i])
	if (few[-1] as Vector2).distance_to(run[-1]) > 1.0:
		if few.size() > 2 and (few[-1] as Vector2).distance_to(run[-1]) < 20.0:
			few.pop_back()
		few.append(run[-1])
	return S.smooth_curve(few) if few.size() > 2 else _seg(few[0], few[-1])

## Paisaje toscano a línea → relleno a clic y arrastrando → la línea se mueve
## y el color la sigue.
func p_fill() -> void:
	await page("Tuscany", PAPER)
	var add_line := func(cv: Curve2D, nm: String, closed := false) -> Node2D:
		var l := shape(cv, Color(0, 0, 0, 0) if closed else INK, nm, closed, 5.0)
		l.stroke_color = INK
		return l
	var frame := Curve2D.new()
	for q in [Vector2(-12, -12), Vector2(1932, -12), Vector2(1932, 1092), Vector2(-12, 1092)]:
		frame.add_point(q)
	add_line.call(frame, "Frame", true)
	# sol: arcos por encima del horizonte
	for r in [110.0, 180.0, 260.0]:
		var pl := PackedVector2Array()
		for i in 181:
			var q: Vector2 = SUN + Vector2.DOWN.rotated(TAU * i / 180.0) * r
			if q.y < hill(0, q.x) + 4.0:
				pl.append(q)
		if pl.size() > 178:
			disc(SUN, r * 2.0, Color(0, 0, 0, 0), "Sun", INK, 5.0)
			continue
		for run in visible_runs(pl):
			add_line.call(dense(run), "Sun")
	for i in 22:
		var a := TAU * i / 22.0 + 0.07
		var d := Vector2.RIGHT.rotated(a)
		var p := SUN + d * 256.0
		if p.y > hill(0, p.x):
			continue
		var pl := PackedVector2Array()
		var q := p
		while q.x > -40 and q.x < 1960 and q.y > -40 and q.y < hill(0, q.x) + 4.0:
			pl.append(q)
			q += d * 6.0
		for run in visible_runs(pl):
			if run.size() > 4:
				add_line.call(_seg(run[0], run[-1]), "Ray")
	var hills: Array = []
	for k in 4:
		var pl := PackedVector2Array()
		for i in 700:
			pl.append(Vector2(-30.0 + 3.0 * i, hill(k, -30.0 + 3.0 * i)))
		for run in visible_runs(pl):
			if run.size() < 5:
				continue
			hills.append([k, run[0].x, run[-1].x, add_line.call(hill_curve(k, run[0].x, run[-1].x), "Hill")])
	# viñas: surcos en abanico en la loma de delante
	var rows: Array = []
	for i in 13:
		var x0 := 210.0 + 74.0 * i
		var x1 := -620.0 + 250.0 * i
		var a0 := Vector2(x0, hill(2, x0) - 5.0)
		var pl := PackedVector2Array()
		for j in 200:
			var q: Vector2 = a0.lerp(Vector2(x1, 1120.0), j / 199.0)
			pl.append(q)
			if q.y > hill(3, q.x) + 4.0:
				break
		for run in visible_runs(pl):
			if run.size() > 6:
				rows.append([run[0], add_line.call(_seg(run[0], run[-1]), "Row"), is_equal_approx(run[0].x, a0.x)])
	for d: Array in TREES:
		var l: Node2D = add_line.call(petal_curve(d[2], d[3], 0.4), "Cypress", true)
		put(l, Vector2(d[0], d[1] - d[3] * 0.5 + 60))
	api.select([])
	K.canvas.switch_tool("smart_fill")
	await K.frames(20)
	var mp: Dictionary = api.fill_map()
	var pts: Array = []
	var ids: Array = api._SmartFill.Map.visible_faces(mp)
	var org: Vector2 = gl(Vector2.ZERO)
	for i in ids:
		pts.append([i, api._SmartFill.Map.inner_point(mp["faces"][i]) - org])
	print("ZONAS ", pts.size())
	var col := func(q: Vector2) -> Color:
		for l in api.page_paths():
			if String(l.name).begins_with("Cypress") and _inside(l, q + org):
				return Color("#0c3b33") if (q.x - l.position.x) < 0 else Color("#0f5c4a")
		var ds := q.distance_to(SUN)
		if q.y < hill(0, q.x):
			if ds < 110: return Color("#fff3d6")
			if ds < 180: return Color("#ffd166")
			if ds < 260: return Color("#ffb03a")
			var a := int(floor((q - SUN).angle() / (TAU / 22.0) - 0.05 + 22.0))
			var far := clampf((ds - 260.0) / 1200.0, 0.0, 1.0)
			return (Color("#ff8f4a") if a % 2 == 0 else Color("#ff7a45")).lerp(Color("#d8345f") if a % 2 == 0 else Color("#c22a5c"), far)
		if q.y < hill(1, q.x): return Color("#8a3a7c")
		if q.y < hill(2, q.x): return Color("#c98a2b") if int(q.x / 400.0) % 2 == 0 else Color("#d99a34")
		if q.y < hill(3, q.x):
			return Color("#7fae5a") if int(roundf((q.x + (q.y - 740.0) * 1.6) / 74.0)) % 2 == 0 else Color("#4f8a4a")
		return Color("#1f5d46")
	var order: Array = []
	var fill_at := func(e: Array) -> void:
		if order.has(e[0]):
			return
		order.append(e[0])
		api.smart_fill([int(e[0])], col.call(e[1]), {"map": mp, "keep": true})
		api.select([])
	var face := func(q: Vector2) -> void:
		var f: int = api._SmartFill.Map.face_at(mp, q + org, 0.0)
		if f >= 0:
			fill_at.call([f, q])
	# sin el resaltado de la herramienta Mover (con Relleno inteligente no sale)
	process_frame.connect(func() -> void: ic._mt._hover_shape = null)
	await move(scr(gl(Vector2(1500, 980))))
	rec = true
	mark("clics")
	# tres clics: el sol, de dentro afuera
	for q in [SUN + Vector2(10, 10), SUN + Vector2(-130, 60), SUN + Vector2(-190, -110)]:
		await glide(scr(gl(q)), 20)
		held = 1
		face.call(q)
		await tick(4)
		held = 0
		await tick(5)
	mark("arrastre")
	var way: Array = [Vector2(1080, 200), Vector2(1290, 90), Vector2(1560, 200), Vector2(1800, 420), Vector2(1500, 560), Vector2(1100, 600), Vector2(600, 330), Vector2(120, 180), Vector2(80, 440), Vector2(500, 620), Vector2(1000, 660), Vector2(1700, 640), Vector2(1500, 760), Vector2(1000, 790), Vector2(500, 760), Vector2(200, 860), Vector2(700, 860), Vector2(1200, 840), Vector2(1300, 1000), Vector2(600, 1000)]
	var cv: Curve2D = S.smooth_curve(way)
	cv.bake_interval = 4.0
	await glide(scr(gl(way[0])), 16)
	held = 1
	var tot := cv.get_baked_length()
	for i in 200:
		var u0 := eio(i / 200.0)
		var u1 := eio((i + 1) / 200.0)
		for q in 6:
			face.call(cv.sample_baked(tot * lerpf(u0, u1, (q + 1) / 6.0)))
		pos = scr(gl(cv.sample_baked(tot * u1)))
		await tick()
	held = 0
	mark("todo")
	var from := cv.sample_baked(tot)
	pts.sort_custom(func(a, b2): return (a[1] as Vector2).distance_to(from) < (b2[1] as Vector2).distance_to(from))
	for i in pts.size():
		fill_at.call(pts[i])
		if i % 5 == 4:
			await tick()
	await tick(16)
	mark("sigue")
	K.canvas.switch_tool("move")
	api.select([])
	for i in 200:
		var t := i / 60.0
		for h in hills:
			if h[0] != 2:
				continue
			var c2 := hill_curve(2, h[1], h[2], t * 1.9)
			for j in c2.point_count:
				h[3].curve.set_point_position(j, c2.get_point_position(j))
				h[3].curve.set_point_in(j, c2.get_point_in(j))
				h[3].curve.set_point_out(j, c2.get_point_out(j))
		for r in rows:
			if r[2]:
				r[1].curve.set_point_position(0, Vector2(r[0].x, hill(2, r[0].x, t * 1.9) - 5.0))
		api._SmartFill.sync_now()
		await tick()

func _seg(a: Vector2, b: Vector2) -> Curve2D:
	var c := Curve2D.new()
	c.add_point(a)
	c.add_point(b)
	return c

# ── Fusionar ────────────────────────────────────────────────────────────────
## 500 pasos entre dos palabras: una estela que se mueve entera.
func p_t_blend() -> void:
	await page("Blend", Color("#1a0b3d"))
	var w := T("BLEND", "FUSIONA")
	var a: Node2D = await S.text(Vector2(0, 0), w, 120, Color("#2438ff"), "Anton", 0, 2.0)
	var b: Node2D = await S.text(Vector2(0, 0), w, 620, RED, "Anton", 0, 6.0)
	await K.frames(8)
	var sa: Vector2 = ic._mt._global_rect(a).size
	var sb: Vector2 = ic._mt._global_rect(b).size
	put(a, Vector2(1650, 60))
	put(b, C - sb * 0.5 + Vector2(-60, 120))
	await K.frames(4)
	var g: Node2D = api.make_blend(a, b, {"steps": 500})
	var top: Node2D = await S.text(Vector2(0, 0), w, 620, PAPER, "Anton", 0, 6.0)
	await K.frames(4)
	put(top, b.position)
	print("FUSION ", g, " ", api.Blend.params(g) if g else "")
	api.select([])
	await K.frames(8)
	rec = true
	for i in 260:
		var t := i / 60.0
		var u := out3(seg(t, 0.0, 1.3))
		put(a, Vector2(C.x, C.y) - sa * 0.5 + Vector2(780.0 * cos(-0.9 + t * 0.9), 430.0 * sin(-0.9 + t * 0.9)) * u + Vector2(-60, 120) * (1.0 - u))
		a.queue_redraw()
		api.Blend.sync_now()
		await tick()

## Tubo de 500 pasos por una guía viva, cogido con el ratón.
func p_ribbon() -> void:
	await page("Ribbon", Color("#ffe3d3"))
	var a := disc(Vector2(200, 300), 250, PINK, "A")
	var b := disc(Vector2(1700, 800), 250, BLUE, "B")
	for q in [[a, Color("#ff4b2e"), Color("#ffd166")], [b, Color("#7b2cff"), Color("#5ff0d0")]]:
		var gr := Gradient.new()
		gr.colors = PackedColorArray([q[1], q[2]])
		api.set_props(q[0], {"fill_gradient": gr, "fill_gradient_type": "linear", "fill_gradient_angle": 90.0})
	var pts := func(t: float, m: Vector2) -> Array:
		return [Vector2(250, 800 + 40 * sin(t)), Vector2(330, 320 + 50 * sin(t * 1.3)), Vector2(760, 230 + 60 * cos(t * 1.1)), Vector2(900, 640 + 60 * sin(t * 0.9)), Vector2(620, 860), Vector2(520, 560 + 50 * cos(t)), Vector2(1080, 300 + 60 * sin(t * 1.2)), Vector2(1380, 640 + 80 * cos(t * 1.4)), m]
	var end := func(t: float) -> Vector2:
		return Vector2(1690, 330) + Vector2(110 * sin(t * 1.5), 330 * (1.0 - cos(t * 1.5)) * 0.5)
	var spine: Node2D = shape(S.smooth_curve(pts.call(0.0, end.call(0.0))), INK, "Spine", false, 0.0)
	await K.frames(4)
	var g: Node2D = api.make_blend(a, b, {"steps": 500, "orient": true}, spine)
	print("FUSION ", g, " ", api.Blend.params(g) if g else "")
	api.select([])
	await K.frames(8)
	rec = true
	for i in 280:
		var t := i / 60.0
		var c2: Curve2D = S.smooth_curve(pts.call(t, end.call(t)))
		var sp: Node2D = api.Blend.spine_of(g)
		for j in c2.point_count:
			sp.curve.set_point_position(j, c2.get_point_position(j))
			sp.curve.set_point_in(j, c2.get_point_in(j))
			sp.curve.set_point_out(j, c2.get_point_out(j))
		put(a, c2.get_point_position(0))
		put(b, c2.get_point_position(c2.point_count - 1))
		api.Blend.sync_now()
		pos = scr(gl(end.call(t)))
		held = 1
		await tick()

# ── Persona 3D → dibujo ─────────────────────────────────────────────────────
var MQ

func pose_mix(a: String, b: String, k: float) -> Dictionary:
	var pa: Dictionary = MQ.pose_copy(a)
	var pb: Dictionary = MQ.pose_copy(b)
	var out := {}
	for j in pa.keys() + pb.keys():
		var x: Array = pa.get(j, [0, 0, 0])
		var y: Array = pb.get(j, [0, 0, 0])
		out[j] = [lerpf(x[0], y[0], k), lerpf(x[1], y[1], k), lerpf(x[2], y[2], k)]
	return out

const DANCE := ["run", "jump", "hero", "jump", "wave", "run", "jump", "hero"]
func dance(t: float) -> Dictionary:
	var u := fposmod(t, DANCE.size() - 1.0)
	var i := int(u)
	return pose_mix(DANCE[i], DANCE[i + 1], eio(seg(u - i, 0.15, 0.85)))

func set_pose(m: Node2D, p: Dictionary, yaw: float) -> void:
	var d: Dictionary = m.mannequin.duplicate(true)
	d["pose"] = p
	m.set_mannequin(d)
	m.model_rotation = Vector3(0, yaw, 0)

func p_person() -> void:
	MQ = load("res://script_gdscript/shapes/mannequin3d.gd")
	await page("Pose", INK)
	var t0: Node2D = await S.text(Vector2(0, 0), T("POSE", "POSA"), 760, PAPER, "Anton", 0, 30.0)
	await K.frames(8)
	put(t0, C - ic._mt._global_rect(t0).size * 0.5)
	var m: Node2D = api.add_mannequin(C + Vector2(0, 20), "run", 1240.0)
	api.select([])
	m.light_preset = "Estudio"
	m.mannequin_color = YEL
	m.size = Vector2(1500, 1500)
	m.camera_distance = 3.2 * 1500.0 / 960.0
	put(m, C + Vector2(0, 90))
	await K.frames(20)
	rec = true
	for i in 200:
		var t := i / 60.0
		set_pose(m, dance(t * 1.25), 28.0 + 40.0 * sin(t * 1.1))
		await process_frame
		await tick()

func p_trace() -> void:
	MQ = load("res://script_gdscript/shapes/mannequin3d.gd")
	await page("Trace", INK)
	var cols := [YEL, PINK, RED, MINT, Color("#6d86ff")]
	var ms: Array = []
	for k in 5:
		var m: Node2D = api.add_mannequin(Vector2(230 + 365 * k, 505), "run", 800.0)
		# más aire alrededor: los brazos no se salen del encuadre
		m.size = Vector2(1400, 1150)
		m.camera_distance = 3.2 * 1150.0 / 800.0
		put(m, Vector2(230 + 365 * k, 505))
		ms.append(m)
	await K.frames(20)
	var parent: Node = ms[0].get_parent()
	var MT = load("res://script_gdscript/shapes/model_trace.gd")
	var old: Array = []
	for m in ms:
		m.modulate.a = 0.0
	api.select([])
	rec = true
	for i in 300:
		var t := i / 60.0
		for q in old:
			q.free()
		old.clear()
		for k in 5:
			if t < 0.22 * k:
				continue
			set_pose(ms[k], dance(t * 1.1 + k * 1.0), -34.0 + 17.0 * k + 26.0 * sin(t * 1.2 + k))
		await process_frame
		for k in 5:
			if t < 0.22 * k:
				continue
			var g: Node2D = MT.to_vectors(ms[k], {"detail": 0.2, "width": 4.0, "color": INK, "fill": cols[k]})
			if g:
				# siluetas limpias: solo los pliegues largos
				for l in g.get_children():
					if not l.closed and (l.curve as Curve2D).get_baked_length() < 90.0 or l.closed and l.stroke_width > 0.0 and l.curve.get_baked_length() < 240.0:
						g.remove_child(l)
						l.free()
				parent.add_child(g)
				old.append(g)
		await tick()

# ── Patrones sobre una foto ─────────────────────────────────────────────────
func p_chair() -> void:
	await page("Chair", Color("#949494"))
	print("PATRONES ", api.pattern_ids())
	var made: Array = []
	for k in 5:
		var ns: Array = [S.rrect(Vector2(400, 400), Vector2(480, 480), 0.0, [GREEN, PAPER, BLUE, YEL, Color("#3a0f2b")][k], "Tile")]
		var o := Vector2(160, 160)
		match k:
			0, 4:
				for q in [Vector2(120, 120), Vector2(360, 360)]:
					ns.append_array(flower(o + q, PINK if k == 0 else RED, YEL if k == 0 else PINK, 112.0))
				for q in [Vector2(360, 120), Vector2(120, 360)]:
					for e in 4:
						var l := shape(leaf_curve(26, 74), MINT if k == 0 else YEL, "Leaf")
						put(l, o + q + Vector2(0, -40).rotated(TAU * e / 4.0 + PI / 4.0))
						l.rotation = TAU * e / 4.0 + PI / 4.0
						ns.append(l)
			1:
				for e in 4:
					ns.append(S.rrect(o + Vector2(30 + 120 * e, 240), Vector2(60, 480), 0.0, RED, "Stripe"))
			2:
				for e in 16:
					if (e % 4 + int(e / 4.0)) % 2 == 0:
						ns.append(S.rrect(o + Vector2(60 + 120 * (e % 4), 60 + 120 * int(e / 4.0)), Vector2(120, 120), 0.0, MINT, "Check"))
			3:
				for e in 16:
					var c := Vector2(60 + 120 * (e % 4), 60 + 120 * int(e / 4.0))
					ns.append(disc(o + c, 104, [INK, RED, PAPER, BLUE][(e % 4 + int(e / 4.0) * 3) % 4], "Dot"))
					ns.append(disc(o + c, 46, YEL, "Dot"))
		await K.frames(2)
		made.append(api.pattern_from_selection(ns, 0.0))
		for q in ns:
			q.free()
	print("PROPIOS ", made)
	var ims: Array = []
	for j in 2:
		var im: Node2D = api.add_image(OS.get_environment("HOME") + "/.cache/vectopen_promo033/src/sillon_16x9.jpg", C, "Chair")
		await K.frames(10)
		im.scale *= 1920.0 / (im.get_rect().size * im.scale).x
		await K.frames(4)
		put(im, im.position + gl(C) - ic._mt._global_rect(im).get_center())
		ims.append(im)
	# encima, la misma foto en gris y multiplicada: devuelve pliegues y botones
	api.add_filter(ims[1], "black_white")
	api.add_filter(ims[1], "exposure", {"exposure": 0.85})
	api.set_prop(ims[1], "blend_mode", "Multiplicar")
	ims[1].visible = false
	api.select([])
	await K.frames(6)
	var P = load("res://script_gdscript/shapes/patterns.gd")
	rec = true
	await tick(40)
	ims[1].visible = true
	for k in made.size():
		mark("patron")
		for i in 64:
			var t := i / 60.0
			P.apply(ims[0], made[k], {"mode": "normal", "zone": "color", "color": Color8(206, 160, 58), "range": 32.0, "relief": 35.0, "keep": 0.0, "scale": 1.05 - 0.35 * out3(t / 0.9), "rot": -5.0})
			await tick()

func flower(o: Vector2, col: Color, eye: Color, r: float) -> Array:
	var out: Array = []
	for k in 8:
		var p := shape(leaf_curve(r * 0.52, r * 0.86), col, "Leaf")
		put(p, o + Vector2(0, -r * 0.55).rotated(TAU * k / 8.0))
		p.rotation = TAU * k / 8.0
		out.append(p)
	out.append(disc(o, r * 0.42, eye, "Eye"))
	return out

# ── Idiomas ─────────────────────────────────────────────────────────────────
func p_langs() -> void:
	var ab: Node2D = await K.artboard(W, "Poster", BLUE)
	await K.look_at(ab, 0.62)
	var parts := whale()
	for k in range(11, -1, -1):
		var cols := [Color("#2f45ff"), Color("#4a63ff"), Color("#6d86ff"), Color("#93a9ff"), Color("#b9e6d3"), Color("#ffb3c7"), Color("#ff8b6a"), RED, Color("#d92f2a"), Color("#a81f3f"), Color("#5e1746"), INK]
		var l := shape(ring_curve(parts[0]), cols[k], "Wave %d" % (k + 1))
		put(l, C + Vector2(-60, 0))
		var o: Node2D = api._Geometry.offset_node(l, (k + 1) * 72.0, {"join": "round"})
		l.curve = o.curve
		o.free()
	var w := shape(ring_curve(parts[0]), PAPER, T("Whale", "Ballena"))
	put(w, C + Vector2(-60, 0))
	api.select([w])
	await K.frames(20)
	rec = true
	for l in ["en", "es", "fr", "de", "pt", "ru", "zh", "ja", "hi", "ar"]:
		root.get_node("LanguageManager").set_locale(l, false)
		mark("idioma=" + l)
		await tick(24)

# ── Fondo del cierre ────────────────────────────────────────────────────────
func p_end() -> void:
	await page("End", INK)
	var g: Node2D = api.make_art("string_art", null, {"amount": 420, "freq": 5.0, "width": 1.2, "size": 160, "colors": ["f4efe4", "ff4b2e", "ffb800", "2438ff"], "bg": "0d0c12"})
	api.select([])
	await K.frames(6)
	rec = true
	for i in 500:
		var t := i / 60.0
		aset(g, {"freq": 5.0 - 3.0 * eio(t / 9.0), "angle": 30.0 + 40.0 * t / 8.0})
		await tick()
