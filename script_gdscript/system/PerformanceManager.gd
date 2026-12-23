extends Node

enum DeviceClass { POTATO, LOW, BALANCED, HIGH, ULTRA }
enum RendererAPI { VULKAN_FORWARD_PLUS, VULKAN_MOBILE, GL_COMPATIBILITY, UNKNOWN }
enum DeviceType { DESKTOP, LAPTOP, TABLET, PHONE, UNKNOWN }

const PRESET_NAMES: Dictionary = {
	DeviceClass.POTATO: "potato",
	DeviceClass.LOW: "low",
	DeviceClass.BALANCED: "balanced",
	DeviceClass.HIGH: "high",
	DeviceClass.ULTRA: "ultra",
}

const TIER_SCORE: Dictionary = {
	DeviceClass.POTATO: 0,
	DeviceClass.LOW: 1,
	DeviceClass.BALANCED: 2,
	DeviceClass.HIGH: 3,
	DeviceClass.ULTRA: 4,
}

## Fuente única de verdad para el target_fps de cada tier — la usan tanto
## _apply_hardware_profile() (perfil activo) como _adaptive_tick() (para mirar
## el target de la tier SIGUIENTE antes de subir, ver _stage_up()/§1.10).
## Un editor 2D no gana NADA por encima de la frecuencia del monitor (60 Hz
## típico): pasar de 60 a 144 solo quema GPU/batería sin que se note. El
## objetivo activo se queda en 60 para todos salvo hardware flojo (30). Cuando
## no tocas nada durante IDLE_DELAY_MS baja a IDLE_FPS (ver más abajo).
const TARGET_FPS_BY_TIER: Dictionary = {
	DeviceClass.POTATO: 30,
	DeviceClass.LOW: 30,
	DeviceClass.BALANCED: 60,
	DeviceClass.HIGH: 60,
	DeviceClass.ULTRA: 60,
}

## Umbral mínimo (como fracción del target_fps de la tier SIGUIENTE) para
## considerar seguro subir de tier — más exigente que el 0.95 usado contra
## el target de la tier actual, precisamente para no subir a una tier cuyo
## objetivo no se vaya a sostener y tener que bajar de inmediato otra vez.
const _STAGE_UP_NEXT_TIER_RATIO: float = 0.8

# ── Estado detectado ─────────────────────────────────────────────────
var device_class: int = DeviceClass.BALANCED
var device_type: int = DeviceType.UNKNOWN
var renderer_api: int = RendererAPI.UNKNOWN

var gpu_name: String = ""
var gpu_driver: String = ""
var gpu_vram_mb: int = 0
var cpu_count: int = 0
var cpu_name: String = ""
var ram_mb: int = 0
var is_battery_powered: bool = false
var is_mobile: bool = false

# ── Preset activo ────────────────────────────────────────────────────
var quality_preset: String = "balanced"
var target_fps: int = 60
# Por defecto DESACTIVADO desde el 19/08/2026, a petición explícita del
# usuario: se clasifica el hardware una vez al arrancar (_classify_device())
# y esa tier se queda fija — sin bajadas/subidas automáticas por FPS después.
# Reactivar con set_adaptive_quality(true) si en el futuro se quiere que
# vuelva a autoajustarse en caliente (ver §1.9/§1.10 para el porqué de los
# arreglos de ese sistema antes de reactivarlo).
var adaptive_quality: bool = false
var show_overlay: bool = false

# ── Render bajo demanda (idle throttling) ────────────────────────────
## Un editor vectorial está QUIETO la mayor parte del tiempo. Renderizar el
## lienzo estático a 60-144 FPS quema GPU/CPU/batería para nada y, en portátiles
## que hacen throttle térmico, deja menos margen para cuando SÍ interactúas
## (pan, zoom, arrastre). Cuando no hay input durante IDLE_DELAY_MS bajamos a
## IDLE_FPS; al primer evento de entrada se restaura target_fps al instante.
## Nada se congela (a diferencia de OS.low_processor_usage_mode): solo baja el
## refresco mientras nadie mira ni toca.
@export var idle_render_enabled: bool = true
const IDLE_FPS: int = 30
## Reposo profundo: si en reposo no se ha dibujado nada durante
## DEEP_IDLE_AFTER_MS, el bucle baja a DEEP_IDLE_FPS (≈1 % de CPU en vez de
## ≈2 %). En cuanto algo vuelve a dibujarse (animación por código, progreso)
## sube otra vez a IDLE_FPS; la primera entrada vuelve al ritmo normal.
const DEEP_IDLE_FPS: int = 10
const DEEP_IDLE_AFTER_MS: int = 1500
var _idle_drawn: int = -1
var _idle_quiet_since: int = 0
const IDLE_DELAY_MS: int = 3000
const STARTUP_GRACE_PERIOD_MS: int = 5000
var _boot_time_ms: int = 0
var _last_activity_ms: int = 0
var _is_idle: bool = false

