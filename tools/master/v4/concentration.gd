extends SceneTree
## Post-training diagnostics only. Do not modify or trim weights.
const Store := preload("res://scripts/ai/master/table.gd")

func stats(values: Array) -> Dictionary:
	values.sort()
	return {"count":values.size(),"min":values.front(),"median":values[values.size()/2],
		"p95":values[int(values.size()*0.95)],"max":values.back()}

func summarize(file: String) -> Dictionary:
	var payload := Store.read(file,"checkpoint","m4-resume")
	if not payload.has("data"):
		return {}
	var groups := {}
	for row in payload.data.state.entries.values():
		if row.mass<=0.0:
			continue
		var key: String = row.coarse
		if not groups.has(key):
			groups[key] = {"mass":0.0,"square":0.0,"largest":0.0,"visits":0,"cells":0}
		var group: Dictionary = groups[key]
		group.mass += row.mass
		group.square += row.square
		group.largest = maxf(group.largest,row.mass)
		group.cells += 1
		group.visits += row.visits
	var streets := {}
	for key in groups:
		var street: String = key.split("|")[2]
		if not streets.has(street):
			streets[street] = {"ess":[],"top_cell":[],"visits":[],"ess_per_visit":[],"cells":[]}
		var item: Dictionary = streets[street]
		var group: Dictionary = groups[key]
		var ess: float = group.mass*group.mass/group.square
		item.ess.append(ess)
		item.top_cell.append(group.largest/group.mass)
		item.visits.append(group.visits)
		item.ess_per_visit.append(ess/group.visits)
		item.cells.append(group.cells)
	for street in streets:
		for k in streets[street]:
			streets[street][k] = stats(streets[street][k])
	return streets

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out := {}
	for path in args.slice(1):
		var data := summarize(path)
		if data.is_empty():
			quit(1)
			return
		out[path.get_file().get_basename()] = data
	var f := FileAccess.open(args[0],FileAccess.WRITE)
	f.store_string(JSON.stringify(out,"",true,true)+"\n")
	f.close()
	print("PASS concentration")
	quit()
