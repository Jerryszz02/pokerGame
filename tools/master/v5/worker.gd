extends SceneTree
const T := preload("res://tools/master/v5/traversal.gd")
const Store := preload("res://tools/master/v5/store.gd")
const L := T.Ledger
const Grid := preload("res://tools/master/v5/grid.gd")
var t := T.new()
var grids := {}

func _initialize() -> void:
	printerr("M5 READY")
	while true:
		var line := OS.read_string_from_stdin()
		if line.is_empty() or line.strip_edges() == "stop":
			break
		if line.begins_with("@"):
			var path := line.substr(1).strip_edges()
			line = FileAccess.get_file_as_string(path)
		var job: Dictionary = JSON.parse_string(line)
		var result := dispatch(job)
		t.store = null
		printerr("M5 ",JSON.stringify(result,"",true,true))
	quit()

func dispatch(job: Dictionary) -> Dictionary:
	var db := Store.new()
	if not db.open(job.folder,job.op in ["merge","recover"],int(job.length)):
		return {"error":db.error}
	match job.op:
		"sample":
			t.store = db
			t.path = job.path
			t.audit = job.get("audit",false)
			t.sampler.freeze(job.get("routes",{}),job.get("bias",false))
			var roots := []
			for i in job.ids:
				var item: Array = job.get("quotas",{}).get(str(int(i)),["",1.0])
				var r := t.run(int(job.n),int(job.bb),job.model,int(i),item[0],item[1])
				if r.error != "" or db.error != "":
					return {"error":r.error+db.error}
				roots.append(r)
			return packet(job.output,[job.version,roots])
		"merge","recover":
			return merge(job,db)
		"grid":
			return inventory(job,db)
	return {"error":"unknown operation"}

func packet(path: String, value: Array) -> Dictionary:
	var f := FileAccess.open(path,FileAccess.WRITE)
	if not f:
		return {"error":"packet unavailable"}
	var raw := var_to_bytes(value)
	var compressed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	f.store_64(raw.size())
	f.store_buffer(compressed)
	var ok := f.get_error()==OK
	f.close()
	if not ok:
		return {"error":"packet write"}
	return {"sha":FileAccess.get_sha256(path),"bytes":compressed.size()+8}

static func unpack(path: String, expected: String) -> Array:
	if expected == "" or FileAccess.get_sha256(path)!=expected:
		return []
	var f := FileAccess.open(path,FileAccess.READ)
	var size := f.get_64()
	if size<=0 or size>1024*1024*1024:
		return []
	var raw := f.get_buffer(f.get_length()-8).decompress(size,FileAccess.COMPRESSION_ZSTD)
	return bytes_to_var(raw) if raw.size()==size else []

func merge(job: Dictionary, db: RefCounted) -> Dictionary:
	var roots := {}
	var seen := {}
	for part in job.parts:
		var values := unpack(part[0],part[1])
		if values.size()!=2 or values[0]!=job.version:
			return {"error":"packet version or checksum"}
		if seen.has(part[1]):
			continue
		seen[part[1]] = true
		for r in values[1]:
			if roots.has(r.id) or r.id<int(job.begin) or r.id>=int(job.end) or r.terminals<1 or r.error!="":
				return {"error":"invalid root"}
			roots[r.id] = r
	if roots.size() != int(job.end-job.begin):
		return {"error":"incomplete batch"}
	var ordered := []
	var actions := 0
	var leaves := 0
	var added := 0
	var count := 0
	var mass := [0.0,0.0]
	var stats := {}
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var batch := int(job.batch)
	for i in range(int(job.begin),int(job.end)):
		var r: Dictionary = roots[i]
		ordered.append(r)
		actions += r.nodes
		leaves += r.terminals
		if not stats.has(r.deal):
			stats[r.deal] = [0,0]
		stats[r.deal][0] += 1
		stats[r.deal][1] += int(r.first!="")
		var keys: Array = r.rows.keys()
		keys.sort()
		for key in keys:
			var before: PackedFloat64Array = db.read(key)
			if db.error!="":
				return {"error":db.error}
			var row := L.commit(before.duplicate(),r.rows[key],batch)
			for x in row:
				if not is_finite(x):
					return {"error":"non-finite ledger"}
			added += int(before.is_empty())
			count += 1
			for j in 2:
				var k := L.CF+j*3
				mass[j] += L.ess(row,k)-(0.0 if before.is_empty() else L.ess(before,k))
			digest.update(var_to_bytes([key,row,L.policy(row,true)]))
			db.save(key,row,db.slot)
			if db.error!="":
				return {"error":db.error}
	db.data.flush()
	db.index.flush()
	var meta := {"length":db.data.get_length(),"delta":digest.finish().hex_encode(),
		"visits":count,"new":added,"ess":mass,"leaves":leaves,"nodes":actions,"deals":stats}
	if job.op == "merge":
		meta.merge(packet(job.output,[job.version,ordered]))
	return meta

func inventory(job: Dictionary, db: RefCounted) -> Dictionary:
	var id := "%d-%d"%[job.n,job.bb]
	if not grids.has(id):
		var builder := Grid.new()
		grids[id] = builder.partition(int(job.n),int(job.bb))
		if builder.error!="":
			return {"error":builder.error}
	var inv: Dictionary = grids[id]
	var records := {}
	var report := {}
	var counts := {"zero":0,"urgent":0,"short":0,"quality":0,"qualified":0}
	var need := [0,0,0]
	for k in inv.core:
		var row: PackedFloat64Array = db.read(k)
		if db.error!="":
			return {"error":db.error}
		records[k] = row
		var s := L.support(row)
		counts[Grid.classify(s)] += 1
		need[0] += maxi(0,40-s[0])
		need[1] += maxi(0,64-s[0])
		report[k] = [inv.core[k],s,Array(row),Array(L.policy(row,true)) if row.size() else []]
	for k in inv.deals:
		inv.deals[k] = job.deals.get(k,[0,0])
		need[2] += maxi(0,100-inv.deals[k][0])
	return {"counts":counts,"need":need,"core":report,"deals":inv.deals,"routes":Grid.distribution(inv,records)}
