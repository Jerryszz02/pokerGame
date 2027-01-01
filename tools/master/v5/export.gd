extends SceneTree
## Reaggregate only children with positive mass in two distinct batches.
## Filtering uses the checkpoint prefix, never later observations.
const Worker := preload("res://tools/master/v5/worker.gd")
const L := Worker.L
const A := Worker.T.A
var eligible := {}
var failed := ""
var model := ""
var version := ""
var output := ""

func find_repeated(path: String, limit: int) -> bool:
	var f := FileAccess.open(path,FileAccess.READ)
	if not f or f.get_length()<limit:
		return false
	while f.get_position()<limit:
		var n := f.get_32()
		if n<16 or n>65536:
			return false
		var raw := f.get_buffer(n)
		if raw.size()!=n or hash(raw)!=f.get_32():
			return false
		var pair: Array = bytes_to_var(raw)
		if pair[1][L.BATCHES]>=2:
			eligible[pair[0]] = true
	return f.get_position()==limit

static func parents(k: String) -> Array:
	var mid := k.rsplit("/",true,3)[0]
	return [mid,mid.rsplit("/",true,4)[0]]

static func disagreement(a, b) -> bool:
	var u := L.policy(a,true)
	var v := L.policy(b,true)
	var i := u.find(Array(u).max())
	var j := v.find(Array(v).max())
	var offset := L.WIDTH+2*u.size()
	return i!=j and (a[offset+i]-a[offset+j])/a[L.CF]>0.1 and (b[offset+j]-b[offset+i])/b[L.CF]>0.1

static func distance(a,b) -> float:
	if a.is_empty() or b.is_empty() or b[L.ROOTS]<=a[L.ROOTS] or not a[L.AVG] or not b[L.AVG]:
		return 1.0
	var p := L.policy(a,true)
	var q := L.policy(b,true)
	var tv := 0.0
	for i in p.size():
		tv += absf(p[i]-q[i])
	return tv/2

func export_cell(cell: String, refs: Array, window: int) -> Dictionary:
	var all := {}
	var children := {}
	var marks := [{},{}]
	var stats := {"conflict":0,"unstable":0,"single_child":0,"fine":0,"middle":0,"coarse":0,"strict":0}
	var cutoff: int = refs.back()[3]
	for part in refs:
		var packet := Worker.unpack(part[0],part[1])
		if packet.size()!=2 or packet[0]!=part[2]:
			failed = "archive integrity"
			return {}
		for r in packet[1]:
			var root := {}
			for k in r.rows:
				if not eligible.has(k):
					continue
				var d: PackedFloat64Array = r.rows[k]
				root[k] = d
				for parent in parents(k):
					if not children.has(parent):
						children[parent] = {}
					children[parent][k] = true
					L.add_root(root,parent,d.duplicate())
			for k in root:
				all[k] = L.commit(all.get(k,PackedFloat64Array()),root[k],int(part[4]))
				# Snapshot only affected keys. Never scan a growing table per batch.
				for j in 2:
					if part[3]<=cutoff-(2-j)*window:
						marks[j][k] = all[k].duplicate()
	var playable := {}
	var audit := {}
	for k in all:
		var row: PackedFloat64Array = all[k]
		var s := L.support(row)
		if not L.qualified(s,false):
			continue
		var parent := children.has(k)
		var ratios := {}
		var issue := ""
		var a = marks[0].get(k,[])
		var b = marks[1].get(k,[])
		var tv := [distance(a,b),distance(b,row)]
		if parent:
			if children[k].size()<2:
				issue = "single_child"
			elif tv.max()>0.10:
				issue = "unstable"
			var supported := []
			for child in children[k]:
				var sub = all[child]
				ratios[child] = [sub[L.CF]/row[L.CF],sub[L.AVG]/row[L.AVG]]
				if not L.qualified(L.support(sub),false):
					continue
				for prev in supported:
					if disagreement(sub,prev):
						issue = "conflict"
						break
				supported.append(sub)
		audit[k] = [s,tv,ratios,issue]
		if issue!="":
			stats[issue] += 1
			continue
		var strict := L.qualified(s,true)
		playable[k] = [L.policy(row,true),strict]
		stats.strict += int(strict)
		stats["fine" if not parent else ("coarse" if k.count("/")==6 else "middle")] += 1
	var path := output+"/"+cell+".bin"
	var f := FileAccess.open(path,FileAccess.WRITE)
	if not f:
		failed = "playable write"
		return {}
	f.store_var([model,version,cell,playable])
	f.close()
	var evidence := FileAccess.open(output+"/audit/"+cell+".bin",FileAccess.WRITE)
	evidence.store_var(audit)
	evidence.close()
	var by_key := FileAccess.open(output+"/audit/"+cell+".jsonl",FileAccess.WRITE)
	if not by_key:
		failed = "missing audit details"
		return {}
	for k in playable:
		by_key.store_line(JSON.stringify([k,audit[k][0],audit[k][1]],"",true,true))
	by_key.close()
	print("EXPORTED ",cell," ",stats)
	return {"hash":FileAccess.get_sha256(path),"support":stats}

func _initialize() -> void:
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	model = job.model
	version = job.version
	output = job.output
	if not find_repeated(job.rows,int(job.length)):
		printerr("ERROR: row archive")
		quit(1)
		return
	var meta := {"schema":A.VERSION,"model":model,"version":version,"files":{},"counts":{}}
	for cell in job.parts:
		var result := export_cell(cell,job.parts[cell],int(job.window))
		if failed!="":
			printerr("ERROR: ",failed)
			quit(1)
			return
		meta.files[cell] = result.hash
		meta.counts[cell] = result.support
	var f := FileAccess.open(output+"/play.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(meta,"\t",true,true)+"\n")
	f.close()
	print("PASS export ",FileAccess.get_sha256(output+"/play.json"))
	quit()
