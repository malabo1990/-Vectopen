extends GdUnitTestSuite
## Lectura segura del .vtc (VTP Preview §8): versión futura rechazada con
## aviso, manifest truncado o que no cabe, bloques fuera del archivo.

const CS = preload("res://scripts/canvas/canvas_serializer.gd")

func _write(path: String, manifest: Dictionary, chunk: PackedByteArray = PackedByteArray(), fake_len := -1) -> void:
	var mb := JSON.stringify(manifest).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("VTC2".to_ascii_buffer())
	f.store_32(mb.size() if fake_len < 0 else fake_len)
	f.store_buffer(mb)
	f.store_buffer(chunk)
	f.close()

func test_documento_valido() -> void:
	var p := ProjectSettings.globalize_path("user://_sec_ok.vtc")
	_write(p, {"v": CS.V, "artboards": []})
	assert_bool(CS.read_vtc_manifest(p).is_empty()).is_false()
	assert_str(CS.last_read_error).is_empty()
	DirAccess.remove_absolute(p)

func test_version_futura_se_rechaza() -> void:
	var p := ProjectSettings.globalize_path("user://_sec_future.vtc")
	_write(p, {"v": CS.V + 5, "artboards": []})
	assert_bool(CS.read_vtc_manifest(p).is_empty()).is_true()
	assert_str(CS.last_read_error).is_equal("future")
	DirAccess.remove_absolute(p)

func test_manifest_que_no_cabe() -> void:
	var p := ProjectSettings.globalize_path("user://_sec_trunc.vtc")
	_write(p, {"v": CS.V, "artboards": []}, PackedByteArray(), 999999)
	assert_bool(CS.read_vtc_manifest(p).is_empty()).is_true()
	assert_str(CS.last_read_error).is_equal("corrupt")
	DirAccess.remove_absolute(p)

func test_bloque_fuera_del_archivo() -> void:
	var p := ProjectSettings.globalize_path("user://_sec_chunk.vtc")
	var data := JSON.stringify([]).to_utf8_buffer()
	var comp := data.compress(FileAccess.COMPRESSION_GZIP)
	_write(p, {"v": CS.V, "artboards": []}, comp)
	CS.close_reader_cache()
	assert_bool(CS.read_vtc_chunk_raw(p, 0, comp.size(), data.size()).is_empty()).is_false()
	assert_bool(CS.read_vtc_chunk_raw(p, 100000, comp.size(), data.size()).is_empty()).is_true()
	assert_bool(CS.read_vtc_chunk_raw(p, 0, comp.size(), CS.MAX_CHUNK_BYTES + 1).is_empty()).is_true()
	CS.close_reader_cache()
	DirAccess.remove_absolute(p)
