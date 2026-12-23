# =============================================================================
# Exportar sectores, imprimir desde un script y la vista previa de imprimir
# llevan los EFECTOS (antes solo el menú y el diálogo al imprimir).
#   test/run_e2e.sh export_script_fx_e2e
# =============================================================================
extends SceneTree

const PS = preload("res://script_gdscript/system/print_service.gd")
var K

func _init() -> void:
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

## Cuenta un texto dentro de un binario.
func _count(b: PackedByteArray, t: String) -> int:
	return b.hex_encode().count(t.to_ascii_buffer().hex_encode())

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://export_script_fx")
	if not await K.boot("smart"):
		quit(1)
		return
	var api = K.api
	var sent: Array = []
	PS.runner = func(cmd: String, args: PackedStringArray) -> Dictionary:
		if cmd == "lp":
			sent.append(args)
			return {"code": 0, "out": "ok"}
		return {"code": 0, "out": "Prueba\n"} if args.has("-e") else {"code": 1, "out": ""}
	var ab: Node2D = await K.artboard(Vector2(400, 400), "FX", Color.WHITE)
	var plain: PackedByteArray
	var r = api.add_rect(Vector2(200, 200), Vector2(100, 100), 0.0, "R")
	r.fill_color = Color.RED
	await K.frames(4)
	await api.print_pages("Prueba", {})
	plain = FileAccess.get_file_as_bytes(sent[-1][-1])
	K.check("sin efectos no hay imágenes en la impresión", _count(plain, "/Subtype /Image") == 0)
	api.add_effect(r, "Drop Shadow", {"offset_x": 40.0, "offset_y": 40.0, "color": Color.BLACK})
	api.add_slice(Rect2(100, 100, 220, 220), "Sector")
	await K.frames(6)
	# ── sectores ──
	var out: Array = await api.export_slices("user://export_script_fx/s", ["png", "svg", "pdf"], [1.0, 2.0])
	K.check("sectores: 4 archivos", out.size() == 4, str(out))
	var by := {}
	for p in out:
		by[String(p).get_file()] = p
	var img := Image.load_from_file(by.get("Sector.png", ""))
	# (265,265) de la página: fuera del cuadrado, dentro de la sombra
	K.check("sector PNG con sombra", img != null and img.get_size() == Vector2i(220, 220) and img.get_pixel(165, 165).a > 0.1, str(img.get_pixel(165, 165)) if img else "")
	K.check("sector PNG con su figura", img != null and img.get_pixel(100, 100).r > 0.9)
	K.check("sector SVG con sombra", FileAccess.get_file_as_string(by.get("Sector.svg", "")).contains("<image"))
	K.check("sector PDF con sombra", _count(FileAccess.get_file_as_bytes(by.get("Sector.pdf", "")), "/Subtype /Image") > 0)
	# ── imprimir desde un script ──
	var res: Dictionary = await api.print_pages("Prueba", {"pages": "current"})
	K.check("print_pages: enviado con sombra", res["ok"] and _count(FileAccess.get_file_as_bytes(sent[-1][-1]), "/Subtype /Image") > 0, str(res))
	# ── cada página con su sangrado ──
	var ab2: Node2D = await K.artboard(Vector2(300, 300), "B", Color.WHITE)
	ab.bleed = 10.0
	ab2.bleed = 30.0
	var pdf := PS.build_pdf([ab, ab2], {"bleed": true, "paper": "document"})
	var tx := pdf.hex_encode()
	K.check("cada página con su sangrado", tx.contains("/MediaBox [0 0 315".to_ascii_buffer().hex_encode()) and tx.contains("/MediaBox [0 0 270".to_ascii_buffer().hex_encode()))
	ab.bleed = 0.0
	ab2.bleed = 0.0
	api.set_active_artboard(ab)
	# ── vista previa ──
	var d = api.print_dialog()
	d.ui_pages.select(1)
	d._refresh()
	await K.frames(20)
	var t: Texture2D = d.preview.get("tex")
	var pi: Image = t.get_image() if t else null
	var paper := pi != null
	var dark := false
	if paper:
		var s := pi.get_size()
		pi.save_png("user://export_script_fx/preview.png")
		if d.settings()["paper"] == "document":
			dark = pi.get_pixel(int(s.x * 0.67), int(s.y * 0.67)).v < 0.95
	K.check("vista previa con sombra", dark, "%s %s" % [pi.get_size() if pi else "", d.settings()["paper"]])
	await K.shot("dialogo")
	d.queue_free()
	await K.frames(2)
	# cerrar mientras se preparan los efectos no da error
	var d2 = api.print_dialog()
	d2.free()
	await K.frames(12)
	PS.runner = Callable()
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
