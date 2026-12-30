@tool
extends VectorShape
class_name VectorModel3D

## VectorModel3D — Objeto 3D nativo para el lienzo 2D de Vectopen
## Renderiza modelos .glb / .gltf dentro de un SubViewport transparente bajo demanda (UPDATE_ONCE),
## permitiendo transformaciones 2D estándar y modo de edición 3D (rotación orbital y zoom de cámara).

@export var size: Vector2 = Vector2(160, 160):
	set(v):
		var nx = maxf(16.0, v.x)
		var ny = maxf(16.0, v.y)
		size = Vector2(nx, ny)
		if has_doc_extent():
			_doc_extent = DVec2.from_v2(size)
			_doc_extent_set = true
		_update_viewport_size()
		request_render_update()

var _is_loading: bool = false
var _cached_render_texture: ImageTexture = null
var is_interactive_rotating: bool = false
var is_interactive_zooming: bool = false
var _zoom_settle_token: int = 0
var _is_capturing: bool = false

@export var model_path: String = "":
	set(v):
		var changed := (model_path != v)
		model_path = v
		if is_inside_tree() and not model_path.is_empty() and changed and not _is_loading:
			load_model(model_path)

## Rotación del modelo en grados de Euler (X, Y, Z)
@export var model_rotation: Vector3 = Vector3.ZERO:
	set(v):
		model_rotation = v
		_apply_model_transform()
		request_render_update()

@export var camera_distance: float = 3.5:
	set(v):
		camera_distance = clampf(v, 0.2, 100.0)
		_apply_camera_transform()
		if is_instance_valid(_light):
			# el alcance de la sombra depende de la distancia de la cámara
			_light.directional_shadow_max_distance = (camera_distance + 5.0) * lerpf(1.0, 10.0, pow(shadow_softness / 100.0, 2.0))
		request_render_update()

@export var camera_fov: float = 45.0:
	set(v):
		camera_fov = clampf(v, 5.0, 120.0)
		if is_instance_valid(_camera):
			_camera.fov = camera_fov
		_apply_camera_transform()
		request_render_update()

@export var light_energy: float = 1.2:
	set(v):
		light_energy = maxf(0.0, v)
		_apply_lighting()
		request_render_update()

@export var light_rotation: Vector3 = Vector3(-35.0, 45.0, 0.0):
	set(v):
		light_rotation = v
		_apply_lighting()
		request_render_update()

# ── Vista (cámara orbital estilo Blender / Godot) ──────────────────────────
## Ángulos de la cámara alrededor del punto de interés, en grados.
@export var view_yaw: float = 0.0:
	set(v):
		view_yaw = wrapf(v, -180.0, 180.0)
		_apply_camera_transform()
		request_render_update()
@export var view_pitch: float = 0.0:
	set(v):
		# sin tope (como Blender): se puede pasar por encima del modelo
		view_pitch = wrapf(v, -180.0, 180.0)
		_apply_camera_transform()
		request_render_update()
## Punto al que mira la cámara (desplazar con Mayús + arrastrar).
@export var view_target: Vector3 = Vector3.ZERO:
	set(v):
		view_target = v
		_apply_camera_transform()
		request_render_update()
## Proyección ortográfica (5 del teclado numérico, como Blender).
@export var camera_ortho: bool = false:
	set(v):
		camera_ortho = v
		_apply_camera_transform()
		request_render_update()

# ── Iluminación ─────────────────────────────────────────────────────────────
const LIGHT_PRESETS := {
	# GRÁFICO (vector → 3D): la cara frontal conserva el color del diseño
	# (luz + ambiente ≈ 1, tono lineal) y los lados se oscurecen con el volumen.
	"Gráfico": {"key": [0.95, Color(1, 1, 1), Vector3(-52, 38, 0)], "fill": [0.22, Color(1, 1, 1), Vector3(-10, -60, 0)],
		"rim": [0.35, Color(1, 1, 1), Vector3(-10, 175, 0)], "ambient": 0.5, "sky_top": Color(0.55, 0.56, 0.58), "sky_horizon": Color(0.62, 0.62, 0.63), "ground": Color(0.3, 0.3, 0.3), "linear": true},
	"Estudio": {"key": [1.35, Color(1.0, 0.97, 0.92), Vector3(-40, 35, 0)], "fill": [0.45, Color(0.85, 0.9, 1.0), Vector3(-15, -60, 0)],
		"rim": [0.8, Color(1, 1, 1), Vector3(-10, 175, 0)], "ambient": 0.35, "sky_top": Color(0.62, 0.66, 0.72), "sky_horizon": Color(0.8, 0.8, 0.82), "ground": Color(0.25, 0.24, 0.23)},
	"Exterior": {"key": [2.0, Color(1.0, 0.95, 0.85), Vector3(-55, 30, 0)], "fill": [0.0, Color.WHITE, Vector3.ZERO],
		"rim": [0.0, Color.WHITE, Vector3.ZERO], "ambient": 0.75, "sky_top": Color(0.35, 0.55, 0.9), "sky_horizon": Color(0.75, 0.82, 0.92), "ground": Color(0.3, 0.27, 0.22)},
	"Suave": {"key": [0.9, Color(1, 1, 1), Vector3(-50, 20, 0)], "fill": [0.6, Color(1, 1, 1), Vector3(-20, -70, 0)],
		"rim": [0.3, Color(1, 1, 1), Vector3(-10, 170, 0)], "ambient": 0.8, "sky_top": Color(0.8, 0.8, 0.82), "sky_horizon": Color(0.85, 0.85, 0.86), "ground": Color(0.5, 0.5, 0.5)},
	"Dramático": {"key": [2.2, Color(1.0, 0.9, 0.78), Vector3(-20, 80, 0)], "fill": [0.05, Color(0.6, 0.7, 1.0), Vector3(-10, -80, 0)],
		"rim": [1.3, Color(0.55, 0.7, 1.0), Vector3(-5, -170, 0)], "ambient": 0.08, "sky_top": Color(0.1, 0.1, 0.14), "sky_horizon": Color(0.15, 0.15, 0.2), "ground": Color(0.05, 0.05, 0.05)},
	"Plano": {"key": [0.5, Color(1, 1, 1), Vector3(-30, 0, 0)], "fill": [0.0, Color.WHITE, Vector3.ZERO],
		"rim": [0.0, Color.WHITE, Vector3.ZERO], "ambient": 1.1, "sky_top": Color(1, 1, 1), "sky_horizon": Color(1, 1, 1), "ground": Color(0.9, 0.9, 0.9)},
}
## Esquema de luces (Estudio, Exterior, Suave, Dramático, Plano).
@export var light_preset: String = "Estudio":
	set(v):
		light_preset = v if LIGHT_PRESETS.has(v) else "Estudio"
		_apply_lighting()
		request_render_update()
@export var model_shadows: bool = true:
	set(v):
		model_shadows = v
		_apply_lighting()
		request_render_update()
@export var light_color: Color = Color(1, 1, 1):
	set(v):
		light_color = v
		_apply_lighting()
		request_render_update()
## Suavidad de la sombra (0 = dura, 100 = muy difusa).
@export var shadow_softness: float = 30.0:
	set(v):
		shadow_softness = clampf(v, 0.0, 100.0)
		_apply_lighting()
		request_render_update()
@export var ambient_energy: float = 1.0:
	set(v):
		ambient_energy = clampf(v, 0.0, 4.0)
		_apply_lighting()
		request_render_update()

var _fill_light: DirectionalLight3D = null
var _light_rig: Node3D = null
var _rim_light: DirectionalLight3D = null
var _env: Environment = null

var is_3d_editing: bool = false:
	set(v):
		is_3d_editing = v
		queue_redraw()

# Nodos del pipeline 3D interno
var _viewport: SubViewport = null
var _world_node: Node3D = null
var _camera: Camera3D = null
var _light: DirectionalLight3D = null
var _model_container: Node3D = null
var _fallback_mesh: MeshInstance3D = null
var _current_imported_scene: Node = null

# Dimensiones base del AABB normalizado
var _model_base_scale: float = 1.0

# ── VECTOR → 3D (0.2.6, extrude3d.gd) ──────────────────────────────────────
## Piezas 2D de las que sale la malla: [{rings: [PackedVector2Array], color,
## z, depth_scale}]. Vacío = modelo importado (.glb) o cubo de ejemplo.
var extrude_pieces: Array = []
## Profundidad de la extrusión (px del lienzo).
@export var extrude_depth: float = 40.0:
	set(v):
		extrude_depth = clampf(v, 0.5, 5000.0)
		_rebuild_extrude()
## Bisel redondeado del borde (px). 0 = arista viva.
@export var extrude_bevel: float = 4.0:
	set(v):
		extrude_bevel = clampf(v, 0.0, 2000.0)
		_rebuild_extrude()
## Material: matte · glossy · metal · plastic.
@export var extrude_material: String = "glossy":
	set(v):
		extrude_material = v if v in ["matte", "glossy", "metal", "plastic"] else "glossy"
		_rebuild_extrude()
## Tipo: "extrude" (extruir) o "revolve" (revolución alrededor de un eje).
@export var mode3d: String = "extrude":
	set(v):
		var nv := "revolve" if v == "revolve" else "extrude"
		var changed := nv != mode3d
		mode3d = nv
		if changed and not extrude_pieces.is_empty() and not editing_source:
			# la revolución dobla el ancho: encuadrar de nuevo
			_extrude_base_scale = 0.0
			fit_on_build = true
		_rebuild_extrude()
## Revolución: ángulo (°), desplazamiento del eje (px a la izquierda) y lados.
@export var revolve_angle: float = 360.0:
	set(v):
		revolve_angle = clampf(v, 1.0, 360.0)
		_rebuild_extrude()
@export var revolve_axis: float = 0.0:
	set(v):
		revolve_axis = clampf(v, 0.0, 5000.0)
		_rebuild_extrude()
@export var revolve_sides: int = 48:
	set(v):
		revolve_sides = clampi(v, 6, 256)
		_rebuild_extrude()
## Forma del bisel: "round" (redondo), "flat" (chaflán) o "none".
@export var bevel_shape: String = "round":
	set(v):
		bevel_shape = v if v in ["round", "flat", "none"] else "round"
		_rebuild_extrude()
## Sombra en el suelo (solo la sombra, fondo transparente).
@export var ground_shadow: bool = false:
	set(v):
		ground_shadow = v
		_apply_ground()
		request_render_update()
@export var ground_shadow_strength: float = 0.45:
	set(v):
		ground_shadow_strength = clampf(v, 0.0, 1.0)
		_apply_ground()
		request_render_update()
# ── FIGURAS 3D BÁSICAS (cubo, esfera, cilindro, cono, pirámide, toro…) ─────
const PRIMITIVES := ["cube", "sphere", "cylinder", "cone", "pyramid", "torus", "capsule", "prism"]
## Tamaño de construcción (px del lienzo): los patrones salen a su escala.
const PRIM_SIZE := 200.0
## Tipo de figura ("" = no es figura básica).
@export var prim_kind: String = "":
	set(v):
		prim_kind = v if v in PRIMITIVES else ""
		_rebuild_extrude()
@export var prim_color: Color = Color(0.27, 0.55, 0.95):
	set(v):
		prim_color = v
		_rebuild_extrude()