# ── Escalado dinámico ────────────────────────────────────────────────
var resolution_scale: float = 1.0
var texture_quality: int = 0
var shadow_atlas_size: int = 2048
var max_particles: int = 500

var _fps_history: Array[float] = []
var _frame_time_history: Array[float] = []
var _overlay_label: Label = null
var _stats_timer: Timer = null
var _adapt_timer: Timer = null

# Enfriamiento tras cambiar de tier: sin esto, _adaptive_tick() rebotaba sin
# parar entre dos tiers cada 5s (p.ej. ultra→high→ultra→high...) porque el
# ratio avg_fps/target_fps se reevaluaba con un historial que todavía
# mezclaba muestras de antes y después del cambio — encontrado el 19/08/2026
# al verificar el arreglo de target_fps congelado (ver _stage_down/_stage_up).
const _STAGE_COOLDOWN_MS: int = 10000
var _last_stage_change_ms: int = 0

# ── Modo ligero (equipos antiguos) ───────────────────────────────────
## Preferencia del usuario: "auto" (según el equipo), "light" o "normal".
## Se guarda en user://performance.cfg.
const PREFS_PATH := "user://performance.cfg"
var quality_choice: String = "auto"
## true en equipos flojos (o si el usuario lo pide): 30 FPS, sin suavizado
## de bordes, sombras de luz con menos copias y, MIENTRAS arrastras o haces
## zoom, los filtros se quitan (vuelven al soltar).
var light_mode: bool = false
## Interacción en curso (arrastre / rueda / gesto) en modo ligero.
var interacting: bool = false
var _interact_until := 0
const INTERACT_RELEASE_MS: int = 250
## GPU por software o muy antigua (detectada al arrancar).
var software_gpu: bool = false
var old_gpu: bool = false

signal light_mode_changed(enabled: bool)
signal interaction_changed(active: bool)

# Señales
signal quality_changed(preset: String)
signal device_classified(device_class: int, device_type: int)
signal performance_degraded(reason: String, value: float)

func _ready() -> void:
	_boot_time_ms = Time.get_ticks_msec()
	_detect_everything()
	_load_prefs()
	_classify_device()
	_update_light_mode()
	_apply_hardware_profile()
	_setup_timers()
	_apply_quality_settings()
	_last_activity_ms = Time.get_ticks_msec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)   # también suelta el modo de arrastre rápido
	_conectar_actividad()

## Señales del editor que cuentan como actividad aunque no haya input del ratón
## (crear/mover/borrar figuras por código, deshacer, importar, efectos…).
func _conectar_actividad() -> void:
	if not has_node("/root/GlobalEvents"):
		return
	var ge := get_node("/root/GlobalEvents")
	for s in ["object_created", "object_deleted", "object_transformed",
			"object_style_changed", "layer_created", "artboard_created",
			"artboard_moved", "artboard_resized", "data_undo_performed",
			"import_finished", "effect_applied", "filter_applied",
			"vectorization_progress", "renderer_changed"]:
		if ge.has_signal(s) and not ge.is_connected(s, mark_activity):
			ge.connect(s, mark_activity)

# ── Baja latencia al ARRASTRAR (como Inkscape) ───────────────────────
## Con el botón pulsado (mover, grosor, dibujar…) se quita el tope de FPS del
## limitador (que sumaba retraso encima de la vsync); la vsync sigue. Al
## soltar vuelve todo como estaba.
@export var low_latency_drag: bool = true
const DRAG_FPS: int = 240
const DRAG_RELEASE_MS: int = 250
var _drag_fast := false
var _drag_prev_vsync := -1
var _drag_prev_fps := 0
var _drag_release_at := 0

func _enter_drag_fast() -> void:
	if _drag_fast or not low_latency_drag:
		return
	_drag_fast = true
	_drag_prev_fps = Engine.max_fps
	# La VSYNC se queda: sin ella (XWayland + NVIDIA) el compositor de KDE se
	# saturaba a 240 FPS y TODO el escritorio iba a tirones. Solo se quita el
	# tope de FPS, que sumaba retraso encima de la vsync.
	_drag_prev_vsync = -1
	if _drag_prev_fps != 0:
		Engine.max_fps = 0 if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else DRAG_FPS

func _exit_drag_fast() -> void:
	if not _drag_fast:
		return
	_drag_fast = false
	if _drag_prev_vsync != DisplayServer.VSYNC_DISABLED and _drag_prev_vsync >= 0:
		DisplayServer.window_set_vsync_mode(_drag_prev_vsync)
	if _drag_prev_fps != 0 and (Engine.max_fps == DRAG_FPS or Engine.max_fps == 0):
		Engine.max_fps = _drag_prev_fps
	_drag_release_at = 0

