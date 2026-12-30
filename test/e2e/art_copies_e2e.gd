## Copias de los objetos vivos (arte procedural y «Repetir») con el teclado:
## Ctrl+D y Ctrl+C / Ctrl+V dan una copia independiente y viva; PDF vectorial;
## repetir un componente enlazado y editar el componente.
extends SceneTree
var K
func _init() -> void:
	_run.call_deferred()
	create_timer(60.0).timeout.connect(func() -> void:
		print("TIMEOUT")
		quit(2))
func key(code: Key, ctrl := true) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = down
		Input.parse_input_event(e)
		await K.frames(2)
	await K.frames(4)
func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://art_copies")
	K.check("arranque", await K.boot("modern"))
	var A = load("res://script_gdscript/shapes/art_object.gd")
	var a = K.api
	var ab = await K.artboard(Vector2(1200, 900), "Copias")
	await K.look_at(ab)
	var host = a.add_rect(Vector2(240, 210), Vector2(320, 260))
	var g = a.make_art("ht_classic", host, {"cell": 24.0})
	await K.frames(4)
	var sig := func(x) -> int: return hash(A.layers_of(x).map(func(c): return [c.curve.get("_data")["points"], c.subpaths.size(), c.fill_color]))
	var s0: int = sig.call(g)
	for how in ["Ctrl+D", "Ctrl+C y Ctrl+V"]:
		a.select([g])
		await K.frames(3)
		var before: int = ab.get_child_count()
		if how == "Ctrl+D":
			await key(KEY_D)
		else:
			await key(KEY_C)
			await key(KEY_V)
		var c = a.selection()[0] if a.selection().size() == 1 else null
		var ok: bool = c != null and c != g and ab.get_child_count() == before + 1 and A.is_art(c)
		K.check("%s: copia viva" % how, ok, str(c))
		if not ok:
			continue
		K.check("%s: igual a la original" % how, sig.call(c) == s0)
		a.set_position(c, Vector2(620, 200) if how == "Ctrl+D" else Vector2(980, 200))
		a.art_set(c, {"cell": 48.0, "shape": "diamond"})
		await K.frames(4)
		K.check("%s: cambiar la copia no toca la original" % how, sig.call(c) != s0 and sig.call(g) == s0 and float(A.params(g)["cell"]) == 24.0, str(A.params(g)["cell"]))
		a.art_set(g, {"cell": 24.0})
		await K.frames(2)
		K.check("%s: y al revés" % how, float(A.params(c)["cell"]) == 48.0)
	# ── componente repetido ──
	var star = a.add_star(Vector2(120, 600), 40)
	var sym = a.make_symbol([star], "Estrella")
	var inst = a.place_symbol(sym, Vector2(260, 600))
	var rp = a.make_repeat([inst], {"mode": "grid", "cols": 4, "rows": 2, "gap_x": 20.0, "gap_y": 20.0})
	await K.frames(6)
	K.check("repetir un componente", rp != null and rp.get_child_count() >= 2, str(rp))
	var col := func(n: Node) -> Array:
		var out := []
		for s in n.find_children("*", "", true, false):
			if "fill_color" in s:
				out.append((s.fill_color as Color).to_html(false))
		return out
	var c0: Array = col.call(rp)
	a.set_props(star, {"fill_color": Color("#ff0055")})
	a.sync_symbols()
	await K.frames(10)
	var c1: Array = col.call(rp)
	K.check("editar el componente cambia sus repeticiones", not c1.is_empty() and c1.all(func(h): return h == "ff0055"), "%s → %s" % [c0.slice(0, 3), c1.slice(0, 8)])
	a.select([rp])
	await K.frames(3)
	await key(KEY_D)
	var rc = a.selection()[0] if a.selection().size() == 1 else null
	K.check("Ctrl+D en una repetición: copia viva", rc != null and rc != rp and not a.repeat_params(rc).is_empty())
	if rc and rc != rp:
		var mt = root.get_node("InspectorCore")._mt
		var r0: Rect2 = mt._global_rect(rp)
		var r1: Rect2 = mt._global_rect(rc)
		K.check("Ctrl+D la deja junto a la original", r1.position.distance_to(r0.position) < 60.0 and r1.size.distance_to(r0.size) < 2.0, "%s %s" % [r0, r1])
		rc.position += Vector2(500, 0)
		a.repeat_set(rc, {"cols": 2})
		await K.frames(4)
		K.check("y es independiente", int(a.repeat_params(rp)["cols"]) == 4 and int(a.repeat_params(rc)["cols"]) == 2, "%s %s" % [a.repeat_params(rp)["cols"], a.repeat_params(rc)["cols"]])
	a.select([])
	await K.frames(6)
	await K.shot("1_copias")
	# ── PDF ──
	var pdf := "user://art_copies/copias.pdf"
	K.check("PDF", a.export(pdf, ab))
	await K.frames(30)
	print("PDF ", ProjectSettings.globalize_path(pdf))
	await K.save_reload("copias")
	print("RESULT: ", "OK" if K.fails == 0 else "%d FALLOS" % K.fails)
	quit()