func is_primitive() -> bool:
	return prim_kind != ""

var _prim_fit_kind := ""

## Nombre del hijo con el dibujo 2D ORIGINAL (no destructivo): el 3D se
## rehace desde él. Vacío = piezas fijas (modelos antiguos).
var source_name: String = ""
var editing_source := false
var _edit_saved := {}
var _src_dirty := false
var _ground: MeshInstance3D = null
var extrude_build_ms := 0.0
## Al convertir: encuadrar la cámara para que la cara mida como el dibujo.
var fit_on_build := false
var _extrude_base_scale := 0.0

func is_extruded() -> bool:
	return not extrude_pieces.is_empty()

# ── MANIQUÍ 3D (mannequin3d.gd) ─────────────────────────────────────────────
## {pose: {articulación: [x,y,z]}, build, head} — vacío = no es maniquí.
var mannequin: Dictionary = {}
@export var mannequin_color: Color = Color(0.82, 0.8, 0.77):
	set(v):
		mannequin_color = v
		if is_mannequin():
			_rebuild_mannequin()

func is_mannequin() -> bool:
	return not mannequin.is_empty()

## Gizmo para posar en el lienzo (mannequin_gizmo.gd), solo en modo edición 3D.
signal pose_joint_selected(joint: String)
var _pose_gizmo = null

func pose_gizmo():
	if not is_mannequin():
		return null
	if _pose_gizmo == null:
		_pose_gizmo = load("res://script_gdscript/shapes/mannequin_gizmo.gd").new(self)
	return _pose_gizmo

## true si el clic (local) cae en un punto o anillo del gizmo y empieza a posar.
## (también el SOL del gizmo de luz, en cualquier modelo 3D)
func pose_begin(local: Vector2) -> bool:
	if is_3d_editing and light_hit(local):
		_light_begin()
		return true
	var g = pose_gizmo()
	return g != null and is_3d_editing and g.begin(local)

func pose_drag(local: Vector2) -> void:
	if _light_dragging:
		_light_drag(local)
		return
	if _pose_gizmo:
		_pose_gizmo.drag(local)

func pose_end() -> void:
	if _light_dragging:
		_light_end()
		return
	if _pose_gizmo:
		_pose_gizmo.end()

func pose_dragging() -> bool:
	return _light_dragging or (_pose_gizmo != null and _pose_gizmo.dragging())

## Resalta lo que hay bajo el ratón; true si cambió (redibujar).
func pose_hover(local: Vector2) -> bool:
	if not is_3d_editing:
		return false
	var lh := light_hit(local)
	if lh != _light_hover:
		_light_hover = lh
		queue_redraw()
		if lh:
			return true
	var g = pose_gizmo()
	if g == null:
		return false
	if g.set_hover(local if not lh else Vector2.INF):
		queue_redraw()
		return true
	return false

# ── GIZMO DE LUZ (órbita del sol, como en Blender / Dimension) ─────────────
# En modo edición 3D: un anillo alrededor del modelo y un SOL donde está la
# luz principal (lleno = delante, hueco = detrás). Arrastrar el sol la mueve
# por la esfera; Mayús lo pasa al otro lado. Un paso de deshacer.
var _light_dragging := false
var _light_hover := false
var _light_before := Vector3.ZERO
var _light_back := false

func _light_ring() -> float:
	return maxf(30.0, minf(size.x, size.y) * 0.5 - 16.0)

## Dirección DE DONDE viene la luz (hacia el sol), en el mundo 3D.
func _sun_dir() -> Vector3:
	var b := Basis.from_euler(Vector3(deg_to_rad(light_rotation.x), deg_to_rad(light_rotation.y), 0.0), EULER_ORDER_YXZ)
	var rig := _light_rig.transform.basis if is_instance_valid(_light_rig) else Basis.IDENTITY
	return (rig * (b * Vector3.BACK)).normalized()

## Posición del sol en el lienzo (local) y si está delante.
func _sun_local() -> Array:
	if not is_instance_valid(_camera):
		return [Vector2.ZERO, true]
	var v := _camera.global_transform.basis.inverse() * _sun_dir()
	return [Vector2(v.x, -v.y) * _light_ring(), v.z >= 0.0]

func light_hit(local: Vector2) -> bool:
	if not is_3d_editing or local == Vector2.INF:
		return false
	var px := 1.0 / maxf(absf(get_global_transform_with_canvas().get_scale().x), 0.0001)
	return (_sun_local()[0] as Vector2).distance_to(local) < 12.0 * px

func _light_begin() -> void:
	_light_dragging = true
	_light_before = light_rotation
	_light_back = not bool(_sun_local()[1])
	begin_interactive_orbit()

func _light_drag(local: Vector2) -> void:
	var d := local / _light_ring()
	if d.length() > 1.0:
		d = d.normalized()
	var back := _light_back != Input.is_key_pressed(KEY_SHIFT)
	var z := sqrt(maxf(0.0, 1.0 - d.length_squared())) * (-1.0 if back else 1.0)
	var sun: Vector3 = (_camera.global_transform.basis * Vector3(d.x, -d.y, z)).normalized()
	# la luz va en el espacio de la cámara (LightRig)
	if is_instance_valid(_light_rig):
		sun = (_light_rig.transform.basis.inverse() * sun).normalized()
	var f := -sun
	var pitch := rad_to_deg(asin(clampf(f.y, -1.0, 1.0)))
	var yaw := rad_to_deg(atan2(-f.x, -f.z))
	light_rotation = Vector3(clampf(pitch, -89.0, 89.0), wrapf(yaw, -180.0, 180.0), 0.0)
	_apply_lighting()
	request_render_update()
	queue_redraw()

func _light_end() -> void:
	_light_dragging = false
	end_interactive_orbit()
	var before := _light_before
	var after := light_rotation
	if before.is_equal_approx(after):
		return
	var hm := get_node_or_null("/root/HistoryManager")
	var m := self
	if hm:
		hm.register_action("3D · dirección de la luz")
		hm.add_do(func() -> void:
			if is_instance_valid(m):
				m.light_rotation = after
				m._apply_lighting()
				m.request_render_update())
		hm.add_undo(func() -> void:
			if is_instance_valid(m):
				m.light_rotation = before
				m._apply_lighting()
				m.request_render_update())
		hm.commit()
	queue_redraw()

func _draw_light_gizmo() -> void:
	var px := 1.0 / maxf(absf(get_global_transform_with_canvas().get_scale().x), 0.0001)
	var r := _light_ring()
	var sl: Array = _sun_local()
	var p: Vector2 = sl[0]
	var front: bool = sl[1]
	var col := Color(1.0, 0.78, 0.25) * light_color
	col.a = 1.0
	draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color(1, 0.85, 0.4, 0.35), 1.2 * px, true)
	# rayo de luz hacia el centro (punteado)
	var n := 14
	for i in n:
		if i % 2 == 0:
			draw_line(p.lerp(Vector2.ZERO, float(i) / n), p.lerp(Vector2.ZERO, float(i + 1) / n), Color(col, 0.55), 1.2 * px, true)
	var hot := _light_hover or _light_dragging
	var rr := (8.0 if hot else 7.0) * px
	for k in 8:
		var a := TAU * k / 8.0
		var dir := Vector2(cos(a), sin(a))
		draw_line(p + dir * (rr + 2.0 * px), p + dir * (rr + 5.0 * px), col, 1.4 * px, true)
	draw_circle(p, rr + 1.4 * px, Color(0.1, 0.1, 0.12, 0.7))
	if front:
		draw_circle(p, rr, col)
	else:
		draw_circle(p, rr, Color(0.1, 0.1, 0.12, 0.9))
		draw_arc(p, rr - 1.0 * px, 0, TAU, 24, col, 1.6 * px, true)

## Elige la articulación (anillos) desde el panel.
func pose_select(j: String) -> void:
	var g = pose_gizmo()
	if g:
		g.selected = j
		queue_redraw()

func set_mannequin(d: Dictionary) -> void:
	mannequin = d.duplicate(true)
	model_path = ""
	extrude_pieces = []
	_rebuild_mannequin()

## Gira una articulación sin rehacer la figura (rápido, para arrastrar).
func set_joint(j: String, rot: Vector3) -> void:
	if not is_mannequin():
		return
	var pose: Dictionary = mannequin.get("pose", {})
	pose[j] = [rot.x, rot.y, rot.z]
	mannequin["pose"] = pose
	var holder := _current_imported_scene as Node3D
	if String(mannequin.get("style", "wood")) != "wood" and holder:
		# figura humana: se recalcula la pose del esqueleto (sin rehacerla)
		var sks := holder.find_children("*", "Skeleton3D", true, false)
		if not sks.is_empty():
			load("res://script_gdscript/shapes/mannequin3d.gd").pose_skeleton(sks[0], mannequin)
			request_render_update()
			return
	var n: Node3D = holder.find_child(j, true, false) as Node3D if holder else null
	if n:
		n.rotation_degrees = rot
		request_render_update()
	else:
		_rebuild_mannequin()

func _rebuild_mannequin() -> void:
	if not is_mannequin() or not is_instance_valid(_model_container):
		return
	var M = load("res://script_gdscript/shapes/mannequin3d.gd")
	var human: bool = M.has_bones(mannequin)
	var fig: Node3D = M.build_human(mannequin, M.material(mannequin_color)) if human else null
	if fig == null:
		human = false
		fig = M.build(mannequin, M.material(mannequin_color))
	if is_instance_valid(_current_imported_scene):
		_current_imported_scene.queue_free()
	_current_imported_scene = fig
	if is_instance_valid(_fallback_mesh):
		_fallback_mesh.visible = false
	_model_container.add_child(fig)
	# 1,8 m de alto → 2,2 unidades, centrado (los pies en su sitio)
	var hgt: float = M.HUMAN_HEIGHT if human else 1.8
	_model_base_scale = 2.2 / hgt
	fig.scale = fig.scale * _model_base_scale
	fig.position = Vector3(0, -hgt * 0.5 * _model_base_scale, 0)
	_apply_model_transform()
	_apply_ground()
	request_render_update()

## Convierte este objeto en la extrusión de `pieces` (ver extrude3d.pieces_of).
func set_extrude(pieces: Array, depth: float = -1.0, bevel: float = -1.0, mat: String = "") -> void:
	extrude_pieces = pieces
	_extrude_base_scale = 0.0
	if depth > 0.0:
		extrude_depth = depth
	if bevel >= 0.0:
		extrude_bevel = bevel
	if mat != "":
		extrude_material = mat
	model_path = ""
	_rebuild_extrude()

# ── dibujo 2D de origen (no destructivo) ────────────────────────────────────
func source_2d() -> Node2D:
	if source_name == "":
		return null
	return get_node_or_null(NodePath(source_name)) as Node2D

## Guarda `n` como el dibujo de origen (hijo oculto) y rehace el 3D desde él.
func set_source(n: Node2D) -> void:
	source_name = String(n.name)
	n.visible = false
	n.set_meta(&"source_2d", true)
	refresh_from_source()