## ¿Arrastre en curso? (pruebas)
func is_drag_fast() -> bool:
	return _drag_fast

## Cualquier entrada = actividad → volver a FPS pleno al instante.
func _input(event: InputEvent) -> void:
	_last_activity_ms = Time.get_ticks_msec()
	if _is_idle:
		_is_idle = false
		Engine.max_fps = target_fps
		OS.low_processor_usage_mode = false
		_freeze_cameras(false)
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			_drag_release_at = 0
			_enter_drag_fast()
		elif not event.pressed and _drag_fast:
			_drag_release_at = Time.get_ticks_msec() + DRAG_RELEASE_MS
	elif event is InputEventMouseMotion and event.button_mask != 0:
		_drag_release_at = 0
		_enter_drag_fast()
	if light_mode:
		var busy: bool = (event is InputEventMouseMotion and event.button_mask != 0) \
			or (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]) \
			or event is InputEventPanGesture or event is InputEventMagnifyGesture \
			or (event is InputEventScreenDrag)
		if busy:
			begin_interaction()

## Además del input, ciertas señales del editor cuentan como actividad
## (crear/mover/borrar figuras, cambiar de herramienta, deshacer…): así una
## animación disparada por código no se ve a 10 FPS.
## Admite (e ignora) los argumentos de las señales que lo llaman
## (import_finished(path), vectorization_progress(…)…).
func mark_activity(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	_last_activity_ms = Time.get_ticks_msec()
	if _is_idle:
		_is_idle = false
		Engine.max_fps = target_fps
		OS.low_processor_usage_mode = false
		_freeze_cameras(false)

func _process(_delta: float) -> void:
	if _drag_fast and _drag_release_at > 0 and Time.get_ticks_msec() >= _drag_release_at:
		_exit_drag_fast()
	if interacting and Time.get_ticks_msec() >= _interact_until \
			and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_set_interacting(false)
	if _is_idle:
		_deep_idle_tick()
		return
	if not idle_render_enabled:
		return
	var now := Time.get_ticks_msec()
	# Período de gracia inicial para permitir arranque y transición fluidos
	if now - _boot_time_ms < STARTUP_GRACE_PERIOD_MS:
		return
	if now - _last_activity_ms > IDLE_DELAY_MS:
		_is_idle = true
		Engine.max_fps = IDLE_FPS
		_idle_drawn = -1
		# Quieto: solo se redibuja si algo cambia (antes, 30 fps de todo el
		# lienzo sin parar: ~40 % de un núcleo en reposo y ~70 % con 500 000
		# figuras). Lo que se mueva por código pide su repintado igual, y la
		# primera entrada (o mark_activity) vuelve al ritmo normal.
		OS.low_processor_usage_mode = true
		_freeze_cameras(true)

func _deep_idle_tick() -> void:
	var now := Time.get_ticks_msec()
	var drawn := Engine.get_frames_drawn()
	if drawn != _idle_drawn:
		_idle_drawn = drawn
		_idle_quiet_since = now
		if Engine.max_fps == DEEP_IDLE_FPS:
			Engine.max_fps = IDLE_FPS
	elif Engine.max_fps == IDLE_FPS and now - _idle_quiet_since > DEEP_IDLE_AFTER_MS:
		Engine.max_fps = DEEP_IDLE_FPS
		_trim_memory()

## Al entrar en reposo profundo se devuelve al sistema la memoria ya liberada
## (~80 MB tras arrancar). Nunca mientras se trabaja, y como mucho una vez
## cada TRIM_EVERY_MS.
const TRIM_EVERY_MS: int = 60000
var _last_trim_ms: int = -TRIM_EVERY_MS
var last_trim_cost_ms: float = -1.0

func _trim_memory() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_trim_ms < TRIM_EVERY_MS:
		return
	_last_trim_ms = now
	var io: Object = load("res://script_gdscript/system/native_io.gd").native()
	if io and io.has_method("trim_memory"):
		var t0 := Time.get_ticks_usec()
		io.trim_memory()
		last_trim_cost_ms = (Time.get_ticks_usec() - t0) / 1000.0
		preload("res://script_gdscript/system/perf_mark.gd").mark("memoria devuelta al sistema (%.1f ms)" % last_trim_cost_ms)

func set_idle_render(enabled: bool) -> void:
	idle_render_enabled = enabled
	set_process(true)
	if not enabled and _is_idle:
		_is_idle = false
		Engine.max_fps = target_fps
		OS.low_processor_usage_mode = false
		_freeze_cameras(false)

## Cámaras 2D quietas en reposo. Godot procesa cada Camera2D en cada paso
## (aunque no se mueva) y reenvía su transformación al motor: eso cuenta como
## cambio y obligaba a redibujar todo 30 veces por segundo sin tocar nada.
## Sin ese proceso, mover o hacer zoom por código se sigue aplicando al
## instante (Camera2D lo hace al cambiar su posición o su zoom); el suavizado
## y los márgenes de arrastre vuelven con la primera entrada.
var _frozen_cameras: Array = []

func _freeze_cameras(freeze: bool) -> void:
	if freeze:
		_frozen_cameras.clear()
		if not is_inside_tree():
			return
		for c in get_tree().root.find_children("*", "Camera2D", true, false):
			var cam := c as Camera2D
			if cam.position_smoothing_enabled or cam.rotation_smoothing_enabled:
				continue
			_frozen_cameras.append([cam, cam.is_processing_internal(), cam.is_physics_processing_internal()])
			cam.set_process_internal(false)
			cam.set_physics_process_internal(false)
	else:
		for entry in _frozen_cameras:
			var cam2 = entry[0]
			if is_instance_valid(cam2):
				cam2.set_process_internal(entry[1])
				cam2.set_physics_process_internal(entry[2])
		_frozen_cameras.clear()

func _detect_everything() -> void:
	_detect_renderer()
	_detect_gpu()
	_detect_cpu_and_ram()
	_detect_device_type()

func _detect_renderer() -> void:
	# El método REAL en uso (si Vulkan falla, Godot pasa solo a OpenGL y la
	# opción del proyecto ya no dice la verdad).
	var method = RenderingServer.get_current_rendering_method()
	if String(method) == "":
		method = ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")
	match method:
		"forward_plus":
			renderer_api = RendererAPI.VULKAN_FORWARD_PLUS
		"mobile":
			renderer_api = RendererAPI.VULKAN_MOBILE
		"gl_compatibility":
			renderer_api = RendererAPI.GL_COMPATIBILITY
		_:
			renderer_api = RendererAPI.UNKNOWN

	if OS.has_feature("mobile"):
		renderer_api = RendererAPI.VULKAN_MOBILE

	# (el controlador se consulta SOLO cuando se pide el texto informativo:
	# en Linux nativo OS.get_video_adapter_driver_info lanza programas
	# externos y costaba ~750 ms en cada arranque)

## Controlador gráfico (se calcula la primera vez que se pide).
func driver_info() -> String:
	if gpu_driver == "":
		var driver_arr = OS.get_video_adapter_driver_info()
		if driver_arr is Array:
			gpu_driver = "%s" % driver_arr[0] if driver_arr.size() >= 1 else ""
			if driver_arr.size() >= 2:
				gpu_driver += " %s" % driver_arr[1]
		else:
			gpu_driver = str(driver_arr) if driver_arr else "unknown"
		if gpu_driver.strip_edges() == "":
			gpu_driver = "unknown"
	return gpu_driver

func _detect_gpu() -> void:
	gpu_name = RenderingServer.get_video_adapter_name()
	software_gpu = is_software_gpu(gpu_name)
	old_gpu = is_old_gpu(gpu_name)

## Gráficos por software (sin tarjeta o sin controlador): lentísimos.
static func is_software_gpu(n: String) -> bool:
	var g := n.to_lower()
	for k in ["llvmpipe", "softpipe", "lavapipe", "swiftshader", "software rasterizer", "microsoft basic render", "gdi generic"]:
		if k in g:
			return true
	return false

## Gráficas integradas o dedicadas antiguas (anteriores a ~2016).
static func is_old_gpu(n: String) -> bool:
	# Solo las de poca potencia de relleno: Intel HD de 2.ª a 5.ª generación
	# (2011-2015) o sin número (Atom/Celeron), GMA, Radeon HD 4000-6000 y R5
	# de APU, GeForce 8/9 y GT 610-740, móviles muy viejos. Una Intel HD 520
	# o posterior va bien y NO entra.
	var g := n.to_lower()
	var re := RegEx.create_from_string("hd graphics( [2-5][0-9]{3}\\b|\\s*$|\\s*\\(| family)")
	if re.search(g) != null:
		return true
	for k in ["gma", "radeon hd 4", "radeon hd 5", "radeon hd 6", "radeon r5", "geforce 8", "geforce 9", "gt 6", "gt 7", "mali-4", "adreno (tm) 3", "(snb", "(ivb", "(hsw", "(byt", "(bdw gt1", "pineview", "ironlake"]:
		if k in g:
			return true
	return false

func _detect_cpu_and_ram() -> void:
	cpu_count = OS.get_processor_count()
	var mem_info := OS.get_memory_info()
	if mem_info.has("physical") and mem_info["physical"] > 0:
		ram_mb = int(mem_info["physical"] / 1048576)
	else:
		ram_mb = _estimate_ram_from_os()

func _estimate_ram_from_os() -> int:
	if OS.has_feature("windows"):
		return 2048
	elif OS.has_feature("android"):
		return 2048
	elif OS.has_feature("linux") or OS.has_feature("macos"):
		return 4096
	return 2048

func _detect_device_type() -> void:
	is_mobile = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	is_battery_powered = is_mobile

	if OS.has_feature("android") or OS.has_feature("ios"):
		var is_tablet = _is_tablet_size()
		device_type = DeviceType.TABLET if is_tablet else DeviceType.PHONE
	elif OS.has_feature("windows") or OS.has_feature("linux") or OS.has_feature("macos"):
		device_type = DeviceType.DESKTOP
	else:
		device_type = DeviceType.UNKNOWN

func _is_tablet_size() -> bool:
	var screen = DisplayServer.screen_get_size()
	var diag = Vector2(screen.x, screen.y).length() / DisplayServer.screen_get_dpi()
	return diag > 7.0

func _classify_device() -> void:
	var score := 0.0

	var gpu_lower = gpu_name.to_lower()
	if gpu_lower.is_empty():
		score += 0
	elif "gtx 10" in gpu_lower or "gtx 16" in gpu_lower or "rx 5" in gpu_lower or "uhd" in gpu_lower or "hd gra" in gpu_lower:
		score += 1
	elif "gtx 20" in gpu_lower or "rtx 20" in gpu_lower or "rx 6" in gpu_lower or "vega" in gpu_lower or "iris xe" in gpu_lower:
		score += 2
	elif "rtx 30" in gpu_lower or "rx 7" in gpu_lower or "arc" in gpu_lower or "m1" in gpu_lower:
		score += 3
	elif "rtx 40" in gpu_lower or "rx 9" in gpu_lower or "m2" in gpu_lower or "m3" in gpu_lower or "m4" in gpu_lower:
		score += 4
	else:
		score += 1

	if cpu_count <= 2:
		score -= 0.5
	elif cpu_count <= 4:
		pass
	elif cpu_count <= 8:
		score += 0.5
	else:
		score += 1

	if ram_mb < 2048:
		score -= 1
	elif ram_mb < 4096:
		score -= 0.5
	elif ram_mb < 8192:
		pass
	else:
		score += 0.5

	if is_mobile:
		score -= 0.5

	score = clamp(score, 0, 4)
	if old_gpu:
		score = minf(score, 1.0)
	if software_gpu:
		score = 0.0
	var dc = roundi(score)
	if dc <= 0:
		device_class = DeviceClass.POTATO
	elif dc == 1:
		device_class = DeviceClass.LOW
	elif dc == 2:
		device_class = DeviceClass.BALANCED
	elif dc == 3:
		device_class = DeviceClass.HIGH
	else:
		device_class = DeviceClass.ULTRA

	quality_preset = PRESET_NAMES[device_class]
	print("Vectopen classified: %s (gpu=%s cpu=%d ram=%dMB mobile=%s)" % [
		quality_preset, gpu_name, cpu_count, ram_mb, is_mobile])

	device_classified.emit(device_class, device_type)

func _apply_hardware_profile() -> void:
	target_fps = TARGET_FPS_BY_TIER.get(device_class, 60)
	match device_class:
		DeviceClass.POTATO:
			resolution_scale = 0.5
			texture_quality = 2
			shadow_atlas_size = 512
			max_particles = 50
		DeviceClass.LOW:
			resolution_scale = 0.67
			texture_quality = 1
			shadow_atlas_size = 1024
			max_particles = 150
		DeviceClass.BALANCED:
			resolution_scale = 0.85
			texture_quality = 0
			shadow_atlas_size = 2048
			max_particles = 500
		DeviceClass.HIGH:
			resolution_scale = 1.0
			texture_quality = 0
			shadow_atlas_size = 4096
			max_particles = 2000
		DeviceClass.ULTRA:
			resolution_scale = 1.0
			texture_quality = 0
			shadow_atlas_size = 4096
			max_particles = 5000

	if is_mobile:
		target_fps = min(target_fps, 60)
		resolution_scale = min(resolution_scale, 0.85)
	if light_mode:
		target_fps = mini(target_fps, 30)

	Engine.max_fps = target_fps
	print("Profile: %s | FPS=%d | Scale=%.2f | Shadows=%d | Particles=%d" % [
		quality_preset, target_fps, resolution_scale, shadow_atlas_size, max_particles])

func _setup_timers() -> void:
	_stats_timer = Timer.new()
	_stats_timer.wait_time = 1.0
	_stats_timer.timeout.connect(_check_performance)
	add_child(_stats_timer)
	_stats_timer.start()

	_adapt_timer = Timer.new()
	_adapt_timer.wait_time = 5.0
	_adapt_timer.timeout.connect(_adaptive_tick)
	add_child(_adapt_timer)
	if adaptive_quality:
		_adapt_timer.start()

## Activa/desactiva el auto-ajuste de calidad por FPS en caliente.
## Con `enabled = false` (el valor por defecto), la tier detectada en
## _classify_device() se queda fija para siempre — es lo que se usa hoy.
func set_adaptive_quality(enabled: bool) -> void:
	adaptive_quality = enabled
	if not _adapt_timer:
		return
	if enabled:
		_adapt_timer.start()
	else:
		_adapt_timer.stop()

func _check_performance() -> void:
	var fps = Engine.get_frames_per_second()
	var frame_time = Performance.get_monitor(Performance.TIME_PROCESS)
	var memory = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576

	_fps_history.push_back(fps)
	if _fps_history.size() > 60:
		_fps_history.pop_front()
	_frame_time_history.push_back(frame_time)
	if _frame_time_history.size() > 60:
		_frame_time_history.pop_front()

	if memory > (ram_mb * 0.7) and ram_mb > 0:
		performance_degraded.emit("high_memory", memory)
		_optimize_memory()

	var avg_fps_float = _avg(_fps_history)
	var draw_calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var verts = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var objs = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	_update_overlay(avg_fps_float, _avg(_frame_time_history), memory, draw_calls, verts, objs)

func _avg(arr: Array[float]) -> float:
	if arr.is_empty():
		return 0.0
	var s: float = 0.0
	for v in arr:
		s += v
	return s / arr.size()

func _adaptive_tick() -> void:
	if not adaptive_quality:
		return
	if Time.get_ticks_msec() - _last_stage_change_ms < _STAGE_COOLDOWN_MS:
		return
	var avg_fps = _avg(_fps_history)
	if avg_fps <= 0:
		return
	var ratio = avg_fps / target_fps
	var tier = TIER_SCORE.get(device_class, 2)

	if ratio < 0.5 and tier > TIER_SCORE[DeviceClass.POTATO]:
		_stage_down()
	elif ratio < 0.7 and tier > TIER_SCORE[DeviceClass.LOW]:
		_stage_down()
	elif ratio > 0.95 and tier < TIER_SCORE[DeviceClass.ULTRA]:
		# No basta con cumplir de sobra el target de la tier ACTUAL (más fácil) —
		# hay que comprobar que el FPS real también aguantaría el target más
		# exigente de la tier SIGUIENTE, o subimos solo para tener que volver
		# a bajar en el próximo tick tras el enfriamiento. Encontrado el
		# 19/08/2026 como causa de la oscilación residual "ultra ↔ high" del §1.9.
		var next_tier_target: int = TARGET_FPS_BY_TIER.get(device_class + 1, target_fps)
		if avg_fps / float(next_tier_target) > _STAGE_UP_NEXT_TIER_RATIO:
			_stage_up()

func _stage_down() -> void:
	var t = TIER_SCORE.get(device_class, 2)
	if t <= TIER_SCORE[DeviceClass.POTATO]:
		_lower_resolution_scale()
		return
	device_class = t - 1
	quality_preset = PRESET_NAMES[device_class]
	# Re-sincroniza target_fps (y el resto del perfil) al de la nueva tier más
	# baja. Sin esto, target_fps se quedaba congelado en el valor de la tier
	# inicial (p.ej. 144 en "ultra") para siempre, así que el ratio avg_fps/
	# target_fps de _adaptive_tick() nunca mejoraba tras bajar de tier y el
	# sistema seguía degradando en cascada hasta "potato" aunque el hardware
	# fuera capaz de más — encontrado el 19/08/2026 viendo el log real bajar
	# de ultra a potato en ~20s en una RTX 3060.
	_apply_hardware_profile()
	resolution_scale = max(resolution_scale * 0.85, 0.35)
	_apply_quality_settings()
	_reset_adaptive_measurement_window()
	quality_changed.emit(quality_preset)
	performance_degraded.emit("downscaled", float(device_class))
	print("Vectopen stepped DOWN to: %s (scale=%.2f)" % [quality_preset, resolution_scale])

func _stage_up() -> void:
	var t = TIER_SCORE.get(device_class, 2)
	if t >= TIER_SCORE[DeviceClass.ULTRA]:
		return
	device_class = t + 1
	quality_preset = PRESET_NAMES[device_class]
	# Mismo motivo que en _stage_down(): re-sincroniza target_fps a la nueva
	# tier antes de reajustar resolution_scale sobre esa base.
	_apply_hardware_profile()
	resolution_scale = min(resolution_scale * 1.1, 1.0)
	_apply_quality_settings()
	_reset_adaptive_measurement_window()
	quality_changed.emit(quality_preset)
	print("Vectopen stepped UP to: %s" % quality_preset)

## Llamado tras cualquier cambio de tier — arranca el enfriamiento
## (_STAGE_COOLDOWN_MS) y descarta las muestras de FPS de la tier anterior,
## para que la siguiente decisión de _adaptive_tick() se base solo en el
## rendimiento real ya con el nuevo target_fps aplicado.
func _reset_adaptive_measurement_window() -> void:
	_last_stage_change_ms = Time.get_ticks_msec()
	_fps_history.clear()
	_frame_time_history.clear()

func _lower_resolution_scale() -> void:
	resolution_scale = max(resolution_scale * 0.75, 0.25)
	print("Vectopen lowered resolution scale to: %.2f" % resolution_scale)

func _optimize_memory() -> void:
	performance_degraded.emit("memory_optimized", 0.0)
	if has_node("/root/GlobalEvents"):
		GlobalEvents.memory_pressure_high.emit(float(ram_mb))

func _apply_quality_settings() -> void:
	if not is_inside_tree():
		return
	var vr = get_viewport().get_viewport_rid()
	var _msaa_ok := renderer_api != RendererAPI.GL_COMPATIBILITY

	# MSAA 2D en Godot fuerza todo el pase 2D a un render target multisample: es
	# CARO (fill-rate) y con arte vectorial plano el salto de 2X->4X->8X es casi
	# imperceptible. Para un editor 2D con miles de figuras, 2X es el punto
	# dulce; 4X/8X solo hundían el pan en GPUs modestas sin ganancia visible.
	if _msaa_ok and not light_mode:
		match quality_preset:
			"potato", "low":
				RenderingServer.viewport_set_msaa_2d(vr, RenderingServer.VIEWPORT_MSAA_DISABLED)
			_:
				RenderingServer.viewport_set_msaa_2d(vr, RenderingServer.VIEWPORT_MSAA_2X)
	else:
		RenderingServer.viewport_set_msaa_2d(vr, RenderingServer.VIEWPORT_MSAA_DISABLED)

	match quality_preset:
		"potato":
			RenderingServer.viewport_set_screen_space_aa(vr, RenderingServer.VIEWPORT_SCREEN_SPACE_AA_DISABLED)
			RenderingServer.viewport_set_scaling_3d_scale(vr, 0.5)
			RenderingServer.directional_shadow_atlas_set_size(512, false)
		"low":
			RenderingServer.viewport_set_screen_space_aa(vr, RenderingServer.VIEWPORT_SCREEN_SPACE_AA_DISABLED)
			RenderingServer.viewport_set_scaling_3d_scale(vr, 0.67)
			RenderingServer.directional_shadow_atlas_set_size(1024, false)
		"balanced":
			RenderingServer.viewport_set_screen_space_aa(vr, RenderingServer.VIEWPORT_SCREEN_SPACE_AA_FXAA)
			RenderingServer.viewport_set_scaling_3d_scale(vr, 0.85)
			RenderingServer.directional_shadow_atlas_set_size(2048, false)
		"high":
			RenderingServer.viewport_set_scaling_3d_scale(vr, 1.0)
			RenderingServer.directional_shadow_atlas_set_size(4096, false)
		"ultra":
			RenderingServer.viewport_set_scaling_3d_scale(vr, 1.0)
			RenderingServer.directional_shadow_atlas_set_size(4096, false)

	if is_mobile and renderer_api == RendererAPI.VULKAN_MOBILE and _msaa_ok:
		RenderingServer.viewport_set_msaa_2d(vr, RenderingServer.VIEWPORT_MSAA_DISABLED)
	if light_mode:
		RenderingServer.viewport_set_msaa_2d(vr, RenderingServer.VIEWPORT_MSAA_DISABLED)
		RenderingServer.viewport_set_screen_space_aa(vr, RenderingServer.VIEWPORT_SCREEN_SPACE_AA_DISABLED)

# ── Modo ligero ──────────────────────────────────────────────────────
func _load_prefs() -> void:
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) == OK:
		quality_choice = String(cf.get_value("perf", "quality", "auto"))
	if OS.has_environment("VECTOPEN_QUALITY"):
		quality_choice = OS.get_environment("VECTOPEN_QUALITY")
	if not quality_choice in ["auto", "light", "normal"]:
		quality_choice = "auto"

