## Hoja con TODOS los generadores de arte procedural (motor solo, sin lienzo):
## cada uno dibuja algo, es reproducible con su semilla, cambia con otra, no se
## sale del marco y no pasa de su límite de piezas. Guarda art_sheet/*.png.
extends SceneTree
var fails := 0
func check(n: String, ok: bool, extra := "") -> void:
	fails += int(not ok)
	print("%s %s%s" % ["PASS" if ok else "FAIL", n, "  [%s]" % extra if extra != "" else ""])

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var E = load("res://script_gdscript/shapes/art_engine.gd")
	var out := "user://art_sheet/"
	DirAccess.make_dir_recursive_absolute(out)
	var size := Vector2(1000, 700)
	var jobs: Array = []   # [nombre, id, ajustes]
	for id in E.ids():
		var kinds: Array = E._extra(id).get("kinds", [])
		if kinds.is_empty():
			jobs.append([id, id, {}])
		for k in kinds:
			jobs.append([id + "·" + k[0], id, {"kind": k[0]}])
	jobs.append(["ht_classic·3 tintas", "ht_classic", {"inks": 3, "colors": ["#00a0c6", "#d6246e", "#f5c400"], "size": 80}])
	jobs.append(["moire·recto", "moire", {"amp": 0}])
	jobs.append(["voronoi·en estrella", "voronoi", {"clip": star(size)}])
	jobs.append(["ht_classic·en estrella", "ht_classic", {"clip": star(size), "cell": 9.0}])
	jobs.append(["ht_spiral·cruz", "ht_spiral", {"shape": "cross", "tone": "linear"}])
	var cw := 330
	var ch := 231
	var cols := 5
	var sheet := Image.create(cols * (cw + 10), ceili(jobs.size() / float(cols)) * (ch + 10), false, Image.FORMAT_RGBA8)
	sheet.fill(Color("cccccc"))
	var slow := 0
	for i in jobs.size():
		var j: Array = jobs[i]
		var t0 := Time.get_ticks_msec()
		var layers: Array = E.build(j[1], j[2], size)
		var ms := Time.get_ticks_msec() - t0
		slow = maxi(slow, ms)
		var n := 0
		var nodes := 0
		var box := Rect2(size * 0.5, Vector2.ZERO)
		for l in layers:
			n += l["parts"].size()
			for q in l["parts"]:
				nodes += q.size() / 3
				for k in range(2, q.size(), 3):
					box = box.expand(q[k])
		print("BENCH %-22s %5d ms  %3d capas  %6d piezas  %7d nodos" % [j[0], ms, layers.size(), n, nodes])
		var ok: bool = layers.size() >= 2 and n > 1 and Rect2(Vector2.ZERO, size).grow(1.0).encloses(box) and n < 30000
		if not ok:
			check(j[0], false, "%d capas, %d piezas, %s" % [layers.size(), n, box])
		if j[0] in ["ht_random", "voronoi", "flow_field", "low_poly", "isometric", "fractal·tree", "geometric", "reaction"]:
			check("%s: misma semilla, mismo dibujo; otra, otro" % j[0], str(E.build(j[1], j[2], size)) == str(layers) and str(E.build(j[1], (j[2] as Dictionary).merged({"seed": 8}), size)) != str(layers))
		var im := Image.new()
		if im.load_svg_from_string(E.svg(layers, size), float(cw) / size.x) == OK:
			im.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(im, Rect2i(0, 0, cw, ch), Vector2i((i % cols) * (cw + 10), i / cols * (ch + 10)))
		else:
			check(j[0] + ": SVG", false)
	var th := Image.create(10 * 104, 3 * 104, false, Image.FORMAT_RGBA8)
	var ids: Array = E.ids()
	var tt := Time.get_ticks_msec()
	for i in ids.size():
		var im2: Image = E.thumb(ids[i], 96)
		im2.convert(Image.FORMAT_RGBA8)
		th.blit_rect(im2, Rect2i(0, 0, 96, 96), Vector2i(i % 10 * 104, i / 10 * 104))
	print("BENCH miniaturas: %d ms" % (Time.get_ticks_msec() - tt))
	th.save_png(out + "minis.png")
	sheet.save_png(out + "arte.png")
	check("%d dibujos, todos dentro del marco" % jobs.size(), fails == 0, "el más lento, %d ms" % slow)
	print("RESULT: %s" % ("OK" if fails == 0 else "FAIL (%d)" % fails))
	quit(fails)

func star(size: Vector2) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in 10:
		p.append(size * 0.5 + Vector2.from_angle(-PI / 2 + TAU * i / 10.0) * (340.0 if i % 2 == 0 else 150.0))
	return p