## Rehace las piezas desde el dibujo de origen (en el espacio local).
func refresh_from_source() -> void:
	var src := source_2d()
	if src == null:
		return
	var was := src.visible
	src.visible = true      # pieces_of ignora lo oculto
	var pcs: Array = load("res://script_gdscript/shapes/extrude3d.gd").pieces_of(src, self)
	src.visible = was
	if pcs.is_empty():
		return
	extrude_pieces = pcs
	_rebuild_extrude()

## «Editar forma»: el modelo se pone de FRENTE (ortográfico, la cara coincide
## con el dibujo) y el dibujo 2D se ve encima, editable con cualquier
## herramienta; el 3D se rehace en vivo. Al terminar vuelve la vista.
func set_editing(on: bool) -> void:
	var src := source_2d()
	if src == null or on == editing_source:
		return
	editing_source = on
	if on:
		_edit_saved = {"rot": model_rotation, "ortho": camera_ortho, "dist": camera_distance,
			"yaw": view_yaw, "pitch": view_pitch, "target": view_target}
		view_yaw = 0.0
		view_pitch = 0.0
		view_target = Vector3.ZERO
		model_rotation = Vector3.ZERO
		camera_ortho = true
		# 1 px del recuadro = 1 px del dibujo
		camera_distance = size.y * _model_base_scale / (2.0 * tan(deg_to_rad(camera_fov) * 0.5))
		src.visible = true
		src.modulate.a = 0.35
		_watch_source(src, true)
	else:
		_watch_source(src, false)
		src.visible = false
		src.modulate.a = 1.0
		refresh_from_source()
		if not _edit_saved.is_empty():
			view_yaw = _edit_saved["yaw"]
			view_pitch = _edit_saved["pitch"]
			view_target = _edit_saved["target"]
			camera_ortho = _edit_saved["ortho"]
			camera_distance = _edit_saved["dist"]
			model_rotation = _edit_saved["rot"]
	queue_redraw()
	request_render_update()

func _watch_source(n: Node, on: bool) -> void:
	if n is CanvasItem:
		var ci := n as CanvasItem
		if on and not ci.draw.is_connected(_on_source_drawn):
			ci.draw.connect(_on_source_drawn)
		elif not on and ci.draw.is_connected(_on_source_drawn):
			ci.draw.disconnect(_on_source_drawn)
	for c in n.get_children():
		if c is CanvasItem and not c.has_meta(&"_vectopen_internal"):
			_watch_source(c, on)

func _on_source_drawn() -> void:
	if _src_dirty:
		return
	_src_dirty = true
	(func() -> void:
		_src_dirty = false
		if editing_source:
			refresh_from_source()
			var src := source_2d()
			if src:
				_watch_source(src, true)   # figuras nuevas dentro
	).call_deferred()

## SOMBRA PROYECTADA: un fondo detrás del modelo, de cara a la cámara, que
## solo muestra la sombra (lo demás, transparente): una sombra 3D real como
## la de un objeto delante de una pared.
func _apply_ground() -> void:
	if not is_instance_valid(_model_container):
		return
	if not ground_shadow:
		if is_instance_valid(_ground):
			_ground.visible = false
		return
	if not is_instance_valid(_ground):
		_ground = MeshInstance3D.new()
		_ground.name = "ShadowCatcher"
		var pm := PlaneMesh.new()
		pm.size = Vector2(16, 16)
		pm.orientation = PlaneMesh.FACE_Z
		pm.size = Vector2(40, 40)
		_ground.mesh = pm
		_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sh := Shader.new()
		# solo la sombra: transparente donde da la luz, opaco donde no
		# (shadow_to_opacity no funciona con el renderizador móvil)
		sh.code = "shader_type spatial;\nrender_mode cull_disabled, specular_disabled, depth_draw_never;\nuniform float strength = 0.45;\nvoid fragment(){ ALBEDO = vec3(0.0); ALPHA = 0.0; }\nvoid light(){ DIFFUSE_LIGHT = vec3(0.0); ALPHA = max(ALPHA, (1.0 - clamp(ATTENUATION, 0.0, 1.0)) * strength); }\n"
		var mat := ShaderMaterial.new()
		mat.shader = sh
		_ground.material_override = mat
		_world_node.add_child(_ground)
	_ground.visible = true
	(_ground.material_override as ShaderMaterial).set_shader_parameter("strength", ground_shadow_strength)
	var depth_w := 0.0
	if is_instance_valid(_current_imported_scene):
		for mi in _current_imported_scene.find_children("*", "MeshInstance3D", true, false):
			var bb := (mi as MeshInstance3D).get_aabb()
			depth_w = maxf(depth_w, maxf(bb.size.x, maxf(bb.size.y, bb.size.z)))
	_ground_gap = maxf(depth_w * _model_base_scale * 0.5, 0.3) + 0.05
	_place_ground()
	_light.shadow_enabled = not _one_pass_light()   # (la suavidad la pone «Suavidad sombra»)

var _ground_gap := 0.4

## El fondo que recoge la sombra mira SIEMPRE a la cámara y queda detrás del
## modelo (como una sombra paralela de diseño): antes era una pared fija
## mirando al frente y al orbitar se veía de lado, cortaba el modelo o
## quedaba delante de él.
func _place_ground() -> void:
	if not is_instance_valid(_ground) or not _ground.visible or not is_instance_valid(_camera):
		return
	var cb := _camera.transform.basis
	_ground.transform = Transform3D(cb, view_target - cb.z * _ground_gap)

## Piezas con los EFECTOS DE FORMA del propio objeto 3D (onda, zigzag, arco,
## repetición…: los del panel Efectos con el 3D seleccionado), todos con la
## misma caja de referencia (la deformación es del conjunto).
func _pieces_with_shape_fx() -> Array:
	var PF = load("res://script_gdscript/shapes/path_fx.gd")
	var fxs: Array = PF.active(effects)
	if fxs.is_empty():
		return extrude_pieces
	var ref := Rect2()
	var first := true
	for pc in extrude_pieces:
		for r in pc.get("rings", []):
			for q in (r as PackedVector2Array):
				if first:
					ref = Rect2(q, Vector2.ZERO)
					first = false
				else:
					ref = ref.expand(q)
	var out: Array = []
	for pc in extrude_pieces:
		var d: Dictionary = (pc as Dictionary).duplicate()
		d["rings"] = PF.apply_ref(pc.get("rings", []), true, fxs, ref)
		out.append(d)
	return out

## Patrón del propio objeto 3D (panel Patrones con el 3D seleccionado): textura
## de toda la malla. `unit` = px del lienzo por unidad de la malla.
func _model_pattern_material(unit: float) -> StandardMaterial3D:
	var P = load("res://script_gdscript/shapes/patterns.gd")
	if not P.has_fill(self):
		return null
	return load("res://script_gdscript/shapes/extrude3d.gd").pattern_material(P.fill_of(self), extrude_material, unit)

func _apply_model_pattern(mi: MeshInstance3D, unit: float) -> void:
	var pm := _model_pattern_material(unit)
	mi.material_override = pm

func _rebuild_extrude() -> void:
	if is_primitive():
		_rebuild_primitive()
		return
	if extrude_pieces.is_empty() or not is_instance_valid(_model_container):
		return
	var t0 := Time.get_ticks_usec()
	var mesh: ArrayMesh = load("res://script_gdscript/shapes/extrude3d.gd").build(_pieces_with_shape_fx(),
		{"depth": extrude_depth, "bevel": extrude_bevel, "segments": 4, "material": extrude_material,
		"mode": mode3d, "bevel_shape": bevel_shape, "angle": revolve_angle, "axis": revolve_axis, "sides": revolve_sides})
	extrude_build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	# Reutilizar el nodo: solo se cambia la malla (sin crear / borrar nodos
	# en cada cambio: menos trabajo y ningún fotograma vacío).
	var holder: Node3D = _current_imported_scene as Node3D if is_instance_valid(_current_imported_scene) and String(_current_imported_scene.name) == "Extrusion" else null
	if holder == null:
		holder = Node3D.new()
		holder.name = "Extrusion"
		holder.add_child(MeshInstance3D.new())
		if is_instance_valid(_current_imported_scene):
			_current_imported_scene.queue_free()
		_current_imported_scene = holder
		_model_container.add_child(holder)
	(holder.get_child(0) as MeshInstance3D).mesh = mesh
	_apply_model_pattern(holder.get_child(0) as MeshInstance3D, 1.0)
	if is_instance_valid(_fallback_mesh):
		_fallback_mesh.visible = false
	# Encaje por la CARA (no por la profundidad): cambiar la profundidad no
	# encoge el dibujo.
	var aabb := mesh.get_aabb() if mesh and mesh.get_surface_count() > 0 else AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	var first_fit := _extrude_base_scale <= 0.0
	if first_fit:
		_extrude_base_scale = 2.2 / maxf(0.001, maxf(aabb.size.x, aabb.size.y))
	_model_base_scale = _extrude_base_scale
	var c := aabb.get_center()
	# Extruir: las piezas ya van en el espacio del objeto (el origen es su
	# centro) → sin recentrar, la cara coincide con el dibujo al editar.
	# Revolución: la forma gira alrededor del eje → se centra.
	if mode3d == "revolve":
		holder.position = -c * _model_base_scale
	else:
		holder.position = Vector3(0, 0, -c.z * _model_base_scale)
	holder.scale = Vector3.ONE * _model_base_scale
	if first_fit and fit_on_build:
		fit_on_build = false
		# la cara ocupa en el recuadro lo mismo que el dibujo 2D (margen 1,35)
		var fw := aabb.size.x * _model_base_scale
		var fh := aabb.size.y * _model_base_scale
		var asp := size.x / maxf(1.0, size.y)
		camera_distance = maxf(fh, fw / asp) * 1.35 / (2.0 * tan(deg_to_rad(camera_fov) * 0.5)) + aabb.size.z * _model_base_scale * 0.5
		# …y que GIRADO y en perspectiva tampoco se salga: con objetos anchos
		# (texto, rótulos) el lado que se acerca a la cámara crecía y se
		# cortaba por el borde del recuadro.
		camera_distance = maxf(camera_distance, _fit_distance(aabb, holder.position, _model_base_scale))
		_apply_camera_transform()
	_apply_model_transform()
	_apply_ground()
	request_render_update()

