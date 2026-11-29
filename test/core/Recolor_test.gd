extends GdUnitTestSuite

## RECOLOREAR ILUSTRACIÓN: colores únicos (también en grupos y degradados),
## cambio por mapa y por tono / saturación / luminosidad, en un deshacer.

const Recolor = preload("res://script_gdscript/shapes/recolor.gd")

var api: VectopenAPI

func before_test() -> void:
	var s: Node2D = load("res://scenes/canvas/canvas.tscn").instantiate()
	add_child(s)
	get_tree().current_scene = s
	auto_free(s)
	await get_tree().process_frame
	api = PluginManager.api
	HistoryManager.clear()

func test_colores_unicos_y_cambio_por_mapa() -> void:
	var a = api.add_rect(Vector2(100, 100), Vector2(50, 50), 0.0, "A")
	var b = api.add_rect(Vector2(200, 100), Vector2(50, 50), 0.0, "B")
	var c = api.add_ellipse(Vector2(300, 100), Vector2(50, 50))
	a.fill_color = Color.RED
	b.fill_color = Color.RED
	c.fill_color = Color.BLUE
	for n in [a, b, c]:
		n.stroke_width = 0.0
	var g = api.group([b, c])
	var cols := api.artwork_colors([a, g])
	assert_int(cols.size()).is_equal(2)
	assert_that(cols[0]["color"]).is_equal(Color.RED)
	assert_int(int(cols[0]["count"])).is_equal(2)
	var n := api.recolor([a, g], {"#ff0000": Color.GREEN})
	assert_int(n).is_equal(2)
	assert_that(a.fill_color).is_equal(Color.GREEN)
	assert_that(b.fill_color).is_equal(Color.GREEN)
	assert_that(c.fill_color).is_equal(Color.BLUE)
	api.undo()
	assert_that(a.fill_color).is_equal(Color.RED)
	assert_that(b.fill_color).is_equal(Color.RED)

func test_ajuste_de_tono_conserva_el_alfa() -> void:
	var a = api.add_rect(Vector2(100, 100), Vector2(50, 50), 0.0, "A")
	a.fill_color = Color(1, 0, 0, 0.5)
	a.stroke_width = 0.0
	api.recolor([a], {}, {"hue": 120})
	assert_float(a.fill_color.h).is_equal_approx(1.0 / 3.0, 0.01)
	assert_float(a.fill_color.a).is_equal_approx(0.5, 0.001)

func test_degradado_se_recolorea() -> void:
	var a = api.add_rect(Vector2(100, 100), Vector2(50, 50), 0.0, "A")
	var gr := Gradient.new()
	gr.set_color(0, Color.RED)
	gr.set_color(1, Color.WHITE)
	a.fill_gradient = gr
	a.stroke_width = 0.0
	var keys := api.artwork_colors([a]).map(func(e): return (e["color"] as Color).to_html(false))
	assert_bool(keys.has("ff0000") and keys.has("ffffff")).is_true()
	api.recolor([a], {"#ff0000": Color.BLACK})
	assert_that(a.fill_gradient.get_color(0)).is_equal(Color.BLACK)
	assert_that(gr.get_color(0)).is_equal(Color.RED)   # el original no se toca
