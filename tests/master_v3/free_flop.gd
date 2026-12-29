extends SceneTree
const Guard := preload("res://scripts/ai/master_v3/free_flop.gd")

func trial(solver: Guard, gain: float) -> Array:
	var rows := []
	for k in 2:
		var net := []
		var value := gain if k else 0.0
		net.resize(24)
		net.fill(value)
		rows.append({"move":{"action_type":"raise" if k else "check","amount":120 if k else 0},
			"net":net,"sum":24*value,"risk":6.0 if k else 0.0})
	return solver.ranking(rows)

func _initialize() -> void:
	var solver := Guard.new()
	var check := []
	var scenario := []
	var noise := []
	for i in 48:
		check.append(0.0)
		scenario.append(1.0 if i%24<12 else -1.0)
		noise.append(1.0 if i%2 else -1.0)
	if not is_equal_approx(solver.dispersion(scenario,check),sqrt(4.0/3.0)) or solver.dispersion(noise,check)!=0:
		quit(1)
		return
	var first := trial(solver,-0.25)
	var second := trial(solver,3.0)
	if solver.combine(first,second)[0].move.action_type!="check":
		quit(1)
		return
	if solver.combine(second,second)[0].move.action_type!="raise":
		quit(1)
		return
	print("PASS free-flop response dispersion and independent review")
	quit()
