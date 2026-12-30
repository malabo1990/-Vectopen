## Hoja con TODOS los patrones de serie (3 × 3 mosaicos) y las colocaciones:
## el motor SVG los dibuja y encajan sin costuras.
extends SceneTree
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var out := "user://pattern_sheet/"
	DirAccess.make_dir_recursive_absolute(out)
	var ids: Array = P.library_ids()
	var bad := 0
	var sheet := func(defs: Array, file: String) -> void:
		var cell := 190
		var cols := 9
		var img := Image.create(cols * cell, ceili(defs.size() / float(cols)) * cell, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		for i in defs.size():
			var d: Dictionary = defs[i]
			var t: Vector2 = P.tile_size(d)
			var k := 60.0 / maxf(t.x, t.y)
			var one := Image.new()
			if P.is_raster(d):
				one = P.tile_image(d, 128)
				one.clear_mipmaps()
				one.resize(roundi(t.x * k), roundi(t.y * k))
			elif one.load_svg_from_string(P.tile_svg(d), k) != OK:
				print("FAIL no se dibuja ", d["name"])
				continue
			one.convert(Image.FORMAT_RGBA8)
			for y in range(0, cell - 10, one.get_height()):
				for x in range(0, cell - 10, one.get_width()):
					img.blend_rect(one, Rect2i(0, 0, mini(one.get_width(), cell - 10 - x), mini(one.get_height(), cell - 10 - y)), Vector2i((i % cols) * cell + x, (i / cols) * cell + y))
		img.save_png(out + file)
	var t0 := Time.get_ticks_msec()
	for id in ids:
		if P.texture(id, 1.0) == null:
			bad += 1
			print("FAIL ", id)
	print("BENCH %d patrones: %d ms" % [ids.size(), Time.get_ticks_msec() - t0])
	sheet.call(ids.map(func(i): return P.get_def(i)), "todos.png")
	var arr: Array = []
	for id in ["lib:leaves", "lib:tulips", "lib:hearts", "lib:bricks", "lib:damask", "lib:sprig"]:
		for a in [{"gap_x": 12.0, "gap_y": 12.0}, {"row_shift": 0.5, "gap_x": 6.0}, {"col_shift": 0.3}, {"symmetry": "x", "row_shift": 0.0}, {"symmetry": "xy", "row_shift": 0.0}, {"symmetry": "turn", "row_shift": 0.0}]:
			var d: Dictionary = P.get_def(id).duplicate()
			d["row_shift"] = 0.0
			d["symmetry"] = "none"
			d.merge(a, true)
			arr.append(d)
	sheet.call(arr, "colocacion.png")
	print("%s todos los patrones se dibujan" % ("PASS" if bad == 0 else "FAIL"))
	print("RESULT: %s" % ("OK" if bad == 0 else "FAIL"))
	quit(bad)