## Distancia de cámara para que las 8 esquinas de la caja del modelo (con su
## giro actual y la órbita de la cámara) quepan en el recuadro, con margen.
func _fit_distance(aabb: AABB, offset: Vector3, k: float) -> float:
	var rot := Basis.from_euler(Vector3(deg_to_rad(model_rotation.x), deg_to_rad(model_rotation.y), deg_to_rad(model_rotation.z)))
	var cam := Basis(Vector3.UP, deg_to_rad(view_yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(view_pitch))
	var tv := tan(deg_to_rad(camera_fov) * 0.5) * 0.9
	var th := tv * size.x / maxf(1.0, size.y)
	var d := 0.0
	for i in 8:
		var corner := aabb.position + Vector3(aabb.size.x if i & 1 else 0.0, aabb.size.y if i & 2 else 0.0, aabb.size.z if i & 4 else 0.0)
		var p := rot * (offset + corner * k)
		var pc := cam.inverse() * (p - view_target)
		d = maxf(d, pc.z + absf(pc.x) / maxf(th, 0.001))
		d = maxf(d, pc.z + absf(pc.y) / maxf(tv, 0.001))
	return d

## Construye la figura básica (malla en px del lienzo, centrada).
func _rebuild_primitive() -> void:
	if not is_instance_valid(_model_container):
		return
	var S := PRIM_SIZE
	var mesh: Mesh
	match prim_kind:
		"cube":
			var b := BoxMesh.new()
			b.size = Vector3(S, S, S)
			mesh = b
		"sphere":
			var sp := SphereMesh.new()
			sp.radius = S * 0.5
			sp.height = S
			sp.radial_segments = 64
			sp.rings = 32
			mesh = sp
		"cylinder", "cone":
			var c := CylinderMesh.new()
			c.top_radius = S * 0.5 if prim_kind == "cylinder" else 0.0
			c.bottom_radius = S * 0.5
			c.height = S
			c.radial_segments = 64
			c.rings = 1
			mesh = c
		"pyramid":
			mesh = _pyramid_mesh(S)
		"torus":
			var t := TorusMesh.new()
			t.inner_radius = S * 0.27
			t.outer_radius = S * 0.5
			t.rings = 64
			t.ring_segments = 32
			mesh = t
		"capsule":
			var cp := CapsuleMesh.new()
			cp.radius = S * 0.3
			cp.height = S
			cp.radial_segments = 48
			cp.rings = 12
			mesh = cp
		"prism":
			var pr := PrismMesh.new()
			pr.size = Vector3(S, S, S)
			mesh = pr
	if mesh == null:
		return
	var holder: Node3D = _current_imported_scene as Node3D if is_instance_valid(_current_imported_scene) and String(_current_imported_scene.name) == "Primitive" else null
	if holder == null:
		holder = Node3D.new()
		holder.name = "Primitive"
		holder.add_child(MeshInstance3D.new())
		if is_instance_valid(_current_imported_scene):
			_current_imported_scene.queue_free()
		_current_imported_scene = holder
		_model_container.add_child(holder)
	var mi := holder.get_child(0) as MeshInstance3D
	mi.mesh = mesh
	var pm := _model_pattern_material(1.0)
	mi.material_override = pm if pm else load("res://script_gdscript/shapes/extrude3d.gd").material(prim_color, extrude_material)
	if is_instance_valid(_fallback_mesh):
		_fallback_mesh.visible = false
	_model_base_scale = 2.0 / S
	holder.scale = Vector3.ONE * _model_base_scale
	holder.position = Vector3.ZERO
	# ENCUADRE: la esfera que envuelve la figura cabe entera en el recuadro
	# con cualquier giro (antes el cubo o la pirámide se salían por el borde).
	# Solo al crearla o cambiar de tipo: el zoom del usuario se respeta.
	if _prim_fit_kind != prim_kind:
		_prim_fit_kind = prim_kind
		var R := mesh.get_aabb().size.length() * 0.5 * _model_base_scale
		var half := deg_to_rad(camera_fov) * 0.5
		var asp := minf(1.0, size.x / maxf(1.0, size.y))
		camera_distance = R / sin(atan(tan(half) * asp)) * 1.04
		view_target = Vector3.ZERO
		_apply_camera_transform()
	_apply_model_transform()
	_apply_ground()
	request_render_update()

## Pirámide de base cuadrada con caras planas (aristas vivas).
static func _pyramid_mesh(S: float) -> ArrayMesh:
	var h := S * 0.5
	var apex := Vector3(0, h, 0)
	var b := [Vector3(-h, -h, -h), Vector3(h, -h, -h), Vector3(h, -h, h), Vector3(-h, -h, h)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0, -h * 0.5, 0)
	var tris: Array = []
	for i in 4:
		tris.append([apex, b[i], b[(i + 1) % 4]])
	tris.append([b[0], b[1], b[2]])
	tris.append([b[0], b[2], b[3]])
	for t in tris:
		var a: Vector3 = t[0]
		var c1: Vector3 = t[1]
		var c2: Vector3 = t[2]
		var n := (c1 - a).cross(c2 - a).normalized()
		var outward := ((a + c1 + c2) / 3.0 - center).normalized()
		if n.dot(outward) < 0.0:
			n = -n
		# Godot dibuja de frente lo HORARIO visto desde la normal
		var order := [a, c1, c2] if (c1 - a).cross(c2 - a).dot(n) < 0.0 else [a, c2, c1]
		st.set_normal(n)
		for v in order:
			st.set_uv(Vector2(v.x, v.z) / S + Vector2(0.5, 0.5))
			st.add_vertex(v)
	return st.commit()

## Exporta la malla a .glb (geometría + materiales, con el giro del modelo)
## o .obj (+ .mtl con los colores). Unidades: 1 = 1 px del lienzo.
func export_mesh(path: String) -> bool:
	if not is_instance_valid(_current_imported_scene):
		return false
	var ext := path.get_extension().to_lower()
	# copia sin la escala de encuadre: tamaño real (px), con el giro del modelo
	var root := Node3D.new()
	root.name = String(name).validate_node_name()
	var copy := _current_imported_scene.duplicate() as Node3D
	copy.position = Vector3.ZERO
	copy.scale = Vector3.ONE if is_extruded() else copy.scale
	copy.rotation_degrees = model_rotation
	root.add_child(copy)
	var ok := false
	if ext == "glb" or ext == "gltf":
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_scene(root, st) == OK:
			ok = doc.write_to_filesystem(st, path) == OK
	elif ext == "obj":
		ok = _write_obj(copy, path)
	root.free()
	return ok

func _write_obj(node: Node3D, path: String) -> bool:
	var obj := PackedStringArray(["# Vectopen — %s" % name, "mtllib %s" % path.get_file().get_basename() + ".mtl"])
	var mtl := PackedStringArray()
	var vbase := 1
	var mi_list: Array = node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		mi_list.push_front(node)
	var mcount := 0
	for mi in mi_list:
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		var xf: Transform3D = node.global_transform.affine_inverse() * (mi as MeshInstance3D).global_transform if node.is_inside_tree() else (mi as MeshInstance3D).transform
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns = arr[Mesh.ARRAY_NORMAL]
			var ids = arr[Mesh.ARRAY_INDEX]
			mcount += 1
			var mname := "m%d" % mcount
			var mat := mesh.surface_get_material(si) as BaseMaterial3D
			var col := mat.albedo_color if mat else Color.WHITE
			mtl.append("newmtl %s\nKd %.4f %.4f %.4f\nd %.4f\n" % [mname, col.r, col.g, col.b, col.a])
			obj.append("usemtl %s" % mname)
			for v in vs:
				var w: Vector3 = xf * v
				obj.append("v %.4f %.4f %.4f" % [w.x, w.y, w.z])
			if ns is PackedVector3Array:
				for nn in ns:
					var wn: Vector3 = (xf.basis * nn).normalized()
					obj.append("vn %.4f %.4f %.4f" % [wn.x, wn.y, wn.z])
			var tri: PackedInt32Array = ids if ids is PackedInt32Array else PackedInt32Array(range(vs.size()))
			for t in range(0, tri.size() - 2, 3):
				# OBJ: antihorario de frente (Godot dibuja horario)
				var a2 := tri[t] + vbase
				var b2 := tri[t + 2] + vbase
				var c2 := tri[t + 1] + vbase
				obj.append("f %d//%d %d//%d %d//%d" % [a2, a2, b2, b2, c2, c2])
			vbase += vs.size()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\n".join(obj) + "\n")
	f.close()
	var fm := FileAccess.open(path.get_basename() + ".mtl", FileAccess.WRITE)
	if fm:
		fm.store_string("\n".join(mtl))
		fm.close()
	return mcount > 0

func _init() -> void:
	_register_doc_extent("size")
	_setup_3d_pipeline()

func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_on_post_draw_capture):
		RenderingServer.frame_post_draw.disconnect(_on_post_draw_capture)

func _ready() -> void:
	_render_scale = _desired_render_scale()
	_update_viewport_size()
	if is_mannequin() and not is_instance_valid(_current_imported_scene):
		_rebuild_mannequin()
	elif (is_extruded() or is_primitive()) and not is_instance_valid(_current_imported_scene):
		_rebuild_extrude()
	elif not model_path.is_empty() and not is_instance_valid(_current_imported_scene):
		load_model(model_path)
	elif not is_instance_valid(_current_imported_scene):
		_show_fallback_cube()
	_initial_display_kick()

func _initial_display_kick() -> void:
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	queue_redraw()
	call_deferred("_settle_initial_display")

func _settle_initial_display() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_interactive_rotating and not is_interactive_zooming:
		capture_high_quality()

## Sombras suaves: el renderizador Mobile las trae DURAS por defecto (la
## suavidad no se notaba). Calidad «suave alta» para la luz direccional, una
## vez (solo afecta a los visores 3D; el 2D no usa estas sombras).
static var _soft_shadows_set := false

## OpenGL (equipos sin Vulkan, Android) pinta la luz CON sombra en otra pasada
## y suma las dos ya convertidas a color de pantalla: todo salía casi blanco.
## Sin sombra propia va en una sola pasada, y se ve igual que con Vulkan.
static func _one_pass_light() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"

static func _light_mode() -> bool:
	var pm := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("PerformanceManager")
	return pm != null and pm.light_mode

static func _msaa() -> Viewport.MSAA:
	return Viewport.MSAA_2X if _light_mode() else Viewport.MSAA_4X

func _setup_3d_pipeline() -> void:
	if is_instance_valid(_viewport):
		return
	if not _soft_shadows_set:
		_soft_shadows_set = true
		var small := _light_mode()
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW if small else RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
		RenderingServer.directional_shadow_atlas_set_size(2048 if small else 4096, true)

	_viewport = SubViewport.new()
	_viewport.name = "SubViewport3D"
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = _msaa()
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	_viewport.use_debanding = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.size = Vector2i(maxi(16, int(round(size.x * _render_scale))), maxi(16, int(round(size.y * _render_scale))))
	add_child(_viewport, false, INTERNAL_MODE_FRONT)

	_world_node = Node3D.new()
	_world_node.name = "World3D"
	_viewport.add_child(_world_node)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.fov = camera_fov
	_camera.current = true
	_world_node.add_child(_camera)
	_apply_camera_transform()

	# LUCES QUE ACOMPAÑAN A LA CÁMARA (como una sombra paralela de diseño):
	# al orbitar, la luz y la sombra caen siempre igual en la pantalla. Antes
	# la luz era fija en el mundo y, según el giro, la sombra se escondía
	# detrás del objeto o caía hacia la cámara.
	_light_rig = Node3D.new()
	_light_rig.name = "LightRig"
	_world_node.add_child(_light_rig)
	_light = DirectionalLight3D.new()
	_light.name = "DirectionalLight3D"
	_light.light_energy = light_energy
	_light.rotation_degrees = light_rotation
	_light_rig.add_child(_light)

	# Luces de relleno y contraluz (esquema de tres luces de estudio)
	_fill_light = DirectionalLight3D.new()
	_fill_light.name = "FillLight"
	_light_rig.add_child(_fill_light)
	_rim_light = DirectionalLight3D.new()
	_rim_light.name = "RimLight"
	_light_rig.add_child(_rim_light)

	# Entorno: cielo procedural SOLO para la luz ambiental y los reflejos
	# (el fondo sigue transparente), tonemapping fílmico
	_env = Environment.new()
	_env.background_mode = Environment.BG_CLEAR_COLOR
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	# es un degradado: con 64 px se refleja igual que con 256, gasta 17 MB de
	# vídeo menos por modelo y se calcula 16 veces antes
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	_env.sky = sky
	# ambiente por COLOR (instantáneo); el cielo solo para reflejos: su luz
	# ambiental se calcula en varios fotogramas y llegaba tarde a la imagen
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_white = 6.0
	var camera_env := WorldEnvironment.new()
	camera_env.environment = _env
	_world_node.add_child(camera_env)
	_apply_lighting()

	_model_container = Node3D.new()
	_model_container.name = "ModelContainer"
	_world_node.add_child(_model_container)

	_create_fallback_mesh()

