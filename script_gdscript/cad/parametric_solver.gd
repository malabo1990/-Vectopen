# =============================================================================
# RUTA: res://script_gdscript/cad/parametric_solver.gd
# SISTEMA PARAMÉTRICO DE GEOMETRÍA (CAD Vectorial — aproximación CAD para
# diseño gráfico vectorial).
#
# Características:
#   1. Restricciones geométricas con solver iterativo:
#      · distance (distancia exacta entre centros/anclas de A y B)
#      · horizontal / vertical (alineación exacta en X o Y)
#      · parallel / perpendicular (orientación exacta 0° o 90°)
#      · angle (ángulo exacto entre A y B)
#      · equal_size / equal_length (igualdad de ancho/alto/radio con ratio opcional)
#      · radius (radio paramétrico exacto)
#      · symmetry (simetría espejo respecto a eje X o Y)
#      · tangent (tangencia entre círculos: dist(A,B) == rA + rB)
#      · expr_prop (vincula cualquier propiedad width/height/x/y/rotation/radius
#        a una fórmula matemática con variables del documento)
#      · coincident / concentric (mismo centro), fix (bloquear en su sitio:
#        nunca se mueve, los demás se adaptan), hdistance / vdistance (cota
#        horizontal / vertical), midpoint (C en el punto medio de A y B),
#        align_edge (bordes izquierdo/derecho/superior/inferior alineados).
#        (2026-12-11)
#   2. Dimensiones inteligentes y relaciones entre objetos: al mover/escalar
#      un elemento anclado (`pinned`), el solver recalcula todo el conjunto.
#   3. Detección inteligente (`detect_suggestions`): analiza objetos cercanos
#      y propone restricciones automáticas (casi alineados, casi iguales,
#      casi simétricos, casi tangentes).
# =============================================================================
extends RefCounted

const Expr = preload("res://script_gdscript/cad/parametric_expr.gd")
const BezierCAD = preload("res://script_gdscript/cad/bezier_cad.gd")
const _Compound = preload("res://script_gdscript/utils/compound_path.gd")

const DOC_META := "parametric_system"   # guardado en la capa / artboard raíz

## Crea un sistema paramétrico vacío `{variables: {}, constraints: []}`.
static func new_system() -> Dictionary:
	return {
		"variables": {},      # { "base": 100.0, "ancho": "base * 1.5" }
		"constraints": [],    # Array[Dictionary]
	}

static func get_system(root_node: Node) -> Dictionary:
	if not is_instance_valid(root_node):
		return new_system()
	if not root_node.has_meta(DOC_META):
		root_node.set_meta(DOC_META, new_system())
	return root_node.get_meta(DOC_META) as Dictionary

static func set_variable(sys: Dictionary, name: String, value_or_expr: Variant) -> void:
	var v: Dictionary = sys.get("variables", {})
	v[name] = value_or_expr
	sys["variables"] = v

static func add_constraint(sys: Dictionary, c: Dictionary) -> Dictionary:
	var list: Array = sys.get("constraints", [])
	var item := c.duplicate(true)
	if not item.has("id"):
		item["id"] = "c_%d" % (list.size() + 1)
	if not item.has("enabled"):
		item["enabled"] = true
	list.append(item)
	sys["constraints"] = list
	return item

