# =============================================================================
# VECTOPEN — INCRUSTAR UN COMPONENTE DE SMART EN EL PANEL DERECHO
# RUTA: res://script_gdscript/ui/components/smart_embed.gd
#
# Modern (inspector, estilo Figma) y Pro (estudio, estilo Affinity) usan los
# MISMOS componentes que Smart (tipografía completa, lista de efectos…) en
# vez de copias reducidas. Aquí se instancian sin su marco de ventana
# flotante (fondo, borde, sombra) para que se vean como una sección más.
# =============================================================================
extends RefCounted

## Instancia `scene_path` dentro de `parent` (envuelto, para aislar los
## efectos secundarios que algunos componentes hacen sobre su padre).
## `hide_paths`: nodos del componente que sobran en el lateral (su título:
## la sección del inspector ya tiene cabecera; antes salía «TIPOGRAFÍA» y
## debajo «TIPOGRAFÍA / TEXT»).
static func embed(scene_path: String, parent: Control, node_name: String, hide_paths: Array = []) -> Control:
	if not is_instance_valid(parent) or not ResourceLoader.exists(scene_path):
		return null
	var holder := VBoxContainer.new()
	holder.name = node_name
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(holder)
	var inst := (load(scene_path) as PackedScene).instantiate() as Control
	if inst == null:
		return holder
	inst.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inst.custom_minimum_size.x = 0
	holder.add_child(inst)
	inst.set_meta("_embed_flat", INNER_FLAT.get(scene_path, []))
	flatten(inst)
	# el componente vuelve a pintar su marco al cambiar de tema (en oscuro
	# se veía un bloque de otro color dentro del inspector): quitarlo después
	flatten.call_deferred(inst)
	# (el panel de Pro se construye antes de entrar en la escena: sin ruta
	# absoluta, que daba «error interno» al arrancar en Pro)
	var ml := Engine.get_main_loop() as SceneTree
	var tm: Node = ml.root.get_node_or_null("ThemeManager") if ml and ml.root else null
	if tm and tm.has_signal("theme_changed"):
		var wr: WeakRef = weakref(inst)
		tm.theme_changed.connect(func(_m) -> void:
			var c = wr.get_ref()
			if c:
				(func() -> void:
					var c2 = wr.get_ref()
					if c2:
						flatten(c2)).call_deferred())
	for hp in hide_paths:
		var h := inst.get_node_or_null(NodePath(String(hp))) as CanvasItem
		if h:
			h.visible = false
	return holder

## Títulos propios de cada componente (sobran dentro de una sección).
const TITLE_PATHS := {
	"res://scenes/ui/panel_tooltext.tscn": ["BoxContainer/Label"],
	"res://scenes/ui/panels/effects/effects.tscn": ["MarginContainer/VBoxContainer/Toolbar/Label"],
	"res://scenes/ui/panel_trazos.tscn": ["MarginContainer/BoxContainer/Header", "MarginContainer/BoxContainer/HSeparator1"],
}

## Cajas interiores que también sobran dentro del inspector (la tarjeta gris
## de Tipografía quedaba como una caja dentro de otra).
const INNER_FLAT := {
	"res://scenes/ui/panel_tooltext.tscn": ["BoxContainer/Panel"],
}

## Quita el marco de ventana del componente (lo repone su propio tema si lo
## vuelve a pintar: se llama otra vez al cambiar de tema).
static func flatten(c: Control) -> void:
	if c is PanelContainer:
		var e := StyleBoxEmpty.new()
		c.add_theme_stylebox_override("panel", e)
	for p in c.get_meta("_embed_flat", []):
		var inner := c.get_node_or_null(NodePath(String(p)))
		if inner is Panel or inner is PanelContainer:
			(inner as Control).add_theme_stylebox_override("panel", StyleBoxEmpty.new())