func _create_fallback_mesh() -> void:
	_fallback_mesh = MeshInstance3D.new()
	_fallback_mesh.name = "FallbackMesh"
	var box := BoxMesh.new()
	box.size = Vector3(1.5, 1.5, 1.5)
	_fallback_mesh.mesh = box

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.52, 0.92, 1.0)
	mat.roughness = 0.4
	mat.metallic = 0.1
	_fallback_mesh.material_override = mat

	_model_container.add_child(_fallback_mesh)

func _show_fallback_cube() -> void:
	if is_instance_valid(_fallback_mesh):
		_fallback_mesh.visible = true
	if is_instance_valid(_current_imported_scene):
		_current_imported_scene.visible = false

var _resize_settle_token: int = 0

## NITIDEZ: el visor 3D se renderiza a los píxeles REALES de pantalla
## (tamaño × zoom del lienzo × escala de pantalla), no al tamaño del
## documento: antes, con zoom ×3, la imagen de 315×420 se estiraba y se veía
## borrosa / pixelada. Escalones de √2 (no se rehace por cada paso de rueda)
## y tope de 4096 px por lado.
const MAX_RENDER_PX := 4096.0
var _render_scale := 1.0
var _zoom_seen := -1.0
static var _next_turn := 0   # fotograma en que le toca al siguiente modelo
var _scale_check_t := 0.0

func _desired_render_scale() -> float:
	if not is_inside_tree():
		return _render_scale
	var z := get_global_transform_with_canvas().get_scale().x
	# × escala de la interfaz (Configuración ▸ Tamaño de la interfaz): a
	# 150–200 % la ventana estira el lienzo y el 3D volvía a verse borroso
	var vp := get_viewport()
	if vp is Window:
		z *= maxf((vp as Window).content_scale_factor, 0.01)
	z = clampf(absf(z), 0.35, 16.0)
	var q := pow(2.0, round(log(z) / log(2.0) * 2.0) / 2.0)
	var biggest := maxf(size.x, size.y)
	return minf(q, MAX_RENDER_PX / maxf(biggest, 1.0))

func _process(dt: float) -> void:
	_detail_tick()
	_scale_check_t += dt
	if _scale_check_t < 0.2:
		return
	_scale_check_t = 0.0
	# con el zoom en marcha vale la imagen que hay: se rehace al parar, solo lo
	# que está a la vista y de uno en uno (seis figuras paraban la ventana)
	var z := _screen_px_per_unit()
	var moving := not is_equal_approx(z, _zoom_seen)
	_zoom_seen = z
	if moving:
		return
	_detail_update()
	var want := _desired_render_scale()
	if is_equal_approx(want, _render_scale) or not _on_screen():
		return
	if Engine.get_process_frames() < _next_turn:
		_scale_check_t = 0.2
		return
	_next_turn = Engine.get_process_frames() + 3
	_render_scale = want
	if is_instance_valid(_viewport):
		_viewport.size = Vector2i((size * want).round()).max(Vector2i(16, 16))
		capture_high_quality()

func _on_screen() -> bool:
	if not is_visible_in_tree():
		return false
	var r := get_global_transform_with_canvas() * Rect2(-size * 0.5, size)
	return r.intersects(get_viewport().get_visible_rect())

# ── DETALLE a zoom alto ──────────────────────────────────────────────────────
## Con mucho zoom el visor entero no cabe en MAX_RENDER_PX (un texto 3D de
## 800 px a ×20 pediría 16 000 px) y la imagen salía pixelada. Un SEGUNDO
## visor que comparte la escena pinta SOLO la parte visible a los píxeles de
## pantalla, encima. La imagen normal (sombras, exportar…) no cambia.
var _detail_vp: SubViewport = null
var _detail_cam: Camera3D = null
var _detail_rect := Rect2()     # rect local que cubre la textura de detalle
var _detail_sig := 0
## El detalle ya tiene imagen (hasta entonces se ve la normal entera).
var _detail_ready := false

func _screen_px_per_unit() -> float:
	var z := absf(get_global_transform_with_canvas().get_scale().x)
	var vp := get_viewport()
	if vp is Window:
		z *= maxf((vp as Window).content_scale_factor, 0.01)
	return z

## Rect local visible (con margen) que necesita detalle, o vacío.
func _detail_wanted() -> Rect2:
	if not is_inside_tree() or not is_visible_in_tree() or is_3d_editing or not is_instance_valid(_viewport):
		return Rect2()
	if _has_blur_fx():
		return Rect2()
	var z := _screen_px_per_unit()
	if _render_scale >= z * 0.85:
		return Rect2()   # la imagen normal ya es nítida
	var full := Rect2(-size * 0.5, size)
	var inv := get_global_transform_with_canvas().affine_inverse()
	var vr := get_viewport().get_visible_rect()
	var pts := [inv * vr.position, inv * Vector2(vr.end.x, vr.position.y), inv * vr.end, inv * Vector2(vr.position.x, vr.end.y)]
	var lr := Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		lr = lr.expand(q)
	lr = lr.grow_individual(lr.size.x * 0.1, lr.size.y * 0.1, lr.size.x * 0.1, lr.size.y * 0.1)
	lr = lr.intersection(full)
	if not lr.has_area():
		return Rect2()
	return lr

func _detail_update() -> void:
	var lr := _detail_wanted()
	if not lr.has_area():
		if is_instance_valid(_detail_vp):
			_detail_vp.queue_free()
			_detail_vp = null
			_detail_cam = null
			_detail_rect = Rect2()
			queue_redraw()
		return
	var z := _screen_px_per_unit()
	var px := lr.size * z
	var m := maxf(px.x, px.y)
	if m > MAX_RENDER_PX:
		px *= MAX_RENDER_PX / m
	var vsz := Vector2i(maxi(16, ceili(px.x)), maxi(16, ceili(px.y)))
	if not is_instance_valid(_detail_vp):
		_detail_vp = SubViewport.new()
		_detail_vp.name = "Detail3D"
		_detail_vp.transparent_bg = true
		_detail_vp.own_world_3d = false
		_detail_vp.world_3d = _viewport.find_world_3d()
		_detail_vp.msaa_3d = _msaa()
		_detail_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		_detail_vp.use_debanding = true
		_detail_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(_detail_vp, false, INTERNAL_MODE_FRONT)
		_detail_cam = Camera3D.new()
		_detail_cam.current = true
		_detail_vp.add_child(_detail_cam)
		_detail_sig = 0
	if _detail_vp.size != vsz or not lr.is_equal_approx(_detail_rect):
		# zona nueva: hasta tener su imagen se ve la normal entera (la vieja
		# del detalle saldría desplazada un fotograma)
		_detail_arm()
	if _detail_vp.size != vsz:
		_detail_vp.size = vsz
	_detail_rect = lr
	_detail_sync_camera()
	queue_redraw()

## Cámara del detalle = la principal recortada a `_detail_rect` (encuadre
## descentrado: frustum en perspectiva, desplazamiento en ortográfica).
func _detail_sync_camera() -> void:
	if not is_instance_valid(_detail_cam) or not is_instance_valid(_camera):
		return
	var u0 := (_detail_rect.position.x + size.x * 0.5) / maxf(size.x, 0.001)
	var u1 := (_detail_rect.end.x + size.x * 0.5) / maxf(size.x, 0.001)
	var v0 := (_detail_rect.position.y + size.y * 0.5) / maxf(size.y, 0.001)
	var v1 := (_detail_rect.end.y + size.y * 0.5) / maxf(size.y, 0.001)
	var cu := (u0 + u1) * 0.5
	var cv := (v0 + v1) * 0.5
	var asp := size.x / maxf(size.y, 0.001)
	var c := _detail_cam
	c.global_transform = _camera.global_transform
	c.near = _camera.near
	c.far = _camera.far
	c.environment = _camera.environment
	c.attributes = _camera.attributes
	c.cull_mask = _camera.cull_mask
	c.keep_aspect = Camera3D.KEEP_HEIGHT
	if _camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var hs := _camera.size
		c.projection = Camera3D.PROJECTION_ORTHOGONAL
		c.size = hs * (v1 - v0)
		c.h_offset = _camera.h_offset + (cu - 0.5) * hs * asp
		c.v_offset = _camera.v_offset - (cv - 0.5) * hs
	else:
		var h := 2.0 * _camera.near * tan(deg_to_rad(_camera.fov) * 0.5)
		c.projection = Camera3D.PROJECTION_FRUSTUM
		c.size = h * (v1 - v0)
		c.frustum_offset = Vector2((cu - 0.5) * h * asp, -(cv - 0.5) * h)
		c.h_offset = _camera.h_offset
		c.v_offset = _camera.v_offset

## Imagen normal; con detalle activo, SOLO fuera de su zona (su borde
## borroso asomaba bajo el borde nítido del detalle: escalones).
func _draw_base(tex: Texture2D, rect: Rect2) -> void:
	if not (_detail_active() and rect.encloses(_detail_rect)):
		draw_texture_rect(tex, rect, false)
		return
	var ts := tex.get_size()
	var k := ts / rect.size
	var d := _detail_rect
	var parts := [
		Rect2(rect.position, Vector2(rect.size.x, d.position.y - rect.position.y)),
		Rect2(Vector2(rect.position.x, d.end.y), Vector2(rect.size.x, rect.end.y - d.end.y)),
		Rect2(Vector2(rect.position.x, d.position.y), Vector2(d.position.x - rect.position.x, d.size.y)),
		Rect2(Vector2(d.end.x, d.position.y), Vector2(rect.end.x - d.end.x, d.size.y)),
	]
	for r in parts:
		if r.size.x > 0.0 and r.size.y > 0.0:
			draw_texture_rect_region(tex, r, Rect2((r.position - rect.position) * k, r.size * k))

var _detail_arming := false

func _detail_arm() -> void:
	_detail_ready = false
	if _detail_arming:
		return
	_detail_arming = true
	# el detalle se rinde en este fotograma (UPDATE_ONCE desde _detail_tick)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_detail_arming = false
	if is_instance_valid(self) and is_instance_valid(_detail_vp):
		_detail_ready = true
		queue_redraw()

func _detail_active() -> bool:
	return not is_3d_editing and is_instance_valid(_detail_vp) and _detail_rect.has_area() and _detail_ready

