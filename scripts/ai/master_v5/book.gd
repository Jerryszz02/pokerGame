extends RefCounted
const A := preload("res://scripts/ai/master_v5/abstraction.gd")
const P := preload("res://scripts/ai/master_v5/probability.gd")
const LEVEL := ["fine","middle","coarse","uniform"]
var tables := {}
var error := ""
var model := ""
var version := ""

func install(folder: String, digest: String) -> bool:
	tables.clear()
	error = "invalid manifest"
	var path := folder+"/play.json"
	if digest.is_empty() or FileAccess.get_sha256(path)!=digest:
		return false
	var meta = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not meta is Dictionary or meta.get("schema")!=A.VERSION or meta.get("files",{}).size()!=10:
		return false
	model = meta.model
	version = meta.version
	var loaded := {}
	for n in range(2,7):
		for bb in [50,100]:
			var cell := "%d-%d"%[n,bb]
			path = folder+"/"+cell+".bin"
			error = "missing or damaged "+cell
			if not meta.files.has(cell) or FileAccess.get_sha256(path)!=meta.files[cell]:
				return false
			var f := FileAccess.open(path,FileAccess.READ)
			var payload = f.get_var(false)
			if not payload is Array or payload.size()!=4 or payload[0]!=model or payload[1]!=version or payload[2]!=cell:
				return false
			if not payload[3] is Dictionary or f.get_position()!=f.get_length():
				return false
			var prefix := "%s/%d/%d/"%[A.VERSION,n,bb]
			for key in payload[3]:
				var row = payload[3][key]
				if not key.begins_with(prefix) or not row is Array or row.size()!=2 or not row[1] is bool:
					return false
				if not row[0] is PackedFloat64Array or row[0].size()!=key.get_slice("/",4).length():
					return false
				var sum := 0.0
				for x in row[0]:
					if not is_finite(x) or x < 0:
						return false
					sum += x
				if absf(sum-1.0)>1e-8:
					return false
			loaded[cell] = payload[3]
	tables = loaded
	error = ""
	return true

static func costly(g: PokerRound, paid := 0) -> bool:
	var i := g.current_player_index
	var cost := maxi(paid,mini(g.get_to_call(i),g.players[i].stack))
	if cost >= g.players[i].stack or cost>=20*g.big_blind or 2*cost>=3*g.total_pot():
		return true
	for q in g.players:
		if q.status=="all_in" and q.current_bet > g.players[i].current_bet:
			return true
	return false

static func uniform(n: int) -> Dictionary:
	return {"p":P.uniform(n),"source":"uniform","level":3,"strict":false}

func lookup(g: PokerRound, moves: Array, cache: Dictionary, strict := false, start := 0) -> Dictionary:
	var keys := A.keys(g,moves,cache)
	var cell: String = keys[0].get_slice("/",1)+"-"+keys[0].get_slice("/",2)
	if not tables.has(cell):
		error = "unsupported cell "+cell
		return {}
	var table: Dictionary = tables[cell]
	var need := strict or costly(g)
	for i in range(start,3):
		if table.has(keys[i]):
			var row: Array = table[keys[i]]
			if row[1] or not need:
				return {"p":row[0],"source":LEVEL[i],"level":i,"strict":row[1]}
	return uniform(moves.size())
