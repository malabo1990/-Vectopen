## AUDITORÍA de reinicio: abrir la app con ajustes YA guardados (valores
## normales, extremos y rotos) y comprobar que todo panel visible cabe.
## USER_CFG = carpeta con .cfg reales que copiar antes de arrancar.
extends SceneTree
var K
const EXTREME := {
	"panel_heights.cfg": ["height", {"files": 99999.0}],
	"bottom_shelves.cfg": ["shelves", {"brush": true, "recents": true}],
	"vectopen_ruler.cfg": ["ruler", {"size": 9999.0, "thickness": -5.0}],
	"vectopen_assets_ui.cfg": ["ui", {"size": 9999, "view": 77}],
}
func _init() -> void:
	var kind := OS.get_environment("KIND")
	if kind == "real":
		for f in DirAccess.get_files_at("user://real_cfg"):
			DirAccess.copy_absolute("user://real_cfg/" + f, "user://" + f)
	elif kind == "extremo":
		for f in EXTREME:
			var c := ConfigFile.new()
			for k in EXTREME[f][1]: c.set_value(EXTREME[f][0], k, EXTREME[f][1][k])
			c.save("user://" + f)
	elif kind == "roto":
		for f in DirAccess.get_files_at("user://real_cfg"):
			var w := FileAccess.open("user://" + f, FileAccess.WRITE)
			w.store_string("[roto\nx = = {{{ \u0001")
	_run.call_deferred()
	create_timer(58.0).timeout.connect(func() -> void: quit(2))
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://restart")
	K.check("arranque", await K.boot("smart"))
	root.get_node("PerformanceManager").set_idle_render(false)
	var gui = root.get_node("GlobalUI")
	var ab = await K.artboard(Vector2(700, 500), "R")
	var r = K.api.add_rect(Vector2(200, 200), Vector2(100, 80))
	var seen := {}
	for sig in ["request_export_dialog"]:
		root.get_node("GlobalEvents").emit_safe(sig)
	for mode in ["smart", "modern", "professional"]:
		gui.set_ui_mode(mode)
		await K.frames(20)
		K.sm.set_selection([r] as Array[Node2D])
		await K.frames(8)
		var vp := Rect2(Vector2.ZERO, root.get_visible_rect().size)
		for nm in ["Panel_export", "pickr_color_windows", "panel__effects", "panel__patterns", "Panel_PREVIEW"]:
			var p := root.find_child(nm, true, false) as Control
			if p == null: continue
			var was := p.visible
			p.visible = true
			await K.frames(10)
			var g := p.get_global_rect()
			var ok: bool = vp.grow(3.0).encloses(g) or not p.is_visible_in_tree()
			K.check("%s · %s cabe en la ventana" % [mode, nm], ok, "%s en %s" % [g, vp.size])
			p.visible = was
			await K.frames(2)
	print("RESULT: ", K.fails)
	quit(K.fails)
