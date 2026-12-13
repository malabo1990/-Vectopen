extends GdUnitTestSuite

## Fusión 3D falso (2026-12-11): sombra proyectada con color y barra de pasos
## arrastrable en el lienzo.

const BlendScript = preload("res://script_gdscript/shapes/blend.gd")
const BlendHandles = preload("res://script_gdscript/tools/move/blend_handles.gd")

func _fake3d(opts: Dictionary = {}) -> Node2D:
	var layer := Node2D.new()
	add_child(layer)
	auto_free(layer)
	var rect := VectorRectangle.new()
	rect.size = Vector2(80, 60)
	rect.position = Vector2(200, 200)
	rect.fill_color = Color(0.95, 0.3, 0.2, 1.0)
	layer.add_child(rect)
	var o := {"steps": 12, "offset_x": 40.0, "offset_y": 30.0}
	o.merge(opts, true)
	return BlendScript.make_transform(rect, o)

func _shadow_of(g: Node2D) -> Node:
	for c in g.get_children():
		if c.has_meta(&"_blend_shadow"):
			return c
	return null

func test_sin_sombra_por_defecto() -> void:
	var g := _fake3d()
	assert_object(_shadow_of(g)).is_null()

func test_sombra_con_color_debajo_de_todo() -> void:
	var g := _fake3d()
	BlendScript.write_prop(g, "blend_shadow", true)
	BlendScript.write_prop(g, "blend_shadow_color", Color(0.2, 0.0, 0.5))
	BlendScript.write_prop(g, "blend_shadow_opacity", 60.0)
	var sh := _shadow_of(g)
	assert_object(sh).is_not_null()
	assert_int(sh.get_index()).is_equal(0)
	var fx: Dictionary = (sh.get("effects") as Array)[0]
	assert_str(String(fx["type"])).is_equal("drop_shadow")
	var col := Color.from_string(String(fx["color"]), Color.WHITE)
	assert_float(col.b).is_equal_approx(0.5, 0.01)
	assert_float(col.a).is_equal_approx(0.6, 0.01)
	# la silueta cubre la cara Y el fondo del volumen (más ancha que la cara sola)
	var pts: PackedVector2Array = (sh as VectorPath).curve.get_baked_points()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	assert_float(r.size.x).is_greater(80.0 + 30.0)
	# no cuenta como paso
	assert_bool(sh.has_meta(&"_vectopen_internal")).is_true()

func test_apagar_quita_la_sombra() -> void:
	var g := _fake3d({"shadow": true})
	assert_object(_shadow_of(g)).is_not_null()
	BlendScript.write_prop(g, "blend_shadow", false)
	assert_object(_shadow_of(g)).is_null()

func test_barra_de_pasos_arrastrable() -> void:
	var g := _fake3d()
	var h := BlendHandles.new()
	h.blend = g
	var lay := BlendHandles.layout(g, 1.0)
	var pc: Vector2 = lay["pill_center"]
	assert_str(h.hit(pc, 1.0)).is_equal("steps_scrub")
	h.begin("steps_scrub", pc)
	h.update(pc + Vector2(60, 0), 1.0)   # 60 px / 6 = +10 pasos
	assert_int(int(BlendScript.params(g)["steps"])).is_equal(22)
	h.update(pc + Vector2(-600, 0), 1.0)  # nunca menos de 1
	assert_int(int(BlendScript.params(g)["steps"])).is_equal(1)
	h.cancel()
	assert_int(int(BlendScript.params(g)["steps"])).is_equal(12)

func test_tirador_de_sombra_mueve_el_desplazamiento() -> void:
	var g := _fake3d({"shadow": true, "shadow_x": 10.0, "shadow_y": 10.0})
	var h := BlendHandles.new()
	h.blend = g
	var lay := BlendHandles.layout(g, 1.0)
	var sp: Vector2 = lay["shadow_pt"]
	assert_str(h.hit(sp, 1.0)).is_equal("shadow")
	h.begin("shadow", sp)
	h.update(sp + Vector2(20, 5), 1.0)
	var p := BlendScript.params(g)
	assert_float(float(p["shadow_x"])).is_equal_approx(30.0, 0.6)
	assert_float(float(p["shadow_y"])).is_equal_approx(15.0, 0.6)
