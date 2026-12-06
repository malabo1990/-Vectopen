# =============================================================================
# GIZMO DEL MANIQUÍ EN EL LIENZO (como Clip Studio), con ratón real:
# doble clic → modo 3D; arrastrar la mano derecha (IK: brazo entero), elegir
# la cabeza y girarla con su anillo, arrastrar el codo (apunta), deshacer,
# y que arrastrar el fondo siga orbitando. Mide el coste por movimiento.
# =============================================================================
extends SceneTree

var K
var api

func _init() -> void:
	_run.call_deferred()
	create_timer(200.0).timeout.connect(func() -> void:
		print("RESULT: TIMEOUT")
		quit(2))

func _send(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		Input.warp_mouse((ev as InputEventMouse).position)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _btn(at: Vector2, down: bool, dbl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.double_click = dbl
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	_send(e)
	await process_frame

func _move(at: Vector2, held: bool) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_send(mm)
	await process_frame

func drag(a: Vector2, b: Vector2, steps := 16) -> void:
	await _move(a, false)
	await _btn(a, true)
	for i in steps:
		await _move(a.lerp(b, float(i + 1) / steps), true)
	await _btn(b, false)
	await K.frames(4)

## punto local del modelo → pantalla
func scr(m: Node2D, local: Vector2) -> Vector2:
	return m.get_global_transform_with_canvas() * local

func _run() -> void:
	K = load("res://test/e2e/lib/campaign_kit.gd").new(self, "user://mannequin_gizmo")
	if not await K.boot("modern"):
		quit(1)
		return
	api = K.api
	var ab: Node2D = await K.artboard(Vector2(900, 700), "Pose", Color(0.96, 0.96, 0.97))
	var m = api.add_mannequin(Vector2(450, 350), "stand", 560.0)
	m.model_rotation = Vector3.ZERO
	await K.look_at(ab, 1.2)
	K.canvas.camera.position = m.global_position
	for i in 30:
		await process_frame
	var c := scr(m, Vector2.ZERO)
	await _btn(c, true)
	await _btn(c, false)
	await _btn(c, true, true)
	await _btn(c, false)
	await K.frames(6)
	K.check("doble clic → modo edición 3D", m.is_3d_editing)
	var g = m.pose_gizmo()
	var P: Dictionary = g.joint_positions()
	K.check("el gizmo ve las 17 articulaciones", P.size() == 17, str(P.size()))
	await K.shot("gizmo")
	# 1. mano derecha (IK): arrastrarla hacia arriba y afuera
	var w0: Vector2 = g.to_local2d(P["wrist_r"])
	var target := w0 + Vector2(-60, -200)
	var before_pose: Dictionary = (m.mannequin as Dictionary).duplicate(true)
	var t0 := Time.get_ticks_usec()
	await drag(scr(m, w0), scr(m, target), 20)
	var drag_ms := (Time.get_ticks_usec() - t0) / 1000.0 / 22.0
	P = g.joint_positions()
	var w1: Vector2 = g.to_local2d(P["wrist_r"])
	K.check("arrastrar la mano: la mano sigue al ratón (IK)", w1.distance_to(target) < 40.0, "dist %.0f px" % w1.distance_to(target))
	K.check("…y se mueven hombro y codo (cadena entera)", not is_equal_approx(float(m.mannequin["pose"].get("shoulder_r", [0, 0, 0])[2]), float(before_pose["pose"].get("shoulder_r", [0, 0, 0])[2])) or not is_equal_approx(float(m.mannequin["pose"].get("shoulder_r", [0, 0, 0])[0]), float(before_pose["pose"].get("shoulder_r", [0, 0, 0])[0])))
	K.check("la articulación arrastrada queda elegida (anillos)", g.selected == "wrist_r", g.selected)
	print("BENCH pose_drag_ms_fotograma=%.2f" % drag_ms)
	for i in 20:
		await process_frame
	await K.shot("mano_arriba")
	# 2. deshacer
	api.undo()
	await K.frames(6)
	K.check("Ctrl+Z deshace el arrastre entero", m.mannequin["pose"] == before_pose["pose"])
	api.redo()
	await K.frames(4)
	# 3. cabeza: clic → anillos; arrastrar el anillo Y (verde) gira la cara
	P = g.joint_positions()
	var hp: Vector2 = g.to_local2d(P["head"])
	await _move(scr(m, hp), false)
	await _btn(scr(m, hp), true)
	await _btn(scr(m, hp), false)
	await K.frames(3)
	K.check("clic en la cabeza la elige", g.selected == "head", g.selected)
	var rings: Array = g._rings()
	# un punto del anillo verde (eje Y de la cabeza): el más alejado del centro en pantalla
	var ry: PackedVector2Array = rings[1]
	var far := ry[0]
	for q in ry:
		if q.distance_to(hp) > far.distance_to(hp) and absf(q.y - hp.y) < 25.0:
			far = q
	var hy0: float = M_rot(m, "head").y
	var t1 := far
	await drag(scr(m, far), scr(m, far + Vector2(0, 30)), 10)
	var hrot: Vector3 = M_rot(m, "head")
	K.check("anillo de la cabeza: la cara gira", absf(hrot.y - hy0) > 5.0 or absf(hrot.x) > 5.0 or absf(hrot.z) > 5.0, str(hrot))
	for i in 20:
		await process_frame
	await K.shot("cabeza_girada")
	# 4. anillo libre (blanco) de la cabeza
	var fr: Vector2 = hp + Vector2((g.RING_PX + 12.0) * g._px(), 0)
	var rb: Vector3 = M_rot(m, "head")
	await drag(scr(m, fr), scr(m, fr + Vector2(0, 40) * g._px()), 10)
	K.check("anillo libre: gira en el plano de la pantalla", M_rot(m, "head") != rb)
	# 5. codo izquierdo (apunta: gira el hombro)
	P = g.joint_positions()
	var e0: Vector2 = g.to_local2d(P["elbow_l"])
	var sh0: Vector3 = M_rot(m, "shoulder_l")
	await drag(scr(m, e0), scr(m, e0 + Vector2(90, -40)), 12)
	K.check("arrastrar el codo gira el hombro", M_rot(m, "shoulder_l") != sh0)
	# 6. pie izquierdo (IK de la pierna)
	P = g.joint_positions()
	var f0: Vector2 = g.to_local2d(P["ankle_l"])
	var ft := f0 + Vector2(70, -110)
	await drag(scr(m, f0), scr(m, ft), 16)
	P = g.joint_positions()
	K.check("arrastrar el pie: la pierna lo sigue", g.to_local2d(P["ankle_l"]).distance_to(ft) < 40.0, "%.0f px" % g.to_local2d(P["ankle_l"]).distance_to(ft))
	for i in 20:
		await process_frame
	await K.shot("pose_final")
	# 7. arrastrar el fondo sigue orbitando
	var yaw0: float = m.view_yaw
	var bg := Vector2(m.size.x * 0.4, m.size.y * 0.35)
	await drag(scr(m, bg), scr(m, bg + Vector2(80, 0)), 8)
	K.check("arrastrar el fondo orbita la cámara", not is_equal_approx(m.view_yaw, yaw0))
	# 8. figura articulada: el mismo gizmo
	m.set_mannequin(_with_style(m.mannequin, "wood"))
	await K.frames(6)
	P = g.joint_positions()
	K.check("figura articulada: 17 articulaciones", P.size() == 17)
	var w2: Vector2 = g.to_local2d(P["wrist_l"])
	var s2: Vector2 = g.to_local2d(P["shoulder_l"])
	# destino alcanzable: brazo horizontal hacia fuera (a 0,85 del largo)
	var reach: float = s2.distance_to(g.to_local2d(P["elbow_l"])) + g.to_local2d(P["elbow_l"]).distance_to(w2)
	var wt := s2 + Vector2(reach * 0.85, 0)
	await drag(scr(m, w2), scr(m, wt), 16)
	P = g.joint_positions()
	var dd: float = g.to_local2d(P["wrist_l"]).distance_to(wt)
	K.check("articulada: la mano sigue al ratón", dd < 30.0, "%.0f px" % dd)
	for i in 20:
		await process_frame
	await K.shot("articulada")
	# coste del IK + pose por movimiento (figura humana), sin esperar fotogramas
	m.set_mannequin(_with_style(m.mannequin, "human"))
	await K.frames(6)
	P = g.joint_positions()
	var base: Vector3 = P["wrist_r"]
	var tb := Time.get_ticks_usec()
	for i in 60:
		g._solve_ik("wrist_r", base + Vector3(0.002 * i, 0.003 * i, 0))
	var ik_ms := (Time.get_ticks_usec() - tb) / 1000.0 / 60.0
	tb = Time.get_ticks_usec()
	for i in 60:
		g.joint_positions()
	var jp_ms := (Time.get_ticks_usec() - tb) / 1000.0 / 60.0
	print("BENCH ik_mas_pose_ms=%.3f posiciones_ms=%.3f" % [ik_ms, jp_ms])
	K.check("IK + pose por movimiento: < 3 ms", ik_ms < 3.0, "%.2f ms" % ik_ms)
	print("RESULT: %s" % ("OK" if K.fails == 0 else "%d FAIL" % K.fails))
	quit(1 if K.fails else 0)

func M_rot(m: Node, j: String) -> Vector3:
	return load("res://script_gdscript/shapes/mannequin3d.gd").joint_rot(m.mannequin, j)

func _with_style(d: Dictionary, st: String) -> Dictionary:
	var o := d.duplicate(true)
	o["style"] = st
	return o