## Caja local real de CUALQUIER nodo vectorial (Rect, Círculo, Estrella,
## Polígono regular o irregular, Bézier VectorPath, Booleana, Texto o Grupo).
static func local_bounds(n: Node2D) -> Rect2:
	if not is_instance_valid(n):
		return Rect2(-50, -50, 100, 100)
	if n is Path2D and is_instance_valid((n as Path2D).curve):
		var c: Curve2D = (n as Path2D).curve
		if c.point_count > 0:
			var baked := c.get_baked_points()
			var pts: PackedVector2Array = baked if baked.size() >= 2 else PackedVector2Array()
			if pts.is_empty():
				for i in c.point_count:
					pts.append(c.get_point_position(i))
			var mn := pts[0]
			var mx := pts[0]
			for p in pts:
				mn = mn.min(p)
				mx = mx.max(p)
			var full: Rect2 = _Compound.merge_rect(n, Rect2(mn, mx - mn))   # con agujeros, islas y demás partes
			return Rect2(full.position, full.size.max(Vector2(1.0, 1.0)))
	if n is Sprite2D and (n as Sprite2D).texture != null:
		return (n as Sprite2D).get_rect()
	if n is Line2D and (n as Line2D).points.size() >= 1:
		var lpts := (n as Line2D).points
		var mnl := lpts[0]
		var mxl := lpts[0]
		for q in lpts:
			mnl = mnl.min(q)
			mxl = mxl.max(q)
		return Rect2(mnl, (mxl - mnl).max(Vector2(1.0, 1.0)))
	if "is_regular" in n and not bool(n.get("is_regular")) and "vertices" in n:
		var verts: PackedVector2Array = n.get("vertices")
		if verts.size() >= 2:
			var mn2 := verts[0]
			var mx2 := verts[0]
			for v in verts:
				mn2 = mn2.min(v)
				mx2 = mx2.max(v)
			return Rect2(mn2, (mx2 - mn2).max(Vector2(1.0, 1.0)))
	if "size" in n and n.get("size") is Vector2:
		var sz: Vector2 = n.get("size")
		return Rect2(-sz * 0.5, sz)
	if "radius" in n:
		var r := float(n.get("radius"))
		return Rect2(-r, -r, r * 2.0, r * 2.0)
	if "radius_x" in n and "radius_y" in n:
		var rx := float(n.get("radius_x"))
		var ry := float(n.get("radius_y"))
		return Rect2(-rx, -ry, rx * 2.0, ry * 2.0)
	if n.has_method("get_evaluated_geometry"):
		var rings: Array = n.get_evaluated_geometry()
		var mn3 := Vector2(INF, INF)
		var mx3 := Vector2(-INF, -INF)
		for ring in rings:
			for p3 in (ring as PackedVector2Array):
				mn3 = mn3.min(p3)
				mx3 = mx3.max(p3)
		if mn3.x <= mx3.x and mn3.y <= mx3.y:
			return Rect2(mn3, (mx3 - mn3).max(Vector2(1.0, 1.0)))
	return Rect2(-50.0, -50.0, 100.0, 100.0)

## Tamaño lógico (ancho, alto) de cualquier nodo vectorial (incluyendo Bézier y polígonos).
static func node_size(n: Node2D) -> Vector2:
	if not is_instance_valid(n):
		return Vector2(100.0, 100.0)
	var lb := local_bounds(n)
	return Vector2(absf(lb.size.x * n.scale.x), absf(lb.size.y * n.scale.y))

