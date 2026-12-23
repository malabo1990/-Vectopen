# =============================================================================
# RUTA: res://script_gdscript/system/print_service.gd
# IMPRESIÓN: el documento se prepara como PDF (la misma exportación vectorial
# de la app) y se manda a la cola de impresión del sistema:
#   · Linux y macOS → CUPS: `lpstat` (impresoras) y `lp` (imprimir);
#   · Windows → PowerShell: Get-Printer y Start-Process -Verb PrintTo.
# Opciones: impresora, copias, páginas (todas / actual / rango), papel y
# orientación, ajustar / 100 % / MOSAICO (carteles en varias hojas), marcas de
# corte y sangrado. Sin impresoras (o sin CUPS), «Guardar como PDF».
# El ejecutor de órdenes se puede sustituir (pruebas): `runner(cmd, args) ->
# {code, out}`.
# =============================================================================
extends RefCounted

const VE = preload("res://script_gdscript/system/vector_export.gd")

## Papeles (px a 96 ppp: 1 mm = 3,7795 px)
const PAPERS := {
	"A4": Vector2(793.7, 1122.5), "A3": Vector2(1122.5, 1587.4), "A5": Vector2(559.4, 793.7),
	"Letter": Vector2(816.0, 1056.0), "Legal": Vector2(816.0, 1344.0), "Tabloid": Vector2(1056.0, 1632.0),
}
const MARK_LEN := 18.0       # largo de las marcas de corte (px)
const MARK_GAP := 6.0        # separación entre la marca y la página
const MARK_MARGIN := 30.0    # margen que se añade para dibujarlas

static var runner: Callable = Callable()

static func _run(cmd: String, args: PackedStringArray) -> Dictionary:
	if runner.is_valid():
		return runner.call(cmd, args)
	var out: Array = []
	var code := OS.execute(cmd, args, out, true)
	return {"code": code, "out": "\n".join(out)}

static func platform() -> String:
	var n := OS.get_name()
	return "windows" if n == "Windows" else ("cups" if n in ["Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"] else "none")

## Impresoras del sistema: {list: [nombres], default: nombre, error: ""}.
static func printers() -> Dictionary:
	var res := {"list": [], "default": "", "error": ""}
	match platform():
		"cups":
			var r := _run("lpstat", PackedStringArray(["-e"]))
			if int(r["code"]) != 0 and String(r["out"]).strip_edges() == "":
				res["error"] = "CUPS no disponible"
				return res
			for line in String(r["out"]).split("\n", false):
				var nm := line.strip_edges()
				if nm != "" and not nm.contains(" "):
					res["list"].append(nm)
			var d := _run("lpstat", PackedStringArray(["-d"]))
			var txt := String(d["out"])
			var i := txt.find(":")
			if i >= 0 and int(d["code"]) == 0:
				var dn := txt.substr(i + 1).strip_edges()
				if dn in res["list"]:
					res["default"] = dn
		"windows":
			var r2 := _run("powershell", PackedStringArray(["-NoProfile", "-Command", "Get-Printer | Select-Object -ExpandProperty Name"]))
			for line in String(r2["out"]).split("\n", false):
				if line.strip_edges() != "":
					res["list"].append(line.strip_edges())
			var d2 := _run("powershell", PackedStringArray(["-NoProfile", "-Command", "(Get-CimInstance Win32_Printer | Where-Object Default).Name"]))
			var dn2 := String(d2["out"]).strip_edges()
			if dn2 in res["list"]:
				res["default"] = dn2
		_:
			res["error"] = "Este sistema no tiene cola de impresión"
	if res["default"] == "" and not (res["list"] as Array).is_empty():
		res["default"] = res["list"][0]
	return res

## «1-3,5» → índices [0,1,2,4] dentro de [0, n).
static func parse_range(txt: String, n: int) -> Array:
	var out: Array = []
	for part in txt.replace(" ", "").split(",", false):
		if part.contains("-"):
			var a := int(part.get_slice("-", 0))
			var b := int(part.get_slice("-", 1)) if part.get_slice("-", 1) != "" else n
			for k in range(maxi(a, 1), mini(b, n) + 1):
				if not out.has(k - 1):
					out.append(k - 1)
		elif part.is_valid_int():
			var k2 := int(part)
			if k2 >= 1 and k2 <= n and not out.has(k2 - 1):
				out.append(k2 - 1)
	return out

## Páginas a imprimir según los ajustes.
static func pick_pages(all_pages: Array, current: Node, settings: Dictionary) -> Array:
	var list := all_pages.filter(func(a) -> bool: return is_instance_valid(a) and not bool(a.get_meta("is_master", false)))
	match String(settings.get("pages", "all")):
		"current":
			return [current] if is_instance_valid(current) else list.slice(0, 1)
		"range":
			var out: Array = []
			for i in parse_range(String(settings.get("range", "")), list.size()):
				out.append(list[i])
			return out
	return list

