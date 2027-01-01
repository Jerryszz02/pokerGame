extends SceneTree
const Arena := preload("res://tools/master/v5/arena.gd")
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var arena := Arena.new()
	if not arena.setup(job):
		printerr("ERROR: arena ",arena.error)
		quit(1)
		return
	var f := FileAccess.open(args[1],FileAccess.WRITE)
	for i in range(int(job.begin),int(job.end)):
		var row := arena.rotation_group(job,i)
		if arena.error!="" or row.is_empty():
			printerr("ERROR: group ",i," ",arena.error)
			quit(1)
			return
		f.store_line(JSON.stringify(row,"",true,true))
	f.close()
	print("PASS development matches")
	quit()