static func set_node_size(n: Node2D, sz: Vector2) -> void:
	if not is_instance_valid(n):
		return
	var s := Vector2(maxf(1.0, sz.x), maxf(1.0, sz.y))
	if n is Path2D and is_instance_valid((n as Path2D).curve):
		# Escalar todos los nodos y tiradores Bézier alrededor del centro real del trazado
		var c: Curve2D = (n as Path2D).curve
		var lb := local_bounds(n)
		if c.point_count > 0 and lb.size.x > 0.01 and lb.size.y > 0.01:
			var cur_w := maxf(0.01, absf(lb.size.x * n.scale.x))
			var cur_h := maxf(0.01, absf(lb.size.y * n.scale.y))
			var fx := s.x / cur_w
			var fy := s.y / cur_h
			var ctr := lb.get_center()
			for i in c.point_count:
				var p := c.get_point_position(i)
				var pi := c.get_point_in(i)
				var po := c.get_point_out(i)
				c.set_point_position(i, ctr + Vector2((p.x - ctr.x) * fx, (p.y - ctr.y) * fy))
				c.set_point_in(i, Vector2(pi.x * fx, pi.y * fy))
				c.set_point_out(i, Vector2(po.x * fx, po.y * fy))
			# Agujeros / subtrazados: antes solo se escalaba el contorno exterior.
			if "subpaths" in n and n.get("subpaths") is Array:
				for sc in (n.get("subpaths") as Array):
					if sc is Curve2D:
						for j in (sc as Curve2D).point_count:
							var q := (sc as Curve2D).get_point_position(j)
							(sc as Curve2D).set_point_position(j, ctr + Vector2((q.x - ctr.x) * fx, (q.y - ctr.y) * fy))
							(sc as Curve2D).set_point_in(j, (sc as Curve2D).get_point_in(j) * Vector2(fx, fy))
							(sc as Curve2D).set_point_out(j, (sc as Curve2D).get_point_out(j) * Vector2(fx, fy))
	elif n is Line2D and (n as Line2D).points.size() >= 2:
		# Trazos de PINCEL: escalar los puntos, no el nodo (escalar el nodo
		# deformaba el grosor del trazo). Revisión 2026-12-11.
		var ln := n as Line2D
		var lbl := local_bounds(n)
		var fxl := s.x / maxf(0.01, absf(maxf(lbl.size.x, 0.01) * n.scale.x))
		var fyl := s.y / maxf(0.01, absf(maxf(lbl.size.y, 0.01) * n.scale.y))
		# Un trazo casi recto (alto/ancho ~0) solo se estira en su eje largo.
		if lbl.size.x < 1.5:
			fxl = 1.0
		if lbl.size.y < 1.5:
			fyl = 1.0
		var ctrl := lbl.get_center()
		var lp := ln.points.duplicate()
		for i in lp.size():
			lp[i] = ctrl + Vector2((lp[i].x - ctrl.x) * fxl, (lp[i].y - ctrl.y) * fyl)
		ln.points = lp
	elif "is_regular" in n and not bool(n.get("is_regular")) and "vertices" in n:
		var verts: PackedVector2Array = (n.get("vertices") as PackedVector2Array).duplicate()
		var lb2 := local_bounds(n)
		if verts.size() >= 2 and lb2.size.x > 0.01 and lb2.size.y > 0.01:
			var fx2 := s.x / maxf(0.01, absf(lb2.size.x * n.scale.x))
			var fy2 := s.y / maxf(0.01, absf(lb2.size.y * n.scale.y))
			var ctr2 := lb2.get_center()
			for i in verts.size():
				verts[i] = ctr2 + Vector2((verts[i].x - ctr2.x) * fx2, (verts[i].y - ctr2.y) * fy2)
			n.set("vertices", verts)
	elif "size" in n and n.get("size") is Vector2:
		n.set("size", Vector2(s.x / maxf(0.001, absf(n.scale.x)), s.y / maxf(0.001, absf(n.scale.y))))
	elif "radius" in n:
		n.set("radius", maxf(1.0, (s.x + s.y) * 0.25))
	elif "radius_x" in n and "radius_y" in n:
		n.set("radius_x", maxf(1.0, s.x * 0.5))
		n.set("radius_y", maxf(1.0, s.y * 0.5))
	else:
		var lb3 := local_bounds(n)
		if lb3.size.x > 0.01 and lb3.size.y > 0.01:
			n.scale = Vector2(s.x / lb3.size.x, s.y / lb3.size.y)
	n.queue_redraw()

static func node_radius(n: Node2D) -> float:
	if "radius" in n:
		return float(n.get("radius"))
	if "radius_x" in n:
		return float(n.get("radius_x"))
	var sz := node_size(n)
	return (sz.x + sz.y) * 0.25

## Centro real de `n` en coordenadas de su padre (funciona para formas centradas,
## trazados Bézier con origen desplazado, polígonos irregulares y booleanas).
static func node_center(n: Node2D) -> Vector2:
	if not is_instance_valid(n):
		return Vector2.ZERO
	var lb := local_bounds(n)
	var lc := lb.get_center()
	if lc.length_squared() < 0.0001:
		return n.position
	return n.position + n.transform.basis_xform(lc)

static func set_node_center(n: Node2D, c: Vector2) -> void:
	if not is_instance_valid(n):
		return
	var lb := local_bounds(n)
	var lc := lb.get_center()
	if lc.length_squared() < 0.0001:
		n.position = c
	else:
		n.position = c - n.transform.basis_xform(lc)

## Migra todas las restricciones y fórmulas CAD cuando una figura geométrica se
## convierte a curvas Bézier (o cambia de nombre) para no perder ninguna regla.
static func migrate_node(container: Node, old_name: String, new_name: String) -> int:
	if not is_instance_valid(container) or not container.has_meta(DOC_META) or old_name == new_name:
		return 0
	var sys := get_system(container)
	var moved := 0
	for raw in (sys.get("constraints", []) as Array):
		if not (raw is Dictionary):
			continue
		var c: Dictionary = raw
		if String(c.get("a", "")) == old_name:
			c["a"] = new_name
			moved += 1
		if String(c.get("b", "")) == old_name:
			c["b"] = new_name
			moved += 1
	return moved

static func _eval_val(c: Dictionary, key: String, fallback: float, vars: Dictionary) -> float:
	var expr_key := key + "_expr"
	if c.has(expr_key) and not String(c[expr_key]).strip_edges().is_empty():
		var r := Expr.eval(String(c[expr_key]), vars)
		if bool(r["ok"]):
			return float(r["value"])
	return float(c.get(key, fallback))

