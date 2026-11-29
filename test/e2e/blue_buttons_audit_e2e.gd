## Auditoría (UI_DESIGN regla 5, «cero azul en la selección»): botones con el
## FONDO azul (relleno de acento) en Smart, Modern y Pro, tema claro y oscuro,
## con los paneles principales abiertos y un objeto seleccionado. Los
## activos deben ir como Capas: gris elevado y borde fino.
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(300.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func bluish(c: Color) -> bool:
	return c.a > 0.5 and c.b > 0.45 and c.b - c.r > 0.22 and c.b - c.g > 0.08

func box_bg(b: Button, st: String) -> Color:
	var sb: StyleBox = b.get_theme_stylebox(st)
	if sb is StyleBoxFlat and (sb as StyleBoxFlat).draw_center:
		return (sb as StyleBoxFlat).bg_color
	return Color(0, 0, 0, 0)

func audit(tag: String) -> Array:
	var bad: Array = []
	for b in root.find_children("*", "Button", true, false):
		var btn := b as Button
		if not btn.is_visible_in_tree() or btn.get_global_rect().size.x < 4:
			continue
		var states := ["normal", "hover"]
		if btn.toggle_mode:
			states += ["pressed", "hover_pressed"]
		var active := btn.toggle_mode and btn.button_pressed
		for st in states:
			var c := box_bg(btn, st)
			# el estado que SE VE: normal, o pressed si está activo
			var is_seen: bool = (st == "pressed" and active) or (st == "normal" and not active)
			if bluish(c) and (is_seen or st == "pressed"):
				var sc: Script = btn.get_script()
				var host := btn.get_parent()
				var owner_script := ""
				while host and owner_script == "":
					if host.get_script():
						owner_script = String(host.get_script().resource_path).get_file()
					host = host.get_parent()
				bad.append("%s|%s|%s|%s|%s" % [tag, btn.name, st, c.to_html(false), owner_script])
				break
	return bad

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://blue_audit")
	var all: Array = []
	for theme_mode in ["light", "dark"]:
		for mode in ["smart", "modern", "professional"]:
			if not await K.boot(mode):
				quit(1)
				return
			api = K.api
			root.get_node("ThemeManager").set_mode(theme_mode)
			await K.frames(6)
			var ab: Node2D = await K.artboard(Vector2(800, 600), "Azul", Color.WHITE)
			var a = api.add_rect(Vector2(200, 200), Vector2(100, 80), 0.0, "A")
			var b2 = api.add_rect(Vector2(400, 200), Vector2(100, 80), 0.0, "B")
			api.select([a, b2])
			await K.frames(8)
			all.append_array(audit("%s/%s/sel" % [theme_mode, mode]))
			if theme_mode == "light":
				await K.shot("sel_%s" % mode)
			for tool in ["brush", "light", "bezier", "blend"]:
				K.canvas.switch_tool(tool)
				await K.frames(6)
				all.append_array(audit("%s/%s/%s" % [theme_mode, mode, tool]))
			K.canvas.switch_tool("move")
	var seen := {}
	for line in all:
		var parts: PackedStringArray = String(line).split("|")
		var key := parts[1] + "|" + parts[4]
		if seen.has(key):
			continue
		seen[key] = true
		print("AZUL ", line)
	print("RESULT: %d botones azules distintos" % seen.size())
	quit(0)
