extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_tests()
	quit(0)
	return true

func _run_tests() -> void:
	var BlendScript = load("res://script_gdscript/shapes/blend.gd")
	var BlendHandles = load("res://script_gdscript/tools/move/blend_handles.gd")
	var BlendTool = load("res://script_gdscript/tools/BlendTool.gd")
	var PanelBlend = load("res://script_gdscript/ui/panel_blend.gd")
	var MoveTool = load("res://script_gdscript/tools/MoveTool.gd")
	assert(BlendScript != null, "blend.gd failed to load")
	assert(BlendHandles != null, "blend_handles.gd failed to load")
	assert(BlendTool != null, "BlendTool.gd failed to load")
	assert(PanelBlend != null, "panel_blend.gd failed to load")
	assert(MoveTool != null, "MoveTool.gd failed to load")

	var layer := Node2D.new()
	root.add_child(layer)

	# 1. Single-object Fake 3D / Transform Blend
	var rect := VectorRectangle.new()
	rect.position = Vector2(100, 100)
	rect.size = Vector2(120, 60)
	rect.fill_color = Color(0.95, 0.3, 0.2, 1.0)
	layer.add_child(rect)

	var g: Node2D = BlendScript.make_transform(rect, {
		"steps": 12,
		"offset_x": 48.0,
		"offset_y": 36.0,
		"end_scale": 75.0,
		"end_rotation": 15.0,
		"use_end_color": true,
		"end_color": "#112233",
		"front_on_top": true
	})
	assert(g != null, "make_transform returned null")
	assert(BlendScript.is_single_blend(g), "is_single_blend should be true")

	var step_count := 0
	var hidden_count := 0
	for c in g.get_children():
		if c.has_meta(BlendScript.STEP_META):
			step_count += 1
			if c.has_meta(&"_vectopen_internal"):
				hidden_count += 1
	assert(step_count == 12, "Expected 12 steps, got %d" % step_count)
	assert(hidden_count == 12, "All 12 steps must have _vectopen_internal=true, got %d" % hidden_count)
	assert(rect.get_index() == g.get_child_count() - 1, "Original rect must be on top when front_on_top=true")

	# 2. On-canvas BlendHandles hit testing & live update
	var bh = BlendHandles.new()
	bh.blend = BlendHandles.target([g])
	assert(bh.blend == g, "BlendHandles.target should return g")
	var lay: Dictionary = BlendHandles.layout(g, 1.0)
	assert(not lay.is_empty(), "BlendHandles.layout should not be empty")
	assert(bh.hit(lay["b"], 1.0) == "offset", "hit(b) should be offset")
	assert(bh.hit(lay["bend_pt"], 1.0) == "bend", "hit(bend_pt) should be bend")
	assert(bh.hit(lay["scale_pt"], 1.0) == "scale", "hit(scale_pt) should be scale")
	assert(bh.hit(lay["dec_pt"], 1.0) == "steps_dec", "hit(dec_pt) should be steps_dec")
	assert(bh.hit(lay["inc_pt"], 1.0) == "steps_inc", "hit(inc_pt) should be steps_inc")

	# Test step button increment
	bh.trigger_step_button("steps_inc", false)
	assert(int(BlendScript.read_prop(g, "blend_steps")) == 13, "steps should increment to 13")

	# Test live drag of offset handle
	bh.begin("offset", lay["b"])
	bh.update(lay["b"] + Vector2(20, 10), 1.0)
	bh.finish()
	assert(absf(float(BlendScript.read_prop(g, "blend_offset_x")) - 68.0) < 1.0, "offset_x should update to ~68")
	assert(absf(float(BlendScript.read_prop(g, "blend_offset_y")) - 46.0) < 1.0, "offset_y should update to ~46")

	# 3. Expand removes _vectopen_internal so expanded shapes appear in Layers
	BlendScript.expand(g)
	assert(not BlendScript.is_blend(g), "g should no longer be a blend after expand")
	var still_hidden := 0
	for c in g.get_children():
		if c.has_meta(&"_vectopen_internal"):
			still_hidden += 1
	assert(still_hidden == 0, "Expanded shapes must not stay _vectopen_internal")

	print("BLEND_V2_PASS: all assertions succeeded (12->13 steps, hidden in Layers, on-canvas handles, expand)")
	quit(0)
