# =============================================================================
# RUTA: res://script_gdscript/cad/parametric_expr.gd
# EVALUADOR SEGURO DE VARIABLES Y EXPRESIONES PARAMÉTRICAS (CAD Vectorial).
# Soporta fórmulas como:
#   ancho = alto * 1.5
#   radio = min(ancho, alto) / 4
#   x2 = x1 + ancho + gap * PHI
# Constantes: PI, TAU, PHI. Funciones: sin, cos, tan, sqrt, abs, min, max,
# clamp, round, floor, ceil, deg, rad. Detección de ciclos en dependencias.
# =============================================================================
extends RefCounted

const CONSTANTS := {
	"PI": PI,
	"TAU": TAU,
	"PHI": 1.61803398875,
}

## Evalúa una expresión matemática `expr_str` usando el diccionario `vars` (String -> float).
## Devuelve `{ok: bool, value: float, error: String}`.
static func eval(expr_str: String, vars: Dictionary = {}) -> Dictionary:
	var tokens := _tokenize(expr_str)
	if tokens.is_empty():
		return {"ok": false, "value": 0.0, "error": "Expresión vacía"}
	var st := {"tokens": tokens, "pos": 0, "vars": vars, "err": ""}
	var val := _parse_add(st)
	if st["err"] != "":
		return {"ok": false, "value": 0.0, "error": String(st["err"])}
	if int(st["pos"]) < tokens.size():
		return {"ok": false, "value": 0.0, "error": "Token inesperado: %s" % str(tokens[int(st["pos"])])}
	return {"ok": true, "value": val, "error": ""}

## Resuelve un conjunto de variables donde algunas son números y otras son
## expresiones que referencian a otras variables (orden topológico con detección de ciclos).
## `defs`: Dictionary { "alto": 100.0, "ancho": "alto * 1.5", "margen": "ancho * 0.1" }
static func resolve_variables(defs: Dictionary) -> Dictionary:
	var resolved := {}
	var visiting := {}
	for k in defs.keys():
		_resolve_one(String(k), defs, resolved, visiting)
	return resolved

static func _resolve_one(name: String, defs: Dictionary, resolved: Dictionary, visiting: Dictionary) -> float:
	if resolved.has(name):
		return float(resolved[name])
	if visiting.has(name):
		return 0.0   # ciclo detectado: evita recursión infinita
	visiting[name] = true
	var raw = defs.get(name, 0.0)
	var val := 0.0
	if raw is float or raw is int:
		val = float(raw)
	else:
		var s := String(raw).strip_edges()
		if s.is_valid_float():
			val = float(s)
		else:
			# Resolver primero cualquier identificador que exista en defs
			for tk in _tokenize(s):
				if tk["t"] == "id":
					var id_name := String(tk["v"])
					if defs.has(id_name) and not resolved.has(id_name):
						_resolve_one(id_name, defs, resolved, visiting)
			var res := eval(s, resolved)
			val = float(res["value"]) if bool(res["ok"]) else 0.0
	visiting.erase(name)
	resolved[name] = val
	return val

# ── Lexer ────────────────────────────────────────────────────────────────────
static func _tokenize(s: String) -> Array:
	var out: Array = []
	var i := 0
	var n := s.length()
	while i < n:
		var ch := s.substr(i, 1)
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			i += 1
			continue
		if ch in ["+", "-", "*", "/", "^", "(", ")", ","]:
			out.append({"t": "op", "v": ch})
			i += 1
			continue
		if (ch >= "0" and ch <= "9") or ch == ".":
			var start := i
			while i < n:
				var c2 := s.substr(i, 1)
				if (c2 >= "0" and c2 <= "9") or c2 == ".":
					i += 1
				else:
					break
			out.append({"t": "num", "v": float(s.substr(start, i - start))})
			continue
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or ch == "_":
			var start2 := i
			while i < n:
				var c3 := s.substr(i, 1)
				if (c3 >= "a" and c3 <= "z") or (c3 >= "A" and c3 <= "Z") or (c3 >= "0" and c3 <= "9") or c3 == "_" or c3 == ".":
					i += 1
				else:
					break
			out.append({"t": "id", "v": s.substr(start2, i - start2)})
			continue
		i += 1
	return out

static func _peek(st: Dictionary) -> Dictionary:
	var toks: Array = st["tokens"]
	var p: int = st["pos"]
	return toks[p] if p < toks.size() else {}

static func _eat(st: Dictionary) -> Dictionary:
	var tk := _peek(st)
	st["pos"] = int(st["pos"]) + 1
	return tk