## ¿El equipo es flojo según la detección automática?
func is_low_end() -> bool:
	return device_class <= DeviceClass.LOW

func _update_light_mode() -> void:
	var on := quality_choice == "light" or (quality_choice == "auto" and is_low_end())
	if on == light_mode:
		return
	light_mode = on
	if not on:
		_set_interacting(false)
	light_mode_changed.emit(on)

## "auto", "light" o "normal" (Preferencias). Se guarda y se aplica al momento.
func set_quality_choice(choice: String) -> void:
	if not choice in ["auto", "light", "normal"]:
		return
	quality_choice = choice
	var cf := ConfigFile.new()
	cf.load(PREFS_PATH)
	cf.set_value("perf", "quality", choice)
	cf.save(PREFS_PATH)
	_update_light_mode()
	_apply_hardware_profile()
	_apply_quality_settings()
	quality_changed.emit(quality_preset)

## Avisa de que empieza una interacción (arrastre, zoom…): en modo ligero
## los filtros se quitan hasta INTERACT_RELEASE_MS después de la última.
func begin_interaction() -> void:
	if not light_mode:
		return
	_interact_until = Time.get_ticks_msec() + INTERACT_RELEASE_MS
	_set_interacting(true)

func _set_interacting(on: bool) -> void:
	if on == interacting:
		return
	interacting = on
	_FilterFx().suspended = on
	interaction_changed.emit(on)

