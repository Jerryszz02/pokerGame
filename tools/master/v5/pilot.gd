extends SceneTree
const Worker := preload("res://tools/master/v5/worker.gd")
const A := Worker.T.A
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var rows := {}
	var examples := {}
	var high := {}
	for ref in spec.parts:
		var packet := Worker.unpack(ref[0],ref[1])
		if packet.size()!=2 or packet[0]!=ref[2]:
			quit(1)
			return
		for root in packet[1]:
			for k in root.audit:
				var detail: Array = root.audit[k]
				var cell: String = k.get_slice("/",1)+"-"+k.get_slice("/",2)+"-"+k.get_slice("/",3)
				if not rows.has(cell):
					rows[cell] = {}
				rows[cell][k] = rows[cell].get(k,0)+1
				var risk: bool = detail[2]>=detail[4] or detail[2]>=400 or detail[2]*2>=3*detail[3]
				for event in detail[1]:
					if event.all_in and event.street==A.STREETS[int(k.get_slice("/",3))] and detail[2]>0:
						risk = true
				if risk:
					high[k] = true
				if not examples.has(k):
					examples[k] = [root.id,detail[0],detail[1]]
	var census := {}
	for cell in rows:
		var counts: Dictionary = rows[cell]
		var ids := counts.keys()
		ids.sort()
		ids.sort_custom(func(a,b): return counts[a]>counts[b] if counts[a]!=counts[b] else a<b)
		var total: int = counts.values().reduce(func(x,y): return x+y,0)
		var n := 0
		var frequent := []
		var costly := []
		for k in ids:
			if n*10<9*total:
				n += counts[k]
				frequent.append(k)
			if high.has(k):
				costly.append(k)
		census[cell] = {"queries":total,"unique":ids.size(),"frequency":n,"frequent":frequent,"costly":costly}
	var f := FileAccess.open(spec.output,FileAccess.WRITE)
	f.store_string(JSON.stringify(census,"",true,true))
	f.close()
	f = FileAccess.open(spec.output+".samples",FileAccess.WRITE)
	f.store_var(examples)
	f.close()
	print("PASS pilot ",census.size()," cells ",examples.size()," rows")
	quit()
