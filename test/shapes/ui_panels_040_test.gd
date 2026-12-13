extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var scripts := [
		"res://script_gdscript/ui/panels/effects/material_panel.gd",
		"res://script_gdscript/ui/panels/effects/effects.gd",
		"res://script_gdscript/ui/panel_cad.gd",
		"res://script_gdscript/ui/components/responsive_deform_section.gd",
		"res://script_gdscript/ui/adaptive_ui_manager.gd",
		"res://script_gdscript/ui/modern/modern_bottom_toolbar.gd",
		"res://script_gdscript/ui/docked_inspector.gd",
		"res://script_gdscript/ui/pro/pro_studio.gd",
		"res://script_gdscript/ui/transform_panel.gd",
	]
	for sp in scripts:
		var s = load(sp)
		assert(s != null, "Failed to load: %s" % sp)

	# Instantiate MaterialPanel, PanelCAD, and ResponsiveDeformSection and verify they build cleanly!
	var mp: Control = load("res://script_gdscript/ui/panels/effects/material_panel.gd").new()
	root.add_child(mp)
	assert(mp.find_child("Preset_gold", true, false) != null, "MaterialPanel missing Preset_gold")
	assert(mp.find_child("Preset_glass", true, false) != null, "MaterialPanel missing Preset_glass")

	var cp: Control = load("res://script_gdscript/ui/panel_cad.gd").new()
	root.add_child(cp)
	assert(cp.name == "cad", "PanelCAD name must be 'cad'")

	var rs: Control = load("res://script_gdscript/ui/components/responsive_deform_section.gd").new()
	root.add_child(rs)
	assert(rs.name == "ResponsiveDeformSection")

	print("UI_PANELS_040_PASS: Material(Effects) + CAD(Toolbar) + ResponsiveDeform(Smart/Modern/Pro) OK")
	quit(0)
	return true
