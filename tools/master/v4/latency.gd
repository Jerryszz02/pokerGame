extends SceneTree
## Time the complete offline call. No action reuse across decisions.
const Trial := preload("res://tools/master/v4/evaluate.gd")
const Bank := Trial.Bank

func measure(arena: Trial.Arena, point: Dictionary, i: int) -> Dictionary:
	var g := Bank.restore(point)
	if g==null or point.stress or point.n!=4 or point.bb!=50:
		return {}
	var id := "full"+str(i%3)
	var request := arena.request(id,Bank.Arena.seed_for("search/"+point.tag),Bank.Arena.seed_for("choice/"+point.tag))
	var started := Time.get_ticks_usec()
	var a := AiDecision.decide_offline(g,g.current_player_index,request)
	var elapsed := Time.get_ticks_usec()-started
	if a.is_empty() or not g.apply_action(a.action_type,a.amount):
		return {}
	var d: Dictionary = a.diagnostics
	if d.time_ms!=arena.config.time_ms or d.stop_reason.begins_with("invalid"):
		return {}
	return {"index":i,"tag":point.tag,"arm":id,"us":elapsed,"reason":d.stop_reason,
		"fallback":d.fallback_strategy,"move":[a.action_type,a.amount],"final":a.analysis.get("final",[])}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var arena := Trial.Arena.new()
	if not arena.setup(job):
		quit(1)
		return
	arena.config.reuse = false
	var points := FileAccess.get_file_as_string(job.bank).split("\n",false)
	var out := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(job.begin,job.end):
		var row := measure(arena,JSON.parse_string(points[i]),i)
		if row.is_empty():
			printerr("ERROR: invalid timed action or hand ",i)
			quit(1)
			return
		out.store_line(JSON.stringify(row,"",true,true))
	out.close()
	print("PASS full offline calls")
	quit()
