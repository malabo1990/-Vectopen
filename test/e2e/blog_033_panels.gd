# Capturas del blog 0.3.3: los paneles de herramienta, en 4K y en inglés.
# Vale también con la 0.3.2 (para el antes y el después). THEME=light|dark.
extends SceneTree
var K
var OUT := OS.get_environment("OUT")
func _init() -> void:
	_run.call_deferred()

func panel(n: String) -> Control:
	for c in root.find_children(n, "Control", true, false):
		if c is PanelContainer and c.is_visible_in_tree() and c.size.x > 60:
			return c
	return null

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, OUT)
	if not await K.boot("smart"):
		quit(1)
		return
	root.get_node("LanguageManager").set_locale("en", false)
	var th := OS.get_environment("THEME") if OS.get_environment("THEME") != "" else "light"
	root.get_node("ThemeManager").set_mode(th)
	root.get_node("PerformanceManager").set_idle_render(false)
	root.get_node("UIScaleService").set_scale(2.0, false)
	var ab: Node2D = await K.artboard(Vector2(900, 600), "Panels")
	await K.look_at(ab, 0.6)
	var path: Path2D = K.api.add_path(PackedVector2Array([Vector2(300, 200), Vector2(400, 350), Vector2(550, 220)]), false)
	var tx: Node2D = K.api.add_text(Vector2(450, 420), "Coast", 40, Color.BLACK)
	for n in ["bezier", "brush", "text", "smartfill"]:
		K.api.select([path] if n == "bezier" else [tx] if n == "text" else [])
		if n == "brush":
			K.canvas.switch_tool("brush")
		elif n == "bezier":
			K.canvas.switch_tool("move")
		await K.frames(6)
		root.get_node("GlobalEvents").emit_safe("request_tool_panel", n)
		await K.frames(40)
		var p := panel(n)
		if p == null:
			print("SIN PANEL ", n)
			continue
		RenderingServer.force_draw(false)
		var im := root.get_texture().get_image()
		var xf := p.get_global_transform_with_canvas()
		var r := Rect2(xf.origin, p.size * xf.get_scale())
		var k := im.get_width() / float(root.get_visible_rect().size.x)
		r = Rect2(r.position * k, r.size * k)
		print("PANEL %s px=%s rect=%s" % [n, p.size, r])
		im.get_region(Rect2i(r.grow(0)).intersection(Rect2i(Vector2i.ZERO, im.get_size()))).save_png("%s/%s_%s.png" % [OUT, n, th])
	print("RESULT: OK")
	quit(0)
