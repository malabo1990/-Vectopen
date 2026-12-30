extends GdUnitTestSuite

## RELLENO DEGRADADO en trazados Bézier cerrados (path_gradient.gd): se pone
## desde el inspector y la API, se guarda, se exporta y no pinta los agujeros.

const Ser = preload("res://scripts/canvas/canvas_serializer.gd")
const PAINT := {"type": "linear", "angle": 0.0, "stops": [[0.0, Color.RED], [1.0, Color.BLUE]], "p0": Vector2(0, 0.5), "p1": Vector2(1, 0.5)}

var api: VectopenAPI
var ab: Node2D
var _scene: Node2D

func before() -> void:
	_scene = load("res://scenes/canvas/canvas.tscn").instantiate()
	get_tree().root.add_child(_scene)
	get_tree().current_scene = _scene
	await get_tree().process_frame
	api = PluginManager.api
	ab = api.artboard()

func after() -> void:
	_scene.free()

func _path() -> VectorPath:
	var p := api.add_path(PackedVector2Array([Vector2(100, 100), Vector2(300, 100), Vector2(300, 200), Vector2(100, 200)]), true, "Z") as VectorPath
	var c := Curve2D.new()
	for q in [Vector2(180, 130), Vector2(220, 130), Vector2(220, 170), Vector2(180, 170)]:
		c.add_point(q)
	p.subpaths = [c]
	return p

func test_paint_is_written_and_read_back() -> void:
	var p := _path()
	assert_bool(p.has_gradient_fill()).is_false()
	InspectorCore._write(p, "fill_paint", PAINT)
	assert_bool(p.has_gradient_fill()).is_true()
	var got: Dictionary = InspectorCore._read(p, "fill_paint")
	assert_str(got["type"]).is_equal("linear")
	assert_array(got["stops"]).is_equal(PAINT["stops"])
	InspectorCore._write(p, "fill_paint", {"type": "solid", "color": Color.GREEN})
	assert_bool(p.has_gradient_fill()).is_false()
	assert_that(p.fill_color).is_equal(Color.GREEN)

func test_saved_and_loaded() -> void:
	var p := _path()
	for kind in ["linear", "radial", "conic", "diamond", "reflected"]:
		InspectorCore._write(p, "fill_paint", PAINT.merged({"type": kind}, true))
		var d: Dictionary = JSON.parse_string(JSON.stringify(Ser._serialize_element(p)))
		var q: VectorPath = auto_free(Ser._element_from(d))
		assert_bool(q.has_gradient_fill()).is_true()
		assert_int(q.fill_gradient_type).is_equal(p.fill_gradient_type)
		assert_vector(q.fill_gradient_p1).is_equal(p.fill_gradient_p1)

func test_exported_as_a_gradient_with_the_hole() -> void:
	var p := _path()
	InspectorCore._write(p, "fill_paint", PAINT)
	var svg := api.svg(ab)
	assert_str(svg).contains("<linearGradient")
	assert_str(svg).contains("evenodd")

func test_shape_to_path_keeps_the_gradient() -> void:
	var r := api.add_rect(Vector2(200, 200), Vector2(100, 80))
	InspectorCore._write(r, "fill_paint", PAINT)
	var p := api.shape_to_path(r) as VectorPath
	assert_bool(p.has_gradient_fill()).is_true()
	assert_vector(p.fill_gradient_p1).is_equal(Vector2(1, 0.5))
