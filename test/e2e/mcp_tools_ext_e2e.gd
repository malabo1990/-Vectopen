# =============================================================================
# MCP de Vectopen 0.2.0 — herramientas ampliadas (mcp_tools_ext.gd).
# Cada llamada pasa por JSON ida y vuelta (como llega de un agente real) y por
# el despachador MCP (tools/call). Comprueba que:
#   · cada herramienta toca SOLO lo pedido (objetos, propiedades, ajustes);
#   · la selección del usuario no cambia al leer/escribir propiedades;
#   · todo se deshace en un paso;
#   · las respuestas son compactas (ids cortos, sin volcar el documento);
#   · los scripts solo corren con «Permitir scripts».
#   flatpak run --command=godot org.godotengine.Godot --path . --screen 1 \
#       -s res://test/e2e/mcp_tools_ext_e2e.gd
# =============================================================================
extends SceneTree

var K
var srv: Node

func _init() -> void:
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

## tools/call como un cliente MCP: args y respuesta pasan por JSON.
func mcp(tool: String, args: Dictionary = {}) -> Dictionary:
	var a = JSON.parse_string(JSON.stringify(args))
	var res: Dictionary = await srv._dispatch("tools/call", {"name": tool, "arguments": a})
	var text := String(res["content"][0]["text"])
	if bool(res.get("isError", false)):
		return {"_error": text, "_bytes": text.length()}
	var d = JSON.parse_string(text)
	if not (d is Dictionary):
		d = {"_raw": d}
	d["_bytes"] = text.length()
	return d

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mcp_tools_ext")
	if not await K.boot("modern"):
		quit(1)
		return
	srv = root.get_node("VectopenMCPServer")
	var api = K.api
	var hm = K.hm
	var ab: Node2D = await K.artboard(Vector2(800, 600), "Pag")
	var r1 = api.add_rect(Vector2(200, 200), Vector2(120, 80))
	r1.name = "Caja"
	var r2 = api.add_rect(Vector2(500, 200), Vector2(120, 80))
	r2.name = "Otra"
	var st = api.add_star(Vector2(350, 420), 60.0)
	st.name = "Estrella"
	var tx = api.add_text(Vector2(80, 500), "Hola mundo", 24)
	tx.name = "Titulo"
	await K.frames(4)

	# ── tools/list incluye las nuevas
	var lst: Dictionary = await srv._dispatch("tools/list", {})
	var names: Array = (lst["tools"] as Array).map(func(t): return t["name"])
	for n in ["find", "tree", "get", "set", "action", "api", "settings", "addons", "script"]:
		K.check("tools/list tiene «%s»" % n, names.has(n))
	K.check("versión 0.2.0", srv.SERVER_VERSION == "0.2.0")

	# ── ACTIONS existen de verdad en el menú (ContextMenuActions._execute)
	var src: String = load("res://script_gdscript/ui/context_menu_actions.gd").source_code
	var missing := []
	for a in srv._ext.ACTIONS:
		if not src.contains('"%s"' % a):
			missing.append(a)
	K.check("todas las acciones MCP existen en el menú", missing.is_empty(), str(missing))

	# ── find / tree: ids cortos y respuesta pequeña
	var f := await mcp("find", {"query": "caj"})
	K.check("find por nombre → @Pag/Caja", f.get("ids", []) == ["@Pag/Caja"], str(f))
	var fk := await mcp("find", {"kind": "star"})
	K.check("find por tipo → la estrella", fk.get("ids", []) == ["@Pag/Estrella"], str(fk))
	var tr0 := await mcp("tree", {})
	K.check("tree lista los 4 objetos", (tr0.get("children", []) as Array).size() == 4, str(tr0).left(300))
	K.check("tree es compacto (< 400 bytes)", int(tr0["_bytes"]) < 400, str(tr0["_bytes"]))

	# ── get: solo lo pedido, sin tocar la selección del usuario
	api.select([r2])
	await K.frames(2)
	var g := await mcp("get", {"ids": ["@Pag/Caja"], "props": ["width", "fill_color"]})
	var gc: Dictionary = g.get("@Pag/Caja", {})
	K.check("get devuelve solo width y fill_color", gc.size() == 2 and gc.has("width") and gc.has("fill_color"), str(g))
	K.check("get: color en #hex", String(gc.get("fill_color", "")).begins_with("#"), str(gc))
	K.check("get no cambia la selección del usuario", K.sm.get_selected() == [r2], str(K.sm.get_selected()))

	# ── set: solo esas propiedades, en ese objeto, un paso de deshacer
	var w_other: float = float(api.get_prop(r2, "width"))
	var fill_before: Color = r1.fill_color
	var steps0: int = hm._undo_redo.undo_stack.size() if "undo_stack" in hm._undo_redo else -1
	var s := await mcp("set", {"ids": ["@Caja"], "values": {"fill_color": "#ff0000", "width": 200, "rotation": 15}})
	await K.frames(2)
	K.check("set aplica las 3", (s.get("set", []) as Array).size() == 3 and not s.has("skipped"), str(s))
	K.check("set: relleno rojo", r1.fill_color.is_equal_approx(Color(1, 0, 0)), str(r1.fill_color))
	K.check("set: ancho 200", is_equal_approx(float(api.get_prop(r1, "width")), 200.0), str(api.get_prop(r1, "width")))
	K.check("set no toca el otro objeto", is_equal_approx(float(api.get_prop(r2, "width")), w_other))
	K.check("set no cambia la selección del usuario", K.sm.get_selected() == [r2], str(K.sm.get_selected()))
	if steps0 >= 0:
		K.check("set = un solo paso de deshacer", hm._undo_redo.undo_stack.size() == steps0 + 1, "%d → %d" % [steps0, hm._undo_redo.undo_stack.size()])
	await mcp("undo")
	await K.frames(2)
	K.check("deshacer devuelve las 3 a la vez", r1.fill_color.is_equal_approx(fill_before) and not is_equal_approx(float(api.get_prop(r1, "width")), 200.0))
	var bad := await mcp("set", {"ids": ["@Caja"], "values": {"no_existe": 1, "opacity": 0.5}})
	K.check("set rechaza lo desconocido y aplica lo válido", bad.get("set", []) == ["opacity"] and (bad.get("skipped", {}) as Dictionary).has("no_existe"), str(bad))
	var none := await mcp("set", {"ids": ["@Pag/NoHay"], "values": {"opacity": 0.5}})
	K.check("set con id inexistente → error claro", none.has("_error"), str(none))

	# ── set_property clásico con color de luz/hex convertido por tipo
	api.select([r1])
	await K.frames(1)
	var sp := await mcp("set_property", {"prop": "stroke_color", "value": "#00ff00"})
	await K.frames(1)
	K.check("set_property convierte #hex a color", not sp.has("_error") and r1.stroke_color.is_equal_approx(Color(0, 1, 0)), str(r1.stroke_color))

	# ── action: lista, agrupar solo los ids dados, deshacer
	var al := await mcp("action", {"query": "boolean"})
	K.check("action sin id lista (filtrada)", (al.get("actions", []) as Array).has("boolean_union") and (al.get("actions", []) as Array).size() < 10, str(al))
	var n_before: int = api.shapes(ab).size()
	var grp := await mcp("action", {"id": "group", "ids": ["@Caja", "@Otra"]})
	await K.frames(3)
	var gsel: Array = grp.get("selection", [])
	var gnode = srv._ext.resolve(gsel[0]) if gsel.size() == 1 else null
	K.check("action group agrupa solo esos dos", gnode != null and api.kind_of(gnode) == "group" and api.shapes(gnode).size() == 2, str(grp))
	K.check("action group: la estrella y el texto siguen fuera", st.get_parent() == ab and tx.get_parent() == ab)
	await mcp("undo")
	await K.frames(3)
	K.check("deshacer el grupo", api.shapes(ab).size() == n_before and r1.get_parent() == ab, "%d vs %d" % [api.shapes(ab).size(), n_before])
	var bad_a := await mcp("action", {"id": "format_disk"})
	K.check("action desconocida → error", bad_a.has("_error"))

	# ── api: referencia filtrada y llamadas con @ids, #hex y [x,y]
	var ref := await mcp("api", {"query": "estrella"})
	K.check("api sin método da referencia filtrada", (ref.get("methods", []) as Array).size() >= 1 and (ref.get("methods", []) as Array).size() < 10, str(ref).left(200))
	var ar := await mcp("api", {"method": "add_ellipse", "args": [[600, 450], [80, 40]]})
	var el = srv._ext.resolve(ar.get("result", ""))
	K.check("api add_ellipse con [x,y] crea la elipse y devuelve su id", el != null and api.kind_of(el) == "ellipse", str(ar))
	var af := await mcp("api", {"method": "set_fill", "args": [ar.get("result", ""), "#0000ff"]})
	K.check("api set_fill con @id y #hex", not af.has("_error") and el != null and el.fill_color.is_equal_approx(Color(0, 0, 1)), str(af))
	var gp := await mcp("api", {"method": "get_prop", "args": ["@Estrella", "points_count"]})
	K.check("api get_prop lee de un objeto", int(gp.get("result", 0)) == 5, str(gp))
	var blk := await mcp("api", {"method": "register_operator", "args": []})
	K.check("api bloquea métodos con Callables", blk.has("_error"))
	var miss := await mcp("api", {"method": "set_fill", "args": ["@NoExiste", "#000000"]})
	K.check("api con objeto inexistente → error claro", miss.has("_error") and String(miss["_error"]).contains("no encontrado"), str(miss))

	# ── settings: leer solo lo pedido, cambiar solo eso, valores válidos
	var s0 := await mcp("settings", {"keys": ["grid", "grid_size"]})
	K.check("settings lee solo las claves pedidas", s0.has("grid") and s0.has("grid_size") and not s0.has("ui_mode"), str(s0))
	var grid0 = s0.get("grid")
	var mode0 := String(K.t.root.get_node("GlobalUI").get_ui_mode())
	var sc := await mcp("settings", {"values": {"grid": not bool(grid0), "grid_size": 25}})
	K.check("settings cambia la rejilla", (sc.get("changed", {}) as Dictionary).get("grid") == (not bool(grid0)) and is_equal_approx(float(sc["changed"].get("grid_size", 0)), 25.0), str(sc))
	K.check("settings no toca lo demás (modo de interfaz)", String(K.t.root.get_node("GlobalUI").get_ui_mode()) == mode0)
	var sb := await mcp("settings", {"values": {"ui_mode": "inventado"}})
	K.check("settings rechaza valores no válidos", (sb.get("rejected", {}) as Dictionary).has("ui_mode"), str(sb))
	var sd := await mcp("settings", {"keys": ["ui_mode"], "describe": true})
	K.check("settings describe da los valores válidos", (sd.get("allowed", {}) as Dictionary).has("ui_mode"), str(sd))
	await mcp("settings", {"values": {"grid": grid0, "grid_size": s0.get("grid_size")}})

	# ── addons
	var ad := await mcp("addons", {})
	var lst_ad: Array = ad.get("addons", [])
	K.check("addons list (compacta: id, name, on)", lst_ad.size() > 0 and (lst_ad[0] as Dictionary).has("id") and (lst_ad[0] as Dictionary).has("on"), str(ad).left(200))
	var unk := await mcp("addons", {"op": "enable", "id": "no_existe"})
	K.check("addons con id desconocido → error", unk.has("_error"))

	# ── script: apagado por defecto; con permiso corre y se deshace entero
	var was: bool = srv.scripts_allowed()
	# El interruptor de Preferencias › Integraciones IA lo cambia (y se guarda).
	var chk := root.find_child("McpAllowScripts", true, false) as CheckBox
	K.check("Preferencias tiene «Permitir scripts»", chk != null)
	if chk:
		chk.button_pressed = not was
		K.check("el interruptor cambia el permiso", srv.scripts_allowed() == (not was))
		var cfg := ConfigFile.new()
		cfg.load("user://vectopen_mcp.cfg")
		K.check("el permiso se guarda", bool(cfg.get_value("mcp", "allow_scripts", was)) == (not was))
		chk.button_pressed = was
		K.check("y se puede volver a apagar", srv.scripts_allowed() == was)
	srv._allow_scripts = false
	var sl := await mcp("script", {"op": "list"})
	K.check("script list responde", sl.has("scripts"), str(sl).left(200))
	var deny := await mcp("script", {"op": "run", "code": "func run():\n\tapi.add_rect(Vector2(50,50), Vector2(10,10))\n"})
	K.check("script run sin permiso → error y no crea nada", deny.has("_error") and api.shapes(ab).size() == n_before + 1, str(deny))
	srv._allow_scripts = true
	var n1: int = api.shapes(ab).size()
	var ok := await mcp("script", {"op": "run", "code": "func run():\n\tapi.add_rect(Vector2(50,50), Vector2(10,10))\n\tapi.add_rect(Vector2(80,50), Vector2(10,10))\n\tprint(\"hecho\")\n"})
	await K.frames(2)
	K.check("script run con permiso crea 2 objetos", bool(ok.get("ok", false)) and api.shapes(ab).size() == n1 + 2, str(ok))
	K.check("script run devuelve su salida", str(ok.get("output", [])).contains("hecho"), str(ok))
	await mcp("undo")
	await K.frames(2)
	K.check("deshacer quita el script entero", api.shapes(ab).size() == n1, "%d vs %d" % [api.shapes(ab).size(), n1])
	var err := await mcp("script", {"op": "run", "code": "func run():\n\tapi.add_rect(Vector2(50,50), Vector2(10,10))\n\tapi.error(\"mal\")\n"})
	await K.frames(2)
	K.check("script con error no deja nada", not bool(err.get("ok", true)) and api.shapes(ab).size() == n1, str(err))
	srv.set_scripts_allowed(was)

	# ── compatibilidad: rutas absolutas siguen valiendo
	var abs_path := String(r1.get_path())
	var ga := await mcp("get_properties", {"paths": [abs_path]})
	K.check("get_properties con ruta absoluta (compat)", ga.has("width") or ga.size() > 2, str(ga).left(120))

	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)
