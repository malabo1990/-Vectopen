extends SceneTree
## Modern: orden del inspector (2026-12-14) — Alinear y booleanas, Relleno,
## Trazo, Tipografía, Efectos, Filtros… y al final medida / posición /
## rotación (ya se arrastran con la caja de selección).
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://modern_inspector_order")
	if not await K.boot("modern"):
		quit(1); return
	var ab: Node2D = await K.artboard(Vector2(800, 600), "P", Color.WHITE)
	var r = K.api.add_rect(ab.global_position + Vector2(300, 250), Vector2(200, 120), 0.0, "R")
	await K.frames(3)
	K.api.select([r])
	await K.frames(10)
	var di = root.find_child("DockedInspector", true, false)
	K.check("hay inspector Modern", di != null and di.is_visible_in_tree())
	di.ensure_full_panels()
	await K.frames(6)
	var cc: Control = di.content_container
	var idx := func(n) -> int: return n.get_index() if is_instance_valid(n) and n.get_parent() == cc else -1
	var a: int = idx.call(di.sec_align)
	var f: int = idx.call(di.sec_fill)
	var st: int = idx.call(di.sec_stroke)
	var ty: int = idx.call(di.sec_typography)
	var ef: int = idx.call(di.sec_effects)
	var fi: int = idx.call(cc.get_node_or_null("SecFilters"))
	var tr_: int = idx.call(di.transform_panel)
	var ap: int = idx.call(di.sec_appearance)
	K.check("orden: alinear < relleno < trazo < tipografía < efectos < apariencia < filtros < medida", a >= 0 and a < f and f < st and st < ty and ty < ef and ef < ap and ap < fi and fi < tr_, "%d %d %d %d %d %d %d %d" % [a, f, st, ty, ef, ap, fi, tr_])
	var secf: Control = cc.get_node_or_null("SecFilters")
	K.check("Filtros oculto si el objeto no tiene filtros", secf != null and not secf.visible)
	var vis_first := ""
	for c in cc.get_children():
		if (c as Control).visible and c != di.sec_canvas and c != di.sec_tool:
			vis_first = c.name if vis_first == "" else vis_first
	K.check("con una figura, lo primero visible es Alinear", vis_first == String(di.sec_align.name), vis_first)
	# Barras de desplazamiento finas y comunes
	var wide: Array = []
	for b in root.find_children("*", "VScrollBar", true, false):
		var vb := b as VScrollBar
		if vb.is_visible_in_tree() and vb.size.y > 40:
			var g = vb.get_theme_stylebox("grabber")
			if vb.size.x > 6.5 or not (g is StyleBoxFlat and int(g.content_margin_left) == 2):
				wide.append("%s w=%.0f" % [vb.get_path(), vb.size.x])
	K.check("barras de desplazamiento finas (≤ 6 px) y con el asa común", wide.is_empty(), str(wide))
	await K.shot("inspector_modern_orden")
	print("RESULT: %s" % ("OK" if K.fails == 0 else "FAIL (%d)" % K.fails))
	quit(0 if K.fails == 0 else 1)