static func _FilterFx():
	return load("res://script_gdscript/shapes/filter_fx.gd")

func set_quality(preset: String) -> void:
	quality_preset = preset
	var found = -1
	for k in PRESET_NAMES:
		if PRESET_NAMES[k] == preset:
			found = k
			break
	if found >= 0:
		device_class = found
	_apply_hardware_profile()
	_apply_quality_settings()
	quality_changed.emit(preset)

func set_resolution_scale(scale: float) -> void:
	resolution_scale = clamp(scale, 0.25, 1.0)
	if is_inside_tree():
		var vr = get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_scaling_3d_scale(vr, resolution_scale)

func get_readable_gpu_info() -> String:
	return "GPU: %s | Driver: %s" % [gpu_name, driver_info()]

func get_readable_stats() -> String:
	var fps = Engine.get_frames_per_second()
	var mem = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576
	var dc = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var verts = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	return "FPS: %d | Mem: %dMB | Draw: %d | Verts: %d" % [fps, mem, dc, verts]

func get_readable_device_report() -> String:
	return (
		"Device: %s | Class: %s\n" % [_device_type_name(), quality_preset] +
		"GPU: %s\n" % gpu_name +
		"CPU: %d cores | RAM: %dMB\n" % [cpu_count, ram_mb] +
		"Renderer: %s\n" % _renderer_name() +
		"FPS: %d (target %d) | Scale: %.0f%%\n" % [Engine.get_frames_per_second(), target_fps, resolution_scale * 100] +
		"Shadows: %d | Particles: %d" % [shadow_atlas_size, max_particles]
	)