## Resuelve todas las variables, expresiones y restricciones sobre `nodes_by_name`
## (Dictionary { String -> Node2D }). `pinned` es el nombre del objeto que el
## usuario está arrastrando/editando (no se mueve; los demás se adaptan a él).
static func solve(sys: Dictionary, nodes_by_name: Dictionary, pinned: String = "", iterations: int = 16) -> Dictionary:
	var vars := Expr.resolve_variables(sys.get("variables", {}) as Dictionary)
	# Inyectar dimensiones actuales de los nodos como variables accesibles (ej. Icono.w, Icono.h)
	for nm in nodes_by_name.keys():
		var nd: Node2D = nodes_by_name[nm]
		if not is_instance_valid(nd):
			continue
		var sz := node_size(nd)
		var cc := node_center(nd)
		vars[String(nm) + ".w"] = sz.x
		vars[String(nm) + ".h"] = sz.y
		vars[String(nm) + ".x"] = cc.x
		vars[String(nm) + ".y"] = cc.y
		vars[String(nm) + ".r"] = node_radius(nd)

	var constraints: Array = sys.get("constraints", [])
	# Objetos fijados (restricción «fix») + el que se arrastra: no se mueven.
	var pins := {}
	if pinned != "":
		pins[pinned] = true
	for raw_f in constraints:
		if raw_f is Dictionary and String(raw_f.get("type", "")) == "fix" and bool(raw_f.get("enabled", true)):
			pins[String(raw_f.get("a", ""))] = true
	# Propagación desde los fijos / el arrastrado (2026-12-13): distancia en el
	# grafo de restricciones a un objeto fijo; cada restricción se aplica en
	# orden de esa distancia y mueve solo el objeto más lejano. Una cadena
	# de 60 objetos converge en 1 pasada (antes 16 pasadas repartiendo el
	# error a medias: 10 ms → <1 ms).
	var dist := _pin_distance(constraints, pins)
	var ordered: Array = []
	for raw in constraints:
		if raw is Dictionary and bool((raw as Dictionary).get("enabled", true)):
			ordered.append(raw)
	if not dist.is_empty():
		ordered.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			return _cdist(x, dist) < _cdist(y, dist))
	var max_err := 0.0
	for _it in clampi(iterations, 1, 64):
		max_err = 0.0
		for c in ordered:
			var lead := ""
			if not dist.is_empty():
				var an := String(c.get("a", ""))
				var bn := String(c.get("b", ""))
				var da := int(dist.get(an, 1 << 20))
				var db := int(dist.get(bn, 1 << 20))
				if da != db and not pins.has(an) and not pins.has(bn):
					lead = an if da < db else bn
					pins[lead] = true
			var err := _apply_one(c, nodes_by_name, vars, pins)
			if lead != "":
				pins.erase(lead)
			if err > max_err:
				max_err = err
		if max_err < 0.01:
			break
	# Propagar variables resueltas también a todas las restricciones internas de
	# trazados Bézier (VectorPath) del mismo documento/capa.
	for nm2 in nodes_by_name.keys():
		var nd2: Node2D = nodes_by_name[nm2]
		if is_instance_valid(nd2) and nd2 is Path2D and BezierCAD.has_constraints(nd2):
			BezierCAD.solve_path(nd2 as Path2D, -1, vars)
	sys["_last_error"] = max_err   # el panel CAD muestra «resuelto» / «conflicto»
	return {"vars": vars, "max_error": max_err, "converged": max_err < 0.5}

## Distancia (en saltos de restricción) de cada objeto al fijo más cercano.
static func _pin_distance(constraints: Array, pins: Dictionary) -> Dictionary:
	if pins.is_empty():
		return {}
	var adj := {}
	for raw in constraints:
		if not (raw is Dictionary) or not bool((raw as Dictionary).get("enabled", true)):
			continue
		var ns: Array = []
		for k in ["a", "b", "m"]:
			var v := String((raw as Dictionary).get(k, ""))
			if v != "":
				ns.append(v)
		for x in ns:
			for y in ns:
				if x != y:
					if not adj.has(x):
						adj[x] = []
					(adj[x] as Array).append(y)
	var dist := {}
	var queue: Array = []
	for p in pins:
		dist[p] = 0
		queue.append(p)
	var qi := 0
	while qi < queue.size():
		var cur: String = queue[qi]
		qi += 1
		for nb in adj.get(cur, []):
			if not dist.has(nb):
				dist[nb] = int(dist[cur]) + 1
				queue.append(nb)
	return dist

