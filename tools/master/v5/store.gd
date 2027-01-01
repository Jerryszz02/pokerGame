extends RefCounted
## Derived disk index. The immutable batch journal is authoritative.
## One writer opens the index only after all readers have finished.
const L := preload("res://tools/master/v5/ledger.gd")
var index: FileAccess
var data: FileAccess
var mask := 0
var error := ""
var fresh := 0
var slot := -1
var cache := {}

func open(folder: String, writable: bool, expected: int) -> bool:
	var mode := FileAccess.READ_WRITE if writable else FileAccess.READ
	index = FileAccess.open(folder+"/index",mode)
	data = FileAccess.open(folder+"/rows",mode)
	if not index or not data or data.get_length() != expected:
		error = "missing or stale index"
		return false
	mask = int(index.get_length()/16)-1
	if mask < 1 or (mask & (mask+1)) != 0:
		error = "index size"
		return false
	return true

func read(key: String) -> PackedFloat64Array:
	var digest := key.sha256_buffer()
	var token := digest.decode_s64(0)
	slot = token & mask
	for _probe in 2048:
		index.seek(slot*16)
		var chunk := index.get_buffer(16)
		if chunk.size() != 16:
			error = "short index"
			break
		var ptr := chunk.decode_s64(8)
		if ptr == 0:
			if chunk.decode_s64(0) != 0:
				error = "partial slot"
			return PackedFloat64Array()
		if chunk.decode_s64(0) == token:
			data.seek(ptr-1)
			var size := data.get_32()
			if size < 16 or size > 65536:
				error = "bad row length"
				break
			var record := data.get_buffer(size)
			if record.size()!=size or hash(record) != data.get_32():
				error = "corrupt row"
				break
			var row = bytes_to_var(record)
			if row[0] == key:
				return row[1]
		slot = (slot+1)&mask
	if error == "":
		error = "index saturated"
	return PackedFloat64Array()

func strategy(key: String, count: int) -> PackedFloat64Array:
	if cache.has(key):
		return cache[key]
	var row := read(key)
	var p := L.policy(row) if row.size() else L.P.uniform(count)
	if cache.size()<65536:
		cache[key] = p
	return p

func save(key: String, row: PackedFloat64Array, address: int) -> void:
	var raw := var_to_bytes([key,row])
	data.seek_end()
	var ptr := data.get_position()+1
	data.store_32(raw.size())
	data.store_buffer(raw)
	data.store_32(hash(raw))
	index.seek(address*16)
	index.store_64(key.sha256_buffer().decode_s64(0))
	index.store_64(ptr)
	if data.get_error()!=OK or index.get_error()!=OK:
		error = "write failed"
