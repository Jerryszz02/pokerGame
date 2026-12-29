extends SceneTree
const Arena := preload("res://tools/master/v3/arena.gd")
var arena := Arena.new()

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	for i in range(job.begin, job.end):
		var row := run_one(job, i)
		if row.is_empty() or arena.error != "":
			printerr("ERROR: ", i, " ", arena.error)
			quit(1)
			return
		file.store_line(JSON.stringify(row, "", true, true))
	file.close()
	print("PASS ", job.end - job.begin)
	quit()

func run_one(job: Dictionary, i: int) -> Dictionary:
	if job.get("kind") == "bank":
		return preload("res://tools/master/v3/bank.gd").sample(arena, job.split, i, job.get("stress",false))
	for id in job.get("policies",{}):
		arena.policies[id] = load(job.policies[id])
		arena.config.versions[id] = "m3-" + id
		arena.config.budgets[id] = [int(job.samples),4]
	arena.config.table = job.get("table", false)
	arena.config.time_ms = int(job.get("ms", -1))
	arena.config.timed = arena.config.time_ms >= 0
	arena.config.clocks.hard = 600 if arena.config.time_ms == 1200 else arena.config.time_ms
	var n := int(job.get("n", 4))
	var bb := int(job.get("bb", 50))
	var pool: String = job.get("pool", Arena.POOL[i % 3])
	var style: String = job.get("style", Arena.STYLES[i % 5])
	return arena.group(arena.deal(job.split, i, n, bb, pool, style), job.ids)
