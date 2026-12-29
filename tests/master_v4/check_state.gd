extends SceneTree
## CPU polling and checkpoint labels depend on the host. The full solver
## state, including PRNG position, must survive a real resumed traversal.
const Store := preload("res://scripts/ai/master/table.gd")

func check(paths: Array) -> int:
	var initial := Store.read(paths[0],"checkpoint","m4-resume")
	if not initial.has("data"):
		return -1
	var start: int = initial.data.state.iterations
	var expected := Store.read(paths[1],"checkpoint","m4-resume")
	var actual := Store.read(paths[2],"checkpoint","m4-resume")
	if not expected.has("data") or not actual.has("data"):
		return -1
	if actual.data.state!=expected.data.state:
		return -1
	return int(actual.data.state.iterations)-start

func _initialize() -> void:
	var jobs: Dictionary = JSON.parse_string(OS.get_cmdline_user_args()[0])
	var replayed := {}
	for name in jobs:
		var count := check(jobs[name])
		if count<0:
			printerr("ERROR: checkpoint mismatch ",name)
			quit(1)
			return
		replayed[name] = count
	print(JSON.stringify(replayed))
	print("PASS restored solver state")
	quit()
