extends GdUnitTestSuite

## Issue #11: avisos internos de las ventanas emergentes de Godot no deben
## mostrar «Se ha producido un error interno» (sí quedan en el informe).

const EH = preload("res://autoloads/ErrorHandler.gd")

func test_aviso_interno_de_popup_no_se_muestra() -> void:
	var t := "Attempt to disconnect a nonexistent connection from 'root:<Window#32497468779>'. Signal: 'focus_entered', callable: ''."
	assert_bool(EH.ErrorHandlerNoise.is_engine_noise(t, "core/object/object.cpp", "")).is_true()

func test_si_lo_provoca_un_script_si_se_avisa() -> void:
	var t := "Attempt to disconnect a nonexistent connection from 'root:<Window#1>'. Signal: 'focus_entered', callable: ''."
	assert_bool(EH.ErrorHandlerNoise.is_engine_noise(t, "core/object/object.cpp", "res://x.gd:10 in f()")).is_false()
	assert_bool(EH.ErrorHandlerNoise.is_engine_noise(t, "res://x.gd", "")).is_false()

func test_otros_errores_si_se_avisan() -> void:
	assert_bool(EH.ErrorHandlerNoise.is_engine_noise("Invalid access to property", "core/object/object.cpp", "")).is_false()
	var mine := "Attempt to disconnect a nonexistent connection from 'Button:<Button#5>'. Signal: 'pressed', callable: 'X::f'."
	assert_bool(EH.ErrorHandlerNoise.is_engine_noise(mine, "core/object/object.cpp", "")).is_false()
