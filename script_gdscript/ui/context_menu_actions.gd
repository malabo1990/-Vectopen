# =============================================================================
# VECTOPEN — CONTEXT MENU ACTIONS
# RUTA: res://script_gdscript/ui/context_menu_actions.gd
# Single dispatcher for the actions offered by the canvas context menus
# (Modern and Professional). Z-order and flip changes are registered in
# HistoryManager so they can be undone.
# =============================================================================
class_name ContextMenuActions
extends RefCounted

const _BlendRef = preload("res://script_gdscript/shapes/blend.gd")
const _RepeatRef = preload("res://script_gdscript/shapes/repeat.gd")
const _ArtRef = preload("res://script_gdscript/shapes/art_object.gd")
const _LayoutRef = preload("res://script_gdscript/shapes/auto_layout.gd")
const _TextInShapeRef = preload("res://script_gdscript/text/text_in_shape.gd")
const _AttachedTextRef = preload("res://script_gdscript/text/attached_text_editor.gd")
const _TextOnPathRef = preload("res://script_gdscript/text/text_on_path.gd")
const _EnvelopeRef = preload("res://script_gdscript/shapes/envelope_warp.gd")
const _VectorMatRef = preload("res://script_gdscript/shapes/vector_material.gd")
const _TopoRef = preload("res://script_gdscript/shapes/topology_deform.gd")
const _CadSolverRef = preload("res://script_gdscript/cad/parametric_solver.gd")
const _ResponsiveRef = preload("res://script_gdscript/shapes/responsive_layout.gd")

static func can_make_layout(host: Node) -> bool:
	var sel := selection(host)
	if sel.is_empty():
		return false
	if sel.size() == 1:
		return not _LayoutRef.is_layout(sel[0]) and (String(sel[0].get_meta("shape_type", "")) == "group" or sel[0] is VectorRectangle)
	return sel.all(func(n) -> bool: return n.get_parent() == sel[0].get_parent())

## Plantilla para combinar datos: UN grupo o texto con {campos}.
static func can_data_merge(host: Node) -> bool:
	var sel := selection(host)
	if sel.size() != 1:
		return false
	var n: Node = sel[0]
	var txts: Array = [n] + n.find_children("*", "Node2D", true, false)
	return txts.any(func(t) -> bool: return t.has_meta("text") and String(t.get_meta("text")).contains("{"))

static func is_layout_selected(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return _LayoutRef.is_layout(n))

## Fusión: [A, B, guía|null] con la selección (2 figuras, o 3 si una es un
## trazado abierto = la guía), todas en la misma capa; [] si no vale.
## [claves de abajo arriba, guía o null] para «Crear fusión», o [] si no
## vale: 2 o más figuras hermanas (+ como mucho UN trazado abierto = guía,
## si hay al menos otras dos).
static func blend_parts(host: Node) -> Array:
	var sel: Array = selection(host).filter(func(n) -> bool: return n is Node2D and is_instance_valid(n))
	if sel.size() < 2:
		return []
	var spine: Node2D = null
	if sel.size() >= 3:
		var open_paths: Array = sel.filter(func(n) -> bool: return n is VectorPath and not (n as VectorPath).closed)
		if open_paths.size() == 1:
			spine = open_paths[0]
			sel.erase(spine)
	var parent: Node = sel[0].get_parent()
	for n in sel:
		if n.get_parent() != parent or _BlendRef.blend_of(n) != null:
			return []
	if spine and spine.get_parent() != parent:
		return []
	sel.sort_custom(func(a, b) -> bool: return a.get_index() < b.get_index())
	return [sel, spine]

## Qué se repetiría con lo seleccionado: [objetos, trazado guía o null]; []
## si no se puede. Dos o más objetos y UNA línea abierta: a lo largo de ella.
static func repeat_parts(host: Node) -> Array:
	var sel: Array = selection(host).filter(func(n) -> bool: return is_instance_valid(n))
	if sel.is_empty() or sel.any(func(n) -> bool: return not _RepeatRef.can_repeat(n) or n.get_parent() != sel[0].get_parent()):
		return []
	var guide: Node2D = null
	if sel.size() >= 2:
		var open_paths: Array = sel.filter(func(n) -> bool: return n is VectorPath and not (n as VectorPath).closed)
		if open_paths.size() == 1:
			guide = open_paths[0]
			sel.erase(guide)
	return [sel, guide]

static func is_repeat_selected(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return _RepeatRef.repeat_of(n) != null)

## El dibujo procedural seleccionado (o el de la pieza seleccionada).
static func art_selected(host: Node) -> Node2D:
	var sel := selection(host)
	return _ArtRef.art_of(sel[0]) if sel.size() == 1 else null

## ¿Tiene sentido «Arte procedural…»? Un dibujo, una figura cerrada o una imagen.
static func can_art(host: Node) -> bool:
	var sel := selection(host)
	if sel.size() != 1 or not is_instance_valid(sel[0]):
		return false
	var n: Node = sel[0]
	return _ArtRef.art_of(n) != null or n is Sprite2D or (n is VectorShape and not String(n.get_meta("shape_type", "")).begins_with("text")) \
		or (n is VectorPath and (n as VectorPath).closed)

static func is_blend_selected(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return _BlendRef.blend_of(n) != null)