static func _parse_add(st: Dictionary) -> float:
	var left := _parse_mul(st)
	while true:
		var tk := _peek(st)
		if tk.is_empty() or tk["t"] != "op" or not (tk["v"] in ["+", "-"]):
			break
		var op := String(_eat(st)["v"])
		var right := _parse_mul(st)
		left = (left + right) if op == "+" else (left - right)
	return left

static func _parse_mul(st: Dictionary) -> float:
	var left := _parse_pow(st)
	while true:
		var tk := _peek(st)
		if tk.is_empty() or tk["t"] != "op" or not (tk["v"] in ["*", "/"]):
			break
		var op := String(_eat(st)["v"])
		var right := _parse_pow(st)
		if op == "*":
			left *= right
		else:
			if absf(right) < 0.0000001:
				st["err"] = "División por cero"
				return 0.0
			left /= right
	return left

static func _parse_pow(st: Dictionary) -> float:
	var base := _parse_unary(st)
	var tk := _peek(st)
	if not tk.is_empty() and tk["t"] == "op" and tk["v"] == "^":
		_eat(st)
		var exp_v := _parse_unary(st)
		return pow(base, exp_v)
	return base

static func _parse_unary(st: Dictionary) -> float:
	var tk := _peek(st)
	if not tk.is_empty() and tk["t"] == "op" and tk["v"] == "-":
		_eat(st)
		return -_parse_unary(st)
	if not tk.is_empty() and tk["t"] == "op" and tk["v"] == "+":
		_eat(st)
		return _parse_unary(st)
	return _parse_primary(st)

static func _parse_primary(st: Dictionary) -> float:
	var tk := _peek(st)
	if tk.is_empty():
		st["err"] = "Fin inesperado de expresión"
		return 0.0
	if tk["t"] == "num":
		_eat(st)
		return float(tk["v"])
	if tk["t"] == "op" and tk["v"] == "(":
		_eat(st)
		var v := _parse_add(st)
		var cl := _peek(st)
		if cl.is_empty() or cl["t"] != "op" or cl["v"] != ")":
			st["err"] = "Falta paréntesis de cierre ')'"
			return 0.0
		_eat(st)
		return v
	if tk["t"] == "id":
		var name := String(_eat(st)["v"])
		var nxt := _peek(st)
		if not nxt.is_empty() and nxt["t"] == "op" and nxt["v"] == "(":
			_eat(st)
			var args: Array[float] = []
			if not (_peek(st).get("v", "") == ")"):
				args.append(_parse_add(st))
				while _peek(st).get("v", "") == ",":
					_eat(st)
					args.append(_parse_add(st))
			if _peek(st).get("v", "") != ")":
				st["err"] = "Falta ')' en llamada a %s" % name
				return 0.0
			_eat(st)
			return _call_fn(name, args, st)
		if CONSTANTS.has(name):
			return float(CONSTANTS[name])
		var vars: Dictionary = st["vars"]
		if vars.has(name):
			return float(vars[name])
		st["err"] = "Variable desconocida: %s" % name
		return 0.0
	st["err"] = "Token inválido: %s" % str(tk)
	return 0.0

static func _call_fn(name: String, args: Array[float], st: Dictionary) -> float:
	match name.to_lower():
		"sin": return sin(args[0]) if args.size() >= 1 else 0.0
		"cos": return cos(args[0]) if args.size() >= 1 else 0.0
		"tan": return tan(args[0]) if args.size() >= 1 else 0.0
		"sqrt": return sqrt(maxf(0.0, args[0])) if args.size() >= 1 else 0.0
		"abs": return absf(args[0]) if args.size() >= 1 else 0.0
		"round": return round(args[0]) if args.size() >= 1 else 0.0
		"floor": return floor(args[0]) if args.size() >= 1 else 0.0
		"ceil": return ceil(args[0]) if args.size() >= 1 else 0.0
		"deg": return rad_to_deg(args[0]) if args.size() >= 1 else 0.0
		"rad": return deg_to_rad(args[0]) if args.size() >= 1 else 0.0
		"min": return minf(args[0], args[1]) if args.size() >= 2 else (args[0] if args.size() == 1 else 0.0)
		"max": return maxf(args[0], args[1]) if args.size() >= 2 else (args[0] if args.size() == 1 else 0.0)
		"clamp": return clampf(args[0], args[1], args[2]) if args.size() >= 3 else 0.0
	st["err"] = "Función desconocida: %s" % name
	return 0.0
