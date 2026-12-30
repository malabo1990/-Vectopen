# =============================================================================
# MATRIZ «TODO CON TODO»: cada tipo de objeto × cada función.
# Objetos: círculo, superelipse (astroide), anillo, astroide con agujero, arco,
#   sector, onda, rectángulo chaflán / inverso, estrella, polígono, trazado
#   Bézier, figura con efecto de trazado, texto.
# Funciones: SOMBRA que sigue la forma REAL (comprobada píxel a píxel contra la
#   silueta dibujada), filtro, material, 3D, fusión y efecto de trazado.
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/shared_features_matrix_e2e.gd
# =============================================================================
extends SceneTree

const VMat = preload("res://script_gdscript/shapes/vector_material.gd")
const FilterFx = preload("res://script_gdscript/shapes/filter_fx.gd")

var K
var ab: Node2D
var fails := 0
var rows: Array = []
const OFF := Vector2(70, 50)

func _init() -> void:
	_run.call_deferred()
	create_timer(900.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _shot() -> Image:
	root.get_node("PerformanceManager").set_idle_render(false)   # en reposo no llega ningún dibujo
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _make(kind: String) -> Node2D:
	var c := Vector2(400, 380)
	var n: Node2D
	match kind:
		"círculo":
			n = K.api.add_ellipse(c, Vector2(220, 220))
		"superelipse":
			n = K.api.add_ellipse(c, Vector2(220, 260))
			n.lame_exp = 0.6
		"anillo":
			n = K.api.add_ellipse(c, Vector2(240, 240))
			n.shape_mode = "donut"
			n.inner_radius_ratio = 0.5
		"astroide con agujero":
			n = K.api.add_ellipse(c, Vector2(240, 280))
			n.lame_exp = 0.6
			n.shape_mode = "donut"
			n.inner_radius_ratio = 0.45
		"arco":
			n = K.api.add_ellipse(c, Vector2(240, 240))
			n.shape_mode = "arc"
			n.start_angle_deg = 0.0
			n.end_angle_deg = 250.0
		"sector":
			n = K.api.add_ellipse(c, Vector2(240, 240))
			n.shape_mode = "pie"
			n.start_angle_deg = 20.0
			n.end_angle_deg = 290.0
		"onda":
			n = K.api.add_ellipse(c, Vector2(240, 240))
			n.wave_freq = 8
			n.wave_amp = 14.0
		"rect. chaflán":
			n = K.api.add_rect(c, Vector2(260, 180), 50.0)
			n.corner_style = 2
		"rect. inverso":
			n = K.api.add_rect(c, Vector2(260, 180), 50.0)
			n.corner_style = 1
		"estrella":
			n = K.api.add_star(c, 140.0, 5, 0.45)
		"polígono":
			n = K.api.add_polygon(c, 130.0, 6)
		"Bézier":
			var pts := PackedVector2Array()
			for i in 7:
				var a := TAU * i / 7.0
				pts.append(c + Vector2(cos(a), sin(a)) * (140.0 if i % 2 == 0 else 90.0))
			n = K.api.add_path(pts, true)
		"efecto de trazado":
			n = K.api.add_rect(c, Vector2(240, 180), 0.0)
			K.api.add_path_effect(n, "Zig Zag")
		"texto":
			n = K.api.add_text(c - Vector2(150, 40), "Vecto", 96, Color(0.9, 0.1, 0.1))
		"pincel":
			var l := Line2D.new()
			l.name = "Pincel"
			var lp := PackedVector2Array()
			for i in 60:
				var f := float(i) / 59.0
				lp.append(c + Vector2(-130 + 260 * f, 40 * sin(f * 6.0)))
			l.points = lp
			l.width = 24.0
			l.default_color = Color(0.9, 0.1, 0.1)
			l.joint_mode = Line2D.LINE_JOINT_ROUND
			l.begin_cap_mode = Line2D.LINE_CAP_ROUND
			l.end_cap_mode = Line2D.LINE_CAP_ROUND
			n = K.api.add(l)
		"grupo":
			var a1: Node2D = K.api.add_rect(c - Vector2(60, 0), Vector2(110, 110), 8.0)
			a1.fill_color = Color(0.9, 0.1, 0.1)
			a1.stroke_width = 0.0
			var a2: Node2D = K.api.add_star(c + Vector2(70, 0), 60.0, 5, 0.5)
			a2.fill_color = Color(0.9, 0.1, 0.1)
			a2.stroke_width = 0.0
			n = K.api.group([a1, a2])
		"imagen":
			var img := Image.create(220, 160, false, Image.FORMAT_RGBA8)
			img.fill(Color(0.9, 0.1, 0.1))
			for y in 160:
				for x in 220:
					if (x / 20 + y / 20) % 2 == 0:
						img.set_pixel(x, y, Color(0.95, 0.85, 0.2))
			n = K.api.add_image(img, c)
	return n

func _style_solid(n: Node2D, kind: String) -> void:
	if "fill_color" in n:
		n.fill_color = Color(1, 0, 0, 1)
	if "stroke_width" in n:
		n.stroke_width = 22.0 if kind == "arco" else 0.0
	if "stroke_color" in n:
		n.stroke_color = Color(1, 0, 0, 1)

func _red(c: Color) -> bool:
	return c.r > 0.75 and c.g < 0.3 and c.b < 0.3

func _dark(c: Color) -> bool:
	return c.get_luminance() < 0.25

## Sombra pegada a la forma REAL: compara contra la silueta dibujada.
func _shadow_check(n: Node2D, kind: String) -> String:
	_style_solid(n, kind)
	n.set("effects", [])
	await K.frames(4)
	var a := await _shot()
	var vp := n.get_viewport()
	var xf: Transform2D = vp.get_final_transform() * n.get_global_transform_with_canvas()
	var off: Vector2 = xf.basis_xform(OFF)
	var oi := Vector2i(roundi(off.x), roundi(off.y))
	var fx: Dictionary = K.api.add_effect(n, "Drop Shadow", {"offset_x": OFF.x, "offset_y": OFF.y, "blur": 0.0, "spread": 0.0, "color": Color(0, 0, 0, 1), "opacity": 100.0})
	await K.frames(6)
	var b := await _shot()
	var w := a.get_width()
	var h := a.get_height()
	# máscara de la figura
	var lo := Vector2i(w, h)
	var hi := Vector2i(-1, -1)
	var mask := PackedByteArray()
	mask.resize(w * h)
	for y in range(0, h):
		for x in range(0, w):
			if _red(a.get_pixel(x, y)):
				mask[y * w + x] = 1
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if hi.x < 0:
		return "sin figura"
	var want := 0
	var got := 0
	var extra := 0
	var outside := 0
	for y in range(maxi(lo.y - 10, 1), mini(hi.y + oi.y + 10, h - 1)):
		for x in range(maxi(lo.x - 10, 1), mini(hi.x + oi.x + 10, w - 1)):
			if mask[y * w + x] == 1:
				continue
			# la sombra = figura desplazada; se ignoran los bordes (±2 px)
			var sx := x - oi.x
			var sy := y - oi.y
			var inside := 0
			var tot := 0
			for dy in [-2, 0, 2]:
				for dx in [-2, 0, 2]:
					var qx: int = sx + dx
					var qy: int = sy + dy
					tot += 1
					if qx >= 0 and qy >= 0 and qx < w and qy < h and mask[qy * w + qx] == 1:
						inside += 1
			var near_shape := false
			for dy in [-2, 0, 2]:
				for dx in [-2, 0, 2]:
					var qx2: int = x + dx
					var qy2: int = y + dy
					if qx2 >= 0 and qy2 >= 0 and qx2 < w and qy2 < h and mask[qy2 * w + qx2] == 1:
						near_shape = true
			if near_shape:
				continue
			var d := _dark(b.get_pixel(x, y))
			if inside == tot:
				want += 1
				if d:
					got += 1
			elif inside == 0:
				outside += 1
				if d:
					extra += 1
	var cover := float(got) / maxf(want, 1.0)
	var wrong := float(extra) / maxf(outside, 1.0)
	var ok := cover > 0.9 and wrong < 0.03
	if not ok:
		b.save_png(ProjectSettings.globalize_path("user://matrix/sombra_%s.png" % kind.replace(" ", "_").replace(".", "")))
	return ("OK" if ok else "MAL") + " (%.0f%% cubre, %.1f%% de más)" % [cover * 100.0, wrong * 100.0]

func _diff(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, a.get_height(), 3):
		for x in range(0, a.get_width(), 3):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.15:
				n += 1
	return n

func _row(kind: String) -> void:
	var r := {"obj": kind}
	# 1) sombra
	var n := _make(kind)
	await K.frames(3)
	if n == null:
		print("MATRIX FAIL no se pudo crear ", kind)
		fails += 1
		return
	if kind in ["texto", "pincel", "grupo", "imagen"]:
		# sombra por la vía común (efectos en meta): que se vea
		var a0 := await _shot()
		K.api.add_effect(n, "Drop Shadow", {"offset_x": OFF.x, "offset_y": OFF.y, "blur": 0.0, "color": Color(0, 0, 0, 1), "opacity": 100.0})
		await K.frames(6)
		r["sombra"] = "OK" if _diff(a0, await _shot()) > 30 else "MAL"
		K.api.set_prop(n, "effects", [])
	else:
		r["sombra"] = await _shadow_check(n, kind)
		n.set("effects", [])
	await K.frames(3)
	# 2) filtro
	var a := await _shot()
	var fres: Dictionary = K.api.add_filter(n, "duotone", {})   # (posterizar un rojo puro da el mismo rojo)
	if fres.is_empty():
		fres = K.api.add_filter(n, "pixelate", {"size": 12.0})
	await K.frames(6)
	var b := await _shot()
	r["filtro"] = "OK" if (n.get_node_or_null(FilterFx.NAME) != null and _diff(a, b) > 5) else "MAL"
	n.set_meta("filters", [])
	FilterFx.sync(n)
	await K.frames(3)
	# 3) material
	a = await _shot()
	var okm := VMat.assign(n, "gold", ab)
	await K.frames(6)
	b = await _shot()
	r["material"] = "OK" if okm and _diff(a, b) > 5 else "MAL"
	VMat.clear(n)
	await K.frames(2)
	# shader del usuario (pestaña Shader): plantilla «Nuevo shader»
	a = await _shot()
	var oks: bool = K.api.apply_shader(n, "Nuevo shader")
	await K.frames(6)
	b = await _shot()
	r["shader"] = "OK" if oks and _diff(a, b) > 5 else "MAL"
	K.api.remove_shader(n)
	await K.frames(3)
	# 4) fusión con una copia
	var c2: Node2D = n.duplicate()
	n.get_parent().add_child(c2)
	c2.position += Vector2(450, 0)
	await K.frames(2)
	var g = K.api.make_blend(n, c2, {"steps": 4})
	await K.frames(4)
	r["fusión"] = "OK" if g != null and is_instance_valid(g) else "MAL"
	if g and is_instance_valid(g):
		g.queue_free()
	elif is_instance_valid(c2):
		c2.queue_free()
	await K.frames(3)
	# 5) efecto de trazado (Onda) y 6) 3D, sobre objetos nuevos.
	# Imagen: por diseño no admite efectos de forma ni extrusión (son píxeles).
	if kind == "imagen":
		r["ef. trazado"] = "no aplica"
		r["3D"] = "no aplica"
		if is_instance_valid(n):
			n.queue_free()
		await K.frames(3)
		_print_row(kind, r)
		return
	var n2 := _make(kind)
	await K.frames(2)
	r["ef. trazado"] = "OK" if K.api.add_path_effect(n2, "Wave") else "MAL"
	await K.frames(3)
	n2.queue_free()
	var n3 := _make(kind)
	await K.frames(2)
	var m3 = K.api.to_3d(n3, {"depth": 20.0})
	await K.frames(4)
	r["3D"] = "OK" if m3 != null else "MAL"
	if m3:
		m3.queue_free()
	if is_instance_valid(n):
		n.queue_free()
	await K.frames(3)
	_print_row(kind, r)

func _print_row(kind: String, r: Dictionary) -> void:
	rows.append(r)
	var line := "MATRIX %-22s" % kind
	for k in ["sombra", "filtro", "material", "shader", "fusión", "ef. trazado", "3D"]:
		var v := String(r.get(k, "-"))
		line += " | %s: %s" % [k, v]
		if v.begins_with("MAL"):
			fails += 1
	print(line)

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://matrix")
	if not await K.boot("modern"):
		quit(1)
		return
	ab = await K.artboard(Vector2(1400, 900), "Matriz", Color.WHITE)
	await K.look_at(ab, 1.0)
	K.canvas.camera.position = ab.global_position + Vector2(620, 420)
	await K.frames(4)
	var only := OS.get_environment("MATRIX_ONLY")
	for kind in ["círculo", "superelipse", "anillo", "astroide con agujero", "arco", "sector", "onda", "rect. chaflán", "rect. inverso", "estrella", "polígono", "Bézier", "efecto de trazado", "texto", "pincel", "grupo", "imagen"]:
		if only != "" and kind != only:
			continue
		await _row(kind)
	print("RESULT: ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