func _device_type_name() -> String:
	match device_type:
		DeviceType.DESKTOP: return "Desktop"
		DeviceType.LAPTOP: return "Laptop"
		DeviceType.TABLET: return "Tablet"
		DeviceType.PHONE: return "Phone"
		_: return "Unknown"

func _renderer_name() -> String:
	match renderer_api:
		RendererAPI.VULKAN_FORWARD_PLUS: return "Vulkan Forward+"
		RendererAPI.VULKAN_MOBILE: return "Vulkan Mobile"
		RendererAPI.GL_COMPATIBILITY: return "OpenGL (Compat)"
		_: return "Unknown"

func toggle_overlay() -> void:
	show_overlay = not show_overlay
	if _overlay_label:
		_overlay_label.visible = show_overlay

func _setup_overlay() -> void:
	if not is_inside_tree():
		await ready
	var canvas = CanvasLayer.new()
	canvas.layer = 128
	canvas.name = "_PerformanceOverlayLayer"
	add_child(canvas)
	_overlay_label = Label.new()
	_overlay_label.name = "_PerformanceOverlay"
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_overlay_label.position = Vector2(8, 8)
	_overlay_label.add_theme_color_override("font_color", Color(0, 1, 0))
	_overlay_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_overlay_label.add_theme_constant_override("shadow_offset_x", 1)
	_overlay_label.add_theme_constant_override("shadow_offset_y", 1)
	_overlay_label.add_theme_font_size_override("font_size", 11)
	_overlay_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_overlay_label.visible = show_overlay
	canvas.add_child(_overlay_label)

func _update_overlay(avg_fps: float, avg_ft: float, mem: float, dc: float, verts: float, objs: float) -> void:
	if not _overlay_label or not show_overlay:
		return
	var color = "green" if avg_fps >= target_fps * 0.9 else ("yellow" if avg_fps >= target_fps * 0.7 else "red")
	_overlay_label.text = (
		"[color=%s]FPS: %d (avg %d)[/color]\n" % [color, Engine.get_frames_per_second(), int(avg_fps)] +
		"Frame: %.2fms\n" % (avg_ft * 1000) +
		"Mem: %d/%dMB\n" % [int(mem), ram_mb] +
		"Draw: %d | Verts: %d\n" % [int(dc), int(verts)] +
		"Objects: %d\n" % int(objs) +
		"GPU: %s\n" % gpu_name +
		"Quality: %s | Scale: %.0f%%\n" % [quality_preset, resolution_scale * 100] +
		"Device: %s | %s" % [_device_type_name(), _renderer_name()]
	)
