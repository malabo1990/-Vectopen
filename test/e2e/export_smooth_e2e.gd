## La imagen exportada (PNG, JPG, WebP) lleva los bordes SUAVIZADOS, con fondo y
## sin él, a 1× y a 2×, con cualquier motor gráfico. Antes salían dentados.
##   GARGS="--rendering-method gl_compatibility" bash ~/.local/share/vectopen-dev/invisible.sh export_smooth_e2e
extends SceneTree
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(50.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

## Píxeles a medio camino entre la figura y el fondo.
func soft(img: Image, alpha: bool) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var v := c.a if alpha else c.r
			n += int(v > 0.15 and v < 0.85)
	return n

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://export_smooth")
	K.check("arranque", await K.boot("smart"))
	var ab: Node2D = await K.artboard(Vector2(200, 200), "Bordes")
	var e: Node2D = K.api.add_ellipse(Vector2(100, 100), Vector2(140, 140))
	K.api.set_props(e, {"fill_color": Color.BLACK, "stroke_width": 0.0})
	await K.frames(4)
	for sc in [1.0, 2.0]:
		for clear in [false, true]:
			var t := Time.get_ticks_msec()
			var img: Image = await ab.render_to_image(sc, clear)
			var ms := Time.get_ticks_msec() - t
			var n := soft(img, clear)
			K.check("%d× %s: tamaño exacto" % [int(sc), "sin fondo" if clear else "con fondo"], img.get_size() == Vector2i(200, 200) * int(sc), str(img.get_size()))
			K.check("%d× %s: borde suavizado" % [int(sc), "sin fondo" if clear else "con fondo"], n > 180 * sc, "%d píxeles intermedios · %d ms" % [n, ms])
			if clear:
				var dark := true
				for y in range(0, img.get_height(), 3):
					for x in img.get_width():
						var c := img.get_pixel(x, y)
						dark = dark and (c.a < 0.1 or c.r < 0.06)
				K.check("%d× sin fondo: el borde conserva su color" % int(sc), dark)
			K.check("%d× centro y esquina, intactos" % int(sc), img.get_pixel(100 * int(sc), 100 * int(sc)).is_equal_approx(Color.BLACK) and (img.get_pixel(1, 1).a < 0.01 if clear else img.get_pixel(1, 1).r > 0.99))
	# una página enorme no se queda sin memoria
	var t2 := Time.get_ticks_msec()
	var big: Image = await ab.render_to_image(32.0, false)
	K.check("a 6400 × 6400 también sale", big != null and big.get_size() == Vector2i(6400, 6400) and big.get_pixel(3200, 3200).r < 0.01, "%d ms" % (Time.get_ticks_msec() - t2))
	print("RESULT: ", "PASS" if K.fails == 0 else "FAIL")
	quit(0 if K.fails == 0 else 1)
