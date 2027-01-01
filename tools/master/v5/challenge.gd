extends SceneTree
const Arena := preload("res://tools/master/v5/arena.gd")
const Attacker := Arena.Adversary
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var arena := Arena.new()
	if not arena.setup(job) or int(job.begin)!=0:
		quit(1)
		return
	arena.config.reuse = false
	Attacker.rows = {}
	Attacker.learning = true
	var f := FileAccess.open(args[1],FileAccess.WRITE)
	var gain := 0.0
	for i in range(int(job.end)):
		var n := int(job.n)
		var deal := arena.deal("m5-challenge/"+job.split,i,n,50,"challenger",Arena.STYLES[i%5])
		deal.pool = job.lineup
		arena.traces[job.target] = []
		arena.balances[job.target] = []
		arena.sources[job.target] = {}
		var r := arena.play(deal,job.target,i%n)
		if not arena.error.is_empty() or r.is_empty():
			printerr("ERROR: ",arena.error)
			quit(1)
			return
		var chips: Array = arena.balances[job.target][0]
		var ev: float = chips[1]/20.0
		gain += ev
		Attacker.update(ev,i)
		f.store_line(JSON.stringify({"tag":deal.stream,"net":chips,"rows":Attacker.rows.size()}))
	f.close()
	var dest := FileAccess.open(job.output,FileAccess.WRITE)
	dest.store_var(Attacker.rows)
	dest.close()
	print("PASS challenge ",gain," ",Attacker.rows.size())
	quit()
