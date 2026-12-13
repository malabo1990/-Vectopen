extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var names := [
		"make_blend_3d", "text_in_shape", "release_text_in_shape",
		"universal_text_on_path", "release_universal_text_on_path",
		"envelope_flag", "envelope_arch", "envelope_perspective", "envelope_clear",
		"mat_gold", "mat_chrome", "mat_glass", "mat_wood", "mat_plastic", "mat_neon_animated", "mat_clear",
		"topology_mesh", "topology_toggle_mode", "topology_toggle_symmetry", "topology_clear",
		"cad_auto_constrain", "cad_distance", "cad_equal_size", "cad_symmetry",
		"resp_mobile", "resp_tablet", "resp_a4", "resp_widescreen", "resp_billboard",
	]
	var ok := 0
	for nm in names:
		var path := "res://icon/UI/menu/%s.svg" % nm
		assert(FileAccess.file_exists(path), "Missing SVG: %s" % path)
		var txt := FileAccess.get_file_as_string(path)
		var img := Image.new()
		var err := img.load_svg_from_string(txt, 2.0)
		assert(err == OK and img.get_width() == 32 and img.get_height() == 32, "Bad SVG render for %s (err=%d)" % [nm, err])
		# Check icon is non-empty (has drawn stroke pixels)
		var drawn := 0
		for y in img.get_height():
			for x in img.get_width():
				if img.get_pixel(x, y).a > 0.1:
					drawn += 1
		assert(drawn >= 20, "SVG %s rendered empty (%d px)" % [nm, drawn])
		ok += 1
	print("MENU_ICONS_040_PASS: %d/%d crisp SVGs rendered & verified in Godot ThorVG" % [ok, names.size()])
	quit(0)
	return true
