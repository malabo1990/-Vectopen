# =============================================================================
# Inspector de Modern: la flecha de los módulos plegables (Diseño,
# Apariencia, Relleno…) va a la DERECHA, a 10 px del marco del panel, y no
# se monta encima de los botones de la cabecera («+», ojo).
#   test/run_e2e.sh inspector_chevron_e2e
# =============================================================================
extends SceneTree

var K

func _init() -> void:
	_run.call_deferred()
	create_timer(150.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://inspector_chevron")
	if not await K.boot("modern"):
		quit(1)
		return
	var api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 600), "P", Color.WHITE)
	api.select([api.add_rect(ab.global_position + Vector2(200, 200), Vector2(160, 120))])
	await K.frames(10)
	var di: Control = root.find_child("DockedInspector", true, false)
	K.check("inspector de Modern", di != null)
	var heads := 0
	var bad := []
	for e in di._collapsible:
		var head: Control = e[1]
		if not head.is_visible_in_tree():
			continue
		heads += 1
		var gx: float = (head.get_global_transform() * Vector2(di._chevron_x(head), 0)).x
		var frame_r := di.get_global_rect().end.x
		for v in di.find_children("*", "VScrollBar", true, false):
			if (v as Control).is_visible_in_tree() and (v as Control).get_global_rect().end.x >= frame_r - 2.0:
				frame_r = (v as Control).get_global_rect().position.x
		var gap := frame_r - (gx + 4.5)
		var left_of_buttons := true
		for b in head.find_children("*", "BaseButton", true, false):
			if (b as Control).is_visible_in_tree() and (b as Control).get_global_rect().end.x > gx - 4.5:
				left_of_buttons = false
		if absf(gap - 10.0) > 1.5 or not left_of_buttons:
			bad.append("%s hueco %.1f px botones %s" % [e[2], gap, left_of_buttons])
	K.check("flechas a la derecha, a 10 px del marco, sin tapar botones", heads >= 3 and bad.is_empty(), "%d cabeceras %s" % [heads, str(bad)])
	di._toggle_collapsed("appearance")
	await K.frames(6)
	await K.shot("inspector")
	di._toggle_collapsed("appearance")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