static func _cdist(c: Dictionary, dist: Dictionary) -> int:
	return mini(int(dist.get(String(c.get("a", "")), 1 << 20)), int(dist.get(String(c.get("b", "")), 1 << 20)))

static func _apply_one(c: Dictionary, nodes: Dictionary, vars: Dictionary, pins: Dictionary) -> float:
	var kind := String(c.get("type", ""))
	var na_name := String(c.get("a", ""))
	var nb_name := String(c.get("b", ""))
	var a: Node2D = nodes.get(na_name) as Node2D
	var b: Node2D = nodes.get(nb_name) as Node2D

	match kind:
		"expr_prop":
			if not is_instance_valid(a):
				return 0.0
			var prop := String(c.get("prop", "width"))
			var target := _eval_val(c, "value", 100.0, vars)
			var sz := node_size(a)
			var err := 0.0
			match prop:
				"width":
					err = absf(sz.x - target)
					set_node_size(a, Vector2(target, sz.y))
				"height":
					err = absf(sz.y - target)
					set_node_size(a, Vector2(sz.x, target))
				"radius":
					err = absf(node_radius(a) - target)
					set_node_size(a, Vector2(target * 2.0, target * 2.0))
				"x":
					var cc := node_center(a)
					err = absf(cc.x - target)
					set_node_center(a, Vector2(target, cc.y))
				"y":
					var cc2 := node_center(a)
					err = absf(cc2.y - target)
					set_node_center(a, Vector2(cc2.x, target))
				"rotation":
					var rad := deg_to_rad(target)
					err = absf(a.rotation - rad)
					a.rotation = rad
				"corner_radius":
					var cr := maxf(0.0, target)
					if "corner_radius" in a:
						err = absf(float(a.get("corner_radius")) - cr)
						a.set("corner_radius", cr)
						a.queue_redraw()
					elif "corner_round" in a:
						err = absf(float(a.get("corner_round")) - cr)
						a.set("corner_round", cr)
						a.queue_redraw()
				"sides":
					var sd := maxi(3, int(round(target)))
					if "sides" in a:
						err = absf(float(a.get("sides")) - float(sd))
						a.set("sides", sd)
						a.queue_redraw()
					elif "points_count" in a:
						err = absf(float(a.get("points_count")) - float(sd))
						a.set("points_count", sd)
						a.queue_redraw()
				"inner_radius":
					var ir := clampf(target, 0.05, 0.98)
					if "inner_radius_ratio" in a:
						err = absf(float(a.get("inner_radius_ratio")) - ir)
						a.set("inner_radius_ratio", ir)
						a.queue_redraw()
				"stroke_width":
					var sw := maxf(0.0, target)
					if "stroke_width" in a:
						err = absf(float(a.get("stroke_width")) - sw)
						a.set("stroke_width", sw)
						a.queue_redraw()
				_:
					if prop.begins_with("fx:"):
						err = _apply_fx_prop(a, prop, target)
					elif prop.begins_with("mat:"):
						err = _apply_mat_prop(a, prop.trim_prefix("mat:"), target)
					elif prop == "blend:steps":
						var bs = load("res://script_gdscript/shapes/blend.gd")
						if bs != null and bs.is_blend(a):
							var st_n := maxi(1, int(round(target)))
							err = absf(float(bs.read_prop(a, "blend_steps")) - float(st_n))
							if err > 0.0:
								bs.write_prop(a, "blend_steps", st_n)
					elif prop.begins_with("repeat:"):   # Repetir: «copias = ancho / 40»
						var rs = load("res://script_gdscript/shapes/repeat.gd")
						var rk := "repeat_" + prop.trim_prefix("repeat:")
						if rs != null and rs.is_repeat(a) and rs.handles(rk):
							var rv = rs.clean(prop.trim_prefix("repeat:"), target)
							err = absf(float(rs.read_prop(a, rk)) - float(rv))
							if err > 0.0:
								rs.write_prop(a, rk, rv)
			# Actualizar variables derivadas del nodo
			var sz2 := node_size(a)
			var cc3 := node_center(a)
			vars[na_name + ".w"] = sz2.x
			vars[na_name + ".h"] = sz2.y
			vars[na_name + ".x"] = cc3.x
			vars[na_name + ".y"] = cc3.y
			vars[na_name + ".r"] = node_radius(a)
			return err

		"distance":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var target_d := maxf(0.0, _eval_val(c, "value", 100.0, vars))
			var pa := node_center(a)
			var pb := node_center(b)
			var diff := pb - pa
			var cur := diff.length()
			var err := absf(cur - target_d)
			if err < 0.001:
				return 0.0
			var dir := diff / cur if cur > 0.0001 else Vector2.RIGHT
			var corr := dir * (target_d - cur)
			if pins.has(na_name):
				set_node_center(b, pb + corr)
			elif pins.has(nb_name):
				set_node_center(a, pa - corr)
			else:
				set_node_center(a, pa - corr * 0.5)
				set_node_center(b, pb + corr * 0.5)
			return err

		"tangent":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var target_d := node_radius(a) + node_radius(b) + float(c.get("gap", 0.0))
			var pa := node_center(a)
			var pb := node_center(b)
			var diff := pb - pa
			var cur := diff.length()
			var err := absf(cur - target_d)
			if err < 0.001:
				return 0.0
			var dir := diff / cur if cur > 0.0001 else Vector2.RIGHT
			var corr := dir * (target_d - cur)
			if pins.has(na_name):
				set_node_center(b, pb + corr)
			elif pins.has(nb_name):
				set_node_center(a, pa - corr)
			else:
				set_node_center(a, pa - corr * 0.5)
				set_node_center(b, pb + corr * 0.5)
			return err

		"horizontal":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var pa := node_center(a)
			var pb := node_center(b)
			var err := absf(pa.y - pb.y)
			if pins.has(na_name):
				set_node_center(b, Vector2(pb.x, pa.y))
			elif pins.has(nb_name):
				set_node_center(a, Vector2(pa.x, pb.y))
			else:
				var my := (pa.y + pb.y) * 0.5
				set_node_center(a, Vector2(pa.x, my))
				set_node_center(b, Vector2(pb.x, my))
			return err

		"vertical":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var pa := node_center(a)
			var pb := node_center(b)
			var err := absf(pa.x - pb.x)
			if pins.has(na_name):
				set_node_center(b, Vector2(pa.x, pb.y))
			elif pins.has(nb_name):
				set_node_center(a, Vector2(pb.x, pa.y))
			else:
				var mx := (pa.x + pb.x) * 0.5
				set_node_center(a, Vector2(mx, pa.y))
				set_node_center(b, Vector2(mx, pb.y))
			return err

		"parallel":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var err := absf(angle_difference(a.rotation, b.rotation))
			if pins.has(nb_name):
				a.rotation = b.rotation
			else:
				b.rotation = a.rotation
			return err

		"perpendicular":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var target_rot := a.rotation + PI * 0.5
			var err := absf(angle_difference(b.rotation, target_rot))
			if pins.has(nb_name):
				a.rotation = b.rotation - PI * 0.5
			else:
				b.rotation = target_rot
			return err

		"angle":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var deg_v := _eval_val(c, "value", 45.0, vars)
			var target_rot := a.rotation + deg_to_rad(deg_v)
			var err := absf(angle_difference(b.rotation, target_rot))
			if pins.has(nb_name):
				a.rotation = b.rotation - deg_to_rad(deg_v)
			else:
				b.rotation = target_rot
			return err

		"equal_size", "equal_length":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var ratio := maxf(0.01, _eval_val(c, "ratio", 1.0, vars))
			var sa := node_size(a)
			var sb := node_size(b)
			var axis := String(c.get("axis", "both"))   # "both" | "x" | "y"
			var target_b := Vector2(sa.x * ratio if axis != "y" else sb.x, sa.y * ratio if axis != "x" else sb.y)
			var err := sb.distance_to(target_b)
			if pins.has(nb_name):
				var target_a := Vector2(sb.x / ratio if axis != "y" else sa.x, sb.y / ratio if axis != "x" else sa.y)
				set_node_size(a, target_a)
			else:
				set_node_size(b, target_b)
			return err

		"symmetry":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var axis := String(c.get("axis", "vertical"))   # "vertical" (eje X=axis_pos) | "horizontal" (eje Y=axis_pos)
			var axis_pos := _eval_val(c, "axis_pos", 0.0, vars)
			var pa := node_center(a)
			var pb := node_center(b)
			if axis == "vertical":
				var mirror_b := Vector2(2.0 * axis_pos - pa.x, pa.y)
				var err := pb.distance_to(mirror_b)
				if pins.has(nb_name):
					set_node_center(a, Vector2(2.0 * axis_pos - pb.x, pb.y))
				else:
					set_node_center(b, mirror_b)
				return err
			else:
				var mirror_b2 := Vector2(pa.x, 2.0 * axis_pos - pa.y)
				var err2 := pb.distance_to(mirror_b2)
				if pins.has(nb_name):
					set_node_center(a, Vector2(pb.x, 2.0 * axis_pos - pb.y))
				else:
					set_node_center(b, mirror_b2)
				return err2

		"fix":
			if not is_instance_valid(a):
				return 0.0
			# Guarda el sitio la primera vez; luego lo devuelve allí.
			if not c.has("x") or not c.has("y"):
				var c0 := node_center(a)
				c["x"] = c0.x
				c["y"] = c0.y
			var want := Vector2(float(c["x"]), float(c["y"]))
			var cur_c := node_center(a)
			var err_f := cur_c.distance_to(want)
			if err_f > 0.001:
				set_node_center(a, want)
			return err_f

		"coincident", "concentric":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var pa := node_center(a)
			var pb := node_center(b)
			var err_c := pa.distance_to(pb)
			if err_c < 0.001:
				return 0.0
			if pins.has(na_name) and not pins.has(nb_name):
				set_node_center(b, pa)
			elif pins.has(nb_name) and not pins.has(na_name):
				set_node_center(a, pb)
			elif not pins.has(na_name):
				var m := (pa + pb) * 0.5
				set_node_center(a, m)
				set_node_center(b, m)
			return err_c

		"hdistance", "vdistance":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var ax := 0 if kind == "hdistance" else 1
			var target_s := _eval_val(c, "value", 100.0, vars)   # con signo: B a la derecha / abajo de A
			var pa := node_center(a)
			var pb := node_center(b)
			var cur_s := pb[ax] - pa[ax]
			var err_h := absf(cur_s - target_s)
			if err_h < 0.001:
				return 0.0
			var corr_s := target_s - cur_s
			var mv := Vector2(corr_s, 0.0) if ax == 0 else Vector2(0.0, corr_s)
			if pins.has(na_name) and not pins.has(nb_name):
				set_node_center(b, pb + mv)
			elif pins.has(nb_name) and not pins.has(na_name):
				set_node_center(a, pa - mv)
			elif not pins.has(na_name):
				set_node_center(a, pa - mv * 0.5)
				set_node_center(b, pb + mv * 0.5)
			return err_h

		"midpoint":
			# El objeto `m` va al punto medio entre `a` y `b`.
			var m_n: Node2D = nodes.get(String(c.get("m", ""))) as Node2D
			if not is_instance_valid(a) or not is_instance_valid(b) or not is_instance_valid(m_n):
				return 0.0
			var mid_p := (node_center(a) + node_center(b)) * 0.5
			var err_m := node_center(m_n).distance_to(mid_p)
			if err_m > 0.001 and not pins.has(String(c.get("m", ""))):
				set_node_center(m_n, mid_p)
			return err_m

		"align_edge":
			if not is_instance_valid(a) or not is_instance_valid(b):
				return 0.0
			var side := String(c.get("side", "left"))   # left | right | top | bottom
			var ea := _edge(a, side)
			var eb := _edge(b, side)
			var err_e := absf(ea - eb)
			if err_e < 0.001:
				return 0.0
			var horiz := side == "left" or side == "right"
			var target_node := b
			var delta_e := ea - eb
			if pins.has(nb_name) and not pins.has(na_name):
				target_node = a
				delta_e = eb - ea
			elif pins.has(na_name) and pins.has(nb_name):
				return err_e
			var cc_e := node_center(target_node)
			set_node_center(target_node, cc_e + (Vector2(delta_e, 0.0) if horiz else Vector2(0.0, delta_e)))
			return err_e

	return 0.0

