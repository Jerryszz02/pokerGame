extends SceneTree
const Trainer := preload("res://tools/master/v2/trainer.gd")
func _initialize() -> void:
	for n in [2, 4, 6]:
		var t := Trainer.new(n, 50, 1001)
		var start := Time.get_ticks_usec()
		for i in 2048:
			if not t.step():
				quit(1)
				return
		print(n, " seats ", (Time.get_ticks_usec() - start) * 0.000001, " s ", t.state.updates, " updates ", OS.get_static_memory_peak_usage())
	quit()