## Cada fotograma: si la imagen principal se está rehaciendo (girar, luces,
## material…) o la cámara cambió, el detalle se rehace también.
func _detail_tick() -> void:
	if not is_instance_valid(_detail_vp):
		return
	_detail_sync_camera()
	var sig := hash([_camera.global_transform, _detail_rect, _detail_vp.size, _camera.fov, _camera.size, _camera.projection])
	if sig != _detail_sig or _viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
		_detail_sig = sig
		_detail_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func _update_viewport_size() -> void:
	if not is_instance_valid(_viewport):
		return
	var target_w = maxi(16, int(round(size.x * _render_scale)))
	var target_h = maxi(16, int(round(size.y * _render_scale)))
	if _viewport.size != Vector2i(target_w, target_h):
		_viewport.size = Vector2i(target_w, target_h)
		# NOTE: NO anular _cached_render_texture aquí para evitar parpadeos negros al escalar con BoundingBox
		if is_inside_tree():
			_schedule_resize_settle()

func _schedule_resize_settle() -> void:
	_resize_settle_token += 1
	var token := _resize_settle_token
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	queue_redraw()
	if not is_inside_tree():
		return
	get_tree().create_timer(0.15).timeout.connect(func():
		if token == _resize_settle_token and not is_interactive_rotating and not is_interactive_zooming:
			capture_high_quality()
	)

## Cámara ORBITAL: gira alrededor de `view_target` a `camera_distance`
## (como Blender / el editor de Godot), en perspectiva u ortográfica.
func _apply_camera_transform() -> void:
	if not is_instance_valid(_camera):
		return
	# Órbita «turntable» de Blender SIN tope: la base de la cámara sale de los
	# dos ángulos (girar en Y del mundo y luego inclinar en su X), así que al
	# pasar por encima del modelo sigue girando (antes look_at con «arriba»
	# fijo obligaba a limitar la inclinación a ±89,5°).
	var b := Basis(Vector3.UP, deg_to_rad(view_yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(view_pitch))
	_camera.transform = Transform3D(b, view_target + b.z * camera_distance)
	if is_instance_valid(_light_rig):
		_light_rig.transform = Transform3D(b, Vector3.ZERO)
	_place_ground()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL if camera_ortho else Camera3D.PROJECTION_PERSPECTIVE
	_camera.size = 2.0 * camera_distance * tan(deg_to_rad(camera_fov) * 0.5)
	_camera.near = 0.02
	_camera.far = 200.0

## Aplica el esquema de luces + color/intensidad/rotación de la luz principal.
func _apply_lighting() -> void:
	if not is_instance_valid(_light):
		return
	var pr: Dictionary = LIGHT_PRESETS.get(light_preset, LIGHT_PRESETS["Estudio"])
	_light.light_energy = float(pr["key"][0]) * light_energy / 1.2
	_light.light_color = (pr["key"][1] as Color) * light_color
	_light.rotation_degrees = light_rotation
	_light.shadow_enabled = model_shadows and not _one_pass_light()
	# sombra difusa: penumbra real (tamaño angular de la luz) + desenfoque
	# El desenfoque del filtro va en píxeles del mapa de sombras: con el mapa
	# cubriendo mucho mundo, cada píxel es más grande y la penumbra se ve.
	# Mapa ortogonal (una sola zona) y su alcance crece con la suavidad.
	var soft := shadow_softness / 100.0
	_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_light.shadow_blur = 0.5 + soft * 4.0
	_light.light_angular_distance = soft * 7.0
	_light.directional_shadow_max_distance = (camera_distance + 5.0) * lerpf(1.0, 10.0, soft * soft)
	for pair in [[_fill_light, "fill"], [_rim_light, "rim"]]:
		var l: DirectionalLight3D = pair[0]
		if is_instance_valid(l):
			var spec: Array = pr[pair[1]]
			l.light_energy = float(spec[0])
			l.light_color = spec[1]
			# las luces secundarias acompañan a la principal al girarla
			l.rotation_degrees = (spec[2] as Vector3) + Vector3(0, light_rotation.y - 45.0, 0)
			l.visible = float(spec[0]) > 0.0
			l.shadow_enabled = false
	if _env:
		var sm := _env.sky.sky_material as ProceduralSkyMaterial
		sm.sky_top_color = pr["sky_top"]
		sm.sky_horizon_color = pr["sky_horizon"]
		sm.ground_bottom_color = pr["ground"]
		sm.ground_horizon_color = pr["sky_horizon"]
		var top: Color = pr["sky_top"]
		_env.ambient_light_color = top.lerp(pr["sky_horizon"], 0.5).lerp(pr["ground"], 0.2)
		_env.ambient_light_energy = float(pr["ambient"]) * ambient_energy
		_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if bool(pr.get("linear", false)) else Environment.TONE_MAPPER_FILMIC

func _apply_model_transform() -> void:
	if not is_instance_valid(_model_container):
		return
	_model_container.rotation_degrees = model_rotation

## Carga un modelo 3D GLB o GLTF usando GLTFDocument
func load_model(path: String) -> bool:
	if _is_loading:
		return false
	_is_loading = true
	model_path = path

	if not FileAccess.file_exists(path):
		_show_fallback_cube()
		request_render_update()
		_is_loading = false
		return false

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_warning("VectorModel3D: Fallo al parsear archivo GLTF/GLB: %s (error %d)" % [path, err])
		_show_fallback_cube()
		request_render_update()
		_is_loading = false
		return false

	var new_scene = doc.generate_scene(state)
	if not is_instance_valid(new_scene):
		push_warning("VectorModel3D: No se pudo generar la escena 3D para: %s" % path)
		_show_fallback_cube()
		request_render_update()
		_is_loading = false
		return false

	if is_instance_valid(_current_imported_scene):
		_current_imported_scene.queue_free()
		_current_imported_scene = null

	if is_instance_valid(_fallback_mesh):
		_fallback_mesh.visible = false

	_current_imported_scene = new_scene
	_model_container.add_child(_current_imported_scene)

	normalize_and_center_model()
	_apply_model_transform()
	if is_inside_tree():
		request_render_update()
	else:
		if is_instance_valid(_viewport):
			_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_is_loading = false
	return true

## Calcula el AABB global acumulado y centra/escala el modelo
func normalize_and_center_model() -> void:
	if not is_instance_valid(_current_imported_scene):
		return

	var aabb := _calculate_accumulated_aabb(_current_imported_scene)
	if aabb.size.length_squared() <= 0.0001:
		aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))

	var center := aabb.get_center()
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if is_zero_approx(max_dim):
		max_dim = 1.0

	# Normalizar para que quepa en una esfera/caja de ~2.2 unidades de diámetro
	var target_dim := 2.2
	_model_base_scale = target_dim / max_dim

	# Desplazar la escena interna para que su centro geométrico coincida con el origen (0, 0, 0)
	_current_imported_scene.position = -center * _model_base_scale
	_current_imported_scene.scale = Vector3.ONE * _model_base_scale

func _calculate_accumulated_aabb(node: Node, parent_transform: Transform3D = Transform3D.IDENTITY) -> AABB:
	var total_aabb := AABB()
	var first := true

	var current_transform := parent_transform
	if node is Node3D:
		current_transform = parent_transform * (node as Node3D).transform

	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var mesh_aabb: AABB = (node as MeshInstance3D).mesh.get_aabb()
		var global_mesh_aabb := _transform_aabb(mesh_aabb, current_transform)
		total_aabb = global_mesh_aabb
		first = false

	for child in node.get_children():
		var child_aabb := _calculate_accumulated_aabb(child, current_transform)
		if child_aabb.size.length_squared() > 0.0:
			if first:
				total_aabb = child_aabb
				first = false
			else:
				total_aabb = total_aabb.merge(child_aabb)

	return total_aabb

func _transform_aabb(box: AABB, xform: Transform3D) -> AABB:
	var corners := [
		xform * box.position,
		xform * Vector3(box.position.x + box.size.x, box.position.y, box.position.z),
		xform * Vector3(box.position.x, box.position.y + box.size.y, box.position.z),
		xform * Vector3(box.position.x, box.position.y, box.position.z + box.size.z),
		xform * Vector3(box.position.x + box.size.x, box.position.y + box.size.y, box.position.z),
		xform * Vector3(box.position.x + box.size.x, box.position.y, box.position.z + box.size.z),
		xform * Vector3(box.position.x, box.position.y + box.size.y, box.position.z + box.size.z),
		xform * (box.position + box.size)
	]
	var min_p: Vector3 = corners[0]
	var max_p: Vector3 = corners[0]
	for c in corners:
		min_p.x = minf(min_p.x, c.x); min_p.y = minf(min_p.y, c.y); min_p.z = minf(min_p.z, c.z)
		max_p.x = maxf(max_p.x, c.x); max_p.y = maxf(max_p.y, c.y); max_p.z = maxf(max_p.z, c.z)
	return AABB(min_p, max_p - min_p)

## Métodos de interacción 3D
func begin_interactive_orbit() -> void:
	is_interactive_rotating = true
	# el suavizado (MSAA) NO se apaga al girar: cambiarlo rehace los búferes
	# del visor y al soltar se veía un fotograma vacío / la imagen vieja
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	queue_redraw()

func end_interactive_orbit() -> void:
	is_interactive_rotating = false
	capture_high_quality()

func capture_high_quality() -> void:
	if not is_instance_valid(_viewport):
		return
	if _viewport.msaa_3d != _msaa():
		_viewport.msaa_3d = _msaa()
		_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		_viewport.use_debanding = true
	# SIN PARPADEO: hasta que la copia nueva esté lista se sigue dibujando la
	# imagen VIVA (antes, al soltar, salía un instante la copia vieja: la de
	# antes de girar)
	_live_until = maxi(_live_until, Time.get_ticks_msec() + 800)
	_start_live_ticks()
	# Se renderiza de continuo y se copia la imagen tras DOS fotogramas
	# dibujados: con UPDATE_ONCE y copia en el primero, la copia salía con un
	# cambio de retraso (luz, sombras o vista anteriores).
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_is_capturing = true
	_capture_wait = 2
	if not RenderingServer.frame_post_draw.is_connected(_on_post_draw_capture):
		RenderingServer.frame_post_draw.connect(_on_post_draw_capture)
	# respaldo por si frame_post_draw no llega
	if is_inside_tree():
		get_tree().create_timer(0.5).timeout.connect(_fallback_capture)
	queue_redraw()

var _capture_wait := 0
## Copias GPU → CPU hechas (para medir: deben ser pocas al arrastrar).
var capture_count := 0

func _on_post_draw_capture() -> void:
	_capture_wait -= 1
	if _capture_wait <= 0:
		_do_capture()

func _fallback_capture() -> void:
	if _is_capturing and _capture_wait <= 0:
		_do_capture()

func _do_capture() -> void:
	if RenderingServer.frame_post_draw.is_connected(_on_post_draw_capture):
		RenderingServer.frame_post_draw.disconnect(_on_post_draw_capture)
	if not is_instance_valid(_viewport) or not is_inside_tree():
		_is_capturing = false
		return
	var tex := _viewport.get_texture()
	capture_count += 1
	if tex:
		var img := tex.get_image()
		if img and not img.is_empty():
			# los efectos desenfocados (sombra, resplandor…) leen mipmaps
			_cached_has_mips = _fx_needs_mips()
			if _cached_has_mips:
				img.generate_mipmaps()
			_cached_render_texture = ImageTexture.create_from_image(img)
	if not is_interactive_rotating and not is_interactive_zooming and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_is_capturing = false
	_live_until = 0   # la copia ya es la buena: se dibuja ella
	queue_redraw()

