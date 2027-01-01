extends SceneTree
const T := preload("res://tools/master/v5/traversal.gd")
func _initialize() -> void:
	var t := T.new()
	for n in range(2,7):
		for d in [50,100]:
			var started := Time.get_ticks_usec()
			var leaves := 0
			var rows := 0
			for i in 10:
				var r := t.run(n,d,"probe",i)
				if r.error != "" or not r.terminals:
					quit(1)
					return
				leaves += r.terminals
				rows += r.rows.size()
			print(n," ",d," leaves ",leaves," rows ",rows," ms ",(Time.get_ticks_usec()-started)/1e3)
	quit()
