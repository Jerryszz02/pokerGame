extends SceneTree
const Bank := preload("res://tools/master/v3/bank.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(args[0])
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	var arena := Bank.Arena.new()
	for i in range(job.begin,job.end):
		# M3 stratifies by i%5 seats and (i/5)%2 depth. Restrict these
		# independent development hands to 4 seats, 50 BB.
		var row := Bank.sample(arena,job.split,10*i+2,job.stress)
		if row.is_empty() or (not row.has("skip") and (row.n!=4 or row.bb!=50)):
			printerr("ERROR: invalid point ",i)
			quit(1)
			return
		file.store_line(JSON.stringify(row,"",true,true))
	file.close()
	print("PASS bank")
	quit()