## Orbitar la CÁMARA (arrastrar): derecha → gira alrededor, arriba → mira
## desde más arriba. El modelo no se mueve (como Blender / Godot).
func rotate_orbit(delta_x: float, delta_y: float) -> void:
	var sens := 0.45
	# boca abajo (se pasó por encima): el giro horizontal se invierte para que
	# el modelo siga al ratón, como en Blender
	var flip := -1.0 if cos(deg_to_rad(view_pitch)) < 0.0 else 1.0
	view_yaw = wrapf(view_yaw - delta_x * sens * flip, -180.0, 180.0)
	view_pitch = wrapf(view_pitch + delta_y * sens, -180.0, 180.0)
	_apply_camera_transform()
	request_render_update()

## Desplazar la vista (Mayús + arrastrar): mueve el punto de interés en el
## plano de la pantalla, a la velocidad del ratón.
func pan_view(delta_x: float, delta_y: float) -> void:
	if not is_instance_valid(_camera):
		return
	var world_per_px := (2.0 * camera_distance * tan(deg_to_rad(camera_fov) * 0.5)) / maxf(size.y, 1.0)
	var b := _camera.global_transform.basis
	view_target += (-b.x * delta_x + b.y * delta_y) * world_per_px
	_apply_camera_transform()
	request_render_update()

## Girar la luz principal (Alt + arrastrar).
func rotate_light(delta_x: float, delta_y: float) -> void:
	light_rotation = Vector3(clampf(light_rotation.x + delta_y * 0.5, -89.0, 89.0), wrapf(light_rotation.y + delta_x * 0.5, -180.0, 180.0), light_rotation.z)
	_apply_lighting()
	request_render_update()

## Zoom de cámara (rueda): acercar/alejar multiplicando la distancia.
func zoom_camera(delta: float) -> void:
	camera_distance = clampf(camera_distance * pow(0.88, delta), 0.3, 60.0)
	_apply_camera_transform()
	is_interactive_zooming = true
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	queue_redraw()
	_schedule_zoom_settle()

## Vistas rápidas: front, back, right, left, top, bottom, iso.
const VIEWS := {"front": [0.0, 0.0], "back": [180.0, 0.0], "right": [90.0, 0.0], "left": [-90.0, 0.0],
	"top": [0.0, 89.5], "bottom": [0.0, -89.5], "iso": [45.0, 30.0]}

@warning_ignore("shadowed_variable_base_class")
func set_view(name: String) -> void:
	if not VIEWS.has(name):
		return
	view_yaw = VIEWS[name][0]
	view_pitch = VIEWS[name][1]
	_apply_camera_transform()
	request_render_update()

func toggle_ortho() -> void:
	camera_ortho = not camera_ortho

## Encuadrar (F): centra el modelo y ajusta la distancia para que quepa.
func frame_model() -> void:
	view_target = Vector3.ZERO
	camera_distance = frame_distance()
	_apply_camera_transform()
	request_render_update()

func _schedule_zoom_settle() -> void:
	_zoom_settle_token += 1
	var token := _zoom_settle_token
	if not is_inside_tree():
		return
	get_tree().create_timer(0.25).timeout.connect(func():
		if token == _zoom_settle_token and not is_interactive_rotating:
			is_interactive_zooming = false
			capture_high_quality()
	)

## Valores de «Restablecer vista» que son propiedades del Inspector (para
## aplicarlos con deshacer). La navegación (giro de vista) no se deshace.
const RESET_PROPS := {"model_rotation_x": 0.0, "model_rotation_y": 0.0, "model_rotation_z": 0.0,
	"camera_distance": 3.5, "camera_fov": 45.0, "camera_ortho": false}

## Distancia de cámara a la que el modelo cabe entero (Encuadrar).
func frame_distance() -> float:
	return 1.25 / tan(deg_to_rad(camera_fov) * 0.5) * 1.15

## Restablecer vista CON deshacer (UX-12): rotación, distancia, campo de
## visión y ortográfica pasan por InspectorCore; luego la navegación.
static func reset_view_undoable(models: Array) -> void:
	var ic = Engine.get_main_loop().root.get_node_or_null("/root/InspectorCore") if Engine.get_main_loop() else null
	if ic and ic.has_method("apply_multi") and ic.has_method("selection") and ic.selection() == models:
		ic.apply_multi(RESET_PROPS, "Restablecer vista 3D")
	for m in models:
		if is_instance_valid(m) and m.has_method("reset_view"):
			m.reset_view()

func reset_view() -> void:
	model_rotation = Vector3.ZERO
	view_yaw = 0.0
	view_pitch = 0.0
	view_target = Vector3.ZERO
	camera_ortho = false
	camera_distance = 3.5
	camera_fov = 45.0
	_apply_model_transform()
	_apply_camera_transform()
	request_render_update()

# ── gizmo de ejes (esquina superior derecha, como Godot / Blender) ─────────
const GIZMO_R := 26.0
const AXES := {"X": [Vector3.RIGHT, Color(0.93, 0.3, 0.33), "right", "left"],
	"Y": [Vector3.UP, Color(0.45, 0.82, 0.25), "top", "bottom"],
	"Z": [Vector3.BACK, Color(0.3, 0.55, 0.98), "front", "back"]}

func _gizmo_center() -> Vector2:
	var rect := Rect2(-size * 0.5, size)
	return Vector2(rect.end.x - GIZMO_R - 8.0, rect.position.y + GIZMO_R + 26.0)

## Ejes proyectados: [[pos 2D local, color, etiqueta, vista, delante?]…]
func _gizmo_axes() -> Array:
	var out: Array = []
	if not is_instance_valid(_camera):
		return out
	var inv := _camera.global_transform.basis.inverse()
	var c := _gizmo_center()
	for k in AXES:
		for sgn in [1.0, -1.0]:
			var v: Vector3 = inv * ((AXES[k][0] as Vector3) * sgn)
			out.append([c + Vector2(v.x, -v.y) * (GIZMO_R - 7.0), AXES[k][1], k if sgn > 0 else "", AXES[k][2] if sgn > 0 else AXES[k][3], v.z])
	out.sort_custom(func(a, b) -> bool: return a[4] < b[4])   # los de detrás primero
	return out

## Vista bajo un punto local del gizmo ("" si no hay eje ahí).
func gizmo_hit(local: Vector2) -> String:
	if not is_3d_editing:
		return ""
	var best := ""
	var best_d := 9.0
	for a in _gizmo_axes():
		var d: float = (a[0] as Vector2).distance_to(local)
		if d < best_d:
			best_d = d
			best = a[3]
	return best

func _draw_gizmo() -> void:
	var c := _gizmo_center()
	draw_circle(c, GIZMO_R, Color(0.08, 0.1, 0.14, 0.55))
	var font := ThemeDB.fallback_font
	for a in _gizmo_axes():
		var p: Vector2 = a[0]
		var col: Color = a[1]
		if String(a[2]) != "":
			draw_line(c, p, col, 2.0, true)
			draw_circle(p, 7.0, col)
			draw_string(font, p + Vector2(-3.5, 4.0), String(a[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.05, 0.05, 0.05))
		else:
			draw_circle(p, 6.0, Color(col, 0.35))
			draw_arc(p, 6.0, 0, TAU, 16, col, 1.2, true)

func set_3d_editing(active: bool) -> void:
	is_3d_editing = active
	if not active and _pose_gizmo:
		_pose_gizmo.end()
		_pose_gizmo.hover = ""
	if not active:
		capture_high_quality()
	queue_redraw()

## Rendimiento (sin parpadeo): mientras se cambian parámetros se dibuja la
## imagen VIVA del visor 3D (sin copiarla a la CPU); la copia en caché solo
## se hace cuando los cambios paran (LIVE_SETTLE s). Antes cada cambio
## leía la imagen de la GPU (lento) y al arrastrar un número se notaba.
const LIVE_SETTLE := 0.25
var _live_until := 0
var _settle_token := 0

## Mientras dura el modo vivo, redibujar en cada fotograma desde
## process_frame (NUNCA pedir redibujo desde _draw: Godot retenía cada
## fotograma ~250 ms y llegó a cerrarse).
func _start_live_ticks() -> void:
	if is_inside_tree() and not get_tree().process_frame.is_connected(_live_tick):
		get_tree().process_frame.connect(_live_tick)

func _live_tick() -> void:
	queue_redraw()
	if not _is_live() and is_inside_tree() and get_tree().process_frame.is_connected(_live_tick):
		get_tree().process_frame.disconnect(_live_tick)

func _is_live() -> bool:
	return is_interactive_rotating or is_interactive_zooming or editing_source or Time.get_ticks_msec() < _live_until

func request_render_update() -> void:
	if not is_instance_valid(_viewport):
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if is_interactive_rotating or is_interactive_zooming:
		queue_redraw()
		return
	if not is_inside_tree() or _cached_render_texture == null:
		capture_high_quality()   # primera imagen (o fuera de escena): copia directa
		return
	_live_until = Time.get_ticks_msec() + int(LIVE_SETTLE * 1000.0)
	_settle_token += 1
	var tok := _settle_token
	queue_redraw()
	get_tree().create_timer(LIVE_SETTLE + 0.05).timeout.connect(func() -> void:
		if tok == _settle_token and is_inside_tree() and not editing_source:
			capture_high_quality())

func get_effect_points() -> PackedVector2Array:
	var rect := Rect2(-size * 0.5, size)
	return PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])

# ── EFECTOS DE CAPA POR SILUETA (shaders/model3d_fx.gdshader) ───────────────
# Los efectos genéricos de VectorShape trabajan con el polígono de la figura;
# en un modelo 3D eso era su RECUADRO (la sombra salía como un rectángulo).
# Aquí leen el alfa del render: sombra, contorno, sombra / resplandor
# interior, superposiciones y desenfoque siguen la figura real.
const FX_SHADER := "res://shaders/model3d_fx.gdshader"
var _fx_cis: Array[RID] = []
var _fx_mats: Array[ShaderMaterial] = []
var _cached_has_mips := false

func _active_fx() -> Array:
	var out: Array = []
	for fx in FxLight.migrate_list(effects):
		if fx is Dictionary and bool(fx.get("enabled", true)):
			out.append(fx)
	return out

static func _fx_kind(fx: Dictionary) -> String:
	return FxLight.canonical(String(fx.get("type", "")))

func _fx_needs_mips() -> bool:
	for fx in _active_fx():
		if _fx_kind(fx) in ["drop_shadow", "inner_shadow", "inner_glow", "blur", "bevel_emboss", "3d"]:
			return true
	return false

func _has_blur_fx() -> bool:
	for fx in _active_fx():
		if _fx_kind(fx) == "blur" and float(fx.get("radius", 5.0)) > 0.1:
			return true
	return false

func _fx_item(i: int, behind: bool) -> RID:
	while _fx_cis.size() <= i:
		var ci := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(ci, get_canvas_item())
		var m := ShaderMaterial.new()
		m.shader = load(FX_SHADER)
		RenderingServer.canvas_item_set_material(ci, m.get_rid())
		_fx_cis.append(ci)
		_fx_mats.append(m)
	var c := _fx_cis[i]
	RenderingServer.canvas_item_set_draw_behind_parent(c, behind)
	RenderingServer.canvas_item_clear(c)
	return c