static func can_make_blend_3d(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and sel[0] is Node2D and _BlendRef.blend_of(sel[0]) == null

static func is_area_text_selected(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and _TextInShapeRef.is_area_text(sel[0])

static func is_universal_path_text_selected(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and _TextOnPathRef.is_path_text(sel[0])

static func is_enveloped_selected(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and _EnvelopeRef.is_enveloped(sel[0])

static func is_topo_selected(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and _TopoRef.is_deformed(sel[0])

static func has_vector_material_selected(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return is_instance_valid(n) and n.has_meta(_VectorMatRef.NODE_META))

## Actions that only make sense with at least one selected shape.
const NEEDS_SELECTION: Array[String] = [
	"edit_attached_text",
	"copy", "cut", "duplicate", "delete",
	"bring_to_front", "bring_forward", "send_backward", "send_to_back",
	"flip_h", "flip_v", "rotate_cw", "rotate_ccw", "group", "ungroup", "ungroup_all", "rename",
	"make_blend", "make_blend_3d", "expand_blend", "release_blend", "make_layout", "release_layout", "data_merge",
	"make_repeat", "expand_repeat", "release_repeat", "art_panel", "art_random", "expand_art", "art_to_image",
	"text_in_shape", "release_text_in_shape", "universal_text_on_path", "release_universal_text_on_path",
	"envelope_flag", "envelope_arch", "envelope_perspective", "envelope_clear",
	"mat_gold", "mat_chrome", "mat_glass", "mat_wood", "mat_plastic", "mat_neon_animated", "mat_clear",
	"topology_mesh", "topology_toggle_mode", "topology_toggle_symmetry", "topology_clear",
	"outline_stroke", "offset_path", "simplify_options", "smooth_options", "trim_paths", "smart_fill", "expand_shape_fx", "recolor", "make_slice", "to_3d", "export_3d",
	"toggle_visibility", "toggle_lock", "invert_fill_stroke",
	"align_left", "align_center_h", "align_right", "align_top", "align_middle", "align_bottom",
	"align_text_left", "align_text_center", "align_text_right",
	"boolean_flatten", "boolean_release", "text_to_curves", "to_bezier",
]
## Actions that need two or more selected shapes.
const NEEDS_MULTI: Array[String] = [
	"dist_h", "dist_v", "distribute_horizontal", "distribute_vertical",
	"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude", "shape_builder", "make_mask", "trim_ends",
	"cad_auto_constrain", "cad_distance", "cad_equal_size", "cad_symmetry"
]

## Acciones de envolvente / malla que solo cambian metadatos: un paso de
## Ctrl+Z cada una (revisión 2026-12-11: antes no se podían deshacer).
const _MetaUndoIds := ["envelope_flag", "envelope_arch", "envelope_perspective", "envelope_clear",
	"topology_mesh", "topology_toggle_mode", "topology_toggle_symmetry", "topology_clear"]
const _HandleUndo = preload("res://script_gdscript/tools/move/handle_undo.gd")

## ¿Hay trazados o figuras que desplazar y recortar?
static func can_edit_paths(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return load("res://script_gdscript/shapes/path_cut.gd").editable(n))

## ¿Hay trazados o trazos de pincel que suavizar?
static func can_smooth(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return load("res://script_gdscript/shapes/paths/path_geometry.gd").can_smooth(n))

static func execute(id: String, host: Node) -> void:
	if id.begins_with("cad_"):
		# Reglas CAD desde el menú: un paso de Ctrl+Z (antes no se deshacían).
		var sel_cad := selection(host)
		var layer_cad: Node = (sel_cad[0] as Node).get_parent() if (not sel_cad.is_empty() and is_instance_valid(sel_cad[0])) else null
		var ph = load("res://script_gdscript/tools/move/parametric_handles.gd")
		var before_cad: Array = ph.snapshot_layer(layer_cad) if layer_cad else []
		_execute(id, host)
		if layer_cad:
			_HandleUndo.commit("CAD · regla", before_cad, ph.snapshot_layer(layer_cad), func() -> void:
				ph.refresh_panel(layer_cad)
				var tr_c := layer_cad.get_tree() if is_instance_valid(layer_cad) else null
				var cv_c = tr_c.get_first_node_in_group("_vectopen_canvas") if tr_c else null
				if is_instance_valid(cv_c):
					cv_c.queue_redraw())
			ph.refresh_panel(layer_cad)
		return
	if id in _MetaUndoIds:
		var nodes := selection(host)
		var metas := [_EnvelopeRef.META, _TopoRef.META]
		var before := _HandleUndo.snapshot(nodes, metas)
		_execute(id, host)
		var resync := func() -> void:
			var tfx = load("res://script_gdscript/text/text_shape_fx.gd")
			for n in nodes:
				if is_instance_valid(n) and tfx != null and tfx.has_shape(n):
					tfx.sync(n)
			var ic_u := host.get_node_or_null("/root/InspectorCore") if is_instance_valid(host) else null
			if ic_u and ic_u.has_method("refresh"):
				ic_u.refresh()
		_HandleUndo.commit("Envolvente / malla" if id.begins_with("envelope") else "Deformación por malla", \
			before, _HandleUndo.snapshot(nodes, metas), resync)
		return
	_execute(id, host)

static func _execute(id: String, host: Node) -> void:
	var mt = move_tool(host)
	var ic := host.get_node_or_null("/root/InspectorCore")
	match id:
		"copy":
			if mt and mt.has_method("copy_selected"): mt.copy_selected()
		"cut":
			if mt and mt.has_method("cut_selected"): mt.cut_selected()
		"paste":
			if mt and mt.has_method("paste_clipboard"): mt.paste_clipboard()
		"duplicate":
			if mt and mt.has_method("duplicate_selected"): mt.duplicate_selected()
		"delete":
			if mt and mt.has_method("delete_selected"): mt.delete_selected()
		"bring_to_front", "bring_forward", "send_backward", "send_to_back":
			arrange(host, id)
		"flip_h":
			flip(host, true)
		"flip_v":
			flip(host, false)
		"rotate_cw":
			rotate_by(host, 90.0)
		"rotate_ccw":
			rotate_by(host, -90.0)
		# Antes llamaban a _on_btn_group_selected / _on_btn_ungroup, que NO
		# existen: Agrupar y Desagrupar del menú contextual no hacían nada.
		"group":
			var ls = layers_system(host)
			if ls and ls.has_method("_agrupar_seleccion"):
				ls._agrupar_seleccion()
		"ungroup", "ungroup_all":
			var ls = layers_system(host)
			if ls and ls.has_method("_desagrupar_seleccion"):
				ls._desagrupar_seleccion()
		"rename":
			rename_active_item(host)
		"make_slice":
			var pms := host.get_node_or_null("/root/PluginManager")
			var made: Array = []
			for n in selection(host):
				if pms and pms.api and n is VectorRectangle:
					var r := Rect2(n.position - n.size * 0.5, n.size)
					var sl = pms.api.add_slice(r, String(n.name))
					pms.api.delete([n])
					if sl:
						made.append(sl)
			if pms and pms.api and not made.is_empty():
				pms.api.select(made)
		"export_slices":
			var fd := FileDialog.new()
			fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
			fd.access = FileDialog.ACCESS_FILESYSTEM
			fd.title = "Exportar sectores (PNG 1× y 2×, SVG)"
			host.get_tree().root.add_child(fd)
			fd.dir_selected.connect(func(d: String) -> void:
				var pmx2 := host.get_node_or_null("/root/PluginManager")
				if pmx2 and pmx2.api:
					var paths: Array = await load("res://script_gdscript/system/export_slices.gd").export_full(pmx2.api.artboard(), d, ["png", "svg"], [1.0, 2.0])
					var un := host.get_node_or_null("/root/UserNotices")
					if un and un.has_method("show_notice"):
						un.show_notice("info", TranslationServer.translate("%d archivos exportados en %s") % [paths.size(), d.get_file()])
				fd.queue_free())
			fd.canceled.connect(fd.queue_free)
			fd.popup_centered(Vector2i(800, 520))
		"export_3d":
			var sel_e := selection(host)
			var model: Node = sel_e[0] if sel_e.size() == 1 and sel_e[0].has_method("export_mesh") else null
			if model:
				var fd3 := FileDialog.new()
				fd3.file_mode = FileDialog.FILE_MODE_SAVE_FILE
				fd3.access = FileDialog.ACCESS_FILESYSTEM
				fd3.title = TranslationServer.translate("Exportar modelo 3D")
				fd3.filters = PackedStringArray(["*.glb ; GLB (Blender, web, AR)", "*.obj ; OBJ (+ .mtl)"])
				fd3.current_file = String(model.name).validate_filename() + ".glb"
				host.get_tree().root.add_child(fd3)
				fd3.file_selected.connect(func(p: String) -> void:
					var pme := host.get_node_or_null("/root/PluginManager")
					var ok: bool = pme != null and pme.api != null and pme.api.export_3d(model, p)
					var un3 := host.get_node_or_null("/root/UserNotices")
					if un3 and un3.has_method("show_notice"):
						un3.show_notice("info" if ok else "error", (TranslationServer.translate("Exportado «%s».") if ok else TranslationServer.translate("No se pudo exportar «%s».")) % p.get_file())
					fd3.queue_free())
				fd3.canceled.connect(fd3.queue_free)
				fd3.popup_centered(Vector2i(800, 520))
		"to_3d":
			# Vector → 3D: con varias, primero se agrupan (un modelo con todas)
			var pm3 := host.get_node_or_null("/root/PluginManager")
			var sel3 := selection(host).filter(func(n) -> bool: return is_instance_valid(n))
			if pm3 and pm3.api and not sel3.is_empty():
				var src: Node = sel3[0] if sel3.size() == 1 else pm3.api.group(sel3, "Grupo 3D")
				if src:
					pm3.api.to_3d(src)
		"recolor":
			var selr := selection(host)
			if not selr.is_empty():
				load("res://script_gdscript/ui/recolor_dialog.gd").open(host.get_tree(), selr)
		"outline_stroke":
			var pmo := host.get_node_or_null("/root/PluginManager")
			var outs: Array = []
			for n in selection(host):
				if pmo and pmo.api:
					var o = pmo.api.outline_stroke(n)
					if o:
						outs.append(o)
			if pmo and pmo.api and not outs.is_empty():
				pmo.api.select(outs)
		"expand_shape_fx":
			var pmx := host.get_node_or_null("/root/PluginManager")
			var exs: Array = []
			for n in selection(host):
				if pmx and pmx.api:
					var e = pmx.api.expand_shape_fx(n)
					if e:
						exs.append(e)
			if pmx and pmx.api and not exs.is_empty():
				pmx.api.select(exs)
		"text_to_curves":
			text_to_curves(host)
		"to_bezier":
			to_bezier(host)
		"text_on_path":
			text_on_path(host)
		"release_text_on_path":
			var pm2 := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if n is Node2D and _AttachedTextRef.linked_to(n) != null:
					n = _AttachedTextRef.linked_to(n)   # la guía: el texto que lleva
				if pm2 and pm2.api and n is Line2D and n.has_meta("brush_ref"):
					pm2.api.release_text_on_path(n)
		"edit_shape":
			# VAL-17: Smart no tiene inspector; la forma (anillo, ángulos, lados…)
			# se edita en el panel «Figuras», el mismo que abre su botón.
			var tree := host.get_tree()
			var open := false
			for pn in tree.root.find_children("polygon", "Control", true, false):
				if pn.has_method("set_kind") and (pn as Control).is_visible_in_tree():
					open = true   # ya abierto: el botón lo cerraría (alterna)
			for b in ([] if open else tree.root.find_children("button_toolbshapes", "BaseButton", true, false)):
				if (b as Control).is_visible_in_tree():
					(b as BaseButton).pressed.emit()
					break
		"insert_table", "table_add_row", "table_add_col", "table_delete_row", "table_delete_col":
			_table_action(host, id)
		"offset_path", "simplify_options", "smooth_options":
			# el panel «Bézier y nodos», con la pestaña que toca
			var geo := host.get_node_or_null("/root/GlobalEvents")
			if geo:
				geo.emit_safe("request_tool_panel", "bezier")
			host.get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "path_geometry_box", "show_tab",
				{"offset_path": "offset", "smooth_options": "smooth"}.get(id, "simplify"))
		"trim_paths", "smart_fill":
			var cvt := host.get_tree().get_first_node_in_group("_vectopen_canvas")
			if cvt:
				cvt.switch_tool("trim" if id == "trim_paths" else "smartfill")
		"trim_ends":
			var pmt := host.get_node_or_null("/root/PluginManager")
			if pmt and pmt.api:
				pmt.api.trim_ends(selection(host), load("res://script_gdscript/shapes/paths/path_settings.gd").value("trim_join"))
		"simplify_path":
			var pm7 := host.get_node_or_null("/root/PluginManager")
			if pm7 and pm7.api:
				var removed: int = pm7.api.simplify_path(selection(host), 1.0)
				var ge7 := host.get_node_or_null("/root/GlobalEvents")
				if ge7 and ge7.has_signal("user_notice"):
					ge7.user_notice.emit("info", TranslationServer.translate("Simplificado: %d nodos menos.") % removed)
		"make_mask":
			# La figura de ARRIBA de la selección recorta al resto (como Ctrl+7
			# en Illustrator).
			var pm5 := host.get_node_or_null("/root/PluginManager")
			var sel5 := selection(host).filter(func(n) -> bool: return is_instance_valid(n))
			if pm5 and pm5.api and sel5.size() >= 2:
				sel5.sort_custom(func(a, b) -> bool: return a.get_index() < b.get_index() if a.get_parent() == b.get_parent() else false)
				var top: Node2D = sel5.back()
				if pm5.api.make_mask(top, sel5.slice(0, sel5.size() - 1)):
					pm5.api.select([top])
		"release_mask":
			var pm6 := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pm6 and pm6.api and int(n.get("clip_children")) != 0:
					pm6.api.release_mask(n)
		"data_merge":
			var pmd := host.get_node_or_null("/root/PluginManager")
			var seld := selection(host)
			if pmd and pmd.api and seld.size() == 1:
				var tpl: Node2D = seld[0]
				var fd := FileDialog.new()
				fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
				fd.access = FileDialog.ACCESS_FILESYSTEM
				fd.filters = PackedStringArray(["*.csv, *.tsv, *.txt ; Datos (CSV)"])
				fd.title = "Combinar datos: elige el CSV (primera fila = nombres de campo)"
				host.get_tree().root.add_child(fd)
				fd.file_selected.connect(func(path: String) -> void:
					var pages: Array = pmd.api.data_merge(tpl, path)
					var un := host.get_node_or_null("/root/UserNotices")
					if un:
						un.show_notice("success" if not pages.is_empty() else "error",
							(TranslationServer.translate("Combinación hecha: %d página(s) «Catálogo».") % pages.size()) if not pages.is_empty() else "No se pudo combinar (¿el CSV tiene filas de datos?)")
					fd.queue_free())
				fd.canceled.connect(fd.queue_free)
				fd.popup_centered(Vector2i(820, 520))
		"insert_toc":
			var pmt := host.get_node_or_null("/root/PluginManager")
			if pmt and pmt.api:
				var toc = pmt.api.make_toc()
				if toc: pmt.api.select([toc])
		"make_layout":
			var pmy := host.get_node_or_null("/root/PluginManager")
			var sely := selection(host)
			if pmy and pmy.api and not sely.is_empty():
				var gy = pmy.api.make_layout(sely, {"mode": "row"})
				if gy: pmy.api.select([gy])
		"release_layout":
			var pmr := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pmr and pmr.api and _LayoutRef.is_layout(n):
					pmr.api.release_layout(n)
		"make_blend":
			var pmb := host.get_node_or_null("/root/PluginManager")
			var parts := blend_parts(host)
			if pmb and pmb.api and not parts.is_empty():
				var gb = pmb.api.make_blend_chain(parts[0], {"steps": 5}, parts[1])
				if gb: pmb.api.select([gb])
		"make_repeat":
			var pmq := host.get_node_or_null("/root/PluginManager")
			var rq := repeat_parts(host)
			if pmq and pmq.api and not rq.is_empty():
				var gq = pmq.api.make_repeat(rq[0], {}, rq[1])
				if gq:
					pmq.api.select([gq])
					var geq := host.get_node_or_null("/root/GlobalEvents")
					if geq and geq.has_method("emit_safe"):
						geq.emit_safe("request_tool_panel", "repeat")
		"expand_repeat":
			var pmx := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pmx and pmx.api and _RepeatRef.repeat_of(n) != null:
					pmx.api.expand_repeat(n)
		"art_panel":
			load("res://script_gdscript/ui/panels/patterns/pattern_panel.gd").reveal("art")
		"art_random":
			var ga := art_selected(host)
			if ga and _ArtRef.params(ga).has("seed"):
				_ArtRef.set_params(ga, {"seed": randi() % 100000})
		"expand_art":
			var ge2 := art_selected(host)
			if ge2:
				_ArtRef.expand(ge2)
		"art_to_image":
			var gi := art_selected(host)
			var sp := _ArtRef.to_image(gi) if gi else null
			var sm_i := host.get_node_or_null("/root/SelectionManager")
			if sp and sm_i:
				sm_i.set_selection([sp])
		"release_repeat":
			var pml := host.get_node_or_null("/root/PluginManager")
			var loose: Array = []
			for n in selection(host):
				if pml and pml.api and is_instance_valid(n) and _RepeatRef.repeat_of(n) != null:
					loose.append_array(pml.api.release_repeat(n))
			if not loose.is_empty():
				pml.api.select(loose)
		"make_blend_3d":
			var sel3d := selection(host)
			if sel3d.size() == 1 and sel3d[0] is Node2D:
				var to3d := _BlendRef.target_3d(sel3d[0] as Node2D)
				if to3d != sel3d[0]:
					_notify_info(host, "El 3D se aplica a la máscara: este elemento la llena por completo.")
				var g3d := _BlendRef.make_transform(to3d)
				if g3d:
					var pm3 := host.get_node_or_null("/root/PluginManager")
					if pm3 and pm3.api:
						pm3.api.select([g3d])
					var ge3 := host.get_node_or_null("/root/GlobalEvents")
					if ge3 and ge3.has_method("emit_safe"):
						ge3.emit_safe("request_tool_panel", "blend")
		"text_in_shape":
			var sel_tis := selection(host)
			var pr := text_in_shape_pair(host)
			var target_shape: Node2D = pr[1] if not pr.is_empty() else null
			var src: Node2D = pr[0] if not pr.is_empty() else null
			if target_shape == null and sel_tis.size() == 1 and sel_tis[0] is Node2D and not String(sel_tis[0].get_meta("shape_type", "")).begins_with("text"):
				target_shape = sel_tis[0]
			if target_shape == null:
				_notify_info(host, "Selecciona un texto y una forma cerrada.")
				return
			var o_tis := {"font_size": 16, "padding": 10.0, "align": "center"}
			var txt_str := "Texto fluido dentro de la forma"
			var both: Array = [target_shape]
			if src != null:   # con la letra, el tamaño y el color del texto
				both.append(src)
				txt_str = String(src.get_meta("text", txt_str))
				o_tis["font_size"] = int(src.get_meta("font_size", 16))
				o_tis["font_family"] = String(src.get_meta("font_family", "Inter"))
				o_tis["font_weight"] = int(src.get_meta("font_weight", 400))
				o_tis["font_italic"] = bool(src.get_meta("font_italic", false))
				if src.has_meta("text_color") and src.get_meta("text_color") is Color:
					o_tis["color"] = "#" + (src.get_meta("text_color") as Color).to_html()
			var b_tis := _HandleUndo.snapshot(both, [_TextInShapeRef.META], false, ["visible"])
			_TextInShapeRef.attach(target_shape, txt_str, o_tis)
			if src != null:
				src.visible = false
			_HandleUndo.commit("Texto dentro de la forma", b_tis,
				_HandleUndo.snapshot(both, [_TextInShapeRef.META], false, ["visible"]), _resync_attached.bind([target_shape]))
			var sm_a := host.get_node_or_null("/root/SelectionManager")
			if sm_a and sm_a.has_method("select"):
				sm_a.select(target_shape)
			if ic and ic.has_method("refresh"):
				ic.refresh()
			_notify_info(host, "Texto dentro de la forma. Doble clic para editarlo.")
		"edit_attached_text":
			var se := selection(host)
			if se.size() == 1:
				_edit_placed(host, _AttachedTextRef.editable_of(se[0]))
		"release_text_in_shape", "release_universal_text_on_path":
			var rel: Array = []
			for n in selection(host):
				if n is Line2D and n.has_meta("brush_ref"):   # texto enlazado
					var pm3 := host.get_node_or_null("/root/PluginManager")
					if pm3 and pm3.api:
						pm3.api.release_text_on_path(n)
				elif n is Node2D and (_TextInShapeRef.is_area_text(n) or _TextOnPathRef.is_path_text(n)):
					rel.append(n)
			if not rel.is_empty():
				var mk: String = _TextInShapeRef.META if id == "release_text_in_shape" else _TextOnPathRef.META
				var b_rel := _HandleUndo.snapshot(rel, [mk])
				for n in rel:
					n.remove_meta(mk)
				_resync_attached(rel)
				_HandleUndo.commit("Quitar texto", b_rel, _HandleUndo.snapshot(rel, [mk]), _resync_attached.bind(rel))
				if ic and ic.has_method("refresh"):
					ic.refresh()
		"universal_text_on_path":
			# Un texto y un trazado: SIEMPRE el texto enlazado (conserva letra,
			# color y tamaño, se edita y se deshace en un paso).
			if not text_on_path_pair(host).is_empty():
				text_on_path(host)
				_notify_info(host, "Texto en trazado. Doble clic para editarlo.")
				return
			var sel_top := selection(host)
			var solo: Node = sel_top[0] if sel_top.size() == 1 else null
			if not (solo is Node2D) or String(solo.get_meta("shape_type", "")).begins_with("text"):
				_notify_info(host, "Selecciona un texto y un trazado (Bézier, pincel o forma).")
				return
			# Un trazado solo: se le pone un texto normal enlazado (los mismos
			# tiradores y edición que con los dos seleccionados) y se escribe ya.
			var have: Node2D = _AttachedTextRef.editable_of(solo)
			_edit_placed(host, have if have != null else text_on_single(solo, "Texto en trazado", 22))
		"envelope_flag", "envelope_arch", "envelope_perspective":
			var preset := "flag" if id == "envelope_flag" else ("arch_upper" if id == "envelope_arch" else "perspective")
			var _tfx_e = load("res://script_gdscript/text/text_shape_fx.gd")
			for n in selection(host):
				if n is Node2D:
					_EnvelopeRef.attach(n as Node2D, preset, 0.4)
					if _tfx_e != null and _tfx_e.has_shape(n):
						_tfx_e.sync(n as Node2D)
					(n as Node2D).queue_redraw()
			if ic and ic.has_method("refresh"):
				ic.refresh()
			_notify_info(host, TranslationServer.translate("Envolvente (%s) activa: arrastra los nodos en el lienzo.") % preset)
		"envelope_clear":
			var _tfx_ec = load("res://script_gdscript/text/text_shape_fx.gd")
			for n in selection(host):
				if is_instance_valid(n) and n.has_meta(_EnvelopeRef.META):
					n.remove_meta(_EnvelopeRef.META)
					if n is Node2D:
						if _tfx_ec != null and n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
							_tfx_ec.sync(n as Node2D)
						(n as Node2D).queue_redraw()
			if ic and ic.has_method("refresh"):
				ic.refresh()
		"mat_gold", "mat_chrome", "mat_glass", "mat_wood", "mat_plastic", "mat_neon_animated":
			var preset_m := id.trim_prefix("mat_")
			var doc_m := _doc_root_for(host)
			var cnt_m := 0
			for n in selection(host):
				if n is CanvasItem:
					if _VectorMatRef.assign(n as CanvasItem, preset_m, doc_m):
						cnt_m += 1
			if cnt_m > 0:
				if ic and ic.has_method("refresh"):
					ic.refresh()
				_notify_info(host, TranslationServer.translate("Material vectorial '%s' aplicado a %d objeto(s).") % [preset_m, cnt_m])
		"mat_clear":
			for n in selection(host):
				if n is CanvasItem:
					_VectorMatRef.clear(n as CanvasItem)
			if ic and ic.has_method("refresh"):
				ic.refresh()
		"topology_mesh":
			var _tfx_t = load("res://script_gdscript/text/text_shape_fx.gd")
			var _env_h = load("res://script_gdscript/tools/move/envelope_handles.gd")
			for n in selection(host):
				if n is Node2D:
					var lb: Rect2 = _env_h._local_bounds(n as Node2D)
					var rad := maxf(lb.size.x, lb.size.y) * 0.6
					var def := _TopoRef.new_deformer(lb, {"density": 4})
					_TopoRef.add_pin(def, lb.position, rad)
					_TopoRef.add_pin(def, Vector2(lb.end.x, lb.position.y), rad)
					_TopoRef.add_pin(def, Vector2(lb.position.x, lb.end.y), rad)
					_TopoRef.add_pin(def, lb.end, rad)
					_TopoRef.add_pin(def, lb.get_center(), maxf(lb.size.x, lb.size.y) * 0.5)
					n.set_meta(_TopoRef.META, def)
					if _tfx_t != null and _tfx_t.has_shape(n):
						_tfx_t.sync(n as Node2D)
					(n as Node2D).queue_redraw()
			if ic and ic.has_method("refresh"):
				ic.refresh()
			_notify_info(host, "Deformación por topología activa: arrastra los pins en el lienzo.")
		"topology_toggle_mode":
			for n in selection(host):
				if _TopoRef.is_deformed(n):
					var d: Dictionary = n.get_meta(_TopoRef.META)
					var nxt := "nodes" if String(d.get("mode", "mesh")) == "mesh" else "mesh"
					_TopoRef.set_mode(d, nxt)
					n.set_meta(_TopoRef.META, d)
					if n is Node2D: (n as Node2D).queue_redraw()
					_notify_info(host, TranslationServer.translate("Topología cambiada a modo: %s") % nxt)
		"topology_toggle_symmetry":
			for n in selection(host):
				if _TopoRef.is_deformed(n):
					var d2: Dictionary = n.get_meta(_TopoRef.META)
					d2["symmetry"] = "vertical" if String(d2.get("symmetry", "none")) == "none" else "none"
					n.set_meta(_TopoRef.META, d2)
					if n is Node2D: (n as Node2D).queue_redraw()
		"topology_clear":
			var _tfx_tc = load("res://script_gdscript/text/text_shape_fx.gd")
			for n in selection(host):
				if _TopoRef.is_deformed(n):
					n.remove_meta(_TopoRef.META)
					if n is Node2D:
						if _tfx_tc != null and n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
							_tfx_tc.sync(n as Node2D)
						(n as Node2D).queue_redraw()
			if ic and ic.has_method("refresh"):
				ic.refresh()
		"cad_auto_constrain", "cad_distance", "cad_equal_size", "cad_symmetry":
			var sel_c := selection(host).filter(func(n) -> bool: return n is Node2D)
			if sel_c.size() >= 2:
				var layer_c: Node = (sel_c[0] as Node).get_parent()
				var sys := _CadSolverRef.get_system(layer_c)
				var nmap := {}
				for c_nd in layer_c.get_children():
					if c_nd is Node2D:
						nmap[String(c_nd.name)] = c_nd
				var a_n := sel_c[0] as Node2D
				var b_n := sel_c[1] as Node2D
				if id == "cad_auto_constrain":
					var sugs := _CadSolverRef.detect_suggestions(sel_c, 8.0)
					for sg in sugs:
						_CadSolverRef.add_constraint(sys, sg)
					_CadSolverRef.solve(sys, nmap, String(a_n.name))
					_notify_info(host, TranslationServer.translate("CAD: %d restricción(es) detectada(s) y aplicada(s).") % sugs.size())
				elif id == "cad_distance":
					var d0 := _CadSolverRef.node_center(a_n).distance_to(_CadSolverRef.node_center(b_n))
					_CadSolverRef.add_constraint(sys, {"type": "distance", "a": String(a_n.name), "b": String(b_n.name), "value": snappedf(d0, 1.0)})
					_CadSolverRef.solve(sys, nmap, String(a_n.name))
					_notify_info(host, TranslationServer.translate("CAD: cota de distancia (%.0f px) creada en el lienzo.") % d0)
				elif id == "cad_equal_size":
					_CadSolverRef.add_constraint(sys, {"type": "equal_size", "a": String(a_n.name), "b": String(b_n.name), "ratio": 1.0})
					_CadSolverRef.solve(sys, nmap, String(a_n.name))
					_notify_info(host, "CAD: restricción de igualdad de tamaño aplicada.")
				elif id == "cad_symmetry":
					var ax := (_CadSolverRef.node_center(a_n).x + _CadSolverRef.node_center(b_n).x) * 0.5
					_CadSolverRef.add_constraint(sys, {"type": "symmetry", "a": String(a_n.name), "b": String(b_n.name), "axis": "vertical", "axis_pos": ax})
					_CadSolverRef.solve(sys, nmap, String(a_n.name))
					_notify_info(host, "CAD: simetría espejo aplicada.")
		"resp_mobile", "resp_tablet", "resp_a4", "resp_widescreen", "resp_billboard":
			var preset_r := id.trim_prefix("resp_")
			var cont := _doc_root_for(host)
			if cont != null:
				var r_out := _ResponsiveRef.apply_preset(cont, preset_r)
				_notify_info(host, TranslationServer.translate("Diseño responsivo adaptado a %s (%d objetos, %d ocultos).") % [preset_r, int(r_out.get("adapted", 0)), int(r_out.get("hidden", 0))])
		"expand_blend":
			var pme := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pme and pme.api and _BlendRef.blend_of(n) != null:
					pme.api.expand_blend(n)
		"release_blend":
			var pmr := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pmr and pmr.api and is_instance_valid(n) and _BlendRef.blend_of(n) != null:
					var kr: Array = _BlendRef.keys(_BlendRef.blend_of(n))
					pmr.api.release_blend(n)
					pmr.api.select(kr)
		"make_symbol":
			var pm3 := host.get_node_or_null("/root/PluginManager")
			var sel3 := selection(host)
			if pm3 and pm3.api and not sel3.is_empty():
				var g = pm3.api.make_symbol(sel3)
				if g: pm3.api.select([g])
		"detach_symbol":
			var pm4 := host.get_node_or_null("/root/PluginManager")
			for n in selection(host):
				if pm4 and pm4.api:
					pm4.api.detach_symbol(n)
		"toggle_visibility":
			if ic:
				var p: Dictionary = ic.current_props()
				var cur_v: bool = bool(p["visible"]["value"]) if p.has("visible") else true
				ic.apply("visible", not cur_v)
		"toggle_lock":
			# Selected shapes are unlocked by definition (locked ones can't be
			# selected), so this locks; unlocking happens from the layers panel.
			set_locked(host, selection(host), true)
		"invert_fill_stroke":
			if ic:
				var p: Dictionary = ic.current_props()
				var f_col: Color = p["fill_color"]["value"] if p.has("fill_color") and not p["fill_color"].get("mixed", false) else Color.WHITE
				var s_col: Color = p["stroke_color"]["value"] if p.has("stroke_color") and not p["stroke_color"].get("mixed", false) else Color.BLACK
				if ic.has_method("apply_multi"):
					ic.apply_multi({"fill_color": s_col, "stroke_color": f_col}, "Invertir relleno / trazo")
				else:
					ic.apply("fill_color", s_col)
					ic.apply("stroke_color", f_col)
		"align_text_left":
			if ic: ic.apply("text_align", "left")
		"align_text_center":
			if ic: ic.apply("text_align", "center")
		"align_text_right":
			if ic: ic.apply("text_align", "right")
		"align_left":
			if ic: ic.align("left")
		"align_center_h":
			if ic: ic.align("center_h")
		"align_right":
			if ic: ic.align("right")
		"align_top":
			if ic: ic.align("top")
		"align_middle":
			if ic: ic.align("middle")
		"align_bottom":
			if ic: ic.align("bottom")
		"dist_h", "distribute_horizontal":
			if ic: ic.distribute("horizontal")
		"dist_v", "distribute_vertical":
			if ic: ic.distribute("vertical")
		"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude", "shape_builder", "boolean_flatten", "boolean_release":
			var bc = host.get_node_or_null("/root/BooleanCore")
			if bc and bc.has_method("apply_operation"):
				var op: String = id.replace("boolean_", "")
				bc.apply_operation(op)
		"toggle_rulers", "toggle_guides", "clear_guides", "ruler_settings":
			var rg := ruler(host)
			if rg:
				rg.call({"toggle_rulers": "alternar_reglas", "toggle_guides": "alternar_guias",
					"clear_guides": "quitar_guias", "ruler_settings": "abrir_ajustes"}[id])
		"undo":
			var hm := host.get_node_or_null("/root/HistoryManager")
			if hm: hm.undo()
		"redo":
			var hm := host.get_node_or_null("/root/HistoryManager")
			if hm: hm.redo()
		"toggle_theme":
			var tm := host.get_node_or_null("/root/ThemeManager")
			if tm and tm.has_method("toggle"):
				tm.toggle()

static func selection(host: Node) -> Array:
	# SelectionManager is the single source of truth for the live selection
	var sm := host.get_node_or_null("/root/SelectionManager") if host and host.is_inside_tree() else null
	if sm and sm.has_method("get_selected"):
		var sel: Array = sm.get_selected().filter(func(n): return is_instance_valid(n))
		if not sel.is_empty():
			return sel
	var mt = move_tool(host)
	if mt and "selected_shapes" in mt:
		var out: Array = []
		for n in mt.selected_shapes:
			if is_instance_valid(n):
				out.append(n)
		return out
	return []

## La regla del lienzo (utils/regla.gd) o null.
static func ruler(host: Node) -> Node:
	return host.get_tree().get_first_node_in_group(&"regla_lienzo") if host.is_inside_tree() else null

static func has_guides(host: Node) -> bool:
	var r := ruler(host)
	return r != null and r.hay_guias()

static func is_enabled(id: String, host: Node) -> bool:
	var count := selection(host).size()
	if NEEDS_MULTI.has(id):
		return count >= 2
	if NEEDS_SELECTION.has(id):
		return count >= 1
	return true

## "none" | "multi" | "text" | "image" | "group" | "shape"
static func selected_kind(host: Node) -> String:
	var sel := selection(host)
	if sel.is_empty():
		return "none"
	if sel.size() > 1:
		return "multi"
	var shape: Node = sel[0]
	if shape.has_meta("shape_type"):
		var st := String(shape.get_meta("shape_type"))
		if st.begins_with("text"):
			return "text"
		if st == "image":
			return "image"
		if st == "group":
			return "group"
	if shape.has_meta("is_group") or String(shape.name).begins_with("Group") or shape is CanvasGroup:
		return "group"
	if shape is Sprite2D or shape.has_meta("image_path"):
		return "image"
	if shape is Line2D:
		return "path_text" if shape.has_meta("brush_ref") else "brush"   # texto en trazado: es un TEXTO
	return "shape"

## Z-order change for every selected shape, as one undoable step.
static func arrange(host: Node, id: String) -> void:
	var sel := selection(host)
	if sel.is_empty():
		return
	var before: Array = []
	var after: Array = []
	# Moving up processes top-most first so siblings don't leapfrog each other.
	var ordered := sel.duplicate()
	ordered.sort_custom(func(a, b): return a.get_index() > b.get_index())
	if id == "send_backward" or id == "send_to_back":
		ordered.reverse()
	for n in ordered:
		var p: Node = n.get_parent()
		if p == null:
			continue
		var last: int = p.get_child_count() - 1
		var target: int = n.get_index()
		match id:
			"bring_to_front": target = last
			"bring_forward": target = mini(n.get_index() + 1, last)
			"send_backward": target = maxi(n.get_index() - 1, 0)
			"send_to_back": target = 0
		if target == n.get_index():
			continue
		before.append([n, p, n.get_index()])
		after.append([n, p, target])
	if after.is_empty():
		return
	var names := {
		"bring_to_front": "Traer al frente", "bring_forward": "Avanzar",
		"send_backward": "Retroceder", "send_to_back": "Enviar al fondo",
	}
	var apply_order := func(entries: Array) -> void:
		for e in entries:
			if is_instance_valid(e[0]) and is_instance_valid(e[1]) and e[0].get_parent() == e[1]:
				e[1].move_child(e[0], clampi(e[2], 0, e[1].get_child_count() - 1))
		_after_change(host)
	var undo_entries := before.duplicate()
	undo_entries.reverse()
	_commit(host, String(names.get(id, "Organizar")),
		func(): apply_order.call(after),
		func(): apply_order.call(undo_entries))

## Mirrors every selected shape around its own origin, as one undoable step.
static func flip(host: Node, horizontal: bool) -> void:
	var nodes: Array = []
	for n in selection(host):
		if n is Node2D:
			nodes.append(n)
	if nodes.is_empty():
		return
	# Voltear alrededor del CENTRO VISUAL (2026-12-14): antes se invertía la
	# escala alrededor del origen del nodo; en un trazo de pincel (origen en
	# la esquina de la página, puntos lejos) el trazo saltaba a otro sitio.
	var toggle := func() -> void:
		for n in nodes:
			if is_instance_valid(n):
				var c0 := _visual_center(n)
				if horizontal:
					n.scale.x = -n.scale.x
				else:
					n.scale.y = -n.scale.y
				n.global_position += c0 - _visual_center(n)
		_after_change(host)
	_commit(host, "Voltear horizontal" if horizontal else "Voltear vertical", toggle, toggle)

## Centro (global) del contorno real del objeto; si no tiene, su posición.
static func _visual_center(n: Node2D) -> Vector2:
	var to_g: Transform2D = n.get_global_transform() * n.transform.affine_inverse()
	var r := Rect2()
	var first := true
	for ring in _BlendRef.rings(n):
		for pt in (ring as PackedVector2Array):
			var g: Vector2 = to_g * pt
			if first:
				r = Rect2(g, Vector2.ZERO)
				first = false
			else:
				r = r.expand(g)
	if first and n is Line2D and (n as Line2D).get_point_count() > 0:
		var l := n as Line2D
		r = Rect2(l.to_global(l.points[0]), Vector2.ZERO)
		for p in l.points:
			r = r.expand(l.to_global(p))
		first = false
	return n.global_position if first else r.get_center()

## Locks/unlocks shapes (meta "locked", honoured by SelectionManager and the
## layers panel) as one undoable step. Locked shapes leave the selection.
static func set_locked(host: Node, nodes: Array, locked: bool) -> void:
	var targets: Array = []
	for n in nodes:
		if is_instance_valid(n) and bool(n.get_meta("locked", false)) != locked:
			targets.append(n)
	if targets.is_empty():
		return
	var apply_lock := func(value: bool) -> void:
		var ls = layers_system(host)
		for n in targets:
			if not is_instance_valid(n):
				continue
			var item = null
			if ls and "_node_to_item_map" in ls:
				item = ls._node_to_item_map.get(n, null)
			if ls and ls.has_method("_set_lock"):
				ls._set_lock(item, n, value)
			else:
				n.set_meta("locked", value)
		if value:
			var sm := host.get_node_or_null("/root/SelectionManager")
			if sm and sm.has_method("clear"):
				sm.clear()
		_after_change(host)
	_commit(host, "Bloquear" if locked else "Desbloquear",
		func(): apply_lock.call(locked),
		func(): apply_lock.call(not locked))

## Rotates every selected shape by `degrees` relative to its own current angle
## (a multi-selection keeps its different rotations), as one undo step.
static func rotate_by(host: Node, degrees: float) -> void:
	var ic := host.get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var recs: Array = []
	for s in selection(host):
		var cur = ic._read(s, "rotation")
		if cur == null:
			continue
		recs.append([s, float(cur), fposmod(float(cur) + degrees, 360.0)])
	if recs.is_empty():
		return
	var apply_rot := func(idx: int) -> void:
		for r in recs:
			if is_instance_valid(r[0]):
				ic._write(r[0], "rotation", r[idx])
		ic._post_write()
		_after_change(host)
	_commit(host, "Rotar %d°" % int(degrees), func(): apply_rot.call(2), func(): apply_rot.call(1))

static func _commit(host: Node, action_name: String, do_fn: Callable, undo_fn: Callable) -> void:
	# The project's UndoRedoManager does NOT run the action on commit (callers
	# apply the change themselves, then register it), so apply it here.
	do_fn.call()
	var hm := host.get_node_or_null("/root/HistoryManager")
	if hm and hm.has_method("register_action"):
		hm.register_action(action_name)
		hm.add_do(do_fn)
		hm.add_undo(undo_fn)
		hm.commit()

static func _after_change(host: Node) -> void:
	var mt = move_tool(host)
	if mt and "canvas" in mt and mt.canvas:
		mt.canvas.queue_redraw()
	# Sin emisión manual: SelectionManager no tiene señal `selection_changed`
	# (la suya es `changed`; el puente a GlobalEvents lo hace él mismo en
	# cada cambio), así que ese bloque nunca llegaba a emitir.
	var dr := host.get_node_or_null("/root/DataRepository")
	if dr and "is_project_modified" in dr:
		dr.is_project_modified = true

static func rename_active_item(host: Node) -> void:
	var ic := host.get_node_or_null("/root/InspectorCore")
	if ic == null:
		return
	var props: Dictionary = ic.current_props()
	if not props.has("name"):
		return
	var le := LineEdit.new()
	le.text = String(props["name"]["value"])
	le.custom_minimum_size = Vector2(180, 24)
	le.size = le.custom_minimum_size
	le.top_level = true
	host.add_child(le)
	if host is CanvasItem:
		le.global_position = (host as CanvasItem).get_global_mouse_position()
	le.select_all()
	le.grab_focus()
	le.text_submitted.connect(func(t: String):
		ic.apply("name", t)
		le.queue_free()
	)
	le.focus_exited.connect(func():
		if is_instance_valid(le):
			le.queue_free()
	)

static func move_tool(host: Node):
	if host == null or not host.is_inside_tree():
		return null
	var canvas := host.get_tree().get_first_node_in_group("_vectopen_canvas")
	if canvas and canvas.has_method("get_current_tool"):
		var t = canvas.get_current_tool()
		if t and t.has_method("get_class_name") and t.get_class_name() == "MoveTool":
			return t
	return null

static func layers_system(host: Node):
	if host == null or not host.is_inside_tree():
		return null
	var tree := host.get_tree()
	var ls := tree.get_first_node_in_group("layers_system")
	if ls == null and tree.current_scene:
		ls = tree.current_scene.find_child("LayersSystem", true, false)
	return ls

static func _edit_placed(host: Node, n: Node2D) -> void:
	if n == null:
		return
	var sm := host.get_node_or_null("/root/SelectionManager")
	if sm:
		sm.select(n)
	_AttachedTextRef.open_for(n)

## Pone sobre `path` un texto enlazado nuevo, en UN paso del historial. Si
## llevaba un texto del sistema antiguo (sus otros tiradores), lo convierte.
static func text_on_single(path: Node2D, text: String = "", font_size: int = 22) -> Line2D:
	var tree := Engine.get_main_loop() as SceneTree
	var pm := tree.root.get_node_or_null("PluginManager") if tree else null
	if pm == null or pm.api == null or path.get_parent() == null:
		return null
	var api = pm.api
	var col := Color.BLACK
	var prm := {}
	var old = null
	if _TextOnPathRef.is_path_text(path):
		old = path.get_meta(_TextOnPathRef.META)
		var p := _TextOnPathRef.params(path)
		text = String(p["text"])
		font_size = int(p["font_size"])
		col = Color.from_string(str(p["color"]), col) if not p["color"] is Color else p["color"]
		prm = {"align": {"left": 0.0, "center": 0.5, "right": 1.0}.get(String(p["align"]), 0.0),
			"offset": clampf(float(p["start_offset"]), 0.0, 1.0), "flip": bool(p["flip"]),
			"shift": float(p.get("baseline_shift", 0.0)) * (1.0 if bool(p["flip"]) else -1.0)}   # su «Altura»
	api.begin("Texto en trazado")
	if old != null:
		var off := func() -> void:
			if is_instance_valid(path): _TextOnPathRef.detach(path)
		var on := func() -> void:
			if is_instance_valid(path):
				path.set_meta(_TextOnPathRef.META, old)
				_TextOnPathRef.sync(path)
		off.call()
		api._record("Texto en trazado", off, on, false)
	var t: Node2D = api.add_text(path.position, text, font_size, col, path.get_parent())
	var l: Line2D = api.text_on_path(t, path, prm) if t else null
	api.end()
	return l

## Rehace (o quita) el dibujo del texto colocado tras deshacer o rehacer.
static func _resync_attached(nodes: Array) -> void:
	for n in nodes:
		if not is_instance_valid(n):
			continue
		for R in [_TextInShapeRef, _TextOnPathRef]:
			if n.has_meta(R.META): R.sync(n)
			else: R.detach(n)

## ¿Hay exactamente un texto y un trazado/figura seleccionados?
static func text_on_path_pair(host: Node) -> Array:
	var sel := selection(host)
	if sel.size() != 2:
		return []
	var text: Node = null
	var path: Node = null
	for n in sel:
		if not (n is Node2D):
			continue
		if String(n.get_meta("shape_type", "")).begins_with("text"):
			text = n
		elif (n is Line2D and not n.has_meta("brush_ref")) or n is Path2D or (n is VectorShape and not n.has_meta("layout")):
			path = n   # Bézier, pincel o figura
	return [text, path] if text and path else []

## ¿Un texto y una forma CERRADA? (para meter el texto dentro)
static func text_in_shape_pair(host: Node) -> Array:
	var p := text_on_path_pair(host)
	if p.is_empty() or p[1] is Line2D or ("closed" in p[1] and not bool(p[1].closed)):
		return []
	return p

## «Texto en trazado»: el texto seleccionado sigue al trazado seleccionado.
static func text_on_path(host: Node) -> void:
	var pair := text_on_path_pair(host)
	var pm := host.get_node_or_null("/root/PluginManager")
	if pair.is_empty() or pm == null or pm.api == null:
		return
	pm.api.text_on_path(pair[0], pair[1])

## «Convertir a curvas» de los textos seleccionados (cada uno, un grupo de letras).
## Figuras → trazado Bézier; textos → curvas (Bézier); trazos de pincel →
## contorno. Lo que haya seleccionado, en un solo gesto.
static func can_to_bezier(host: Node) -> bool:
	return selection(host).any(func(n) -> bool:
		return n is VectorShape or String(n.get_meta("shape_type", "")).begins_with("text_"))

static func to_bezier(host: Node) -> void:
	var pm := host.get_node_or_null("/root/PluginManager")
	var api = pm.api if pm else null
	if api == null:
		return
	var out: Array = []
	for n in selection(host):
		if n is VectorShape:
			var old_parent: Node = n.get_parent()
			var old_name := String(n.name)
			var p = api.shape_to_path(n)
			if p:
				# Migrar todas las restricciones y fórmulas CAD al nuevo trazado Bézier
				if is_instance_valid(old_parent):
					_CadSolverRef.migrate_node(old_parent, old_name, String(p.name))
				out.append(p)
		elif n is Node2D and String(n.get_meta("shape_type", "")).begins_with("text_"):
			var g = api.text_to_curves(n)
			if g:
				out.append(g)
	if not out.is_empty():
		api.select(out)
		# Una figura convertida: el editor de nodos se abre YA sobre ella
		# (antes había que buscarla y hacer doble clic).
		if out.size() == 1 and out[0] is Path2D:
			open_node_editor(host, out[0])

## Abre el editor de nodos Bézier sobre `path` (y su panel).
static func open_node_editor(host: Node, path: Path2D) -> void:
	var cv = host.get_tree().get_first_node_in_group("_vectopen_canvas")
	if cv == null or not cv.has_method("_new_tool"):
		return
	var nt = cv._new_tool(load("res://script_gdscript/tools/NodeSelectionTool.gd"))
	cv.change_tool(nt)
	nt.edit_path = path   # DESPUÉS de activarla (al activarse reinicia su trazado)
	nt.selected_nodes.clear()
	var ge := host.get_node_or_null("/root/GlobalEvents")
	if ge and ge.has_signal("request_bezier_panel"):
		ge.emit_safe("request_bezier_panel")

static func text_to_curves(host: Node) -> void:
	var pm := host.get_node_or_null("/root/PluginManager")
	var api = pm.api if pm else null
	if api == null:
		return
	var groups: Array = []
	for n in selection(host):
		if _BlendRef.blend_of(n) != null:
			_notify_info(host, "Quita o expande antes la fusión para convertir su texto en curvas.")
			continue
		if n is Node2D and String(n.get_meta("shape_type", "")).begins_with("text_"):
			var g = api.text_to_curves(n)
			if g:
				groups.append(g)
		elif n is Line2D:
			# Trazo de pincel → figura rellena editable (mismo atajo).
			var o = api.stroke_to_outline(n)
			if o:
				groups.append(o)
	var sm := host.get_node_or_null("/root/SelectionManager")
	if sm and not groups.is_empty() and sm.has_method("select"):
		sm.select(groups[0])


# ── tablas (encargo 23) ──────────────────────────────────────────────────────
const _Table = preload("res://script_gdscript/shapes/table.gd")

## Celda [fila, columna] de la selección (si se eligió un texto de celda).
static func _table_cell(n: Node) -> Array:
	return n.get_meta("table_cell") if n and n.has_meta("table_cell") else []

static func _table_action(host: Node, id: String) -> void:
	var pm := host.get_node_or_null("/root/PluginManager")
	if pm == null or pm.api == null:
		return
	var api = pm.api
	if id == "insert_table":
		var ab: Node2D = api.artboard()
		if ab == null:
			return
		var sz: Vector2 = ab.artboard_size if "artboard_size" in ab else Vector2(800, 600)
		var w := minf(600.0, sz.x * 0.8)
		var new_t = api.add_table(Rect2(Vector2((sz.x - w) / 2.0, sz.y * 0.3), Vector2(w, 0)), 4, 3,
			[["Columna 1", "Columna 2", "Columna 3"]])
		if new_t: api.select([new_t])
		return
	var sel := selection(host)
	if sel.is_empty():
		return
	var t: Node2D = _Table.table_of(sel[0])
	if t == null:
		return
	var rc := _table_cell(sel[0])
	var spec: Dictionary = t.get_meta(_Table.META)
	var r: int = int(rc[0]) if not rc.is_empty() else int(spec["rows"]) - 1
	var c: int = int(rc[1]) if not rc.is_empty() else int(spec["cols"]) - 1
	match id:
		"table_add_row": api.table_insert_row(t, r + 1)
		"table_add_col": api.table_insert_col(t, c + 1)
		"table_delete_row": api.table_delete_row(t, r)
		"table_delete_col": api.table_delete_col(t, c)
	api.select([t])

## ¿Algún objeto de la selección con borde que se pueda contornear?
static func can_outline_stroke(host: Node) -> bool:
	var PC = load("res://script_gdscript/shapes/path_cut.gd")
	return selection(host).any(func(n) -> bool: return PC.editable(n) and float(n.get("stroke_width")) > 0.0)

## ¿Algún objeto de la selección con efectos de forma?
## ¿Se puede convertir la selección en un modelo 3D (figuras, trazados,
## grupos; no modelos 3D, imágenes ni textos)?
## ¿Hay un modelo 3D seleccionado (para exportarlo a GLB / OBJ)?
static func can_export_3d(host: Node) -> bool:
	var sel := selection(host)
	return sel.size() == 1 and is_instance_valid(sel[0]) and sel[0].has_method("export_mesh")

static func can_to_3d(host: Node) -> bool:
	var sel := selection(host)
	if sel.is_empty():
		return false
	for n in sel:
		if not is_instance_valid(n) or n.has_method("is_extruded") or n is Sprite2D or n is Line2D:
			return false
		if n.has_meta("shape_type") and String(n.get_meta("shape_type")).begins_with("text"):
			return false
	return true

static func has_shape_fx(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return load("res://script_gdscript/api/vectopen_api.gd").node_has_shape_fx(n))

## ¿La página activa tiene sectores de exportación?
static func has_slices(host: Node) -> bool:
	var pm := host.get_node_or_null("/root/PluginManager")
	var ab: Node = pm.api.artboard() if pm and pm.api else null
	return ab != null and not load("res://script_gdscript/system/export_slices.gd").slices_of(ab).is_empty()

## ¿Hay un rectángulo seleccionado que se pueda convertir en sector?
static func can_make_slice(host: Node) -> bool:
	return selection(host).any(func(n) -> bool: return n is VectorRectangle and not n.has_meta("export_slice"))

static func _doc_root_for(host: Node) -> Node:
	var sel := selection(host)
	if not sel.is_empty() and is_instance_valid(sel[0]) and (sel[0] as Node).get_parent() != null:
		return (sel[0] as Node).get_parent()
	var pm := host.get_node_or_null("/root/PluginManager") if is_instance_valid(host) else null
	if pm and pm.api and pm.api.has_method("artboard"):
		return pm.api.artboard()
	return host.get_tree().current_scene if (is_instance_valid(host) and host.get_tree()) else null

static func _notify_info(host: Node, msg: String) -> void:
	var un := host.get_node_or_null("/root/UserNotices") if (is_instance_valid(host) and host.is_inside_tree()) else null
	if un and un.has_method("show_notice"):
		un.show_notice("info", msg)
