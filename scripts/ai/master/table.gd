extends RefCounted
## Local data only. Keep checkpoint precision and RNG state out of the
## runtime path. Verify the entire compressed payload before decoding it.
const WIDTH := 7 # fold, passive, four sizes, all-in
const FORMAT := "master-1/solver-v1"
const LIMIT := 8 * 1024 * 1024
const CHECKPOINT_LIMIT := 256 * 1024 * 1024
const HEADER := 36 # decoded size + SHA-256

static func write(path: String, kind: String, shard: String, data: Dictionary) -> Error:
	var raw := var_to_bytes({"version": FORMAT, "kind": kind, "shard": shard, "data": data})
	var limit := CHECKPOINT_LIMIT if kind == "checkpoint" else LIMIT
	if raw.size() > limit:
		return ERR_OUT_OF_MEMORY
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	if packed.is_empty() or packed.size() + HEADER > limit:
		return ERR_FILE_CANT_WRITE
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_32(raw.size())
	file.store_buffer(_digest(packed, raw.size()))
	file.store_buffer(packed)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(path + ".tmp", path)

static func read(path: String, kind: String, shard: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "missing"}
	var limit := CHECKPOINT_LIMIT if kind == "checkpoint" else LIMIT
	if file.get_length() <= HEADER or file.get_length() > limit:
		return {"error": "size"}
	var size := file.get_32()
	var expected := file.get_buffer(32)
	var packed := file.get_buffer(file.get_length() - HEADER)
	if size <= 0 or size > limit or expected != _digest(packed, size):
		return {"error": "checksum"}
	var raw := packed.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {"error": "decode"}
	var record: Variant = bytes_to_var(raw)
	if not record is Dictionary or record.get("version") != FORMAT or record.get("kind") != kind \
			or record.get("shard") != shard or not record.get("data") is Dictionary:
		return {"error": "incompatible"}
	if kind == "runtime":
		if record.data.is_empty():
			return {"error": "empty"}
		for key in record.data:
			if not key is String or not valid_row(record.data[key]):
				return {"error": "probabilities"}
	return {"data": record.data, "raw_bytes": size, "bytes": packed.size() + HEADER}

static func valid_row(row: Variant) -> bool:
	if not row is PackedByteArray:
		return false
	if row.size() == WIDTH:
		return row[0] + row[1] + row[2] + row[3] + row[4] + row[5] + row[6] == 255
	if row.size() == 2 * WIDTH:
		var total := 0
		for i in WIDTH:
			total += row.decode_u16(i * 2)
		return total == 65535
	return false

static func _digest(packed: PackedByteArray, size: int) -> PackedByteArray:
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(str(size).to_ascii_buffer())
	hash_context.update(packed)
	return hash_context.finish()

## Normalize after combining the available neighboring policies. Missing
## neighbors have no weight. Each row uses either 8 or 16 bits per action.
static func lookup(rows: Dictionary, keys: Dictionary) -> Array:
	var result := zeros()
	var total := 0.0
	for key in keys:
		if not rows.has(key) or keys[key] <= 0:
			continue
		var row: Variant = rows[key]
		if not row is PackedByteArray or row.size() not in [WIDTH, 2 * WIDTH]:
			return []
		var wide: bool = row.size() == 2 * WIDTH
		var scale := 65535 if wide else 255
		var sum := 0
		for i in WIDTH:
			var value: int = row.decode_u16(2 * i) if wide else row[i]
			sum += value
			result[i] += keys[key] * value / scale
		if sum != scale:
			return []
		total += keys[key]
	if total <= 0:
		return []
	for i in result.size():
		result[i] /= total
	return result

static func zeros() -> Array:
	var values := []
	values.resize(WIDTH)
	values.fill(0.0)
	return values