## Datos de UNA hoja: la página con sangrado y marcas, colocada en el papel.
## Devuelve varias hojas si es MOSAICO.
static func sheets_for(page_data: Dictionary, settings: Dictionary) -> Array:
	var d := page_data
	var bleed := float(settings.get("bleed_px", 0.0)) if bool(settings.get("bleed", false)) else 0.0
	if bleed > 0.0:
		d = VE.with_bleed(d, bleed)
	if bool(settings.get("marks", false)):
		d = with_marks(d, bleed)
	var paper_key := String(settings.get("paper", "document"))
	if paper_key == "document" or not PAPERS.has(paper_key):
		return [d]
	var paper: Vector2 = PAPERS[paper_key]
	var size: Vector2 = d["size"]
	var orient := String(settings.get("orientation", "auto"))
	var landscape := orient == "landscape" or (orient == "auto" and size.x > size.y)
	if landscape:
		paper = Vector2(paper.y, paper.x)
	var scale_mode := String(settings.get("scale", "fit"))
	if scale_mode == "tile":
		return tiles(d, paper, float(settings.get("overlap", 20.0)))
	var k := 1.0
	if scale_mode == "fit":
		k = minf(paper.x / size.x, paper.y / size.y)
	return [place(d, paper, k)]

## Aplica `xf` (escala + traslado) a todo el contenido de una hoja.
static func transform_data(data: Dictionary, xf: Transform2D) -> Dictionary:
	var d := data.duplicate(true)
	var k := xf.get_scale().x
	var done_clips: Array = []
	for it in d["items"]:
		match String(it.get("t", "")):
			"path":
				for sub in it["subs"]:
					for o in sub["ops"]:
						for i in range(1, o.size()):
							o[i] = xf * (o[i] as Vector2)
				if it.has("width"):
					it["width"] = float(it["width"]) * k
			"text", "image":
				if it.get("xf") is Transform2D:
					it["xf"] = xf * (it["xf"] as Transform2D)
		if it.get("clip") is Dictionary and not done_clips.any(func(c) -> bool: return is_same(c, it["clip"])):
			done_clips.append(it["clip"])
			for sub in it["clip"]["subs"]:
				for o in sub["ops"]:
					for i in range(1, o.size()):
						o[i] = xf * (o[i] as Vector2)
	if d.get("trim") is Rect2:
		var t: Rect2 = d["trim"]
		d["trim"] = Rect2(xf * t.position, t.size * k)
	return d

## La hoja `d` escalada `k` y centrada en un papel `paper`.
static func place(d: Dictionary, paper: Vector2, k: float) -> Dictionary:
	var size: Vector2 = d["size"]
	var off := (paper - size * k) * 0.5
	var out := transform_data(_bg_as_item(d), Transform2D(0.0, Vector2(k, k), 0.0, off))
	out["size"] = paper
	return out

## El fondo de la página como un rectángulo más (en una hoja más grande que
## la página, el margen queda blanco y no del color de la página).
static func _bg_as_item(d: Dictionary) -> Dictionary:
	var out := d.duplicate()
	var bg = d.get("bg")
	out["bg"] = null
	if bg is Color and (bg as Color).a > 0.0:
		var size: Vector2 = d["size"]
		var rect := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
		var items: Array = (d["items"] as Array).duplicate()
		items.push_front(VE._item(VE._lines(Transform2D.IDENTITY, [rect], true), bg, null, 0.0, 1.0, 0, false))
		out["items"] = items
	return out

## MOSAICO: la página a tamaño real repartida en hojas de `paper` (con
## solape para pegar). Orden: filas de arriba abajo.
static func tiles(d: Dictionary, paper: Vector2, overlap: float) -> Array:
	var size: Vector2 = d["size"]
	var step := paper - Vector2(overlap, overlap)
	var cols := maxi(1, int(ceil((size.x - overlap) / step.x)))
	var rows := maxi(1, int(ceil((size.y - overlap) / step.y)))
	var out: Array = []
	for j in rows:
		for i in cols:
			var t := transform_data(_bg_as_item(d), Transform2D(0.0, -Vector2(i * step.x, j * step.y)))
			t["size"] = paper
			t["tile"] = Vector2i(i, j)
			t.erase("trim")
			out.append(t)
	return out