func _free_fx_items(from: int = 0) -> void:
	while _fx_cis.size() > from:
		RenderingServer.free_rid(_fx_cis.pop_back())
		_fx_mats.pop_back()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_free_fx_items(0)

## Dibuja todos los efectos (detrás: sombras y contorno; delante: el resto).
## Usa la imagen en caché (con mipmaps); mientras se orbita, la viva.
func _draw_model_fx(rect: Rect2, tex: Texture2D) -> void:
	var list := _active_fx()
	if list.is_empty() or tex == null:
		_free_fx_items(0)
		return
	if _fx_needs_mips() and not _cached_has_mips and not _is_live() and not _is_capturing:
		capture_high_quality.call_deferred()   # rehacer la copia con mipmaps
	var used := 0
	var tsize := Vector2(tex.get_width(), tex.get_height())
	for fx in list:
		var kind := _fx_kind(fx)
		var mode := -1
		var behind := false
		var margin := 0.0
		match kind:
			"drop_shadow":
				mode = 0; behind = true
				margin = float(fx.get("blur", 6.0)) * 1.6 + absf(float(fx.get("spread", 0.0))) + 4.0
			"outline":
				mode = 1; behind = true
				margin = float(fx.get("width", 2.0)) + 4.0
			"inner_shadow": mode = 2
			"inner_glow": mode = 3
			"color_overlay": mode = 4
			"gradient_overlay": mode = 5
			"blur":
				mode = 6
				margin = float(fx.get("radius", 5.0)) * 1.6 + 4.0
			"bevel_emboss", "3d":
				mode = 7
			"extrusion":
				mode = 8; behind = true
				margin = absf(float(fx.get("depth", 12.0))) + 4.0
		if mode < 0:
			continue
		var off := Vector2(float(fx.get("offset_x", 0.0)), float(fx.get("offset_y", 0.0))) if mode in [0, 2] else Vector2.ZERO
		var quad := rect.grow(margin)
		quad.position += off if mode == 0 else Vector2.ZERO
		var ci := _fx_item(used, behind)
		var m := _fx_mats[used]
		used += 1
		var col := _parse_fx_color(fx.get("color", null), Color(0, 0, 0, 0.4) if mode in [0, 2] else Color.WHITE)
		var blur := float(fx.get("blur", 6.0))
		if mode == 3:
			blur = float(fx.get("radius", 8.0))
		elif mode == 6:
			blur = float(fx.get("radius", 5.0))
		var spread := float(fx.get("spread", 0.0))
		m.set_shader_parameter("u_tex", tex)
		m.set_shader_parameter("u_mode", mode)
		m.set_shader_parameter("u_quad_pos", quad.position)
		m.set_shader_parameter("u_quad_size", quad.size)
		m.set_shader_parameter("u_rect_pos", rect.position)
		m.set_shader_parameter("u_rect_size", rect.size)
		m.set_shader_parameter("u_tex_size", tsize)
		m.set_shader_parameter("u_offset", off)
		m.set_shader_parameter("u_blur", maxf(0.0, blur))
		m.set_shader_parameter("u_spread", clampf(spread / maxf(blur * 1.5, 1.0), 0.0, 0.95))
		m.set_shader_parameter("u_width", maxf(0.0, float(fx.get("width", 2.0))))
		m.set_shader_parameter("u_color", col)
		m.set_shader_parameter("u_opacity", clampf(float(fx.get("opacity", 1.0)), 0.0, 1.0))
		if mode == 5:
			m.set_shader_parameter("u_grad", load("res://script_gdscript/text/text_fx.gd")._gradient_texture(fx))
		elif mode == 7:
			_set_light_params(m, fx, kind)
		elif mode == 8:
			var ang := deg_to_rad(float(fx.get("angle", 45.0)))
			m.set_shader_parameter("u_dir", Vector2(cos(ang), sin(ang)))
			m.set_shader_parameter("u_len", maxf(0.0, float(fx.get("depth", 12.0))))
			m.set_shader_parameter("u_dark", clampf(float(fx.get("shadow", 60.0)) / 100.0, 0.0, 1.0))
		RenderingServer.canvas_item_add_rect(ci, quad, Color.WHITE)
	_free_fx_items(used)

## Bisel y relieve (Photoshop) / 3D (Affinity) sobre la silueta: luz por
## acimut y elevación, colores y opacidades de brillo y sombra.
func _set_light_params(m: ShaderMaterial, fx: Dictionary, kind: String) -> void:
	var az := deg_to_rad(float(fx.get("azimuth", 120.0 if kind == "bevel_emboss" else 135.0)))
	var el := deg_to_rad(clampf(float(fx.get("elevation", 30.0 if kind == "bevel_emboss" else 45.0)), 1.0, 89.0))
	m.set_shader_parameter("u_light", Vector3(cos(az) * cos(el), -sin(az) * cos(el), sin(el)))
	if kind == "bevel_emboss":
		var up := bool(fx.get("up", true))
		m.set_shader_parameter("u_blur", maxf(1.0, float(fx.get("size", 10.0))))
		m.set_shader_parameter("u_relief", (1.0 if up else -1.0) * maxf(0.1, float(fx.get("depth", 100.0)) / 25.0))
		m.set_shader_parameter("u_hcolor", _parse_fx_color(fx.get("highlight_color", null), Color.WHITE))
		m.set_shader_parameter("u_scolor", _parse_fx_color(fx.get("shadow_color", null), Color.BLACK))
		m.set_shader_parameter("u_hop", clampf(float(fx.get("highlight_opacity", 75.0)) / 100.0, 0.0, 1.0))
		m.set_shader_parameter("u_sop", clampf(float(fx.get("shadow_opacity", 75.0)) / 100.0, 0.0, 1.0))
	else:
		var sunk := bool(fx.get("sunken", false))
		var op := clampf(float(fx.get("opacity", 100.0)) / 100.0, 0.0, 1.0)
		m.set_shader_parameter("u_blur", maxf(1.0, float(fx.get("radius", 20.0))))
		m.set_shader_parameter("u_relief", (-1.0 if sunk else 1.0) * maxf(0.1, float(fx.get("relief", 20.0)) / 5.0))
		m.set_shader_parameter("u_hcolor", _parse_fx_color(fx.get("specular_color", null), Color.WHITE))
		m.set_shader_parameter("u_scolor", Color(0, 0, 0, 1))
		m.set_shader_parameter("u_hop", op * clampf(float(fx.get("specular", 47.0)) / 100.0 + 0.3, 0.0, 1.0))
		m.set_shader_parameter("u_sop", op * clampf(float(fx.get("diffuse", 100.0)) / 100.0 * 0.7, 0.0, 1.0))

var _geom_sig := 0

## Efectos de forma o patrón del objeto cambiados (panel Efectos / Patrones):
## se rehace la malla (después del dibujo, nunca dentro).
func _check_geom_sig() -> void:
	if not (is_extruded() or is_primitive()):
		return
	var P = load("res://script_gdscript/shapes/patterns.gd")
	var pf: Dictionary = P.fill_of(self)
	var rev := int(P.get_def(String(pf.get("id", ""))).get("rev", 0)) if not pf.is_empty() else 0
	var sig := hash([load("res://script_gdscript/shapes/path_fx.gd").active(effects), pf, rev])
	if _geom_sig == 0:
		_geom_sig = hash([[], {}, 0])
	if sig != _geom_sig:
		_geom_sig = sig
		_rebuild_extrude.call_deferred()

func _draw() -> void:
	var rect := Rect2(-size * 0.5, size)
	_check_geom_sig()
	# el desenfoque sustituye al dibujo normal (lo pinta su capa de efecto)
	var blurred := _has_blur_fx() and _cached_render_texture != null and not _is_live()

	if blurred:
		pass
	elif _is_live():
		if is_instance_valid(_viewport):
			var tex: Texture2D = _viewport.get_texture()
			if tex:
				_draw_base(tex, rect)
			elif _cached_render_texture:
				_draw_base(_cached_render_texture, rect)
		_start_live_ticks()
	elif _cached_render_texture:
		_draw_base(_cached_render_texture, rect)
	elif is_instance_valid(_viewport):
		var tex: Texture2D = _viewport.get_texture()
		if tex:
			_draw_base(tex, rect)
	if not blurred and _detail_active():
		# la parte visible, nítida (ver _detail_update)
		draw_texture_rect(_detail_vp.get_texture(), _detail_rect, false)

	if is_3d_editing:
		# Indicador visual de modo 3D activo (borde punteado / cian y etiqueta de modo)
		var accent := Color(0.15, 0.65, 1.0, 0.95)
		draw_rect(rect, accent, false, 2.0)
		var font := ThemeDB.fallback_font
		var banner_bg := Rect2(rect.position, Vector2(rect.size.x, 20.0))
		draw_rect(banner_bg, Color(0.08, 0.12, 0.18, 0.85), true)
		var hint := "Arrastrar: orbitar · Sol: luz · Mayús: desplazar · Rueda: zoom · 1 3 7 5 · F · Esc"
		if rect.size.x < 330.0:
			hint = "Orbitar · Mayús desplazar · Alt luz · Esc"
		if is_mannequin():
			hint = "Arrastra manos y pies · clic en un punto: anillos de giro · fondo: orbitar · Esc"
			if rect.size.x < 400.0:
				hint = "Puntos: posar · fondo: orbitar · Esc"
		hint = tr(hint)
		draw_string(font, rect.position + Vector2(6, 14), hint, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 10, Color.WHITE)
		_draw_gizmo()
		_draw_light_gizmo()
		if is_mannequin():
			pose_gizmo().draw(self)

	_draw_model_fx(rect, _cached_render_texture if _cached_render_texture else (_viewport.get_texture() if is_instance_valid(_viewport) else null))

func get_state() -> Dictionary:
	var s := super.get_state()
	s["size"] = size
	s["model_path"] = model_path
	s["model_rotation"] = model_rotation
	s["camera_distance"] = camera_distance
	s["camera_fov"] = camera_fov
	s["light_energy"] = light_energy
	s["light_rotation"] = light_rotation
	s["view_yaw"] = view_yaw
	s["view_pitch"] = view_pitch
	s["view_target"] = view_target
	s["camera_ortho"] = camera_ortho
	s["light_preset"] = light_preset
	s["model_shadows"] = model_shadows
	s["light_color"] = light_color
	s["ambient_energy"] = ambient_energy
	s["shadow_softness"] = shadow_softness
	s["extrude_depth"] = extrude_depth
	s["extrude_bevel"] = extrude_bevel
	s["extrude_material"] = extrude_material
	s["mode3d"] = mode3d
	s["revolve_angle"] = revolve_angle
	s["revolve_axis"] = revolve_axis
	s["revolve_sides"] = revolve_sides
	s["bevel_shape"] = bevel_shape
	s["ground_shadow"] = ground_shadow
	s["ground_shadow_strength"] = ground_shadow_strength
	s["prim_kind"] = prim_kind
	s["prim_color"] = prim_color
	return s