## Borde de la caja de `n` en coordenadas del padre (sin giro: caja alineada).
static func _edge(n: Node2D, side: String) -> float:
	var cc := node_center(n)
	var sz := node_size(n)
	match side:
		"left": return cc.x - sz.x * 0.5
		"right": return cc.x + sz.x * 0.5
		"top": return cc.y - sz.y * 0.5
		"bottom": return cc.y + sz.y * 0.5
	return cc.x

## Detección inteligente de restricciones: analiza un grupo de nodos y sugiere
## reglas cuando detecta geometrías que casi coinciden (alineación, igualdad, tangencia).
static func detect_suggestions(nodes: Array, tolerance_px: float = 6.0) -> Array:
	var out: Array = []
	for i in nodes.size():
		var a := nodes[i] as Node2D
		if not is_instance_valid(a):
			continue
		var pa := node_center(a)
		var sa := node_size(a)
		var ra := node_radius(a)
		for j in range(i + 1, nodes.size()):
			var b := nodes[j] as Node2D
			if not is_instance_valid(b):
				continue
			var pb := node_center(b)
			var sb := node_size(b)
			var rb := node_radius(b)
			if absf(pa.y - pb.y) <= tolerance_px:
				out.append({"type": "horizontal", "a": String(a.name), "b": String(b.name), "confidence": 1.0 - absf(pa.y - pb.y) / tolerance_px})
			if absf(pa.x - pb.x) <= tolerance_px:
				out.append({"type": "vertical", "a": String(a.name), "b": String(b.name), "confidence": 1.0 - absf(pa.x - pb.x) / tolerance_px})
			if sa.distance_to(sb) <= tolerance_px:
				out.append({"type": "equal_size", "a": String(a.name), "b": String(b.name), "ratio": 1.0, "confidence": 1.0 - sa.distance_to(sb) / tolerance_px})
			var d := pa.distance_to(pb)
			if absf(d - (ra + rb)) <= tolerance_px:
				out.append({"type": "tangent", "a": String(a.name), "b": String(b.name), "confidence": 1.0 - absf(d - (ra + rb)) / tolerance_px})
			if absf(angle_difference(a.rotation, b.rotation)) <= deg_to_rad(3.0) and absf(a.rotation) > 0.05:
				out.append({"type": "parallel", "a": String(a.name), "b": String(b.name), "confidence": 0.9})
	return out

