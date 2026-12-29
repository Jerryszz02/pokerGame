extends SceneTree
## Compare every path, including the random generator and accumulated weights.
const Trainer := preload("res://tools/master/v4/trainer.gd")
const Store := Trainer.Map.Storage

func validate(path: String, external: bool) -> bool:
	var config := {"n":4,"bb":50,"seed":314707,"version":1,"guide":false,"external":external,"parent":""}
	var continuous := Trainer.new(config)
	var copy := Trainer.new(config)
	for i in 192:
		if not continuous.step():
			return false
		if i==95:
			if Store.write(path,"checkpoint","m4-resume",continuous.snapshot())!=OK:
				return false
			var state := Store.read(path,"checkpoint","m4-resume")
			if not state.has("data") or not copy.restore(state.data):
				return false
			var other := config.duplicate()
			other.external = not external
			if Trainer.new(other).restore(state.data):
				return false
		if i>=96 and not copy.step():
			return false
	if copy.snapshot()!=continuous.snapshot() or copy.average()!=continuous.average():
		return false
	if Store.write(path,"checkpoint","m4-average",continuous.average())!=OK:
		return false
	var table := Trainer.Map.new()
	if not table.load_table(path,"4p-50bb") or table.load_table(path,"2p-50bb"):
		return false
	var f := FileAccess.open(path,FileAccess.READ_WRITE)
	f.seek_end(-1)
	f.store_8(f.get_8()^1)
	f.close()
	return not table.load_table(path,"4p-50bb")

func _initialize() -> void:
	var path := OS.get_cmdline_user_args()[0]
	if not validate(path,false) or not validate(path,true):
		printerr("ERROR: resume mismatch or damaged input accepted")
		quit(1)
		return
	DirAccess.remove_absolute(path)
	print("PASS interrupted state, incompatible lineage, damaged table and export")
	quit()
