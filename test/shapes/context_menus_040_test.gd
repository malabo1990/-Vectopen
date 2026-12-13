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
	var CMA = load("res://script_gdscript/ui/context_menu_actions.gd")
	var ModernMenu = load("res://script_gdscript/ui/modern/modern_context_menu.gd")
	var ProMenu = load("res://script_gdscript/ui/pro/pro_context_menu.gd")
	var SmartExtras = load("res://script_gdscript/ui/smart_menu_extras.gd")
	assert(CMA != null, "context_menu_actions.gd failed to load")
	assert(ModernMenu != null, "modern_context_menu.gd failed to load")
	assert(ProMenu != null, "pro_context_menu.gd failed to load")
	assert(SmartExtras != null, "smart_menu_extras.gd failed to load")

	# Verify NEEDS_SELECTION and NEEDS_MULTI include our new 1-click action IDs
	for k in ["make_blend_3d", "text_in_shape", "universal_text_on_path", "envelope_flag", "mat_gold", "topology_mesh"]:
		assert(k in CMA.NEEDS_SELECTION, "Missing in NEEDS_SELECTION: %s" % k)
	for k2 in ["cad_auto_constrain", "cad_distance", "cad_equal_size", "cad_symmetry"]:
		assert(k2 in CMA.NEEDS_MULTI, "Missing in NEEDS_MULTI: %s" % k2)

	print("CONTEXT_MENUS_040_PASS: Modern + Pro + Smart + ContextMenuActions loaded cleanly with all 6 feature groups")