## Vincula una fórmula CAD a cualquier parámetro de Efecto / PathFx:
## formato `fx:<TipoEfecto>:<parametro>` (ej. `fx:Offset Path:distance`, `fx:Arc:bend`).
static func _apply_fx_prop(node: Node2D, prop: String, target: float) -> float:
	var parts := prop.split(":")
	if parts.size() < 3:
		return 0.0
	var fx_type := parts[1]
	var param := parts[2]
	var list: Array = []
	var via_prop := ("effects" in node)
	if via_prop and node.get("effects") is Array:
		list = (node.get("effects") as Array).duplicate(true)
	elif node.has_meta("effects") and node.get_meta("effects") is Array:
		list = (node.get_meta("effects") as Array).duplicate(true)
	if list.is_empty():
		return 0.0
	var err := 0.0
	var changed := false
	for i in list.size():
		if list[i] is Dictionary and String((list[i] as Dictionary).get("type", "")) == fx_type:
			var d: Dictionary = list[i]
			var prev := float(d.get(param, target))
			err = absf(prev - target)
			d[param] = target
			list[i] = d
			changed = true
			break
	if changed:
		if via_prop:
			node.set("effects", list)
		else:
			node.set_meta("effects", list)
		var tfx = load("res://script_gdscript/text/text_shape_fx.gd")
		if tfx != null and tfx.has_shape(node):
			tfx.sync(node)
		node.queue_redraw()
	return err

## Vincula una fórmula CAD a cualquier parámetro de Material Vectorial PBR 2D
## (`mat:metallic`, `mat:roughness`, `mat:bevel_strength`, `mat:glass_amount`, etc.).
static func _apply_mat_prop(node: Node2D, param: String, target: float) -> float:
	if not (node is CanvasItem) or not node.has_meta("vector_material_id"):
		return 0.0
	var vm = load("res://script_gdscript/shapes/vector_material.gd")
	if vm == null:
		return 0.0
	var mid := String(node.get_meta("vector_material_id", ""))
	if mid.is_empty():
		return 0.0
	var doc_r: Node = node.get_parent()
	while doc_r != null and not doc_r.has_meta(vm.DOC_META):
		doc_r = doc_r.get_parent()
	if doc_r == null:
		doc_r = node.get_parent()
	if doc_r == null:
		return 0.0
	var lib: Dictionary = vm.get_library(doc_r)
	var cur: Dictionary = lib.get(mid, {}) as Dictionary
	var prev := float(cur.get(param, target))
	var err := absf(prev - target)
	vm.update_material(doc_r, mid, {param: target}, doc_r)
	return err