## Marcas de corte en las 4 esquinas, fuera de la página (y del sangrado).
static func with_marks(d: Dictionary, bleed: float) -> Dictionary:
	var size: Vector2 = d["size"]
	var m := MARK_MARGIN
	var out := VE.offset(d, Vector2(m, m), size + Vector2(m, m) * 2.0)
	var trim: Rect2 = d["trim"] if d.get("trim") is Rect2 else Rect2(Vector2.ZERO, size)
	trim.position += Vector2(m, m)
	out["trim"] = trim
	var g := MARK_GAP + bleed
	var lines: Array = []
	for corner in [trim.position, Vector2(trim.end.x, trim.position.y), trim.end, Vector2(trim.position.x, trim.end.y)]:
		var sx := -1.0 if corner.x <= trim.get_center().x else 1.0
		var sy := -1.0 if corner.y <= trim.get_center().y else 1.0
		lines.append(PackedVector2Array([corner + Vector2(sx * g, 0), corner + Vector2(sx * (g + MARK_LEN), 0)]))
		lines.append(PackedVector2Array([corner + Vector2(0, sy * g), corner + Vector2(0, sy * (g + MARK_LEN))]))
	var it := VE._item(VE._lines(Transform2D.IDENTITY, lines, false), null, Color.BLACK, 0.5, 1.0, 0, false)
	it["marks"] = true
	(out["items"] as Array).append(it)
	return out

## PDF listo para imprimir con las páginas y los ajustes.
## `raster`: efectos, filtros y 3D ya dibujados (export_raster.gd; ver prepare).
static func build_pdf(pages: Array, settings: Dictionary, raster: Dictionary = {}) -> PackedByteArray:
	var sheets: Array = []
	for ab in pages:
		if ab.has_method("wake_now"):
			ab.wake_now()
		var pd := VE.collect(ab, false, [], raster)
		var own := settings.duplicate()   # cada página con SU sangrado
		if "bleed" in ab and not own.has("bleed_px"):
			own["bleed_px"] = float(ab.bleed)
		sheets.append_array(sheets_for(pd, own))
	return VE.to_pdf_pages(sheets)

## Argumentos de `lp` (CUPS).
static func lp_args(printer: String, file: String, settings: Dictionary) -> PackedStringArray:
	var a := PackedStringArray()
	if printer != "":
		a.append_array(["-d", printer])
	var copies := clampi(int(settings.get("copies", 1)), 1, 999)
	if copies > 1:
		a.append_array(["-n", str(copies)])
	if String(settings.get("paper", "document")) in PAPERS:
		a.append_array(["-o", "media=" + String(settings["paper"])])
	if bool(settings.get("collate", true)) and copies > 1:
		a.append_array(["-o", "collate=true"])
	if String(settings.get("duplex", "")) == "long":
		a.append_array(["-o", "sides=two-sided-long-edge"])
	elif String(settings.get("duplex", "")) == "short":
		a.append_array(["-o", "sides=two-sided-short-edge"])
	a.append_array(["-t", String(settings.get("title", "Vectopen"))])
	a.append(file)
	return a

## Manda `file` (PDF) a `printer`. {ok, message}
static func send(file: String, printer: String, settings: Dictionary) -> Dictionary:
	match platform():
		"cups":
			var r := _run("lp", lp_args(printer, file, settings))
			var ok := int(r["code"]) == 0
			return {"ok": ok, "message": String(r["out"]).strip_edges()}
		"windows":
			var copies := clampi(int(settings.get("copies", 1)), 1, 999)
			var ps := "for($i=0;$i -lt %d;$i++){Start-Process -FilePath '%s' -Verb PrintTo -ArgumentList '\"%s\"' -Wait}" % [copies, file.replace("'", "''"), printer.replace("'", "''")]
			var r2 := _run("powershell", PackedStringArray(["-NoProfile", "-Command", ps]))
			return {"ok": int(r2["code"]) == 0, "message": String(r2["out"]).strip_edges()}
	return {"ok": false, "message": "Este sistema no tiene cola de impresión"}

## Dibuja lo que el PDF no sabe expresar. Usar con await antes de build_pdf.
static func prepare(pages: Array) -> Dictionary:
	var out := {}
	for ab in pages:
		if is_instance_valid(ab):
			out.merge(await load("res://script_gdscript/system/export_raster.gd").prepare(ab, [], "PDF"))
	return out

## Todo: PDF temporal + envío. {ok, message, pdf}
static func print_document(pages: Array, printer: String, settings: Dictionary, raster: Dictionary = {}) -> Dictionary:
	if pages.is_empty():
		return {"ok": false, "message": "No hay páginas que imprimir"}
	var bytes := build_pdf(pages, settings, raster)
	var dir := OS.get_cache_dir().path_join("vectopen_print")
	DirAccess.make_dir_recursive_absolute(dir)
	var file := dir.path_join("vectopen_%d.pdf" % Time.get_ticks_msec())
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "No se pudo preparar el archivo de impresión"}
	f.store_buffer(bytes)
	f.close()
	var r := send(file, printer, settings)
	r["pdf"] = file
	return r
