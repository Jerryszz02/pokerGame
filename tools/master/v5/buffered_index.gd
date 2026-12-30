extends RefCounted
## Disposable write-back cache for the 16-byte index. Each process tails
## the same append-only file at the version barrier. A new 8-byte epoch
## invalidates every cached entry, including after reloading the same path.
const MASK := (1<<23)-1
static var epoch := 0
static var position := 0
static var slots := PackedInt64Array()
static var active := ""
var base: FileAccess
var changes: FileAccess
var address := 0
var first := 0
var half := false
var failed := false

static func open(path: String, mode: int):
	var self_ref = new()
	self_ref.base = FileAccess.open(path,FileAccess.READ)
	self_ref.changes = FileAccess.open(path+".changes",mode)
	if not self_ref.base or not self_ref.changes or not self_ref.sync(path):
		return null
	return self_ref

static func locate(id: int) -> int:
	var k := id&MASK
	for _i in 2048:
		var old := slots[3*k]
		if not old or old==id+1:
			return 3*k
		k = (k+1)&MASK
	return -1

static func put(id: int, token: int, ptr: int) -> bool:
	var k := locate(id)
	if k<0 or ptr<=0:
		return false
	slots[k] = id+1
	slots[k+1] = token
	slots[k+2] = ptr
	return true

func sync(path: String) -> bool:
	var stamp := changes.get_64()
	if path!=active or stamp!=epoch:
		active = path
		epoch = stamp
		position = 8
		slots.resize(3*(MASK+1))
		slots.fill(0)
	var size := changes.get_length()
	if size<position or (size-position)%24!=0:
		return false
	changes.seek(position)
	if position<size:
		var bytes := changes.get_buffer(size-position)
		if bytes.size()!=size-position:
			return false
		for i in range(0,bytes.size(),24):
			if not put(bytes.decode_s64(i),bytes.decode_s64(i+8),bytes.decode_s64(i+16)):
				return false
		position = size
	return true

func get_length() -> int:
	return base.get_length()

func seek(offset: int) -> void:
	address = offset>>4

func get_buffer(size: int) -> PackedByteArray:
	if size!=16 or half:
		return PackedByteArray()
	var k := locate(address)
	if k<0:
		return PackedByteArray()
	if not slots[k]:
		base.seek(address<<4)
		return base.get_buffer(16)
	var pair := PackedByteArray()
	pair.resize(16)
	pair.encode_s64(0,slots[k+1])
	pair.encode_s64(8,slots[k+2])
	return pair

func store_64(value: int) -> void:
	if not half:
		first = value
		half = true
		return
	half = false
	if not put(address,first,value):
		failed = true
		return
	changes.store_64(address)
	changes.store_64(first)
	changes.store_64(value)
	position += 24

func get_error() -> int:
	return ERR_FILE_CORRUPT if failed else changes.get_error()

func flush() -> void:
	changes.flush()
	if failed or half or changes.get_length()!=position:
		printerr("ERROR: incomplete index changes")
