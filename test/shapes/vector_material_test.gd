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
	var VM = load("res://script_gdscript/shapes/vector_material.gd")
	assert(VM != null, "vector_material.gd failed to load")
	assert(VM.shader() != null, "vector_material.gdshader failed to compile/load")
	assert(VM.PRESETS.size() >= 12, "Expected >= 12 material presets, got %d" % VM.PRESETS.size())

	var doc := Node2D.new()
	root.add_child(doc)
	var a := VectorRectangle.new()
	var b := VectorRectangle.new()
	doc.add_child(a)
	doc.add_child(b)

	# Register shared material and assign to both shapes
	VM.register_material(doc, "oro_logo", "gold")
	assert(VM.assign(a, "oro_logo", doc), "assign to a should succeed")
	assert(VM.assign(b, "oro_logo", doc), "assign to b should succeed")
	assert(a.material is ShaderMaterial and b.material is ShaderMaterial)
	assert(is_equal_approx(float((a.material as ShaderMaterial).get_shader_parameter("metallic")), 0.96))

	# Shared update propagates to both a and b automatically!
	var count: int = VM.update_material(doc, "oro_logo", {"roughness": 0.10, "anim_speed": 1.5, "fresnel_rim": 0.9}, doc)
	assert(count == 2, "Expected 2 linked shapes updated, got %d" % count)
	assert(is_equal_approx(float((b.material as ShaderMaterial).get_shader_parameter("roughness")), 0.10))
	assert(is_equal_approx(float((b.material as ShaderMaterial).get_shader_parameter("anim_speed")), 1.5))
	assert(is_equal_approx(float((b.material as ShaderMaterial).get_shader_parameter("fresnel_rim")), 0.9))

	# Assign glass directly by preset name + holographic + carbon
	assert(VM.assign(b, "glass", doc))
	assert(is_equal_approx(float((b.material as ShaderMaterial).get_shader_parameter("glass_amount")), 0.72))
	assert(VM.assign(b, "holographic", doc))
	assert(int((b.material as ShaderMaterial).get_shader_parameter("pattern_type")) == 5)
	VM.clear(a)
	assert(a.material == null and not a.has_meta(VM.NODE_META))

	print("FASE4_VECTOR_MATERIALS_PASS: %d presets + Principled PBR GPU shader + shared live propagation OK" % VM.PRESETS.size())
