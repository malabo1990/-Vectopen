extends GdUnitTestSuite

## Esquemas de atajos (VectopenInput.SCHEMES): Affinity, Illustrator,
## Inkscape y Vectopen; aplicar uno cambia las teclas y se guarda.

func _keys(action: String) -> Array:
	var out: Array = []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			out.append((e as InputEventKey).keycode)
	return out

func after_test() -> void:
	get_tree().root.get_node("VectopenInput").apply_scheme("vectopen")

func test_esquemas_cambian_las_teclas() -> void:
	var vi = get_tree().root.get_node("VectopenInput")
	vi.apply_scheme("illustrator")
	assert_array(_keys("tool_ellipse")).contains([KEY_L])
	assert_bool(KEY_X in _keys("delete")).is_false()   # en Illustrator X no borra
	assert_str(vi.current_scheme()).is_equal("illustrator")
	vi.apply_scheme("inkscape")
	assert_array(_keys("tool_select")).contains([KEY_S, KEY_F1])
	vi.apply_scheme("affinity")
	assert_array(_keys("duplicate")).contains([KEY_J])
	vi.apply_scheme("vectopen")
	assert_array(_keys("tool_ellipse")).contains([KEY_E])
	assert_bool(KEY_X in _keys("delete")).is_true()

func test_ningun_esquema_repite_tecla_en_herramientas() -> void:
	var vi = get_tree().root.get_node("VectopenInput")
	for sc in vi.SCHEMES:
		var seen := {}
		for a in vi.TOOL_ACTIONS:
			for e in vi.scheme_binds(sc, a):
				var k := "%s|%s" % [e.get("key"), e.get("shift", false)]
				assert_bool(seen.has(k)).override_failure_message("%s: %s repetida en %s y %s" % [sc, k, seen.get(k), a]).is_false()
				seen[k] = a
